# Test automation: environment and scenarios

Everything below is the plan for levels 2–4 of [testing.md](testing.md). Tooling marked *planned* gets
built together with the first code that needs it. Facts about the game runtime come from
[re/runtime-and-platforms.md](re/runtime-and-platforms.md); items marked U there are verified on the first run.

## Environment

### Any machine (levels 0–2)

- Linux with Docker (relay image, shellcheck `koalaman/shellcheck:stable`, PowerShell parse
  `mcr.microsoft.com/powershell`).
- Zig, version and targets in [CLAUDE.md](../CLAUDE.md#toolchain-and-commands).
- Python 3 (tools under `tools/re/`).
- GitHub-hosted `ubuntu-latest` can run this level unchanged.

### Game machine (levels 3–4), currently the dev machine

One-time setup:
1. The Witcher 3 Remastered installed through Steam (app 292030), started once without mods so the Proton prefix exists.
2. `tools/launch/linux.sh setup`: adds a `dinput8=native,builtin` override to the game's Proton prefix.
3. Mod installed with `tools/install.sh`: ASI loader, WitcherNativeBridge, our plugin, our scripts.
4. **Steam Cloud off for The Witcher 3** (Steam → game properties → General). Otherwise Cloud can overwrite
   fixture saves in `Documents/The Witcher 3/gamesaves`.
5. Fixture saves in `~/.local/share/witcher3-coop/fixtures/` (not in the repo: saves are large and personal).
   Each scenario names the save it needs (see below).
6. Optional debug console: `DBGConsoleOn=true` under `[General]` in `bin/config/base/general.ini`
   (game file: back it up first; a Steam "verify files" reverts it).
7. Scenarios are driven from scripts. The only input is Space, once a second from the launch until the main menu
   (`W3C-BUILD` in `scriptslog.txt`), which skips the intro movies (`tools/test/press_space.py`, a virtual uinput keyboard;
   `/dev/uinput` must be writable and the `uinput` module loaded, or the scenario exits 2 before the launch:
   `sudo modprobe uinput`, and `/etc/modules-load.d/uinput.conf` with the line `uinput` to keep it after a reboot). The key goes to the focused window, so do not switch windows while a test starts.
   Space is jump in the world, so it stops at the menu.

How a run works (`tools/test/ingame.sh <scenario> [timeout_s]`; implemented so far: `compile`, `smoke`, `connect`, `send_state`, `ghost_leave`, `ghost`, `ghost_run`, `ghost_horse`, `ghost_swim`, `ghost_boat`, `ghost_bump`, `version_mismatch`, `relay_down`, `relay_unresolved`, `relay_restart`, `fast_travel`, `area_change`, `ghost_look`, `world_sync`, `join_ingame`, `ghost_toggle`, `ghost_boat_land`, `ghost_transitions`, `ghost_sprint`; fakeclients so far: the recorder of `send_state` and the orbiter of `ghost_leave`, `ghost`, `ghost_run`, `ghost_horse`, `ghost_swim`, `ghost_boat`, `ghost_bump`, `fast_travel`, `area_change`, `ghost_look`, `world_sync`, `join_ingame`, `ghost_toggle`, `ghost_boat_land`, `ghost_transitions` and `ghost_sprint` (it orbits the first STATE it receives and moves its centre to a later STATE of that player with another area code, printing `RECENTRE <area>`; `--area-away FROM TO AREA` sends area code `AREA` from `FROM` to `TO` seconds of its orbit; `--look SLOT NAME` sends a look, one slot per 200 ms, and `--look-at S SLOT NAME` changes a slot from second `S` of its orbit on, printing `LOOK-CHANGED <slot>`; `--orbit-to R S` (up to 4, in rising seconds) changes the radius to `R` from second `S` of its orbit on; `--orbit-speed-alt V S` switches between `--orbit-speed` and `V` every `S` seconds of its orbit (not with `--orbit-to`); `--world SECONDS CODE` sends a time of day that starts at `SECONDS` after midnight and runs 15 game seconds a second, and weather code `CODE` (without it both are 0, unknown); the orbiter of `world_sync` starts with the relay, before the game joins, so it is player 1; `--mounted`, `--swimming` or `--sailing` set one STATE flag; `--flag-toggle S` turns MOUNTED on and off every `S` seconds; `--flags-at S FLAGS` (up to 4, in rising seconds) sends STATE flags `FLAGS` (0, or one of 1 mounted, 2 swimming, 4 sailing) from second `S` of its clock on; `--rate N` sends `N` STATEs a second instead of 20; `--time-scale F` runs its clock (orbit, toggle, world time) at `F` seconds a wall second, so its speed is the advertised one in the game's engine time: `ghost`, `ghost_run` and `ghost_sprint` pass the ratio of the script's `W3C-TEST-INFO clock` line)):
1. Start the relay container (`tools/test/relay.sh`, host port 40198) and the fakeclients the scenario needs.
2. Write `test=<scenario>` and, for a relay scenario, `relay=localhost`, `port=40198`, `session=<random>` (`key=value`, same parser as `witcher3-coop.ini`) into the test control file `bin/x64_dx12/witcher3-coop.test`. Steam does not pass
   the caller's environment to the game, so a file is the channel. The plugin reads it at startup and exposes
   it to scripts through a native function; no file means normal play.
3. Fixture scenarios: take a sha256 list of every file in `gamesaves/` (kept in the results dir), refuse (exit 2) if `gamesaves/w3cfixture.sav` or `.png` exists, then copy the fixture there under that name. A missing fixture exits 2 (`fixture <name> not found in <dir>`).
4. `tools/launch/linux.sh run` (no extra flags; `-silentcrash -noninteractivecrash` are candidates, effect U). Once the
   game process exists, Space is pressed every second until the main menu (item 7); the harness prints
   `ingame: main menu after N s`.
5. Scripts in test mode run the scenario (a world scenario: 12 s after the main menu the script loads the save named `w3cfixture`, unpauses the tutorial popup, runs the scenario from a player timer), log `W3C-TEST PASS <name>` or
   `W3C-TEST FAIL <name>: <reason>`, then call `theGame.RequestExit()`.
6. The harness follows `scriptslog.txt` and the plugin log with a timeout (default 420 s: unskipped intro movies take ~3 min; 600 s for fixture scenarios), kills the game 20 s after the result or on
   timeout, removes our `mods.settings` section before launch (patch 5.02 keeps a mod disabled after a compile error), removes the control file, removes exactly the two fixture files it created and compares the sha256 list again (a difference prints `ingame: user saves changed` and the exit code is 2; user files are never deleted or restored), stops the containers and copies all logs, relay log included, to `test-results/<timestamp>-<scenario>/`.
7. Exit code: 0 PASS, 1 FAIL, 2 timeout, the build marker never appeared (mod not loaded) or the mod was disabled by a script compile error.

Scripts are compiled at game start, and a launch that compiled them should not be used for testing (item data
can be incomplete). The harness therefore does one compile launch whenever `scripts/` changed since the last run.

Later options, not needed now: a self-hosted GitHub runner on the game machine running levels 3–4 under
`gamescope --backend headless`; a second game instance in a separate prefix via `umu-run` (needs a GOG copy or
works around Steam's single-instance rule, U).

## Log contract

The only place these strings are defined; scripts, the harness and the `w3-run` skill use them as written here.

| Line | Written by | Meaning |
|---|---|---|
| `W3C-BUILD <mod version>` | scripts, channel `W3C`, at game start | our scripts compiled and run |
| `W3C-PING 41 -> 42` | scripts, channel `W3C`, on the main menu | script → WitcherNativeBridge → plugin → script round trip works |
| `W3C-TEST PASS <scenario>` | scripts in test mode | scenario passed |
| `W3C-TEST FAIL <scenario>: <reason>` | scripts in test mode | scenario failed |
| `config test=<name>` | plugin, `bin/x64_dx12/witcher3-coop.log` | test control file read, scenario `<name>` active |
| `config test invalid` | plugin, same log | a `test=` value is not 1..31 chars of `[a-z0-9_-]`; no scenario runs |
| `net off: no config` / `net off: bad relay\|port\|session` | plugin, same log | network disabled (no ini or no `relay=`, or a bad key); no thread started |
| `config relay=<name>:<port> session=<first 4 hex digits>...` | plugin, same log | network enabled with these settings; `<name>` is the `relay=` value, an IPv4 literal or a host name; the digits are the top 16 bits of the routing id derived from the code, never the code (nor the key) |
| `relay <name> -> <a.b.c.d>` | plugin, same log | the network thread resolved `relay=` (a literal too) and sends there; again when the address changed (while unreachable the name is looked up at once and every 30 s). Every relay scenario needs `relay localhost -> 127.0.0.1` |
| `relay <name> -> <a.b.c.d> rejected` | plugin, same log | the name resolved to 0.0.0.0/8, multicast or broadcast (a blocking resolver's answer); counts as not resolved |
| `relay <name> not resolved, still trying` | plugin, same log | the name does not resolve; status -4, a new lookup every 5 s, the first JOIN after it succeeds |
| `relay <name> not resolved, keeping the old address` | plugin, same log | a lookup while the relay is unreachable failed; JOINs go on to the old address |
| `joined p=<n>` | plugin, same log | relay accepted the JOIN, own player id `n` |
| `config relay=<name>:<port>, no session: off until one is joined` | plugin, same log | a relay but no `session=`: the network thread runs with status 0 until the options page joins a code |
| `join session=<first 4 hex digits>...` / `left` | plugin, same log | the options page joined a code (leaving the old session first; the digits are the routing id's, as above) / left the session (status 0) |
| `net: p=<id> fails authentication (another code, or not a member)` | plugin, same log | a STATE or LOOK of player `id` did not open (a bad MAC); once per player and at most once a second. With another code the routing id differs, so in normal play it never appears |
| `net: p=<id> sends without our echo for 10 s (it does not hear us, or a replay)` | plugin, same log | a STATE of player `id` authenticates but has not echoed our instance for 10 s, so its instance is not bound (protocol-security.md, section 4); once per player. In normal play a peer echoes us within one STATE |
| `net failed: no random instance, not joined` | plugin, same log | the random source failed after the ACK: the plugin sends LEAVE and stays off |
| `W3C-TEST-INFO transition <step> flags <f>` / `W3C-TEST-INFO transition <step> followed in <s> s` | scripts, `ghost_transitions` | the peer's STATE flags changed (step 1..4) / the puppet's mode matched them (step 0..4, 0 the first walk) after `s` seconds |
| `W3C-TEST-INFO toggle horses <n> in <s> s` | scripts, `ghost_toggle` | horses spawned while the toggling peer's puppet was up, and for how long |
| `W3C-TEST-INFO join leaving` / `join rejoining` / `join new session` / `join digit changed` | scripts, `join_ingame` | the scenario turned Online off / on / New session on / changed the last code digit while online |
| `rejected version` | plugin, same log | relay runs another protocol or mod version; terminal, the net thread ends |
| `rejected full, still trying` | plugin, same log | party or address quota full; JOINs go on every 5 s and an ACK joins (status -2 until then; no reply for 20 s after the last REJECT full: unreachable) |
| `net failed: <what> <code>` | plugin, same log | WSAStartup, socket, connect or thread creation failed; game keeps running without network |
| `W3C-TEST-INFO tutorial unpaused` | scripts in a world scenario | the tutorial popup paused the world after the load and was unpaused (once per run) |
| `W3C-TEST-INFO point <i> <x> <y> <z>` | scripts, `send_state` | position of the player 1 s after the teleport to point `i` (1..3), 3 decimals; the harness compares it with the STATEs the recorder received |
| `W3C-TEST-INFO waiting for peer` | scripts, `ghost_leave`, `ghost`, `ghost_run`, `ghost_sprint`, `ghost_horse`, `ghost_swim`, `ghost_boat` | the world is ready (`ghost`: the player was moved to an open spot 2 s ago; `ghost_swim`, `ghost_boat`: into the fixture's river, and swims) and no puppet exists; the harness starts the orbiting fakeclient on seeing this line |
| `W3C-TEST-INFO puppet up <id>` | scripts, `ghost_leave`, `ghost`, `ghost_run`, `ghost_sprint`, `ghost_horse`, `ghost_swim`, `ghost_boat` | a puppet for peer `id` exists |
| `W3C-TEST-INFO ghost err <x.xx> gait <g> v <v.vv> ride <r> tp <n> swim <s> depth <d.dd> boat <b>` | scripts, `ghost`, `ghost_run`, `ghost_sprint`, `ghost_horse`, `ghost_swim`, `ghost_boat` | once per second from 5 s after the puppet appeared, 30 lines: 2D distance in metres from the puppet to the peer's latest received position (-1 = puppet gone); `g` is the move type last set on the puppet (0 before its first step, 1 walk, 2 run, 3 sprint), `v` the ground speed in m/s the engine reports; `r` 1 when the puppet sits on its horse, 0 on foot; `n` teleports of the puppet or its horse since sampling started; `s` 1 when the puppet swims, 0 when not; `d.dd` how deep the puppet is below the water surface (a swimmer floats 1.05 m deep); on a horse or in a boat `v` is the horse's or boat's speed measured over the last ≥ 0.5 s; `b` 1 when the puppet stands in its boat, 0 when not; in a boat `x.xx` is measured from the boat |
| `W3C-TEST-INFO boat samples done, waiting for the peer to leave` | scripts, `ghost_boat` | the 30 samples passed; the scenario now waits for the orbiter's LEAVE |
| `W3C-TEST-INFO bump d <d.dd> moved <m.mm> tp <n> collide <c> inside <i> err <e.ee>` | scripts, `ghost_bump` | once per second from 10 s after the puppet appeared: 2D distance in metres from the player to the puppet; how far the player is from where it stood before the peer came; teleports of the puppet since sampling started; `c` 1 when the puppet's body has character collisions on; `i` 1 while the peer's latest position is inside the player's body (closer than 1.2 m); `e.ee` the puppet's distance to the peer's latest position |
| `W3C status <n>` | scripts, every run with a relay configured | the player was told about a status change (`ShowNotification`); `n` is `W3C_Status()`. The first attempt (1) and changes during a loading screen are not announced; a re-join faster than a frame is never seen |
| `W3C-TEST-INFO waiting for relay restart` | scripts, `relay_restart` | the join was announced; the harness restarts the relay container on seeing this line |
| `relay unreachable, still trying` | plugin log | no reply to JOINs for 10 s; status -3, JOINs continue every 2 s |
| `rejoin: no pong for 5000 ms` | plugin log, `relay_restart` | the joined session got no PONG for 5 s; status 1 and a new JOIN at once |
| `W3C puppet look <id>` | scripts, channel `W3C`, normal play too | the puppet of peer `id` put on that peer's look: once all nine slots arrived, then on every change |
| `W3C peer left <id> <area> "<name>"` / `W3C peer arrived <id>` | scripts, channel `W3C`, normal play too | peer `id` sent another area code than ours after one equal to ours (`<area>` is its new code, `<name>` the world map's name for it, empty for none; the player sees "Player <id> left for <name>") / sent ours after another one ("Player <id> is here"); changes between two other areas, a peer's first state and area code 0 (unknown) are silent |
| `W3C world: time moved <diff> s to player <id>'s` / `W3C world: weather <name> from player <id>` | scripts, channel `W3C`, normal play too | the clock moved `diff` game seconds (the shorter way round) to the authority's time of day; a weather change to the authority's was requested (`scripts/w3c_world.ws`) |
| `W3C-TEST-INFO world player <own> authority <id> diff <d> weather <name> want <name> sets <n>` | scripts, `world_sync` | once per second: our player id, the authority's, its time of day minus ours in game seconds, our weather and its, and how often the clock was set |
| `W3C puppet up <id>` / `W3C puppet gone <id>` | scripts, channel `W3C`, normal play too | puppet of peer `id` spawned / removed |
| `W3C puppet mounted <id>` / `W3C puppet dismounted <id>` / `W3C puppet horse attach failed <id>` | scripts, channel `W3C`, normal play too | the puppet got its horse / left it / the attachment failed (the puppet stays on foot and tries again after 5 s) |
| `W3C-TEST-INFO clock <ratio>` | scripts, ghost scenarios | engine seconds per wall second over the 2 s before `waiting for peer` (0.1..1; a negative wall span counts as a midnight wrap, and a span of 0.5 s or less gives 1); `ingame.sh` passes it to the orbiter of `ghost`, `ghost_run` and `ghost_sprint` as `--time-scale` |
| `W3C-TEST-INFO open orbit <k>` / `W3C-TEST-INFO no open orbit` | scripts, `ghost_run`, `ghost_sprint`, `ghost_horse` | the spot the player was moved to: candidate `k` (0 = next to the player, then rings of 12 every 10 m up to 40 m) is the first whose orbit (6 m, 8 m) has all 24 chords on the navmesh within 1 m of its height; with none the scenario fails (`no spot with a clear orbit`) |
| `W3C puppet boat refused <id>: no water` | scripts, channel `W3C`, normal play too | peer `id` sails, but the static ground under its position is less than 1 m below the water level: no boat, the puppet stays on foot; once per refusal streak |
| `W3C puppet boarded <id>` / `W3C puppet disembarked <id>` / `W3C puppet boat failed <id>` | scripts, channel `W3C`, normal play too | the puppet got its boat (a sailing peer) / left it / the boat could not be spawned or the puppet not attached (it tries again after 1 s) |
| `exe ok` / `exe mismatch <timestamp>` | plugin, `bin/x64_dx12/witcher3-coop.log` | exe build check result |

## Scenarios

Scenario details below are a draft. Packet names, limits and timeouts follow `shared/protocol.h` once it exists.

Each scenario lists the fixture save, the peers it starts and the assertions. "Since" is the first feature
that needs it; scenarios are written when that feature starts, not earlier.

### Level 2 (relay + fakeclients, no game)

| Name | Steps | Pass when |
|---|---|---|
| `join` | client joins session 1 (JOIN → CHALLENGE → JOIN_COOKIE → JOIN_ACK) | `JOIN_ACK` with a player id |
| `version-reject` | client with another mod version joins | `JOIN_REJECT`, reason "version" |
| `protocol-reject` | client of the previous protocol version joins (`--protocol N-1`) | `JOIN_REJECT` "version" stamped with that client's protocol version (handshake frame) |
| `cookie` | a client answers the CHALLENGE with a wrong cookie (`--bad-cookie`), then one with the right cookie joins the same session | the first sees a CHALLENGE, gets no reply (exit 4) and the relay logs no join; the second gets player id 1 |
| `bad-token` | B joins; A joins, then sends STATE and LEAVE with a wrong member token; a recorder pings with a wrong token, then with its own | B gets no STATE and no LEAVE of A, the relay logs no leave; no PONG for the wrong token, PONGs for the right one; every STATE, LEAVE and PONG any fakeclient receives in any case carries its own token (`TOKEN-MISMATCH`, checked over all case outputs) |
| `relay-state` | A and B join, A sends 20 `STATE`/s for 5 s | B receives ≥ 95 % of A's states; A never receives its own |
| `flood` | B records, A sends 500 `STATE`/s and a `LOOK` every fourth for 3 s (`fakeclient --rate 500 --look ...`); C joins another session meanwhile | B gets 150..215 of A's `STATE`s and `LOOK`s together, some `LOOK`s among them (the relay forwards 40 a second per member after a burst of 80); C is answered; the relay logs `limit s=<hint>... p=<id> <addr> dropped <n>` for A, at most once a second. `<hint>` is the top 16 bits of the session's routing id; the fakeclient prints it as its first line, `HINT <hex>` |
| `log-limit` | a native relay; 80 clients join at once, one session each | the join lines and the `suppressed <n>` counts add up to 80, and some were suppressed (50 member lines a second) |
| `look` | A and B join, A sends a look (`--look`, one slot per 200 ms) and changes its armour at 3 s (`--look-at`) | B gets every slot, A's steel sword, the armour and then the empty armour slot, all with B's token; A never receives its own |
| `isolation` | A in session 1, B in session 2 | no packets cross sessions |
| `session-code` | clients with session codes `0x5e5500000000b125` and `0x5e5500000001957e` (their routing ids share the low half, the header field, and differ in the high half) | both get player id 1; no STATE crosses, not even one the other key cannot open (`UNOPENED`) |
| `capture` | B joins with `--dump FILE` (every datagram it sends and receives, raw), A joins the same session (code `0x1122334455667788`) and sends STATEs for 3 s | B prints A's first STATE (x 5.000, y 0.000, z 0.000: it opens and validates it); the dump holds B's own JOIN_COOKIE, neither half of the code (4 bytes each, little-endian) nor A's first x, y, z as plaintext floats. No case may print `UNOPENED` (a STATE or LOOK this client's key cannot open: forwarded from another session) |
| `timeout` | A goes silent | relay drops A after 10 s; B gets `LEAVE` |
| `leave` | A and B join, A quits after 1 s | B gets `LEAVE` for A; the relay logs a leave, not a timeout |
| `full-party` | 5 clients join, a 6th tries | 6th gets `JOIN_REJECT`, reason "full" |
| `netem` (not yet automated) | `relay-state` under loss, latency and reordering | still ≥ 90 % delivered, no crash |
| `move` | one client (fixed local port) joins 801, then JOINs 802, rejoins 801 and leaves, then JOINs 802 | the JOIN to 802 while in 801 gets no reply; after the LEAVE it is ACKed (3 ACKs); one `join s=<hint>...` in the relay log (the relay logs only the top 16 bits of the routing id) |
| `orbit` | A joins and moves normally; B joins with `--orbit 5` and circles A's first position | A sees ≥ 40 states from B, all 5 ± 0.1 m (x/y) from A's first position |
| `garbage` | random bytes, truncated headers, wrong magic | relay ignores them and stays up |
| `ip-limit` | a native relay with `--max-per-ip 2`; 2 clients join from loopback, 4 more try other sessions; then one with the default quota; then invalid `--max-per-ip` values | the 4 get `JOIN_REJECT` "full"; the relay log has one `reject full` line and, while running, `reject suppressed 3` (rejects have their own budget of one line a second; join, leave, timeout and limit lines share one of 50 a second, counted in `suppressed <n>`); the default relay admits 8 and rejects the 9th; invalid values exit 2 |

### Level 3–4 (in game)

| Name | Since | Fixture save | Peers | Pass when |
|---|---|---|---|---|
| `compile` | first build | none (main menu) | — | build marker in `scriptslog.txt`; the mod is not disabled in `mods.settings` |
| `smoke` | first build | none | — | build marker; native call `W3C_Ping(41)` returns 42; plugin log shows `exe ok` |
| `connect` | position sync | `white-orchard` | relay | within 10 s of control: `W3C_Status() == 2` and `W3C_PlayerId() > 0` |
| `ghost` | position sync, animated movement | `white-orchard` | relay + 1 fakeclient on engine time (`--orbit 3 --orbit-speed 0.8 --world 1800 2 --seconds 90` + `--time-scale`; started when the script logs `waiting for peer`) | the player is moved to an open spot first; a puppet appears (≤ 120 s); in ≥ 90 % of 30 one-second samples (from 5 s after it appeared) it is ≤ 1.5 m from the peer's latest position and gait run or sprint in ≤ 20 %; vanishing mid-test fails; measured mean 0.29 m at `v` 0.85 (T70). Whether the legs animate is a manual look |
| `ghost_run` | run gait | `white-orchard` | relay + 1 fakeclient on engine time (`--orbit 6 --orbit-speed 4.0 --seconds 90` + `--time-scale`; `GHOST_RUN_SPEED` changes the speed); the player is first moved to a spot whose orbit is clear (`open orbit`): round the fixture's start it crosses obstacles and the puppet stops against them every lap (T72) | every sample within 4.5 m, gait run in ≥ 80 % and never sprint, no teleport while sampling and mean `v` above 2.0 m/s (one `v` sample swings 1.5–3.4 m/s while running); the script fails when no spot has a clear orbit; measured within 3.3 m (T72). At 2.4 m/s it keeps up (within 1.9 m) but `v` reads below the mean; precision is checked by `ghost` |
| `ghost_sprint` | run/sprint switches (T72) | `white-orchard` | relay + 1 fakeclient on engine time (`--orbit 8 --orbit-speed 4.0 --orbit-speed-alt 6.6 3 --seconds 90` + `--time-scale`), clear orbit as in `ghost_run` | every sample within 6 m, at most 2 teleports while sampling (a sprinting puppet that turns round past its lead point stands until the stuck teleport after 1.5 s; backlog), ≥ 5 samples each with gait sprint and run and ≥ 3 changes between run and sprint, gait run or sprint in ≥ 80 %, mean `v` above 2.0 m/s; the script fails when no spot has a clear orbit; measured within 4.8 m, 0–2 teleports (T72) |
| `ghost_horse` | mounted peer | `white-orchard` | relay + 1 fakeclient (`--orbit 8 --orbit-speed 0.9 --mounted --seconds 90`, ~1.5 m/s in the game below 15 fps: a walk; the horse walks up to ~1.75 m/s and trot or gallop is not checked); the player is first moved to a spot whose 8 m orbit is clear (`open orbit`, as `ghost_sprint`) | the puppet sits on a horse in every sample; every sample within 3 m; at most 1 teleport while sampling and a mean horse speed above 0.8 m/s. Measured (T74): with the horse turned toward its move direction, mean error 1.47 m, max 1.64, no teleport; before, 7.17 m and a teleport every 4–5 s |
| `ghost_boat` | sailing peer | `white-orchard` | relay + 1 fakeclient (`--orbit 2.5 --orbit-speed 0.8 --sailing --seconds 75`); the script first moves the player into the fixture's river, as in `ghost_swim` | the puppet stands in its boat in every sample; the player can never board that boat (its `OnBoatTrigger` and both mount interaction components exist and are off, the player never reads `IsOnBoat()`); the boat within 3 m of the peer's latest position in 90 % (it glides toward the lead point) and its mean speed above 0.4 m/s (a boat left at the orbit's centre would be within 3 m too); at most 3 teleports while sampling; after the orbiter's LEAVE the puppet goes and no entity tagged `w3c_boat` remains (within 60 s) |
| `ghost_bump` | collisions with a puppet | `white-orchard` | relay + 1 fakeclient (`--orbit 3 --orbit-to 0.5 8 --orbit-to 3 50 --orbit-speed 0.8 --seconds 120`: 3 m out, from 8 s of its orbit 0.5 m around the standing player, inside the player's body, from 50 s 3 m out again) | one sample a second from 10 s after the puppet appeared; in every sample the player stays within 0.5 m of where it stood before the peer came (a puppet walking into the player shoved it 0.9 m in a second, one starting to move beside it 0.75 m; bodies switched on while they overlap shove it 1.3 m) and the puppet teleported at most 3 times; while the peer is inside the player's body the puppet waits 0.9-2.0 m from the player in ≥ 90 % of at least 10 samples, with character collisions on from the third such sample (without collisions it walked through, 0.16-0.34 m, T61); once the orbit widens it follows again (within 1.5 m of the peer in 3 samples in a row within 15). The script cannot walk the player into a standing puppet: whether the engine then blocks the player is a manual check |
| `ghost_swim` | swimming peer | `white-orchard` | relay + 1 fakeclient (`--orbit 2.5 --orbit-speed 0.8 --swimming --seconds 90`); the script first moves the player into the fixture's river (x 4.82, y 48.93, 3.2 m deep, T38) and fails if it does not swim | the puppet swims in every sample; every sample within 1.5 m (below the orbit radius); within 0.5 m of swimming depth (1.05 m below the surface) in 90 % (on the river bed it would be ~3.2 m deep; the peer's own height is not used: a diving peer is deeper); at most 3 teleports while sampling; afterwards `ingame.sh` checks that ≥ 100 STATEs from the game reached the orbiter, all with the swimming flag (the sender path) |
| `ghost_leave` | position sync | `white-orchard` | relay + 1 fakeclient (`--orbit 5 --seconds 20`, started when the script logs `waiting for peer`, ends with LEAVE) | no puppet before the peer; a puppet (tag `w3c_peer_<id>`) appears; after the LEAVE it is gone within 1 s of the peer's last state (engine time; the 3 s silence timeout would be too late) and was up ≥ 5 s. The oneliner removal is not checked (the module's list is private) |
| `send_state` | position sync | `white-orchard` | relay + 1 recording fakeclient (`fakeclient --record`: joins, sends only a PING per second, prints every packet, never leaves; output in `fakeclient.log`) | script teleports the player to P0+(5,0), P0+(0,5), P0+(5,5), 3 s each; after the script's PASS the harness fails the run unless every `W3C-TEST-INFO point` has a STATE (other player id than the recorder's, x/y within 0.5 m, area != 0) in `fakeclient.log` and the recorder saw ≤ 21 STATE/s |
| `version_mismatch` | join status | `white-orchard` | relay started with `--mod-version 99.0.0` | `W3C_Status() == -1` within 30 s of control and exactly one notification (`W3C status -1`) in the 5 s after |
| `relay_down` | join status | `white-orchard` | none: the plugin is pointed at port 40197, where nothing listens | `W3C_Status() == -3` within 30 s of control and exactly one notification (`W3C status -3`) in the 5 s after |
| `relay_unresolved` | name lookup | `white-orchard` | none: `relay=w3c-test.invalid` (never resolves, RFC 6761) | `W3C_Status() == -4` within 30 s of control and exactly one notification (`W3C status -4`) in the 5 s after; the harness also needs exactly one `not resolved, still trying` line |
| `ghost_look` | puppet look | `white-orchard` | relay + orbiter with a look: no armour, both swords and scabbards; the starting armour from 40 s of its orbit | the puppet wears the steel sword and the silver scabbard and no armour, then the armour, as the same entity (no respawn); the harness also needs the player's own armour (slot 0) and hair (slot 6) in the orbiter's `LOOK` lines |
| `area_change` | peer area change | `white-orchard` | relay + orbiter with `--area-away 20 40 4`, started on `waiting for peer` | the puppet comes up, is gone while the peer reports area 4 and comes up again; the harness also needs one `W3C peer left <id> 4 "<name>"` (name not empty) followed by one `W3C peer arrived <id>` in `scriptslog.txt` |
| `fast_travel` | world change | `white-orchard` | relay + orbiter (`--orbit 3 --orbit-speed 0.8`), started on `waiting for peer` | the puppet comes up; the player moves 30 m (puppet still up, status 2), then `ScheduleWorldChangeToMapPin` to Velen/Novigrad (no autosave); in the new area the orbiter's puppet comes up within 60 s with status 2 and the same player id; the harness also needs exactly one `joined` and no `rejoin:` in the plugin log and `RECENTRE 4` in `fakeclient.log` |
| `world_sync` | time of day and weather follow player 1 | `white-orchard` | relay + orbiter (`--orbit 3 --orbit-speed 0.8 --world 1800 2 --seconds 86400`), started with the relay so that it is player 1: 00:30 and a rain storm | once the authority's state is here, one sample a second: within 10 samples the game's time of day is within 300 game seconds of the orbiter's and its weather is `WT_Rain_Storm`, with the clock set once; then 10 more samples in step, with no set while the previous sample was more than 50 game seconds inside the 300 s slack (the orbiter's clock runs on wall time, the game's on engine time: they drift apart, and a set past the slack is right). The harness also checks that the game's own STATEs carry a time of day and a weather code; in `ghost` (the game is player 1, the orbiter advertises 00:30 and a storm with `--world 1800 2`) the script log has no `W3C world:` line |
| `join_ingame` | joining and leaving from the options page (T60) | `white-orchard` | relay + orbiter (`--orbit 3 --orbit-speed 0.8 --seconds 400`), started on `waiting for peer`; the harness backs up `dx12user.settings` and puts it back afterwards | joined from the control file, the page shows its code; Online off: status 0 (left); Online on: status 2 again and the orbiter's puppet comes; New session: joined to a new code, the puppet is gone, Online stays on and New session is off again; the last digit changed while online: that code is joined. Each step within 20 s (the puppet within 60 s). The harness checks the plugin log (`joined p=`, `left`, three `join session=`, four `joined p=`), a `leave` in the relay log, and that no log holds the whole code |
| `ghost_toggle` | horse spawn limit (T68) | `white-orchard` | relay + orbiter (`--orbit 4 --orbit-speed 0.8 --flag-toggle 0.2 --seconds 30`), started on `waiting for peer`, ends with LEAVE | while the puppet is up, at most one horse spawn a second (plus one) and at least 5 in all; it lived 10 s or more; after the LEAVE no entity with the tag `w3c_horse_<id>` is left |
| `ghost_transitions` | state changes (T71) | `white-orchard` | relay + orbiter (`--orbit 4 --orbit-speed 0.8`, flags 0, then 1 from 12 s, 0 from 27 s, 2 from 39 s, 0 from 51 s; `--seconds 80`), started on `waiting for peer` | the flags arrive in that order; each step's mode (on its horse / swimming, by both the puppet's state and the NPC's / in a boat, as flag bits; a live puppet throughout) matches within 3 s and keeps it until the next change, which may come only after it matched; from 3 s after the dismount on no entity tagged `w3c_horse_<id>` exists; PASS 5 s into the last walk. Swimming happens on land: only the state is checked, not the depth |
| `ghost_boat_land` | boat only on water (T69) | `white-orchard` | relay + orbiter (`--orbit 3 --orbit-speed 0.8 --sailing --seconds 90`) on land, started on `waiting for peer` | the puppet comes up and stays up for 20 s; no entity tagged `w3c_boat` exists at any time; the boat spawn was refused (`W3C puppet boat refused <id>: no water`) |
| `relay_restart` | re-join | `white-orchard` | relay; the harness runs `docker restart` on `waiting for relay restart` | status 2 on every frame from 25 s to 40 s (engine time) after the request; the harness also needs `joined`, exactly one `rejoin:`, `joined` in the plugin log |

Fixture saves (create once, by hand, at the named spot; each folder holds `fixture.sav`, `fixture.png` and a `README.txt` with the in-game spot and the source of the save; the harness copies the first two to `gamesaves/w3cfixture.*` for a run):
- `white-orchard`: start of the game, White Orchard, outside combat, daytime.
