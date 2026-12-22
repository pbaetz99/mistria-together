[Docs home](README.md) · [Install](Installation.md) · **Play together** · [Features](Features.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

<p align="center">
  <img src="../assets/farm.jpg" alt="A shared farm in Fields of Mistria" width="80%">
</p>

# Playing together

> **Beta only:** the only version on offer is the 1.0 beta (1.0.0-beta11), see [Beta](Beta.md). Version 5.5 is outdated and no longer available. This page was written for 5.5; parts about the helper program, `Setup.bat`/`setup.sh` and 5.5 version numbers no longer apply.

## Host and partner

- The **host** opens their farm. The host's save is the shared world: farm, village, story, money and quests.
- The **partner** joins with their own character. Their tools, inventory, skills and hearts with villagers stay their own.
- Only two players. A farm with a guest turns a third player away ("This farm already has a guest. Only two can play together.").

## Start a session from the title screen

The title screen has a **Co-op** button.

1. **Host:** *Co-op → Open my farm*. The game waits for the partner ("Waiting for your partner...").
2. **Partner:** *Co-op → Join a farm* (or accept a Steam invitation, see below). The game looks for the farm ("Looking for the farm...").
3. When both are connected, **the host decides** what to play:
   - **Continue** loads the host's newest *Co-op host* save. With several co-op saves, the Load Game list opens and shows only those.
   - **New Game** starts a new shared farm. The host picks the farm name.
   - **Load Game** picks any save.
4. The partner's game follows by itself: it loads the partner's newest *Co-op guest* save, or starts character creation if there is none. In character creation the farm name is locked to the host's.

You can also open the co-op tab inside the game: *Settings → Co-op*, row **Farm**, then *Open my farm* or *Join a farm*. See [Settings](Settings.md).

## Invite over Steam

Steam is the easiest way and is switched on by default (*Play over Steam*).

**Host**
1. Open your farm.
2. Set an invite code once: *Settings → Co-op → New invite code* makes a strong one. Without a code the farm does not open.
3. Choose **Invite a Steam friend** and pick a friend from the list. Friends who are in the game are marked "(in game)".

**Partner**
1. Steam shows the invitation. Accept it in Steam.
2. In the game a window opens: **"Join …'s farm?"** with **Not now** and **Join**.
3. Click **Join** to load the host's farm. *Not now*, Esc or a click outside the window close it without joining.

If the invitation carries no code (for example when you used *Join Game* in Steam), the game asks for the host's invite code first.

**New in 5.5.9:** *Join* only works with a deliberate click. It has no key, the gamepad cursor starts on *Not now*, and the button unlocks only after the game window has had focus for about a second. This stops a key press or the click that brings the game back from Steam from joining by accident. In 5.5.8 and earlier, the Interact key could press *Join*.

The host is not told when the partner says *Not now*. Ask your friend to invite you again if you closed the window by mistake. An invitation can also run out ("That invitation ran out. Ask your friend to invite you again.").

## Join by address and invite code (LAN or VPN)

Without Steam, connect directly:

1. Both untick **Play over Steam** in *Settings → Co-op*.
2. The host opens the farm and tells the partner:
   - the host's address on your network (for example a LAN or VPN address),
   - the invite code shown in the Co-op tab.
3. The partner chooses *Co-op → Join a farm* and enters both.
4. The host's UDP port 7777 must be reachable (see [Installation](Installation.md#firewall-host-only-and-only-without-steam)).

Use this on your home network or over a VPN. Do not open the port to the whole internet.

## What happens when the partner joins

- **First, a backup.** Before the host's world replaces anything, the partner's game saves a backup of the partner's own farm. It shows up in *Load Game* with the tag *Backup*.
- **The world copy.** The host's game sends its whole world. The partner sees "Joining …'s farm..." and then stands in the host's world.
- **Live changes.** From then on, every change (crops, chests, buildings, animals, quests, money and more) travels between the two games while you play.
- **The partner's copy.** The partner's game keeps a copy of the shared farm as a *Co-op guest* save. It is replaced by the host's world each time they join. See [Saves and backups](Saves-and-Backups.md).

While you play, a small dot in the corner shows your partner's state: their name, *Reconnecting...*, *Waiting for partner*, "… is waiting in bed", "… is in a cutscene" or "… paused the game". You can switch it off with *Show partner status*.

Short messages tell you when the partner joins, leaves, loses the connection or comes back. After a short connection loss the game waits for them ("Lost connection to …. Waiting for them to come back...") and catches up when they return ("Catching up with …'s farm...").

## Sleeping and waking up

- **The night starts when you're both in bed.** If you lie down first, you can wait in bed ("Waiting for… Interact or move to get up.").
- At the end of the day the *Next Day* button shows "Waiting for …" until the partner is in bed too.
- If one player is still awake at 2:00, they pass out as usual and the day ends.
- **You wake up together** (since 5.5.6): whoever finishes the day summary first waits on a dark screen with "Waiting for …" until the other has finished too. The wait ends after at most 3 minutes, so an idle partner cannot block you forever.
- The day summary of the partner also shows the host's shipping results (since 5.5.6).
- The day change waits while someone is in the mines. Each player has their own mine.

## Story scenes and "Waiting for…"

Story scenes play **together**:

- If a scene would start while your partner is elsewhere, you see "Waiting for … to arrive..." instead of starting alone. If the partner is not connected: "… is not connected. This scene waits until you're both here."
- The free player gets an offer: "… is waiting for you at …" with **Go there** or **Later**.
- **Heart scenes** with villagers play for one player alone (since 5.5.8), because hearts are per player.
- **Own scenes** like a wedding or a birth: the other player sees "… is in a scene of their own. The day goes on when it is over."
- **Missed reward scenes:** if a scene's reward was earned while one player was away, that player can watch it later at the right place (since 5.5.6). Shared rewards are not paid twice.

## Closing the farm

- When the **host** chooses *Back to title* while the partner is connected, the host is asked first: "Close the farm? … will be disconnected." (*Close farm* or *Keep open*). Quitting to the desktop says goodbye to the partner first.
- The partner then sees "… closed the farm." (or "Can't reach …'s farm anymore.") and can go **Back to title** or **Keep playing alone**.

Note: playing on alone after the host left only continues the partner's guest copy. That progress is replaced the next time they join. From 5.5.10 on, a guest copy cannot be played alone at all (see [Saves and backups](Saves-and-Backups.md)).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
