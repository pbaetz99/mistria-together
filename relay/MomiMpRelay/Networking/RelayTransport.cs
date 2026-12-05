using LiteNetLib;
using MomiMpRelay.Logging;
using MomiMpRelay.Models;

namespace MomiMpRelay.Networking;

static class RelayTransport
{
    public static void Send(NetPeer peer, IRelayMessage message, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var packet = RelayPacketCodec.EncodeJson(message);
        if (packet.Length - 1 > RelayLimits.MaxJsonBytes)
        {
            // The receiver would reject it anyway; never send what we would not accept.
            RelayLogger.Error($"[NET] Outgoing {message.Identifier} message is {packet.Length - 1} bytes (limit {RelayLimits.MaxJsonBytes}); dropped.");
            return;
        }
        peer.Send(packet, DeliveryMethod.ReliableOrdered);
    }

    /// <summary>Sends an already encoded packet; false when the peer is not connected.</summary>
    public static bool SendEncoded(NetPeer peer, byte[] packet)
    {
        if (peer.ConnectionState != ConnectionState.Connected)
            return false;
        peer.Send(packet, DeliveryMethod.ReliableOrdered);
        return true;
    }

    /// <summary>Like <see cref="SendEncoded"/> for a host session, under the lock every other sender of that peer takes. False when the lock is busy (retry later).</summary>
    public static bool SendEncodedLocked(ClientSession session, byte[] packet)
    {
        if (!session.WriteLock.Wait(0))
            return false;
        try
        {
            return SendEncoded(session.Peer, packet);
        }
        finally { session.WriteLock.Release(); }
    }

    public static void SendSnapshotChunk(NetPeer peer, SnapshotFileId fileId, int sequence,
        byte[] bytes, int offset, int count, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        peer.Send(RelayPacketCodec.EncodeSnapshotChunk(fileId, sequence,
            bytes.AsSpan(offset, count)), DeliveryMethod.ReliableOrdered);
    }

    public static async Task SendLockedAsync(ClientSession session,
        IRelayMessage message, CancellationToken ct)
    {
        await session.WriteLock.WaitAsync(ct);
        try
        {
            Send(session.Peer, message, ct);
        }
        finally { session.WriteLock.Release(); }
    }

    public static async Task SendLockedSnapshotChunkAsync(ClientSession session,
        SnapshotFileId fileId, int sequence, byte[] bytes, int offset, int count,
        CancellationToken ct)
    {
        await session.WriteLock.WaitAsync(ct);
        try
        {
            SendSnapshotChunk(session.Peer, fileId, sequence, bytes, offset, count, ct);
        }
        finally { session.WriteLock.Release(); }
    }
}
