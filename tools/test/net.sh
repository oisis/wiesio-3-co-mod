#!/usr/bin/env bash
# Level 2: relay in Docker + fakeclients. Run via tools/test.sh --net (needs out/relay, out/fakeclient).
# Env: W3C_TEST_PORT (default 40199).
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=tools/test/relay.sh
source tools/test/relay.sh

PORT=${W3C_TEST_PORT:-40199}
PROTOCOL=$(sed -n 's/^#define W3C_PROTOCOL_VERSION \([0-9]*\)$/\1/p' shared/protocol.h)  # single source
[[ -n $PROTOCOL ]] || { echo "net: W3C_PROTOCOL_VERSION not found in shared/protocol.h" >&2; exit 1; }
TMP=$(mktemp -d)
trap 'relay_stop; rm -rf "$TMP"' EXIT

for f in out/relay out/fakeclient; do
    [[ -x $f ]] || { echo "net: $f missing, run tools/build.sh first" >&2; exit 1; }
done

relay_start "$PORT" --max-per-ip 256  # every fakeclient comes from the Docker gateway address; ip-limit tests the quota
NAME=$RELAY_NAME

fc() { out/fakeclient --port "$PORT" "$@"; }
player_of() { awk '/^ACK/ {print $2}' "$1"; }
hint_of() { awk '/^HINT/ {print $2; exit}' "$1"; }  # what the relay logs of a session: the top 16 bits of its routing id, not of the code
count() { grep -c "$1" "$2" || true; }  # grep -c prints 0 but exits 1 on no match
# grep over the relay log saved to a file: `docker logs | grep -q` fails under pipefail when grep quits at the first
# match and docker logs gets SIGPIPE, which turns a found line into "missing" (and a negated check into a pass)
relay_grep() { local f=$TMP/relay-$BASHPID.log; docker logs "$NAME" >"$f" 2>&1; grep "$@" "$f"; }
wait_both() { local rc=0; wait "$1" || rc=1; wait "$2" || rc=1; return $rc; }  # plain `wait a b` reports only b
wait_ack() {
    for _ in $(seq 50); do
        grep -q '^ACK' "$1" 2>/dev/null && return 0
        sleep 0.1
    done
    return 1
}

# Each case prints the failure reason and returns 1, or returns 0.
case_join() {
    fc --host 127.0.0.1 --session 101 >"$TMP/join" || { echo "exit $?"; return 1; }
    grep -Eq '^ACK [1-5]$' "$TMP/join" || { echo "no ACK with id 1..5"; return 1; }
}

case_version-reject() {
    local rc=0
    fc --session 102 --version 9.9.9 --join-seq 7 >"$TMP/vr" || rc=$?  # non-zero: the REJECT must echo it
    if [[ $rc != 3 ]] || ! grep -q '^REJECT version$' "$TMP/vr"; then echo "rc=$rc, want 3 and REJECT version"; return 1; fi
    grep -qx "RELAY-VERSION $(<VERSION)" "$TMP/vr" || { echo "no RELAY-VERSION $(<VERSION): $(cat "$TMP/vr")"; return 1; }
}

case_protocol-reject() {
    # a client of another protocol version gets REJECT version in its own version (handshake frame)
    local rc=0 old=$((PROTOCOL - 1))
    fc --session 103 --protocol "$old" --join-seq 9 >"$TMP/pr" || rc=$?
    # reason byte 1 = W3C_REJECT_VERSION, what a client of that version reads
    if [[ $rc != 3 ]] || ! grep -q "^REJECT version protocol $old reason 1\$" "$TMP/pr"; then
        echo "rc=$rc, want 3 and REJECT version protocol $old reason 1: $(cat "$TMP/pr")"; return 1
    fi
}

case_cookie() {
    # a JOIN gets a CHALLENGE and joins nobody; a wrong cookie gets no reply and joins nobody; the session stays empty
    local rc=0
    fc --session 0x0106000000000106 --bad-cookie --silent >"$TMP/ck" || rc=$?
    [[ $rc == 4 ]] || { echo "--bad-cookie: rc=$rc, want 4 (no reply)"; return 1; }
    grep -q '^CHALLENGE$' "$TMP/ck" || { echo "no CHALLENGE for a JOIN"; return 1; }
    ! relay_grep -q "^join s=$(hint_of "$TMP/ck")\.\.\. " || { echo "relay logged a join for a bad cookie"; return 1; }
    fc --session 0x0106000000000106 --silent >"$TMP/ck2" || { echo "good cookie: exit $?"; return 1; }
    grep -Eq '^ACK 1$' "$TMP/ck2" || { echo "want player 1 after the bad cookie: $(cat "$TMP/ck2")"; return 1; }
}

case_bad-token() {
    # a member whose packets carry another token: no PONG, its STATE reaches nobody, its LEAVE removes nothing
    local a=$TMP/bt-a b=$TMP/bt-b r=$TMP/bt-r pb ida
    fc --session 0x0104000000000104 --seconds 4 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 0x0104000000000104 --seconds 1 --bad-token --look 0 'Starting Armor' --mobs 3 2 >"$a" || { kill "$pb" 2>/dev/null; echo "A failed"; return 1; }
    wait "$pb" || { echo "B failed"; return 1; }
    ida=$(player_of "$a")
    ! grep -q "^STATE $ida " "$b" || { echo "B got a STATE with a bad token"; return 1; }
    ! grep -q "^LOOK $ida " "$b" || { echo "B got a LOOK with a bad token"; return 1; }
    ! grep -q "^MOBS $ida " "$b" || { echo "B got a MOBS with a bad token"; return 1; }
    ! grep -q "^LEAVE $ida " "$b" || { echo "a LEAVE with a bad token removed A"; return 1; }
    ! relay_grep -q "^leave s=$(hint_of "$b")\.\.\. p=$ida " || { echo "relay logged a leave for A"; return 1; }
    fc --session 105 --record --bad-token --seconds 3 >"$r" || { echo "recorder failed"; return 1; }
    ! grep -q '^PONG' "$r" || { echo "PONG for a bad token"; return 1; }
    fc --session 105 --record --seconds 3 >"$r" || { echo "recorder failed"; return 1; }
    grep -q '^PONG' "$r" || { echo "no PONG for the right token"; return 1; }
}

case_relay-state() {
    local a=$TMP/rs-a b=$TMP/rs-b pa pb
    # B joins first and stays longer, so B is in the session for every STATE A sends.
    fc --session 201 --seconds 6 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 201 --seconds 5 --world 86380 19 >"$a" & pa=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    local ida idb sent got  # A sends 20/s for 5 s: ~100 states
    ida=$(player_of "$a") idb=$(player_of "$b")
    sent=$(awk '/^SENT/ {print $2}' "$a")
    got=$(awk -v id="$ida" '$1 == "STATE" && $2 == id {seen[$3]} END {print length(seen)}' "$b")  # distinct seq: duplicates cannot mask loss
    ((sent >= 80 && got * 100 >= sent * 95)) || { echo "B got $got of $sent from A"; return 1; }
    [[ $(count "^STATE $ida " "$a") == 0 && $(count "^STATE $idb " "$b") == 0 ]] || { echo "STATE echoed to sender"; return 1; }
    [[ $(count "^STATE $idb " "$a") -gt 0 ]] || { echo "A got nothing from B"; return 1; }
    # A's clock starts at 23:59:40 and wraps past midnight (time of day + 1, at most 86400); B sends none (0)
    awk -v id="$ida" '$1 == "STATE" && $2 == id {n++; if ($13 != 19 || $12 < 1 || $12 > 86400) bad++; if ($12 >= 86381) top++; if ($12 < 100) low++}
        END {exit !(n && !bad && top && low)}' "$b" || { echo "A's time of day or weather did not reach B intact"; return 1; }
    awk -v id="$idb" '$1 == "STATE" && $2 == id && ($12 != 0 || $13 != 0) {bad++} END {exit bad}' "$a" || { echo "B's unknown time or weather arrived set"; return 1; }
}

case_flood() {
    # A sends 500 STATE and 125 LOOK a second for 3 s: the relay forwards at most 60 of both together a second after a
    # burst of 120 and logs the drops; a client joining meanwhile is answered at once
    local a=$TMP/fl-a b=$TMP/fl-b c=$TMP/fl-c pa pb ida got
    fc --session 0x00d2000000000210 --record --seconds 5 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 0x00d2000000000210 --rate 500 --look 0 'Starting Armor' --seconds 3 >"$a" & pa=$!
    sleep 1
    timeout 2 out/fakeclient --port "$PORT" --session 211 --silent >"$c" || { kill "$pa" "$pb" 2>/dev/null; echo "C not answered during the flood"; return 1; }
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    ida=$(player_of "$a")
    got=$(awk -v id="$ida" '($1 == "STATE" || $1 == "LOOK") && $2 == id {n++} END {print n + 0}' "$b")
    ((got >= 250 && got <= 320)) || { echo "B got $got STATE+LOOK from A in 3 s, want 250..320 (60/s after 120: 300; 75/s would be 345)"; return 1; }
    [[ $(count "^LOOK $ida " "$b") -gt 0 ]] || { echo "B got no LOOK from A"; return 1; }
    local hint
    hint=$(hint_of "$a")
    relay_grep -Eq "^limit s=$hint\.\.\. p=$ida .* dropped [0-9]+$" || { echo "no limit line for A"; return 1; }
    (($(docker logs "$NAME" 2>&1 | grep -c "^limit s=$hint\.\.\. p=$ida ") <= 4)) || { echo "more than one limit line a second"; return 1; }
}

case_voice() {
    # A talks for 5 s (25 Opus VOICEs a second); B and C record about 125 each, in order, 1..160 bytes, none echoed to A.
    # D floods 100 VOICEs a second for 3 s next to its normal STATEs: the relay limits the voice bucket only
    local a=$TMP/vo-a b=$TMP/vo-b c=$TMP/vo-c d=$TMP/vo-d e=$TMP/vo-e pa pb pc pd pe ida idd got hint r n bad gaps
    fc --session 0x00d5000000000510 --record --seconds 8 >"$b" & pb=$!
    fc --session 0x00d5000000000510 --record --seconds 8 >"$c" & pc=$!
    { wait_ack "$b" && wait_ack "$c"; } || { kill "$pb" "$pc" 2>/dev/null; echo "B or C got no ACK"; return 1; }
    fc --session 0x00d5000000000510 --voice 440 --seconds 5 >"$a" & pa=$!
    fc --session 0x00d5000000000511 --record --seconds 6 >"$e" & pe=$!
    wait_ack "$e" || { kill "$pa" "$pb" "$pc" "$pe" 2>/dev/null; echo "E got no ACK"; return 1; }
    fc --session 0x00d5000000000511 --voice-flood 100 --seconds 3 >"$d" & pd=$!
    local rc=0 p
    for p in "$pa" "$pb" "$pc" "$pd" "$pe"; do wait "$p" || rc=1; done  # plain `wait a b ...` reports only the last
    ((rc == 0)) || { echo "client failed"; return 1; }
    ida=$(player_of "$a")
    for r in "$b" "$c"; do
        got=$(awk -v id="$ida" '$1 == "VOICE" && $2 == id {n++; if ($4 < 1 || $4 > 160) bad++; if (n > 1 && $3 != (last + 1) % 65536) gaps++; last = $3}
            END {print n + 0, bad + 0, gaps + 0}' "$r")
        read -r n bad gaps <<<"$got"
        ((n >= 100 && n <= 130)) || { echo "$(basename "$r") got $n VOICE from A in 5 s, want 100..130 (125 sent)"; return 1; }
        ((bad == 0)) || { echo "$(basename "$r"): a VOICE length outside 1..160"; return 1; }
        ((gaps <= 5)) || { echo "$(basename "$r"): $gaps gaps in A's VOICE seq on loopback"; return 1; }
    done
    ! grep -q '^VOICE ' "$a" || { echo "A got VOICE lines: an echo to the sender"; return 1; }
    idd=$(player_of "$d")
    hint=$(hint_of "$d")
    got=$(awk -v id="$idd" '$1 == "VOICE" && $2 == id {n++} END {print n + 0}' "$e")
    ((got >= 60 && got <= 200)) || { echo "E got $got VOICE from D in 3 s, want 60..200 (burst 30 + 30 a second; 300 sent)"; return 1; }
    got=$(awk -v id="$idd" '$1 == "STATE" && $2 == id {n++} END {print n + 0}' "$e")
    ((got >= 45)) || { echo "E got only $got STATE from D in 3 s (60 sent): the voice flood limited them"; return 1; }
    docker logs "$NAME" >"$TMP/voice-relay.log" 2>&1
    grep -Eq "^limit-voice s=$hint\.\.\. p=$idd .* dropped [0-9]+\$" "$TMP/voice-relay.log" || { echo "no limit-voice line for D"; return 1; }
    ! grep -Eq "^limit s=$hint\.\.\. p=$idd " "$TMP/voice-relay.log" || { echo "the relay limited D's STATEs"; return 1; }
}

case_mobs() {
    # A sends 4 encounters x 8 wolves (one MOBS every 50 ms, in turn); B records: every encounter arrives with 8 records,
    # each slot at 4 Hz or more, and the relay's rate limit never fires (20 STATE + 20 MOBS a second)
    local a=$TMP/mb-a b=$TMP/mb-b pa pb ida
    fc --session 0x00d3000000000310 --record --seconds 5 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 0x00d3000000000310 --mobs 0x7fffffff 8 --mobs -5 8 --mobs 3 8 --mobs 4000000000 8 --seconds 4 >"$a" & pa=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    ida=$(player_of "$a")
    # the encounter prints as a signed int: 4000000000 is -294967296
    for enc in 2147483647 -5 3 -294967296; do
        awk -v id="$ida" -v enc="$enc" '$1 == "MOBS" && $2 == id && $3 == enc {n++; if ($5 != 8 || NF != 13) bad++}
            END {exit !(n >= 16 && !bad)}' "$b" || { echo "encounter $enc: fewer than 16 MOBS (4 Hz for 4 s) with 8 records: $(grep -c "^MOBS $ida $enc " "$b")"; return 1; }
    done
    awk -v id="$ida" '$1 == "MOBS" && $2 == id {n[$4]++} END {for (s = 0; s < 4; s++) if (n[s] < 16) exit 1}' "$b" || { echo "a slot below 4 Hz"; return 1; }
    [[ $(count '^MOBS [0-9]' "$a") == 0 ]] || { echo "MOBS echoed to sender"; return 1; }
    local hint
    hint=$(hint_of "$a")
    docker logs "$NAME" >"$TMP/mobs-relay.log" 2>&1  # a file: grep -q on a pipe can fail the pipe under pipefail
    grep -q "^limit s=$hint\.\.\. " "$TMP/mobs-relay.log" && { echo "the relay limited A"; return 1; }
    return 0
}

case_events() {
    # A sends 200 HITs to B, both through 30% loss of their own EVENT packets (data, retransmissions and acks): B gets each
    # exactly once and in order, A sees every one acknowledged, and the relay's EVENT limit never fires
    local a=$TMP/ev-a b=$TMP/ev-b pa pb ida idb hint
    fc --session 0x00d4000000000410 --seconds 30 --event-loss 30 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    idb=$(player_of "$b")
    fc --session 0x00d4000000000410 --seconds 28 --event-loss 30 --event-send 200 1 "$idb" >"$a" & pa=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    ida=$(player_of "$a")
    awk -v id="$ida" '$1 == "EVENT" {n++; if ($2 != id || $3 != 1 || $5 != n) bad++} END {exit !(n == 200 && !bad)}' "$b" ||
        { echo "B did not get 200 EVENTs from A exactly once and in order: $(count '^EVENT ' "$b") lines"; return 1; }
    ! grep -q '^EVENT ' "$a" || { echo "A got EVENT lines: an echo to the sender"; return 1; }
    grep -q '^EVENTS-ACKED 200$' "$a" || { echo "A did not see all 200 acknowledged"; return 1; }
    hint=$(hint_of "$a")
    docker logs "$NAME" >"$TMP/events-relay.log" 2>&1
    grep -Eq "^limit(-event)? s=$hint\.\.\. p=$ida " "$TMP/events-relay.log" && { echo "the relay limited A"; return 1; }
    return 0
}

case_log-limit() {
    # a native relay: 80 clients join at once (one session each); at most 50 member lines a second, the rest counted
    local port=$((PORT + 4)) pr i burst=()
    out/relay --max-per-ip 256 "$port" >"$TMP/ll-relay" & pr=$!
    for _ in $(seq 50); do grep -q '^listening' "$TMP/ll-relay" 2>/dev/null && break; sleep 0.1; done
    grep -q '^listening' "$TMP/ll-relay" || { kill "$pr" 2>/dev/null; echo "native relay did not start"; return 1; }
    for i in $(seq 80); do out/fakeclient --port "$port" --session $((1400 + i)) --silent >"$TMP/ll$i" & burst+=($!); done
    for i in "${burst[@]}"; do wait "$i" || true; done
    for _ in $(seq 30); do grep -q '^suppressed' "$TMP/ll-relay" && break; sleep 0.1; done
    kill "$pr" 2>/dev/null; wait "$pr" 2>/dev/null || true
    local acks  # a JOIN lost in the burst (UDP) is no member: count the members the relay admitted
    acks=$(cat "$TMP"/ll[0-9]* | grep -c '^ACK [1-5]$' || true)
    ((acks >= 60)) || { echo "only $acks of 80 joined"; return 1; }
    awk -v n="$acks" '/^join s=/ {j++} /^suppressed/ {s += $2} END {exit !(s >= 1 && j + s == n)}' "$TMP/ll-relay" ||
        { echo "want $acks joins as lines plus suppressed counts, some suppressed: $(grep -c '^join' "$TMP/ll-relay") lines, $(grep '^suppressed' "$TMP/ll-relay" | tr '\n' ' ')"; return 1; }
}

case_look() {
    # A's LOOK reaches B with A's id, its generation and B's token; every slot comes round; a change arrives
    local a=$TMP/lk-a b=$TMP/lk-b pa pb ida gen
    fc --session 202 --seconds 6 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 202 --seconds 5 --look 4 'Long Steel Sword' --look 0 'Starting Armor' --look-at 3 0 '' >"$a" & pa=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    ida=$(player_of "$a")
    ! grep -q '^TOKEN-MISMATCH' "$b" || { echo "B got a LOOK with another token"; return 1; }
    gen=$(awk -v id="$ida" '$1 == "STATE" && $2 == id {print $10; exit}' "$b")  # the relay stamps A's generation
    [[ -n $gen && $gen != 0 ]] || { echo "no STATE generation from A"; return 1; }
    grep -q "^LOOK $ida 4 $gen Long Steel Sword\$" "$b" || { echo "no steel sword LOOK from A with generation $gen"; return 1; }
    [[ $(awk -v id="$ida" '$1 == "LOOK" && $2 == id {s[$3]} END {print length(s)}' "$b") == 9 ]] || { echo "not every slot came round"; return 1; }
    awk -v id="$ida" '$1 == "LOOK" && $2 == id && $3 == 0 {if ($5 == "Starting") a = 1; else if (a && NF == 4) e = 1}
        END {exit !e}' "$b" || { echo "armour then empty armour not seen"; return 1; }
    [[ $(count '^LOOK [0-9]' "$a") == 0 ]] || { echo "LOOK echoed to sender"; return 1; }
    grep -q '^LOOK-CHANGED 0$' "$a" || { echo "A did not change its armour"; return 1; }
}

case_capture() {
    # B dumps every datagram it sends and receives (JOIN_COOKIE included), A sends STATEs: the dump holds neither half of
    # the code (v8 sent the low half in every header, the high half in JOIN_COOKIE) nor A's first position in the clear,
    # and B still reads A's STATE (it opens it)
    local a=$TMP/cp-a b=$TMP/cp-b dump=$TMP/cp-dump pa pb ida
    local code_lo=88776655 code_hi=44332211 pos_hex=0000a0400000000000000000  # the code 0x1122334455667788 as LE bytes; x = 5.0, y = z = 0.0 as float bytes
    fc --session 0x1122334455667788 --dump "$dump" --seconds 5 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 0x1122334455667788 --seconds 3 >"$a" & pa=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    ida=$(player_of "$a")
    grep -q "^STATE $ida 1 5.000 0.000 0.000 " "$b" || { echo "B did not read A's first STATE: $(grep -c '^STATE' "$b") STATEs"; return 1; }
    local hex
    hex=$(od -An -v -tx1 "$dump" | tr -d ' \n')
    ((${#hex} > 2000)) || { echo "dump too small: ${#hex} hex digits"; return 1; }
    local version_hex  # header: magic, protocol version (u16 LE), type 9
    version_hex=$(printf '%02x%02x' $((PROTOCOL & 255)) $((PROTOCOL >> 8)))
    [[ $hex == *5733434f${version_hex}09* ]] || { echo "B's own JOIN_COOKIE is not in the dump"; return 1; }
    [[ $hex != *"$code_lo"* && $hex != *"$code_hi"* ]] || { echo "a half of the code is in the traffic"; return 1; }
    [[ $hex != *"$pos_hex"* ]] || { echo "A's first position is in the traffic in the clear"; return 1; }
    [[ "aa${pos_hex}bb" == *"$pos_hex"* ]] || { echo "the search itself is broken"; return 1; }
}

case_isolation() {
    local pa pb
    fc --session 301 --seconds 3 >"$TMP/iso-a" & pa=$!
    fc --session 302 --seconds 3 >"$TMP/iso-b" & pb=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    if ! grep -q '^ACK' "$TMP/iso-a" || ! grep -q '^ACK' "$TMP/iso-b"; then echo "no ACK"; return 1; fi
    [[ $(count '^STATE' "$TMP/iso-a") == 0 && $(count '^STATE' "$TMP/iso-b") == 0 ]] || { echo "STATE crossed sessions"; return 1; }
}

case_session-code() {
    # two codes whose routing ids share the low half (the header field) and differ in the high half (JOIN_COOKIE) are
    # two sessions: both get player 1 and nothing crosses, not even a STATE the other key cannot open. Found with
    # hashlib.blake2b(b"w3c-coop v9 routing", key=code8, digest_size=32): both routing ids end in 0x60eb31c0
    local pa pb
    fc --session 0x5e5500000000b125 --seconds 3 >"$TMP/sc-a" & pa=$!
    fc --session 0x5e5500000001957e --seconds 3 >"$TMP/sc-b" & pb=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    if ! grep -Eq '^ACK 1$' "$TMP/sc-a" || ! grep -Eq '^ACK 1$' "$TMP/sc-b"; then echo "want player 1 in both"; return 1; fi
    [[ $(count '^STATE' "$TMP/sc-a") == 0 && $(count '^STATE' "$TMP/sc-b") == 0 ]] || { echo "STATE crossed sessions"; return 1; }  # UNOPENED: checked for all cases
}

case_timeout() {
    local a=$TMP/to-a b=$TMP/to-b pa pb
    fc --session 0x0401000000000401 --silent --seconds 13 >"$a" & pa=$!
    wait_ack "$a" || { kill "$pa" 2>/dev/null; echo "A got no ACK"; return 1; }
    fc --session 0x0401000000000401 --seconds 14 >"$b" & pb=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    grep -q "^LEAVE $(player_of "$a") " "$b" || { echo "B got no LEAVE for A"; return 1; }
    relay_grep -q "^timeout s=$(hint_of "$a")\.\.\. p=$(player_of "$a") " || { echo "no timeout line in relay log"; return 1; }
}

case_leave() {
    # A leaves, C takes the freed id: the relay stamps A's generation into its STATEs and LEAVE, and C's is newer
    local a=$TMP/lv-a b=$TMP/lv-b c=$TMP/lv-c pb ida ga gl gc
    fc --session 0x0701000000000701 --seconds 5 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 0x0701000000000701 --seconds 1 >"$a" || { kill "$pb" 2>/dev/null; echo "A failed"; return 1; }
    fc --session 0x0701000000000701 --seconds 1 >"$c" || { kill "$pb" 2>/dev/null; echo "C failed"; return 1; }
    wait "$pb" || { echo "B failed"; return 1; }
    ida=$(player_of "$a")
    [[ $(player_of "$c") == "$ida" ]] || { echo "C did not get A's freed id $ida"; return 1; }
    grep -q "^LEAVE $ida " "$b" || { echo "B got no LEAVE for A"; return 1; }
    relay_grep -q "^leave s=$(hint_of "$b")\.\.\. p=$ida " || { echo "no leave line in relay log"; return 1; }
    ga=$(awk -v id="$ida" '$1 == "STATE" && $2 == id {print $10; exit}' "$b")
    gl=$(awk -v id="$ida" '$1 == "LEAVE" && $2 == id {print $3; exit}' "$b")
    gc=$(awk -v id="$ida" '$1 == "STATE" && $2 == id {g = $10} END {print g}' "$b")
    [[ -n $ga && $ga == "$gl" ]] || { echo "A's STATE generation '$ga' != its LEAVE generation '$gl'"; return 1; }
    [[ -n $gc ]] || { echo "B got no STATE of C"; return 1; }
    local d=$(((gc - ga) & 0xffffffff))  # generations compare wrap-safe
    ((d > 0 && d < 0x80000000)) || { echo "C's generation $gc is not newer than A's $ga"; return 1; }
}

case_leave-lost() {
    # B never sees A's LEAVE (--drop-leave), but the relay's PONG drops A's generation once A is gone; C then takes
    # A's freed id and the PONG lists C's newer generation there
    local a=$TMP/ll-a b=$TMP/ll-b c=$TMP/ll-c pb ida ga gc
    fc --session 0x0702000000000702 --record --drop-leave --seconds 9 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 0x0702000000000702 --seconds 2 >"$a" || { kill "$pb" 2>/dev/null; echo "A failed"; return 1; }
    sleep 1.5  # a PONG with A's id free
    fc --session 0x0702000000000702 --seconds 2 >"$c" || { kill "$pb" 2>/dev/null; echo "C failed"; return 1; }
    wait "$pb" || { echo "B failed"; return 1; }
    ida=$(player_of "$a")
    [[ $(player_of "$c") == "$ida" ]] || { echo "C did not get A's freed id $ida"; return 1; }
    ! grep -q '^LEAVE' "$b" || { echo "B got a LEAVE"; return 1; }
    ga=$(awk -v id="$ida" '$1 == "STATE" && $2 == id {print $10; exit}' "$b")
    gc=$(awk -v id="$ida" '$1 == "STATE" && $2 == id {g = $10} END {print g}' "$b")
    [[ -n $ga && -n $gc && $ga != "$gc" ]] || { echo "STATE generations of A '$ga' and C '$gc'"; return 1; }
    # the PONGs list A's generation for its id while A is in, then 0, then C's
    local pong_gens
    pong_gens=$(awk -v col=$((5 + ida)) '/^PONG/ {print $col}' "$b" | uniq | paste -sd' ')
    [[ $pong_gens == *"0 $gc"* && $pong_gens == *"$ga 0"* ]] || { echo "PONG generations for id $ida: $pong_gens, want $ga, 0, $gc"; return 1; }
}

case_full-party() {
    local i rc=0
    for i in 1 2 3 4 5; do
        fc --session 501 --silent >"$TMP/fp$i" || { echo "client $i exit $?"; return 1; }
        grep -q '^ACK' "$TMP/fp$i" || { echo "client $i no ACK"; return 1; }
    done
    fc --session 501 --join-seq 7 >"$TMP/fp6" || rc=$?  # non-zero: the REJECT must echo it
    if [[ $rc != 3 ]] || ! grep -q '^REJECT full$' "$TMP/fp6"; then echo "6th: rc=$rc, want 3 and REJECT full"; return 1; fi
}

case_garbage() {
    local udp=/dev/udp/127.0.0.1/$PORT
    head -c 36 /dev/urandom >"$udp" || { echo "send failed"; return 1; }
    head -c 20 /dev/zero >"$udp" || { echo "send failed"; return 1; }  # header-sized, wrong magic
    printf 'W3CO\x01\x00\x01' >"$udp" || { echo "send failed"; return 1; }  # truncated header
    printf 'WXCO\x01\x00\x01\x00%12s' '' >"$udp" || { echo "send failed"; return 1; }  # wrong magic, full length
    printf 'x' >"$udp" || { echo "send failed"; return 1; }
    sleep 0.5
    [[ $(docker inspect -f '{{.State.Running}}' "$NAME") == true ]] || { echo "relay died"; return 1; }
    fc --session 601 >"$TMP/garbage" || { echo "client exit $?"; return 1; }
    grep -q '^ACK' "$TMP/garbage" || { echo "no ACK after garbage"; return 1; }
}

case_move() {
    # a live member's JOIN to another session gets no reply and ends nothing (JOIN has no token, so a spoofed one
    # must not evict); after its LEAVE the same address joins the other session
    local port=30211 a=$TMP/mv-a rc=0
    fc --local-port $port --session 0x0801000000000801 --silent >"$a" || { echo "JOIN 801 exit $?"; return 1; }
    fc --local-port $port --session 802 --silent >>"$a" || rc=$?
    [[ $rc == 4 ]] || { echo "JOIN 802 while in 801: rc=$rc, want 4 (no reply)"; return 1; }
    fc --local-port $port --session 0x0801000000000801 --seconds 1 >>"$a" || { echo "rejoin 801 exit $?"; return 1; }  # ends with LEAVE
    fc --local-port $port --session 802 --silent >>"$a" || { echo "JOIN 802 after LEAVE exit $?"; return 1; }
    [[ $(count '^ACK' "$a") == 3 ]] || { echo "want 3 ACKs: $(cat "$a")"; return 1; }
    [[ $(docker logs "$NAME" 2>&1 | grep -c "^join s=$(hint_of "$a")\.\.\. ") == 1 ]] || { echo "relay log: want one join s=$(hint_of "$a")..."; return 1; }
}

case_orbit() {
    local a=$TMP/ob-a b=$TMP/ob-b pa pb idb
    # B waits for A's first STATE and circles 5 m around it
    fc --session 901 --seconds 7 --orbit 5 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 901 --seconds 5 >"$a" & pa=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    idb=$(player_of "$b")
    awk -v id="$idb" '
        $1 == "SELF" {cx = $2; cy = $3}
        $1 == "STATE" && $2 == id {n++; d = sqrt(($4 - cx) ^ 2 + ($5 - cy) ^ 2); if (d < 4.9 || d > 5.1) bad++}
        END {if (n < 40) {print "A saw only " n+0 " states from B"; exit 1}
             if (bad) {print bad " of " n " positions not 5 m from A start"; exit 1}}' "$a"
}

case_ip-limit() {
    # a native relay with a quota of 2 members per address: the third JOIN from loopback (another session) is
    # rejected as full; a burst of rejects logs one line, then (within a second, relay still running) the count
    local port=$((PORT + 3)) pr rc=0 i
    out/relay --max-per-ip 2 "$port" >"$TMP/il-relay" & pr=$!
    for _ in $(seq 50); do grep -q '^listening' "$TMP/il-relay" 2>/dev/null && break; sleep 0.1; done
    grep -q '^listening' "$TMP/il-relay" || { kill "$pr" 2>/dev/null; echo "native relay did not start"; return 1; }
    for i in 1 2; do
        out/fakeclient --port "$port" --session $((1200 + i)) --silent >"$TMP/il$i" || { kill "$pr" 2>/dev/null; echo "member $i exit $?"; return 1; }
    done
    for i in 3 4 5 6; do
        rc=0
        out/fakeclient --port "$port" --session $((1200 + i)) --silent >"$TMP/il$i" || rc=$?
        if [[ $rc != 3 ]] || ! grep -q '^REJECT full$' "$TMP/il$i"; then
            kill "$pr" 2>/dev/null; echo "JOIN $i: rc=$rc, want 3 and REJECT full"; return 1
        fi
    done
    for _ in $(seq 30); do grep -q '^reject suppressed 3$' "$TMP/il-relay" && break; sleep 0.1; done
    kill "$pr" 2>/dev/null; wait "$pr" 2>/dev/null || true
    [[ $(grep -c '^reject full' "$TMP/il-relay") == 1 ]] || { echo "want one reject line: $(grep reject "$TMP/il-relay")"; return 1; }
    grep -q '^reject suppressed 3$' "$TMP/il-relay" || { echo "no 'reject suppressed 3' while running: $(grep reject "$TMP/il-relay")"; return 1; }
    # the default quota is 8
    out/relay "$port" >"$TMP/il-relay8" & pr=$!
    for _ in $(seq 50); do grep -q '^listening' "$TMP/il-relay8" 2>/dev/null && break; sleep 0.1; done
    for i in $(seq 8); do
        out/fakeclient --port "$port" --session $((1210 + i)) --silent >/dev/null || { kill "$pr" 2>/dev/null; echo "default quota: member $i exit $?"; return 1; }
    done
    rc=0
    out/fakeclient --port "$port" --session 1219 --silent >/dev/null || rc=$?
    kill "$pr" 2>/dev/null; wait "$pr" 2>/dev/null || true
    [[ $rc == 3 ]] || { echo "default quota: 9th JOIN rc=$rc, want 3"; return 1; }
    for v in 0 -1 1025 x ''; do
        rc=0
        timeout 2 out/relay --max-per-ip "$v" "$port" 2>/dev/null || rc=$?
        [[ $rc == 2 ]] || { echo "--max-per-ip '$v': rc=$rc, want 2"; return 1; }
    done
}

case_table-full() {
    # a native relay with a table of 3 members: two stay, a third leaves and a fourth takes its slot, then a
    # fifth is rejected as full
    local port=$((PORT + 6)) pr rc=0 i
    out/relay --max-members 3 --max-per-ip 1024 "$port" >"$TMP/tf-relay" & pr=$!
    for _ in $(seq 50); do grep -q '^listening' "$TMP/tf-relay" 2>/dev/null && break; sleep 0.1; done
    grep -q '^listening' "$TMP/tf-relay" || { kill "$pr" 2>/dev/null; echo "native relay did not start"; return 1; }
    for i in 1 2; do
        out/fakeclient --port "$port" --session $((1300 + i)) --silent >"$TMP/tf$i" || { kill "$pr" 2>/dev/null; echo "member $i exit $?"; return 1; }
    done
    out/fakeclient --port "$port" --session 1303 --seconds 1 >"$TMP/tf3" || { kill "$pr" 2>/dev/null; echo "member 3 exit $?"; return 1; }  # ends with LEAVE
    out/fakeclient --port "$port" --session 1304 --silent >"$TMP/tf4" || { kill "$pr" 2>/dev/null; echo "JOIN after a LEAVE exit $?"; return 1; }
    out/fakeclient --port "$port" --session 1305 --join-seq 7 >"$TMP/tf5" || rc=$?
    kill "$pr" 2>/dev/null; wait "$pr" 2>/dev/null || true
    if [[ $rc != 3 ]] || ! grep -q '^REJECT full$' "$TMP/tf5"; then echo "JOIN into a full table: rc=$rc, want 3 and REJECT full"; return 1; fi
    for v in 0 -1 1025 x ''; do
        rc=0
        timeout 2 out/relay --max-members "$v" "$port" 2>/dev/null || rc=$?
        [[ $rc == 2 ]] || { echo "--max-members '$v': rc=$rc, want 2"; return 1; }
    done
}

case_relay-mod-version() {
    # a native relay (not the container) with another mod version rejects our JOIN
    local port=$((PORT + 2)) pr rc=0
    out/relay --mod-version 9.9.9 "$port" >"$TMP/mv-relay" & pr=$!
    for _ in $(seq 50); do grep -q '^listening' "$TMP/mv-relay" 2>/dev/null && break; sleep 0.1; done
    grep -q '^listening' "$TMP/mv-relay" || { kill "$pr" 2>/dev/null; echo "native relay did not start"; return 1; }
    out/fakeclient --port "$port" --session 1001 >"$TMP/mv" || rc=$?
    kill "$pr" 2>/dev/null; wait "$pr" 2>/dev/null || true
    if [[ $rc != 3 ]] || ! grep -q '^REJECT version$' "$TMP/mv"; then echo "rc=$rc, want 3 and REJECT version"; return 1; fi
    grep -qx 'RELAY-VERSION 9.9.9' "$TMP/mv" || { echo "no RELAY-VERSION 9.9.9: $(cat "$TMP/mv")"; return 1; }
    rc=0; out/fakeclient --host relay.example.org --port "$port" >/dev/null 2>&1 || rc=$?
    [[ $rc == 2 ]] || { echo "--host with a name: rc=$rc, want 2 (usage)"; return 1; }
    rc=0; out/fakeclient --host 192.0.2.1 --local-port 40999 --port "$port" >/dev/null 2>&1 || rc=$?
    [[ $rc == 2 ]] || { echo "--local-port with a remote --host: rc=$rc, want 2 (usage)"; return 1; }
    for v in 1.2 +1.2.3 4294967296.0.0 1.2.3x; do
        rc=0
        timeout 2 out/relay --mod-version "$v" "$port" 2>/dev/null || rc=$?
        [[ $rc == 2 ]] || { echo "--mod-version $v: rc=$rc, want 2"; return 1; }
    done
}

case_stats() {
    # a native relay with a stats line every second: a join, a leave and a version reject show up in it
    local port=$((PORT + 5)) pr rc=0 log=$TMP/st-relay
    out/relay --stats-every 1 "$port" >"$log" & pr=$!
    for _ in $(seq 50); do grep -q '^listening' "$log" 2>/dev/null && break; sleep 0.1; done
    grep -q '^listening' "$log" || { kill "$pr" 2>/dev/null; echo "native relay did not start"; return 1; }
    out/fakeclient --port "$port" --session 1301 --seconds 3 --leave-at 1 >"$TMP/st-a" || rc=$?
    out/fakeclient --port "$port" --session 1302 --version 9.9.9 >"$TMP/st-b" || true
    out/fakeclient --port "$port" --session 1303 --bad-cookie --seconds 0 >"$TMP/st-c" 2>&1 || true
    sleep 4
    kill "$pr" 2>/dev/null; wait "$pr" 2>/dev/null || true
    [[ $rc == 0 ]] || { echo "joining client rc=$rc"; return 1; }
    grep -Eq '^stats up=[0-9]+ .* joins=[1-9]' "$log" || { echo "no stats line with a join: $(grep '^stats' "$log")"; return 1; }
    grep -Eq '^stats .* rejects=[1-9][0-9]*/' "$log" || { echo "no stats line with a version reject: $(grep '^stats' "$log")"; return 1; }
    grep -Eq '^stats .* rejects=[0-9]+/[0-9]+/[1-9]' "$log" || { echo "no stats line with a bad cookie: $(grep '^stats' "$log")"; return 1; }
    grep -Eq '^stats .* leaves=[1-9]' "$log" || { echo "no stats line with a leave: $(grep '^stats' "$log")"; return 1; }
    grep -Eq '^stats up=[0-9]+ sessions=1 members=1 in=[1-9][0-9]* out=[1-9]' "$log" || { echo "no stats line with the member: $(grep '^stats' "$log")"; return 1; }
    # counts are per line: the last one, a second after everything ended, is idle
    grep '^stats' "$log" | tail -n 1 | grep -Eq ' joins=0 leaves=0 timeouts=0 rejects=0/0/0 ' || { echo "last stats line not idle: $(grep '^stats' "$log" | tail -n 1)"; return 1; }
    grep -Eq '^stats up=[0-9]+ sessions=0 members=0 ' "$log" || { echo "no stats line with members=0: $(grep '^stats' "$log")"; return 1; }
    for v in 0 -1 3601 x ''; do
        rc=0; timeout 2 out/relay --stats-every "$v" "$port" >/dev/null 2>&1 || rc=$?
        [[ $rc == 2 ]] || { echo "--stats-every '$v': rc=$rc, want 2"; return 1; }
    done
}

case_duel() {
    # B circles A (--orbit-peer 2: A is the second to join) and sends it three DUELs (T175): A prints each once, in order, with B as the sender
    local a=$TMP/du-a b=$TMP/du-b pa pb idb
    fc --session 902 --seconds 8 --orbit 3 --orbit-peer 2 --duel-at 1 1 1 0 --duel-at 1 6 1 255 --duel-at 2 4 0 14 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 902 --seconds 6 >"$a" & pa=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    idb=$(player_of "$b")
    [[ $(awk '$1 == "EVENT" {printf "%s;", $0}' "$a") == "EVENT $idb 6 1 1 0;EVENT $idb 6 6 1 255;EVENT $idb 6 4 0 14;" ]] ||
        { echo "A did not get the three DUELs from B: $(grep '^EVENT' "$a" | tr '\n' ';')"; return 1; }
}

case_gold() {
    # B sends GIVE and GOT to A under 30 % EVENT loss on both sides: A prints each GOLD once, in order (protocol 23)
    local a=$TMP/go-a b=$TMP/go-b pa pb idb rc=0 bad
    for bad in "1 3 1 5" "1 1 1 0" "1 1 0 5" "1 1 2147483648 5" "1 1 1 5001" "1 1 1 1000001"; do  # op, amount, id, id past INT32_MAX, amount past the maximum (W3C_GOLD_MAX + 1)
        # shellcheck disable=SC2086  # the five words are separate arguments
        fc --session 903 --orbit 3 --gold-at $bad >/dev/null 2>&1 || rc=$?
        [[ $rc == 2 ]] || { echo "--gold-at $bad: rc=$rc, want the usage error 2"; return 1; }
        rc=0
    done
    fc --session 903 --seconds 12 --orbit 3 --orbit-peer 2 --event-loss 30 --gold-at 1 1 1 500 --gold-at 1 2 1 500 --gold-at 2 1 2147483647 5000 --gold-at 2 2 77 1 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 903 --seconds 10 --event-loss 30 >"$a" & pa=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    idb=$(player_of "$b")
    [[ $(awk '$1 == "EVENT" {printf "%s;", $0}' "$a") == "EVENT $idb 7 1 1 500;EVENT $idb 7 2 1 500;EVENT $idb 7 1 2147483647 5000;EVENT $idb 7 2 77 1;" ]] ||
        { echo "A did not get the four GOLDs once and in order: $(grep '^EVENT' "$a" | tr '\n' ';')"; return 1; }
}

case_reward() {
    # B sends A a REWARD under 30 % EVENT loss on both sides: A prints it once, with its name (protocol 30); a bad name is a usage error
    local a=$TMP/rw-a b=$TMP/rw-b pa pb idb rc=0
    fc --session 904 --orbit 3 --reward-at 1 bad-name >/dev/null 2>&1 || rc=$?
    [[ $rc == 2 ]] || { echo "--reward-at bad-name: rc=$rc, want the usage error 2"; return 1; }
    fc --session 904 --seconds 12 --orbit 3 --orbit-peer 2 --event-loss 30 --reward-at 1 q002_1_helped_herbalist >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 904 --seconds 10 --event-loss 30 >"$a" & pa=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    idb=$(player_of "$b")
    [[ $(awk '$1 == "EVENT" {printf "%s;", $0}' "$a") == "EVENT $idb 8 0 0 0 q002_1_helped_herbalist;" ]] ||
        { echo "A did not get the REWARD once: $(grep '^EVENT' "$a" | tr '\n' ';')"; return 1; }
}

case_item() {
    # B sends A two PARTs, a GIVE (durability 50 % + 1, 2 parts), a GOT and a BACK under 30 % EVENT loss on both sides: A
    # prints each ITEM once, in order, with the item and ability names (protocol 31); bad ones are usage errors
    local a=$TMP/it-a b=$TMP/it-b pa pb idb rc=0 i
    local -a bad=("1 1 1 1 -" "1 2 1 1 x" "1 1 1 1 bad-name" "1 26113 1 1 x" "1 4 1 1 x" "1 1 1 1001 x")
    for i in "${!bad[@]}"; do  # GIVE without a name, GOT with one, '-' in a name, durability 102, PART count 0, quantity past W3C_ITEM_MAX
        # shellcheck disable=SC2086  # the five words are separate arguments
        fc --session 905 --orbit 3 --item-at ${bad[$i]} >/dev/null 2>&1 || rc=$?
        [[ $rc == 2 ]] || { echo "--item-at ${bad[$i]}: rc=$rc, want the usage error 2"; return 1; }
        rc=0
    done
    fc --session 905 --orbit 3 --item-at 1 1 1 1 " Short" >/dev/null 2>&1 || rc=$?
    [[ $rc == 2 ]] || { echo "--item-at with a leading space: rc=$rc, want the usage error 2"; return 1; }
    fc --session 905 --seconds 12 --orbit 3 --orbit-peer 2 --event-loss 30 --item-at 1 1284 3 1 autogen_steel_dmg \
        --item-at 1 260 3 2 autogen_steel_base --item-at 1 144129 3 1 "Short sword 1" --item-at 2 2 3 1 - \
        --item-at 2 3 4 1000 - >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 905 --seconds 10 --event-loss 30 >"$a" & pa=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    idb=$(player_of "$b")
    [[ $(awk '$1 == "EVENT" {printf "%s;", $0}' "$a") == "EVENT $idb 9 1284 3 1 autogen_steel_dmg;EVENT $idb 9 260 3 2 autogen_steel_base;EVENT $idb 9 144129 3 1 Short sword 1;EVENT $idb 9 2 3 1;EVENT $idb 9 3 4 1000;" ]] ||
        { echo "A did not get the five ITEMs once and in order: $(grep '^EVENT' "$a" | tr '\n' ';')"; return 1; }
}

case_party() {
    # B sends A two PINGs and two FASTTRAVELs (negative x, y, z) under 30 % EVENT loss on both sides: A prints each once, in
    # order, as raw unsigned fields (protocol 32); bad ones are usage errors
    local a=$TMP/pa-a b=$TMP/pa-b pa pb idb rc=0 i
    local -a bad=("--ping-at 1 0 1 1" "--ping-at 1 256 1 1" "--ping-at 1 1 20001 1" "--ping-at 1 1 1 -20001" "--ping-at 1 1 1x 1"
        "--ping-at 1 1 '' 1" "--fasttravel-at 1 1 1 5001 1 1" "--fasttravel-at 1 1 1 -5001 1 1" "--fasttravel-at 1 1 1 1 1 20001"
        "--fasttravel-at 1 1 1 70000 1 1" "--ping-at -1 1 1 1" "--fasttravel-at 1 1 0 1 1 1" "--fasttravel-at 1 1 256 1 1 1")
    for i in "${!bad[@]}"; do  # area 0 and 256, x and y past W3C_MAP_MAX, junk and an empty value, z past W3C_MAP_Z, z past int16, a negative time, world left 0 and 256
        eval "fc --session 906 --orbit 3 ${bad[$i]}" >/dev/null 2>&1 || rc=$?
        [[ $rc == 2 ]] || { echo "${bad[$i]}: rc=$rc, want the usage error 2"; return 1; }
        rc=0
    done
    fc --session 906 --seconds 12 --orbit 3 --orbit-peer 2 --event-loss 30 --ping-at 1 1 -55 -35 --ping-at 1 255 20000 -20000 \
        --fasttravel-at 2 4 1 27 1589 -920 --fasttravel-at 2 1 1 -5000 97 3 >"$b" & pb=$!
    wait_ack "$b" || { kill "$pb" 2>/dev/null; echo "B got no ACK"; return 1; }
    fc --session 906 --seconds 10 --event-loss 30 >"$a" & pa=$!
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    idb=$(player_of "$b")
    [[ $(awk '$1 == "EVENT" {printf "%s;", $0}' "$a") == "EVENT $idb 10 1 4294967241 4294967261;EVENT $idb 10 255 20000 4294947296;EVENT $idb 11 1769732 1589 4294966376;EVENT $idb 11 3967287553 97 3;" ]] ||
        { echo "A did not get the two PINGs and two FASTTRAVELs once and in order: $(grep '^EVENT' "$a" | tr '\n' ';')"; return 1; }
}

# The world cases share the relay's one LIST bucket and its table of open worlds, so they run one after the other.
case_list-empty() {
    fc --list >"$TMP/le" || { echo "exit $?"; return 1; }
    [[ $(<"$TMP/le") == "WORLDS 0" ]] || { echo "want WORLDS 0: $(cat "$TMP/le")"; return 1; }
}

case_open-list() {
    # A opens world 0x4242... (area 7) for 3 s: B lists it, with A's tag; 3 s after A's last OPEN it is gone, A still a member;
    # C opens and quits (LEAVE): gone at once
    local a=$TMP/ol-a c=$TMP/ol-c pa pc
    fc --session 0x4242000000000401 --open 7 --open-until 3 --seconds 8 >"$a" & pa=$!
    wait_ack "$a" || { kill "$pa" 2>/dev/null; echo "A got no ACK"; return 1; }
    sleep 1
    fc --list >"$TMP/ol-1" || { kill "$pa" 2>/dev/null; echo "list 1: exit $?"; return 1; }
    [[ $(<"$TMP/ol-1") == $'WORLDS 1\nWORLD 4242 7 1' ]] || { kill "$pa" 2>/dev/null; echo "want A's world: $(cat "$TMP/ol-1")"; return 1; }
    sleep 5.5
    fc --list >"$TMP/ol-2" || { kill "$pa" 2>/dev/null; echo "list 2: exit $?"; return 1; }
    [[ $(<"$TMP/ol-2") == "WORLDS 0" ]] || { kill "$pa" 2>/dev/null; echo "A's world still listed: $(cat "$TMP/ol-2")"; return 1; }
    fc --session 0x4343000000000402 --open 9 --seconds 5 --leave-at 2 >"$c" & pc=$!
    wait_ack "$c" || { kill "$pa" "$pc" 2>/dev/null; echo "C got no ACK"; return 1; }
    sleep 0.5
    fc --list >"$TMP/ol-3" || { kill "$pa" "$pc" 2>/dev/null; echo "list 3: exit $?"; return 1; }
    [[ $(<"$TMP/ol-3") == $'WORLDS 1\nWORLD 4343 9 1' ]] || { kill "$pa" "$pc" 2>/dev/null; echo "want C's world: $(cat "$TMP/ol-3")"; return 1; }
    wait "$pc" || { kill "$pa" 2>/dev/null; echo "C failed"; return 1; }
    fc --list >"$TMP/ol-4" || { kill "$pa" 2>/dev/null; echo "list 4: exit $?"; return 1; }
    [[ $(<"$TMP/ol-4") == "WORLDS 0" ]] || { kill "$pa" 2>/dev/null; echo "C's world listed after its LEAVE: $(cat "$TMP/ol-4")"; return 1; }
    wait "$pa" || { echo "A failed"; return 1; }
    relay_grep -q "^open s=$(hint_of "$a")\.\.\. p=1\$" || { echo "no open line for A"; return 1; }
    ! relay_grep -Eiq '4242000000000401|4343000000000402' || { echo "the relay logged an open world's code"; return 1; }
}

case_list-page() {
    # 6 open worlds, a page holds 4: two LISTs in a row show all 6 (each starts where the previous one stopped)
    local pids=() i tags
    for i in 1 2 3 4 5 6; do
        fc --session "0x606${i}000000000600" --open "$i" --seconds 6 >"$TMP/lp-$i" & pids+=($!)
    done
    for i in 1 2 3 4 5 6; do
        wait_ack "$TMP/lp-$i" || { kill "${pids[@]}" 2>/dev/null; echo "member $i got no ACK"; return 1; }
    done
    sleep 1.5
    fc --list >"$TMP/lp-a" || { kill "${pids[@]}" 2>/dev/null; echo "list a: exit $?"; return 1; }
    fc --list >"$TMP/lp-b" || { kill "${pids[@]}" 2>/dev/null; echo "list b: exit $?"; return 1; }
    for p in "${pids[@]}"; do wait "$p" || { echo "client failed"; return 1; }; done
    [[ $(head -1 "$TMP/lp-a") == "WORLDS 4" ]] || { echo "first page: $(cat "$TMP/lp-a")"; return 1; }
    tags=$(cat "$TMP/lp-a" "$TMP/lp-b" | awk '$1 == "WORLD" { print $2 }' | sort -u | tr '\n' ' ')
    [[ $tags == "6061 6062 6063 6064 6065 6066 " ]] || { echo "two pages show: $tags"; return 1; }
}

case_list-closed() {
    local a=$TMP/lc-a b=$TMP/lc-b pa pb
    fc --session 0x5151000000000501 --seconds 4 >"$a" & pa=$!
    fc --session 0x5151000000000501 --seconds 4 >"$b" & pb=$!
    { wait_ack "$a" && wait_ack "$b"; } || { kill "$pa" "$pb" 2>/dev/null; echo "no ACK"; return 1; }
    sleep 1
    fc --list >"$TMP/lc" || { kill "$pa" "$pb" 2>/dev/null; echo "list: exit $?"; return 1; }
    wait_both "$pa" "$pb" || { echo "client failed"; return 1; }
    [[ $(<"$TMP/lc") == "WORLDS 0" ]] || { echo "a session without OPEN is listed: $(cat "$TMP/lc")"; return 1; }
}

case_list-full() {
    # 4 members of an open session: listed with players 4; the fifth fills it: not listed
    local pids=() i
    for i in 1 2 3 4 5; do
        fc --session 0x5252000000000502 --open 3 --seconds 6 >"$TMP/lf-$i" & pids+=($!)
        wait_ack "$TMP/lf-$i" || { kill "${pids[@]}" 2>/dev/null; echo "member $i got no ACK"; return 1; }
        sleep 0.3
        fc --list >"$TMP/lf-list-$i" || { kill "${pids[@]}" 2>/dev/null; echo "list $i: exit $?"; return 1; }
    done
    for p in "${pids[@]}"; do wait "$p" || { echo "client failed"; return 1; }; done
    [[ $(<"$TMP/lf-list-4") == $'WORLDS 1\nWORLD 5252 3 4' ]] || { echo "four members: $(cat "$TMP/lf-list-4")"; return 1; }
    [[ $(<"$TMP/lf-list-5") == "WORLDS 0" ]] || { echo "a full session is listed: $(cat "$TMP/lf-list-5")"; return 1; }
}

case_open-bad-token() {
    local a=$TMP/obt-a pa
    fc --session 0x5353000000000503 --open 5 --bad-token --seconds 3 >"$a" & pa=$!
    wait_ack "$a" || { kill "$pa" 2>/dev/null; echo "A got no ACK"; return 1; }
    sleep 1.5
    fc --list >"$TMP/obt" || { kill "$pa" 2>/dev/null; echo "list: exit $?"; return 1; }
    wait "$pa" || { echo "A failed"; return 1; }
    [[ $(<"$TMP/obt") == "WORLDS 0" ]] || { echo "an OPEN with a wrong token is listed: $(cat "$TMP/obt")"; return 1; }
    ! relay_grep -q "^open s=$(hint_of "$a")" || { echo "relay logged an open for a bad token"; return 1; }
}

case_list-version() {
    local rc=0
    fc --list --version 9.9.9 >"$TMP/lv" || rc=$?
    [[ $rc == 4 ]] || { echo "rc=$rc, want 4 (no answer): $(cat "$TMP/lv")"; return 1; }
}

case_list-limit() {
    # 1000 LISTs at once: the one bucket (burst 400, 200 a second) answers about 400, drops the rest and logs it
    local n
    fc --list-flood 1000 >"$TMP/ll" || { echo "exit $?"; return 1; }
    n=$(awk '/^ANSWERS/ {print $2}' "$TMP/ll")
    ((n >= 100 && n <= 700)) || { echo "$n answers to 1000 LISTs, want 100..700"; return 1; }
    sleep 1.2 # the drop line of the last second is printed with the next packet or tick
    relay_grep -Eq '^limit-list dropped [0-9]+$' || { echo "no limit-list line"; return 1; }
}

run_case() {
    local msg
    if msg=$("case_$1" 2>&1); then echo "PASS $1"; else echo "FAIL $1: $msg"; fi >"$TMP/$1.res"
}

list_cases=(list-empty open-list list-closed list-full list-page open-bad-token list-version list-limit)
cases=(join version-reject protocol-reject cookie session-code bad-token relay-state flood mobs voice events log-limit look capture isolation timeout leave leave-lost full-party garbage move orbit duel gold reward item party relay-mod-version stats ip-limit table-full "${list_cases[@]}")
for c in "${cases[@]}"; do
    [[ " ${list_cases[*]} " == *" $c "* ]] || run_case "$c" &  # separate sessions, so cases run concurrently
done
for c in "${list_cases[@]}"; do run_case "$c"; done &
wait

failed=0
for c in "${cases[@]}"; do
    cat "$TMP/$c.res"
    grep -q '^FAIL' "$TMP/$c.res" && failed=1
done
if grep -l '^TOKEN-MISMATCH' "$TMP"/* >/dev/null 2>&1; then  # the relay stamps each recipient's own token
    echo "FAIL token-mismatch: $(grep -l '^TOKEN-MISMATCH' "$TMP"/* | xargs -n1 basename | tr '\n' ' ')"; failed=1
fi
if grep -l '^UNOPENED' "$TMP"/* >/dev/null 2>&1; then  # a STATE or LOOK of another session's key: forwarded across sessions
    echo "FAIL unopened: $(grep -l '^UNOPENED' "$TMP"/* | xargs -n1 basename | tr '\n' ' ')"; failed=1
fi
if ((failed)); then
    keep="test-results/$(date +%Y%m%d_%H%M%S)-net"  # every case's fakeclient output and the relay log, for a flaky case
    mkdir -p "$keep"
    cp -r "$TMP"/. "$keep"/
    docker logs "$NAME" >"$keep/relay.log" 2>&1 || true
    tail -n 60 "$keep/relay.log"
    echo "net: logs kept in $keep"
    exit 1
fi
