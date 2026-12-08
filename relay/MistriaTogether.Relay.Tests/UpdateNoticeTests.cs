using System.Text.Json.Nodes;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

sealed class FakeDesktop : IDesktopNotice
{
    public readonly List<string> Calls = [];
    public void Show(string text, bool progress = false) => Calls.Add((progress ? "progress: " : "show: ") + text);
    public void CloseProgress() => Calls.Add("close");
}

public sealed class UpdateNoticeTests
{
    [Fact]
    public async Task AnInstallShowsBusyThenClosesItAndLeavesInstalledToTheNewRelay()
    {
        using var rig = new InstallRig();
        var desktop = new FakeDesktop();
        rig.Store.StatusWritten = new UpdateNotice(desktop, rig.Game.Running).OnStatus;

        var outcome = await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        Assert.Equal(InstallResult.Installed, outcome.Result);
        Assert.Equal(["progress: " + UpdateNotice.Busy, "close"], desktop.Calls);
    }

    [Fact]
    public async Task AFailedInstallClosesBusyAndSaysItDidNotWork()
    {
        using var rig = new InstallRig();
        rig.Momi.RunResult = "MOMI broke";
        var desktop = new FakeDesktop();
        rig.Store.StatusWritten = new UpdateNotice(desktop, rig.Game.Running).OnStatus;

        var outcome = await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        Assert.Equal(["progress: " + UpdateNotice.Busy, "close", "show: " + UpdateNotice.Failed], desktop.Calls);
    }

    [Fact]
    public void RetriesOfAFailedVersionShowTheFailureOnceAndNoBusyAgain()
    {
        var desktop = new FakeDesktop();
        var notice = new UpdateNotice(desktop, () => false);

        notice.OnStatus("installing", "2.0.0");
        notice.OnStatus("failed", "2.0.0");
        notice.OnStatus("installing", "2.0.0");
        notice.OnStatus("failed", "2.0.0");

        Assert.Equal(["progress: " + UpdateNotice.Busy, "close", "show: " + UpdateNotice.Failed], desktop.Calls);
    }

    [Fact]
    public void AFailureBeforeTheInstallStartedShowsNothing()
    {
        var desktop = new FakeDesktop();
        var notice = new UpdateNotice(desktop, () => false);

        notice.OnStatus("staged", "2.0.0");
        notice.OnStatus("failed", "2.0.0");

        Assert.Empty(desktop.Calls);
    }

    [Fact]
    public void AnInstallPutOffBecauseTheGameStartedOnlyClosesBusy()
    {
        var desktop = new FakeDesktop();
        var running = false;
        var notice = new UpdateNotice(desktop, () => running);

        notice.OnStatus("installing", "2.0.0");
        running = true;
        notice.OnStatus("staged", "2.0.0");

        Assert.Equal(["progress: " + UpdateNotice.Busy, "close"], desktop.Calls);
    }

    [Fact]
    public void NoWindowWhileTheGameRuns()
    {
        var desktop = new FakeDesktop();
        var notice = new UpdateNotice(desktop, () => true);

        notice.OnStatus("installing", "2.0.0");
        notice.OnStatus("failed", "2.0.0");
        notice.OnRestarted(new JsonObject { ["state"] = "installed", ["version"] = "2.0.0" });

        Assert.Equal(["close"], desktop.Calls);
    }

    [Theory]
    [InlineData("installed", "show: Update installed (version 2.0.0). You can play again.")]
    [InlineData("failed", "show: " + UpdateNotice.Failed)]
    [InlineData("staged", null)]
    public void TheRestartedRelayTellsHowItEnded(string state, string? expected)
    {
        var desktop = new FakeDesktop();

        new UpdateNotice(desktop, () => false).OnRestarted(new JsonObject { ["state"] = state, ["version"] = "2.0.0" });

        Assert.Equal(expected is null ? [] : [expected], desktop.Calls);
    }

    [Fact]
    public void TheRestartedRelayIsQuietWithoutAStatusFile() =>
        new UpdateNotice(new FakeDesktop(), () => false).OnRestarted(null);

    [Fact]
    public void TheBoxIsAskedForForegroundAndTopmost()
    {
        Assert.Equal(0x10000u, UpdateNotice.BoxFlags & 0x10000u); // MB_SETFOREGROUND
        Assert.Equal(0x40000u, UpdateNotice.BoxFlags & 0x40000u); // MB_TOPMOST
        Assert.Equal(0x40u, UpdateNotice.BoxFlags & 0xF0u);       // information icon
    }
}
