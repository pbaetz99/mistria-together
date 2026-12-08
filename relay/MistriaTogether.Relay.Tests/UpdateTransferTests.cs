using System.Text;
using System.Text.Json.Nodes;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

/// <summary>Two transfers (A offers, B fetches) joined by queues, on a clock the test moves.</summary>
sealed class TransferPair : IDisposable
{
    public readonly UpdateFixture F = new();
    public readonly FakeClock Clock = new();
    public readonly UpdateStore StoreA, StoreB;
    public readonly OfferSource Source;
    public readonly List<string> LogA = [], LogB = [];
    public readonly List<(DateTime At, UpdateGet Get)> Gets = [];
    public QueueLink AToB = new(), BToA = new();
    public UpdateTransfer A = null!, B = null!;
    public bool BoundA = true, BoundB = true, BusyB;
    public Func<string, long>? FreeB;
    readonly byte[]? _keyA, _keyB;
    int _seenGets;

    public TransferPair(bool aTrustsForger = false, bool keyBNull = false)
    {
        StoreA = new UpdateStore(F.Dir("a"));
        StoreB = new UpdateStore(F.Dir("b"));
        _keyA = aTrustsForger ? F.OtherPublic : F.PublicKey;
        _keyB = keyBNull ? null : F.PublicKey;
        Source = new OfferSource(StoreA, _keyA, Clock.Read);
        Connect();
    }

    /// <summary>A new session on both sides (new transfers, empty queues); stores and the offer source stay.</summary>
    public void Connect()
    {
        B?.Close();
        AToB = new QueueLink();
        BToA = new QueueLink();
        A = new UpdateTransfer(StoreA, Source, _keyA, AToB, () => BoundA, null, Clock.Read, LogA.Add);
        B = new UpdateTransfer(StoreB, new OfferSource(StoreB, _keyB, Clock.Read), _keyB, BToA, () => BoundB, () => BusyB, Clock.Read, LogB.Add, FreeB);
        _seenGets = 0;
    }

    public void Offer(string bundle)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(StoreA.OfferFile)!);
        File.Copy(bundle, StoreA.OfferFile, overwrite: true);
    }

    public async Task StepAsync(TimeSpan? by = null)
    {
        Clock.Advance(by ?? TimeSpan.FromMilliseconds(150));
        await A.TickAsync(default);
        await B.TickAsync(default);
        await BToA.DeliverAsync(A);
        for (; _seenGets < BToA.Sent.Count; _seenGets++)
            if (RelayPacketCodec.TryDecode(BToA.Sent[_seenGets], out var p) && p.Kind == RelayPacketKind.Json &&
                RelayMessageParser.Parse(Encoding.UTF8.GetString(p.Data)) is UpdateGet get)
                Gets.Add((Clock.Now, get));
        await AToB.DeliverAsync(B);
    }

    public async Task RunUntilAsync(Func<bool> done, int maxSteps = 3000)
    {
        for (var i = 0; i < maxSteps && !done(); i++)
            await StepAsync();
    }

    public int ChunksSent => AToB.Sent.Count(p => p[0] == (byte)RelayPacketKind.UpdateChunk);

    public void Dispose()
    {
        B.Close();
        F.Dispose();
    }
}

public sealed class UpdateTransferTests
{
    const int Big = 300_000;

    [Fact]
    public async Task BundleIsOfferedFetchedInWindowsAndStaged()
    {
        using var t = new TransferPair();
        var bundle = t.F.QuickBundle(4, "4.0.0", Big);
        t.Offer(bundle);

        await t.RunUntilAsync(() => t.StoreB.Staged is not null);

        var staged = t.StoreB.Staged;
        Assert.NotNull(staged);
        Assert.Equal(UpdateBundle.HashFile(bundle), staged!.Id);
        Assert.Equal(4, staged.Seq);
        Assert.Equal(File.ReadAllBytes(bundle), File.ReadAllBytes(t.StoreB.StagedBundle(staged.Id)));
        Assert.False(File.Exists(t.StoreB.IncomingPart(staged.Id)));
        Assert.False(t.B.Downloading);
        var status = JsonNode.Parse(File.ReadAllText(Path.Combine(t.StoreB.Root, "..", "mp_update.json")))!;
        Assert.Equal("staged", status["state"]!.GetValue<string>());
        Assert.Equal(4, status["seq"]!.GetValue<int>());
    }

    [Fact]
    public async Task TheHostLogsThePartnersProgressOncePerQuarter()
    {
        using var t = new TransferPair();
        t.Offer(t.F.QuickBundle(4, "4.0.0", Big));

        await t.RunUntilAsync(() => t.StoreB.Staged is not null);
        for (var i = 0; i < 50; i++)
            await t.StepAsync();

        var progress = t.LogA.Where(l => l.Contains("partner has fetched")).ToList();
        Assert.Equal(new[] { 25, 50, 75, 100 }.Select(p => $"[UPDATE] partner has fetched {p} % of seq 4 (4.0.0)"), progress);
    }

    [Fact]
    public async Task AFullDiskStopsTheDownloadBeforeItStartsAndTheNextSessionTriesAgain()
    {
        using var t = new TransferPair { FreeB = _ => 1_000_000 };
        t.Connect();
        t.Offer(t.F.QuickBundle(4, "4.0.0", Big));

        await t.RunUntilAsync(() => t.LogB.Any(l => l.Contains("free disk space")), 300);

        Assert.Contains(t.LogB, l => l.Contains("not enough free disk space"));
        Assert.Empty(t.Gets);
        Assert.False(t.B.Downloading);
        Assert.Null(t.StoreB.Staged);
        Assert.Equal(0, t.StoreB.Attempts(UpdateBundle.HashFile(t.StoreA.OfferFile)));   // not the bundle's fault

        t.FreeB = _ => long.MaxValue;
        t.Connect();
        await t.RunUntilAsync(() => t.StoreB.Staged is not null);
        Assert.NotNull(t.StoreB.Staged);
    }

    [Fact]
    public async Task RequestsAreWindowsOf32PiecesAtLeast100MsApart()
    {
        using var t = new TransferPair();
        t.Offer(t.F.QuickBundle(4, "4.0.0", Big));

        await t.RunUntilAsync(() => t.StoreB.Staged is not null);

        Assert.True(t.Gets.Count >= 10);
        Assert.All(t.Gets, g => Assert.InRange(g.Get.Count, 1, RelayLimits.UpdateWindowChunks));
        for (var i = 1; i < t.Gets.Count; i++)
            Assert.True(t.Gets[i].At - t.Gets[i - 1].At >= RelayLimits.UpdateRequestMinInterval);
        Assert.Equal(Enumerable.Range(0, t.Gets.Count).Select(i => i * RelayLimits.UpdateWindowChunks).Take(t.Gets.Count - 1),
            t.Gets.Take(t.Gets.Count - 1).Select(g => g.Get.From));
    }

    [Fact]
    public async Task NothingIsRequestedBeforeTheStartDelayOrWhileUnboundOrDuringASnapshot()
    {
        using var t = new TransferPair();
        t.Offer(t.F.QuickBundle(4, "4.0.0", 5000));
        t.BusyB = true;

        for (var i = 0; i < 150; i++)   // 22 s, but the snapshot runs
            await t.StepAsync();
        Assert.Empty(t.Gets);

        t.BusyB = false;
        t.BoundB = false;
        await t.StepAsync();
        Assert.Empty(t.Gets);

        t.BoundB = true;
        await t.StepAsync();
        Assert.NotEmpty(t.Gets);
    }

    [Fact]
    public async Task NothingIsRequestedBeforeFifteenSecondsAfterConnect()
    {
        using var t = new TransferPair();
        t.Offer(t.F.QuickBundle(4, "4.0.0", 5000));

        for (var i = 0; i < 90; i++)   // 13.5 s
            await t.StepAsync();
        Assert.Empty(t.Gets);

        for (var i = 0; i < 20; i++)
            await t.StepAsync();
        Assert.NotEmpty(t.Gets);
    }

    [Fact]
    public async Task LostPiecesAreAskedForAgainAfterTwentySeconds()
    {
        using var t = new TransferPair();
        var start = t.Clock.Now;
        t.AToB.Drop = p => p[0] == (byte)RelayPacketKind.UpdateChunk && RelayPacketCodec.TryDecode(p, out var pk) &&
            RelayPacketCodec.TryDecodeUpdateChunk(pk, out var c) && c.Index >= 40 && t.Clock.Now - start < TimeSpan.FromSeconds(50);
        t.Offer(t.F.QuickBundle(4, "4.0.0", Big));

        await t.RunUntilAsync(() => t.StoreB.Staged is not null);

        Assert.NotNull(t.StoreB.Staged);
        Assert.Contains(t.Gets, g => g.Get.From == 40);          // asked again exactly where it stopped
        Assert.Contains(t.LogB, l => l.Contains("asking again for piece 40"));
    }

    [Fact]
    public async Task ADroppedSessionResumesFromThePartFile()
    {
        using var t = new TransferPair();
        var bundle = t.F.QuickBundle(4, "4.0.0", Big);
        t.Offer(bundle);
        await t.RunUntilAsync(() => t.Gets.Count >= 5);
        Assert.Null(t.StoreB.Staged);
        var id = UpdateBundle.HashFile(bundle);
        var partBefore = new FileInfo(t.StoreB.IncomingPart(id)).Length;
        Assert.True(partBefore > 0);

        t.Connect();                                    // the connection broke, a new session starts
        t.Gets.Clear();
        await t.RunUntilAsync(() => t.StoreB.Staged is not null);

        Assert.Contains(t.LogB, l => l.Contains("resuming at piece"));
        Assert.True(t.Gets[0].Get.From > 0);
        Assert.True(t.Gets[0].Get.From * 900L <= partBefore);
        Assert.Equal(File.ReadAllBytes(bundle), File.ReadAllBytes(t.StoreB.StagedBundle(id)));
    }

    [Fact]
    public async Task APartLongerThanTheOfferIsStartedAgain()
    {
        using var t = new TransferPair();
        var bundle = t.F.QuickBundle(4, "4.0.0", 5000);
        t.Offer(bundle);
        var id = UpdateBundle.HashFile(bundle);
        Directory.CreateDirectory(t.StoreB.IncomingDir);
        File.WriteAllBytes(t.StoreB.IncomingPart(id), new byte[new FileInfo(bundle).Length + 10]);

        await t.RunUntilAsync(() => t.StoreB.Staged is not null);

        Assert.Equal(File.ReadAllBytes(bundle), File.ReadAllBytes(t.StoreB.StagedBundle(id)));
    }

    [Fact]
    public async Task APartThatIsAlreadyCompleteIsVerifiedAndStagedWithoutAnyRequest()
    {
        using var t = new TransferPair();
        var bundle = t.F.QuickBundle(4, "4.0.0", 5000);
        t.Offer(bundle);
        var id = UpdateBundle.HashFile(bundle);
        Directory.CreateDirectory(t.StoreB.IncomingDir);
        File.Copy(bundle, t.StoreB.IncomingPart(id));

        await t.RunUntilAsync(() => t.StoreB.Staged is not null);

        Assert.NotNull(t.StoreB.Staged);
        Assert.Empty(t.Gets);
    }

    [Fact]
    public async Task WhenThePartnerWithdrawsTheBundleTheDownloadStopsWithoutCountingAsAFailure()
    {
        using var t = new TransferPair();
        var bundle = t.F.QuickBundle(4, "4.0.0", Big);
        t.Offer(bundle);
        await t.RunUntilAsync(() => t.Gets.Count >= 3);
        Assert.True(t.B.Downloading);

        File.Delete(t.StoreA.OfferFile);
        await t.RunUntilAsync(() => !t.B.Downloading, 100);

        var id = UpdateBundle.HashFile(bundle);
        Assert.False(t.B.Downloading);
        Assert.False(File.Exists(t.StoreB.IncomingPart(id)));
        Assert.Equal(0, t.StoreB.Attempts(id));
        Assert.Null(t.StoreB.Staged);
    }

    [Fact]
    public async Task ABundleReplacedWhileItIsServedIsAnnouncedAsGone()
    {
        using var t = new TransferPair();
        var first = t.F.QuickBundle(4, "4.0.0", Big);
        t.Offer(first);
        await t.RunUntilAsync(() => t.Gets.Count >= 2);

        t.Offer(t.F.QuickBundle(5, "5.0.0", Big));    // new file under the same name, before A looked again
        await t.RunUntilAsync(() => t.StoreB.Staged is not null, 4000);

        Assert.Equal(5, t.StoreB.Staged!.Seq);
    }

    [Fact]
    public async Task APieceNobodyAskedForIsDropped()
    {
        using var t = new TransferPair();
        var chunk = RelayPacketCodec.EncodeUpdateChunk(new string('a', 64), 0, new byte[900]);
        RelayPacketCodec.TryDecode(chunk, out var packet);

        await t.B.OnChunkAsync(packet, default);

        Assert.False(t.B.Downloading);
        Assert.False(Directory.Exists(t.StoreB.IncomingDir) && Directory.EnumerateFileSystemEntries(t.StoreB.IncomingDir).Any());
    }

    [Fact]
    public async Task PiecesOutOfOrderOrOfTheWrongSizeOrOfAnotherBundleAreDropped()
    {
        using var t = new TransferPair();
        var bundle = t.F.QuickBundle(4, "4.0.0", Big);
        t.Offer(bundle);
        var id = UpdateBundle.HashFile(bundle);
        await t.RunUntilAsync(() => t.Gets.Count >= 1);
        var len = () => new FileInfo(t.StoreB.IncomingPart(id)).Length;
        t.AToB.Packets.Clear();
        var before = len();

        async Task Inject(byte[] bytes)
        {
            RelayPacketCodec.TryDecode(bytes, out var p);
            await t.B.OnChunkAsync(p, default);
        }

        await Inject(RelayPacketCodec.EncodeUpdateChunk(id, 5, new byte[900]));                  // wrong index
        await Inject(RelayPacketCodec.EncodeUpdateChunk(id, 0, new byte[899]));                  // wrong size
        await Inject(RelayPacketCodec.EncodeUpdateChunk(new string('b', 64), 0, new byte[900])); // another bundle
        Assert.Equal(before, len());
    }

    // A trusts the forger's key and so offers a bundle B does not accept.
    [Fact]
    public async Task ABundleSignedWithAnotherKeyIsAbortedAfterTheFirstWindow()
    {
        using var t = new TransferPair(aTrustsForger: true);
        var forged = t.F.QuickBundle(4, "4.0.0", Big, seed: t.F.OtherSeed);
        t.Offer(forged);
        var id = UpdateBundle.HashFile(forged);

        await t.RunUntilAsync(() => t.StoreB.Attempts(id) > 0, 600);

        Assert.Equal(1, t.StoreB.Attempts(id));
        Assert.True(t.ChunksSent <= RelayLimits.UpdateWindowChunks);
        Assert.Null(t.StoreB.Staged);
        Assert.False(File.Exists(t.StoreB.IncomingPart(id)));
        Assert.Contains(t.LogB, l => l.Contains("signature does not match"));
    }

    [Fact]
    public async Task ASmallBundleWithTheRightHashButAWrongSignatureIsRefusedAtTheEnd()
    {
        using var t = new TransferPair(aTrustsForger: true);
        var forged = t.F.QuickBundle(4, "4.0.0", 800, seed: t.F.OtherSeed);
        t.Offer(forged);
        var id = UpdateBundle.HashFile(forged);

        await t.RunUntilAsync(() => t.StoreB.Attempts(id) > 0, 600);

        Assert.Equal(1, t.StoreB.Attempts(id));
        Assert.Null(t.StoreB.Staged);
        Assert.Contains(t.LogB, l => l.Contains("signature does not match"));
    }

    [Fact]
    public async Task ABundleChangedInTransitDoesNotMatchItsId()
    {
        using var t = new TransferPair();
        var bundle = t.F.QuickBundle(4, "4.0.0", 5000);
        t.Offer(bundle);
        await t.A.TickAsync(default);                 // A reads and verifies the bundle
        t.Source.Refresh(force: true);
        var stamp = File.GetLastWriteTimeUtc(t.StoreA.OfferFile);
        var bytes = File.ReadAllBytes(t.StoreA.OfferFile);
        bytes[^1] ^= 1;                                // same length, same time: A cannot tell
        File.WriteAllBytes(t.StoreA.OfferFile, bytes);
        File.SetLastWriteTimeUtc(t.StoreA.OfferFile, stamp);
        var id = UpdateBundle.HashFile(bundle);

        await t.RunUntilAsync(() => t.StoreB.Attempts(id) > 0, 600);

        Assert.Equal(1, t.StoreB.Attempts(id));
        Assert.Null(t.StoreB.Staged);
        Assert.Contains(t.LogB, l => l.Contains("does not match its id"));
    }

    [Fact]
    public async Task AFailedBundleIsGivenUpAfterThreeSessions()
    {
        using var t = new TransferPair(aTrustsForger: true);
        var forged = t.F.QuickBundle(4, "4.0.0", 800, seed: t.F.OtherSeed);
        t.Offer(forged);
        var id = UpdateBundle.HashFile(forged);

        for (var session = 1; session <= RelayLimits.MaxUpdateAttempts; session++)
        {
            t.Connect();
            await t.RunUntilAsync(() => t.StoreB.Attempts(id) >= session, 600);
            Assert.Equal(session, t.StoreB.Attempts(id));
        }
        t.Connect();
        t.Gets.Clear();
        for (var i = 0; i < 200; i++)
            await t.StepAsync();

        Assert.Empty(t.Gets);
        Assert.Contains(t.LogB, l => l.Contains("failed 3 times"));
    }

    [Fact]
    public async Task OffersNotNewerThanInstalledOrStagedAreIgnored()
    {
        using var t = new TransferPair();
        t.StoreB.SetInstalled(new InstalledUpdate(5, "5.0.0", "x"));
        t.Offer(t.F.QuickBundle(5, "5.0.0", 3000));

        for (var i = 0; i < 200; i++)
            await t.StepAsync();
        Assert.Empty(t.Gets);

        t.Offer(t.F.QuickBundle(4, "4.0.0", 3000));
        for (var i = 0; i < 100; i++)
            await t.StepAsync();
        Assert.Empty(t.Gets);
        Assert.Contains(t.LogB, l => l.Contains("is not newer"));
    }

    [Fact]
    public async Task AStagedBundleBlocksAnEqualOffer()
    {
        using var t = new TransferPair();
        var bundle = t.F.QuickBundle(6, "6.0.0", 3000);
        t.Offer(bundle);
        await t.RunUntilAsync(() => t.StoreB.Staged is not null);
        t.Connect();
        t.Gets.Clear();

        for (var i = 0; i < 200; i++)
            await t.StepAsync();

        Assert.Empty(t.Gets);
    }

    [Fact]
    public async Task AnOfferThatLiesAboutItsSeqIsRefusedWhenTheBundleArrives()
    {
        using var t = new TransferPair();
        var bundle = t.F.QuickBundle(3, "3.0.0", 3000);
        t.Offer(bundle);
        t.StoreB.SetInstalled(new InstalledUpdate(2, "2.0.0", "x"));
        t.Source.Refresh(force: true);
        var real = t.Source.Current!;
        await t.A.TickAsync(default);
        t.AToB.Packets.Clear();
        // The partner claims seq 99 for a bundle that holds seq 3.
        await t.B.OnControlAsync(new UpdateOffer(real.Id, 99, "99.0.0", real.Size, UpdateOffer.ChunksFor(real.Size)), default);

        await t.RunUntilAsync(() => t.StoreB.Attempts(real.Id) > 0, 600);

        Assert.Equal(1, t.StoreB.Attempts(real.Id));
        Assert.Null(t.StoreB.Staged);
    }

    [Fact]
    public async Task WithoutABuiltInKeyAnOfferIsIgnored()
    {
        using var t = new TransferPair(keyBNull: true);
        t.Offer(t.F.QuickBundle(4, "4.0.0", 3000));

        for (var i = 0; i < 200; i++)
            await t.StepAsync();

        Assert.Empty(t.Gets);
        Assert.Contains(t.LogB, l => l.Contains("no update key"));
    }

    [Fact]
    public async Task APartnerThatNeverAnswersCostsNothingMoreThanOneRequestPerTwentySeconds()
    {
        using var t = new TransferPair();
        t.Offer(t.F.QuickBundle(4, "4.0.0", Big));
        t.AToB.Drop = p => p[0] == (byte)RelayPacketKind.UpdateChunk;

        for (var i = 0; i < 1000; i++)      // 150 s
            await t.StepAsync();

        Assert.InRange(t.Gets.Count, 2, 8);
    }

    // ---------------------------------------------------------------- the offering side

    [Fact]
    public async Task AnUnsignedOrForeignlySignedFileInTheOfferFolderIsNotOffered()
    {
        using var t = new TransferPair();
        Directory.CreateDirectory(Path.GetDirectoryName(t.StoreA.OfferFile)!);
        File.WriteAllBytes(t.StoreA.OfferFile, new byte[3000]);
        for (var i = 0; i < 100; i++)
            await t.StepAsync();
        Assert.Empty(t.AToB.Sent);

        t.Offer(t.F.QuickBundle(4, "4.0.0", 3000, seed: t.F.OtherSeed));
        for (var i = 0; i < 100; i++)
            await t.StepAsync();
        Assert.Empty(t.AToB.Sent);
        Assert.Null(t.Source.Current);
    }

    [Fact]
    public async Task OfferIsRepeatedWhenTheSendFailed()
    {
        using var t = new TransferPair();
        t.AToB.Refuse = true;
        t.Offer(t.F.QuickBundle(4, "4.0.0", 3000));
        for (var i = 0; i < 100; i++)
            await t.StepAsync();
        Assert.Empty(t.AToB.Sent);

        t.AToB.Refuse = false;
        await t.StepAsync();

        Assert.Single(t.AToB.Sent);
    }

    [Fact]
    public async Task NothingIsOfferedOnASessionThatIsNotBound()
    {
        using var t = new TransferPair();
        t.BoundA = false;
        t.Offer(t.F.QuickBundle(4, "4.0.0", 3000));

        for (var i = 0; i < 100; i++)
            await t.StepAsync();

        Assert.Empty(t.AToB.Sent);
    }

    [Fact]
    public async Task GetsForAnotherIdOrBeyondTheEndOrTooFastAreNotServed()
    {
        using var t = new TransferPair();
        var bundle = t.F.QuickBundle(4, "4.0.0", 20_000);
        t.Offer(bundle);
        await t.StepAsync(TimeSpan.FromSeconds(6));
        var id = t.Source.Current!.Id;
        var chunks = UpdateOffer.ChunksFor(t.Source.Current.Size);
        t.AToB.Packets.Clear();
        var sentBefore = t.AToB.Sent.Count;

        await t.A.OnControlAsync(new UpdateGet(new string('b', 64), 0, 1), default);       // other id
        await t.A.OnControlAsync(new UpdateGet(id, chunks - 1, 2), default);                // beyond the end
        Assert.Equal(sentBefore, t.AToB.Sent.Count);

        t.Clock.Advance(TimeSpan.FromSeconds(1));
        await t.A.OnControlAsync(new UpdateGet(id, 0, 3), default);                         // fine
        Assert.Equal(sentBefore + 3, t.AToB.Sent.Count);
        await t.A.OnControlAsync(new UpdateGet(id, 0, 3), default);                         // same instant: too fast
        Assert.Equal(sentBefore + 3, t.AToB.Sent.Count);
        t.Clock.Advance(TimeSpan.FromMilliseconds(100));
        await t.A.OnControlAsync(new UpdateGet(id, chunks - 1, 1), default);                // the last, short piece
        Assert.Equal(sentBefore + 4, t.AToB.Sent.Count);
    }

    [Fact]
    public async Task ARequestThatArrivesEarlyBecauseTheOneBeforeItWasDelayedIsStillServed()
    {
        // The joiner spaces its sends 100 ms apart; network jitter can bring two of them closer together at the host.
        using var t = new TransferPair();
        t.Offer(t.F.QuickBundle(4, "4.0.0", 20_000));
        await t.StepAsync(TimeSpan.FromSeconds(6));
        var id = t.Source.Current!.Id;
        var sentBefore = t.AToB.Sent.Count;

        t.Clock.Advance(TimeSpan.FromSeconds(1));
        await t.A.OnControlAsync(new UpdateGet(id, 0, 3), default);
        t.Clock.Advance(TimeSpan.FromMilliseconds(60));
        await t.A.OnControlAsync(new UpdateGet(id, 3, 3), default);
        Assert.Equal(sentBefore + 6, t.AToB.Sent.Count);

        t.Clock.Advance(TimeSpan.FromMilliseconds(10));
        await t.A.OnControlAsync(new UpdateGet(id, 6, 3), default);                         // far too fast: still refused
        Assert.Equal(sentBefore + 6, t.AToB.Sent.Count);
    }
}
