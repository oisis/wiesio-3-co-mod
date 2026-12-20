#!/usr/bin/env bash
# Levels 3-4: run one scenario in the real game (Linux, Steam + Proton). See docs/test-automation.md.
#
#   ingame.sh <scenario> [timeout_s]     scenarios: compile, smoke, connect, send_state, ghost_leave, ghost, ghost_run, ghost_sprint, ghost_horse, ghost_gallop, ghost_swim, ghost_boat, ghost_bump, version_mismatch,
#                                        relay_down, relay_unresolved, relay_restart, fast_travel, area_change, ghost_look, puppet_sword, puppet_noai, world_sync,
#                                        join_ingame, ghost_toggle, ghost_boat_land, ghost_transitions, mob_client, mob_fast, mob_nonhost, host_leave, quest_host, quest_member, dialog_host, dialog_member, ghost_wall, ghost_skew_slow, ghost_skew_fast, mob_host, mob_save, mob_hit_client, mob_hit_host, mob_ghoul, mob_host_nest, nest_find, horse_seat, horse_look, horse_rider, horse_rider_bare, nest_host, nest_fanout, nest_client, snapshot_rejoin, snapshot_lead, lead_handover, mobhit_host, mobhit_chase, mobhit_chase_ghoul, mobhit_client, mobhit_client_ghoul, mob_wall, peer_health, player_death, puppet_attack, duel_host, duel_member, duel_attack, duel_referee, duel_sign_host, duel_sign_attack, duel_bomb_host, duel_bomb_attack, duel_bolt_host, duel_bolt_attack, gold_give, gold_receive, item_give, item_receive, world_open, world_browse, voice_hear, map_pins, map_arrows, menu_nopause, join_menu, panel_nopause, coop_menu, party_panel, travel_peer, travel_world, xp_host, xp_member. Default timeout 420 s (intro movies,
#                                        ~3 min), 600 s for scenarios that load a fixture save.
#
#   RELAY_TARGET=ovh ingame.sh <scenario>   against the public relay (scenarios that need a relay and leave it alone)
#   SESSION_PASSWORD=1 ingame.sh <scenario>  the game's session comes from witcher3-coop.ini, written by
#                                            out/launcher-cli password --random (M14), not from the control file; the
#                                            page's saved values name another code with Online on (=off: Online off)
#
# Exit: 0 PASS, 1 FAIL, 2 timeout, mod not loaded or mod disabled, fixture missing, user saves changed, the game crashed, ovh refused or unreachable.
# Logs go to test-results/<timestamp>-<scenario>/.
set -euo pipefail

# The whole run is one function that ends in exit: bash parses it before running it and never reads past its call, so
# an edit to this file during a run cannot shift it (T86; edits hit running scenarios three times). Not indented, so
# the scenario lines stay where tools/test/regress.sh reads them.
main() {
cd "$(dirname "$0")/../.."

SCENARIO=${1:-}
[[ $SCENARIO =~ ^[a-z0-9_-]{1,31}$ ]] || { echo "usage: $0 <scenario> [timeout_s]" >&2; exit 2; }

# Scenario -> fixture save and relay (empty = none)
FIXTURE=""
RELAY=""
RECORDER=""  # a recording fakeclient joins the relay session
# The game process: its command line starts with the Windows path of witcher3.exe; its comm is "MainThread", so
# pgrep -x cannot find it, and a bare "witcher3.exe" also matches other commands that mention it (a reviewer's prompt).
GAME_RE='^[A-Za-z]:\\.*\\witcher3\.exe( |$)'
# After a crash the game's CrashReporter.exe asks whether to send the report and keeps Steam's launch alive until it is
# answered: Steam then ignores every -applaunch ("WaitingPrevProcess"). Stopping it sends nothing ("Don't send").
REPORTER_RE='^[A-Za-z]:\\.*\\crashreporter\\CrashReporter\.exe( |$)'
ORBIT=()     # fakeclient arguments of an orbiting peer, started when the script waits for one
CLOCK=""     # the orbiter runs on the game's engine time (--time-scale from the script's clock line)
SKEW=1       # with CLOCK: its clock runs SKEW times ours (a peer whose engine runs slower, its speeds overstated)
EARLY=""     # the orbiter starts with the relay instead, before the game joins: it is player 1
KEEP_USER=""  # the scenario writes the user settings (options page): back them up and restore them afterwards
RELAY_ARGS=()  # extra relay arguments
NO_RELAY=""  # relay= value of a relay that does not answer: a port where nothing listens, or a name that never resolves
RESTART=""   # the relay container restarts when the script asks for it
UPDATE=""    # the relay is replaced by one at our version when the script asks for it
QUEST_IDS=""  # quest_member: the title ids of the orbiter's QUEST, as the script must show them
SECOND=()     # a second fakeclient (fakeclient2.log): starts once the script logs W3C-TEST-INFO start second peer
SECOND_EARLY=""  # the second fakeclient starts right after the early orbiter, before the game joins: it is player 2
KILL_SECOND=""   # "stop orbiter" kills the second fakeclient instead of the orbiter
THIRD=()      # a third fakeclient (fakeclient3.log): starts once the script logs W3C-TEST-INFO start third peer
LOCAL_ONLY=""   # open worlds are listed to everyone: only on the local relay (RELAY_TARGET=ovh refused)
PRESET_OPEN=""   # the user settings start with OpenWorld on (it must be off once the page ticks)
OTHER_SESSION="" # the fakeclients' session is another than the game's
WORLD_PEER=()    # world_open: a fakeclient that joins the game's open world (--join-open), started once the world is open
SNAP_IDS=""   # quest_host: the fixture's tracked quest and highlighted objective, the snapshot's ids
case $SCENARIO in
    connect) FIXTURE=white-orchard RELAY=1 ;;
    pw_input) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 ;; # M15: the session password typed in the game
    send_state) FIXTURE=white-orchard RELAY=1 RECORDER=1 ;;
    ghost_leave) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 5 --seconds 20) ;;
    # the peer mounts and dismounts every 0.2 s for 30 s, then leaves: at most one horse a second, none left behind
    ghost_toggle) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 4 --orbit-speed 0.8 --flag-toggle 0.2 --seconds 30) ;;
    # walk, ride, walk, swim (on land: only the mode is checked), walk; 12-15 s each
    ghost_transitions) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 4 --orbit-speed 0.8 --flags-at 12 1 --flags-at 27 0 --flags-at 39 2 --flags-at 51 0 --seconds 80) ;;
    # 0.8 m/s of engine time (CLOCK, T70): a slow walk; the walking puppet tops out at 1.9 m/s (docs/re, T19a).
    # The CLOCK orbiters live 150 s of wall time: 35 s of engine time from the clock line to the last sample even at 0.25.
    # it advertises 00:30 and a rain storm, which the game (player 1) must ignore
    ghost) FIXTURE=white-orchard RELAY=1 CLOCK=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --world 1800 2 --seconds 150) ;;
    # 4.0 m/s of engine time (GHOST_RUN_SPEED): the run gait throughout; ghost_sprint: 4.0 and 6.6 m/s every 3 s. Both on
    # a clear orbit the script picks: round the fixture's start obstacles stop the puppet every lap (docs/re, T72)
    ghost_run) FIXTURE=white-orchard RELAY=1 CLOCK=1 ORBIT=(--orbit 6 --orbit-speed "${GHOST_RUN_SPEED:-4.0}" --seconds 150) ;;
    # Another machine's clock (T98): the peer's speeds are in its engine seconds. ghost_wall: the orbiter on wall time
    # (engine/wall ratio 1 against ours 0.58-0.67), it says 2.4 m/s and runs 3.6-4.1 of our engine time; judged as
    # ghost_run. ghost_skew_slow: its clock 0.6 of ours, it says 6.6 (a sprint) and runs 4.0; judged as ghost_run (no
    # sprint sample). ghost_skew_fast: its clock 1.6 of ours, it says 2.5 and 4.0 and runs 4.0 and 6.4 (a sprint), the
    # speed switching every 5 s of its clock; judged as ghost_sprint (scripts/w3c_test.ws).
    ghost_wall) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 6 --orbit-speed 2.4 --seconds 150) ;;
    ghost_skew_slow) FIXTURE=white-orchard RELAY=1 CLOCK=1 SKEW=0.6 ORBIT=(--orbit 6 --orbit-speed 6.6 --seconds 150) ;;
    ghost_skew_fast) FIXTURE=white-orchard RELAY=1 CLOCK=1 SKEW=1.6 ORBIT=(--orbit 8 --orbit-speed 2.5 --orbit-speed-alt 4.0 5 --seconds 150) ;;
    ghost_sprint) FIXTURE=white-orchard RELAY=1 CLOCK=1 ORBIT=(--orbit 8 --orbit-speed 4.0 --orbit-speed-alt 6.6 3 --seconds 150) ;;
    # a mounted peer at a walk, 1.5 m/s of engine time (GHOST_HORSE_SPEED; a horse walks up to ~1.75 m/s, T31), on the
    # clear 8 m orbit the script picks (a horse turns in arcs, T30)
    ghost_horse) FIXTURE=white-orchard RELAY=1 CLOCK=1 ORBIT=(--orbit 8 --orbit-speed "${GHOST_HORSE_SPEED:-1.5}" --mounted --seconds 150) ;;
    # a mounted peer at a gallop, 6.0 m/s of engine time (a horse gallops at ~6.1; between trot and gallop it alternates
    # both, T79), on a clear 16 m orbit the script picks: a ride along a road bends gently (an 8 m circle slows it, T78)
    ghost_gallop) FIXTURE=white-orchard RELAY=1 CLOCK=1 ORBIT=(--orbit 16 --orbit-speed "${GHOST_GALLOP_SPEED:-6.0}" --mounted --seconds 150) ;;
    # a swimming peer circling the player, who swims in the fixture's river (the script moves the player there, T38)
    ghost_swim) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2.5 --orbit-speed 0.8 --swimming --seconds 90) ;;
    # T139: the orbiter is there so we are in a session; we are killed and get up
    player_death) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2.5 --orbit-speed 0.8 --seconds 300) ;;
    # T138: the orbiter sends 40 % health; we stand at half
    peer_health) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2.5 --orbit-speed 0.8 --health 40 --seconds 300) ;;
    # T124, T141: an action every 0.1 s, the kind 1, 2, 3 in turn once a second: the puppet plays the latest at most once per 0.4 s
    puppet_attack) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2.5 --orbit-speed 0.8 --attack 0 --attack-every 0.1 --seconds 300) ;;
    # a sailing peer circling the player in the same river; it leaves after 75 s, which must take its boat away
    ghost_boat) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2.5 --orbit-speed 0.8 --sailing --seconds 75) ;;
    # a sailing peer orbiting the player on land: no boat, the puppet stays on foot
    ghost_boat_land) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --sailing --seconds 90) ;;
    # the orbiter circles 3 m out, from 8 s of its orbit 0.5 m around the player (its puppet would walk into the player),
    # from 50 s 3 m out again
    ghost_bump) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 3 --orbit-to 0.5 8 --orbit-to 3 50 --orbit-speed 0.8 --seconds 120) ;;
    version_mismatch) FIXTURE=white-orchard RELAY=1 UPDATE=1 RELAY_ARGS=(--mod-version 99.0.0) ;;
    relay_down) FIXTURE=white-orchard NO_RELAY=127.0.0.1 ;;
    relay_unresolved) FIXTURE=white-orchard NO_RELAY=w3c-test.invalid ;;  # .invalid never resolves (RFC 6761)
    relay_restart) FIXTURE=white-orchard RELAY=1 RESTART=1 ;;
    # T125 spike: the nests round the fixture, the nearest one blown up by script
    nest_find) FIXTURE=white-orchard ;;
    # S2 spike (83c): an NPC seated on a riderless horse by vanilla's rider sequence; geralt_npc and a 'rider' control
    horse_seat) FIXTURE=white-orchard ;;
    horse_look) FIXTURE=white-orchard ;;
    # the peer walks, rides from 10 s, walks from 50 s, rides again from 85 s with steel drawn, walks with it from 115 s,
    # new armour at 25 s (T332)
    horse_rider) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 8 --orbit-speed 1.5 --flags-at 10 1 --flags-at 50 0 --flags-at 85 33 --flags-at 115 32 --look 0 'Starting Armor'
        --look 1 'Starting Pants' --look 2 'Starting Boots' --look 3 'Starting Gloves' --look 6 'Half With Tail Hairstyle'
        --look 4 'Long Steel Sword' --look 7 'scabbard_steel_nomansland_01' --look-at 25 0 'Lynx Armor' --seconds 160) ;;
    # T381: the same with no armour, trousers, boots or gloves: the rider shows Geralt's bare body (screenshots, by eye)
    horse_rider_bare) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 8 --orbit-speed 1.5 --flags-at 10 1 --flags-at 50 0 --flags-at 85 33 --flags-at 115 32
        --look 6 'Half With Tail Hairstyle' --look 4 'Long Steel Sword' --look 7 'scabbard_steel_nomansland_01' --seconds 160) ;;
    # T145: a bite's line of sight, at the fixture's spot in the village
    mob_wall) FIXTURE=white-orchard ;;
    # T134: we are the authority at the wolf pack, the wolves fight us; the orbiter's puppet (player 2) keeps within 1 m
    # of us, so wolves facing us face it: MOBHITs go to it
    mobhit_host) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 1 --orbit-speed 0.3 --follow --seconds 86400) ;;
    # T134b: we stand by a wolf, the orbiter (player 2) circles that spot 1 m out and stays when we step 25 m away
    # mobhit_chase_ghoul: the same at the ghoul nest (template 2)
    mobhit_chase|mobhit_chase_ghoul) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 1 --orbit-speed 0.2 --seconds 86400) ;;
    # T134: the orbiter is the authority with the wolf pack (mob_client); 120 s into its orbit a MOBHIT for no such mob
    # (refused), then 300 damage from mob 1
    mobhit_client) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --world 43200 1
        --mobs 2091581588 6 --mobhit 300 120 --seconds 86400) ;;
    # T140: the same pack as ghouls (template 2): their MOBHIT of 300 must hurt us by less than 300 too
    mobhit_client_ghoul) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --world 43200 1
        --mobs 2091581588 6 --mob-kind 2 --mobhit 300 120 --seconds 86400) ;;
    # the player moves 30 m, then changes world (to Velen and Novigrad); the orbiter follows our area (RECENTRE)
    fast_travel) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --seconds 400) ;;
    # the orbiter wears no armour, both swords in scabbards, then the starting armour from 40 s of its orbit on
    ghost_look) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --look 1 'Starting Pants' --look 2 'Starting Boots'
        --look 3 'Starting Gloves' --look 4 'Long Steel Sword' --look 5 'Witcher Silver Sword' --look 6 'Half With Tail Hairstyle'
        --look 7 'scabbard_steel_nomansland_01' --look 8 'scabbard_silver_1_01' --look-at 40 0 'Starting Armor' --seconds 300) ;;
    # 83e: both swords worn, the steel one drawn from 60 s, the silver one from 80 s, none from 100 s, a swing a second
    puppet_sword) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2.5 --orbit-speed 0.3 --look 4 'Long Steel Sword'
        --look 5 'Witcher Silver Sword' --look 7 'scabbard_steel_nomansland_01' --look 8 'scabbard_silver_1_01'
        --flags-at 60 32 --flags-at 80 64 --flags-at 100 0 --attack 1 --attack-every 1 --seconds 300) ;;
    # 83f: a walk round us; the puppet faces where it walks and ignores our drawn sword
    puppet_noai) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2.5 --orbit-speed 0.6 --seconds 300) ;;
    # the orbiter reports area 4 (Velen and Novigrad) from 20 s to 40 s of its orbit, then White Orchard again
    area_change) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --area-away 20 40 4 --seconds 120) ;;
    # player 1 (joined before the game) advertises 00:30 and a rain storm (weather code 2, scripts/w3c_world.ws); it runs
    # through the game's start until cleanup ends it
    # the options page leaves, re-joins (the orbiter's puppet comes) and starts a new session (it goes)
    join_ingame) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --seconds 400) ;;
    world_sync) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --world 1800 2 --early-state --seconds 86400) ;;
    # player 1 (the world authority, noon and clear) sends the White Orchard wolf pack as 6 wolves around itself; record 0
    # dies at 100 s of its orbit, id 2 is knocked down, burns, bleeds and is poisoned from 102 to 122 s (T118), the pack stops at 130 s (its orbit starts with the game's first state, ~35 s before the
    # script's clock; scripts/w3c_test.ws, mob_client)
    mob_client) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --world 43200 1 --mobs 2091581588 6
        --mob-dead-at 100 --mob-state 15 102 122 --mobs-until 130 --seconds 86400) ;;
    # the pack at a run: circles of 20-25 m at 0.15 rad/s, 3-3.75 m/s of wall time (~5-6.5 of engine time at the usual
    # ratio): the takeover and the error at speed (scripts/w3c_test.ws, mob_fast)
    mob_fast) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --world 43200 1 --mobs 2091581588 6
        --mob-radius 20 --mob-turn 0.15 --seconds 86400) ;;
    # the game is the world authority (the recorder joins first but sends no STATE) and sends its wolf pack (T95)
    mob_host) FIXTURE=white-orchard RELAY=1 RECORDER=1 ;;
    # T130: we are the authority 12 m from the ghoul nest; the orbiter (player 2) blows it: a NEST for an unknown nest,
    # then for this one 20 s into its orbit
    nest_host) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --nest -1439519343 20 --seconds 86400) ;;
    # T172: as nest_host with a third player (the second fakeclient, player 3): the authority sends it the orbiter's blow
    # (at 35 s, so the third has joined)
    nest_fanout) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --nest -1439519343 35 --seconds 86400)
        SECOND=(--orbit 4 --orbit-speed 0.5 --follow --seconds 86400) ;;
    # T172b: we lead; the orbiter (player 2) leaves at 30 s and the second fakeclient joins right after (the same id,
    # within W3CPeerGoneTime): each membership gets one snapshot
    snapshot_rejoin) FIXTURE=white-orchard RELAY=1 SNAP_IDS="546202 546203" ORBIT=(--orbit 3 --orbit-speed 0.8 --leave-at 30 --seconds 86400)
        SECOND=(--orbit 3 --orbit-speed 0.8 --seconds 86400) ;;
    # T172b: the orbiter (player 1) leads, we are 2, the second fakeclient 3; the orbiter is killed (no LEAVE): while it
    # is only quiet nothing is sent, once it is gone we lead ("lead from 1 to 0") and player 3 gets our snapshot
    snapshot_lead) FIXTURE=white-orchard RELAY=1 EARLY=1 SNAP_IDS="546202 546203" ORBIT=(--orbit 3 --orbit-speed 0.8 --world 43200 1
        --seconds 86400) SECOND=(--orbit 4 --orbit-speed 0.5 --seconds 86400) ;;
    # T224: we are player 3 under the early orbiter (player 1, the lead, LEAVE at 70 s of its clock) and the early second
    # fakeclient (player 2): the lead goes 1 to 2; then player 2 is killed and the third fakeclient joins as the free id 1
    # while it is only quiet: the lead goes 2 to 1 once player 2 is gone (scripts/w3c_test.ws, lead_handover)
    lead_handover) FIXTURE=white-orchard RELAY=1 EARLY=1 SECOND_EARLY=1 KILL_SECOND=1
        ORBIT=(--orbit 3 --orbit-speed 0.8 --orbit-peer 3 --world 43200 1 --leave-at 70 --seconds 86400)
        SECOND=(--orbit 4 --orbit-speed 0.5 --orbit-peer 3 --world 43200 1 --seconds 86400)
        THIRD=(--orbit 5 --orbit-speed 0.4 --orbit-peer 3 --world 43200 1 --seconds 86400) ;;
    # T130: the orbiter is the authority and blows the nest 70 s into its orbit (ours starts ~35 s later, then the
    # move to the nest)
    nest_client) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --world 43200 1
        --nest -1439519343 70 --seconds 86400) ;;
    # T127: the same at the ghoul nest: its ghouls go out as template 2 (scripts/w3c_test.ws, mob_host_nest)
    mob_host_nest) FIXTURE=white-orchard RELAY=1 RECORDER=1 ;;
    # T126: mob_client with ghoul puppets (template 2) in place of the wolves
    mob_ghoul) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --world 43200 1 --mobs 2091581588 6
        --mob-kind 2 --mob-dead-at 100 --mob-state 15 102 122 --mobs-until 130 --seconds 86400) ;;
    # the pack of mob_client, claimed here; the script raises the save events during the claim (T99)
    mob_save) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --world 43200 1
        --mobs 2091581588 6 --seconds 86400) ;;
    # the pack of mob_client: the player hits record 0, the authority (the orbiter) must receive the HITs (T105) and kills
    # it after 2 of them (T111)
    mob_hit_client) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --world 43200 1
        --mobs 2091581588 6 --mob-dead-after 2 --seconds 86400) ;;
    # the game is the authority; the orbiter (player 2) sends two refused HITs, then two knockdown EFFECTs (T110, T121) and a valid HIT (T106) in turn
    mob_hit_host) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --hit 10 --effect 1 --seconds 86400) ;;
    # T158: player 1 (the authority) sends the pack, then quits at 110 s of its orbit (~75 s of the script's clock, after
    # the takeover): the pack goes back to our game and we lead (scripts/w3c_test.ws, host_leave; the notice after the 30 s of W3CPeerGoneTime)
    # T168: by Willi; dialog_host, we talk to him and the orbiter records our STATEs; dialog_member, the orbiter's STATEs
    # carry W3C_STATE_SCENE (16) from 20 to 25 s, 27 to 40 s (within 10 s of the first: no notice) and 45 to 55 s (a notice)
    dialog_host) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 1 --orbit-speed 0.3 --follow --seconds 86400) ;;
    dialog_member) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 1 --orbit-speed 0.3 --follow --flags-at 20 16 --flags-at 25 0 --flags-at 27 16 --flags-at 40 0
        --flags-at 45 16 --flags-at 55 0
        --seconds 86400) ;;
    # T164: quest_host, we lead and the orbiter's QUEST is refused; quest_member, the orbiter leads and its QUEST is shown
    # (the title ids are those quest_host sends from the fixture: Q001's and its objective "go with Nilfgaardians")
    quest_host) FIXTURE=white-orchard RELAY=1 SNAP_IDS="546202 546203" ORBIT=(--orbit 3 --orbit-speed 0.8 --quest 546202 0 1 20 --seconds 86400) ;;
    quest_member) FIXTURE=white-orchard RELAY=1 EARLY=1 QUEST_IDS="546202 351665" ORBIT=(--orbit 3 --orbit-speed 0.8 --follow
        --world 43200 1 --quest 546202 351665 1 60 --seconds 86400) ;;
    host_leave) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --world 43200 1 --mobs 2091581588 6
        --leave-at 110 --seconds 86400) ;;
    # the same pack from player 2, not the authority: nothing changes here
    mob_nonhost) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --world 43200 1 --mobs 2091581588 6 --seconds 400) ;;
    # T176b duels (docs/m7-design.md section 7; scripts/w3c_test.ws has each timeline). Clocks are the fakeclient's, in wall
    # seconds from its first STATE; the game's engine runs ~0.6 of them. duel_host: we are player 1, the orbiter (player 2)
    # swings every 0.25 s (swing n at 0.25 n s, counter n & 255) and sends: 6 self-challenge, 10 challenge, 14 cancel, 18
    # challenge (left to lapse), 98 challenge (the script accepts); claims 0.1 s after the swings at 102, 104, 108, 110 (hits),
    # 105.9 for the swing at 106 (before its STATE: held, then a hit), 110.6 the counter of 110 again (no-swing), 112.6 counter 66
    # (never seen: no-swing), 114.1, 116.1, 118.1 (hits), 129.1 for a swing from 9 m (--orbit-to 9 at 128 s, 2 at 131 s: reach),
    # 142.1 (hit), 142.35 the next swing (rate), 144.1 (the tenth hit: the duel ends), 156.1 (no-duel). The refused claims are
    # 12 s or more apart: refusals are logged for the first three, then 5 s of engine time apart.
    duel_host) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2 --orbit-speed 0.3 --attack 1 --attack-every 0.25
        --orbit-to 9 128 --orbit-to 2 131
        --duel-at 6 1 2 0 --duel-at 10 1 1 0 --duel-at 14 8 1 0 --duel-at 18 1 1 0 --duel-at 98 1 1 0
        --duel-at 102.1 6 1 152 --duel-at 104.1 6 1 160 --duel-at 105.9 6 1 168 --duel-at 108.1 6 1 176 --duel-at 110.1 6 1 184
        --duel-at 110.6 6 1 184 --duel-at 112.6 6 1 66 --duel-at 114.1 6 1 200 --duel-at 116.1 6 1 208 --duel-at 118.1 6 1 216
        --duel-at 129.1 6 1 4 --duel-at 142.1 6 1 56 --duel-at 142.35 6 1 57 --duel-at 144.1 6 1 64 --duel-at 156.1 6 1 112
        --seconds 400) ;;
    # T176b: the orbiter is the host (player 1); we challenge it (the script), it starts at 80 s, hits us down to 9, 7, 5, 3
    # points at 86, 92, 98, 104 s and ends the duel as the winner at 112 s. The second fakeclient (player 3) sends an op 7
    # naming player 1 every 6 s of its clock from 20 s on: dropped (not-authority)
    duel_member) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 3 --orbit-speed 0.3 --follow --world 43200 1
        --duel-at 80 3 1 0 --duel-at 86 7 1 9 --duel-at 92 7 1 7 --duel-at 98 7 1 5 --duel-at 104 7 1 3 --duel-at 112 4 1 1
        --seconds 86400)
        SECOND=(--orbit 3 --orbit-speed 0.5 --follow --orbit-peer 2 --duel-at 20 7 1 1 --duel-at 26 7 1 1 --duel-at 32 7 1 1
        --duel-at 38 7 1 1 --duel-at 44 7 1 1 --duel-at 50 7 1 1 --duel-at 56 7 1 1 --duel-at 62 7 1 1 --seconds 86400) ;;
    # T176b: the orbiter is the host (player 1); we challenge it (the script), it starts the duel at 80 s and ends it without a
    # winner at 140 s (reason distance); between them the script swings six times at its puppet and each swing that reaches is claimed to it
    duel_attack) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 2 --orbit-speed 0.2 --follow --world 43200 1
        --duel-at 80 3 1 0 --duel-at 140 4 0 5 --seconds 86400) ;;
    # T176b: we are player 1; player 2 (swings every 1 s: swing n at n s) challenges 3 at 30 s, player 3 accepts at 36 s of its
    # clock (it starts a few seconds after player 2); claims 0.1 s after the swings at 52, 54, 56 s; player 3 forfeits at 70 s
    duel_referee) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 1.5 --orbit-speed 0.3 --orbit-peer 1 --attack 1 --attack-every 1
        --duel-at 30 1 3 0 --duel-at 52.1 6 3 52 --duel-at 54.1 6 3 54 --duel-at 56.1 6 3 56 --seconds 400)
        SECOND=(--orbit 2 --orbit-speed 0.3 --orbit-peer 1 --duel-at 36 2 2 0 --duel-at 70 5 2 0 --seconds 400) ;;
    # T188: signs against us as the host and the victim. The orbiter (player 2, a sign action every 0.25 s: action n at 0.25 n s,
    # counter n & 255) challenges at 12 s (the script accepts); claims 0.1 s after the action, arg 3 = counter | sign * 256:
    # 40.1 a sword claim (160) for a sign action (no-swing), 44.1 Aard (176 + 256: accepted, effect 5), 45.05 Igni (180 + 512:
    # rate: 0.95 s of wall time, 0.57 to 0.95 s of engine time, past the 0.5 s hit gap and inside the 1 s sign gap), 50.1 Igni (200 + 512: accepted, effect 2), 56.1 Igni (224 + 512) from 9 m (--orbit-to 9 at 55 s, 2 at 58 s: reach);
    # 68.1 Yrden (16 + 768: accepted, effect 6), 74.1 Axii (40 + 1024: accepted, effect 5; no bomb sign is sent here);
    # 80 the orbiter forfeits. Accepted claims are 6 s of wall time (3.6 of engine time) apart, the sign gap is 1 s.
    duel_sign_host) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2 --orbit-speed 0.3 --attack 2 --attack-every 0.25
        --orbit-to 9 55 --orbit-to 2 58
        --duel-at 12 1 1 0 --duel-at 40.1 6 1 160 --duel-at 44.1 6 1 432 --duel-at 45.05 6 1 692 --duel-at 50.1 6 1 712
        --duel-at 56.1 6 1 736 --duel-at 68.1 6 1 784 --duel-at 74.1 6 1 1064 --duel-at 80 5 1 0 --seconds 400) ;;
    # T189: the orbiter is the host (player 1); we challenge it, it starts at 80 s; we cast an Igni (a real one, then simulated
    # casts: Aard, Aard alternate, Igni, Igni from 8 m, Yrden from 2 m, Yrden from 4 m (no claim), Axii from 4 m, Quen (no
    # claim)); it answers with HITs leaving 9, 8 and 7 points with the effects 5, 2 and 6 (9 + 5 * 256, 8 + 2 * 256,
    # 7 + 6 * 256) at 120, 126 and 160 s and ends the duel at 190 s (reason distance)
    duel_sign_attack) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 2 --orbit-speed 0.2 --follow --world 43200 1
        --duel-at 80 3 1 0 --duel-at 120 7 1 1289 --duel-at 126 7 1 520 --duel-at 160 7 1 1543 --duel-at 190 4 0 5 --seconds 86400) ;;
    # T217 (Sprint 71): bombs against us as the host and the victim. The orbiter (player 2) sends actions of kind 1, 2, 3 in turn
    # a second each, 4 a second (--attack 0 --attack-every 0.25): action n at 0.25 n s, kind (n / 4) % 3 + 1, counter n & 255;
    # claims 0.1 s after the action: challenge at 12 s; 39.1 sign 5 for action 156 (a sword: refused no-swing, after the hold);
    # 44.1 Grapeshot for action 176 (kind 3: accepted, 9 left, effect 5), 50.1 Dancing Star (200: 8 left, effect 2), 56.1 White
    # Frost (224: 7 left, effect 6), 62.1 Devil's Puffball (248: 6 left, no effect); 70 the orbiter forfeits.
    duel_bomb_host) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2 --orbit-speed 0.3 --attack 0 --attack-every 0.25
        --duel-at 12 1 1 0 --duel-at 39.1 6 1 1436 --duel-at 44.1 6 1 1456 --duel-at 50.1 6 1 1736 --duel-at 56.1 6 1 2528
        --duel-at 62.1 6 1 2040 --duel-at 70 5 1 0 --seconds 400) ;;
    # T218: the orbiter is the host (player 1, EARLY): it starts at 80 s and ends the duel at 140 (distance); we throw a Grapeshot
    # (again until its blast claimed) and a Dancing Star at its puppet
    duel_bomb_attack) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 2 --orbit-speed 0.2 --follow --world 43200 1
        --duel-at 80 3 1 0 --duel-at 140 4 0 5 --seconds 86400) ;;
    # T228 (Sprint 74): crossbow bolts against us as the host. As duel_bomb_host (action n at 0.25 n s, kind (n / 4) % 3 + 1,
    # counter n & 255), sign 11 (arg 3 = counter + 2816): challenge at 12 s; 39.1 a bolt claim for action 156 (a sword: refused
    # no-swing); 44.1 for action 176 (kind 3: accepted, 9 left, no effect), 50.1 for action 200 (8 left); 56 the orbiter forfeits.
    duel_bolt_host) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2 --orbit-speed 0.3 --attack 0 --attack-every 0.25
        --duel-at 12 1 1 0 --duel-at 39.1 6 1 2972 --duel-at 44.1 6 1 2992 --duel-at 50.1 6 1 3016 --duel-at 56 5 1 0 --seconds 400) ;;
    # T228: the orbiter is the host (player 1, EARLY): it starts at 80 s and ends the duel at 200 (distance), time for up to 10
    # shots at its puppet (slow orbit: 0.05) from 4 m until a bolt claims
    duel_bolt_attack) FIXTURE=white-orchard RELAY=1 EARLY=1 ORBIT=(--orbit 2 --orbit-speed 0.05 --follow --world 43200 1
        --duel-at 80 3 1 0 --duel-at 200 4 0 5 --seconds 86400) ;;
    # M9 open worlds (docs/tickets/m9-open-worlds.md): world_open, we are host of a session alone: closed it is not listed, open
    # (OpenWorld on) a --join-open peer finds and joins it, closed again it is gone after 4 s. world_browse, OpenWorld preset on in
    # the user settings; a peer hosts an open world (area 1) in another session, we Browse, pick world 0 and join it
    # M9 voice: open mic (the page, user settings kept); the orbiter sends a 440 Hz tone from 3, 20 (from 20 s) and 60 m
    # (from 40 s): the game plays it louder near, silent far (plugin log), and the orbiter records the game's VOICE
    # M10: a partner pin on the world map; the panel with the orbiter's health; travel to it 420 m away (at the ghoul nest, same area); travel to it in
    # area 4 (the Novigrad world, on the ground under Velen's default spawn, which is 186 m up) from White Orchard
    map_pins) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 40 --orbit-speed 0.3 --seconds 400) ;;
    # T321: in a session with the orbiter, the inventory and the map do not pause the world; the Esc menu is probed
    menu_nopause) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 10 --orbit-speed 0.3 --seconds 400) ;;
    # T380: the Esc menu is open when the orbiter joins
    join_menu) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 6 --orbit-speed 0.3 --early-state --seconds 400) ;; # STATEs from the start, as a player
    coop_menu) FIXTURE=white-orchard KEEP_USER=1 ;; # T304: the Co-op entry of the pause menu
    # T382: the character, alchemy and journal panels do not pause the world with a partner in the session
    panel_nopause) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 10 --orbit-speed 0.3 --seconds 400) ;;
    # 83h: close enough for the minimap; the orbit moves the arrow
    # ARROW_ORBIT=200: the partner beyond the minimap's reach (its arrow at the rim, judged on a screenshot)
    map_arrows) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit "${ARROW_ORBIT:-15}" --orbit-speed 2 --seconds 400) ;;
    party_panel) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 ORBIT=(--orbit 10 --orbit-speed 0.3 --health 80 --seconds 400) ;;
    travel_peer) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 ORBIT=(--orbit 3 --orbit-speed 0.3 --area-away 20 900 1
        --away-at -29.6 417.9 14.2 --seconds 900) ;;
    travel_world) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 ORBIT=(--orbit 3 --orbit-speed 0.3 --area-away 30 900 4
        --away-at 53.2 -6.0 11.0 --seconds 900) ;;
    # M13 party (scripts/w3c_test.ws has each timeline): ping_send, our two map pins go to the orbiter;
    # ping_receive, the orbiter's pings at 10 and 15 s (the second replaces the first, on
    # our map) and at 40 s in world 4 (not on our map); follow_peer, our fast travel reaches the orbiter, then its offer that
    # left world 4 (at 30 s, its STATE in ours) is ignored and the one at 50 s that left ours (its STATE already in world 4,
    # 45..70 s: a receiver that read it late) followed to the woesong_bridge signpost; follow_world, its offer to a
    # Velen signpost at 20 s followed to area 4. A vanilla fast travel requests an autosave: the test session's save lock
    # keeps it from writing (witcherscript-api.md §8.5), the harness checks the user's saves
    ping_send) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 ORBIT=(--orbit 3 --orbit-speed 0.3 --seconds 400) ;;
    ping_receive) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 ORBIT=(--orbit 3 --orbit-speed 0.3 --ping-at 10 1 65 15
        --ping-at 15 1 -55 -35 --ping-at 40 4 1589 -920 --seconds 400) ;;
    follow_peer) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 ORBIT=(--orbit 3 --orbit-speed 0.3 --area-away 45 70 4
        --fasttravel-at 30 1 4 2 97 3 --fasttravel-at 50 1 1 2 97 3 --seconds 900) ;;
    follow_world) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 ORBIT=(--orbit 3 --orbit-speed 0.3 --fasttravel-at 20 4 1 27 1589 -920
        --seconds 900) ;;
    voice_hear) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 ORBIT=(--orbit 3 --orbit-to 20 20 --orbit-to 60 40 --orbit-speed 0.8 --voice 440 --seconds 400) ;;
    world_open) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 LOCAL_ONLY=1 WORLD_PEER=(--join-open --orbit 3 --orbit-speed 0.8 --seconds 400) ;;
    world_browse) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 LOCAL_ONLY=1 PRESET_OPEN=1 OTHER_SESSION=1
        ORBIT=(--open 1 --orbit 3 --orbit-speed 0.8 --seconds 400) ;;
    # T197 giving gold, we give (scripts/w3c_test.ws has the timeline). The orbiter (player 2, 2 m away, 30 % of its EVENTs lost)
    # answers GOT for id 1 (100) at 20 s of its clock, never for id 2 (200), and leaves at 45 s: the 200 come back 30 s of engine time later
    gold_give) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2 --orbit-speed 0.3 --event-loss 30 --gold-at 20 2 1 100 --leave-at 45
        --seconds 86400) ;;
    # T198 giving gold, we receive: GIVE id 7 (250) at 15 s, a stray GOT id 99 at 20 s, GIVE id 8 (50) at 30 s; 30 % of its EVENTs lost
    gold_receive) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2 --orbit-speed 0.3 --event-loss 30 --gold-at 15 1 7 250
        --gold-at 20 2 99 10 --gold-at 30 1 8 50 --seconds 86400) ;;
    # M12 giving items (scripts/w3c_test.ws has each timeline): item_give, we give (through the inventory menu's drop, then
    # directly) and the orbiter answers GOT id 1 at 25 s, BACK id 2 at 35 s and leaves at 50 s; item_receive, the orbiter gives
    # (PARTs and GIVE id 7 at 15 s, a stray GOT at 20 s, an unknown name at 25 s, missing PARTs at 30 s, a stack at 35 s, a
    # crafted ability for one more of that stack at 40 s)
    item_give) FIXTURE=white-orchard RELAY=1 KEEP_USER=1 ORBIT=(--orbit 2 --orbit-speed 0.3 --event-loss 30 --item-at 25 2 1 1 -
        --item-at 35 3 2 3 - --leave-at 50 --seconds 86400) ;;
    item_receive) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 2 --orbit-speed 0.3 --event-loss 30 --item-at 15 260 7 1 autogen_steel_base
        --item-at 15 1284 7 2 autogen_steel_dmg --item-at 15 144129 7 1 "Short sword 1" --item-at 20 2 99 1 -
        --item-at 25 1 8 1 w3c_no_such_item --item-at 30 131073 9 1 "Short sword 1" --item-at 35 1 10 5 "Dwarven spirit"
        --item-at 40 260 11 1 autogen_steel_base --item-at 40 65537 11 1 "Dwarven spirit" --seconds 86400) ;;
    # M11 shared quest experience (scripts/w3c_test.ws has each timeline): xp_host, our own reward goes to the orbiter by
    # name; xp_member, the orbiter leads and sends rewards (too soon, unknown, granted, again, with SharedXP off)
    xp_host) FIXTURE=white-orchard RELAY=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --seconds 86400) ;;
    xp_member) FIXTURE=white-orchard RELAY=1 EARLY=1 KEEP_USER=1 ORBIT=(--orbit 3 --orbit-speed 0.8 --follow --world 43200 1
        --reward-at 10 q002_1_helped_herbalist --reward-at 15 w3c_no_such_reward --reward-at 140 q002_1_helped_herbalist
        --reward-at 145 q002_1_helped_herbalist --reward-at 165 q002_1_helped_herbalist --seconds 86400) ;;
esac
TIMEOUT=${2:-$([[ -n $FIXTURE ]] && echo 600 || echo 420)}
[[ $TIMEOUT =~ ^[1-9][0-9]*$ ]] || { echo "usage: $0 <scenario> [timeout_s]" >&2; exit 2; }

# RELAY_TARGET=ovh: the game and the fakeclients use the public relay (the player's path: no relay= or port= in the test
# file) instead of a container. Only scenarios that need a relay and leave it alone can; refused before anything starts.
RELAY_SSH=oisis-ovh  # the public relay's host (docs/test-automation.md): its log is read over ssh
RESULTS_SUFFIX=""
FC_RELAY=(--port 40198)  # where the fakeclients find the relay: the container
EXPECT_RELAY_LOG="relay localhost -> 127.0.0.1"  # the plugin log's line for the relay it resolved
ssh_relay() { timeout 30 ssh -o BatchMode=yes -o ConnectTimeout=10 "$RELAY_SSH" "$@"; }
case ${RELAY_TARGET:-local} in
    local) ;;
    ovh)
        if [[ -z $RELAY || -n $RESTART$UPDATE$NO_RELAY$LOCAL_ONLY || ${#RELAY_ARGS[@]} -gt 0 ]]; then
            echo "ingame: $SCENARIO cannot run against the public relay (it needs no relay, or restarts, replaces or configures one): run it locally" >&2
            exit 2
        fi
        [[ -x out/fakeclient ]] || { echo "ingame: out/fakeclient missing, run tools/build.sh first" >&2; exit 2; }
        relay_host=$(sed -n 's/^#define W3C_DEFAULT_RELAY "\(.*\)".*/\1/p' shared/protocol.h)
        relay_port=$(sed -n 's/^#define W3C_DEFAULT_PORT \([0-9]*\).*/\1/p' shared/protocol.h)
        relay_ip=$(getent ahostsv4 "$relay_host" | awk 'NR == 1 {print $1}' || true)
        [[ -n $relay_host && -n $relay_port && -n $relay_ip ]] || { echo "ingame: the public relay ${relay_host:-?} does not resolve (IPv4)" >&2; exit 2; }
        ssh_relay true || { echo "ingame: no ssh to $RELAY_SSH (the relay's log is read there): ssh -o BatchMode=yes $RELAY_SSH true failed" >&2; exit 2; }
        # one JOIN: an ACK (exit 0) or a reject (3) answers; the relay puts its own version in a reject
        probe_rc=0
        mkdir -p test-results
        timeout 20 out/fakeclient --host "$relay_ip" --port "$relay_port" --session "0x$(od -An -N8 -tx8 /dev/urandom | tr -d ' \n')" \
            --seconds 0 >test-results/ovh-probe.log 2>&1 || probe_rc=$?
        if [[ $probe_rc == 3 ]]; then
            relay_version=$(sed -n 's/^RELAY-VERSION //p' test-results/ovh-probe.log)
            if [[ -n $relay_version ]]; then
                echo "ingame: the public relay runs $relay_version, this build $(<VERSION): deploy the relay (deploy/README.md) or test locally" >&2
            else  # another protocol, or the relay is full
                echo "ingame: the public relay refused the probe: $(tail -n 1 test-results/ovh-probe.log)" >&2
            fi
            exit 2
        elif [[ $probe_rc != 0 ]]; then
            echo "ingame: the public relay $relay_host ($relay_ip:$relay_port) does not answer (exit $probe_rc)" >&2
            exit 2
        fi
        RESULTS_SUFFIX=-ovh
        FC_RELAY=(--host "$relay_ip" --port "$relay_port")
        EXPECT_RELAY_LOG="relay $relay_host -> $relay_ip"
        RELAY_SINCE=$(date -u -d '1 minute ago' +%Y-%m-%dT%H:%M:%SZ)  # a minute of slack for the clocks of both hosts
        ;;
    *) echo "ingame: RELAY_TARGET is local or ovh" >&2; exit 2 ;;
esac

paths=$(tools/launch/linux.sh paths)
GAME_DIR=$(sed -n 's/^game  *//p' <<<"$paths")  # the dir linux.sh run launches
DOCS=$(sed -n 's/^docs  *//p' <<<"$paths")
APPDATA=$(sed -n 's/^prefix  *//p' <<<"$paths")/drive_c/users/steamuser/AppData
[[ -n $GAME_DIR && -n $DOCS ]] || { echo "ingame: game or Documents dir not found (tools/launch/linux.sh paths)" >&2; exit 2; }
BIN=$GAME_DIR/bin/x64_dx12
STEAM_LOG=$(sed -n 's/^steam  *//p' <<<"$paths")/logs/console_log.txt
# The same Steam account plays the game on another device (the owner's Deck): Steam holds our launch at "waiting for
# user response to KickingOtherSession" and answering it would stop the owner's game. Never answered, never relaunched.
steam_kick_pending() {
    [[ -r $STEAM_LOG ]] || return 1
    grep -aE 'GameAction \[AppID 292030, ActionID [0-9]+\] : LaunchApp' "$STEAM_LOG" | tail -n 1 |
        grep -q 'waiting for user response to KickingOtherSession'
}
CONTROL=$BIN/witcher3-coop.test
# the plugin reads the ini before the control file: a relay or port there would take the game off the player's path
if [[ ${RELAY_TARGET:-local} == ovh ]] && grep -qiE '^[[:space:]]*(relay|port)[[:space:]]*=' "$BIN/witcher3-coop.ini" 2>/dev/null; then
    echo "ingame: $BIN/witcher3-coop.ini names a relay or port: move it away for RELAY_TARGET=ovh" >&2
    exit 2
fi
SETTINGS=$DOCS/mods.settings
USER_SETTINGS=$DOCS/dx12user.settings
USER_BACKUP=$USER_SETTINGS.w3c-test  # next to the original, not in test-results: it may hold the player's session code
INI=$BIN/witcher3-coop.ini
INI_BACKUP=$INI.w3c-test  # the same: the player's ini may hold a session=
if [[ -n ${SESSION_PASSWORD:-} ]]; then
    [[ -n $RELAY && -n $KEEP_USER ]] || { echo "ingame: SESSION_PASSWORD needs a scenario with a relay and KEEP_USER" >&2; exit 2; }
    [[ ! -e $INI_BACKUP ]] || { echo "ingame: $INI_BACKUP exists (an earlier run did not restore it): put it back first" >&2; exit 2; }
fi

pgrep -f "$GAME_RE" >/dev/null && { echo "ingame: witcher3.exe is already running" >&2; exit 2; }
if pgrep -f "$REPORTER_RE" >/dev/null; then
    echo "ingame: closing the crash reporter of an earlier crash (it blocks Steam's launch)"
    pkill -f "$REPORTER_RE" || true
    sleep 5
fi

RESULTS=test-results/$(date +%Y%m%d_%H%M%S)-$SCENARIO$RESULTS_SUFFIX
MARK=$RESULTS/mark
mkdir -p "$RESULTS"

FIXTURE_DIR=$HOME/.local/share/witcher3-coop/fixtures/$FIXTURE
FIXTURE_SAV=$DOCS/gamesaves/w3cfixture.sav
FIXTURE_PNG=$DOCS/gamesaves/w3cfixture.png
SAVES_BEFORE=$RESULTS/saves.sha256
placed=""
relay_up=""
recorder_pid=""
orbiter_pid=""
second_pid=""
third_pid=""
user_saved=""  # set once the player's dx12user.settings is backed up
ini_saved=""   # the same for witcher3-coop.ini (SESSION_PASSWORD)

save_hashes() { (cd "$DOCS/gamesaves" 2>/dev/null && find . -type f \( -name '*.sav' -o -name '*.png' \) -print0 | sort -z | xargs -0 -r sha256sum) || true; }

# The plugin backs up the newest saves at its first join (client/backup.c): what this run adds there is removed by
# the cleanup, nothing that existed before.
BACKUP_DIR=$DOCS/witcher3-coop-backup
BACKUP_BEFORE=""
backup_dir_existed=""
if [[ -d $BACKUP_DIR ]]; then
    backup_dir_existed=1
    BACKUP_BEFORE=$(ls -A "$BACKUP_DIR") || { echo "cannot list $BACKUP_DIR" >&2; exit 2; }
fi

# shellcheck disable=SC2329  # runs from the EXIT trap (cleanup)
remove_new_backups() {
    local name
    [[ -d $BACKUP_DIR ]] || return 0
    while IFS= read -r name; do
        [[ $name =~ ^[0-9]{8}_[0-9]{6}(\.tmp)?$ ]] || continue
        grep -qxF -- "$name" <<<"$BACKUP_BEFORE" || rm -rf -- "${BACKUP_DIR:?}/$name"
    done < <(ls -A "$BACKUP_DIR")
    [[ -n $backup_dir_existed ]] || rmdir "$BACKUP_DIR" 2>/dev/null || true
}

if [[ -n $FIXTURE ]]; then
    for f in fixture.sav fixture.png; do
        [[ -f $FIXTURE_DIR/$f ]] || { echo "fixture $FIXTURE not found in $FIXTURE_DIR" >&2; exit 2; }
    done
    if [[ -e $FIXTURE_SAV || -e $FIXTURE_PNG ]]; then
        echo "ingame: $FIXTURE_SAV or .png already exists, remove it by hand" >&2
        exit 2
    fi
    save_hashes >"$SAVES_BEFORE"
fi

# Space once a second from the launch until the main menu (W3C-BUILD) skips the intro movies; in the world Space is
# jump, so it stops there. A virtual uinput keyboard: the key goes to the focused window, the game after its launch.
space_pid=""
launched=0
launch_pending=""  # set from the launch until the game process shows up
start_space() {
    python3 -I tools/test/press_space.py >"$RESULTS/press_space.log" 2>&1 &
    space_pid=$!
}
# Without the skip every scenario sits through the intro movies (minutes): refuse before the launch instead.
if ! err=$(python3 -I tools/test/press_space.py --check 2>&1); then
    echo "ingame: the intro skip cannot use /dev/uinput (${err##*$'\n'}); load it with: sudo modprobe uinput" >&2
    exit 2
fi
stop_space() { [[ -z $space_pid ]] || { kill "$space_pid" 2>/dev/null || true; wait "$space_pid" 2>/dev/null || true; space_pid=""; }; }
watch_menu() {
    [[ -n $space_pid ]] || return 0
    fresh "$SLOG" && grep -q 'W3C-BUILD' "$SLOG" || return 0
    stop_space
    echo "ingame: main menu after $((SECONDS - launched)) s"
}

# The relay's log of this run into the file $1. Local: the container's. ovh: the public relay's log since the start of the
# run, only the lines of our sessions (their hints: the plugin log's "session=" hints and the fakeclients' HINT lines),
# filtered before anything is written. Non-zero when the log could not be read.
relay_log() {
    if [[ ${RELAY_TARGET:-local} != ovh ]]; then
        docker logs "$RELAY_NAME" >"$1" 2>&1 || true
        return
    fi
    local hints=$1.hints
    {
        [[ $BIN/witcher3-coop.log -nt $MARK ]] && sed -n 's/.*session=\([0-9a-f]\{4\}\)\.\.\..*/\1/p' "$BIN/witcher3-coop.log"
        sed -n 's/^HINT //p' "$RESULTS"/fakeclient*.log
    } 2>/dev/null | sort -u | sed 's/.*/s=&.../' >"$hints" || true
    ssh_relay kubectl -n witcher3-coop logs deploy/witcher3-coop-relay --since-time="$RELAY_SINCE" |
        { grep -F -f "$hints" || true; } >"$1"
}

# out/ is in use until the game is gone: tools/build.sh refuses to rebuild it while this pid lives.
IN_USE=test-results/out-in-use.pid

# shellcheck disable=SC2329  # runs from the EXIT trap
cleanup() {
    local f rc=$?
    set +e  # a failed step must not skip the fixture removal
    rm -f "$CONTROL"
    [[ -z $recorder_pid ]] || kill "$recorder_pid" 2>/dev/null || true
    # a killed (and reaped) fakeclient is skipped: its pid may belong to another process by now
    [[ -z $orbiter_pid || $orbiter_pid == "$killed" ]] || kill "$orbiter_pid" 2>/dev/null || true
    [[ -z $second_pid || $second_pid == "$killed" ]] || kill "$second_pid" 2>/dev/null || true
    [[ -z $third_pid ]] || kill "$third_pid" 2>/dev/null || true
    stop_space
    [[ -z $relay_up ]] || relay_log "$RESULTS/relay.log"
    [[ -z $relay_up || ${RELAY_TARGET:-local} == ovh ]] || relay_stop
    if [[ -n $launch_pending ]]; then  # Steam may still start the game we asked for after we gave up: stop it too
        echo "ingame: waiting up to 60 s for a game Steam may still start"
        for _ in $(seq 60); do pgrep -f "$GAME_RE" >/dev/null && break; sleep 1; done
    fi
    pkill -f "$GAME_RE" || true
    for _ in $(seq 10); do pgrep -f "$GAME_RE" >/dev/null || break; sleep 1; done
    pkill -KILL -f "$GAME_RE" || true
    [[ $(cat "$IN_USE" 2>/dev/null) != "$$" ]] || rm -f "$IN_USE"  # the game and our fakeclients are gone: out/ is free
    for f in "$DOCS/scriptslog.txt" "$BIN/witcher3-coop.log" "$BIN/dinput8.log" "$BIN/WitcherNativeBridge.log" "$SETTINGS"; do
        if [[ -f $f ]]; then cp "$f" "$RESULTS/"; fi
    done
    if [[ $user_saved == 1 ]]; then  # the game is gone: put the player's settings back
        if ! mv "$USER_BACKUP" "$USER_SETTINGS"; then
            echo "ingame: $USER_SETTINGS not restored, the original is $USER_BACKUP"
            rc=2
        fi
    elif [[ $user_saved == none ]]; then
        rm -f "$USER_SETTINGS"
    fi
    if [[ $ini_saved == 1 ]]; then
        if ! mv "$INI_BACKUP" "$INI"; then
            echo "ingame: $INI not restored, the original is $INI_BACKUP"
            rc=2
        fi
    elif [[ $ini_saved == none ]]; then
        rm -f "$INI"
    fi
    remove_new_backups
    if [[ -n $placed ]]; then
        rm -f "$FIXTURE_SAV" "$FIXTURE_PNG"
        if [[ $(save_hashes) != "$(cat "$SAVES_BEFORE")" ]]; then
            echo "ingame: user saves changed"
            echo "exit 2"
            rc=2
        fi
    fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT  # bash skips the EXIT trap on a signal it dies of: exit instead, so cleanup runs
trap 'exit 143' TERM
echo "$$" >"$IN_USE"  # after the trap: no exit can leave it behind
finish() { echo "$2"; echo "exit $1"; exit "$1"; }

# Patch 5.02 writes Enabled=false on a compile error and keeps the mod disabled after a fix: drop our section.
if [[ -f $SETTINGS ]]; then
    cp "$SETTINGS" "$RESULTS/mods.settings.before"
    awk '/^\[/ {skip = (tolower($0) ~ /^\[modwitcher3coop\]/)} !skip' "$SETTINGS" >"$SETTINGS.w3c-tmp"
    mv "$SETTINGS.w3c-tmp" "$SETTINGS"
fi
# the player's own options page values (maybe a real code with Online on) must not take part: drop our section
if [[ -n $KEEP_USER ]]; then
    [[ ! -e $USER_BACKUP ]] || finish 2 "ingame: $USER_BACKUP exists (an earlier run did not restore it): put it back first"
    if [[ ! -e $USER_SETTINGS ]]; then
        user_saved=none  # no settings file yet: cleanup removes the one the game writes
    else
        cp -p "$USER_SETTINGS" "$USER_BACKUP"
        user_saved=1  # only once the copy exists
        awk '/^\[/ {skip = (tolower($0) ~ /^\[w3coop\]/)} !skip' "$USER_SETTINGS" >"$USER_SETTINGS.w3c-tmp"
        mv "$USER_SETTINGS.w3c-tmp" "$USER_SETTINGS"
    fi
fi

if [[ -n ${SESSION_PASSWORD:-} ]]; then  # a player who used the page before: the ini's session must still win
    printf '[W3Coop]\nOnline=%s\n' "$([[ $SESSION_PASSWORD == off ]] && echo false || echo true)" >>"$USER_SETTINGS"
    for k in $(seq 0 15); do printf 'C%d=%d\n' "$k" $(((k * 7 + 3) % 16)) >>"$USER_SETTINGS"; done
fi

if [[ -n $PRESET_OPEN ]]; then  # a toggle saved by an earlier session: the page must reset it at the launch
    printf '[W3Coop]\nOpenWorld=true\n' >>"$USER_SETTINGS"
fi

if [[ -n $FIXTURE ]]; then
    placed=1  # the targets did not exist at the start, so cleanup may remove them
    cp "$FIXTURE_DIR/fixture.sav" "$FIXTURE_SAV"
    cp "$FIXTURE_DIR/fixture.png" "$FIXTURE_PNG"
fi
echo "test=$SCENARIO" >"$CONTROL"
if [[ -n $RELAY ]]; then
    if [[ ${RELAY_TARGET:-local} == ovh ]]; then
        relay_up=1  # nothing to start or stop: the public relay
    else
        # shellcheck source=tools/test/relay.sh
        source tools/test/relay.sh
        relay_up=1
        relay_start 40198 "${RELAY_ARGS[@]}"
    fi
    code=$(od -An -N8 -tx8 /dev/urandom | tr -d ' \n')  # 16 hex digits, as in the ini
    line=session=$code
    if [[ -n ${SESSION_PASSWORD:-} ]]; then  # the launcher writes the game's session into the ini; the control file has none
        if [[ -e $INI ]]; then
            cp -p "$INI" "$INI_BACKUP"
            ini_saved=1  # only once the copy exists
        else
            ini_saved=none
        fi
        out/launcher-cli --game "$GAME_DIR" password --random >/dev/null || finish 2 "ingame: launcher-cli password --random failed"
        code=$(sed -n 's/^\(\xEF\xBB\xBF\)\{0,1\}session=\([0-9a-f]\{16\}\)\r\{0,1\}$/\2/p' "$INI")  # after a BOM too
        [[ $code =~ ^[0-9a-f]{16}$ ]] || finish 2 "ingame: launcher-cli password wrote no single session= line"
        line=""
    fi
    session=0x$code  # the fakeclients' form
    if [[ ${RELAY_TARGET:-local} == ovh ]]; then
        [[ -z $line ]] || printf '%s\n' "$line" >>"$CONTROL"  # the plugin's default relay and port
    else
        printf 'relay=localhost\nport=40198\n%s\n' "$line" >>"$CONTROL"  # a host name: resolved by the plugin
    fi
    [[ -z $OTHER_SESSION ]] || session=0x$(od -An -N8 -tx8 /dev/urandom | tr -d ' \n')  # the game's own is the control file's
    if [[ -n $RECORDER ]]; then
        # runs until cleanup kills it
        out/fakeclient "${FC_RELAY[@]}" --session "$session" --record --seconds 86400 >"$RESULTS/fakeclient.log" 2>&1 &
        recorder_pid=$!
    fi
    if [[ -n $EARLY ]]; then
        out/fakeclient "${FC_RELAY[@]}" --session "$session" "${ORBIT[@]}" >"$RESULTS/fakeclient.log" 2>&1 &
        orbiter_pid=$!
        for _ in $(seq 50); do  # it must be player 1 before the game starts
            grep -q '^ACK 1$' "$RESULTS/fakeclient.log" && break
            sleep 0.1
        done
        grep -q '^ACK 1$' "$RESULTS/fakeclient.log" || finish 2 "ingame: the early orbiter did not join as player 1 (fakeclient.log)"
        if [[ -n $SECOND_EARLY ]]; then
            out/fakeclient "${FC_RELAY[@]}" --session "$session" "${SECOND[@]}" >"$RESULTS/fakeclient2.log" 2>&1 &
            second_pid=$!
            for _ in $(seq 50); do
                grep -q '^ACK 2$' "$RESULTS/fakeclient2.log" && break
                sleep 0.1
            done
            grep -q '^ACK 2$' "$RESULTS/fakeclient2.log" || finish 2 "ingame: the early second fakeclient did not join as player 2 (fakeclient2.log)"
        fi
    fi
elif [[ -n $NO_RELAY ]]; then
    printf 'relay=%s\nport=40197\nsession=%s\n' "$NO_RELAY" "$(od -An -N8 -tx8 /dev/urandom | tr -d ' \n')" >>"$CONTROL"  # nothing listens on 40197
fi
touch "$MARK"
steam_kick_pending && finish 2 "ingame: Steam asks to stop the game on another device (KickingOtherSession): not launched, leave that dialog unanswered"
launch_pending=1
tools/launch/linux.sh run

# fresh = file exists and was written after the mark (logs of earlier runs do not count)
fresh() { [[ -f $1 && $1 -nt $MARK ]]; }
SLOG=$DOCS/scriptslog.txt
mod_disabled() {
    fresh "$SETTINGS" &&
        awk '/^\[/ {in_mod = (tolower($0) ~ /^\[modwitcher3coop\]/)} in_mod && /^Enabled=(false|0)/ {found = 1} END {exit !found}' "$SETTINGS"
}



# A crash report folder newer than the run's mark: the game crashed (CrashInfo.json's fields as in the problem report go
# to the results; never the dump, the save copy or the crash's visit id).
crash_check() {
    local d
    for d in "$APPDATA"/Local/REDEngine/ReportQueue/Witcher3_*; do
        [[ -d $d && $d -nt $MARK ]] || continue
        local info="$APPDATA/Roaming/The Witcher 3/CrashInfo.json"
        for _ in $(seq 15); do pgrep -f "$REPORTER_RE" >/dev/null && break; sleep 1; done  # it starts after the folder
        pkill -f "$REPORTER_RE" || true
        for _ in $(seq 10); do [[ $info -nt $MARK ]] && break; sleep 1; done  # written after the folder, if at all
        if [[ $info -nt $MARK ]]; then
            grep -aoE '"(timeCrash|crashPatch|crashVersion|isOom|sessionLength|locationName|region)": *("[^"]*"|[^,} ]+)' \
                "$info" >"$RESULTS/crash-info.txt" || true
        else
            echo "(no CrashInfo.json of this crash)" >"$RESULTS/crash-info.txt"
        fi
        finish 2 "ingame: the game crashed (crash report ${d##*/})"
    done
}

# Steam holds every launch at "waiting for user response to ShowInterstitials" (console_log.txt), usually for 0-15 s,
# sometimes minutes (400 s seen; docs/re/runtime-and-platforms.md). Another -applaunch keeps the same launch and may
# release it, so it is sent every INGAME_LAUNCH_EVERY s (default 30) until the game process shows up, for 600 s.
echo "ingame: waiting for the game process"
for i in $(seq 600); do
    pgrep -f "$GAME_RE" >/dev/null && break
    crash_check
    steam_kick_pending && finish 2 "ingame: the account plays the game on another device: Steam asks to stop it there (KickingOtherSession); run stopped, leave that dialog unanswered"
    sleep 1
    if (( i % ${INGAME_LAUNCH_EVERY:-30} == 0 )) && ! pgrep -f "$GAME_RE" >/dev/null; then
        echo "ingame: no game after $i s, launching it again"
        tools/launch/linux.sh run
    fi
done
pgrep -f "$GAME_RE" >/dev/null || finish 2 "ingame: game did not start"
launch_pending=""
launched=$SECONDS
start_space

find_result() { fresh "$SLOG" && grep -E "W3C-TEST (PASS|FAIL) ${SCENARIO}([:[:space:]]|\$)" "$SLOG" | tail -n 1 || true; }

# ghost_leave, ghost, ghost_run, ghost_sprint, ghost_horse, ghost_gallop, ghost_swim, ghost_boat: once the script waits for a peer, a fakeclient orbits the player and then sends LEAVE.
start_orbiter() {
    [[ ${#ORBIT[@]} -gt 0 && -z $orbiter_pid ]] || return 0
    fresh "$SLOG" && grep -q 'W3C-TEST-INFO waiting for peer' "$SLOG" || return 0
    if [[ -n $CLOCK ]]; then
        local scale
        scale=$(grep -aoE 'W3C-TEST-INFO clock [0-9.]+' "$SLOG" | tail -1 | awk '{print $3}' || true)
        [[ -n $scale ]] || finish 1 "ingame: no clock line before waiting for peer"
        scale=$(awk -v s="$scale" -v k="$SKEW" 'BEGIN { printf "%.4f", s * k }')
        ORBIT+=(--time-scale "$scale")
        echo "ingame: orbiter on engine time x $SKEW, scale $scale"
    fi
    out/fakeclient "${FC_RELAY[@]}" --session "$session" "${ORBIT[@]}" >"$RESULTS/fakeclient.log" 2>&1 &
    orbiter_pid=$!
}

# The second fakeclient joins once the script asks, and once the orbiter orbits (its id is known, and its centre is the
# game's STATE, not the second's).
start_second() {
    [[ ${#SECOND[@]} -gt 0 && -z $second_pid ]] || return 0
    fresh "$SLOG" && grep -q 'W3C-TEST-INFO start second peer' "$SLOG" || return 0
    [[ -n $orbiter_pid && -f $RESULTS/fakeclient.log ]] && grep -q '^SELF' "$RESULTS/fakeclient.log" || return 0
    out/fakeclient "${FC_RELAY[@]}" --session "$session" "${SECOND[@]}" >"$RESULTS/fakeclient2.log" 2>&1 &
    second_pid=$!
    echo "ingame: second fakeclient started"
}

# The third fakeclient joins once the script asks (lead_handover: while player 2 is quiet, it takes the free id 1).
start_third() {
    [[ ${#THIRD[@]} -gt 0 && -z $third_pid ]] || return 0
    fresh "$SLOG" && grep -q 'W3C-TEST-INFO start third peer' "$SLOG" || return 0
    out/fakeclient "${FC_RELAY[@]}" --session "$session" "${THIRD[@]}" >"$RESULTS/fakeclient3.log" 2>&1 &
    third_pid=$!
    echo "ingame: third fakeclient started"
}

# The orbiter (KILL_SECOND: the second fakeclient) stops at once (SIGKILL: no LEAVE), as a player whose game froze or
# lost its network.
killed=""
kill_orbiter() {
    local pid=$orbiter_pid
    [[ -z $KILL_SECOND ]] || pid=$second_pid
    [[ -n $pid && -z $killed ]] || return 0
    fresh "$SLOG" && grep -q 'W3C-TEST-INFO stop orbiter' "$SLOG" || return 0
    killed=$pid
    kill -KILL "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true  # reaped here: no "Killed" job line on stderr
    echo "ingame: orbiter killed (no LEAVE)"
}

# relay_restart: once the script has seen the join, the relay restarts (new process, empty member table).
restarted=""
restart_relay() {
    [[ -n $RESTART && -z $restarted ]] || return 0
    fresh "$SLOG" && grep -q 'W3C-TEST-INFO waiting for relay restart' "$SLOG" || return 0
    restarted=1
    docker restart "$RELAY_NAME" >/dev/null
    echo "ingame: relay restarted"
}

# version_mismatch: once the script has seen the rejection, the relay is replaced by one at our version (an update).
updated=""
update_relay() {
    [[ -n $UPDATE && -z $updated ]] || return 0
    fresh "$SLOG" && grep -q 'W3C-TEST-INFO waiting for relay update' "$SLOG" || return 0
    updated=1
    docker logs "$RELAY_NAME" >"$RESULTS/relay-before-update.log" 2>&1 || true
    relay_stop
    relay_start 40198
    echo "ingame: relay updated"
}

# world_open: the harness lists the relay's open worlds at the script's marks, the peer joins the world that is open.
wo_closed_list=""
wo_peer=""
wo_closed=""
wo_after=""
world_open_steps() {
    local i
    [[ $SCENARIO == world_open ]] && fresh "$SLOG" || return 0
    if [[ -z $wo_closed_list ]] && grep -q 'W3C-TEST-INFO world list closed' "$SLOG"; then
        wo_closed_list=1
        out/fakeclient "${FC_RELAY[@]}" --list >"$RESULTS/list-closed.log" 2>&1 || true
        { docker logs "$RELAY_NAME" 2>&1 | grep -c 'open s=' || true; } >"$RESULTS/open-before.txt"
        echo "ingame: listed before OpenWorld: $(head -n 1 "$RESULTS/list-closed.log")"
    fi
    if [[ -z $wo_peer ]] && grep -q 'W3C-TEST-INFO world open on' "$SLOG"; then
        wo_peer=1
        for i in $(seq 10); do  # the plugin's first OPEN may still be on its way
            out/fakeclient "${FC_RELAY[@]}" --list >"$RESULTS/list-open.log" 2>&1 || true
            grep -q '^WORLDS 1$' "$RESULTS/list-open.log" && break
            sleep 1
        done
        out/fakeclient "${FC_RELAY[@]}" "${WORLD_PEER[@]}" >"$RESULTS/fakeclient.log" 2>&1 &
        orbiter_pid=$!
        echo "ingame: join-open peer started ($(head -n 1 "$RESULTS/list-open.log"))"
    fi
    if [[ -z $wo_closed ]] && grep -q 'W3C-TEST-INFO world closed' "$SLOG"; then
        wo_closed=$SECONDS
    fi
    if [[ -n $wo_closed && -z $wo_after ]] && ((SECONDS - wo_closed >= 5)); then  # the relay forgets a world 4 s after its last OPEN
        wo_after=1
        out/fakeclient "${FC_RELAY[@]}" --list >"$RESULTS/list-after.log" 2>&1 || true
        echo "ingame: listed after OpenWorld off: $(head -n 1 "$RESULTS/list-after.log")"
    fi
}

deadline=$((SECONDS + TIMEOUT))
result=""
while ((SECONDS < deadline)); do
    watch_menu
    result=$(find_result)
    [[ -n $result ]] && break
    start_orbiter
    start_second
    start_third
    world_open_steps
    kill_orbiter
    restart_relay
    update_relay
    mod_disabled && finish 2 "ingame: mod disabled (script compile error)"
    crash_check
    pgrep -f "$GAME_RE" >/dev/null || break
    sleep 2
done

stop_space  # main-menu scenarios log W3C-BUILD and their result together; no Space into the desktop after the game
if [[ -z $result ]]; then  # the game may have written the result and exited between the last check and now
    result=$(find_result)
fi
if [[ -z $result ]]; then
    crash_check
    mod_disabled && finish 2 "ingame: mod disabled (script compile error)"
    { fresh "$SLOG" && grep -q 'W3C-BUILD' "$SLOG"; } || finish 2 "ingame: no W3C-BUILD line (mod not loaded)"
    finish 2 "ingame: no result before the game ended or the ${TIMEOUT} s timeout"
fi

for _ in $(seq 10); do  # RequestExit should end the game
    pgrep -f "$GAME_RE" >/dev/null || break
    sleep 2
done
pgrep -f "$GAME_RE" >/dev/null && echo "ingame: the game did not exit by itself, killing it"
crash_check  # a crash on the way out fails a passed scenario too

# send_state: the script only proves it ran; the recorder must have seen every point (+-0.5 m, area != 0) and
# no more than 21 STATEs between two PONGs (the recorder pings every second; the plugin sends at most 20/s).
# mob_host: the recorder must have the pack of 2091581588 as MOBS from the game: at least 200 of them, never more than 8
# wolves and at most 6-8 at once, in the last 400 (~20 s, the script's hold) at least 6, one record per wolf, always
# the same slot, template 1, alive, every wolf within 150 m of S, and one id per wolf (ids never change).
# nest_fanout: as nest_host, and the second fakeclient (player 3) got the orbiter's blow from us, then our own.
check_nest_fanout() {
    grep -qE "W3C nest blown -1439519343 from 2, sent 1[[:space:]]*\$" "$SLOG" || { echo "the orbiter's blow did not go on to player 3"; return 1; }
    grep -qE 'W3C nest blown -681126541 here, sent 2[[:space:]]*$' "$SLOG" || { echo "our own blow did not go to both members"; return 1; }
    grep -q '^ACK 3$' "$RESULTS/fakeclient2.log" || { echo "the second fakeclient is not player 3"; return 1; }
    awk '$1 == "EVENT" && $3 == 3 { n++; if ($2 == 1 && $5 == 0 && $6 == 0 && ((n == 1 && $4 == 2855447953) || (n == 2 && $4 == 3613840755))) ok++ }
        END { exit !(n == 2 && ok == 2) }' "$RESULTS/fakeclient2.log" || { echo "player 3 did not get the orbiter's blow, then ours, from us"; return 1; }
    awk '$1 == "EVENT" && $3 == 3 { n++; if ($2 == 1 && $4 == 3613840755 && $5 == 0 && $6 == 0) ok++ } END { exit !(n == 1 && ok == 1) }' \
        "$RESULTS/fakeclient.log" || { echo "the orbiter did not get exactly our one NEST (its own came back?)"; return 1; }
    grep -q 'W3C nest refused unknown-nest 1 from 2, 1 refused' "$SLOG" || { echo "no NEST refused for an unknown nest"; return 1; }
}

# snapshot_rejoin: one snapshot per membership: the orbiter's, then the second fakeclient's (its first QUEST).
# snapshot_lead: none while player 1 was quiet, one to player 3 after we took the lead (its first QUEST), none to 1.
check_snapshot() {
    local own=1 second
    [[ $SCENARIO == snapshot_lead ]] && own=2
    second=$(awk '$1 == "ACK" { print $2; exit }' "$RESULTS/fakeclient2.log")
    [[ -n $second ]] || { echo "the second fakeclient never joined"; return 1; }
    # its only QUEST is our snapshot (the fakeclient applies no authority check: the ids and the count are the test)
    awk -v own="$own" -v q="${SNAP_IDS% *}" -v o="${SNAP_IDS#* }" '$1 == "EVENT" && $3 == 5 { n++
            if ($2 == own && $4 == q && $5 == o && $6 == 1) ok++ }
        END { exit !(n == 1 && ok == 1) }' "$RESULTS/fakeclient2.log" || { echo "the second fakeclient did not get exactly our snapshot $SNAP_IDS"; return 1; }
    if [[ $SCENARIO == snapshot_rejoin ]]; then
        grep -q '^ACK 2$' "$RESULTS/fakeclient.log" || { echo "the orbiter is not player 2"; return 1; }
        [[ $second == 2 ]] || { echo "the second fakeclient is player $second, not 2 (the re-join with the same id is the case)"; return 1; }
        awk -v q="${SNAP_IDS% *}" -v o="${SNAP_IDS#* }" '$1 == "EVENT" && $3 == 5 { n++; if ($2 == 1 && $4 == q && $5 == o && $6 == 1) ok++ }
            END { exit !(n == 1 && ok == 1) }' "$RESULTS/fakeclient.log" || { echo "the orbiter did not get exactly our snapshot $SNAP_IDS"; return 1; }
        [[ $(grep -c 'W3C quest snapshot ' "$SLOG") == 2 && $(grep -c "W3C quest snapshot $SNAP_IDS to 2" "$SLOG") == 2 ]] \
            || { echo "not exactly two snapshots, both $SNAP_IDS to 2"; return 1; }
        return 0
    fi
    [[ $second == 3 ]] || { echo "the second fakeclient is player $second, not 3"; return 1; }
    [[ $(grep -c 'W3C quest snapshot ' "$SLOG") == 1 ]] || { echo "not exactly one snapshot"; return 1; }
    grep -q "W3C quest snapshot $SNAP_IDS to 3" "$SLOG" || { echo "no snapshot to player 3"; return 1; }
    [[ $(grep -c 'W3C lead from 1 to 0' "$SLOG") == 1 ]] || { echo "not exactly one 'W3C lead from 1 to 0'"; return 1; }
    ! awk '$1 == "EVENT" && $3 == 5 { found = 1 } END { exit !found }' "$RESULTS/fakeclient.log" \
        || { echo "player 1 got a QUEST from us"; return 1; }
}

# lead_handover: we are 3, the orbiter 1, the second 2, the third (joined while 2 was quiet) 1. Exactly two lead notices:
# 1 to 2 (player 1 quit), 2 to 1 (player 2 killed, the third took its place), each after the "left the session" of the
# old lead (the script counts the shown notices), none to 0 or 3 and none while player 2 was only quiet.
check_lead_handover() {
    local t
    grep -q '^ACK 1$' "$RESULTS/fakeclient.log" || { echo "the orbiter is not player 1"; return 1; }
    grep -q '^ACK 2$' "$RESULTS/fakeclient2.log" || { echo "the second fakeclient is not player 2"; return 1; }
    grep -q '^ACK 1$' "$RESULTS/fakeclient3.log" 2>/dev/null || { echo "the third fakeclient is not player 1 (fakeclient3.log)"; return 1; }
    [[ $(grep -c 'W3C lead from ' "$SLOG") == 2 ]] || { echo "not exactly two 'W3C lead from' lines"; return 1; }
    [[ $(grep -c 'W3C lead from 1 to 2' "$SLOG") == 1 ]] || { echo "not exactly one 'W3C lead from 1 to 2'"; return 1; }
    [[ $(grep -c 'W3C lead from 2 to 1' "$SLOG") == 1 ]] || { echo "not exactly one 'W3C lead from 2 to 1'"; return 1; }
    ! grep -qE 'W3C lead from [0-9] to [03]' "$SLOG" || { echo "a lead line to 0 or 3"; return 1; }
    # the order in the log: 1 left, lead 1 to 2, 2 left, lead 2 to 1 (the notice follows the departure of the old lead)
    t=$(grep -aoE 'W3C peer left session [12]|W3C lead from [0-9] to [0-9]' "$SLOG" | tr -d '\r' | tr '\n' ',')
    [[ $t == "W3C peer left session 1,W3C lead from 1 to 2,W3C peer left session 2,W3C lead from 2 to 1," ]] \
        || { echo "departure and lead lines out of order: $t"; return 1; }
}

# nest_host, nest_client: the NEST for encounter 1 was refused (unknown-nest) and the nest was blown by the one from
# the orbiter (player 2 in nest_host, 1 in nest_client), and went back to no one; our own blow of a second nest reached
# the orbiter, as its only NEST.
check_nest_shared() {
    local orbiter=2 own=1
    [[ $SCENARIO == nest_client ]] && orbiter=1 own=2
    grep -q "W3C nest refused unknown-nest 1 from $orbiter, 1 refused" "$SLOG" || { echo "no NEST refused for an unknown nest"; return 1; }
    grep -qE "W3C nest blown -1439519343 from $orbiter, sent 0[[:space:]]*\$" "$SLOG" || { echo "the nest was not blown by the orbiter's NEST (or it went back)"; return 1; }
    # our own blow of a second nest went out, and the orbiter got exactly that one NEST from us
    grep -qE 'W3C nest blown -681126541 here, sent 1[[:space:]]*$' "$SLOG" || { echo "our own blow was not sent"; return 1; }
    awk -v own="$own" '$1 == "EVENT" && $3 == 3 { n++; if ($2 == own && $4 == 3613840755 && $5 == 0 && $6 == 0) ok++ }
        END { exit !(n == 1 && ok == 1) }' "$RESULTS/fakeclient.log" || { echo "the orbiter did not get exactly our one NEST"; return 1; }
}

# dialog_host: 20 or more of our STATEs at the orbiter carry W3C_STATE_SCENE (16), and 10 or more after them do not.
# dialog_member: the orbiter's three talks: the first and third shown with Willi's name, the second (within 10 s of the
# first) not; an off logged after each shown one.
check_dialog() {
    if [[ $SCENARIO == dialog_host ]]; then
        awk -v own="$(awk '$1 == "ACK" {print $2; exit}' "$RESULTS/fakeclient.log")" '
            $1 == "STATE" && $2 != own { if (int($11 / 16) % 2) { on++; off = 0 } else if (on) off++ } END { exit !(on >= 20 && off >= 10) }' \
            "$RESULTS/fakeclient.log" || { echo "the game's STATEs lack W3C_STATE_SCENE during the talk, or it did not clear (fakeclient.log)"; return 1; }
        return 0
    fi
    local npc
    npc=$(sed -n "s/.*W3C-TEST-INFO by '\(.*\)'\r\{0,1\}\$/\1/p" "$SLOG" | head -1)
    [[ -n $npc ]] || { echo "no NPC name"; return 1; }
    [[ $(grep -Fc "W3C peer 2 scene on: '$npc'" "$SLOG") == 2 ]] || { echo "not exactly two 'W3C peer 2 scene on: '$npc'' (three talks, the second within 10 s)"; return 1; }
    [[ $(grep -c 'W3C peer 2 scene off' "$SLOG") == 2 ]] || { echo "not exactly two 'W3C peer 2 scene off'"; return 1; }
}

# quest_host: our snapshot (T170), then our QUESTs (the objective active, then done, a quest completed) reached the
# orbiter with the ids we sent, and its own were refused as it does not lead.
# quest_member: the leader's QUEST for a title id the game does not know was refused, its valid one shown with its ids,
# and our own journal change was not sent.
check_quest() {
    if [[ $SCENARIO == quest_host ]]; then
        local sent
        sent=$(grep -oE 'W3C quest sent [0-9]+ [0-9]+ 1 to 1[[:space:]]*$' "$SLOG" | awk '{ print $4, $5 }')
        [[ $(grep -c . <<<"$sent") == 1 && -n $sent ]] || { echo "not exactly one 'W3C quest sent ... 1 to 1'"; return 1; }
        grep -q "W3C quest sent $sent 2 to 1" "$SLOG" || { echo "no 'W3C quest sent $sent 2 to 1' (the objective done)"; return 1; }
        grep -q 'W3C quest refused not-authority 2147483647 0 from 2, 1 refused' "$SLOG" || { echo "the orbiter's first QUEST was not refused as not-authority"; return 1; }
        # T170: the orbiter got our tracked quest first, 3 s after it came (join in progress)
        local snap
        snap=$(grep -oE 'W3C quest snapshot [0-9]+ [0-9]+ to 2[[:space:]]*$' "$SLOG" | awk '{ print $4, $5 }')
        [[ $(grep -c . <<<"$snap") == 1 && -n $snap ]] || { echo "not exactly one 'W3C quest snapshot ... to 2'"; return 1; }
        [[ $snap == "$SNAP_IDS" ]] || { echo "the snapshot ($snap) is not the fixture's tracked quest and objective ($SNAP_IDS)"; return 1; }
        awk -v sq="${snap% *}" -v so="${snap#* }" -v q="${sent% *}" -v o="${sent#* }" '$1 == "EVENT" && $3 == 5 { n++
                if (n == 1 && $2 == 1 && $4 == sq && $5 == so && $6 == 1) ok++
                if (n >= 2 && n <= 3 && $2 == 1 && $4 == q && $5 == o && $6 == n - 1) ok++ }
            END { exit !(n >= 3 && ok == 3) }' "$RESULTS/fakeclient.log" \
            || { echo "the orbiter did not get our snapshot ($snap) and then our two QUESTs ($sent, status 1 then 2)"; return 1; }
        # T167: a quest completed: OnQuestEvent, objective 0, status 2
        local completed
        completed=$(grep -oE "W3C-TEST-INFO completing quest '.*', title id [0-9]+" "$SLOG" | awk '{ print $NF }')
        [[ -n $completed ]] || { echo "no quest completed"; return 1; }
        grep -q "W3C quest sent $completed 0 2 to 1" "$SLOG" || { echo "no 'W3C quest sent $completed 0 2 to 1' for the completed quest"; return 1; }
        awk -v q="$completed" '$1 == "EVENT" && $3 == 5 && $2 == 1 && $4 == q && $5 == 0 && $6 == 2 { ok++ } END { exit !ok }' "$RESULTS/fakeclient.log" \
            || { echo "the orbiter did not get the completed quest's QUEST"; return 1; }
        return 0
    fi
    grep -q "W3C quest refused unknown-title 2147483647 ${QUEST_IDS#* } from 1, 1 refused" "$SLOG" || { echo "the QUEST for an unknown title was not refused"; return 1; }
    grep -q "W3C quest shown $QUEST_IDS 1 from 1: " "$SLOG" || { echo "no 'W3C quest shown $QUEST_IDS 1 from 1'"; return 1; }
    ! grep -q 'W3C quest sent\|W3C quest snapshot' "$SLOG" || { echo "a member sent its own journal change or a snapshot"; return 1; }
}

# mobhit_chase: as mobhit_host, a chase started and the chaser bit with its animation; mobhit_chase_ghoul: of a ghoul.
# mobhit_host: at least 2 MOBHITs (kind 4) from us reached the orbiter, each for a mob of the wolf pack with damage.
# mobhit_client: the MOBHIT for no such mob was refused, the one of 300 hurt us by less than 300 (our armour), and the
# wolf that bit played its bite on our screen (T135); mobhit_client_ghoul: the same of a ghoul.
check_mobhit() {
    if [[ $SCENARIO == mobhit_host || $SCENARIO == mobhit_chase* ]]; then
        grep -q 'W3C mobhit sent ' "$SLOG" || { echo "no 'W3C mobhit sent' in scriptslog.txt"; return 1; }
        [[ $SCENARIO == mobhit_host ]] || grep -q 'W3C mob chase [0-9]* to 2 at ' "$SLOG" || { echo "no chase of the orbiter"; return 1; }
        # T135: a chasing monster (its AI stopped) plays its bite on our screen
        [[ $SCENARIO == mobhit_host ]] || grep -q 'W3C mobhit sent .* sent, swing yes' "$SLOG" || { echo "the chasing monster did not play its bite"; return 1; }
        [[ $SCENARIO != mobhit_chase_ghoul ]] || grep -qw 'chase test by template 2' "$SLOG" || { echo "the chase test did not start by a ghoul"; return 1; }
        local enc=2091581588  # the wolf pack; the nest's ghouls in mobhit_chase_ghoul
        [[ $SCENARIO != mobhit_chase_ghoul ]] || enc=2855447953  # -1439519343, printed unsigned
        awk -v enc="$enc" '$1 == "EVENT" && $3 == 4 { n++; if ($2 == 1 && $4 >= 1 && $4 <= 65535 && $5 == enc && $6 >= 1) ok++ }
            END { exit !(n >= 2 && ok == n) }' "$RESULTS/fakeclient.log" || { echo "the orbiter did not get 2 valid MOBHITs"; return 1; }
        return 0
    fi
    grep -q 'W3C mobhit refused unknown-mob from 1, 1 refused' "$SLOG" || { echo "no MOBHIT refused for an unknown mob"; return 1; }
    awk 'match($0, /W3C mobhit 300 from 1 mob 1: health [0-9.]+ -> [0-9.]+/) {
            split(substr($0, RSTART, RLENGTH), f, " "); d = f[9] - f[11]; if (d > 0 && d < 300) ok++ }
        END { exit !ok }' "$SLOG" || { echo "the MOBHIT of 300 did not hurt us by 0-300"; return 1; }
    grep -q 'W3C mobhit 300 from 1 mob 1: .* taken, swing yes' "$SLOG" || { echo "the monster did not play its bite"; return 1; }
}

# mob_host_nest: at least 100 MOBS of the nest's encounter from the game, 1-8 records each, every record template 2
# (ghoul), alive, within 100 m of the nest.
check_mob_host_nest() {
    awk '$1 == "MOBS" && $3 == -1439519343 {
            n++; if ($5 < 1 || $5 > 8 || NF != $5 + 5) badc++
            for (i = 6; i <= NF; i++) {
                split($i, r, ":"); if (r[2] != 2) badt++; if (r[3] == 0) dead++
                dx = r[4] + 29.6; dy = r[5] - 417.9; if (dx * dx + dy * dy > 100 * 100) far++
            }
        }
        END {
            if (n < 100) { printf "only %d MOBS of the nest\n", n; exit 1 }
            if (badc) { printf "%d MOBS with a bad record count\n", badc; exit 1 }
            if (dead) { printf "%d dead records (the player is invulnerable, nothing should die)\n", dead; exit 1 }
            if (badt || far) { printf "%d records not template 2, %d over 100 m from the nest\n", badt, far; exit 1 }
        }' "$RESULTS/fakeclient.log"
}

check_mob_host() {
    awk '$1 == "MOBS" && $3 == 2091581588 {
            n++; if ($5 < 1 || $5 > 8 || NF != $5 + 5) badc++; if ($5 > maxc) maxc = $5
            last[n % 400] = $5; if (n == 1) slot = $4; else if ($4 != slot) moved++
            for (i = 6; i <= NF; i++) {
                split($i, r, ":"); ids[r[1]] = 1; if (r[2] != 1) badt++; if (r[3] == 0) dead++
                dx = r[4] + 110.9; dy = r[5] - 16.7; if (dx * dx + dy * dy > 150 * 150) far++
            }
        }
        END {
            for (k in ids) nid++
            for (k in last) if (last[k] < 6) short++
            if (n < 400) { printf "only %d MOBS of the pack\n", n; exit 1 }
            if (badc || maxc < 6) { printf "pack sizes: %d bad, at most %d\n", badc, maxc; exit 1 }
            if (short) { printf "%d of the last 400 MOBS with fewer than 6 wolves\n", short; exit 1 }
            if (moved) { printf "%d MOBS in another slot than the first\n", moved; exit 1 }
            if (dead) { printf "%d dead records (the player is invulnerable, nothing should die)\n", dead; exit 1 }
            if (badt) { printf "%d records with another template\n", badt; exit 1 }
            if (far) { printf "%d records over 150 m from S\n", far; exit 1 }
            if (nid != maxc) { printf "%d ids for at most %d wolves at once: ids changed\n", nid, maxc; exit 1 }
        }' "$RESULTS/fakeclient.log"
}

# mob_hit_client: the authority (the fakeclient) got at least 2 HITs for a mob of the pack, each with damage >= 1
check_mob_hit_client() {
    awk '
        $1 == "EVENT" && $3 == 1 && $5 == 2091581588 && $6 >= 1 && $6 <= 2147483647 && $4 >= 1 && $4 <= 6 { n++ }
        END { if (n < 5) { printf "%d HIT events at the authority, expected at least 5 (2 melee, Igni, bolt, bomb)\n", n; exit 1 } }' "$RESULTS/fakeclient.log" || return 1
    # every HIT the scripts queued arrived (the fakeclient logs each event once, when released in order)
    local sent got
    sent=$(grep -c 'W3C mob hit sent ' "$SLOG")
    got=$(awk '$1 == "EVENT" && $3 == 1 && $5 == 2091581588 { n++ } END { print n + 0 }' "$RESULTS/fakeclient.log")
    [[ $got -ge $sent ]] || { echo "$sent HITs sent, $got arrived"; return 1; }
    # T109: the damage sent is what the hit deals (power, resistances), rounded, not the raw value; unrounded they
    # differed in every hit seen
    grep -oE 'W3C mob hit sent [0-9]+ [0-9]+ raw [0-9.]+ dealt [0-9.]+' "$SLOG" | awk '
        { n++; if ($8 != $10) d++; if ($6 != int($10 + 0.5)) { printf "HIT %d sent, the hit dealt %s\n", $6, $10; exit 1 } }
        END { if (!d) { printf "all %d HITs sent the raw damage\n", n; exit 1 } }' || return 1
    # T110: the authority got an Aard's knockdown or, its roll failed, stagger as an EFFECT (kind 2, code 1 or 5)
    awk '$1 == "EVENT" && $3 == 2 && $5 == 2091581588 && ($6 == 1 || $6 == 5) && $4 >= 1 && $4 <= 6 { n++ }
        END { if (!n) { print "no EFFECT 1 or 5 at the authority"; exit 1 } }' "$RESULTS/fakeclient.log"
}

# mob_hit_host: the deliberate bad HITs of the fakeclient and of the scenario were refused for their own reasons
check_mob_hit_host() {
    grep -q 'W3C mob hit refused unknown-pack from' "$SLOG" || { echo "no unknown-pack refusal"; return 1; }
    grep -q 'W3C mob hit refused unknown-mob from' "$SLOG" || { echo "no unknown-mob refusal"; return 1; }
    local why
    for why in not-authority absent damage reach; do  # T142: the scenario calls them and checks all 4 were refused
        grep -q "W3C mob hit refused $why from" "$SLOG" || { echo "no $why refusal"; return 1; }
    done
    grep -qE 'W3C mob hit [0-9]+ [0-9]+ [0-9]+ hp [0-9.]+ -> 0(\.0)?[[:space:]]*$' "$SLOG" || { echo "no HIT took a wolf to 0 health"; return 1; }
    # T110: the fakeclient's EFFECT 1 (knockdown) was put on the wolf: EEffectInteract 2..4 (override, pass, cumulate);
    # burning by script is verified (docs/re/witcherscript-api.md)
    grep -qE 'W3C mob effect [0-9]+ [0-9]+ 1 [234][[:space:]]*$' "$SLOG" || { echo "no knockdown applied from an EFFECT"; return 1; }
    # T121: the fakeclient's second knockdown on the same wolf, 500 ms after the first, is within the 3 s cooldown; one
    # 3 s or more later is not. The cooldown is engine time, which ran at about 0.55 of the fakeclient's clock here: HITs
    # of 10 (8 for the weakest wolf, 75 health) leave about 12 s for the second (4 of 20 left too little)
    grep -q 'W3C mob hit refused cooldown from' "$SLOG" || { echo "no EFFECT refused by the cooldown"; return 1; }
    grep -oE 'W3C mob effect [0-9]+ [0-9]+ 1 [0-9]+' "$SLOG" | awk '{ n[$5]++ } END { for (id in n) if (n[id] >= 2) ok = 1
        if (!ok) { print "no wolf got a second knockdown after the cooldown"; exit 1 } }' || return 1
    # T118: that knockdown went out in the authority's MOBS as state bit 1 (the record's last field)
    local kd
    kd=$(grep -oE 'W3C mob effect [0-9]+ [0-9]+ 1 [234]' "$SLOG" | awk '{ print $5; exit }')
    awk -v id="$kd" '$1 == "MOBS" && $3 == 2091581588 { for (i = 6; i <= NF; i++) { split($i, r, ":"); if (r[1] == id && r[7] % 2 == 1) n++ } }
        END { if (!n) { print "no MOBS record of mob " id " with the knockdown bit"; exit 1 } }' "$RESULTS/fakeclient.log"
}

# duel_*: the host's table and the knock-out in scriptslog.txt, what each fakeclient received (EVENT <from> <kind> <op> <a1> <a2>
# lines, kind 6 = DUEL) in fakeclient.log and fakeclient2.log. Each line below: the exact sequence, so an extra or a missing one fails.
duel_events() {  # <log> <from> [kind, default 6 = DUEL]: the events of that kind from player <from> as op:a1:a2;
    awk -v from="$2" -v kind="${3:-6}" '$1 == "EVENT" && $2 == from && $3 == kind { printf "%s:%s:%s;", $4, $5, $6 }' "$1"
}
duel_log() {  # <ERE> <field>...: the matches of ERE in scriptslog.txt (commas dropped), the given fields of each, as a:b;
    local re=$1
    shift
    grep -oE "$re" "$SLOG" | awk -v fields="$*" 'BEGIN { n = split(fields, f, " ") } { gsub(/,/, ""); for (i = 1; i <= n; i++) printf "%s%s", $(f[i]), i < n ? ":" : ";" }'
}
# gold_*: the exact sequence of the gold lines in scriptslog.txt and of the GOLD events (kind 7) the orbiter received.
check_gold() {
    local lines events
    lines=$(grep -oE 'W3C gold .*' "$SLOG" | tr -d '\r' | sed 's/[[:space:]]*$//' | tr '\n' ';')
    events=$(duel_events "$RESULTS/fakeclient.log" 1 7)
    case $SCENARIO in
    gold_give)
        [[ $lines == 'W3C gold give 1 to 2 amount 100 sent;W3C gold give 1 to 2 got;W3C gold give 2 to 2 amount 200 sent;W3C gold give 2 to 2 refunded gone;' ]] || { echo "the gold lines are not give 1 sent, got, give 2 sent, refunded gone: $lines"; return 1; }
        [[ $events == '1:1:100;1:2:200;' ]] || { echo "the orbiter did not get exactly GIVE 1 (100) and GIVE 2 (200) once each (1:1:100;1:2:200;), got $events"; return 1; } ;;
    gold_receive)
        [[ $lines == 'W3C gold got 7 from 2 amount 250;W3C gold stray got 99 from 2;W3C gold got 8 from 2 amount 50;' ]] || { echo "the gold lines are not got 7, stray got 99, got 8: $lines"; return 1; }
        [[ $events == '2:7:250;2:8:50;' ]] || { echo "the orbiter did not get exactly GOT 7 (250) and GOT 8 (50) once each (2:7:250;2:8:50;), got $events"; return 1; } ;;
    esac
}
# item_*: the exact sequence of the item lines in scriptslog.txt and of the ITEM events (kind 9) the orbiter received:
# item_give the GIVEs (id:quantity:name), item_receive the GOTs and BACKs (op:id:quantity).
check_item() {
    local lines events
    lines=$(grep -oE 'W3C item .*' "$SLOG" | tr -d '\r' | sed 's/[[:space:]]*$//' | tr '\n' ';')
    case $SCENARIO in
    item_give)
        events=$(awk '$1 == "EVENT" && $2 == 1 && $3 == 9 && $4 % 256 == 1 { n = $7; for (i = 8; i <= NF; i++) n = n " " $i; printf "%s:%s:%s;", $5, $6, n }' "$RESULTS/fakeclient.log")
        [[ $lines == "W3C item give refused equipped;W3C item give refused alchemy;W3C item give 1 to 2 'Short sword 1' x1 parts 2 sent;W3C item give 1 to 2 got;W3C item give 2 to 2 'Dwarven spirit' x3 parts 0 sent;W3C item give 2 to 2 refunded back;W3C item give 3 to 2 'Short sword 1' x1 parts 2 sent;W3C item give 3 to 2 refunded gone;" ]] || { echo "the item lines are not refused equipped, alchemy, give 1 sent, got, give 2 sent, refunded back, give 3 sent, refunded gone: $lines"; return 1; }
        [[ $events == '1:1:Short sword 1;2:3:Dwarven spirit;3:1:Short sword 1;' ]] || { echo "the orbiter did not get exactly GIVE 1, 2 and 3 once each, got $events"; return 1; }
        # the PARTs as the script read the swords' crafted abilities (name:count, in index order)
        local want got
        want=$(grep -aoE 'W3C-TEST-INFO parts [13] [A-Za-z0-9_:,]+' "$SLOG" | tr -d '\r' | awk '{ printf "%s=%s;", $3, $4 }')
        got=$(awk '$1 == "EVENT" && $2 == 1 && $3 == 9 && $4 % 256 == 4 { n = $7; for (i = 8; i <= NF; i++) n = n " " $i; p[$5] = p[$5] n ":" int($4 / 256) % 256 "," } END { printf "1=%s;3=%s;", p[1], p[3] }' "$RESULTS/fakeclient.log")
        [[ $want == 1=?*\;3=?*\; && $got == "$want" ]] || { echo "the orbiter's PARTs $got are not the swords' crafted abilities $want"; return 1; } ;;
    item_receive)
        events=$(duel_events "$RESULTS/fakeclient.log" 1 9)
        [[ $lines == "W3C item got 7 from 2 'Short sword 1' x1 parts 2;W3C item stray got 99 from 2;W3C item back 8 from 2 'w3c_no_such_item' unknown;W3C item back 9 from 2 'Short sword 1' parts;W3C item got 10 from 2 'Dwarven spirit' x5 parts 0;W3C item back 11 from 2 'Dwarven spirit' merged;" ]] || { echo "the item lines are not got 7, stray got 99, back 8 unknown, back 9 parts, got 10, back 11 merged: $lines"; return 1; }
        [[ $events == '2:7:1;3:8:1;3:9:1;2:10:5;3:11:1;' ]] || { echo "the orbiter did not get exactly GOT 7, BACK 8, BACK 9, GOT 10, BACK 11 once each, got $events"; return 1; } ;;
    esac
}
# M13: the exact party lines in scriptslog.txt, and what the orbiter received from us (signed fields).
check_party() {
    local lines events want
    lines=$(grep -oE 'W3C party .*' "$SLOG" | tr -d '\r' | sed 's/[[:space:]]*$//' | tr '\n' ';')
    events=$(awk '$1 == "EVENT" && $2 == 1 && ($3 == 10 || $3 == 11) { for (i = 4; i <= 6; i++) if ($i >= 2147483648) $i -= 4294967296;
        a = $4; z = 0; if ($3 == 11) { z = int((a - a % 65536) / 65536); if (a % 65536 < 0) z -= 1; a = a - z * 65536;
        a = a % 256 ":" int(a / 256) }  # FASTTRAVEL: area:left
        printf "%s:%s:%s:%s:%s;", $3, a, $5, $6, z }' "$RESULTS/fakeclient.log")
    case $SCENARIO in
    ping_send)
        local u v
        read -r u v < <(grep -aoE 'W3C-TEST-INFO ping at -?[0-9]+ -?[0-9]+ then -?[0-9]+ -?[0-9]+' "$SLOG" | tr -d '\r' |
            awk '{ print $4 ":" $5, $7 ":" $8 }')
        [[ -n $v && $lines == "W3C party ping sent to 1, area 1 at ${u/:/ };W3C party ping sent to 1, area 1 at ${v/:/ };" ]] ||
            { echo "the party lines are not our two pings at $u and $v: $lines"; return 1; }
        [[ $events == "10:1:$u:0;10:1:$v:0;" ]] || { echo "the orbiter did not get exactly our pings at $u and $v: $events"; return 1; } ;;
    ping_receive)
        [[ $lines =~ ^"W3C party ping from "([0-9])", area 1 at 65 15;W3C party ping from "[0-9]", area 1 at -55 -35;W3C party ping from "[0-9]", area 4 at 1589 -920;"$ ]] ||
            { echo "the party lines are not the three pings: $lines"; return 1; } ;;
    follow_peer)
        want=$(grep -oE 'W3C party fast travel sent to 1, area 1 from 1 at -?[0-9]+ -?[0-9]+ -?[0-9]+' "$SLOG" | tr -d '\r' |
            awk '{ print $13 ":" $14 ":" $15 }')
        local ign='W3C party offer from [0-9] ignored: from another world or not a travel world' none='W3C party follow: no offer'
        local re="^W3C party fast travel sent to 1, area 1 from 1 at -?[0-9]+ -?[0-9]+ -?[0-9]+;($none;$ign|$ign;$none);W3C party offer from [0-9], area 1 at 97 3 2;W3C party follow [0-9];\$"
        [[ $lines =~ $re ]] ||
            { echo "the party lines are not sent, no offer, ignored, offer, follow: $lines"; return 1; }
        [[ $events == "11:1:1:${want%:*}:${want##*:};" ]] || { echo "the orbiter did not get exactly our fast travel ($want as x:y:z): $events"; return 1; } ;;
    follow_world)
        [[ $lines =~ ^"W3C party offer from "([0-9])", area 4 at 1589 -920 27;W3C party follow "[0-9]";"$ ]] ||
            { echo "the party lines are not offer, follow: $lines"; return 1; } ;;
    esac
}
# xp_*: the plugin backed up the saves, then the exact xp lines in scriptslog.txt; xp_host: the orbiter got our REWARD once.
check_xp() {
    local lines r=q002_1_helped_herbalist
    grep -qE '^.*backup: [1-5] saves to [0-9]{8}_[0-9]{6}' "$BIN/witcher3-coop.log" || { echo "no 'backup: <n> saves to <stamp>' in the plugin log"; return 1; }
    lines=$(grep -oE 'W3C xp (sent|granted|refused) .*' "$SLOG" | tr -d '\r' | sed 's/[[:space:]]*$//' | tr '\n' ';')
    case $SCENARIO in
    xp_host)
        [[ $lines == "W3C xp sent $r 350 to 1;" ]] || { echo "the xp lines are not one 'W3C xp sent $r 350 to 1': $lines"; return 1; }
        [[ $(awk '$1 == "EVENT" && $3 == 8 { printf "%s;", $0 }' "$RESULTS/fakeclient.log") == "EVENT 1 8 0 0 0 $r;" ]] ||
            { echo "the orbiter did not get our REWARD once"; return 1; } ;;
    xp_member)
        [[ $lines == "W3C xp refused presence $r from 1, 1 refused;W3C xp refused unknown w3c_no_such_reward from 1, 2 refused;W3C xp granted $r 350 from 1;W3C xp refused granted $r from 1, 3 refused;W3C xp refused off $r from 1, 4 refused;" ]] ||
            { echo "the xp lines are not presence, unknown, granted 350, granted, off: $lines"; return 1; } ;;
    esac
}
check_duel() {
    local ev
    case $SCENARIO in
    duel_host)
        grep -qE 'W3C duel challenge from 2 to 2 refused self, 1 refused([[:space:]]|$)' "$SLOG" || { echo "no self-challenge refused as the first refusal"; return 1; }
        [[ $(grep -cE 'W3C duel challenge from 2 to 1([[:space:]]|$)' "$SLOG") == 3 ]] || { echo "not exactly three challenges from 2 to 1"; return 1; }
        [[ $(grep -cE 'W3C duel cancel from 2 to 1([[:space:]]|$)' "$SLOG") == 1 ]] || { echo "not exactly one cancel from 2"; return 1; }
        grep -qE 'W3C duel challenge dropped 2 to 1 reason cancel([[:space:]]|$)' "$SLOG" || { echo "the cancelled challenge was not dropped as cancel"; return 1; }
        grep -qE 'W3C duel challenge dropped 2 to 1 reason lapsed([[:space:]]|$)' "$SLOG" || { echo "the unanswered challenge did not lapse"; return 1; }
        [[ $(grep -cE 'W3C duel challenge ended (cancel|lapsed)([[:space:]]|$)' "$SLOG") == 2 ]] || { echo "we were not told of both ends (cancel, lapsed)"; return 1; }
        grep -qE 'W3C duel accept from 1 of 2([[:space:]]|$)' "$SLOG" || { echo "no accept from 1 of 2"; return 1; }
        grep -qE 'W3C duel host start 2 vs 1([[:space:]]|$)' "$SLOG" || { echo "the host did not start the duel 2 vs 1"; return 1; }
        grep -qE 'W3C duel start 1 vs 2([[:space:]]|$)' "$SLOG" || { echo "our own start is not logged"; return 1; }
        # the hits in order: counter:points left; the 3rd is the claim sent before its swing's STATE (held, then judged)
        ev=$(duel_log 'W3C duel claim from 2 on 1 swing [0-9]+ accepted, [0-9]+ left' 9 11)
        [[ $ev == "152:9;160:8;168:7;176:6;184:5;200:4;208:3;216:2;56:1;64:0;" ]] || { echo "the accepted hits are $ev, expected swings 152 160 168 176 184 200 208 216 56 64 with 9..0 left"; return 1; }
        ev=$(duel_log 'W3C duel hit from 2, [0-9]+ left' 6)
        [[ $ev == "9;8;7;6;5;4;3;2;1;" ]] || { echo "our health was set by hits $ev, expected 9 to 1 points left"; return 1; }
        # refusals: the repeated counter and the counter never seen (no-swing, 2nd and 3rd), reach, rate, then after the end no-duel
        grep -qE 'W3C duel claim from 2 refused no-swing, 2 refused([[:space:]]|$)' "$SLOG" || { echo "no no-swing refusal for the repeated counter (2 refused)"; return 1; }
        grep -qE 'W3C duel claim from 2 refused no-swing, 3 refused([[:space:]]|$)' "$SLOG" || { echo "no no-swing refusal for the counter never seen (3 refused)"; return 1; }
        grep -qE 'W3C duel claim from 2 refused reach, 4 refused([[:space:]]|$)' "$SLOG" || { echo "no reach refusal (4 refused)"; return 1; }
        grep -qE 'W3C duel claim from 2 refused rate, 5 refused([[:space:]]|$)' "$SLOG" || { echo "no rate refusal (5 refused)"; return 1; }
        grep -qE 'W3C duel claim from 2 refused no-duel, 6 refused([[:space:]]|$)' "$SLOG" || { echo "no no-duel refusal after the end (6 refused)"; return 1; }
        grep -qE 'W3C duel host end 2 vs 1 winner 2 reason knockout([[:space:]]|$)' "$SLOG" || { echo "the host did not end the duel as a knockout won by 2"; return 1; }
        grep -qE 'W3C duel end 1 vs 2 winner 2 reason knockout([[:space:]]|$)' "$SLOG" || { echo "our own end is not logged"; return 1; }
        [[ $(grep -c 'W3C duel knockout[[:space:]]*$' "$SLOG") == 1 ]] || { echo "not exactly one knockout of ours"; return 1; }
        grep -qE 'W3C duel cleanup health [0-9]+ lock released([[:space:]]|$)' "$SLOG" || { echo "no cleanup with the lock released"; return 1; }
        # the orbiter got: its self-challenge refused (op 4, reason 14), the cancel (3), the lapse (13), the start, the end (winner 2, knockout)
        ev=$(duel_events "$RESULTS/fakeclient.log" 1)
        [[ $ev == "4:0:14;4:0:3;4:0:13;3:1:0;4:2:1;" ]] || { echo "the orbiter got the DUELs $ev from us, expected 4:0:14;4:0:3;4:0:13;3:1:0;4:2:1;"; return 1; }
        ;;
    duel_member)
        [[ $(duel_events "$RESULTS/fakeclient.log" 2) == "1:1:0;" ]] || { echo "the host did not get exactly our challenge of player 1 (1:1:0;), got $(duel_events "$RESULTS/fakeclient.log" 2)"; return 1; }
        grep -qE 'W3C duel start 2 vs 1([[:space:]]|$)' "$SLOG" || { echo "no start 2 vs 1"; return 1; }
        ev=$(duel_log 'W3C duel hit from [0-9]+, [0-9]+ left' 5 6)
        [[ $ev == "1:9;1:7;1:5;1:3;" ]] || { echo "the hits applied to us are $ev, expected exactly 1:9;1:7;1:5;1:3; (an op 7 from player 3 got through?)"; return 1; }
        grep -qE 'W3C duel op 7 refused not-authority from 3, 1 refused([[:space:]]|$)' "$SLOG" || { echo "player 3's op 7 was not refused as not-authority"; return 1; }
        awk '/W3C duel op [0-9]+ refused/ && !/not-authority from 3,/ { bad = 1 } END { exit bad }' "$SLOG" || { echo "a DUEL op was refused for another reason or from another player"; return 1; }
        grep -qE 'W3C duel end 2 vs 1 winner 1 reason knockout([[:space:]]|$)' "$SLOG" || { echo "no end with the host winning by knockout"; return 1; }
        [[ $(grep -c 'W3C duel knockout[[:space:]]*$' "$SLOG") == 1 ]] || { echo "not exactly one knockout of ours"; return 1; }
        grep -qE 'W3C duel cleanup health [0-9]+ lock released([[:space:]]|$)' "$SLOG" || { echo "no cleanup with the lock released"; return 1; }
        grep -q '^ACK 3$' "$RESULTS/fakeclient2.log" || { echo "the second fakeclient is not player 3"; return 1; }
        ;;
    duel_attack)
        grep -qE 'W3C duel start 2 vs 1([[:space:]]|$)' "$SLOG" || { echo "no start 2 vs 1"; return 1; }
        grep -qE 'W3C duel end 2 vs 1 winner 0 reason distance([[:space:]]|$)' "$SLOG" || { echo "no end without a winner (distance)"; return 1; }
        grep -qE 'W3C duel cleanup health [0-9]+ lock released([[:space:]]|$)' "$SLOG" || { echo "no cleanup with the lock released"; return 1; }
        ! grep -q 'W3C duel claim send failed' "$SLOG" || { echo "a claim could not be sent"; return 1; }
        local sent got swung c
        sent=$(grep -oE 'W3C duel claim sent on 1 swing [0-9]+' "$SLOG" | awk '{ printf "%s;", $8 }')
        got=$(awk '$1 == "EVENT" && $2 == 2 && $3 == 6 && $4 == 6 && $5 == 1 { printf "%s;", $6 }' "$RESULTS/fakeclient.log")
        [[ -n $sent && $(tr -cd ';' <<<"$sent" | wc -c) -ge 3 ]] || { echo "fewer than 3 claims sent ($sent): the swings did not reach the host's puppet"; return 1; }
        [[ $sent == "$got" ]] || { echo "the host got the claims $got, we sent $sent"; return 1; }
        swung=$(grep -oE 'W3C-TEST-INFO duel swing [0-9]+ counter [0-9]+' "$SLOG" | awk '{ printf "%s;", $6 }')
        for c in $(tr ';' ' ' <<<"$sent"); do
            [[ $swung == *";$c;"* || $swung == "$c;"* ]] || { echo "claim counter $c is none of our swings' counters ($swung)"; return 1; }
        done
        ;;
    duel_sign_host)
        grep -qE 'W3C duel challenge from 2 to 1([[:space:]]|$)' "$SLOG" || { echo "no challenge from 2 to 1"; return 1; }
        grep -qE 'W3C duel host start 2 vs 1([[:space:]]|$)' "$SLOG" || { echo "the host did not start the duel 2 vs 1"; return 1; }
        # the sign claims: the sword claim on a sign action, the rate one and the reach one are refused (the first three refusals, in order)
        ev=$(duel_log 'W3C duel claim from 2 refused [a-z-]+, [0-9]+ refused' 7 8)
        [[ $ev == "no-swing:1;rate:2;reach:3;" ]] || { echo "the refused claims are $ev, expected no-swing:1;rate:2;reach:3;"; return 1; }
        ev=$(duel_log 'W3C duel claim from 2 on 1 swing [0-9]+ accepted, [0-9]+ left sign [0-9]' 9 11 14)
        [[ $ev == "176:9:1;200:8:2;16:7:3;40:6:4;" ]] || { echo "the accepted sign hits are $ev, expected 176:9:1; (Aard) 200:8:2; (Igni) 16:7:3; (Yrden) 40:6:4; (Axii)"; return 1; }
        ev=$(duel_log 'W3C duel hit from 2, [0-9]+ left' 6)
        [[ $ev == "9;8;7;6;" ]] || { echo "our health was set by hits $ev, expected 9, 8, 7 and 6 points left"; return 1; }
        ev=$(grep -oE 'W3C duel effect [0-9]+ [a-z]+' "$SLOG" | awk '{ printf "%s:%s;", $4, $5 }')
        [[ $ev == "5:applied;2:applied;6:applied;5:applied;" ]] || { echo "the effects on us are $ev, expected 5:applied;2:applied;6:applied;5:applied;"; return 1; }
        grep -qE 'W3C duel host end 2 vs 1 winner 1 reason forfeit([[:space:]]|$)' "$SLOG" || { echo "the host did not end the duel by player 2's forfeit, won by 1"; return 1; }
        grep -qE 'W3C duel end 1 vs 2 winner 1 reason forfeit([[:space:]]|$)' "$SLOG" || { echo "our own end is not logged"; return 1; }
        ! grep -q 'W3C duel knockout' "$SLOG" || { echo "a knock-out in a duel we won"; return 1; }
        grep -qE 'W3C duel cleanup health [0-9]+ lock released([[:space:]]|$)' "$SLOG" || { echo "no cleanup with the lock released"; return 1; }
        ;;
    duel_sign_attack)
        grep -qE 'W3C duel start 2 vs 1([[:space:]]|$)' "$SLOG" || { echo "no start 2 vs 1"; return 1; }
        grep -qE 'W3C duel end 2 vs 1 winner 0 reason distance([[:space:]]|$)' "$SLOG" || { echo "no end without a winner (distance)"; return 1; }
        grep -qE 'W3C duel cleanup health [0-9]+ lock released([[:space:]]|$)' "$SLOG" || { echo "no cleanup with the lock released"; return 1; }
        ! grep -q 'W3C duel claim send failed' "$SLOG" || { echo "a claim could not be sent"; return 1; }
        local signs sent got
        signs=$(grep -oE 'W3C duel claim sent on 1 swing [0-9]+ sign [0-9]' "$SLOG" | awk '{ printf "%s ", $10 }')
        # the real Igni may claim or not (W3C-TEST-INFO real igni); the simulated casts: Aard, Aard alternate, Igni, (Igni from
        # 8 m: none), Yrden, (Yrden from 4 m: none), Axii, (Quen: none)
        [[ $signs == "1 1 2 3 4 " || $signs == "2 1 1 2 3 4 " ]] || { echo "the claims sent were of the signs ${signs:-none}, expected 1 1 2 3 4 (after a real Igni 2 1 1 2 3 4)"; return 1; }
        sent=$(grep -oE 'W3C duel claim sent on 1 swing [0-9]+ sign [0-9]' "$SLOG" | awk '{ printf "%s;", $8 + 256 * $10 }')
        got=$(awk '$1 == "EVENT" && $2 == 2 && $3 == 6 && $4 == 6 && $5 == 1 { printf "%s;", $6 }' "$RESULTS/fakeclient.log")
        [[ $sent == "$got" ]] || { echo "the host got the claims $got, we sent $sent"; return 1; }
        grep -qE 'W3C duel sign [0-9]+ missed reach: dist [78]\.' "$SLOG" || { echo "no miss of the Igni from 8 m (missed reach)"; return 1; }
        ev=$(grep -oE 'W3C duel effect [0-9]+ [a-z]+' "$SLOG" | awk '{ printf "%s:%s;", $4, $5 }')
        [[ $ev == "5:applied;2:applied;6:applied;" ]] || { echo "the effects on us are $ev, expected 5:applied;2:applied;6:applied;"; return 1; }
        [[ $(grep -oE 'W3C-TEST-INFO slowdown (on|off), health' "$SLOG" | awk '{ printf "%s", $3 }') == "on,off," ]] || { echo "the slowdown of the effect 6 HIT was not logged on and then off"; return 1; }
        grep -q 'W3C-TEST-INFO real igni: ' "$SLOG" || { echo "the script did not say what the real Igni did"; return 1; }
        ;;
    duel_bomb_host)
        grep -qE 'W3C duel host start 2 vs 1([[:space:]]|$)' "$SLOG" || { echo "the host did not start the duel 2 vs 1"; return 1; }
        ev=$(duel_log 'W3C duel claim from 2 refused [a-z-]+, [0-9]+ refused' 7 8)
        [[ $ev == "no-swing:1;" ]] || { echo "the refused claims are $ev, expected no-swing:1; (the bomb claim for a sword)"; return 1; }
        ev=$(duel_log 'W3C duel claim from 2 on 1 swing [0-9]+ accepted, [0-9]+ left sign [0-9]+' 9 11 14)
        [[ $ev == "176:9:5;200:8:6;224:7:9;248:6:7;" ]] || { echo "the accepted bomb hits are $ev, expected 176:9:5;200:8:6;224:7:9;248:6:7;"; return 1; }
        ev=$(grep -oE 'W3C duel effect [0-9]+ [a-z]+' "$SLOG" | awk '{ printf "%s:%s;", $4, $5 }')
        [[ $ev == "5:applied;2:applied;6:applied;" ]] || { echo "the effects on us are $ev, expected 5:applied;2:applied;6:applied;"; return 1; }
        grep -qE 'W3C duel host end 2 vs 1 winner 1 reason forfeit([[:space:]]|$)' "$SLOG" || { echo "the host did not end the duel by player 2's forfeit, won by 1"; return 1; }
        ! grep -q 'W3C duel knockout' "$SLOG" || { echo "a knock-out in a duel we won"; return 1; }
        grep -qE 'W3C duel cleanup health [0-9]+ lock released([[:space:]]|$)' "$SLOG" || { echo "no cleanup with the lock released"; return 1; }
        ;;
    duel_bomb_attack)
        grep -qE 'W3C duel start 2 vs 1([[:space:]]|$)' "$SLOG" || { echo "no start 2 vs 1"; return 1; }
        grep -qE 'W3C duel end 2 vs 1 winner 0 reason distance([[:space:]]|$)' "$SLOG" || { echo "no end without a winner (distance)"; return 1; }
        ! grep -q 'W3C duel claim send failed' "$SLOG" || { echo "a claim could not be sent"; return 1; }
        local signs sent got
        signs=$(grep -oE 'W3C duel claim sent on 1 swing [0-9]+ sign [0-9]+' "$SLOG" | awk '{ printf "%s ", $10 }')
        [[ $signs == "5 " || $signs == "5 6 " ]] || { echo "the claims sent were of the signs ${signs:-none}, expected 5 (Grapeshot, once) and maybe 6 (Dancing Star)"; return 1; }
        [[ $(grep -cE 'W3C duel bomb [0-9]+ sign 5 (direct|blast)' "$SLOG") -eq 1 ]] || { echo "not exactly one Grapeshot blast claimed"; return 1; }
        sent=$(grep -oE 'W3C duel claim sent on 1 swing [0-9]+ sign [0-9]+' "$SLOG" | awk '{ printf "%s;", $8 + 256 * $10 }')
        got=$(awk '$1 == "EVENT" && $2 == 2 && $3 == 6 && $4 == 6 && $5 == 1 { printf "%s;", $6 }' "$RESULTS/fakeclient.log")
        [[ $sent == "$got" ]] || { echo "the host got the claims $got, we sent $sent"; return 1; }
        ;;
    duel_bolt_host)
        grep -qE 'W3C duel host start 2 vs 1([[:space:]]|$)' "$SLOG" || { echo "the host did not start the duel 2 vs 1"; return 1; }
        ev=$(duel_log 'W3C duel claim from 2 refused [a-z-]+, [0-9]+ refused' 7 8)
        [[ $ev == "no-swing:1;" ]] || { echo "the refused claims are $ev, expected no-swing:1; (the bolt claim for a sword)"; return 1; }
        ev=$(duel_log 'W3C duel claim from 2 on 1 swing [0-9]+ accepted, [0-9]+ left sign [0-9]+' 9 11 14)
        [[ $ev == "176:9:11;200:8:11;" ]] || { echo "the accepted bolt hits are $ev, expected 176:9:11;200:8:11;"; return 1; }
        ! grep -q 'W3C duel effect' "$SLOG" || { echo "a bolt hit had an effect on us"; return 1; }
        grep -qE 'W3C duel host end 2 vs 1 winner 1 reason forfeit([[:space:]]|$)' "$SLOG" || { echo "the host did not end the duel by player 2's forfeit, won by 1"; return 1; }
        ! grep -q 'W3C duel knockout' "$SLOG" || { echo "a knock-out in a duel we won"; return 1; }
        grep -qE 'W3C duel cleanup health [0-9]+ lock released([[:space:]]|$)' "$SLOG" || { echo "no cleanup with the lock released"; return 1; }
        ;;
    duel_bolt_attack)
        grep -qE 'W3C duel start 2 vs 1([[:space:]]|$)' "$SLOG" || { echo "no start 2 vs 1"; return 1; }
        grep -qE 'W3C duel end 2 vs 1 winner 0 reason distance([[:space:]]|$)' "$SLOG" || { echo "no end without a winner (distance)"; return 1; }
        ! grep -q 'W3C duel claim send failed' "$SLOG" || { echo "a claim could not be sent"; return 1; }
        local signs sent got
        signs=$(grep -oE 'W3C duel claim sent on 1 swing [0-9]+ sign [0-9]+' "$SLOG" | awk '{ printf "%s ", $10 }')
        [[ $signs == "11 " ]] || { echo "the claims sent were of the signs ${signs:-none}, expected one of sign 11"; return 1; }
        [[ $(grep -cE 'W3C duel bolt [0-9]+ hit' "$SLOG") -eq 1 ]] || { echo "not exactly one bolt hit claimed"; return 1; }
        sent=$(grep -oE 'W3C duel claim sent on 1 swing [0-9]+ sign [0-9]+' "$SLOG" | awk '{ printf "%s;", $8 + 256 * $10 }')
        got=$(awk '$1 == "EVENT" && $2 == 2 && $3 == 6 && $4 == 6 && $5 == 1 { printf "%s;", $6 }' "$RESULTS/fakeclient.log")
        [[ $sent == "$got" ]] || { echo "the host got the claims $got, we sent $sent"; return 1; }
        ;;
    duel_referee)
        grep -q '^ACK 2$' "$RESULTS/fakeclient.log" || { echo "the first fakeclient is not player 2"; return 1; }
        grep -q '^ACK 3$' "$RESULTS/fakeclient2.log" || { echo "the second fakeclient is not player 3"; return 1; }
        grep -qE 'W3C duel challenge from 2 to 3([[:space:]]|$)' "$SLOG" || { echo "no challenge from 2 to 3"; return 1; }
        grep -qE 'W3C duel accept from 3 of 2([[:space:]]|$)' "$SLOG" || { echo "no accept from 3 of 2"; return 1; }
        grep -qE 'W3C duel host start 2 vs 3([[:space:]]|$)' "$SLOG" || { echo "the host did not start the duel 2 vs 3"; return 1; }
        ev=$(duel_log 'W3C duel claim from 2 on 3 swing [0-9]+ accepted, [0-9]+ left' 9 11)
        [[ $ev == "52:9;54:8;56:7;" ]] || { echo "the accepted hits are $ev, expected 52:9;54:8;56:7;"; return 1; }
        grep -qE 'W3C duel host end 3 vs 2 winner 2 reason forfeit([[:space:]]|$)' "$SLOG" || { echo "no end by player 3's forfeit, won by 2"; return 1; }
        ! grep -qE 'W3C duel (start|end|hit|knockout|cleanup)' "$SLOG" || { echo "the referee took part in the duel (a 'W3C duel start|end|hit|knockout|cleanup' line)"; return 1; }
        # what each got: the victim the challenge, the start, the three hits, the end; the attacker only the start and the end
        ev=$(duel_events "$RESULTS/fakeclient2.log" 1)
        [[ $ev == "1:2:0;3:2:0;7:2:9;7:2:8;7:2:7;4:2:2;" ]] || { echo "player 3 got the DUELs $ev, expected 1:2:0;3:2:0;7:2:9;7:2:8;7:2:7;4:2:2;"; return 1; }
        ev=$(duel_events "$RESULTS/fakeclient.log" 1)
        [[ $ev == "3:3:0;4:2:2;" ]] || { echo "player 2 got the DUELs $ev, expected 3:3:0;4:2:2; (no hit: it is the attacker)"; return 1; }
        ;;
    esac
}

# world_open: closed it was not listed and the relay had no OPEN; open it was (1 world) and the peer joined it; closed again
# the list was empty after 5 s. world_browse: the list had the peer's world (plugin and script), World 0 joined it, and our own
# toggle never opened our session.
check_world() {
    local code='[0-9a-f]{16}'
    grep -Eqi "$code" "$BIN/witcher3-coop.log" && { echo "a whole session code is in the plugin log"; return 1; }
    grep -Eqi "$code|([0-9a-f]{4} ){3}[0-9a-f]{4}" "$SLOG" && { echo "a whole session code is in scriptslog.txt"; return 1; }
    relay_log "$RESULTS/relay-world.log" || { echo "the relay's log could not be read"; return 1; }
    grep -q '^open s=' "$RESULTS/relay-world.log" || { echo "the relay never logged an OPEN"; return 1; }
    grep -q 'W3C peer in session ' "$SLOG" || { echo "no peer in the game's session"; return 1; }
    if [[ $SCENARIO == world_open ]]; then
        grep -q '^WORLDS 0$' "$RESULTS/list-closed.log" || { echo "the closed world was listed or the list got no answer (list-closed.log)"; return 1; }
        [[ $(cat "$RESULTS/open-before.txt") == 0 ]] || { echo "the relay saw an OPEN before OpenWorld"; return 1; }
        grep -q '^WORLDS 1$' "$RESULTS/list-open.log" || { echo "the open world was not listed (list-open.log)"; return 1; }
        grep -q '^ACK 2$' "$RESULTS/fakeclient.log" || { echo "the --join-open peer is not player 2 (fakeclient.log)"; return 1; }
        grep -q '^WORLDS 0$' "$RESULTS/list-after.log" || { echo "the closed world is still listed 5 s after (list-after.log)"; return 1; }
        [[ $(grep -c 'W3C open world on' "$SLOG") == 1 && $(grep -c 'W3C open world off' "$SLOG") == 1 ]] ||
            { echo "not exactly one 'open world on' and one 'open world off'"; return 1; }
        [[ $(grep -aoE 'W3C open world (on|off)' "$SLOG" | tr -d '\r' | tr '\n' ',') == "W3C open world on,W3C open world off," ]] ||
            { echo "'open world on' and 'open world off' out of order"; return 1; }
        return 0
    fi
    grep -q 'W3C-TEST-INFO world OpenWorld at start false' "$SLOG" || { echo "OpenWorld was not preset on and reset (an unset toggle reads '', the reset writes false)"; return 1; }
    ! grep -q 'W3C open world on' "$SLOG" || { echo "our own world was opened: OpenWorld was not reset at the launch"; return 1; }
    grep -q 'W3C worlds 1' "$SLOG" || { echo "no 'W3C worlds 1'"; return 1; }
    grep -q 'worlds 1' "$BIN/witcher3-coop.log" || { echo "no 'worlds 1' in the plugin log"; return 1; }
    grep -qE 'W3C join world 0([[:space:]]|$)' "$SLOG" || { echo "no 'W3C join world 0'"; return 1; }
    grep -q '^ACK 1$' "$RESULTS/fakeclient.log" || { echo "the hosting peer is not player 1 (fakeclient.log)"; return 1; }
}

# voice_hear: the plugin started voice, played the orbiter near (gain >= 0.9 within 5 m), fainter at 20 m (0 < gain < 0.9) and
# not at 60 m (gain 0), and the orbiter received the game's open-mic VOICE (needs the game window in front).
check_voice() {
    local plog="$BIN/witcher3-coop.log" fc="$RESULTS/fakeclient.log" own
    grep -q 'voice: started' "$plog" || { echo "no 'voice: started' ($(grep -m1 'voice: NOT started' "$plog"))"; return 1; }
    own=$(awk '$1 == "ACK" {print $2; exit}' "$fc")
    awk '/voice: p=[0-9]+ frames=[0-9]+ played=/ {
            for (i = 1; i <= NF; i++) { split($i, kv, "="); v[kv[1]] = kv[2] }
            if (v["frames"] > 0 && v["played"] > 0 && v["dist"] < 5 && v["gain"] >= 0.9) near = 1
            if (v["frames"] > 0 && v["played"] > 0 && v["dist"] > 15 && v["dist"] < 25 && v["gain"] > 0 && v["gain"] < 0.9) mid = 1
            if (v["frames"] > 0 && v["dist"] > 50 && v["gain"] == 0) far = 1
        }
        END { if (!near) print "no played frames at full gain within 5 m"; if (!mid) print "no played frames at 0 < gain < 0.9 near 20 m"
              if (!far) print "no frames at gain 0 near 60 m"; exit !(near && mid && far) }' "$plog" || return 1
    [[ $(awk -v own="$own" '$1 == "VOICE" && $2 != own' "$fc" | wc -l) -ge 25 ]] ||
        { echo "the orbiter received fewer than 25 VOICE from the game (fakeclient.log; the game window not in front?)"; return 1; }
}

check_send_state() {
    local points="$RESULTS/points.txt" fc="$RESULTS/fakeclient.log"
    grep -oE 'W3C-TEST-INFO point [0-9]+ [-0-9.]+ [-0-9.]+' "$SLOG" | sort -u -k3,3n | awk '{print $3, $4, $5}' >"$points"
    [[ $(wc -l <"$points") -eq 3 ]] || { echo "send_state: expected 3 'W3C-TEST-INFO point' lines, got $(wc -l <"$points")"; return 1; }
    awk -v own="$(awk '$1 == "ACK" {print $2; exit}' "$fc")" '
        FNR == NR { px[$1] = $2; py[$1] = $3; next }
        $1 == "PONG" { if (n > max) max = n; n = 0 }
        $1 == "STATE" && $2 != own {
            n++
            for (i in px)
                if ($4 - px[i] <= 0.5 && px[i] - $4 <= 0.5 && $5 - py[i] <= 0.5 && py[i] - $5 <= 0.5 && $9 != 0) seen[i] = 1
        }
        END {
            for (i in px) if (!seen[i]) { printf "send_state: no STATE near point %d (%s %s) with area != 0\n", i, px[i], py[i]; bad = 1 }
            if (n > max) max = n
            if (max > 21) { printf "send_state: %d STATEs within one second, more than 21\n", max; bad = 1 }
            exit bad
        }' "$points" "$fc"
}

if [[ $result == *"W3C-TEST PASS"* ]]; then
    if [[ $SCENARIO == relay_restart ]] && ! { [[ -n $restarted ]] && fresh "$BIN/witcher3-coop.log" &&
        awk '/joined p=/ {j++} /rejoin:/ && j {r++} /joined p=/ && r && j > 1 {ok = 1} END {exit !(ok && r == 1)}' "$BIN/witcher3-coop.log"; }; then
        finish 1 "ingame: relay_restart passed in the script but the plugin log has no join, one rejoin, join sequence"
    fi
    if [[ $SCENARIO == version_mismatch ]] && ! { [[ -n $updated ]] && fresh "$BIN/witcher3-coop.log" &&
        awk '/rejected version/ {r++} /joined p=/ && r {ok = 1} END {exit !(ok && r == 1)}' "$BIN/witcher3-coop.log"; }; then
        finish 1 "ingame: version_mismatch passed in the script but the plugin log has no single rejected version, then joined"
    fi
    # in ghost the game joins first: as player 1 it follows nobody's clock or weather (the orbiter advertises both)
    if [[ $SCENARIO == ghost ]] && grep -q 'W3C world:' "$SLOG"; then
        finish 1 "ingame: ghost passed in the script but the game, player 1, followed another player's time or weather (scriptslog.txt)"
    fi
    # the game's own STATEs carry its time of day, and a known weather code once the weather is up (right after the load
    # its name is not in the table yet: 0, unknown)
    if [[ $SCENARIO == world_sync ]] && ! awk '$1 == "STATE" { n++; if ($12 < 1 || $12 > 86400) bad++; if ($13 >= 1) known++ } END { exit !(n >= 100 && !bad && known >= 100) }' "$RESULTS/fakeclient.log"; then
        finish 1 "ingame: world_sync passed in the script but the game's STATEs lack a time of day or weather code (fakeclient.log)"
    fi
    # the options page: joined, left (the relay drops the member at once), joined again, then a new session; the code is
    # never written out beyond its first 4 hex digits
    if [[ $SCENARIO == join_ingame ]]; then
        relay_log "$RESULTS/relay-join.log" || finish 2 "ingame: join_ingame: the relay's log could not be read"
    fi
    if [[ $SCENARIO == join_ingame ]] && ! { fresh "$BIN/witcher3-coop.log" &&
        awk '/joined p=/ {j++} / left\r?$/ && j == 1 {l = 1} /join session=/ && l {n++} END {exit !(l && n == 3 && j == 4)}' "$BIN/witcher3-coop.log" &&
        grep -q '^leave s=' "$RESULTS/relay-join.log"; }; then
        finish 1 "ingame: join_ingame passed in the script but the plugin log lacks joined, left, three joins and four joined, or the relay no leave"
    fi
    # the re-join is a fresh instance: a second instance of the game reaches the orbiter, and its STATEs echo the orbiter's
    # instance, the only way a real peer binds it (T73, T80)
    if [[ $SCENARIO == join_ingame ]] && ! awk '$1 == "INSTANCE" {me = $2} $1 == "STATE" && NF == 15 {if (!($14 in seen)) seen[$14] = ++n; if (seen[$14] == 2 && $15 == me && !($3 in seq)) {seq[$3] = 1; c++}}
            END {exit !(me != "" && n >= 2 && c >= 20)}' "$RESULTS/fakeclient.log"; then
        finish 1 "ingame: join_ingame passed in the script but the orbiter saw no second instance of the game echoing it (fakeclient.log)"
    fi
    if [[ $SCENARIO == join_ingame ]] && grep -Eqi '[0-9a-f]{16}' "$BIN/witcher3-coop.log"; then
        finish 1 "ingame: join_ingame wrote a whole session code into the plugin log"
    fi
    if [[ $SCENARIO == join_ingame ]] && grep -Eqi '[0-9a-f]{16}|([0-9a-f]{4} ){3}[0-9a-f]{4}' "$SLOG"; then
        finish 1 "ingame: join_ingame wrote a session code into scriptslog.txt"
    fi
    if [[ $SCENARIO == world_open || $SCENARIO == world_browse ]] && ! msg=$(check_world); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == ghost_boat_land ]] && [[ $(grep -Ec 'W3C puppet boat refused [1-5]: no water' "$SLOG") != 1 ]]; then
        finish 1 "ingame: ghost_boat_land passed in the script but scriptslog.txt has not exactly one boat refused line"
    fi
    if [[ $SCENARIO == nest_fanout ]] && ! msg=$(check_nest_fanout); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == lead_handover ]] && ! msg=$(check_lead_handover); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == snapshot_* ]] && ! msg=$(check_snapshot); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == nest_host || $SCENARIO == nest_client ]] && ! msg=$(check_nest_shared); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == mob_host_nest ]] && ! msg=$(check_mob_host_nest); then
        finish 1 "ingame: mob_host_nest passed in the script but the recording has $msg"
    fi
    if [[ $SCENARIO == dialog_* ]] && ! msg=$(check_dialog); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == quest_* ]] && ! msg=$(check_quest); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == mobhit_* ]] && ! msg=$(check_mobhit); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == duel_* ]] && ! msg=$(check_duel); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == gold_* ]] && ! msg=$(check_gold); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == item_* ]] && ! msg=$(check_item); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO =~ ^(ping_send|ping_receive|follow_peer|follow_world)$ ]] && ! msg=$(check_party); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == xp_* ]] && ! msg=$(check_xp); then
        finish 1 "ingame: $SCENARIO passed in the script but $msg"
    fi
    if [[ $SCENARIO == mob_host ]] && ! msg=$(check_mob_host); then
        finish 1 "ingame: mob_host passed in the script but the recording has $msg"
    fi
    if [[ $SCENARIO == mob_hit_client ]] && ! msg=$(check_mob_hit_client); then
        finish 1 "ingame: mob_hit_client passed in the script but $msg"
    fi
    if [[ $SCENARIO == mob_hit_host ]] && ! msg=$(check_mob_hit_host); then
        finish 1 "ingame: mob_hit_host passed in the script but $msg"
    fi
    if [[ $SCENARIO == voice_hear ]] && ! msg=$(check_voice); then
        finish 1 "ingame: voice_hear passed in the script but $msg"
    fi
    if [[ $SCENARIO == send_state ]] && ! msg=$(check_send_state); then
        finish 1 "ingame: send_state passed in the script but $msg"
    fi
    # T139: 5 or more of the game's STATEs carry W3C_STATE_DOWN (8), then later ones without it
    if [[ $SCENARIO == player_death ]] && ! awk -v own="$(awk '$1 == "ACK" {print $2; exit}' "$RESULTS/fakeclient.log")" '
            $1 == "STATE" && $2 != own { if (int($11 % 256 / 8) % 2) down++; else if (down) up++ } END { exit !(down >= 5 && up >= 5) }' "$RESULTS/fakeclient.log"; then
        finish 1 "ingame: player_death passed in the script but the game's STATEs lack W3C_STATE_DOWN, or it did not clear (fakeclient.log)"
    fi
    # T138: 20 or more of the game's STATEs carry a health of 40..70 % (we stood at half; it regenerates slowly)
    if [[ $SCENARIO == peer_health ]] && ! awk -v own="$(awk '$1 == "ACK" {print $2; exit}' "$RESULTS/fakeclient.log")" '
            $1 == "STATE" && $2 != own { h = int($11 / 256) % 256 - 1; if (h >= 40 && h <= 70) ok++ } END { exit !(ok >= 20) }' "$RESULTS/fakeclient.log"; then
        finish 1 "ingame: peer_health passed in the script but the game's STATEs lack a health of 40..70 % (fakeclient.log)"
    fi
    # T124: the orbiter's puppet played each kind (1 sword, 2 sign, 3 throw), and 5 or more of the game's STATEs carry
    # our sign cast (kind 2 in flags bits 16..19)
    if [[ $SCENARIO == puppet_attack ]]; then
        for k in 1 2 3; do
            grep -q "W3C puppet 2 action $k played yes" "$SLOG" ||
                finish 1 "ingame: puppet_attack passed in the script but the puppet did not play action $k (scriptslog.txt)"
        done
        awk -v own="$(awk '$1 == "ACK" {print $2; exit}' "$RESULTS/fakeclient.log")" '
            $1 == "STATE" && $2 != own { if (int($11 / 65536) % 16 == 2 && int($11 / 1048576) % 256 != 0) ok++ } END { exit !(ok >= 5) }' "$RESULTS/fakeclient.log" ||
            finish 1 "ingame: puppet_attack passed in the script but the game's STATEs lack our sign cast (fakeclient.log)"
    fi
    # the orbiter sends its own swimming bit; the game's STATEs (every one after the player swims) must carry it too
    if [[ $SCENARIO == ghost_swim ]] && ! awk '$1 == "STATE" { n++; if ($11 % 256 != 2) bad++ } END { exit !(n >= 100 && !bad) }' "$RESULTS/fakeclient.log"; then
        finish 1 "ingame: ghost_swim passed in the script but the game's STATEs lack W3C_STATE_SWIMMING (fakeclient.log)"
    fi
    if [[ -n $RELAY ]] && ! { fresh "$BIN/witcher3-coop.log" && grep -qF "$EXPECT_RELAY_LOG" "$BIN/witcher3-coop.log"; }; then
        finish 1 "ingame: $SCENARIO passed in the script but the plugin log has no '$EXPECT_RELAY_LOG'"
    fi
    if [[ $SCENARIO == ghost_look ]] && ! { fresh "$RESULTS/fakeclient.log" &&
        grep -Eq '^LOOK [1-5] 0 [0-9]+ Starting Armor$' "$RESULTS/fakeclient.log" &&
        grep -Eq '^LOOK [1-5] 6 [0-9]+ Half With Tail Hairstyle$' "$RESULTS/fakeclient.log"; }; then
        finish 1 "ingame: ghost_look passed in the script but the orbiter got no LOOK of the player's armour and hair"
    fi
    if [[ $SCENARIO == area_change ]] && ! { fresh "$SLOG" &&
        awk '/W3C peer (left|arrived) / {n++; if (n == 1 && $0 ~ /W3C peer left [1-5] 4 "[^"]+"\r?$/) {id = $5; ok = 1}
            else if (n == 2 && $0 ~ /W3C peer arrived [1-5]\r?$/) ok = ok && ($5 + 0 == id + 0); else ok = 0}
            END {exit !(ok && n == 2)}' "$SLOG"; }; then
        finish 1 "ingame: area_change passed in the script but scriptslog.txt does not have exactly 'W3C peer left <id> 4 \"<name>\"' then 'W3C peer arrived <id>'"
    fi
    if [[ $SCENARIO == fast_travel ]] && ! { fresh "$BIN/witcher3-coop.log" && [[ $(grep -c 'joined p=' "$BIN/witcher3-coop.log") == 1 ]] &&
        ! grep -q 'rejoin:' "$BIN/witcher3-coop.log" && grep -q '^RECENTRE 4$' "$RESULTS/fakeclient.log"; }; then
        finish 1 "ingame: fast_travel passed in the script but the plugin log has a re-join or the orbiter did not follow (RECENTRE 4)"
    fi
    if [[ $SCENARIO == relay_unresolved ]] && ! { fresh "$BIN/witcher3-coop.log" &&
        [[ $(grep -c 'relay w3c-test.invalid not resolved, still trying' "$BIN/witcher3-coop.log") == 1 ]]; }; then
        finish 1 "ingame: relay_unresolved passed in the script but the plugin log lacks one 'not resolved, still trying' line"
    fi
    if [[ $SCENARIO == smoke ]] && ! { fresh "$BIN/witcher3-coop.log" && grep -q 'exe ok' "$BIN/witcher3-coop.log"; }; then
        finish 1 "ingame: smoke passed but the plugin log has no 'exe ok'"
    fi
    finish 0 "$result"
fi
finish 1 "$result"
}

main "$@"
