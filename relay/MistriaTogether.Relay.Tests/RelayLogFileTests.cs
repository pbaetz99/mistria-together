using MistriaTogether.Relay.Logging;

namespace MistriaTogether.Relay.Tests;

public sealed class RelayLogFileTests : IDisposable
{
    readonly string dir = Path.Combine(Path.GetTempPath(), "momi-relaylog-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        try { Directory.Delete(dir, true); } catch { }
    }

    [Fact]
    public void AppendsLinesAndCreatesTheDirectory()
    {
        var path = Path.Combine(dir, "sub", "relay.log");
        var log = new RelayLogFile(path);

        log.Append("one");
        log.Append("two");

        Assert.Equal(new[] { "one", "two" }, File.ReadAllLines(path));
    }

    [Fact]
    public void RollsToDotOneAndKeepsOnlyOneOldFile()
    {
        var path = Path.Combine(dir, "relay.log");
        var log = new RelayLogFile(path, maxBytes: 100);

        for (int i = 0; i < 40; i++)
            log.Append($"line {i:D3} xxxxxxxxxxxxxxxxxxxx");

        Assert.True(File.Exists(path + ".1"));
        Assert.False(File.Exists(path + ".2"));
        Assert.True(new FileInfo(path).Length < 200);
        Assert.Contains("line 039", File.ReadAllText(path));
        Assert.DoesNotContain("line 000", File.ReadAllText(path) + File.ReadAllText(path + ".1"));
    }

    [Fact]
    public void NeverThrowsWhenTheFileIsLockedExclusively()
    {
        var path = Path.Combine(dir, "relay.log");
        Directory.CreateDirectory(dir);
        using var held = new FileStream(path, FileMode.Create, FileAccess.ReadWrite, FileShare.None);
        var log = new RelayLogFile(path);

        var ex = Record.Exception(() => log.Append("lost"));

        Assert.Null(ex);
    }

    [Fact]
    public void NeverThrowsWhenThePathIsUnusable()
    {
        Directory.CreateDirectory(dir);
        var blocker = Path.Combine(dir, "blocker");
        File.WriteAllText(blocker, "a file where a directory is needed");
        var log = new RelayLogFile(Path.Combine(blocker, "relay.log"));

        var ex = Record.Exception(() => log.Append("lost"));

        Assert.Null(ex);
    }

    [Fact]
    public void KeepsWritingButStaysBoundedWhenTheRollCannotHappen()
    {
        var path = Path.Combine(dir, "relay.log");
        Directory.CreateDirectory(Path.Combine(dir, "relay.log.1"));
        File.WriteAllText(Path.Combine(dir, "relay.log.1", "x"), "a non-empty directory cannot be replaced by a file");
        var log = new RelayLogFile(path, maxBytes: 100);

        var ex = Record.Exception(() => { for (int i = 0; i < 40; i++) log.Append($"line {i:D3} xxxxxxxxxxxxxxxxxxxx"); });

        Assert.Null(ex);
        Assert.InRange(new FileInfo(path).Length, 100, 200 + 40);
    }
}
