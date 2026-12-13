#!/usr/bin/env bash
# Levels 3-4: run one scenario in the real game (Linux, Steam + Proton). See docs/test-automation.md.
#
#   ingame.sh <scenario> [timeout_s]     scenarios: compile, smoke. Default timeout 420 s (intro movies, ~3 min).
#
# Exit: 0 PASS, 1 FAIL, 2 timeout, mod not loaded or mod disabled. Logs go to test-results/<timestamp>-<scenario>/.
set -euo pipefail
cd "$(dirname "$0")/../.."

SCENARIO=${1:-}
TIMEOUT=${2:-420}
[[ $SCENARIO =~ ^[a-z0-9_-]{1,31}$ ]] || { echo "usage: $0 <scenario> [timeout_s]" >&2; exit 2; }
[[ $TIMEOUT =~ ^[1-9][0-9]*$ ]] || { echo "usage: $0 <scenario> [timeout_s]" >&2; exit 2; }

paths=$(tools/launch/linux.sh paths)
GAME_DIR=$(sed -n 's/^game  *//p' <<<"$paths")  # the dir linux.sh run launches
DOCS=$(sed -n 's/^docs  *//p' <<<"$paths")
[[ -n $GAME_DIR && -n $DOCS ]] || { echo "ingame: game or Documents dir not found (tools/launch/linux.sh paths)" >&2; exit 2; }
BIN=$GAME_DIR/bin/x64_dx12
CONTROL=$BIN/witcher3-coop.test
SETTINGS=$DOCS/mods.settings

pgrep -f witcher3.exe >/dev/null && { echo "ingame: witcher3.exe is already running" >&2; exit 2; }

RESULTS=test-results/$(date +%Y%m%d_%H%M%S)-$SCENARIO
MARK=$RESULTS/mark
mkdir -p "$RESULTS"

# shellcheck disable=SC2329  # runs from the EXIT trap
cleanup() {
    local f
    rm -f "$CONTROL"
    pkill -f witcher3.exe || true
    for _ in $(seq 10); do pgrep -f witcher3.exe >/dev/null || break; sleep 1; done
    pkill -KILL -f witcher3.exe || true
    for f in "$DOCS/scriptslog.txt" "$BIN/witcher3-coop.log" "$BIN/dinput8.log" "$BIN/WitcherNativeBridge.log" "$SETTINGS"; do
        if [[ -f $f ]]; then cp "$f" "$RESULTS/"; fi
    done
}
trap cleanup EXIT

# Patch 5.02 writes Enabled=false on a compile error and keeps the mod disabled after a fix: drop our section.
if [[ -f $SETTINGS ]]; then
    cp "$SETTINGS" "$RESULTS/mods.settings.before"
    awk '/^\[/ {skip = (tolower($0) ~ /^\[modwitcher3coop\]/)} !skip' "$SETTINGS" >"$SETTINGS.w3c-tmp"
    mv "$SETTINGS.w3c-tmp" "$SETTINGS"
fi

echo "test=$SCENARIO" >"$CONTROL"
touch "$MARK"
tools/launch/linux.sh run

# fresh = file exists and was written after the mark (logs of earlier runs do not count)
fresh() { [[ -f $1 && $1 -nt $MARK ]]; }
SLOG=$DOCS/scriptslog.txt
mod_disabled() {
    fresh "$SETTINGS" &&
        awk '/^\[/ {in_mod = (tolower($0) ~ /^\[modwitcher3coop\]/)} in_mod && /^Enabled=(false|0)/ {found = 1} END {exit !found}' "$SETTINGS"
}

finish() { echo "$2"; echo "exit $1"; exit "$1"; }

echo "ingame: waiting for the game process"
for _ in $(seq 120); do
    pgrep -f witcher3.exe >/dev/null && break
    sleep 1
done
pgrep -f witcher3.exe >/dev/null || finish 2 "ingame: game did not start"

find_result() { fresh "$SLOG" && grep -E "W3C-TEST (PASS|FAIL) ${SCENARIO}([:[:space:]]|\$)" "$SLOG" | tail -n 1 || true; }

deadline=$((SECONDS + TIMEOUT))
result=""
while ((SECONDS < deadline)); do
    result=$(find_result)
    [[ -n $result ]] && break
    mod_disabled && finish 2 "ingame: mod disabled (script compile error)"
    pgrep -f witcher3.exe >/dev/null || break
    sleep 2
done

if [[ -z $result ]]; then  # the game may have written the result and exited between the last check and now
    result=$(find_result)
fi
if [[ -z $result ]]; then
    mod_disabled && finish 2 "ingame: mod disabled (script compile error)"
    { fresh "$SLOG" && grep -q 'W3C-BUILD' "$SLOG"; } || finish 2 "ingame: no W3C-BUILD line (mod not loaded)"
    finish 2 "ingame: no result before the game ended or the ${TIMEOUT} s timeout"
fi

for _ in $(seq 10); do  # RequestExit should end the game
    pgrep -f witcher3.exe >/dev/null || break
    sleep 2
done
pgrep -f witcher3.exe >/dev/null && echo "ingame: the game did not exit by itself, killing it"

if [[ $result == *"W3C-TEST PASS"* ]]; then
    if [[ $SCENARIO == smoke ]] && ! { fresh "$BIN/witcher3-coop.log" && grep -q 'exe ok' "$BIN/witcher3-coop.log"; }; then
        finish 1 "ingame: smoke passed but the plugin log has no 'exe ok'"
    fi
    finish 0 "$result"
fi
finish 1 "$result"
