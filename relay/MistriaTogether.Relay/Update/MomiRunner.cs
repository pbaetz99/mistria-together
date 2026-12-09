using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace MistriaTogether.Relay.Update;

/// <summary>MOMI (Mods of Mistria Installer) as the installer needs it. Both calls answer null for success, else the reason.</summary>
public interface IMomiRunner
{
    /// <summary>True when the pinned MOMI file is there and its SHA256 matches.</summary>
    bool IsReady(BundleMomi momi);

    Task<string?> DownloadAsync(BundleMomi momi, CancellationToken ct);

    /// <summary>Runs MOMI with empty input and writes its output to <paramref name="logFile"/>; success means the same lines tools/deploy.sh looks for.</summary>
    Task<string?> RunAsync(BundleMomi momi, string gameDir, string logFile, CancellationToken ct);
}

public static partial class MomiLog
{
    /// <summary>Test-MomiLog of Common.ps1, line for line: null when MOMI built the mod into the right game folder.</summary>
    public static string? Check(string text, string gameDir, bool withExt = false)
    {
        static string Norm(string path) => path.Trim().TrimEnd('\\', '/').Replace('/', '\\');
        var m = GuessedLocation().Match(text);
        if (m.Success && !Norm(m.Groups[1].Value).Equals(Norm(gameDir), StringComparison.OrdinalIgnoreCase))
            return $"MOMI chose another game folder: {m.Groups[1].Value.Trim()}";
        if (!text.Contains("compile gate: OK", StringComparison.Ordinal))
        {
            if (MissingRuntime().IsMatch(text))
                return "the game does not start on this PC yet (Visual C++ runtime missing, exit 0xC0000135): start Fields of Mistria once from Steam, then run Setup.bat again";
            // MOMI does not read libraryfolders.vdf: a Steam library outside its fixed guesses means no location line at all.
            return m.Success ? "MOMI reports no successful compile gate"
                : $"MOMI did not find the game (no Guessed Location, no compile gate): it only looks in the usual Steam folders, not in {gameDir}";
        }
        // MOMI skips a mod that does not compile and still prints "compile gate: OK". Judged per mod: only OUR mods count,
        // a skipped foreign mod of the player is no failure (see ForeignSkipped).
        var skipped = SkippedIds(text);
        var installing = InstallingNames(text);
        if (skipped.Count > 0 || installing.Count > 0)
        {
            if (skipped.Exists(IsOurId))
                return "MOMI skipped the mod (it does not compile with this game version)";
            if (!installing.Contains("Multiplayer"))
                return "MOMI reports no installed mods: no line for our mod";
            if (withExt && !installing.Contains("MistriaTogetherExt"))
                return "MOMI reports no installed mods: no line for the extension package";
            return null;
        }
        // No per-mod lines at all: fall back to the totals.
        var count = ModCount().Match(text);
        if (AboveZero(count.Groups[2].Value))
            return "MOMI skipped the mod (it does not compile with this game version)";
        if (!AboveZero(count.Groups[1].Value))
            return "MOMI reports no installed mods";
        return null;
    }

    /// <summary>Ids of mods of other authors that MOMI left out; the caller may mention them, they are no failure.</summary>
    public static IReadOnlyList<string> ForeignSkipped(string text) => SkippedIds(text).FindAll(id => !IsOurId(id));

    static bool IsOurId(string id) => id.StartsWith("mistria_together.", StringComparison.OrdinalIgnoreCase);

    static List<string> SkippedIds(string text) => SkippedMod().Matches(text).Select(m => m.Groups[1].Value).ToList();

    static HashSet<string> InstallingNames(string text) => InstallingMod().Matches(text).Select(m => m.Groups[1].Value).ToHashSet();

    static bool AboveZero(string digits) => digits.TrimStart('0').Length > 0;

    [GeneratedRegex(@"Guessed Location:\s*(.+)")]
    private static partial Regex GuessedLocation();

    // STATUS_DLL_NOT_FOUND: the game's VCRUNTIME140.dll is missing (Steam installs it on the first start of the game).
    [GeneratedRegex(@"-1073741515|0xC0000135", RegexOptions.IgnoreCase)]
    private static partial Regex MissingRuntime();

    [GeneratedRegex(@"skipped mod '([^']+)'")]
    private static partial Regex SkippedMod();

    [GeneratedRegex(@"^\s*Installing (\S+) ", RegexOptions.Multiline)]
    private static partial Regex InstallingMod();

    [GeneratedRegex(@"(\d+) mod\(s\) installed(?:, (\d+) skipped)?")]
    private static partial Regex ModCount();
}

/// <summary>
/// Downloads the pinned MOMI once (https, github.com and its CDN only, SHA256 from the signed manifest) and runs it.
/// Like Invoke-Momi: input is empty, so MOMI ends with its harmless "no key" error instead of waiting for a key press.
/// </summary>
public sealed class MomiRunner(string momiDir, HttpMessageHandler? handler = null, TimeSpan? runTimeout = null, long maxBytes = 200L << 20) : IMomiRunner
{
    static readonly TimeSpan DefaultTimeout = TimeSpan.FromMinutes(10);
    const int MaxRedirects = 5;

    string PathOf(BundleMomi momi) => Path.Combine(momiDir, Path.GetFileName(momi.File));

    public bool IsReady(BundleMomi momi) => File.Exists(PathOf(momi)) && UpdateBundle.HashFile(PathOf(momi)) == momi.Sha256;

    public static bool AllowedHost(Uri uri) =>
        uri.Scheme == Uri.UriSchemeHttps && (uri.Host == "github.com" || uri.Host.EndsWith(".githubusercontent.com", StringComparison.Ordinal));

    /// <summary>Prefix of a download that failed on the way (network, disk); the installer retries it later without counting a try.</summary>
    public const string DownloadFailed = "MOMI download failed: ";

    public async Task<string?> DownloadAsync(BundleMomi momi, CancellationToken ct)
    {
        var target = PathOf(momi);
        var part = target + ".part";
        try
        {
            Directory.CreateDirectory(momiDir);
            using var client = new HttpClient(handler ?? new SocketsHttpHandler { AllowAutoRedirect = false }, disposeHandler: handler is null)
                { Timeout = TimeSpan.FromMinutes(30) };
            var uri = new Uri(momi.Url);
            for (var hop = 0; ; hop++)
            {
                if (!AllowedHost(uri))
                    return $"MOMI download refused: {uri.Host} is not an allowed host";
                using var response = await client.GetAsync(uri, HttpCompletionOption.ResponseHeadersRead, ct);
                if ((int)response.StatusCode is >= 300 and < 400 && response.Headers.Location is { } next)
                {
                    if (hop >= MaxRedirects)
                        return "MOMI download: too many redirects";
                    uri = next.IsAbsoluteUri ? next : new Uri(uri, next);
                    continue;
                }
                if (!response.IsSuccessStatusCode)
                    return $"MOMI download failed: HTTP {(int)response.StatusCode}";
                if (response.Content.Headers.ContentLength > maxBytes)
                    return "MOMI download is larger than expected";
                using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
                long total = 0;
                await using (var sink = new FileStream(part, FileMode.Create, FileAccess.Write, FileShare.None))
                await using (var source = await response.Content.ReadAsStreamAsync(ct))
                {
                    var buffer = new byte[81920];
                    int got;
                    while ((got = await source.ReadAsync(buffer, ct)) > 0)
                    {
                        total += got;
                        if (total > maxBytes)
                            return "MOMI download is larger than expected";
                        hash.AppendData(buffer, 0, got);
                        await sink.WriteAsync(buffer.AsMemory(0, got), ct);
                    }
                }
                if (Convert.ToHexStringLower(hash.GetHashAndReset()) != momi.Sha256)
                    return "MOMI download does not match its checksum; not run";
                File.Move(part, target, overwrite: true);
                return null;
            }
        }
        catch (Exception ex) when (ex is HttpRequestException or IOException or UnauthorizedAccessException or TaskCanceledException or UriFormatException)
        {
            return DownloadFailed + ex.Message;
        }
        finally
        {
            UpdateStore.TryDelete(part);
        }
    }

    public async Task<string?> RunAsync(BundleMomi momi, string gameDir, string logFile, CancellationToken ct)
    {
        var exe = PathOf(momi);
        // Looked at again right before it runs: the install journal read back after a crash is only a local file.
        if (File.Exists(exe) && !IsReady(momi))
            return "MOMI does not match its checksum; not run";
        var output = new StringBuilder();
        try
        {
            using var process = new Process
            {
                StartInfo = new ProcessStartInfo(exe)
                {
                    WorkingDirectory = momiDir, UseShellExecute = false, CreateNoWindow = true,
                    RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true,
                },
            };
            void Collect(object _, DataReceivedEventArgs e)
            {
                if (e.Data is not null)
                    lock (output)
                        output.AppendLine(e.Data);
            }
            process.OutputDataReceived += Collect;
            process.ErrorDataReceived += Collect;
            process.Start();
            process.BeginOutputReadLine();
            process.BeginErrorReadLine();
            process.StandardInput.Close();
            using var limit = CancellationTokenSource.CreateLinkedTokenSource(ct);
            limit.CancelAfter(runTimeout ?? DefaultTimeout);
            try
            {
                await process.WaitForExitAsync(limit.Token);
                process.WaitForExit(); // lets the output readers drain
            }
            catch (OperationCanceledException)
            {
                try { process.Kill(entireProcessTree: true); } catch { } // our own child, by handle
                Save(logFile, output);
                return "MOMI did not finish in time";
            }
        }
        catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or IOException or InvalidOperationException)
        {
            return $"MOMI could not be started: {ex.Message}";
        }
        Save(logFile, output);
        string text;
        lock (output)
            text = output.ToString();
        return MomiLog.Check(text, gameDir, Directory.Exists(Path.Combine(gameDir, "mods", "MistriaTogetherExt")));
    }

    static void Save(string path, StringBuilder text)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            lock (text)
                File.WriteAllText(path, text.ToString());
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
    }
}
