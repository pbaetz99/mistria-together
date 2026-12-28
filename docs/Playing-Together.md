[Docs home](README.md) · [Install](Installation.md) · **Play together** · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

<p align="center">
  <img src="../assets/farm.jpg" alt="A shared farm in Fields of Mistria" width="80%">
</p>

# Playing together

For the 1.0 beta (1.0.0-beta16). New here? [Install](Installation.md) it on both PCs first.

On this page: [Host and joining player](#host-and-joining-player) · [Start a session](#start-a-session) · [Invite over Steam](#invite-over-steam) · [Join with a code](#join-with-a-code) · [Join by address](#join-by-address-home-network-or-vpn) · [Keys](#keys) · [Sleeping](#sleeping-and-waking-up) · [Story scenes](#story-scenes) · [In the mines](#in-the-mines) · [Lost connection](#when-the-connection-drops) · [Closing the farm](#closing-the-farm)

## Host and joining player

| | Host | Joining player |
|---|---|---|
| **World** | The host's save is the shared world: farm, village, story, money, quests. | Gets a copy of it when joining. |
| **Character** | In the host's save, as always. | Has an own character with own bag, tools, skills and hearts. It is kept **in the host's save** too. |
| **Rules** | Sets the [farm rules](Settings.md#farm-rules). | Sees them, cannot change them. |

Only two players. A third player is turned away.

## Start a session

Everything starts with the **Co-op** button on the title screen.

1. **Host:** *Co-op* > *Open my farm*. The first time, the game asks you to set an invite code. Then the **lobby** opens.
2. **Joining player:** accept the Steam invitation, or *Co-op* > *Join a farm*, which may ask for the host's invite code.
3. **Joining player:** press *I'm ready* in the lobby. If the host changes a rule after that, a note appears; look at *Rules* and press *I'm ready* again.
4. **Host:** press *Start game* and choose:
   - **Continue** loads your co-op farm. If you host several, you pick one. It can be missing after you played the farm alone; use *Load Game* then.
   - **New Game** starts a new shared farm. The host picks the farm name.
   - **Load Game** picks a save.
5. The joining player's game follows by itself. The first time on a farm it opens character creation; later your character comes from the host's save.

The host can also start alone. Your partner can join later, while the farm is running.

**Lobby buttons**

| Button | For | What it does |
|---|---|---|
| *Rules* | Both | The farm rules. Only the host can change them. |
| *Options* > *Invite a Steam friend* | Host | Opens your list of Steam friends. |
| *Options* > *Remove your partner* | Host | Sends your partner back to the title screen. |
| *Options* > *New invite code* | Host | Makes a new code. |
| *I'm ready* / *Not ready* | Joining player | The host can start once you are ready. |

The first time you use co-op, the game asks if it may send [diagnostic reports](Troubleshooting.md#diagnostic-reports). They only go to the host's PC.

## Invite over Steam

Steam is the easiest way and is on by default (*Play over Steam*). You must be Steam friends.

**Host**
1. Open your farm.
2. *Options* > *Invite a Steam friend* and pick a friend. Friends who are in the game are marked "(in game)". The same button is in *Settings > Co-op*.

**Joining player**
1. Accept the invitation in Steam.
2. A window opens in the game: **"Join …'s farm?"** with *Not now* and *Join*.
3. Click **Join**. The button unlocks after about one second, and a gamepad starts on *Not now*, so nobody joins by accident.

- An invitation runs out after 10 minutes if it is not used. After your partner has joined once, it lasts until the host closes the game.
- *Join Game* in the Steam friends list is not an invitation from the game. It asks for the invite code. With the default rule, the code alone does not let you in, unless you were the last partner.
- The host is not told when you choose *Not now*.

## Join with a code

By default only invited friends can join. To let your partner in with a code, the host changes *Rules* > *Who can join*:

| Who can join | Who gets in |
|---|---|
| **Invited friends only** (default) | Steam friends you invited, and the partner who joined last. |
| **Steam friends with code** | Your Steam friends who have the invite code. |
| **Code (Steam or address)** | Anyone with the code, also by address. |

The code is in *Settings > Co-op* > *Invite code*. *New invite code* makes a strong one like `k7m2-q9xr-t4vw`. Keep it private.

After three wrong codes the joining player has to restart the game before trying again.

## Join by address (home network or VPN)

This way works without Steam's connection. Status: **Works, lightly tested**.

1. The host sets *Who can join* to **Code (Steam or address)**.
2. Both untick **Play over Steam** in *Settings > Co-op*.
3. The host opens the farm and tells your partner the address of the PC in your network, and the invite code.
4. The joining player chooses *Co-op* > *Join a farm* and enters both.
5. The host's UDP port 7777 must be reachable, see [Firewall](Installation.md#firewall-host-only-and-only-without-steam).

Use this at home or over a VPN. Do not open the port to the internet.

**Limit:** by address, the joining player's character is **not** kept in the host's save, because there is no Steam account to recognize it by.

## When your partner joins

- **If you join while your own farm is open,** the game first saves a backup of it (tag *Backup* in *Load Game*). Joining from the title screen is the safer way, see [Saves and backups](Saves-and-Backups.md#the-joining-players-copy).
- **Then the copy:** the host's world is copied once. You see "Joining …'s farm...".
- **After that only changes travel:** crops, chests, buildings, animals, quests, money and more, both ways, while you play.
- **A check in the background:** the two games compare the farm about every 15 seconds. If something differs, only that part is sent again.

A small sign in the corner shows how your partner is doing, for example "Reconnecting...", "… is waiting in bed", "… is cooking" or "… paused the game". You can switch it off with [Show partner status](Settings.md#your-own-settings).

## Keys

| Key | What it does |
|---|---|
| **T** | Write a message to your partner (up to 120 characters). |
| **B** | Pick an emote: heart, surprised, question, cute, "...", phew, music, blush. No controller button yet. |
| **Interact** on your partner | With empty hands *Ask Out*; with an engagement ring, propose. |
| **Q** or the top gamepad button, on the map | Opens the list of places. |

Opening the journal or the Esc menu stops the clock for both. So does a chest, a shop or a talk of the host. Villagers and animals stand still on both screens; the other player can still walk around. The host can change this to *Only the host's menu*.

## Sleeping and waking up

<img src="../screenshots/sleeping-together.png" alt="Both players lie in the same bed in the farmhouse" width="420">

- **The night starts when you're both in bed.** You can get up again while you wait. Resting in bed slowly refills energy and health.
- **You wake up together.** Whoever is done with the day summary first waits for the other.
- Anyone still awake at 2:00 passes out, wherever they are, also in the mines. You both wake up at home.
- If your partner is not connected, nobody waits.

## Story scenes

- **Shared scenes wait for both.** You see "Waiting for … to arrive...". You are not held: walk on, or wait.
- Your partner gets an offer: **Go there** or **Later**. It also leads to the seal rooms in the mines, but not while you carry an animal; then you only see the message.
- **Play alone** starts the scene without your partner. Your partner will not see it.
- **At a question** in a scene, the player who started it answers. The other sees "… is choosing...".
- **Heart scenes** belong to one player. You see your own, once, when your own hearts are high enough. Your partner does not watch and can keep playing. Only on a farm with [shared hearts](Settings.md#farm-rules) do you see the friendship scenes together.
- **Other private scenes** (dates, a wedding or birth with a villager) belong to one player too. For some of them the other sees "… is in a scene of their own."
- **Your own wedding** plays on both screens.

The host can change waiting, the trip offer and *Play alone* in the [farm rules](Settings.md#farm-rules).

## In the mines

- You share the same floor, rocks and monsters.
- **A ladder down needs both of you.** Use it, and your partner sees "… wants to go down." You go down together once your partner has used a ladder too. Walk away from the ladder to change your mind.
- If your partner is on another floor, asleep or not connected, you do not wait.
- **The elevator** takes both of you as soon as one of you picks a floor.
- Going up and out of the mines moves only the player who does it.
- **A menu does not protect your partner.** If you open one, monsters still move for the player without a menu.

The host can switch the waiting off: [Mine ladders wait for both players](Settings.md#farm-rules).

## When the connection drops

- The game notices after about 5 to 10 seconds and shows "Reconnecting...".
- **You can both keep playing.** When the connection is back, the farm catches up. Until then, chests stay closed for the joining player.
- **After one minute** it counts as leaving. The host sees "… left the farm." and plays on. The joining player gets a window and goes back to the title screen; join again from there.
- If the connection comes back while that window is open, it closes by itself.

While you are apart, avoid these few things, because they can still go wrong: building on the same spot, throwing items into chests or on the ground, clearing the same rocks or dig sites, and turning in quests. Details: [Known issues](Known-Issues.md).

## Closing the farm

- When the **host** goes back to the title, the game asks first: "Close the farm?".
- The joining player sees "… closed the farm." and goes back to the title screen.
- The **host** can play the shared farm alone at any time. The joining player cannot: anything done alone on the copy does not count. See [Saves and backups](Saves-and-Backups.md).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
