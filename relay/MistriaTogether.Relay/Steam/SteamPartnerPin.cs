using MistriaTogether.Relay.Logging;

namespace MistriaTogether.Relay.Steam;

/// <summary>The partner who last proved the join code, kept in the mp dir so the next join tries them first.</summary>
public sealed class SteamPartnerPin(string mpDir)
{
    public const string FileName = "steam_partner.txt";
    string Path => System.IO.Path.Combine(mpDir, FileName);

    public ulong? Load()
    {
        try
        {
            return ulong.TryParse(File.ReadAllText(Path).Trim(), out var id) && id != 0 ? id : null;
        }
        catch (Exception) { return null; } // missing or unreadable: no preference
    }

    public void Save(ulong id)
    {
        try
        {
            var tmp = Path + ".tmp";
            File.WriteAllText(tmp, id.ToString());
            File.Move(tmp, Path, true);
        }
        catch (Exception ex) { RelayLogger.Error($"[STEAM] Could not remember the partner: {ex.Message}"); }
    }
}
