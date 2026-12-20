# Roadmap

Direction, not a schedule. Work runs in sprints; milestones below show the order and what "done" looks like at
each stage. Order and scope change in sprint reviews, and this file changes when a milestone or the sprint process changes.

## How we work (Scrum, small team)

- Sprints last one week, with one sprint goal and a handful of tickets. A retro can change the length.
- The product backlog is `docs/tickets.md`, local only (gitignored). Tickets are grouped, and one group is
  usually one sprint goal and one feature branch.
- Sprint planning picks the next group and refines its tickets (files, change, done-when check). A ticket is
  ready when someone else could run its done-when check.
- During the sprint we take one ticket at a time: implement, test at the levels in
  [docs/testing.md](docs/testing.md), commit locally on the feature branch. Review gates run once per feature.
- The sprint review demos the goal in the game, runs the manual check scenarios and merges to `main` if accepted.
- The retro looks at what slowed us down. Lessons about how we work go into `CLAUDE.md`, facts about the game
  into `docs/re/`.
- A ticket is done when it builds, the automated tests at its level pass and the docs it touches are updated.
  A feature is done when it has passed the review gates and game tests of the workflow in
  [CLAUDE.md](CLAUDE.md#workflow-overrides-the-global-ticket-workflow-where-they-differ) and is merged.

## Principles for ordering work

1. Retire the biggest unknowns first. A spike that can kill an approach goes before features built on it.
2. Every milestone ends with something visible in the game, even if small.
3. Build the narrowest vertical slice first (one feature end to end), then widen it.
4. Protocol and authority decisions take PvP into account from the start, but PvP features come last.

## Milestones

### M0: Foundations (done)

Research, reverse engineering of the script API and runtime, test strategy, launch scripts, project rules.

### M1: Hello world (technical spike)

Goal: every layer of the stack talks to the next one.
- Empty ASI plugin loads under Proton and logs the exe check.
- A loose script calls a native function through WitcherNativeBridge and gets a result.
- Relay in Docker, shared protocol, fakeclient; automated tests levels 0–2 run.
- Installer (install, uninstall, pinned and checksummed third-party files).

Answers these open questions from `docs/re/`: do launch args reach the game past the launcher, do loose mods load
with `--launcher-skip`, where `scriptslog.txt` is written, does registration through the bridge work on our build.
- In-game `compile` and `smoke` checks, run by hand with the `w3-run` skill.

Exit: console command `w3cping(41)` (calls the native `W3C_Ping`) prints `42` in game; relay echo between two fakeclients.

### M2: See each other

Goal: two players see each other walk around White Orchard.
- Plugin network thread, position and heading at 10–20 Hz on the unreliable channel.
- Remote player as an NPC puppet (`geralt_npc`), interpolation, teleport on large error, nameplate.
- In-game test harness (levels 3–4) automates `compile` and `smoke`, adds `ghost`.
- Second real client: Steam Deck or a GOG copy.

Spikes: puppet spawning, tick frequency, `GetGuidHash` stability (needed by M4).
Exit: demo with two real clients; first internal build for testers.

### M3: Move together

Goal: playing side by side feels right outside combat.
- Locomotion animations (walk, run, sprint, jump, swim), Roach, boats.
- Area changes and fast travel, join and leave flow, session codes, version check with a clear message.
- Public test relay (not on a home IP).

Exit: first public alpha on GitHub Releases, release scenarios A–B pass on Linux, Windows and Steam Deck, and C on Steam Deck.

### M4: Fight together

Goal: two players fight the same monsters.
- Attack and hit animations on puppets, signs.
- The monsters in a fight are the same for everyone: identity, position and health synced, the host runs their AI.
- Damage to NPCs decided by the host; health of players synced.
- Player death without the vanilla reload of the last save.
- Hit authority model in the protocol that PvP can reuse.
- Reliable channel (events in order, exactly once), built with its first consumer, a client's hit request to the host:
  everything before M4 is latest-wins state (moved from M3, 2026-12-16).

Exit: two players clear a monster nest together. Gate before any player gets monster puppets: release scenario D1 (a
save made during a takeover keeps the pack; Sprint 35 verified only the script side, the saved state is UNKNOWN because
a scripted save ends the game in a test session).

### M5: Shared world

Goal: monsters in combat and the NPCs of dialogs and quests are shared; loot is each player's own
(`docs/m5-design.md`).
- Monster loot: every player's puppet of a monster drops that player's own loot, once.
- Containers and money stay in each player's save. A player gives gold to another from the Co-op options page: the
  giver's game takes it and does not save until the receiver's game confirms it; it comes back if the receiver leaves
  (`docs/m5-design.md` section 3a).
- Identity of dialog and quest NPCs across machines: not needed for M6 (`docs/m6-design.md` 2b).
- Host migration when the host leaves.
- Not a goal: townspeople. About 55 NPCs round one village square, schedules native to the engine; each player keeps
  their own.

Exit: on two machines, two players clear 3 different encounters and both get loot, and play an hour of open-world
content without desync reports.

### M6: Story together

Goal: the party plays the host's story together (`docs/m6-design.md`).
- Quests move in the host's game only; members' saves get no quest facts, journal changes or quest rewards.
- Members see the host's quest progress (journal events as notices; 0.8.0), who is talking to whom (0.9.0; the
  host's choices are not injected into members' scenes, `docs/m6-design.md` 2a), and the host's tracked quest when
  they join or the host changes (T170).
- Quest NPCs by tag: not needed for M6 (`docs/m6-design.md` 2b).
- Later, per quest and only if needed: the quest's facts mirrored to members at the same point of it.

Status: built and tested on one machine (fakeclient); the two-machine exit is the owner's final acceptance (D8–D10,
`docs/release-testing.md`). Spikes done: the journal events (T163), dialogs by script (T166).
Exit: on two machines, a party plays a White Orchard quest through on the host's save; the member sees each journal
update and who is talking, and the member's own save gets no quest changes (facts, journal, quest rewards).

### M7: PvP

Goal: players can fight each other fairly (`docs/m7-design.md`).
- Opt-in duels between two players of a session: a challenge and an accept from the mod's options page; the loser is
  knocked out (M4) and gets up, with no death, loot or save changes.
- Melee only at first. The attacker's game checks its swing by script (reach, facing, line), and the host (the world
  authority) refuses impossible claims and counts the hits: ten duel points each, whatever the gear. No client decides
  a hit against itself (rule 6): a hit on the host is the attacker's claim, checked by the host. Health goes back at
  the end, and no save is made during a duel. Signs: Aard, Igni, Yrden and Axii count one point each, checked the same
  way (Aard and Axii stagger, Igni shows fire without damage, Yrden slows). Bombs (six kinds) and crossbow bolts count one
  point each too: the attacker's game sees the blast or the bolt reach the other, the host checks reach and pace.
- Not in M7: invasions, matchmaking, team fights.

Status: built and tested on one machine with the fakeclient (`duel_host`, `duel_member`, `duel_attack`,
`duel_referee`); the two-machine exit is the owner's final acceptance (D11, `docs/release-testing.md`). Spike done
(`duel_probe`: the player's attacks never target a player puppet, so the swing check is scripted).
Exit: on two machines, a duel from challenge to knock-out, each player once as the host (D11).

### M8: 1.0

Goal: something anyone can install and play.
- One-click installers per platform, auto-update check, public relay hosting with monitoring.
- Player docs, release process, crash reports.

Status: the relay reports its health in its own log (monitoring, `deploy/README.md` "Monitoring"). The installers and
the update check are in the launcher. The release process is in `deploy/README.md` "Release".

Exit: on every supported platform a new player installs from the release page, joins a session and passes
release scenarios A–B.

### M9: Find and talk

Goal: players find each other in the game and talk while they play. Asked for by the owner on 2026-12-18.
- Open worlds: a host can mark its session open, and the mod's menu in the game lists the open sessions on the relay
  (host, players, version) and joins one without typing a code. Closed sessions stay as today: the relay never learns
  their code. Design first: what an open session publishes, and how the relay lists it without weakening closed ones
  (`docs/protocol-security.md`).
- Proximity voice chat: push-to-talk, the other players' voices louder the closer they are and panned to where they
  stand, a mute per player. Reuse the playback, distance, pan and AGC of the owner's earlier mod
  [nightreign-pvp](https://github.com/oisis/nightreign-pvp) (`mod/dll/voice.h`). Capture and transport are new: that
  mod records through Steam's voice API and sends over Steam's P2P, while this one runs on Steam, GOG and Epic and
  sends through our relay. Design first: capture, codec, bandwidth through the relay, encryption, Proton.

Status: open worlds built (protocol 28, Sprint 75; `docs/protocol-security.md` section 4a: an open world publishes its
code, owner decision 2026-12-18), tested on one machine with the fakeclient (`world_open`, `world_browse`). Voice chat
built (0.20.0, protocol 29, Sprint 77): checked under Proton with the fakeclient (`voice_hear`, net case `voice`,
`voice_test`). The owner and a tester played 0.20.1 on two machines and a Steam Deck on 2026-12-19: all
checks passed (owner's report).
Exit: on two machines, player 2 finds player 1's open world in the menu and joins it, and both hear each other, louder
when close.

### M10: Find each other

Goal: two players find each other in the open world and keep track of each other. Proposed on 2026-12-18 after M9.
- Partners on the world map. A partner already has a minimap pin that follows the puppet, but it uses the quest icon
  "!" (`docs/re/witcherscript-api.md` §4, question 15); the world map is not checked. Find a pin that reads as a
  player, on both maps.
- Travel to a partner from the Co-op options page: in the same area by teleport, in another area by world change
  (`ScheduleWorldChangeToPosition`), without the autosave that vanilla fast travel makes.
- A party panel: name, health, area and latency of each player, so a player knows where the others are and whether
  they are still connected.
- Already done, so not part of M10: the minimap pin (T56) and the automatic rejoin after the relay stops answering.

Spike first, in the game: a pin type with a player-like icon on the minimap and the world map; a world change to a
position next to a partner, and what it does to a member's save; how to show a panel (HUD module or notices).
Exit: on two machines, player 2 sees player 1 on the world map and travels to them from the menu, in the same area and
from another area, and both see the other's health and area in the party panel.

Status: built (0.21.0, Sprint 79 spike, Sprint 80): checked under Proton with the fakeclient (`map_pins`,
`party_panel`, `travel_peer`, `travel_world`); awaiting the owner's two-machine exit test (release scenario D15).

### M11: Progress together

Goal: a member gains something in their own save for playing in a session. Proposed on 2026-12-18 after M9.
- Today a member's save gets no quest facts, journal changes or quest rewards (M6, `docs/m6-design.md`); experience
  for monsters hit together already reaches it (T111). M11 grants experience for quests finished together, without
  mirroring the host's story. No gold or items.
- First change that writes to a member's save on purpose: hard rule 7 (backup) applies. "A quest was finished" can only
  be the host's word (M6); the owner accepted that on 2026-12-19. The member's own game decides the amount, presence,
  once-only and a per-run cap, and a member can switch shared experience off. Threat model in
  `docs/protocol-security.md`, and a security gate.

Exit: on two machines, a member who finishes a quest and a monster fight with the host gets the agreed experience in
their own save, once, and nothing they did not take part in.

Status: built (0.22.0, Sprint 81 spike S3 and group 77): checked under Proton with the fakeclient (`xp_host`,
`xp_member`, `mob_hit_client`, `gold_receive`, `nest_client`); quest and contract rewards only. Awaiting the owner's
two-machine exit test (release scenario D16), which also covers the save backup on Windows.

### M12: Trade

Goal: a player gives an item from their inventory to another player in the session. Proposed and accepted on
2026-12-19 after M11.
- Built on the gold gift (M5, `docs/m5-design.md` 3a): the giver's game takes the item and does not save until the
  receiver's game confirms it, and it comes back if the receiver leaves. Received items wait for the save backup (M11).
- Design first: which items can travel (not quest items; what of upgrades, runes, dyes and durability), how a player picks
  the item and the receiver, and what a dishonest client can do (threat model in `docs/protocol-security.md`).

Exit: on two machines, a player gives a stack of materials and a sword to the other; the receiver has them in their own
save, the giver no longer has them, and a gift to a player who leaves comes back.

Status: built (0.23.0, Sprint 82 spike S4 and group 78): checked under Proton with the fakeclient (`item_give`,
`item_receive`, `gold_give`, `gold_receive`). Rolled values inside an item's bonuses roll again at the receiver (the
game has no setter; spike S4); level, bonuses and durability travel. Awaiting the owner's two-machine exit test
(release scenario D17).

### M13: Party

Goal: playing together feels like one party on the move. Proposed and accepted on 2026-12-19 after M12.
- Fast travel together: when a player fast travels from a signpost, the others in the same world get an offer to
  follow and arrive next to them (M10 travel), with the same gate as M10 travel (combat, horse, boat, scene, duel).
- Map pings: a player marks a place on the world map, and every partner sees that mark on their world map and minimap
  for a while, with a notice saying who marked it.
- Nothing written to any save: the follow is a teleport as in M10, and a ping lives only in memory.

Exit: on two machines, player 1 fast travels from a signpost and player 2 follows and arrives next to them; player 2
marks a place on the map and player 1 sees the mark and walks to it.

Status: built (0.24.0, protocol 32, Sprint 83). The mark shows on the world map with a notice; the minimap marker was
left out (the spike found no way to draw one, `docs/re/witcherscript-api.md` section 8.5). Checked under Proton with the
fakeclient (`ping_send`, `ping_receive`, `follow_peer`, `follow_world`); two machines: D18 (`docs/release-testing.md`).

### M14: Session password

Goal: players join one session by a password typed in the launcher instead of 16 code digits in the game. Asked for
by the owner on 2026-12-19 ("retyping a 16-digit code is not a good idea").
- The launcher window (Windows, Linux, Steam Deck) and launcher-cli take a password, derive the 64-bit session code from
  it with Argon2 (Monocypher, already in the repo) and write it to the plugin's ini (`session=`), which the plugin
  joins at every game start. The protocol and the relay do not change; the 16 digits in the game stay as a fallback.
- A password is only as strong as its length. The launcher takes any password of 1 to 128 bytes (the owner decided on
  2026-12-19 that there is no minimum: a game session is no bank account) and offers a random one of 6 words to copy.
  Threat model: `docs/protocol-security.md` section 2.

Exit: on two machines, both players type the same password in the launcher, start the game and are in one session
without touching the code digits.

Status: built (0.25.0, Sprint 84): launcher windows and `launcher-cli password`, a random password of 6 words, the
session from the ini taking precedence over the Co-op page once per game start. Checked under Proton (`join_ingame` with
the password); two machines: D19 (`docs/release-testing.md`).

### M15: Session password in the game

Goal: a player can type the session password in the game, with no launcher step, including on a Steam Deck. It joins
the same session as the same password set in the launcher.
- Online on the Co-op page gets **Type password**. The plugin reads the keyboard while the player types and shows the
  text on the screen as typed, Polish letters included. Enter derives the code with the launcher's Argon2id and joins
  it; Esc cancels. The password is not stored or logged, and the protocol and the relay do not change.
- On Steam Big Picture and the Deck the plugin also opens Steam's text input. A keyboard plugged into the Deck works as
  on a PC.
- The main menu and the Esc menu get a **Co-op** entry after Options that opens only the co-op options.

Exit: on a Steam Deck in Game Mode, the player types the password with Steam's text input and joins the same session
as a PC player who set it in the launcher (T302, D20 in `docs/release-testing.md`).

Status: built (0.27.0, Sprint 85). Checked under Proton with SendInput and with real keys through uinput (`pw_input`,
`coop_menu`). Not checked yet: the Deck and Big Picture (T302), and D20 on two machines.

## Parking lot

Ideas with no milestone yet. Each needs a reason before it moves into the backlog.
- String support in natives (WitcherNativeBridge master build or own C implementation), only if binary packets stop being enough.
- Precompiled script blob and mod.io distribution (REDkit, Windows only).
- macOS support beyond the experimental launch script.

## Risks

| Risk | Hits | Mitigation |
|---|---|---|
| WitcherNativeBridge breaks after a game patch | all | `w3-game-update` skill after every patch; fallback options in `docs/re/native-bridge.md` |
| Puppet NPCs cannot look and move like a player | M2–M4 | spike in M2 before building on it |
| NPC identity differs between machines | M4–M5 | confirmed (spike T84, `docs/re/witcherscript-api.md` §1.9): host-assigned ids, the client switches off the matching encounter; the encounter hash still needs a check on two machines |
| Quest state cannot be captured for join-in-progress | M6 | confirmed (T161: no fact listing, graph phases invisible): the host's story leads, members' saves untouched (`docs/m6-design.md`) |
| One dev machine, one Steam account | M2+ | Steam Deck or GOG copy as second client; fakeclients for automation |
