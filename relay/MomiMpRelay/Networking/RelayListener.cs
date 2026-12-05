using System.Net;
using LiteNetLib;
using MomiMpRelay.Logging;
using MomiMpRelay.Models;

namespace MomiMpRelay.Networking;

/// <summary>The one byte a host rejects a connection with, so the joiner can tell the player why.</summary>
public enum RejectReason : byte
{
    WrongCode = 1,
    SessionFull = 2,
}

sealed class RelayListener : INetEventListener
{
    readonly Action<IRelayPeer, string> _connected;
    readonly Action<IRelayPeer, RelayPacket> _received;
    readonly Action<IRelayPeer, PeerClosed> _disconnected;
    readonly Action<IPEndPoint, System.Net.Sockets.SocketError> _networkError;
    readonly string _key;
    readonly Func<bool> _hasRoom;

    public RelayListener(
        string key,
        Action<IRelayPeer, string> connected,
        Action<IRelayPeer, RelayPacket> received,
        Action<IRelayPeer, PeerClosed> disconnected,
        Action<IPEndPoint, System.Net.Sockets.SocketError>? networkError = null,
        Func<bool>? hasRoom = null)
    {
        _key = key;
        _hasRoom = hasRoom ?? (() => true);
        _connected = connected;
        _received = received;
        _disconnected = disconnected;
        _networkError = networkError ?? ((endpoint, error) =>
            RelayLogger.Error($"[NET] {endpoint}: {error}"));
    }

    public void OnPeerConnected(NetPeer peer) => _connected(LiteNetPeer.Of(peer), peer.Address.ToString());
    public void OnPeerDisconnected(NetPeer peer, DisconnectInfo disconnectInfo) =>
        _disconnected(LiteNetPeer.Of(peer), new PeerClosed(disconnectInfo.Reason.ToString(), StatusKeyFor(disconnectInfo)));

    public void OnNetworkReceive(NetPeer peer, NetPacketReader reader, byte channelNumber,
        DeliveryMethod deliveryMethod)
    {
        try
        {
            if (reader.AvailableBytes > 1 + RelayLimits.MaxJsonBytes)
            {
                RelayLogger.Error($"[NET] Oversized packet ({reader.AvailableBytes} bytes) from {peer.Address}; dropped.");
                return;
            }
            var data = reader.GetRemainingBytes();
            if (RelayPacketCodec.TryDecode(data, out var packet))
                _received(LiteNetPeer.Of(peer), packet);
            else
                RelayLogger.Error($"[NET] Malformed or oversized packet from {peer.Address}; dropped.");
        }
        finally { reader.Recycle(); }
    }

    public void OnNetworkError(IPEndPoint endPoint, System.Net.Sockets.SocketError socketError) =>
        _networkError(endPoint, socketError);
    public void OnNetworkReceiveUnconnected(IPEndPoint remoteEndPoint, NetPacketReader reader,
        UnconnectedMessageType messageType) => reader.Recycle();
    public void OnNetworkLatencyUpdate(NetPeer peer, int latency)
    {
    }
    public void OnConnectionRequest(ConnectionRequest request)
    {
        string? key = null;
        try
        {
            key = request.Data.GetString();
        }
        catch { } // malformed request: treated as a wrong code
        var reason = Screen(_hasRoom(), key, _key);
        if (reason is null)
        {
            request.Accept();
            return;
        }
        RelayLogger.Error($"[NET] Rejected {request.RemoteEndPoint}: {(reason == RejectReason.SessionFull ? "session is full" : "wrong join code")}.");
        request.Reject([(byte)reason]);
    }

    /// <summary>Why a connection request is turned away, or null to accept it.</summary>
    public static RejectReason? Screen(bool hasRoom, string? key, string expected) =>
        !hasRoom ? RejectReason.SessionFull : key == expected ? null : RejectReason.WrongCode;

    /// <summary>
    /// Fixed key the joiner reports as mp_status.json "detail" (the mod shows it as a sentence), or null when
    /// trying again is all it takes. A rejection without a reason byte comes from a wrong code.
    /// </summary>
    public static string? StatusKeyFor(DisconnectReason reason, byte? rejectCode) => (reason, rejectCode) switch
    {
        (_, (byte)RejectReason.SessionFull) => "session_full",
        (DisconnectReason.ConnectionRejected, _) => "wrong_code",
        (DisconnectReason.ConnectionFailed or DisconnectReason.Timeout or DisconnectReason.HostUnreachable
            or DisconnectReason.NetworkUnreachable or DisconnectReason.UnknownHost, _) => "unreachable",
        _ => null,
    };

    public static string? StatusKeyFor(DisconnectInfo info) =>
        StatusKeyFor(info.Reason, info.AdditionalData is { } data && data.TryGetByte(out var code) ? code : null);
}
