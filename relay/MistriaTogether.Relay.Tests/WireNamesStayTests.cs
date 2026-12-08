using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

/// <summary>The rename to Mistria Together must not change what goes over the wire: old and new builds have to talk to each other.</summary>
public sealed class WireNamesStayTests
{
    [Fact]
    public void WireStringsAreUnchanged()
    {
        Assert.Equal("momi-mp", RelayProtocol.ConnectionKey);
        Assert.Equal("momi-mp-udp/2", RelayProtocol.UdpVersion);
        Assert.Equal("momi-mp-upd/2", RelayProtocol.UpdateVersion);
        Assert.Equal("MMPUPD01", UpdateBundle.Magic);
    }
}
