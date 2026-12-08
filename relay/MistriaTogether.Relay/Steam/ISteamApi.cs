namespace MistriaTogether.Relay.Steam;

public enum SteamSendResult { Ok, LimitExceeded, Failed }

/// <summary>A friend as listed by Steam. GameAppId is 0 when the friend is not in a game; Online is false for offline friends.</summary>
public readonly record struct SteamFriend(ulong Id, string Name, uint GameAppId, bool Online = false);

public readonly record struct SteamInbound(ulong From, byte[] Data);

/// <summary>
/// The few Steam calls the relay needs (ISteamNetworkingMessages, friends). The real one wraps Steam's flat C API
/// (<see cref="SteamworksApi"/>); tests use a fake network. Pump and the receive queue belong to one thread. A session
/// is accepted by the API itself, and only when it comes from a Steam friend; strangers never reach the relay.
/// </summary>
public interface ISteamApi : IDisposable
{
    ulong MyId { get; }
    string MyName { get; }

    /// <summary>Steam's own wording for the state of its relay network ("Current"/"Attempting"/...), for the probe.</summary>
    string RelayStatus { get; }

    IReadOnlyList<SteamFriend> Friends();
    string NameOf(ulong id);
    bool IsFriend(ulong id);

    /// <summary>Reliable, channel 0, session restarts by itself. May be called from any thread.</summary>
    SteamSendResult Send(ulong to, byte[] data);

    /// <summary>Rich presence: what friends see (and "Join Game" uses, key "connect"). Replaces the value; ClearRichPresence drops all keys.</summary>
    void SetRichPresence(string key, string value);
    void ClearRichPresence();

    /// <summary>Sends Steam's "invite to game" to a friend, carrying the connect string. False when Steam would not.</summary>
    bool InviteUserToGame(ulong friend, string connect);

    /// <summary>The command line Steam started the game with ("Join Game" with the game closed), "" if none.</summary>
    string LaunchCommandLine();

    /// <summary>A friend clicked "Join Game" or accepted our invitation, or we did: the friend and the connect string. Raised inside <see cref="Pump"/>.</summary>
    event Action<ulong, string>? JoinRequested;

    /// <summary>Runs Steam's callbacks (accepting friends' sessions) and appends what arrived.</summary>
    void Pump(List<SteamInbound> inbound);
}
