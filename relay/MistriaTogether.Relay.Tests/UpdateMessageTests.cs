using System.Text;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Tests;

public sealed class UpdateMessageTests
{
    static readonly string Id = new('a', 64);

    [Fact]
    public void UpdateChunkRoundTripsIdPrefixIndexAndBytes()
    {
        var data = new byte[] { 1, 2, 3, 250 };

        var encoded = RelayPacketCodec.EncodeUpdateChunk(Id, 41, data);

        Assert.True(RelayPacketCodec.TryDecode(encoded, out var packet));
        Assert.Equal(RelayPacketKind.UpdateChunk, packet.Kind);
        Assert.True(RelayPacketCodec.TryDecodeUpdateChunk(packet, out var chunk));
        Assert.Equal(Convert.FromHexString(Id[..16]), chunk.IdPrefix);
        Assert.Equal(41, chunk.Index);
        Assert.Equal(data, chunk.Data);
    }

    [Fact]
    public void BadUpdateChunksAreNotDecoded()
    {
        var good = RelayPacketCodec.EncodeUpdateChunk(Id, 1, new byte[10]);
        var empty = good[..(1 + 8 + 4)];
        var negative = (byte[])good.Clone();
        negative[9 + 3] = 0x80;
        var tooBig = RelayPacketCodec.EncodeUpdateChunk(Id, 1, new byte[RelayLimits.MaxSnapshotChunkBytes + 1]);

        Assert.False(RelayPacketCodec.TryDecode(empty, out _));
        Assert.False(RelayPacketCodec.TryDecode(negative, out _));
        Assert.False(RelayPacketCodec.TryDecode(tooBig, out _));
        Assert.False(RelayPacketCodec.TryDecode(good[..5], out _));
    }

    [Fact]
    public void UpdateControlMessagesParseWhenValid()
    {
        var chunks = UpdateOffer.ChunksFor(2000);

        var offer = RelayMessageParser.Parse($"{{\"mp_msg\":\"upd_offer\",\"id\":\"{Id}\",\"seq\":3,\"version\":\"1.0\",\"size\":2000,\"chunks\":{chunks}}}");
        var get = RelayMessageParser.Parse($"{{\"mp_msg\":\"upd_get\",\"id\":\"{Id}\",\"from\":0,\"count\":32}}");
        var gone = RelayMessageParser.Parse($"{{\"mp_msg\":\"upd_gone\",\"id\":\"{Id}\"}}");

        Assert.Equal(new UpdateOffer(Id, 3, "1.0", 2000, 3), offer);
        Assert.Equal(new UpdateGet(Id, 0, 32), get);
        Assert.Equal(new UpdateGone(Id), gone);
        Assert.IsAssignableFrom<IUpdateControl>(offer);
    }

    [Theory]
    [InlineData("\"id\":\"short\",\"seq\":3,\"version\":\"1.0\",\"size\":2000,\"chunks\":3")]
    [InlineData("\"id\":\"{ID}\",\"seq\":0,\"version\":\"1.0\",\"size\":2000,\"chunks\":3")]
    [InlineData("\"id\":\"{ID}\",\"seq\":3,\"version\":\"\",\"size\":2000,\"chunks\":3")]
    [InlineData("\"id\":\"{ID}\",\"seq\":3,\"version\":\"1.0\",\"size\":2000,\"chunks\":4")]
    [InlineData("\"id\":\"{ID}\",\"seq\":3,\"version\":\"1.0\",\"size\":999999999999,\"chunks\":3")]
    [InlineData("\"id\":\"{ID}\",\"seq\":3,\"version\":\"1.0\",\"size\":0,\"chunks\":0")]
    public void InvalidOffersAreNotParsed(string fields) =>
        Assert.Null(RelayMessageParser.Parse("{\"mp_msg\":\"upd_offer\"," + fields.Replace("{ID}", Id) + "}"));

    [Theory]
    [InlineData(0, 33)]
    [InlineData(0, 0)]
    [InlineData(-1, 1)]
    public void InvalidGetsAreNotParsed(int from, int count) =>
        Assert.Null(RelayMessageParser.Parse($"{{\"mp_msg\":\"upd_get\",\"id\":\"{Id}\",\"from\":{from},\"count\":{count}}}"));

    [Fact]
    public void UppercaseOrWrongLengthIdsAreNotIds()
    {
        Assert.False(UpdateIds.IsId(new string('A', 64)));
        Assert.False(UpdateIds.IsId(new string('a', 63)));
        Assert.False(UpdateIds.IsId(null));
        Assert.True(UpdateIds.IsId(Id));
    }

    [Fact]
    public void AnUpdateMessageSerializesWithItsTypeName()
    {
        var json = Encoding.UTF8.GetString(RelayPacketCodec.EncodeJson(new UpdateGet(Id, 5, 32))[1..]);

        Assert.Contains("\"upd_get\"", json);
        Assert.Contains("\"from\":5", json);
    }
}
