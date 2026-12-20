# Testing strategy

What to run, and when, while working on witcher3-coop. Automated scenarios and machine setup are in
[test-automation.md](test-automation.md). Manual release scenarios for testers are in
[release-testing.md](release-testing.md).

Most of the code can be tested without the game. Only levels 3 and 4 need it, and they run on a single
machine that has a GPU, Steam and a licensed copy (the dev machine). GitHub-hosted runners can do levels 0–2.

## Levels

| Level | What | Needs the game | Time | Tool |
|---|---|---|---|---|
| 0 Static | shellcheck, PowerShell parse, balanced `{}` in `scripts/*.ws` (`tools/test/ws_braces.py`; the game reports no compile error), C build with warnings as errors for every target (the GTK window when GTK 3 development files are installed) | no | seconds | `tools/test.sh` |
| 1 Unit | protocol encode/decode, relay session logic, queues; plain C with `assert`, built and run natively on Linux; the launcher's core through its Linux CLI against a fake release and game dir, a fake Steam library with its Proton prefix and a fake process list (`tools/test/launcher.sh`), its parsers, `user.reg` edits and status lines (`launcher_test`), its Windows build under wine when wine is installed: store detection, wide paths, and the Linux build's dinput8 override read back by Wine (`tools/test/launcher-wine.sh`); the launch scripts' `report` against fake logs (`tools/test/report.sh`) | no | seconds | `tools/test.sh` |
| 2 Network integration | relay in Docker plus fakeclients: join, version reject, state relay, timeouts, packet loss and reordering | no | < 1 min | `tools/test.sh --net` |
| 3 Script compile | the game compiles our `.ws` files and logs our build marker | yes | ~1 min (the harness skips the intro movies with Space; ~4–5 min without `/dev/uinput`) | `tools/test/ingame.sh compile` |
| 4 In-game scenarios | the mod runs a scripted scenario in a real game against the relay and fakeclients, logs PASS/FAIL, quits | yes | 1–2 min each (main menu after ~10 s; +3 min if the intro movies play) | `tools/test/ingame.sh <scenario>` |
| 5 Manual | two real clients, gameplay feel, cross-store, Steam Deck | yes, ×2 | 15–60 min | [release-testing.md](release-testing.md) |

## When to run what

| Moment | Run |
|---|---|
| While editing C code | level 0 + 1 for the touched component |
| Before each ticket commit | levels 0, 1, 2 (full suite, all must pass) |
| A ticket that touches `scripts/` | + level 3 |
| A ticket that touches the plugin ↔ script boundary (natives, test mode) | + level 4 `smoke` |
| End of a ticket group, before review | levels 0–2 (`tools/test.sh --net`), level 3 `compile`, then once each (no series) the level 4 scenarios of the areas the group's diff touches (table below) |
| Full regression (`tools/test/regress.sh`: every scenario from a frozen worktree of the commit; `touch test-results/regress.stop` stops it between scenarios) | only for a release candidate, after a game or Proton update, or a change to the harness core (`tools/test/ingame.sh`, the shared part of `scripts/w3c_test.ws`: start, fixtures, PASS/FAIL); the reason goes into the report |
| After a relay deploy, and for a release candidate | the relay scenarios that can run against the public relay, with `RELAY_TARGET=ovh` (`docs/test-automation.md`, "Against the public relay"): `connect`, `send_state`, the `ghost*` scenarios, `world_sync`, `area_change`, `fast_travel`, `join_ingame`, `host_leave`, `lead_handover`, `player_death`, `peer_health`, `puppet_attack`, the `mob*`, `nest_*`, `snapshot_*`, `quest_*`, `dialog_*`, `duel_*` and `gold_*` scenarios (not `mob_wall` and `nest_find`: no relay). Probe first: an older relay makes the run exit 2 before the launch |
| Manual check of a group | the release scenarios that cover the group's features |
| After a game or Steam update | `w3-game-update` skill (`tools/re/exe_check.py`), then levels 3 and 4 `smoke` |
| After a Proton update | `tools/launch/linux.sh paths` (is the override still set?), then level 4 `smoke` |
| Release candidate | levels 0–4 + full [release-testing.md](release-testing.md) on Linux, Windows and Steam Deck |

Areas and their level 4 scenarios (`smoke` always):

| The diff touches | Scenarios |
|---|---|
| plugin ↔ script boundary (natives, `client/bridge.c`, test mode) | `smoke` |
| session, transport, relay (`client/net.c`, `client/session.c`, `shared/`, `server/`) | `connect`, `send_state`, `ghost_leave`, `version_mismatch`, `relay_down`, `relay_unresolved`, `relay_restart` |
| player puppets on foot (`scripts/w3c_puppet.ws`, `scripts/w3c_net.ws`) | `ghost`, `ghost_run`, `ghost_sprint`, `ghost_wall`, `ghost_skew_slow`, `ghost_skew_fast`, `ghost_toggle`, `ghost_transitions`, `ghost_bump`; the puppet's AI (`W3CPuppetStopAI`, `W3CPuppetFace`): also `puppet_noai`, `puppet_attack`, `ghost_horse`, `ghost_swim`, `ghost_boat`, `duel_attack` |
| horse, swimming, boat | `ghost_horse`, `ghost_gallop`, `ghost_swim`, `ghost_boat`, `ghost_boat_land`; the rider (`W3CPuppetRider*`): `horse_rider`, `horse_rider_bare` |
| looks (equipment, `scripts/w3c_core.ws` look code) | `ghost_look` |
| players' health and death (`scripts/w3c_health.ws`, STATE health and down bits) | `peer_health`, `player_death` |
| players' attacks on their puppets (`scripts/w3c_action.ws`, STATE action bits) | `puppet_attack` |
| the drawn sword on a puppet (`W3CPuppetSyncSword`, `W3CNetSwordFlags`, STATE sword bits) | `puppet_sword`, `ghost_look`, `puppet_attack` |
| duels (`scripts/w3c_duel.ws`, EVENT kind DUEL, the options page's Duel toggle) | `duel_host`, `duel_member`, `duel_attack`, `duel_referee` (T176b), `duel_sign_host`, `duel_sign_attack` (T188, T189, T209, T210), `duel_bomb_host`, `duel_bomb_attack` (T217, T218), `duel_bolt_host`, `duel_bolt_attack` (T228) |
| giving gold (`scripts/w3c_gold.ws`, EVENT kind GOLD, the options page's Give gold toggle) and the gift handshake both gold and items use (`scripts/w3c_gift.ws`) | `gold_give`, `gold_receive` (T197, T198); after a change to `w3c_gift.ws` also `item_give`, `item_receive`; the wire under loss: `tools/test.sh --net`, case `gold` (T194) |
| giving items (`scripts/w3c_item.ws`, EVENT kind ITEM, the options page's Drop gives, the `CR4InventoryMenu.FinalDropItem` wrap) | `item_give` (the inventory menu's drop, refusals, GOT, BACK refund, lapse refund rebuilt), `item_receive` (PARTs and the rebuild, stray GOT, unknown name, missing PARTs, a stack, PARTs for an item that joins a stack) (M12); after a change to `w3c_item.ws` also `gold_give`; the wire under loss: `tools/test.sh --net`, case `item`; level 1: `protocol_test` (ITEM names and bounds). Two real players, an expansion item the other lacks, and the in-game look of a received item: release scenario D17 |
| world, areas, fast travel, join in game (`scripts/w3c_world.ws`) | `world_sync`, `area_change`, `fast_travel`, `join_ingame` |
| the launcher's session password (`launcher/core.c` password and ini writing, `launcher/cli.c` password) | `join_ingame` with `SESSION_PASSWORD=1` (the session from the ini `launcher-cli password --random` wrote) |
| the session password typed in the game (`client/pwinput.c`, `client/pwtext.h`, `shared/password.h`, the `W3C_Pw*` natives, Online's Type password in `scripts/w3c_menu.ws`) | `pw_input` |
| the Co-op entry of the main and Esc menu (the `PopulateMenuData` and `OnItemActivated` wraps in `scripts/w3c_menu.ws`) | `coop_menu` |
| menus in a session (`W3CMenuNoPause` and `W3CMenuOthers` in `scripts/w3c_menu.ws`, `W3CNetKeepState` and `W3C_KeepState`, the state sent on while paused) | `menu_nopause`, `join_menu`, `panel_nopause` |
| open worlds (`scripts/w3c_menu.ws`, OPEN, LIST, WORLDS; the options page's Open world, Browse worlds, Join world) | `world_open`, `world_browse` (T234); the wire: `tools/test.sh --net`, cases `open-list`, `list-closed`, `list-full`, `list-page`, `list-limit`, `open-bad-token`, `list-version` |
| voice chat (`client/voice.c`, `client/voice_mix.h`, VOICE in `shared/protocol.h` and `server/relay.c`, the options page's Voice, Voice key, Voice volume, Mute player toggles) | `voice_hear` (T241); the wire: `tools/test.sh --net`, case `voice`; level 1: `voice_test` (Opus round trip, gain, pan, loss concealment and AGC math). A change to `client/voice_mix.h` needs `voice_test`; to the relay's VOICE bucket the `voice` case; to the playback or capture path `voice_hear`. Real microphone and push-to-talk keys: release scenario D14 only |
| finding each other (`scripts/w3c_find.ws`: world-map pins, party panel, travel; the puppet's minimap pin type in `scripts/w3c_puppet.ws`; `W3C_Rtt` and `W3C_Peer` field 12 in `client/`) | `map_pins` (T244), `map_arrows` (83h: the minimap arrows and the map's player arrow), `party_panel` (T246), `travel_peer` (T247), `travel_world` (T248); a pin type change: `ghost`, `area_change`; level 1: `session_test` (round trip). Two machines: release scenario D15 |
| party (`scripts/w3c_party.ws`: the Perform*FastTravelTeleport wraps, the Follow offer, the OnUserMapPinSet wrap and the partners' ping pins drawn by `w3c_find.ws`; EVENT kinds PING and FASTTRAVEL) | `ping_send`, `ping_receive`, `follow_peer` (our fast travel sends, an offer from another world ignored, Follow), `follow_world` (M13); after a change to `W3CFindTravelGo` or `W3CFindTravelTick` also `travel_peer`, `travel_world`; after a change to the `UpdateEntityPins` wrap also `map_pins`; the wire under loss: `tools/test.sh --net`, case `party`; level 1: `protocol_test` (PING and FASTTRAVEL bounds). Clicking a partner's pin, save and load after a mark, and two real players: release scenario D18 |
| shared quest experience (`scripts/w3c_xp.ws`, EVENT kind REWARD, the options page's Shared XP) and the save backup (`client/backup.c`, `client/backup_pick.h`, `W3C_BackupDone`) | `xp_host`, `xp_member` (M11); the wire: `tools/test.sh --net`, case `reward`; level 1: `protocol_test` (the REWARD name), `backup_test` (which saves are copied). The backup under Windows (Steam, GOG, Epic, a Documents folder moved or in OneDrive) is UNKNOWN until the owner's check (release scenario D16): start the game, join a session, and find `Documents\The Witcher 3\witcher3-coop-backup\<stamp>` with the newest five saves and `backup: <n> saves to <stamp>` in `witcher3-coop.log` |
| monsters (`scripts/w3c_mob.ws`) | `mob_client`, `mob_host`, `mob_nonhost`, the authority quits mid-fight: `host_leave`, `mob_fast`, `mob_save`, `mob_hit_client`, `mob_hit_host`; a new monster kind: `mob_ghoul` (mob_client with template 2), `mob_host_nest`; nests: `nest_find` (T125 spike), `nest_host`, `nest_client` (T130), a third player: `nest_fanout` (T172); monsters hurt members: `mobhit_host`, `mobhit_chase`, `mobhit_chase_ghoul`, `mobhit_client`, `mobhit_client_ghoul`, `mob_wall` (T134, T134b, T140, T145, `scripts/w3c_mobhit.ws`) |
| quests and dialogs (`scripts/w3c_quest.ws`, EVENT kind QUEST, STATE scene bit) | `quest_host`, `quest_member`, `dialog_host`, `dialog_member`; join in progress with three players: `snapshot_rejoin`, `snapshot_lead` (T172b); the lead notice with three players: `lead_handover` (T224) |

Local only (`RELAY_TARGET=ovh` refuses them):
- `relay_down` and `relay_unresolved`: no relay by design (the plugin is pointed at nothing).
- `relay_restart`: the harness restarts the relay container.
- `world_open`, `world_browse`: the public relay lists every open world, strangers' too.
- `version_mismatch`: it needs a relay with another version, then one at ours.
- `compile`, `smoke`, `nest_find`, `mob_wall`: no relay.

Over the internet the timing-sensitive scenarios can fail on latency or loss, not on a bug: `send_state` (a recorder counts STATEs per second), the ghost speed scenarios (`ghost`, `ghost_run`, `ghost_sprint`, `ghost_horse`, `ghost_gallop`, `ghost_skew_*`: a puppet's error is measured against the peer's latest position), `join_ingame` and `duel_host` (claims timed to 0.1 s). Repeat a failure once locally before calling it a bug.

A change that only adds a packet type no scenario uses yet (like EVENT before its first script) is covered by levels
0–2; its first script user brings the scenario.

Rules:
- `tools/test/ingame.sh` marks `out/` as in use (`test-results/out-in-use.pid`) until the game is gone, and
  `tools/build.sh` refuses to rebuild it meanwhile: a rebuild mid-run swaps the fakeclient and the sources under a
  running test.
- Test mode holds a no-save lock for the whole test session (T82): the game's 10 min autosave would otherwise write
  into the user's saves during a long scenario.
- A new behaviour ships with the smallest test that fails if it breaks: unit test for logic, a fakeclient
  case for protocol and relay behaviour, an in-game scenario only for behaviour that exists only in the game.
- A bug fix ships with a test that reproduced the bug.
- Do not write tests for code that does not exist yet. Each level gets its tooling when the first code that needs it lands.
- A launch that reaches the main menu does **not** mean the mod loaded: since patch 5.02 the game silently
  disables mods whose scripts fail to compile. Level 3 and 4 always assert our build marker in the log.

## What each component is tested with

| Component | Level 1 | Level 2 | Level 3–4 |
|---|---|---|---|
| `shared/` protocol | round-trip every packet type; reject bad magic, version, truncated packets | used by all | — |
| `server/` relay | session table, version check, peer timeout as pure functions | fakeclients through the Docker image | relay in Docker during in-game scenarios |
| `client/` plugin | queue and protocol glue (built natively, no Windows calls) | fakeclient talks to the relay the same way the plugin does | `smoke`, `connect` |
| `scripts/` | — | — | compile check, all in-game scenarios |
| `tools/launch/` | shellcheck, PowerShell parse | — | used by level 3–4 harness |
| `launcher/` | dry run, install, re-install, uninstall back to byte-identical, foreign backups, bad manifest lines, wrong sha256, missing archive, Proton prefix, override, running game or Wine (`launcher.sh`), report (`report.sh`), parsers, `user.reg`, texts, the session password (RFC 9106 Argon2id vector, our vector, length limits, word list) and the ini's `session=` line (`launcher_test`), `launcher-cli password` with stdin, `--random`, `--forget` and dry run (`launcher.sh`, `launcher-wine.sh`), Steam/GOG/Epic with missing drives and the override under wine (`launcher-wine.sh`); the GTK window by a headless screenshot when the window changes | — | manual: release scenario A with `Witcher3Coop.exe` on real Windows and `Witcher3Coop` on Linux and the Steam Deck |

## Network conditions

Level 2 runs on the loopback of the Docker bridge: no latency, no loss. `tc netem` in the relay container was never built
and cannot be: the relay runs with `--cap-drop=ALL`. Loss comes from the fakeclient (`--event-loss PCT` drops that share
of its own EVENT packets, data and acks; the `events` case runs both clients at 30%). The unreliable channel is not tested
under loss; the reliable channel must deliver every event exactly once and in order.

A failed level 2 run keeps every case's fakeclient output and the relay log in `test-results/<time>-net/` and prints
the path.
