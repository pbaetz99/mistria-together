using System.Collections.Concurrent;
using MomiMpRelay.Logging;
using MomiMpRelay.Models;
using MomiMpRelay.Networking;

namespace MomiMpRelay.Steam;

/// <summary>
/// The host's Steam door, next to UDP. Friends say Hello with the join key; the same checks as on UDP apply
/// (<see cref="RelayListener.Screen"/>), so a wrong code or a full session is answered with a reason. Owns the runtime.
/// </summary>
public sealed class SteamHostListener(SteamRuntime runtime, ulong? pinnedPartner = null, Func<long>? clock = null,
    TimeSpan? idleTimeout = null) : IPeerListener
{
    const int PumpMs = 5;
    readonly Func<long> _now = clock ?? (() => Environment.TickCount64);
    readonly long _idleMs = (long)(idleTimeout ?? SteamWire.IdleTimeout).TotalMilliseconds;

    public Task RunAsync(PeerEvents events, string key, Func<bool> hasRoom, CancellationToken ct) =>
        Task.Factory.StartNew(() => Loop(events, key, hasRoom, ct), CancellationToken.None,
            TaskCreationOptions.LongRunning, TaskScheduler.Default);

    void Loop(PeerEvents events, string key, Func<bool> hasRoom, CancellationToken ct)
    {
        var peers = new ConcurrentDictionary<ulong, SteamPeer>();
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
            foreach (var peer in peers.Values)
                peer.MarkGone(why);
        }
        void Handle(ISteamApi steam, SteamInbound message)
        {
            var data = message.Data;
            if (data.Length == 0 || !Allowed(steam, message.From))
                return;
            peers.TryGetValue(message.From, out var peer);
            switch (data[0])
            {
                case SteamWire.Hello:
                    // A Hello from a known partner is a fresh start on their side (the game restarted): the old link is over.
                    peer?.MarkGone("partner reconnected");
                    var reason = RelayListener.Screen(hasRoom(), SteamWire.KeyOf(data), key);
                    if (reason is { } why)
                    {
                        RelayLogger.Error($"[STEAM] Turned away {steam.NameOf(message.From)}: {(why == RejectReason.SessionFull ? "session is full" : "wrong join code")}.");
                        steam.Send(message.From, SteamWire.RejectPacket(why));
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
