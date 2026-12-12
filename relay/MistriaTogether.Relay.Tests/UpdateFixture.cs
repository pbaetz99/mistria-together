using System.Buffers.Binary;
using System.Text;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

/// <summary>Throwaway keys and a temp tree for the update tests. The real signing key is never used here.</summary>
public sealed class UpdateFixture : IDisposable
{
    public const string MomiFile = "MOMI.exe";
    public readonly string Root = Path.Combine(Path.GetTempPath(), "MistriaTogether.Relay.Tests", Guid.NewGuid().ToString("N"));
    public readonly byte[] Seed = new byte[32];
    public readonly byte[] PublicKey;
    public readonly byte[] OtherSeed = new byte[32];
    public readonly byte[] OtherPublic;

    public UpdateFixture()
    {
        Directory.CreateDirectory(Root);
        System.Security.Cryptography.RandomNumberGenerator.Fill(Seed);
        System.Security.Cryptography.RandomNumberGenerator.Fill(OtherSeed);
        PublicKey = UpdateKeys.PublicOf(Seed);
        OtherPublic = UpdateKeys.PublicOf(OtherSeed);
    }

    public string Dir(string name)
    {
        var path = Path.Combine(Root, name);
        Directory.CreateDirectory(path);
        return path;
    }

    public BundleMomi Momi { get; } = new("1.0", MomiFile, "https://github.com/example/momi/releases/download/1.0/MOMI.exe", new string('a', 64));

    /// <summary>A mod folder with manifest.json (name Multiplayer) and a payload file of the given size.</summary>
    public string MakeMod(string name, string version, int payloadBytes = 2000, int salt = 0)
    {
        var dir = Dir(name);
        File.WriteAllText(Path.Combine(dir, "manifest.json"), $"{{\"name\":\"Multiplayer\",\"version\":\"{version}\"}}");
        Directory.CreateDirectory(Path.Combine(dir, "gml"));
        var payload = new byte[payloadBytes];
        new Random(salt + payloadBytes).NextBytes(payload);
        File.WriteAllBytes(Path.Combine(dir, "gml", "code.gml"), payload);
        return dir;
    }

    public string MakeExe(string name, string content = "relay-exe")
    {
        var path = Path.Combine(Root, name);
        File.WriteAllText(path, content);
        return path;
    }

    /// <summary>Packs a bundle with this fixture's key (or another seed).</summary>
    public string Pack(string modDir, string relayExe, long seq, string version, string? outPath = null, bool dryRun = false, string? windowed = null,
        byte[]? seed = null, BundleMomi? momi = null, bool newNames = false)
    {
        outPath ??= Path.Combine(Root, $"bundle-{seq}-{Guid.NewGuid():N}.mmpu");
        UpdateBundle.Pack(seed ?? Seed, modDir, relayExe, windowed, seq, version, "abc1234", dryRun, momi ?? Momi, outPath, newNames: newNames);
        return outPath;
    }

    /// <summary>A bundle of mod version <paramref name="version"/> at <paramref name="seq"/>, with a unique mod so its id is unique.</summary>
    public string QuickBundle(long seq, string version = "9.0.0", int payloadBytes = 2000, bool dryRun = false, string? windowed = null, byte[]? seed = null)
    {
        var mod = MakeMod($"mod-{seq}-{Guid.NewGuid():N}", version, payloadBytes, (int)seq);
        return Pack(mod, MakeExe($"exe-{seq}-{Guid.NewGuid():N}.exe", $"new-relay-{seq}"), seq, version, dryRun: dryRun, windowed: windowed, seed: seed);
    }

    /// <summary>A minimal PE file in subsystem 2 (Windows GUI), enough for MakeWindowed.</summary>
    public string MakeFakePe(string name, ushort subsystem = 2)
    {
        var bytes = new byte[0x200];
        bytes[0] = (byte)'M';
        bytes[1] = (byte)'Z';
        const int pe = 0x80;
        BinaryPrimitives.WriteInt32LittleEndian(bytes.AsSpan(0x3C), pe);
        Encoding.ASCII.GetBytes("PE").CopyTo(bytes, pe);
        BinaryPrimitives.WriteUInt16LittleEndian(bytes.AsSpan(pe + 24), 0x20b);
        BinaryPrimitives.WriteUInt16LittleEndian(bytes.AsSpan(pe + 24 + 68), subsystem);
        var path = Path.Combine(Root, name);
        File.WriteAllBytes(path, bytes);
        return path;
    }

    public void Dispose()
    {
        try { Directory.Delete(Root, recursive: true); } catch { }
    }
}

sealed class FakeClock
{
    public DateTime Now { get; private set; } = new(2026, 12, 6, 12, 0, 0, DateTimeKind.Utc);
    public DateTime Read() => Now;
    public void Advance(TimeSpan span) => Now += span;
}

sealed class FakeProbe(Func<bool>? running = null) : IGameProbe
{
    public bool Value;
    public int Calls;
    public bool Running()
    {
        Calls++;
        return Value || (running?.Invoke() ?? false);
    }
}

/// <summary>A MOMI that records what it was asked and answers as told. <see cref="OnRun"/> can look at the world while MOMI "runs".</summary>
sealed class FakeMomi : IMomiRunner
{
    public bool Ready = true;
    public string? DownloadResult, RunResult;
    public int Downloads, Runs;
    public BundleMomi? RanWith;
    public string? RanIn;
    public Action<string>? OnRun;
    public bool IsReady(BundleMomi momi) => Ready;

    public Task<string?> DownloadAsync(BundleMomi momi, CancellationToken ct)
    {
        Downloads++;
        if (DownloadResult is null)
            Ready = true;
        return Task.FromResult(DownloadResult);
    }

    public Task<string?> RunAsync(BundleMomi momi, string gameDir, string logFile, CancellationToken ct)
    {
        Runs++;
        (RanWith, RanIn) = (momi, gameDir);
        OnRun?.Invoke(gameDir);
        return Task.FromResult(RunResult);
    }
}

/// <summary>Real renames, except where told to fail: by call number.</summary>
sealed class FlakySwap : IFileSwap
{
    public int FailOnCall = -1, CrashOnCall = -1;
    int _calls;
    public int Calls => _calls;

    public void Move(string from, string to)
    {
        _calls++;
        if (_calls == CrashOnCall)
            throw new InvalidOperationException("simulated: the process died here");
        if (_calls == FailOnCall)
            throw new IOException("simulated: file is in use");
        if (Directory.Exists(from))
            Directory.Move(from, to);
        else
            File.Move(from, to);
    }
}

/// <summary>Packets from one transfer to the other, queued so no transfer holds its lock while the other one works.</summary>
sealed class QueueLink : IUpdateLink
{
    public readonly Queue<byte[]> Packets = new();
    public Func<byte[], bool>? Drop;
    public bool Refuse;
    public readonly List<byte[]> Sent = [];

    public Task<bool> SendAsync(IReadOnlyList<byte[]> packets, CancellationToken ct)
    {
        if (Refuse)
            return Task.FromResult(false);
        foreach (var packet in packets)
        {
            Sent.Add(packet);
            if (Drop?.Invoke(packet) != true)
                Packets.Enqueue(packet);
        }
        return Task.FromResult(true);
    }

    public async Task DeliverAsync(UpdateTransfer to, CancellationToken ct = default)
    {
        while (Packets.TryDequeue(out var bytes))
        {
            if (!RelayPacketCodec.TryDecode(bytes, out var packet))
                continue;
            if (packet.Kind == RelayPacketKind.UpdateChunk)
                await to.OnChunkAsync(packet, ct);
            else if (packet.Kind == RelayPacketKind.Json && RelayMessageParser.Parse(Encoding.UTF8.GetString(packet.Data)) is IUpdateControl control)
                await to.OnControlAsync(control, ct);
        }
    }
}
