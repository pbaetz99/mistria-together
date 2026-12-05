using System.Collections.Concurrent;
using MomiMpRelay.Logging;
using MomiMpRelay.Models;
using MomiMpRelay.Networking;

namespace MomiMpRelay.Steam;

/// <summary>
/// The host's Steam door, next to UDP. A friend must prove the join code in the <see cref="SteamHandshake"/> (the code
/// itself is never sent) before anything else of theirs is looked at; a wrong code or a full session is answered with the
/// same reason as on UDP. Owns the runtime.
/// </summary>
public sealed class SteamHostListener(SteamRuntime runtime, ulong? pinnedPartner = null, Func<long>? clock = null,
    TimeSpan? idleTimeout = null) : IPeerListener
{
    const int PumpMs = 5, RecoverMs = 100, MaxMisses = 5;
    const long LockMs = 30_000;
    sealed record Pending(byte[] JoinerNonce, byte[] HostNonce, long Since);
    /// <summary>Wrong Auths in a row from one friend; at <see cref="MaxMisses"/> their Hellos go unanswered for <see cref="LockMs"/>.</summary>
    readonly record struct Misses(int Count, long LockedUntil);
    readonly Func<long> _now = clock ?? (() => Environment.TickCount64);
    readonly long _idleMs = (long)(idleTimeout ?? SteamWire.IdleTimeout).TotalMilliseconds;

    public Task RunAsync(PeerEvents events, string key, Func<bool> hasRoom, CancellationToken ct) =>
        Task.Factory.StartNew(() => Loop(events, key, hasRoom, ct), CancellationToken.None,
            TaskCreationOptions.LongRunning, TaskScheduler.Default);

    void Loop(PeerEvents events, string key, Func<bool> hasRoom, CancellationToken ct)
    {
        var peers = new ConcurrentDictionary<ulong, SteamPeer>();
        var pending = new Dictionary<ulong, Pending>(); // only the pump thread touches both
        var misses = new Dictionary<ulong, Misses>(); // at most one entry per friend
        var secret = SteamHandshake.KeyFor(key);
        var inbound = new List<SteamInbound>();
        ISteamApi? api = null;
        var noPartnerLogged = false;

        void Closed(SteamPeer peer, string why)
        {
            peers.TryRemove(new KeyValuePair<ulong, SteamPeer>(peer.Id, peer));
            events.Disconnected(peer, new PeerClosed(why, null));
        }
        bool Allowed(ISteamApi steam, ulong id) => pinnedPartner is { } pinned ? id == pinned : steam.IsFriend(id);
        void CloseAll(string why)
        {
            pending.Clear();
            foreach (var peer in peers.Values)
                peer.MarkGone(why);
        }
        void Reject(ISteamApi steam, ulong to, RejectReason why, bool log = true)
        {
            if (log)
                RelayLogger.Error($"[STEAM] Turned away {steam.NameOf(to)}: {(why == RejectReason.SessionFull ? "session is full" : "wrong join code")}.");
            steam.Send(to, SteamWire.RejectPacket(why));
        }
        void Handle(ISteamApi steam, SteamInbound message)
        {
            var data = message.Data;
            if (data.Length == 0 || !Allowed(steam, message.From))
                return;
            peers.TryGetValue(message.From, out var peer);
            switch (data[0])
            {
                case SteamWire.Hello when SteamHandshake.IsHello(data):
                    // Guessing the code online is slowed down, and a spammer costs no hashing and no log lines.
                    if (misses.TryGetValue(message.From, out var missed) && missed.LockedUntil > _now())
                    {
                        Reject(steam, message.From, RejectReason.WrongCode, log: false);
                        return;
                    }
                    // A known partner may start over (the game restarted); their old link ends only once they have proven the code.
                    if (peer is null && !hasRoom())
                    {
                        Reject(steam, message.From, RejectReason.SessionFull, log: false);
                        return;
                    }
                    var joinerNonce = data[1..];
                    var hostNonce = SteamHandshake.NewNonce();
                    pending[message.From] = new Pending(joinerNonce, hostNonce, _now());
                    steam.Send(message.From, SteamHandshake.ChallengePacket(hostNonce,
                        SteamHandshake.HostMac(secret, message.From, steam.MyId, joinerNonce, hostNonce)));
                    break;
                case SteamWire.Auth when SteamHandshake.IsAuth(data):
                    // One try per challenge: a replayed Auth finds nothing pending.
                    if (!pending.Remove(message.From, out var asked))
                        return;
                    if (!SteamHandshake.Matches(SteamHandshake.JoinerMac(secret, message.From, steam.MyId, asked.JoinerNonce, asked.HostNonce), data.AsSpan(1)))
                    {
                        var count = misses.GetValueOrDefault(message.From).Count + 1;
                        misses[message.From] = count >= MaxMisses ? new Misses(0, _now() + LockMs) : new Misses(count, 0);
                        Reject(steam, message.From, RejectReason.WrongCode);
                        return;
                    }
                    misses.Remove(message.From);
                    peer?.MarkGone("partner reconnected");
                    if (!hasRoom())
                    {
                        Reject(steam, message.From, RejectReason.SessionFull);
                        return;
                    }
                    var added = new SteamPeer(steam, message.From, steam.NameOf(message.From), Closed, _now);
                    peers[message.From] = added;
                    added.SendControl(SteamWire.Control(SteamWire.Accept));
                    events.Connected(added, added.Address);
                    break;
                case SteamWire.Ping:
                    peer?.MarkRx();
                    break;
                case SteamWire.Bye:
                    pending.Remove(message.From);
                    peer?.MarkGone("partner left");
                    break;
                case < 0x10 when peer is not null:
                    peer.MarkRx();
                    if (data.Length > 1 + RelayLimits.MaxJsonBytes)
                        RelayLogger.Error($"[STEAM] Oversized packet ({data.Length} bytes) from {peer.Address}; dropped.");
                    else if (RelayPacketCodec.TryDecode(data, out var packet))
                        events.Received(peer, packet);
                    else
                        RelayLogger.Error($"[STEAM] Malformed or oversized packet from {peer.Address}; dropped.");
                    break;
            }
        }
        void Housekeeping()
        {
            var now = _now();
            foreach (var (id, asked) in pending)
                if (now - asked.Since > (long)SteamWire.ConnectTimeout.TotalMilliseconds)
                    pending.Remove(id);
            foreach (var peer in peers.Values)
                if (now - peer.LastRx > _idleMs)
                    peer.MarkGone("timeout");
                else if (now - peer.LastTx > (long)SteamWire.PingEvery.TotalMilliseconds)
                    peer.SendControl(SteamWire.Control(SteamWire.Ping));
        }

        try
        {
            RelayLogger.Info("[STEAM] Waiting for friends over Steam.");
            while (!ct.IsCancellationRequested)
            {
                try
                {
                    inbound.Clear();
                    var current = runtime.Poll(inbound);
                    if (!ReferenceEquals(current, api))
                    {
                        if (api is not null)
                            CloseAll("Steam went away");
                        api = current;
                    }
                    if (api is not null)
                    {
                        foreach (var message in inbound)
                            Handle(api, message);
                        Housekeeping();
                        noPartnerLogged = false;
                    }
                    else if (!noPartnerLogged)
                    {
                        noPartnerLogged = true;
                        RelayLogger.Info($"[STEAM] Not connected to Steam yet: {runtime.LastError ?? "starting"}.");
                    }
                }
                catch (Exception ex)
                {
                    // One bad packet or a hiccup in Steam must not close the door for the rest of the session.
                    RelayLogger.Error($"[STEAM] Accept loop: {ex.Message}");
                    ct.WaitHandle.WaitOne(RecoverMs);
                }
                ct.WaitHandle.WaitOne(PumpMs);
            }
        }
        finally
        {
            foreach (var peer in peers.Values)
                peer.Disconnect();
            runtime.Dispose();
        }
    }
}
