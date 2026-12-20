# Changelog

What changed for players in each release. Every player and the relay need the same version. How to install and test:
[docs/testers.md](docs/testers.md).

## 0.28.0

- Every player and the relay need 0.28.0: the relay refuses 0.27.0. The public relay `w3pvp.oisis.pl` runs 0.28.0.
  The protocol is unchanged (33).
- In a session with another player, the character (skill tree), alchemy and journal panels no longer pause the game.
  The inventory, crafting, the glossary and saving still pause.
- A player who joins while you have the Esc menu open sees you, and you see them, at once. Before, neither saw the
  other until the menu closed. With the inventory open you still see each other only after it closes.
- A partner riding without armour shows Geralt's bare body on the horse, as on foot, instead of only floating hair.

## 0.27.0

- Every player and the relay need 0.27.0: the relay refuses 0.26.0. The public relay `w3pvp.oisis.pl` runs 0.27.0.
  The protocol is unchanged (33).
- The session password can be typed in the game: Esc menu → **Co-op** → **Online** → **Type password**. The text
  shows as you type it, Polish letters included; Enter joins, Esc cancels. The same password set in the launcher joins
  the same session.
- The main menu and the Esc menu have a **Co-op** entry after Options. It opens only the co-op options.

## 0.26.0

- Every player and the relay need 0.26.0: the relay refuses 0.25.1. The public relay `w3pvp.oisis.pl` runs 0.26.0.
  Protocol 33 (was 32): STATE carries the drawn sword.
- A swing near another player no longer shows "you cannot attack this target" and no longer stops the attack: outside
  a duel the other players are not targets.
- After a load, also after death, a player who is not the host gets the host's time of day and weather before the
  world shows (under the loading screen's black fade-in), instead of a visible jump right after it.
- In a session with another player, the world map, the Esc menu and books no longer pause the game, so the others keep
  seeing you. Your character stands still and can be hit meanwhile. The inventory still pauses, and so may other
  character panels; saving pauses too.
- A partner with a sword drawn holds it in hand instead of swinging with an empty hand and the sword in its scabbard.
- A partner's character no longer acts on its own: it does not shy away from a drawn sword, greet you, follow you with
  its head or fight by itself in a duel.
- Partners show as arrows pointing where they face. On the minimap each player has their own colour (player 1 green,
  2 blue, 3 yellow, 4 red, 5 violet), at the minimap's edge pointing their way when they are farther than it shows; on
  the world map of your area they get the same arrow as yours, in the game's own colour (elsewhere still a "?").
- The Co-op options can be found again. They are at the end of the Gameplay page (Options → Gameplay), each name
  starting with "Co-op:". The separate Co-op entry had no name (the mod ships no translation files), so it did not show,
  most visibly on the Steam Deck. Saved values are kept.
- Fewer Co-op options: 30 instead of 40. Actions are now lists that go back to "-" once they have acted: **Give gold**
  (pick the amount), **Travel to** (pick the player), **Open worlds** (Refresh list, Join world 1 to 4) and **Mute or
  unmute** (pick the player). **Online** has a third choice, **New session**, and **Voice** includes the push-to-talk
  key. Online and the voice mode keep their saved values; a push-to-talk key other than Mouse 4 has to be picked again.
  Mutes no longer last past the end of a launch.

## 0.25.1

- Every player and the relay need 0.25.1: the relay refuses 0.25.0. The public relay `w3pvp.oisis.pl` runs 0.25.1.
  Protocol 32, unchanged.
- Session password: any length from one character (it was at least 12). A short password is quick to type and easy
  to guess; **Random password** still makes a long one.

## 0.25.0

- Every player and the relay need 0.25.0: the relay refuses 0.24.1. The public relay `w3pvp.oisis.pl` runs 0.25.0.
  Protocol 32, unchanged.
- Session password: instead of 16 code digits in the game, every player types the same password in the launcher
  (or one player presses **Random password** and sends it privately to the others), presses **Set**, then **Play**.
  The game joins that session at every start. The password needs at least 12 characters; the launcher keeps only the
  code made from it, in `witcher3-coop.ini`, never the password. **Forget** removes it. The code digits on the Co-op
  page still work. Command line: `launcher-cli password` (reads the password from the keyboard), `password --random`,
  `password --forget`. The protocol and the relay do not change.

## 0.24.1

- Every player and the relay need 0.24.1: the relay refuses 0.24.0. The public relay `w3pvp.oisis.pl` runs 0.24.1.
  Protocol 32, unchanged.
- Giving items: when the game could not answer one giver (its event window full, for example a player whose game does
  not acknowledge), it no longer holds the answers to everyone else who gave at the same time; their saves stay
  unblocked.

## 0.24.0

- Every player and the relay need 0.24.0: the relay refuses 0.23.0. The public relay `w3pvp.oisis.pl` runs 0.24.0.
  Protocol 32 (PING and FASTTRAVEL events).
- Fast travel together: when a player fast travels from a signpost, the others in the same world get a notice with
  where they went, and can turn on **Follow** on the Co-op options page within 60 s to travel to the same signpost
  (the same travel as Travel to a player, with no save).
- Map marks: a mark you put on the world map shows on the other players' world maps for 2 minutes as "Marked by player
  N", with a notice that says how far and which way it is. **Share map marks** on the Co-op page (on by default):
  turned off, you neither send marks nor see the others'. Their marks are not added to your own map pins and are not
  saved. There is no minimap marker.

## 0.23.0

- Every player and the relay need 0.23.0: the relay refuses 0.22.0. The public relay `w3pvp.oisis.pl` runs 0.23.0.
  Protocol 31 (an ITEM event).
- **Drop gives** on the Co-op options page (off by default): while it is on, dropping an item in the inventory gives it
  to the nearest player within 10 m. The item keeps its level, bonuses and durability; the exact numbers inside each
  bonus roll again in the receiver's game, within the item's own range, so passing an item back and forth can change
  them a little. An item that comes back (the other player left, or their game does not know it) is rebuilt the same
  way. Quest items, potions, oils, bombs, unique items, Gwent cards, equipped items and items with runes, glyphs, an
  enchantment or a dye are not given.

## 0.22.0

- Every player and the relay need 0.22.0: the relay refuses 0.21.0. The public relay `w3pvp.oisis.pl` runs 0.22.0.
  Protocol 30 (a reward name in every EVENT).
- **Shared XP** on the Co-op options page (on by default): when the player who leads the world gets a quest reward, you
  get its experience too, as your own game defines it, if you are within 50 m of them and have been near them for a
  minute in the last ten. Only experience (no gold, items or achievements), quest and contract rewards only, once per
  reward per save, not for a reward you got yourself while in a session, and none once you are two levels above your
  level at the session's first join. A quest you did alone or before installing the mod can pay its experience again.
- At your first join of each game session the mod copies your newest five saves to
  `Documents\The Witcher 3\witcher3-coop-backup\<date_time>`. It never deletes them; remove old copies yourself.
  Shared experience, monster kill experience, gold from another player and nests another player blew all wait until the
  copy is done.

## 0.21.0

- Every player and the relay need 0.21.0: the relay refuses 0.20.1. The public relay `w3pvp.oisis.pl` runs 0.21.0.
  Protocol 29 is unchanged.
- Partners show as a blue dot on the minimap (before: the quest "!"), and on the world map as a "?".
- **Party panel** on the Co-op options page (off by default): each partner's health, distance or area and connection,
  as a notice refreshed every 5 s that waits behind any other notice.
- **Travel to** and **Travel** on the Co-op options page take you to a partner: next to them in the same world, or by a
  world change to theirs. No autosave; refused in combat, on a horse or a boat, swimming, in a scene or a duel.

## 0.20.1

- Every player and the relay need 0.20.1: the relay refuses 0.20.0. The public relay `w3pvp.oisis.pl` runs 0.20.1.
- A player you mute while Voice is off stays muted when you turn Voice back on. Before, a mute dropped because another
  player took that slot could cancel the new mute.

## 0.20.0

- Every player and the relay need 0.20.0: the relay refuses 0.19.0. The public relay `w3pvp.oisis.pl` runs 0.20.0.
- Proximity voice chat, off by default: set **Voice** on the Co-op options page to Push-to-talk (Voice key: Mouse 4,
  Mouse 5, Caps Lock, Insert or Pause) or Open mic. Voices are full volume to 5 m, fade to silence at 40 m, are silent
  in another area and are panned by your camera. Voice volume and a mute per player are on the same page (mutes clear
  when the session changes). Open mic shows a notice, because everyone in the session hears you. Voice is encrypted
  with the session's key like the rest of its traffic, so in an open world anyone who has the code can hear it; the
  relay sees who talks and when, and limits each player to 30 voice packets a second. It uses about 53
  kbps while talking. The Opus codec 1.6.1 (BSD-3) is vendored in `third_party/opus` (protocol 29).

## 0.19.0

- Every player and the relay need 0.19.0: the relay refuses 0.18.0. The public relay `w3pvp.oisis.pl` runs 0.19.0.
- Open worlds: a host turns on **Open world**; others turn on **Browse worlds**, see up to 4 open worlds as messages and join one
  with **World** and **Join world**, without typing a code. An open world is public: the relay and everyone who lists it
  learn its code, anyone who joins is a full player, and there is no kick. Only **New session** closes it for good.
  Closed sessions are as before: their code never leaves your game (protocol 28).

## 0.18.0

- Every player and the relay need 0.18.0: the relay refuses 0.17.1. The public relay `w3pvp.oisis.pl` runs 0.18.0.
- Duels: crossbow bolts count as hits too, one point per shot that reaches the other player, with no effect on them.
  Any bolt counts; a Split Bolt or an Explosive Bolt that reaches them with several bolts or its blast is still one point
  (protocol 27).

## 0.17.1

- Every player and the relay need 0.17.1: the relay refuses 0.17.0. The public relay `w3pvp.oisis.pl` runs 0.17.1.
- Relay: room for 1024 players (was 256), and `--max-members N` to set a smaller table. Filling it now takes 128
  addresses, not 32. The public relay keeps its own cap of 256 (all players reach it through one proxy address).
- Windows: an oversized datagram or an ICMP "unreachable" no longer pauses the plugin's network thread for 10 ms each,
  so a flood of them cannot stall the game's connection.
- Duels: a duel that starts while you are down (a fall the host had not seen yet) gives you M4's get-up health back at
  its end, not 0. A player who ignores the host's duel answers can no longer crowd out the starts and ends of other
  players' duels.
- Launcher: Uninstall no longer deletes a file that another mod (ReShade, another ASI loader) or you replaced after
  our install, and Install or Update moves such a file aside as `.w3c-backup` instead of overwriting it. When the
  game's original of that file is still in `.w3c-backup`, both stop before changing anything and ask you to move one
  of the two away.

## 0.17.0

- Every player and the relay need 0.17.0: the relay refuses 0.16.0. The public relay `w3pvp.oisis.pl` runs 0.17.0.
- Duels: bombs count as hits too, one point each. Grapeshot and Samum stagger the other player, Dancing Star shows fire
  on them without burning their health, Northern Wind slows them for 2 s, and Devil's Puffball and Dragon's Dream take
  a point without an effect. The bomb has to hit the other player or blow up within 5 m of them (Dimeritium Bomb and
  Moon Dust count for nothing; protocol 26).
- A bomb throw is now noted once. Before, a release could note the same bomb twice.

## 0.16.0

- Every player and the relay need 0.16.0: the relay refuses 0.15.0. The public relay `w3pvp.oisis.pl` runs 0.16.0.
- Duels: Yrden and Axii count as hits too. Yrden slows the other player for 2 s when you cast it with them inside its
  circle, Axii staggers them. Quen does not protect in a duel (protocol 25).

## 0.15.0

- Every player and the relay need 0.15.0: the relay refuses 0.14.0. The public relay `w3pvp.oisis.pl` runs 0.15.0.
- A player who quits is now seen as gone even when the relay's notice of it is lost: the relay's answer to the
  once-a-second check lists the session's players. Before, a lost notice kept a gift to that player waiting
  (and the giver unable to save) until the giver left the session (protocol 24).

## 0.14.0

- Every player and the relay need 0.14.0: the relay refuses 0.13.0. The public relay `w3pvp.oisis.pl` runs 0.14.0.
- Giving gold (in development): turn on **Give gold** on the Co-op options page to give the amount chosen in **Gold
  amount** (10 to 5000 crowns) to the nearest player within 10 m. Until that player's game confirms it, your game does
  not save; if the player leaves the session the gold comes back after 30 s (protocol 23).

## 0.13.0

- Every player and the relay need 0.13.0: the relay refuses 0.12.1. The public relay `w3pvp.oisis.pl` runs 0.13.0.
- Duels (in development): Aard and Igni count as duel hits, one point each like a sword hit. Aard staggers the other
  player and Igni sets them alight for show; neither takes health. The host checks each sign hit the same way as a
  sword hit (protocol 22).

## 0.12.1

- Every player and the relay need 0.12.1: the relay refuses 0.12.0. The public relay `w3pvp.oisis.pl` runs 0.12.1.
- Relay operators: the relay prints a `stats` line to its log every 60 seconds (`--stats-every S` changes it): members,
  sessions, packets, joins, leaves, timeouts, rejects and rate-limit drops. See `deploy/README.md`, "Monitoring".

## 0.12.0

- Every player and the relay need 0.12.0: the relay refuses 0.11.1. The public relay `w3pvp.oisis.pl` runs 0.12.0.
- The problem report (the launcher on Windows, Linux and Steam Deck, `tools\launch\windows.cmd report` and
  `tools/launch/linux.sh report`) lists the recent
  crash reports and the last crash's time, place and version. The crash dumps and the copy of your save that the game
  keeps with each crash stay on your PC.
- The launcher window no longer freezes while it downloads the ASI loader: Close turns into Cancel and stops the
  download, and closing the window cancels it too. The download still gives up after 3 minutes.
- Linux: the launcher finds the game in Flatpak Steam even when an old native Steam folder is also there.
- The launcher asks the relay which version it runs and says whether your mod matches it. When the relay runs a newer
  version, the line tells you to download it, and the Download page button opens the releases. No answer reads "relay
  not reachable" and changes nothing else. `launcher-cli relay` prints the same check.

## 0.11.1

- Every player and the relay need 0.11.1: the relay refuses 0.11.0. The public relay `w3pvp.oisis.pl` runs 0.11.1.
- Linux and Steam Deck: `Witcher3Coop` is the same launcher window as on Windows (GTK 3, English or Polish). It finds
  the Steam copy and its Proton prefix, helps you get WitcherNativeBridge, installs, uninstalls, starts the game through
  Steam and writes the problem report. The install also sets the dinput8 override in the prefix, so
  `tools/launch/linux.sh setup` and `unsetup` are gone and protontricks is not needed for it. Without GTK 3,
  `out/launcher-cli` does the same from a terminal.
- `tools/install.sh`, `tools/install.ps1` and `tools/install.cmd` are gone: the launcher is the only installer. It
  uninstalls what they installed.

## 0.11.0

- Install 0.11.0 on every PC: the relay accepts one mod version only, and the public relay `w3pvp.oisis.pl` runs
  0.11.0.
- Duels between two players (melee attacks only). Stand within 10 m of another player in the same area and turn on
  **Duel** on the Co-op options page: that challenges the nearest player, who accepts the same way. Ten hits knock the
  loser out; both get back the health they had at the start, and nobody can save during a duel. The host referees
  every hit. Turning **Duel** on again during a duel gives it up.

## 0.10.1

- Every player and the relay need 0.10.1: the relay refuses 0.10.0. The public relay `w3pvp.oisis.pl` runs 0.10.1.
- Windows: `Witcher3Coop.exe` does the whole setup in one window, in English or Polish. It finds the game in Steam, GOG
  or Epic (or the folder you pick), shows whether the game version, the VC++ runtime, WitcherNativeBridge and the mod
  are in order, helps you get WitcherNativeBridge from Nexus Mods, installs, uninstalls, starts the game and writes the
  problem report. The scripts in `tools\` still work and install the same files.
- Windows scripts: they find GOG and Epic copies as well as Steam, so `-GameDir` is only needed when they do not, and
  a Steam library on a drive that is gone no longer stops them.

## 0.10.0

- Protocol 21: 0.10.0 and 0.9.1 do not talk to each other. Install 0.10.0 on every PC; the public relay
  `w3pvp.oisis.pl` runs 0.10.0.
- The network protocol can carry duel messages. Duels themselves are not in the game yet.
- The zip has `docs/testers.md`, one page from the download to a session on the public relay, and
  `docs/release-testing.md` with the scenarios to try.

## 0.9.1

- The game connects to the public relay `w3pvp.oisis.pl` when `witcher3-coop.ini` has no `relay=` line, so most
  players need no ini at all. Set `relay=` to use your own relay.
- If networking is off, the options page now says so and points to `witcher3-coop.log`. It used to ask for a relay.
- For self-hosting, the relay is published as the image `ghcr.io/oisis/witcher3-coop-relay`, with a Helm chart in
  `deploy/`.

## 0.9.0

Protocol 20. It does not talk to 0.7.0.

- Members see the host's quest progress as journal notices: a new quest, a new objective, a quest completed or failed.
  Their own saves get no quest changes.
- A player who joins a running session gets the host's tracked quest.
- When someone is in a conversation or a cutscene, the others see "Player N is talking to" and the NPC's name.
- Notices tell you who is in the session, who left and who leads after the host quits. Members let go of the host's
  monsters at once.
- The launch scripts write one report file for bug reports, with addresses and your user name removed.

## 0.7.0

Protocol 18. It does not talk to 0.2.0.

- Monsters attack every player. A host's wolf or nest ghoul that is nearer another player chases and bites that player,
  never through a wall.
- Other players see your sword swings, the Yrden sign and bomb throws.
- Dying in a session knocks you out instead: you get up after about 9 s with 30 % health.
- Every player sees a wolf's knockdown, burning, bleeding and poison. Bombs thrown at another player's copy of a monster
  reach the host.
- A nest blown up by one player is gone for everyone, and its ghouls are shared.
- Each player gets their own loot from a monster killed together.
