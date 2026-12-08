namespace MistriaTogether.Relay.Steam;

static class SteamFriendFinder
{
    /// <summary>
    /// The next friend to try: the explicit partner alone if set, else the friends who are in the game (or in the app the
    /// relay itself runs as, e.g. 480 for the probe), the remembered partner first, skipping those already tried. Null when
    /// none is left.
    /// </summary>
    public static SteamFriend? Pick(IEnumerable<SteamFriend> friends, ISet<uint> appIds, ulong? explicitPartner,
        ulong? preferred = null, ISet<ulong>? tried = null) =>
        Candidates(friends, appIds, explicitPartner).Where(f => tried?.Contains(f.Id) != true)
            .OrderBy(f => f.Id == preferred ? 0 : 1).Select(f => (SteamFriend?)f).FirstOrDefault();

    /// <summary>Every friend we may ask right now, tried or not.</summary>
    public static IEnumerable<SteamFriend> Candidates(IEnumerable<SteamFriend> friends, ISet<uint> appIds, ulong? explicitPartner) =>
        explicitPartner is { } id ? friends.Where(f => f.Id == id) : friends.Where(f => appIds.Contains(f.GameAppId));
}
