using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Text;
using System.Text.Json.Nodes;

namespace MomiMpRelay.Update;

/// <summary>A desktop message box. Show never waits for the box; a seam for the tests.</summary>
public interface IDesktopNotice
{
    /// <summary>Shows a box; progress marks the "being installed" one, the only one CloseProgress closes.</summary>
    void Show(string text, bool progress = false);

    void CloseProgress();
}

/// <summary>
/// Desktop hints while the game is closed (Windows only, wired in Program.StartUpdates): "being installed" when the install
/// starts, closed again when it ends; "did not work" here, "installed" from the new relay after its restart (this one ends).
/// </summary>
public sealed class UpdateNotice(IDesktopNotice desktop, Func<bool> gameRunning)
{
    public const string Busy = "Update is being installed. Please don't start the game for about a minute.";
    public const string Failed = "The update did not work, your old version is kept.";
    public static string Done(string version) => $"Update installed (version {version}). You can play again.";

    bool _installing;
    string? _failedFor; // the retries of a failed version (UpdateService, up to MaxUpdateAttempts) stay quiet

    /// <summary>Every status write of this relay (UpdateStore.StatusWritten).</summary>
    public void OnStatus(string state, string version)
    {
        if (state == "installing")
        {
            if (version == _failedFor)
                return;
            _installing = true;
            if (!gameRunning())
                desktop.Show(Busy, progress: true);
            return;
        }
        if (!_installing)
            return; // a failure before the install started, or one after it ended (bad restart: the next relay tells it)
        _installing = false;
        desktop.CloseProgress();
        if (state == "failed" && version != _failedFor && !gameRunning())
        {
            _failedFor = version;
            desktop.Show(Failed);
        }
    }

    /// <summary>A relay started by an update restart (or by the rollback after a bad one) tells how it ended.</summary>
    public void OnRestarted(JsonNode? status)
    {
        if (gameRunning())
            return;
        var state = status?["state"]?.GetValue<string>();
        if (state == "installed")
            desktop.Show(Done(status!["version"]?.GetValue<string>() ?? "?"));
        else if (state == "failed")
            desktop.Show(Failed);
    }
}

/// <summary>user32 MessageBoxW on its own background thread; nothing when there is no interactive desktop (service, session 0).</summary>
[SupportedOSPlatform("windows")]
public sealed class WindowsDesktopNotice(Action<string>? log = null) : IDesktopNotice
{
    const uint MbIconInformation = 0x40, MbSetForeground = 0x10000, MbTopmost = 0x40000, WmClose = 0x10;
    const string Caption = "Mistria Co-op";
    readonly object _gate = new();
    readonly Action<string> _log = log ?? (text => Logging.RelayLogger.Info("[UPDATE] " + text));
    static readonly TimeSpan CloseWait = TimeSpan.FromSeconds(1);
    Thread? _progress; // the "being installed" thread, set before it starts so CloseProgress never misses it
    uint _progressThread; // its native id once it is past the point of no return (about to open the box)

    // Both are plain reads of the window station and the token: no call that can hang without a desktop.
    static bool Interactive => Environment.UserInteractive && Process.GetCurrentProcess().SessionId != 0;

    public void Show(string text, bool progress = false)
    {
        if (!Interactive)
            return;
        var thread = new Thread(() =>
        {
            var self = GetCurrentThreadId();
            try
            {
                if (progress)
                    lock (_gate)
                    {
                        if (_progress != Thread.CurrentThread)
                            return; // closed before it opened
                        _progressThread = self;
                    }
                MessageBoxW(IntPtr.Zero, text, Caption, MbIconInformation | MbSetForeground | MbTopmost);
            }
            catch (Exception ex)
            {
                _log("desktop notice failed: " + ex.Message); // never take the relay down for a hint
            }
            finally
            {
                lock (_gate)
                    if (_progressThread == self)
                        _progressThread = 0;
            }
        }) { IsBackground = true, Name = "update notice" };
        if (progress)
            lock (_gate) _progress = thread;
        thread.Start();
    }

    public void CloseProgress()
    {
        Thread? thread;
        uint id;
        lock (_gate)
        {
            thread = _progress;
            id = _progressThread; // 0: the thread has not reached the box and now never opens it
            _progress = null;
            _progressThread = 0;
        }
        if (thread is null || id == 0)
            return;
        try
        {
            // The box may not exist yet right after the thread got past the check: look again until the thread ends.
            var waited = Stopwatch.StartNew();
            do
            {
                // Only the box itself (dialog class #32770), not the IME helper windows the same thread owns.
                EnumThreadWindows(id, (hwnd, _) =>
                {
                    var name = new StringBuilder(16);
                    if (GetClassNameW(hwnd, name, name.Capacity) > 0 && name.ToString() == "#32770")
                        PostMessageW(hwnd, WmClose, IntPtr.Zero, IntPtr.Zero);
                    return true;
                }, IntPtr.Zero);
            } while (!thread.Join(50) && waited.Elapsed < CloseWait);
        }
        catch (Exception ex)
        {
            _log("could not close the desktop notice: " + ex.Message);
        }
    }

    delegate bool EnumWindowsProc(IntPtr hwnd, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int MessageBoxW(IntPtr hwnd, string text, string caption, uint type);

    [DllImport("user32.dll")]
    static extern bool EnumThreadWindows(uint threadId, EnumWindowsProc callback, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int GetClassNameW(IntPtr hwnd, StringBuilder name, int max);

    [DllImport("user32.dll")]
    static extern bool PostMessageW(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);

    [DllImport("kernel32.dll")]
    static extern uint GetCurrentThreadId();
}
