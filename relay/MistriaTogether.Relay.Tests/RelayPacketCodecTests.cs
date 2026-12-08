using System.Text;
using System.Text.Json.Nodes;
using Moq;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Tests;

public sealed class RelayPacketCodecTests
{
    [Fact]
    public void EncodeJsonAndDecodeRoundTripsMessage()
    {
        var message = new Mock<IRelayMessage>();
        message.SetupGet(value => value.Identifier).Returns("test");
        message.Setup(value => value.ToJson()).Returns(new JsonObject { ["value"] = 42 });

        var encoded = RelayPacketCodec.EncodeJson(message.Object);

        Assert.True(RelayPacketCodec.TryDecode(encoded, out var packet));
        Assert.Equal(RelayPacketKind.Json, packet.Kind);
        Assert.Equal("{\"value\":42}", Encoding.UTF8.GetString(packet.Data));
    }

    [Fact]
    public void EncodeSnapshotChunkAndDecodeRoundTripsMetadataAndBytes()
    {
        var source = new byte[] { 1, 2, 3, 255 };

        var encoded = RelayPacketCodec.EncodeSnapshotChunk(SnapshotFileId.Terrain, 17, source);

        Assert.True(RelayPacketCodec.TryDecode(encoded, out var packet));
        Assert.Equal(RelayPacketKind.SnapshotChunk, packet.Kind);
        Assert.Equal(2, packet.Data[0]);
        Assert.Equal(17, BitConverter.ToInt32(packet.Data, 1));
        Assert.Equal(source, packet.Data[5..]);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(4)]
    [InlineData(255)]
    public void DecodeRejectsUnknownPacketKind(byte kind)
    {
        Assert.False(RelayPacketCodec.TryDecode(new byte[] { kind }, out _));
    }

    [Fact]
    public void DecodeRejectsEmptyPacket()
    {
        Assert.False(RelayPacketCodec.TryDecode([], out _));
    }

    [Theory]
    [InlineData(new byte[] { 2 })]
    [InlineData(new byte[] { 2, 1 })]
    [InlineData(new byte[] { 2, 1, 0, 0, 0, 0 })]
    [InlineData(new byte[] { 2, 9, 0, 0, 0, 1, 4 })]
    [InlineData(new byte[] { 2, 1, 255, 255, 255, 255, 4 })]
    public void DecodeRejectsMalformedSnapshotPackets(byte[] packet)
    {
        Assert.False(RelayPacketCodec.TryDecode(packet, out _));
    }

    [Fact]
    public void DecodeSnapshotChunkReturnsTypedMetadata()
    {
        var packet = new RelayPacket(RelayPacketKind.SnapshotChunk,
            new byte[] { 2, 17, 0, 0, 0, 7, 8 });

        Assert.True(RelayPacketCodec.TryDecodeSnapshotChunk(packet, out var chunk));
        Assert.Equal(SnapshotFileId.Terrain, chunk.FileId);
        Assert.Equal(17, chunk.Sequence);
        Assert.Equal(new byte[] { 7, 8 }, chunk.Data);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(int.MaxValue)]
    public void SnapshotSequenceBoundariesRoundTrip(int sequence)
    {
        var encoded = RelayPacketCodec.EncodeSnapshotChunk(SnapshotFileId.World, sequence, new byte[] { 42 });

        Assert.True(RelayPacketCodec.TryDecode(encoded, out var packet));
        Assert.True(RelayPacketCodec.TryDecodeSnapshotChunk(packet, out var chunk));
        Assert.Equal(sequence, chunk.Sequence);
    }

    [Fact]
    public void LargeCodecPayloadRoundTripsWithoutJsonEncoding()
    {
        var source = Enumerable.Range(0, RelayLimits.MaxSnapshotChunkBytes).Select(value => (byte)(value % 251)).ToArray();

        var encoded = RelayPacketCodec.EncodeSnapshotChunk(SnapshotFileId.Terrain, 3, source);

        Assert.True(RelayPacketCodec.TryDecode(encoded, out var packet));
        Assert.True(RelayPacketCodec.TryDecodeSnapshotChunk(packet, out var chunk));
        Assert.Equal(source, chunk.Data);
    }
}

public sealed class CrashReportCodecTests
{
    static byte[] Raw(int errorLength, int error, int log)
    {
        var packet = new byte[1 + 4 + error + log];
        packet[0] = (byte)RelayPacketKind.CrashReport;
        BitConverter.GetBytes(errorLength).CopyTo(packet, 1);
        return packet;
    }

    [Fact]
    public void EncodeAndDecodeRoundTripsErrorAndLog()
    {
        var encoded = RelayPacketCodec.EncodeCrashReport("{\"report\":1}"u8, "line1\nline2"u8);

        Assert.True(RelayPacketCodec.TryDecode(encoded, out var packet));
        Assert.Equal(RelayPacketKind.CrashReport, packet.Kind);
        Assert.True(RelayPacketCodec.TryDecodeCrashReport(packet, out var report));
        Assert.Equal("{\"report\":1}"u8.ToArray(), report.Error);
        Assert.Equal("line1\nline2"u8.ToArray(), report.Log);
    }

    [Fact]
    public void EmptyLogIsValidAndMaxSizedPartsFit()
    {
        var max = new byte[RelayLimits.MaxCrashPartBytes];

        Assert.True(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeCrashReport([1], []), out _));
        Assert.True(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeCrashReport(max, max), out _));
    }

    [Theory]
    [InlineData(new byte[] { 3 })]
    [InlineData(new byte[] { 3, 1, 0, 0, 0 })]
    [InlineData(new byte[] { 3, 0, 0, 0, 0, 9 })]
    [InlineData(new byte[] { 3, 255, 255, 255, 255, 9 })]
    [InlineData(new byte[] { 3, 5, 0, 0, 0, 9 })]
    public void DecodeRejectsMalformedCrashPackets(byte[] packet)
    {
        Assert.False(RelayPacketCodec.TryDecode(packet, out _));
        Assert.False(RelayPacketCodec.TryDecodeCrashReport(new RelayPacket(RelayPacketKind.CrashReport, packet[1..]), out _));
    }

    [Fact]
    public void DecodeRejectsOversizedParts()
    {
        var over = new byte[RelayLimits.MaxCrashPartBytes + 1];
        var ok = new byte[RelayLimits.MaxCrashPartBytes];

        Assert.False(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeCrashReport(over, [1]), out _));
        Assert.False(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeCrashReport(ok, over), out _));
    }
}
