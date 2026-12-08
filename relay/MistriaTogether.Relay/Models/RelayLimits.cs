namespace MistriaTogether.Relay.Models;

/// <summary>Hard caps applied at the network trust boundary. See README "Limits".</summary>
public static class RelayLimits
{
    /// <summary>Host plus one joiner.</summary>
    public const int MaxPlayers = 2;
    public const int MaxRemotePeers = MaxPlayers - 1;

    /// <summary>player_id is an opaque string; the contract caps it at 64 chars.</summary>
    public const int MaxPlayerIdChars = 64;

    /// <summary>
    /// JSON packet payload (player state with its event history, or the host's merged
    /// "players" update). The mod keeps at most 320 events per state, so real packets
    /// stay in the tens to hundreds of KB; 1 MiB leaves an order of magnitude headroom and
    /// bounds what one packet from a peer may cost in memory.
    /// </summary>
    public const int MaxJsonBytes = 1024 * 1024;

    /// <summary>Snapshot chunk payload the host sends (MTU-safe).</summary>
    public const int SnapshotChunkBytes = 900;
    /// <summary>Largest snapshot chunk payload a receiver accepts.</summary>
    public const int MaxSnapshotChunkBytes = 1024;

    /// <summary>
    /// Per snapshot file (world_snapshot.json / world_farm_terrain.bin). The world snapshot
    /// is every location grid as JSON, i.e. roughly a save file (single-digit MB);
    /// 64 MiB is generous headroom while still bounding memory and disk use.
    /// </summary>
    public const int MaxSnapshotFileBytes = 64 * 1024 * 1024;

    /// <summary>A peer gets at most one snapshot per interval, and never two at once.</summary>
    public static readonly TimeSpan SnapshotRequestMinInterval = TimeSpan.FromSeconds(5);

    /// <summary>Per part of a crash report (error_log.json, log.txt tail); both fit one reliable packet.</summary>
    public const int MaxCrashPartBytes = 256 * 1024;
    public const int CrashLogTailLines = 400;
    /// <summary>Crash reports kept in momi_mp/crash_reports; older ones are deleted.</summary>
    public const int MaxKeptCrashReports = 20;
    public static readonly TimeSpan CrashSendMinInterval = TimeSpan.FromMinutes(1);
    /// <summary>Receive side is looser than the send side: network delay or a resend must not make two honest reports, sent a minute apart, look like a burst.</summary>
    public static readonly TimeSpan CrashReceiveMinInterval = TimeSpan.FromSeconds(30);

    /// <summary>Diag reports (docs: MODLOG.md): whole report, the mod's diag_out.json, log lines taken along, reports kept per role.</summary>
    public const int MaxDiagReportBytes = 64 * 1024;
    public const int MaxDiagModBytes = 32 * 1024;
    public const int DiagModLogLines = 50;
    public const int DiagGameLogLines = 30;
    public const int DiagLineChars = 400;
    public const int MaxKeptDiagReports = 50;
    public const int DiagMaxPerHour = 10;
    public const int DiagMaxGamePerHour = 4; // game_warn / game_error, separate from the mod's kinds
    public const int DiagMaxQueued = 4;
    public static readonly TimeSpan DiagKindMinInterval = TimeSpan.FromMinutes(2);
    public static readonly TimeSpan DiagSendMinInterval = TimeSpan.FromSeconds(10);
    public static readonly TimeSpan DiagReceiveMinInterval = TimeSpan.FromSeconds(5);

    /// <summary>Figure parts (docs/PLAN-HOSTSAVE.md section 5): one section, the joiner's list file, parts held for a game that does not take them.</summary>
    public const int MaxFigurePartBytes = 256 * 1024;
    public const int MaxFigureFileBytes = 4 * 1024 * 1024;
    public const int MaxFigureQueued = 32;
    /// <summary>The joiner sends 4 a second. The host allows the same rate after a burst of one whole figure (a night, a leave, a resend after a stall).</summary>
    public const int FigurePartsPerSecond = 4;
    public const int FigureBurst = 16;
    public static readonly TimeSpan FigureSendMinInterval = TimeSpan.FromMilliseconds(250);

    /// <summary>Update bundle (.mmpu), docs/PLAN-AUTOUPDATE.md: whole file, piece size, pieces per request, gap between requests, tries per bundle.</summary>
    public const long MaxUpdateBundleBytes = 200L * 1024 * 1024;
    public const int UpdateChunkBytes = SnapshotChunkBytes;
    public const int UpdateWindowChunks = 32;
    public const int UpdateIdPrefixBytes = 8;
    public const int MaxUpdateAttempts = 3;
    public static readonly TimeSpan UpdateRequestMinInterval = TimeSpan.FromMilliseconds(100);
    /// <summary>The sender accepts requests this close together: the joiner spaces its sends 100 ms apart, network jitter brings them closer.</summary>
    public static readonly TimeSpan UpdateServeMinInterval = TimeSpan.FromMilliseconds(50);
}
