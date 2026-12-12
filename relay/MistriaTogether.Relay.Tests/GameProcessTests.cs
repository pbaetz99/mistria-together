using System.Diagnostics;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

public sealed class GameProcessTests
{
    [Fact]
    public void AnExeCountsOnlyInsideTheGameFolder()
    {
        var game = Path.Combine(Path.GetTempPath(), "steam", "Fields of Mistria");
        Assert.True(GameProcess.IsInside(Path.Combine(game, "FieldsOfMistria.exe"), game));
        Assert.True(GameProcess.IsInside(Path.Combine(game, "bin", "FieldsOfMistria.exe"), game + Path.DirectorySeparatorChar));
        Assert.False(GameProcess.IsInside(Path.Combine(game + " lab", "FieldsOfMistria.exe"), game)); // same prefix, other folder
        Assert.False(GameProcess.IsInside(Path.Combine(Path.GetTempPath(), "lab", "FieldsOfMistria.exe"), game));
        Assert.False(GameProcess.IsInside(Path.Combine(game, "..", "lab", "FieldsOfMistria.exe"), game)); // no ".." tricks
    }

    [Fact]
    public void AGameFolderReachedThroughALinkIsTheSameFolder()
    {
        if (!OperatingSystem.IsLinux())
            return;
        var root = Path.Combine(Path.GetTempPath(), "MistriaTogether.Relay.Tests", Guid.NewGuid().ToString("N"));
        var real = Path.Combine(root, "disk2", "Fields of Mistria");
        Directory.CreateDirectory(real);
        Directory.CreateSymbolicLink(Path.Combine(root, "Steam"), Path.Combine(root, "disk2")); // a Steam library on another disk
        try
        {
            Assert.True(GameProcess.IsInside(Path.Combine(real, "FieldsOfMistria"), Path.Combine(root, "Steam", "Fields of Mistria")));
            Assert.True(GameProcess.IsInside(Path.Combine(root, "Steam", "Fields of Mistria", "FieldsOfMistria"), real));
            Assert.False(GameProcess.IsInside(Path.Combine(root, "elsewhere", "FieldsOfMistria"), Path.Combine(root, "Steam", "Fields of Mistria")));
        }
        finally { Directory.Delete(root, recursive: true); }
    }

    /// <summary>A real process named like the game, started from a folder of our choice (copy of sleep; Linux only, where /proc/&lt;pid&gt;/exe is read).</summary>
    sealed class FakeGame : IDisposable
    {
        public readonly string Dir = Path.Combine(Path.GetTempPath(), "MistriaTogether.Relay.Tests", Guid.NewGuid().ToString("N"));
        readonly Process _process;

        public FakeGame()
        {
            Directory.CreateDirectory(Dir);
            var exe = Path.Combine(Dir, "FieldsOfMistria");
            File.Copy("/usr/bin/sleep", exe);
            if (OperatingSystem.IsLinux())
                File.SetUnixFileMode(exe, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
            _process = Process.Start(new ProcessStartInfo(exe, "60") { UseShellExecute = false })!;
            // /proc/<pid>/comm only shows the new name once exec is through
            for (var i = 0; i < 100 && !_process.HasExited && !Seen(); i++)
                Thread.Sleep(20);
        }

        bool Seen() => File.Exists($"/proc/{_process.Id}/comm") && File.ReadAllText($"/proc/{_process.Id}/comm").StartsWith("FieldsOfMistri", StringComparison.Ordinal);

        public void Dispose()
        {
            try { _process.Kill(); _process.WaitForExit(); } catch { }
            try { Directory.Delete(Dir, recursive: true); } catch { }
        }
    }

    [Fact]
    public void ALabGameFromAnotherFolderIsNotTheGame()
    {
        if (!OperatingSystem.IsLinux() || !File.Exists("/usr/bin/sleep"))
            return;
        using var lab = new FakeGame();
        var real = Path.Combine(Path.GetTempPath(), "MistriaTogether.Relay.Tests", "not-the-lab-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(real);
        try
        {
            Assert.False(GameProcess.Running(real));
            Assert.False(new GameProbe(real, () => real).Running());
        }
        finally { Directory.Delete(real); }
    }

    [Fact]
    public void AGameFromTheGameFolderIsTheGame()
    {
        if (!OperatingSystem.IsLinux() || !File.Exists("/usr/bin/sleep"))
            return;
        using var game = new FakeGame();
        Assert.True(GameProcess.Running(game.Dir));
        Assert.True(new GameProbe(game.Dir, () => game.Dir).Running());
    }

    [Fact]
    public void WithoutAGameFolderTheNameDecides()
    {
        if (!OperatingSystem.IsLinux() || !File.Exists("/usr/bin/sleep"))
            return;
        using var game = new FakeGame();
        Assert.True(GameProcess.Running(null)); // nothing to compare with: better wait for it than update under a running game
    }
}
