using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Networking;

/// <summary>A host session's update link: sends under the session's write lock, like every other sender of that peer.</summary>
sealed class SessionUpdateLink(ClientSession session) : IUpdateLink
{
    public async Task<bool> SendAsync(IReadOnlyList<byte[]> packets, CancellationToken ct)
    {
        await session.WriteLock.WaitAsync(ct);
        try
        {
            foreach (var packet in packets)
                if (!RelayTransport.SendEncoded(session.Peer, packet))
                    return false;
            return true;
        }
        finally { session.WriteLock.Release(); }
    }
}

/// <summary>A joiner's update link: the one peer it talks to.</summary>
sealed class PeerUpdateLink(IRelayPeer peer) : IUpdateLink
{
    public Task<bool> SendAsync(IReadOnlyList<byte[]> packets, CancellationToken ct) =>
        Task.FromResult(packets.All(packet => RelayTransport.SendEncoded(peer, packet)));
}
