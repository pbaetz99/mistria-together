using System.Diagnostics;
using MistriaTogether.Relay.FileSystem;

namespace MistriaTogether.Relay.Tests;

public sealed class OutFileWatcherTests : IDisposable
{
    readonly string _directory = Path.Combine(Path.GetTempPath(), "MistriaTogether.Relay.Tests", Guid.NewGuid().ToString("N"));

    public OutFileWatcherTests() => Directory.CreateDirectory(_directory);

    [Fact]
    public async Task WriteWakesTheWaitBeforeTheTimeLimit()
    {
        var path = Path.Combine(_directory, "out.json");
        using var watcher = new OutFileWatcher(path);
        Assert.True(watcher.Watching);
        var wait = watcher.WaitAsync(false, CancellationToken.None);

        await File.WriteAllTextAsync(path, "{}");

        // far above the 100 ms net: a pass here means the watcher woke it, not the timeout
        Assert.True(await wait.WaitAsync(TimeSpan.FromSeconds(5)));
    }

    [Fact]
    public async Task WaitReturnsFalseAfterTheNetWhenNothingChanged()
    {
        using var watcher = new OutFileWatcher(Path.Combine(_directory, "out.json"));
        var clock = Stopwatch.StartNew();

        var signalled = await watcher.WaitAsync(false, CancellationToken.None);

        Assert.False(signalled);
        Assert.InRange(clock.ElapsedMilliseconds, OutFileWatcher.FallbackMs - 20, 2000);
    }

    [Fact]
    public async Task ThrottledPeersKeepTheShortStep()
    {
        using var watcher = new OutFileWatcher(Path.Combine(_directory, "out.json"));
        var clock = Stopwatch.StartNew();

        await watcher.WaitAsync(true, CancellationToken.None);

        Assert.InRange(clock.ElapsedMilliseconds, OutFileWatcher.PollMs - 20, OutFileWatcher.FallbackMs + 400);
    }

    [Fact]
    public async Task ManySignalsAreOneWakeUp()
    {
        using var watcher = new OutFileWatcher(Path.Combine(_directory, "out.json"));
        watcher.Signal();
        watcher.Signal();
        watcher.Signal();

        Assert.True(await watcher.WaitAsync(false, CancellationToken.None));
        Assert.False(await watcher.WaitAsync(false, CancellationToken.None));
    }

    [Fact]
    public async Task MissingFolderFallsBackToPolling()
    {
        using var watcher = new OutFileWatcher(Path.Combine(_directory, "nope", "out.json"));

        Assert.False(watcher.Watching);
        Assert.False(await watcher.WaitAsync(false, CancellationToken.None));
    }

    [Fact]
    public async Task CancelEndsTheWait()
    {
        using var watcher = new OutFileWatcher(Path.Combine(_directory, "out.json"));
        using var cts = new CancellationTokenSource();
        var wait = watcher.WaitAsync(false, cts.Token);

        await cts.CancelAsync();

        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => wait);
    }

    public void Dispose()
    {
        try { Directory.Delete(_directory, true); } catch { }
    }
}
