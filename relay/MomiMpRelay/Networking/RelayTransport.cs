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
