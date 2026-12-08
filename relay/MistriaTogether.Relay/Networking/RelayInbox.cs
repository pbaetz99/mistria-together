using System.Threading.Channels;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Networking;

static class RelayInbox
{
    /// <summary>How long a full inbox may hold the receive thread before the reader counts as stuck.</summary>
    public static readonly TimeSpan Stall = TimeSpan.FromSeconds(5);

    /// <summary>
    /// Hands a packet to the reader. The ~2 MB snapshot arrives in a burst of chunks, so a full inbox waits for the reader to
    /// catch up instead of dropping the link (which asked for the snapshot again, and again). False only when the reader is
    /// stuck; an inbox that was closed meanwhile counts as delivered, the link is over anyway.
    /// </summary>
    public static bool Offer(ChannelWriter<RelayPacket> inbox, RelayPacket packet, TimeSpan stall, CancellationToken ct)
    {
        if (inbox.TryWrite(packet))
            return true;
        try
        {
            return inbox.WriteAsync(packet, ct).AsTask().Wait(stall);
        }
        catch (Exception) { return true; }
    }
}
