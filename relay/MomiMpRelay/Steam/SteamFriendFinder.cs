namespace MomiMpRelay.Steam;

static class SteamFriendFinder
{
    /// <summary>
    /// The friend to play with: the pinned one if set, else the first friend who is in the game (or in the app the relay
    /// itself runs as, e.g. 480 for the probe). Null when there is none.
    /// </summary>
    public static SteamFriend? Pick(IEnumerable<SteamFriend> friends, ISet<uint> appIds, ulong? pinned)
    {
        if (pinned is { } id)
            return friends.Where(f => f.Id == id).Select(f => (SteamFriend?)f).FirstOrDefault();
        return friends.Where(f => appIds.Contains(f.GameAppId)).Select(f => (SteamFriend?)f).FirstOrDefault();
    }
}
