using System.Collections.Concurrent;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Steam;

/// <summary>
/// The host's Steam door, next to UDP. A friend must prove the join code in the <see cref="SteamHandshake"/> (a PAKE; the
/// code itself is never sent and cannot be guessed offline) before anything else of theirs is looked at; a wrong code or a full session is answered with the
/// same reason as on UDP. Owns the runtime.
/// </summary>
public sealed class SteamHostListener(SteamRuntime runtime, ulong? pinnedPartner = null, Func<long>? clock = null,
    TimeSpan? idleTimeout = null, SteamInviteHost? invites = null) : IPeerListener
{
    const int PumpMs = 5, RecoverMs = 100;
    sealed record Pending(SteamHandshake.Host Handshake, long Since, string? Token);
    readonly Func<long> _now = clock ?? (() => Environment.TickCount64);
    readonly long _idleMs = (long)(idleTimeout ?? SteamWire.IdleTimeout).TotalMilliseconds;

    public Task RunAsync(PeerEvents events, string key, Func<bool> hasRoom, CancellationToken ct) =>
        Task.Factory.StartNew(() => Loop(events, key, hasRoom, ct), CancellationToken.None,
            TaskCreationOptions.LongRunning, TaskScheduler.Default);

    void Loop(PeerEvents events, string key, Func<bool> hasRoom, CancellationToken ct)
    {
        var peers = new ConcurrentDictionary<ulong, SteamPeer>();
        var pending = new Dictionary<ulong, Pending>(); // only the pump thread touches both
        // Rate and lockouts live in the guard, never here: a Bye, an Auth or a reconnect must give nothing back.
        var guard = events.Guard ?? new HandshakeGuard(_now);
        var inbound = new List<SteamInbound>();
        ISteamApi? api = null;
        var noPartnerLogged = false;
        var steamOffShown = false;

        void Closed(SteamPeer peer, string why)
        {
            peers.TryRemove(new KeyValuePair<ulong, SteamPeer>(peer.Id, peer));
            events.Disconnected(peer, new PeerClosed(why, null));
        }
        static string Sender(ulong id) => "steam:" + id;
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
                    // A Hello costs two modular exponentiations and a guess online must stay slow: the guard rates every Hello
                    // (per friend and for the whole host) and locks out, escalating, whoever keeps missing. Neither costs hashing or a log line.
                    // A locked-out friend gets no answer, like at the UDP door: a reply would count as wrong_code at the joiner,
                    // and three of them end it for good, although the code may be right by now.
                    if (guard.Begin(Sender(message.From)) != GuardVerdict.Allow)
                        return;
                    // A known partner may start over (the game restarted); their old link ends only once they have proven the code.
                    if (peer is null && !hasRoom())
                    {
                        Reject(steam, message.From, RejectReason.SessionFull, log: false);
                        return;
                    }
                    // A friend the host invited holds a one-time token: it, not the join code, is their key (an expired one falls back to the code).
                    var token = invites?.TokenFor(message.From);
                    var handshake = new SteamHandshake.Host(token is null ? key : RelayProtocol.KeyFor(token), message.From, steam.MyId, data[1..]);
                    pending[message.From] = new Pending(handshake, _now(), token);
                    steam.Send(message.From, SteamHandshake.ChallengePacket(handshake.Salt, handshake.Public));
                    break;
                case SteamWire.Auth when SteamHandshake.IsAuth(data):
                    // One try per challenge: a replayed Auth finds nothing pending.
                    if (!pending.Remove(message.From, out var asked))
                        return;
                    var confirmation = asked.Handshake.Verify(data.AsSpan(1, SteamHandshake.ElementBytes), data.AsSpan(1 + SteamHandshake.ElementBytes));
                    if (confirmation is null)
                    {
                        // Only the invited friend can fail their own token (Steam vouches for the sender), so it protects nothing
                        // any more: it is void and their next Hello is checked against the join code. Not a miss: one free guess per invitation.
                        if (asked.Token is not null)
                            invites?.Revoke(message.From);
                        else
                            guard.Failed(Sender(message.From));
                        Reject(steam, message.From, RejectReason.WrongCode);
                        return;
                    }
                    guard.Succeeded(Sender(message.From));
                    if (asked.Token is { } used)
                        invites?.Joined(message.From, used);
                    peer?.MarkGone("partner reconnected");
                    if (!hasRoom())
                    {
                        Reject(steam, message.From, RejectReason.SessionFull);
                        return;
                    }
                    var added = new SteamPeer(steam, message.From, steam.NameOf(message.From), Closed, _now);
                    peers[message.From] = added;
                    added.SendControl(SteamHandshake.AcceptPacket(confirmation));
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
            invites?.Start();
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
                        {
                            CloseAll("Steam went away");
                            invites?.Stop(null);
                        }
                        api = current;
                    }
                    if (api is not null)
                    {
                        foreach (var message in inbound)
                            Handle(api, message);
                        Housekeeping();
                        invites?.Tick(api);
                        noPartnerLogged = false;
                        if (steamOffShown)
                        {
                            steamOffShown = false;
                            events.Status?.Invoke(null);
                        }
                    }
                    else
                    {
                        if (!noPartnerLogged && !runtime.Unsupported)
                        {
                            noPartnerLogged = true;
                            RelayLogger.Info($"[STEAM] Not connected to Steam yet: {runtime.LastError ?? "starting"}.");
                        }
                        // The host's menu says so too; UDP stays open meanwhile.
                        if (!steamOffShown && runtime.SteamFailed)
                        {
                            steamOffShown = true;
                            events.Status?.Invoke("steam_off");
                        }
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
            invites?.Stop(api);
            runtime.Dispose();
            // The box was unticked while Steam was unreachable: the host's status row must not keep saying so.
            if (steamOffShown)
                events.Status?.Invoke(null);
        }
    }
}
