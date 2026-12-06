namespace MomiMpRelay.Steam;

static class SteamFriendFinder
{
    /// <summary>
    /// The next friend to try: the explicit partner alone if set, else the friends who are in the game (or in the app the
    /// relay itself runs as, e.g. 480 for the probe), the remembered partner first, skipping those already tried. Null when
    /// none is left.
    /// </summary>
    public static SteamFriend? Pick(IEnumerable<SteamFriend> friends, ISet<uint> appIds, ulong? explicitPartner,
        ulong? preferred = null, ISet<ulong>? tried = null)
    {
        var open = friends.Where(f => tried?.Contains(f.Id) != true);
        if (explicitPartner is { } id)
            return open.Where(f => f.Id == id).Select(f => (SteamFriend?)f).FirstOrDefault();
        return open.Where(f => appIds.Contains(f.GameAppId)).OrderBy(f => f.Id == preferred ? 0 : 1)
            .Select(f => (SteamFriend?)f).FirstOrDefault();
    }
}
