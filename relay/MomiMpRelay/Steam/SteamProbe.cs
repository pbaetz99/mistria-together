using System.Buffers.Binary;
using System.Diagnostics;

namespace MomiMpRelay.Steam;

/// <summary>
/// "MomiMpRelay steam-probe": run on both PCs, with or without the game. Starts Steam, finds the friend running the same
/// command (or the game), then the one with the lower SteamID leads: pings, one 512 KiB message, a 2 MB burst like the
/// world snapshot. Every line says OK or FAIL; the output is what a tester sends back.
/// </summary>
public static class SteamProbe
{
    const byte Hello = 0x30, Ping = 0x31, Pong = 0x32, Big = 0x33, BigAck = 0x34, Burst = 0x35, BurstAck = 0x36, Done = 0x37;
    const int BurstBytes = 2_000_000, BurstChunk = 900, Pings = 5;
    static readonly TimeSpan Patience = TimeSpan.FromMinutes(3);

    public static async Task<int> RunAsync(SteamOptions options, TextWriter console)
    {
        // The Windows build has no console window, so everything also goes to a file the tester can open and send back.
        var path = Path.Combine(Environment.CurrentDirectory, "steam-probe.txt");
        StreamWriter file;
        try
        {
            file = new StreamWriter(path) { AutoFlush = true };
        }
        catch (Exception)
        {
            path = Path.Combine(Path.GetTempPath(), "steam-probe.txt");
            file = new StreamWriter(path) { AutoFlush = true };
        }
        using var tee = new TeeWriter(console, file);
        var output = (TextWriter)tee;
        output.WriteLine($"This text is also saved as {path}");
        output.WriteLine($"Steam probe, running as app {options.AppId}. Run the same command on the other PC.");
        ISteamApi api;
        try
        {
            api = SteamworksApi.Create(SteamSetup.LibraryPath(options), options.AppId);
        }
        catch (Exception ex)
        {
            output.WriteLine($"FAIL  Steam did not start: {ex.Message}");
            output.WriteLine("RESULT: FAILED. Send this text back.");
            return 1;
        }
        using var cts = new CancellationTokenSource(Patience + TimeSpan.FromMinutes(2));
        ConsoleCancelEventHandler stop = (_, e) => { e.Cancel = true; cts.Cancel(); };
        Console.CancelKeyPress += stop;
        try
        {
            using (api)
                return await RunAsync(api, options, output, Patience, cts.Token);
        }
        finally { Console.CancelKeyPress -= stop; }
    }

    /// <summary>The probe itself, against any Steam (the tests use a fake network).</summary>
    public static async Task<int> RunAsync(ISteamApi api, SteamOptions options, TextWriter output, TimeSpan patience, CancellationToken ct)
    {
        var problems = 0;
        void Line(bool ok, string text)
        {
            output.WriteLine($"{(ok ? "OK  " : "FAIL")}  {text}");
            if (!ok)
                problems++;
        }
        void Info(string text) => output.WriteLine($"      {text}");

        Line(true, $"Steam started. You are {api.MyName} ({api.MyId}).");

        var seenHello = false;
        var inbound = new List<SteamInbound>();
        var pongs = new List<double>();
        var stopwatch = Stopwatch.StartNew();
        long bigAcked = -1;
        int burstChunks = 0, burstAckChunks = -1;
        var done = false;
        ulong partnerId = 0;
        var answeredPings = 0;

        void OnMessage(SteamInbound m)
        {
            if (m.From != partnerId || m.Data.Length == 0)
                return;
            switch (m.Data[0])
            {
                case Hello:
                    seenHello = true;
                    break;
                case Ping:
                    answeredPings++;
                    api.Send(partnerId, [Pong, .. m.Data.AsSpan(1).ToArray()]);
                    break;
                case Pong:
                    pongs.Add(stopwatch.Elapsed.TotalMilliseconds - BinaryPrimitives.ReadInt64LittleEndian(m.Data.AsSpan(1)) / 1000.0);
                    break;
                case Big:
                    api.Send(partnerId, [BigAck, .. BitConverter.GetBytes(m.Data.Length)]);
                    break;
                case BigAck:
                    bigAcked = BitConverter.ToInt32(m.Data, 1);
                    break;
                case Burst:
                    burstChunks++;
                    if (BinaryPrimitives.ReadInt32LittleEndian(m.Data.AsSpan(1)) == BinaryPrimitives.ReadInt32LittleEndian(m.Data.AsSpan(5)) - 1)
                        api.Send(partnerId, [BurstAck, .. BitConverter.GetBytes(burstChunks)]);
                    break;
                case BurstAck:
                    burstAckChunks = BitConverter.ToInt32(m.Data, 1);
                    break;
                case Done:
                    done = true;
                    break;
            }
        }
        async Task<bool> Until(Func<bool> condition, TimeSpan timeout)
        {
            var end = Environment.TickCount64 + (long)timeout.TotalMilliseconds;
            while (!ct.IsCancellationRequested)
            {
                inbound.Clear();
                api.Pump(inbound);
                foreach (var m in inbound)
                    OnMessage(m);
                if (condition())
                    return true;
                if (Environment.TickCount64 > end)
                    return false;
                await Task.Delay(2, CancellationToken.None);
            }
            return false;
        }

        // 1. the friend
        var friends = api.Friends();
        Info($"{friends.Count} Steam friends, {friends.Count(f => f.GameAppId != 0)} in a game right now.");
        foreach (var f in friends.Where(f => f.GameAppId is SteamWire.GameAppId || f.GameAppId == options.AppId).Take(5))
            Info($"playing app {f.GameAppId}: {f.Name} ({f.Id})");
        SteamFriend? partner = null;
        var lookEnd = Environment.TickCount64 + (long)patience.TotalMilliseconds;
        while (partner is null && Environment.TickCount64 < lookEnd && !ct.IsCancellationRequested)
        {
            partner = SteamFriendFinder.Pick(api.Friends(), new HashSet<uint> { SteamWire.GameAppId, options.AppId }, options.Partner);
            if (partner is null)
                await Until(() => false, TimeSpan.FromSeconds(2));
        }
        if (partner is not { } friend)
        {
            Line(false, $"No Steam friend is playing app {SteamWire.GameAppId} or {options.AppId}. Start the probe (or the game) on the other PC, and be Steam friends.");
            output.WriteLine("RESULT: FAILED. Send this text back.");
            return 1;
        }
        partnerId = friend.Id;
        Line(true, $"Friend found: {friend.Name} ({friend.Id}), playing app {friend.GameAppId}.");

        // 2. hear each other
        var heardEnd = TimeSpan.FromSeconds(60);
        var heard = false;
        var sw = Stopwatch.StartNew();
        while (!heard && sw.Elapsed < heardEnd && !ct.IsCancellationRequested)
        {
            api.Send(partnerId, [Hello]);
            heard = await Until(() => seenHello, TimeSpan.FromSeconds(1));
        }
        Info($"Steam's relay network: {api.RelayStatus}");
        if (!heard)
        {
            Line(false, "No message from the friend within 60 s (Steam sessions need both sides to run the probe, and to be friends).");
            output.WriteLine("RESULT: FAILED. Send this text back.");
            return 1;
        }
        Line(true, $"Messages arrive from {friend.Name} after {sw.Elapsed.TotalSeconds:0.0} s.");
        api.Send(partnerId, [Hello]);

        if (api.MyId > friend.Id)
        {
            // The follower answers until the leader says it is done.
            var finished = await Until(() => done, TimeSpan.FromSeconds(90));
            Line(finished, finished
                ? $"Answered {answeredPings} pings, got the big message and {burstChunks} burst packets; the other PC prints the speed."
                : "The other PC did not finish its test (it prints the details).");
            output.WriteLine(problems == 0 ? "RESULT: OK. Send this text back anyway." : "RESULT: FAILED. Send this text back.");
            return problems == 0 ? 0 : 1;
        }

        // 3. the leader's tests
        for (var i = 0; i < Pings; i++)
        {
            var sent = new byte[9];
            sent[0] = Ping;
            BinaryPrimitives.WriteInt64LittleEndian(sent.AsSpan(1), (long)(stopwatch.Elapsed.TotalMilliseconds * 1000));
            api.Send(partnerId, sent);
            await Until(() => pongs.Count > i, TimeSpan.FromSeconds(10));
        }
        Line(pongs.Count == Pings, pongs.Count == Pings
            ? $"Round trips: {pongs.Min():0} ms best, {pongs.Average():0} ms average, {pongs.Max():0} ms worst."
            : $"Only {pongs.Count} of {Pings} pings were answered.");

        var big = new byte[SteamWire.MaxMessageBytes];
        big[0] = Big;
        var bigWatch = Stopwatch.StartNew();
        var bigSent = SendWithRetry(api, partnerId, big, out var bigLimit);
        var bigOk = bigSent && await Until(() => bigAcked >= 0, TimeSpan.FromSeconds(30));
        Line(bigOk && bigAcked == big.Length, bigOk
            ? $"One {big.Length / 1024} KiB message arrived whole in {bigWatch.Elapsed.TotalSeconds:0.0} s."
            : $"The {big.Length / 1024} KiB message did not arrive ({(bigSent ? "no answer" : "Steam refused it")}).");
        if (bigLimit > 0)
            Info($"Steam's send buffer was full {bigLimit} times while sending it.");

        var chunks = (BurstBytes + BurstChunk - 1) / BurstChunk;
        var burstWatch = Stopwatch.StartNew();
        var limitHits = 0;
        var burstFine = true;
        for (var i = 0; i < chunks && burstFine && !ct.IsCancellationRequested; i++)
        {
            var packet = new byte[9 + BurstChunk];
            packet[0] = Burst;
            BinaryPrimitives.WriteInt32LittleEndian(packet.AsSpan(1), i);
            BinaryPrimitives.WriteInt32LittleEndian(packet.AsSpan(5), chunks);
            burstFine = SendWithRetry(api, partnerId, packet, out var hits);
            limitHits += hits;
        }
        var burstOk = burstFine && await Until(() => burstAckChunks >= 0, TimeSpan.FromSeconds(60));
        Line(burstOk && burstAckChunks == chunks, burstOk
            ? $"A {BurstBytes / 1000} KB burst ({chunks} packets, like the world snapshot) took {burstWatch.Elapsed.TotalSeconds:0.0} s, {BurstBytes / 1024.0 / burstWatch.Elapsed.TotalSeconds:0} KiB/s."
            : "The burst did not arrive.");
        if (limitHits > 0)
            Info($"Steam's send buffer was full {limitHits} times during the burst (the relay waits and retries).");
        api.Send(partnerId, [Done]);
        // The caller disposes the API right after this; give Done time to leave so the follower does not time out.
        await Until(() => false, TimeSpan.FromMilliseconds(1500));
        output.WriteLine(problems == 0 ? "RESULT: OK. Send this text back anyway." : "RESULT: FAILED. Send this text back.");
        return problems == 0 ? 0 : 1;
    }

    /// <summary>Sends, waiting while Steam's buffer is full (up to 20 s). Counts how often it was.</summary>
    static bool SendWithRetry(ISteamApi api, ulong to, byte[] data, out int limitHits)
    {
        limitHits = 0;
        var end = Environment.TickCount64 + 20_000;
        while (true)
        {
            switch (api.Send(to, data))
            {
                case SteamSendResult.Ok:
                    return true;
                case SteamSendResult.Failed:
                    return false;
            }
            limitHits++;
            if (Environment.TickCount64 > end)
                return false;
            Thread.Sleep(2);
        }
    }

    sealed class TeeWriter(TextWriter first, TextWriter second) : TextWriter
    {
        public override System.Text.Encoding Encoding => first.Encoding;
        public override void Write(char value)
        {
            first.Write(value);
            second.Write(value);
        }
        public override void Write(string? value)
        {
            first.Write(value);
            second.Write(value);
        }
        protected override void Dispose(bool disposing)
        {
            if (disposing)
                second.Dispose();
            base.Dispose(disposing);
        }
    }
}
