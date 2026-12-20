# Release testing for testers

How to test a new witcher3-coop release before it is published. Every scenario says which feature it covers
and from which release it applies. Skip scenarios for features the release does not have yet.

## Before you start

- The Witcher 3: Wild Hunt Remastered on PC (Steam, GOG or Epic) or Steam Deck, updated to the latest patch.
  Write down the version shown in the main menu.
- A save you do not mind losing. Back up your `gamesaves` folder first; the paths are printed by
  `tools/launch/linux.sh paths` (Linux, Steam Deck) or `tools/launch/windows.cmd paths` (Windows).
- No other script mods installed, unless the scenario says otherwise.
- The release package and its install instructions.
- For co-op scenarios: a second tester (or a second PC or Steam Deck) and the relay address from the release notes.

## How to report

One report per failed scenario:
- scenario name, platform (Windows / Linux / Steam Deck), store (Steam / GOG / Epic), game version, mod version
- what you did, what you expected, what happened
- logs: run `report` with the launch script (`tools/launch/linux.sh report`, `tools\launch\windows.cmd report`) and
  attach the `witcher3-coop-report-<time>.txt` it writes. Without the scripts, attach `scriptslog.txt` (in
  `Documents/The Witcher 3`), `witcher3-coop.log` and `dinput8.log` (in `bin/x64_dx12`), after removing your relay's
  address
- a screenshot or short video if it is visual

## Scenarios

### A. Install and start (every release)

| # | Scenario | Steps | Expected |
|---|---|---|---|
| A1 | Clean install | Install on a game without mods with the launcher (`Witcher3Coop` on Linux and the Deck, `Witcher3Coop.exe` on Windows; Browse for a copy it does not find), start with Play | Game reaches the main menu; plugin log shows `exe ok`; script log shows the mod's build marker |
| A2 | Mod stays enabled | After A1, look at the in-game mods warning and `Documents/The Witcher 3/mods.settings` | No warning about disabled mods; `modWitcher3Coop` not disabled |
| A3 | Solo play | Load a save, play 5 minutes without joining a session | No difference from the unmodded game, no errors on screen |
| A4 | Saves stay clean | Save with the mod, uninstall it, load the save | Save loads and plays normally |
| A5 | Uninstall | Uninstall in the launcher | Game folder back to its original state; game starts without mods |
| A6 | Wrong game version | (Only when the release notes ask for it) start on an older or newer game patch | Mod stays inactive and says why in the plugin log; game itself works |

### B. Session (from the first co-op release)

| # | Scenario | Steps | Expected |
|---|---|---|---|
| B1 | Host | Player 1 creates a session | Session code or confirmation shown |
| B2 | Join | Player 2 joins with the code | Both see a message that the other joined |
| B3 | See each other | Both walk, run and sprint around each other for 2 minutes | The other player moves smoothly at the right place; no teleporting more often than once a minute |
| B4 | Leave | Player 2 quits to the menu | Player 1 sees a message; the other character disappears |
| B5 | Rejoin | Player 2 joins again | Works as in B2 |
| B6 | Version mismatch | Players use different mod versions | Joining fails with a clear message; nobody crashes |
| B7 | Cross-store | One player on Steam, one on GOG (or Epic) | B2 and B3 pass |
| B8 | Bad network | One player on mobile hotspot or Wi-Fi far from the router | Movement may lag, but no crashes or disconnects for 5 minutes |
| B9 | Full party | 5 players join; a 6th tries, then one of the five quits | First five play together; the 6th sees "Co-op: no free slot, retrying" and joins within about 15 s of the quit |

### C. Steam Deck (every release)

| # | Scenario | Steps | Expected |
|---|---|---|---|
| C1 | Game Mode | Install with `Witcher3Coop` in Desktop Mode, then start from Game Mode | Same as A1 |
| C2 | Performance | Play B3 for 10 minutes with the performance overlay | Frame rate within 2 fps of the same spot without the mod |
| C3 | Sleep | Suspend the Deck during a session, resume | Either reconnects or shows a clear disconnect message; no crash |

### D. Later features

Scenarios for combat, NPCs, quests, dialogs, loot and PvP are added here in the release that ships each feature.

| # | Scenario | Steps | Expected |
|---|---|---|---|
| D1 | Save during a monster takeover (monster puppets; must pass before any release that has them) | Player 1 hosts at the White Orchard wolf pack (the clearing south-west of the village); player 2 joins there and waits until player 1's wolves show on player 2's screen, player 2's `scriptslog.txt` has `W3C mob off 2091581588` and none of player 2's own wolves is left (only player 1's, which move with player 1). Player 2 saves from the menu (a new manual save), quits to the main menu, turns co-op off, loads that save | Player 2's own wolf pack is back near that spot within a minute (not an empty clearing) |
| D2 | Clear a monster nest together, the M4 exit (from 0.5.0; two machines) | Both players on the same release and relay, in White Orchard. Player 1 hosts, player 2 joins. Both walk to the ghoul nest at Hengestone (north of the village, the nest marker on the map) and fight its ghouls together: each player hits ghouls, player 2 lets a ghoul reach them while player 1 stands 20 m or more away, then fights next to player 1. Player 1 blows up the nest with a Grapeshot bomb (or player 2 does, at a second nest) | Both see the same ghouls in the same places; a ghoul either player kills dies on both screens and the killer gets its XP. A ghoul attacks player 2 even when player 1 is far: it runs at player 2 and player 2's health drops (player 2's `scriptslog.txt`: `W3C mobhit <damage> from 1 mob <id>: health <a> -> <b>`, lower `b`); player 2 is never hurt by a ghoul that is not near them. In 0.5.0 and 0.6.0 the ghoul does not play an attack animation when it bites player 2; from 0.7.0 it does. The nest blows up on both screens, only the bomber gets the nest's XP (`W3C nest blown <encounter> here` for the bomber, `from <id>` for the other). In 0.5.0 a death there is vanilla's (death screen, reload of the last save); from 0.6.0 player 2 is knocked out and gets up at 30 % health (D3) |
| D3 | A save made in a session dies as vanilla's alone (from 0.6.0; must pass before a release with it) | Player 1 hosts, player 2 joins, both in White Orchard. Player 2 lets wolves bring them to 0 health once: player 2 falls, lies about 9 s and gets up at 30 % health (no death screen, no loading). Player 2 waits 20 s or more after getting up (its `scriptslog.txt` has `W3C down mode on` again after `W3C up at`), then saves from the menu (a new manual save), quits to the main menu, turns co-op off in the mod options, loads that save and lets the wolves kill them again | In the session: no death screen, no reload, player 2's `scriptslog.txt` has `W3C down, 1 down` and `W3C up at`. Alone after loading: the vanilla death screen ("You are dead") with its reload options; player 2's `scriptslog.txt` has no `W3C down` after the load. Repeat once with the mod uninstalled (Uninstall in the launcher): the same vanilla death |
| D4 | Attacks on the other's screen (from 0.7.0; two machines) | Player 1 hosts, player 2 joins, both in White Orchard, 5 m apart, facing each other. Player 1 swings the sword (light, heavy, a held special attack), casts each of the five signs, throws a bomb at a wolf, aims and shoots the crossbow, aims a bomb and cancels it. Wait about a second between two actions (an action within 0.4 s after the one shown is shown late, or not at all if another follows it). Then player 2 does the same | On the other screen: a sword swing for each swing (a held special attack: one), the Yrden gesture for every sign, the throw gesture for each bomb and bolt, nothing for a cancelled aim. Nobody takes damage from the other's animations (only real hits on monsters count). Each watcher's `scriptslog.txt` has `W3C puppet <id> action <1, 2 or 3> played yes` |
| D5 | The player who leads quits mid-fight (from 0.7.0; two machines) | Player 1 hosts, player 2 joins, both at the White Orchard wolf pack until player 2's own wolves are gone (D1's check). Player 1 quits the game (Alt+F4 or the menu's Exit) while the wolves are up | Player 2's puppet wolves disappear at once and player 2's own pack is back within a minute; about 30 s later player 2 sees "Player 1 left the session" and "Co-op: you lead the world now (monsters, time and weather)"; no crash, player 2 stays in the session |
| D6 | Loot is each player's own (from 0.7.0; two machines) | At the wolf pack, both players kill wolves together. Player 1 loots the remains (the lootable bodies) of every wolf first, then player 2 does; then both try the same remains again | Player 2 still finds loot in remains player 1 emptied (their own roll); the second try finds nothing for either player (once each) |
| D7 | Session notices (from 0.7.0; two machines) | Player 2 joins with a wrong code (one digit off), waits a minute; then joins with the right code. Later player 2 quits to the menu | Wrong code: after a minute "Co-op: nobody else in this session yet…"; right code: "Player 2 is in the session" on player 1's screen; after the quit "Player 2 left the session" about 30 s later |
| D8 | The host's quest progress (from 0.8.0; two machines, M6 first slice) | Player 1 hosts, player 2 joins, both in White Orchard. Player 1 plays on in the main quest (talks to the innkeeper and the patrons, follows the next objective) until its journal shows at least two updates; player 2 only watches. Then player 2 reaches a new objective of its own (any quest) | Player 2 sees a notice for each of player 1's journal updates, "Co-op: Player 1's quest <title>, new objective: <objective>" (or "updated", "completed", "objective done"), the titles in player 2's own game language; player 2's `scriptslog.txt` has `W3C quest shown`, player 1's `W3C quest sent ... to 1`. Player 2's own journal does not change from player 1's progress, and player 1 sees no notice for player 2's objective. After the session player 2 loads its own save: its quests are where they were |
| D9 | Who is talking (from 0.9.0; two machines) | Player 1 hosts, player 2 joins, both in White Orchard by the blacksmith's burnt forge (Willi). Player 1 talks to Willi and picks answers until the talk ends; player 2 stands next to player 1 and watches. Then player 2 talks to someone while player 1 watches | Player 2 sees "Co-op: Player 1 is talking to Willi" (the name in player 2's own language) once when player 1's talk starts, and nothing of the talk itself; player 2's journal does not change (no arson contract for player 2 if player 1 took it). The same the other way round. Each watcher's `scriptslog.txt` has `W3C peer <id> scene on: '<name>'` and `scene off` |
| D10 | Joining in the middle of a quest (from 0.9.0; two machines) | Player 1 hosts and tracks a quest in its journal (a White Orchard quest with an objective on screen). Player 2 joins later; then player 2 leaves and joins again | About 3 s after player 2 joins, player 2 sees "Co-op: Player 1's quest <quest>, new objective: <objective>" in its own language, once per join. Player 1's `scriptslog.txt` has `W3C quest snapshot <title> <objective> to 2`. Player 2's journal does not change |
| D11 | A duel from challenge to knock-out (from 0.11.0; two machines, M7) | Player 1 hosts, player 2 joins, both in White Orchard on foot, 5 m apart, no monsters near. Round 1, player 1 is the host: player 2 turns on **Duel** (Options, Gameplay, Co-op options; it turns itself off again) and player 1 turns on **Duel** to accept. Player 2 swings at player 1 from 1 to 2 m, facing it, one swing a second or slower, until the duel ends; player 1 only stands (and once dodges, once parries). Then the same the other way round. Also once: a challenge that player 1 cancels by turning **Duel** on again, a challenge nobody answers for 30 s, and a duel player 1 forfeits by turning **Duel** on. During a duel try a manual save from the menu, a swing from 4 m, and walking 15 m away and back. Round 2: player 2 hosts (player 2 sets **Online** to **New session**, player 1 joins with the new code) and everything repeats | Both see "Player n challenges you to a duel" once and "Duel with Player n: start"; each starts with full health. Each hit takes 10 % of the victim's health bar whatever armour, dodge, parry or Quen; the attacker's bar does not change; a swing from 4 m or away from the other takes nothing. After the tenth hit the loser is knocked out for about 9 s and gets up with the health it had at the start (not 30 %); the winner sees "Player n wins the duel"; the other's puppet is friendly again and a menu save works again. During the duel the menu save is refused. A forfeit, a cancel and a lapse end it without a knock-out, with the health from the start. The host's `scriptslog.txt` has `W3C duel host start`, ten `W3C duel claim from <id> on <id> swing <n> accepted, <left> left` and `W3C duel host end ... reason knockout`; the loser's has `W3C duel hit from <id>, <left> left`, `W3C duel knockout` and `W3C duel cleanup health <hp> lock released`; refused claims show as `W3C duel claim from <id> refused <reason>` |
| D12 | Giving gold (from 0.14.0; two machines, M5) | Player 1 hosts, player 2 joins, both in White Orchard 5 m apart. Player 1 picks 100 in **Give gold**; then player 2 gives 50 to player 1. Then player 1 gives 500 while player 2 has its inventory open for a minute. Then player 1 gives 10 and player 2 quits the game at once (Alt+F4 or the menu). After each gift try a manual save on the giver | Each receiver sees the coin popup and "Player n gave you n crowns" once, and its crowns grow by exactly that amount; the giver sees "Player n received n crowns" and its crowns fell by exactly that amount. The gift to the player in the inventory arrives when the inventory closes, not before (it still pauses), and nothing comes back to the giver. After player 2 quits, player 1 sees "Gold for player 2 came back" about 40 s later and has its 10 back. The giver's manual save is refused while a gift waits and works after. Both `scriptslog.txt` have one `W3C gold give <id> to <id> amount <n> sent` per gift on the giver and one `W3C gold got <id> from <id> amount <n>` on the receiver; the quit gives `refunded gone`. Also note what the HUD shows on the receiver (U1) and whether the quicksave key works while a gift waits (U2, expected: no) |
| D13 | Open worlds (from 0.19.0; two machines, M9) | Player 1 starts a New session and turns on **Open world** (Options, Gameplay, Co-op options), closes the menu. Player 2, on the same relay but in another session, picks **Refresh list** in **Open worlds** and closes the menu, then picks player 1's world there (**Join world** n) and closes the menu. Then player 1 turns **Open world** off, and player 2 browses again. Also: player 2, joined as a member, turns on **Open world**; and player 1 quits the game with **Open world** on and starts it again | Player 1 sees "your world ABCD is open". Player 2 sees the open worlds as messages, all readable on screen (record how many show and for how long: UNKNOWN, `docs/re/witcherscript-api.md`), one of them "World n: ABCD, <area>, 1 players" with player 1's tag and area, joins it, and both see each other. After player 1 closes it, player 2 turns Online off and browses again: "no open worlds" (within about 3 s; before the close the same Browse from outside lists it). Player 2 as a member sees "only the host can open the world" and its toggle goes off. After the restart player 1's **Open world** is off and nothing is listed until it turns it on again. The relay log has `open s=...` lines only while a world is open |
| D14 | Proximity voice chat (from 0.20.0; two machines, M9) | Both players in one session, in White Orchard. Set **Voice** (Options, Gameplay, Co-op options) in turn: (1) player 1 on Push-to-talk, tries each push-to-talk key in **Voice** (Mouse 4, Mouse 5, Caps Lock, Insert, Pause) on Proton and again on Windows, and speaks; player 2 on Open mic answers (the notice appears). (2) Player 1 walks away from player 2 in steps up to over 40 m while player 2 keeps talking, then to another area; player 2 walks round player 1 so the voice is on the left, right, front and back. (3) Player 2 picks player 1 in **Mute or unmute** and player 1 talks, then picks player 1 again; then a session change (New session, or leave and join) with the mute on. (4) On Windows turn the microphone privacy toggle off for desktop apps and set **Voice** to Open mic. (5) **Loopback (test)**. (6) **Voice** Off while talking | Speech is heard both ways. Every key listed works as push-to-talk on both platforms (record which do not). The voice is loud within 5 m, quieter with distance, silent beyond 40 m and in another area. By ear it comes from the side where the speaker stands. Open mic shows "Co-op: microphone is open, everyone in the session hears you". A muted player is silent, and the mute is off again after the session change. With access denied the plugin log has `voice: mic unavailable` and the player is silent; the game does not crash. In Loopback you hear yourself and the other player hears nothing. With **Voice** Off the other player hears nothing and the plugin log has no more `voice: tx` lines |
| D15 | Finding each other (M10; two machines) | Both players in one session. (1) Player 2 is in White Orchard, player 1 in Velen: player 2 opens the world map, shows Velen, hovers over player 1's pin. (2) Both turn on **Party panel**; player 1 gets hit by a monster, then walks away; then a duel challenge while the panel is on. (3) Player 2 picks player 1 in **Travel to**: once in another world (White Orchard to Velen), once in the same world 200 m away, once while on Roach and once in combat. (4) Player 2's saves before and after | (1) No partner on the minimaps (different areas); on the world map a "?" at player 1's place, with "Player 1" on hover (record if the label is missing, and whether the "?" reads as a player). (2) Each panel lists the other's health (it drops), distance or area, and an age under 1 s; the duel notice is not covered. (3) Player 2 arrives next to player 1, in Velen after a loading screen; on Roach and in combat a notice says why not and nothing moves. (4) No new save was written by the travel |
| D16 | Progress together (M11; two machines, Windows on at least one) | Both install 0.22.0 with **Shared XP** on (Co-op options, on the Gameplay page). (1) Player 2 joins. (2) Both stay within 50 m for over a minute; player 1 (the lowest player number) finishes a quest step that gives experience. (3) Player 2 later finishes that same quest step in their own game. (4) Player 2 walks over 50 m away, then turns Shared XP off, while player 1 gets another quest reward. (5) Repeat (1) on Windows with Documents in OneDrive, and on GOG or Epic if available | (1) `witcher3-coop.log` of player 2 shows `backup: <n> saves to <stamp>` and `Documents\The Witcher 3\witcher3-coop-backup\<stamp>` holds their newest saves. (2) Player 2 gets the same experience, no gold or items; the script log shows `W3C xp granted <name> <xp> from 1`. (3) No experience for that step the second time. (4) A "far" notice, then no grant with Shared XP off. (5) The backup lands in the real Documents folder (record the path) |
| D18 | Fast travel together and map marks (M13; two machines) | Both on the same version, in White Orchard, Share map marks on. (1) Player 1 fast travels from a signpost to another signpost in White Orchard; player 2 turns on Follow within 60 s. (2) Player 1 fast travels to Velen; player 2 follows. (3) Player 1 fast travels; player 2 waits over 60 s, then turns on Follow. (4) Player 1 puts a mark on the world map, then player 2 clicks the "Marked by player 1" pin on their map. (5) Player 2 saves, loads that save and opens the map. (6) Player 1 turns Share map marks off and puts another mark | (1) Player 2 sees the notice with distance and direction, then lands at the same signpost; no save is written on player 2's side. (2) Player 2 loads Velen and lands at that signpost. (3) "nobody to follow". (4) Player 2 sees the notice and the pin; clicking it does not add a pin of their own (their pin count stays the same). (5) No extra pin of their own after the load; the partner's mark may stay until its 2 minutes run out. (6) Player 2 sees nothing new |
| D17 | Giving items (M12; two machines) | Both on the same version, near each other, player 1 with **Drop gives** on (Co-op options, on the Gameplay page). (1) Player 1 drops an unequipped sword with a few bonuses from the inventory. (2) Player 1 drops 3 of a stack of food. (3) Player 1 tries to drop an equipped armour, a potion and a quest item. (4) Player 1 drops an item while player 2 leaves the session. (5) With Drop gives off, player 1 drops an item. (6) If one player owns Hearts of Stone or Blood and Wine and the other does not, the owner drops an item from it | (1) The sword disappears from player 1 and appears with player 2: same name, level and bonus names, durability as it was; damage may differ slightly. (2) Player 2 gets 3, player 1 keeps the rest. (3) Each stays, with a notice saying why. (4) The item comes back to player 1 about 30 s later. (5) It lies on the ground as in the vanilla game. (6) It comes back to its owner at once; player 2 gets nothing |
| D19 | Session password (M14; two machines, the launcher window on each) | Both on the same version, no `session=` set (the launcher's label says not set). (1) Player 1 presses **Random password** and sends it to player 2; player 2 types it, presses **Set**. Both press **Play** and load a save in White Orchard. (2) Player 2 quits, presses **Forget**, types the password with a space at the end, **Set**, **Play**. (3) Player 2 clears the box and presses **Set**; then types a 5-character password, **Set**, **Play**, and quits. (4) Both press **Forget** | (1) Both join the same session without touching the code digits: "Co-op: joined as Player 2" on player 2; the Co-op options show the code once. (2) Player 2 joins the same session again (trailing spaces do not count). (3) "Type a password first" message and the ini unchanged; the 5-character password is set and the game joins its session (player 1 is not in it). (4) The label says not set; `witcher3-coop.ini` has no `session=` line and its other lines are as before; at the next start the page's own values apply (it may still show the password's code with Online on; Online off leaves it) |
| D20 | Session password typed in the game (M15; two machines, a Steam Deck if there is one) | Both on the same version, no password set in the launcher. (1) Player 1 sets a password with a Polish letter in the launcher (**Set**), presses **Play** and loads a save in White Orchard. (2) Player 2 loads a save, opens the Esc menu → **Co-op** → **Co-op**, sets **Online** to **Type password** and closes the menu; types the same password, pressing M and I in the middle and deleting them with Backspace, then Enter. (3) Player 2 picks **Type password** again and presses Esc. (4) On a Steam Deck in Game Mode: the same as (2) | (1) Player 1 is in the session. (2) The message shows the text as typed, Polish letters included; M and I open neither the map nor the inventory; after Enter "Co-op: joining the password's session ..." and both players see each other. (3) "Co-op: password cancelled", and player 2 stays in the session. (4) Steam's text input or its keyboard opens and the join works as in (2); if nothing opens, write down what happened |

## One session for 0.9.0 (two machines)

D1 to D10 in one sitting, about an hour. Back up both `gamesaves` folders first, and turn Steam Cloud off.

1. Both machines: install 0.9.0 (A1), start the game, load a save in White Orchard.
2. Player 1 hosts, player 2 joins (B1, B2). Stand 5 m apart: D4 (each player in turn). Then D8 in the village:
   player 1 follows the main quest for a few minutes while player 2 watches the notices, then D9 at Willi's forge; for D10 player 2 leaves and joins again.
3. Both walk to the wolf pack south-west of the village: D1 for player 2 (a new manual save named for D1 once the
   takeover shows), but do not load the save yet.
4. Player 2 lets the wolves knock them out once and gets up: the first half of D3. Wait 20 s, save (a new manual save).
5. Both kill the wolves and loot them (D6), then walk north to the Hengestone ghoul nest: D2.
6. At another wolf pack (or the same one after a reload): D5 (player 1 quits). Player 2 then tries D7 with player 1
   back in the session.
7. Player 2 quits to the main menu and loads the D1 save with co-op off (D1's check), then the D3 save (D3's second half),
   then uninstalls the mod and loads the D3 save again (D3's last check).
8. Both players run `report` with the launch script and send the file with the results (see "How to report"), also
   when everything passed.

## The owner's final acceptance

What only two real machines can show. Everything else ran on one machine with the fakeclient. Checked last: a
failure here becomes a fix in the next sprint.

- The session above (D1 to D10), on two machines with different stores (B7) where possible.
- A second real client: B1 to B5 between two machines, including the Steam Deck (C1 to C3).
- NPC identity across machines (T22b): the quest NPC tags (vesemir, prologue_smith) are the same on both
  (`docs/m5-design.md` section 4a).
- D8 on two machines: the quest title ids are the same on both (the notice shows a real title, no `unknown-title`
  refusal), also with the two games in different languages.
- D12 on two machines: giving gold, including a receiver in its inventory for a minute and a receiver that quits
  (`docs/m5-design.md` section 3a; U1 and U2 of `docs/re/witcherscript-api.md` 8.2).
- D11 on two machines, each side once as the host: a duel from challenge to knock-out (`docs/m7-design.md`).
  Not covered by the duel scenarios, checked by hand in D11:
  - signs: Aard (tap and hold) and Igni (tap and hold) at the other player from 2 to 5 m: each counts one point, Aard
    staggers the other, Igni shows fire for about 2 s without taking health; an Aard tap from 7 m or with the other
    behind you takes nothing (record the farthest Aard and the widest angle that still hit: the Aard values are guesses,
    `docs/m7-design.md` section 8);
  - Yrden (tap) with the other player 2 m away and Axii (tap) at the other player from 4 m: each counts one point; Yrden
    slows the other for about 2 s, Axii staggers; Yrden with the other 4 m away and Axii from 7 m take nothing; a Quen
    of the victim does not stop the point; Yrden and Axii held (alternate) take nothing;
  - bombs: Grapeshot thrown at the other player from 5 to 15 m (a direct hit): one point and a stagger; Dancing Star
    landing within 2 m of them: one point and fire for about 2 s without taking health; a bomb that lands far away
    (over 6 m) takes nothing; one point per throw, not two; Northern Wind and Samum once each if you have them. Throw one
    at your own feet and note whether it hurts you (UNKNOWN, `docs/m7-design.md` section 9);
  - crossbow bolts: aim with the camera and shoot the other player from 5 m and from 20 m: each bolt that hits counts one
    point, with no stagger or fire; a bolt that misses takes nothing; one point per shot. If you have them (level 10 to 20),
    one shot each with a Split Bolt (one point, not two or three) and an Explosive Bolt (one point; note whether its blast
    at 2 m hurts you, UNKNOWN, `docs/m7-design.md` section 10);
  - open the Co-op options (Options, Gameplay) during a duel for under 10 s and turn on Duel to forfeit: the duel
    ends by forfeit and no new challenge follows when the menu closes;
  - open Options for over 10 s during a duel: it goes on (the Esc menu does not pause in a session); once it ends, turn Duel on at
    once: no new challenge, the notice "Duel: wait N s to challenge again"; after 15 s from the end Duel challenges again;
  - a challenge to a player more than 10 m away is refused (`far`);
  - the host leaves (or a lower id joins) during a duel: the member's duel ends at once, health and lock back;
  - the other player's game is paused or stuck for 10 s (no STATE): the duel ends (`quiet`);
  - the players walk more than 30 m apart for 10 s: the duel ends (`distance`), also with a third player refereeing;
  - one of the two leaves the session during a duel: it ends for the other (`left`).
- `report` on real Windows (A, "How to report"): the file is in `Documents\The Witcher 3`, Explorer shows it, and no
  user name, relay name or IP address is in it.
