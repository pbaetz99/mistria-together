using System.Buffers.Binary;
using System.Text;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Networking;

public static class RelayPacketCodec
{
    public static byte[] EncodeJson(IRelayMessage message)
    {
        // The players packet is already text; parsing it again only to print it cost the host that on every tick.
        var jsonBytes = Encoding.UTF8.GetBytes(message is RelayStateUpdate update ? update.Json : message.ToJson().ToJsonString());
        var packet = new byte[1 + jsonBytes.Length];
        packet[0] = (byte)RelayPacketKind.Json;
        jsonBytes.CopyTo(packet, 1);
        return packet;
    }

    public static byte[] EncodeSnapshotChunk(SnapshotFileId fileId, int sequence,
        ReadOnlySpan<byte> bytes)
    {
        var packet = new byte[1 + 1 + sizeof(int) + bytes.Length];
        packet[0] = (byte)RelayPacketKind.SnapshotChunk;
        packet[1] = (byte)fileId;
        BinaryPrimitives.WriteInt32LittleEndian(packet.AsSpan(2), sequence);
        bytes.CopyTo(packet.AsSpan(2 + sizeof(int)));
        return packet;
    }

    public static byte[] EncodeCrashReport(ReadOnlySpan<byte> error, ReadOnlySpan<byte> log)
    {
        var packet = new byte[1 + sizeof(int) + error.Length + log.Length];
        packet[0] = (byte)RelayPacketKind.CrashReport;
        BinaryPrimitives.WriteInt32LittleEndian(packet.AsSpan(1), error.Length);
        error.CopyTo(packet.AsSpan(1 + sizeof(int)));
        log.CopyTo(packet.AsSpan(1 + sizeof(int) + error.Length));
        return packet;
    }

    public static byte[] EncodeDiagReport(ReadOnlySpan<byte> json)
    {
        var packet = new byte[1 + json.Length];
        packet[0] = (byte)RelayPacketKind.DiagReport;
        json.CopyTo(packet.AsSpan(1));
        return packet;
    }

    public static byte[] EncodeFigurePart(ReadOnlySpan<byte> json)
    {
        var packet = new byte[1 + json.Length];
        packet[0] = (byte)RelayPacketKind.FigurePart;
        json.CopyTo(packet.AsSpan(1));
        return packet;
    }

    /// <summary>[4][first 8 bytes of the bundle id][int32 LE piece number][data]; <paramref name="id"/> is the 64-hex bundle id.</summary>
    public static byte[] EncodeUpdateChunk(string id, int index, ReadOnlySpan<byte> data)
    {
        var packet = new byte[1 + RelayLimits.UpdateIdPrefixBytes + sizeof(int) + data.Length];
        packet[0] = (byte)RelayPacketKind.UpdateChunk;
        Convert.FromHexString(id.AsSpan(0, RelayLimits.UpdateIdPrefixBytes * 2)).CopyTo(packet.AsSpan(1));
        BinaryPrimitives.WriteInt32LittleEndian(packet.AsSpan(1 + RelayLimits.UpdateIdPrefixBytes), index);
        data.CopyTo(packet.AsSpan(1 + RelayLimits.UpdateIdPrefixBytes + sizeof(int)));
        return packet;
    }

    public static bool TryDecode(ReadOnlySpan<byte> packet, out RelayPacket result)
    {
        if (packet.IsEmpty || !Enum.IsDefined((RelayPacketKind)packet[0]))
        {
            result = default;
            return false;
        }

        if (packet[0] == (byte)RelayPacketKind.Json &&
            (packet.Length == 1 || packet.Length - 1 > RelayLimits.MaxJsonBytes))
        {
            result = default;
            return false;
        }

        if (packet[0] == (byte)RelayPacketKind.SnapshotChunk &&
            (packet.Length < 1 + 1 + sizeof(int) ||
             !IsKnownFileId(packet[1]) ||
             BinaryPrimitives.ReadInt32LittleEndian(packet[2..]) < 0 ||
             packet.Length == 1 + 1 + sizeof(int) ||
             packet.Length - (1 + 1 + sizeof(int)) > RelayLimits.MaxSnapshotChunkBytes))
        {
            result = default;
            return false;
        }

        if (packet[0] == (byte)RelayPacketKind.DiagReport &&
            (packet.Length == 1 || packet.Length - 1 > RelayLimits.MaxDiagReportBytes))
        {
            result = default;
            return false;
        }

        if (packet[0] == (byte)RelayPacketKind.FigurePart &&
            (packet.Length == 1 || packet.Length - 1 > RelayLimits.MaxFigurePartBytes))
        {
            result = default;
            return false;
        }

        if (packet[0] == (byte)RelayPacketKind.UpdateChunk && !IsUpdateChunk(packet[1..]))
        {
            result = default;
            return false;
        }

        if (packet[0] == (byte)RelayPacketKind.CrashReport && !IsCrashReport(packet[1..]))
        {
            result = default;
            return false;
        }

        result = new RelayPacket((RelayPacketKind)packet[0], packet[1..].ToArray());
        return true;
    }

    public static bool TryDecodeCrashReport(RelayPacket packet, out CrashReportData result)
    {
        if (packet.Kind != RelayPacketKind.CrashReport || !IsCrashReport(packet.Data))
        {
            result = default;
            return false;
        }

        var errorLength = BinaryPrimitives.ReadInt32LittleEndian(packet.Data);
        result = new CrashReportData(packet.Data[sizeof(int)..(sizeof(int) + errorLength)],
            packet.Data[(sizeof(int) + errorLength)..]);
        return true;
    }

    const int UpdateChunkHeader = RelayLimits.UpdateIdPrefixBytes + sizeof(int);

    static bool IsUpdateChunk(ReadOnlySpan<byte> data) =>
        data.Length > UpdateChunkHeader && data.Length - UpdateChunkHeader <= RelayLimits.MaxSnapshotChunkBytes &&
        BinaryPrimitives.ReadInt32LittleEndian(data[RelayLimits.UpdateIdPrefixBytes..]) >= 0;

    public static bool TryDecodeUpdateChunk(RelayPacket packet, out UpdateChunkData result)
    {
        if (packet.Kind != RelayPacketKind.UpdateChunk || !IsUpdateChunk(packet.Data))
        {
            result = default;
            return false;
        }

        result = new UpdateChunkData(packet.Data[..RelayLimits.UpdateIdPrefixBytes],
            BinaryPrimitives.ReadInt32LittleEndian(packet.Data.AsSpan(RelayLimits.UpdateIdPrefixBytes)), packet.Data[UpdateChunkHeader..]);
        return true;
    }

    /// <summary>Non-empty error part, both parts within the cap, lengths consistent with the packet.</summary>
    static bool IsCrashReport(ReadOnlySpan<byte> data)
    {
        if (data.Length <= sizeof(int))
            return false;
        var errorLength = BinaryPrimitives.ReadInt32LittleEndian(data);
        if (errorLength <= 0 || errorLength > RelayLimits.MaxCrashPartBytes || errorLength > data.Length - sizeof(int))
            return false;
        return data.Length - sizeof(int) - errorLength <= RelayLimits.MaxCrashPartBytes;
    }

    public static bool TryDecodeSnapshotChunk(RelayPacket packet, out SnapshotChunk result)
    {
        if (packet.Kind != RelayPacketKind.SnapshotChunk || packet.Data.Length < 1 + sizeof(int) ||
            !IsKnownFileId(packet.Data[0]) ||
            BinaryPrimitives.ReadInt32LittleEndian(packet.Data.AsSpan(1)) < 0 ||
            packet.Data.Length == 1 + sizeof(int))
        {
            result = default;
            return false;
        }

        result = new SnapshotChunk((SnapshotFileId)packet.Data[0],
            BinaryPrimitives.ReadInt32LittleEndian(packet.Data.AsSpan(1)),
            packet.Data[(1 + sizeof(int))..]);
        return true;
    }

    static bool IsKnownFileId(byte fileId) => Enum.IsDefined((SnapshotFileId)fileId);
}
