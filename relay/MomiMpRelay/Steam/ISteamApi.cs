namespace MomiMpRelay.Steam;

public enum SteamSendResult { Ok, LimitExceeded, Failed }

/// <summary>A friend as listed by Steam. GameAppId is 0 when the friend is not in a game.</summary>
public readonly record struct SteamFriend(ulong Id, string Name, uint GameAppId);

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

    /// <summary>Runs Steam's callbacks (accepting friends' sessions) and appends what arrived.</summary>
    void Pump(List<SteamInbound> inbound);
}
