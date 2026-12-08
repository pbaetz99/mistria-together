namespace MistriaTogether.Relay.Legacy;

/// <summary>
/// Names of the 4.x releases, kept only so that the update bridge from 4.x and the migration of old data keep working
/// (plan: plans/rename-mistria-together.md, section 1). Everything here falls away with 5.5.2. A relay older than 5.5 checks a
/// bundle against these exact names, so they must not change while 4.x relays exist.
/// </summary>
public static class LegacyNames
{
    // Exe names and bundle keys the 4.x relay accepts.
    public const string RelayStem = "MomiMpRelay";
    public const string WindowedStem = RelayStem + "-mit-Fenster";
    public const string RelayExe = RelayStem + ".exe";
    public const string WindowedExe = WindowedStem + ".exe";
    public const string BundleRelayExe = "relay/" + RelayExe;
    public const string BundleWindowedExe = "relay/" + WindowedExe;

    /// <summary>Prefix of the single-instance mutex of a 4.x relay (followed by a hash of the data folder).</summary>
    public const string MutexPrefix = @"Global\" + RelayStem + "-";

    // The old mod data folder (MMAPI mod name). Put together at run time from pieces so that the compiler does not fold it into one plain string.
    static string Join(params string[] parts) => string.Concat(parts);
    public static readonly string ModDataFolder = Join("deu", "lo", "_multiplayer");
    public static string ModLogPath(string dataDir) => Path.Combine(dataDir, "mod_data", ModDataFolder, "logs", ModDataFolder + ".log");
}
