using System.Text.Json.Nodes;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Networking;

/// <summary>Builds this relay's hello and turns the partner's into relay.log lines (no player or Steam names: none are in it).</summary>
public static class PartnerHello
{
    /// <param name="mver">The "mver" field of our own out.json (the mod version); null while the game has not written it.</param>
    public static RelayHello Own(string role, JsonNode? mver, UpdateStore? store) =>
        new(ModOf(mver), store?.Installed?.Version ?? "", store?.InstalledSeq ?? 0, OperatingSystem.IsWindows() ? "Windows" : OperatingSystem.IsLinux() ? "Linux" : "other", role);

    public static string ModOf(JsonNode? mver) => mver is JsonValue v && v.TryGetValue<string>(out var mod) && mod.Length <= 64 ? mod : "";

    /// <param name="before">The last hello this relay heard (an earlier session), to report what an update changed.</param>
    public static void Report(string tag, RelayHello partner, string? ownMod, RelayHello? before, Action<string>? info = null, Action<string>? warn = null)
    {
        info ??= RelayLogger.Info;
        warn ??= RelayLogger.Error;
        var relay = partner.Relay == "" ? "" : $" ({RelayLogger.Untrusted(partner.Relay)})";
        info($"{tag} Partner: mod {Mod(partner.Mod)}, relay seq {partner.Seq}{relay}, {RelayLogger.Untrusted(partner.Os)}, {RelayLogger.Untrusted(partner.Role)}");
        if (!string.IsNullOrEmpty(ownMod) && partner.Mod != "" && partner.Mod != ownMod)
            warn($"{tag} MOD VERSIONS DIFFER: the partner runs mod {Mod(partner.Mod)}, this PC runs {ownMod}.");
        if (before is not null && (before.Seq != partner.Seq || before.Mod != partner.Mod))
            info($"{tag} Partner now has seq {partner.Seq} / version {Mod(partner.Mod)} (was seq {before.Seq} / {Mod(before.Mod)}).");
    }

    static string Mod(string mod) => mod == "" ? "?" : RelayLogger.Untrusted(mod);
}
