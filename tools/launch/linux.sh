#!/usr/bin/env bash
# Launch The Witcher 3 (Steam, Proton) with witcher3-coop. Linux desktop and Steam Deck.
#
#   linux.sh paths            show detected Steam, game and prefix paths
#   linux.sh setup            one-time: dinput8=native,builtin override in the game's Proton prefix
#   linux.sh unsetup          remove that override
#   linux.sh run [args...]    start the game: --launcher-skip -debugscripts + extra args
#   linux.sh logs             follow script, plugin and ASI loader logs
#   linux.sh report           write witcher3-coop-report-<time>.txt here: the mod's log lines, without the relay
#                             address, IPv4 addresses or your user name (the session code is never logged)
#
# Env: STEAM_ROOT (Steam dir) overrides auto-detection.
# Background: docs/re/runtime-and-platforms.md (section 1.1, 1.2).
set -euo pipefail

APP_ID=292030
DEFAULT_ARGS=(--launcher-skip -debugscripts)

die() { echo "error: $*" >&2; exit 1; }

find_steam_root() {
    [[ -n ${STEAM_ROOT:-} ]] && { echo "$STEAM_ROOT"; return; }
    local d
    for d in ~/.local/share/Steam ~/.steam/steam ~/.var/app/com.valvesoftware.Steam/.local/share/Steam; do
        [[ -f $d/steamapps/libraryfolders.vdf ]] && { echo "$d"; return; }
    done
    die "Steam not found, set STEAM_ROOT"
}

# Steam library (any of libraryfolders.vdf) that holds the game.
find_library() {
    local root=$1 lib
    while read -r lib; do
        [[ -f $lib/steamapps/appmanifest_$APP_ID.acf ]] && { echo "$lib"; return; }
    done < <(sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"$/\1/p' "$root/steamapps/libraryfolders.vdf")
    die "The Witcher 3 (app $APP_ID) not installed in any Steam library"
}

STEAM_ROOT=$(find_steam_root)
LIBRARY=$(find_library "$STEAM_ROOT")
GAME_DIR="$LIBRARY/steamapps/common/The Witcher 3"
PREFIX=$LIBRARY/steamapps/compatdata/$APP_ID/pfx
DOCS="$PREFIX/drive_c/users/steamuser/Documents/The Witcher 3"
BIN="$GAME_DIR/bin/x64_dx12"

steam_cmd() {
    if command -v steam >/dev/null; then steam "$@"
    elif flatpak info com.valvesoftware.Steam >/dev/null 2>&1; then flatpak run com.valvesoftware.Steam "$@"
    else die "steam command not found"
    fi
}

protontricks_cmd() {
    if command -v protontricks >/dev/null; then protontricks "$@"
    elif flatpak info com.github.Matoking.protontricks >/dev/null 2>&1; then flatpak run com.github.Matoking.protontricks "$@"
    else die "protontricks not found (Arch: pacman -S protontricks, Steam Deck: install it from Discover)"
    fi
}

override_set() { grep -q '^"dinput8"="native,builtin"' "$PREFIX/user.reg" 2>/dev/null; }  # ponytail: not scoped to the [DllOverrides] section

cmd_paths() {
    printf '%-10s %s\n' steam "$STEAM_ROOT" library "$LIBRARY" game "$GAME_DIR" prefix "$PREFIX" docs "$DOCS"
    printf '%-10s %s\n' override "$(override_set && echo set || echo 'not set (run: setup)')"
    printf '%-10s %s\n' loader "$([[ -f $BIN/dinput8.dll ]] && echo present || echo missing)"
    printf '%-10s %s\n' mod "$([[ -d $GAME_DIR/mods/modWitcher3Coop ]] && echo present || echo missing)"
}

cmd_setup() {
    [[ -d $PREFIX ]] || die "no Proton prefix at $PREFIX, start the game once from Steam first"
    override_set && { echo "dinput8 override already set"; return; }
    protontricks_cmd -c 'wine reg add "HKCU\Software\Wine\DllOverrides" /v dinput8 /d native,builtin /f' "$APP_ID"
    # wineserver writes user.reg a few seconds after protontricks returns
    for _ in {1..15}; do override_set && { echo "dinput8 override set"; return; }; sleep 1; done
    die "override not visible in user.reg after 15 s, check protontricks output"
}

cmd_unsetup() {
    override_set || { echo "dinput8 override not set"; return; }
    protontricks_cmd -c 'wine reg delete "HKCU\Software\Wine\DllOverrides" /v dinput8 /f' "$APP_ID"
    echo "dinput8 override removed"
}

cmd_run() {
    # Without a running client, "steam -applaunch" starts Steam in the foreground and blocks.
    pgrep -x steam >/dev/null || die "start Steam first"
    override_set || echo "warning: dinput8 override not set, ASI plugins will not load (run: setup)" >&2
    [[ -f $BIN/dinput8.dll ]] || echo "warning: ASI loader missing in $BIN" >&2
    [[ -d $GAME_DIR/mods/modWitcher3Coop ]] || echo "warning: mod not installed in $GAME_DIR/mods" >&2
    steam_cmd -applaunch "$APP_ID" "${DEFAULT_ARGS[@]}" "$@"
}

cmd_logs() {
    # tail -F waits for files that do not exist yet.
    tail -n 50 -F "$DOCS/scriptslog.txt" "$BIN/witcher3-coop.log" "$BIN/dinput8.log" 2>/dev/null
}

# The newest crash report folders (name, dump size, dump time) and the last crash's fields. Never the dump, the save
# copy in the folder, sysinfo.json, CrashReporter.log or crashVisitId.
crash_sections() {
    local appdata="$PREFIX/drive_c/users/steamuser/AppData" d dirs=()
    echo "== crash reports (newest 5, UTC names)"
    for d in "$appdata"/Local/REDEngine/ReportQueue/Witcher3_*; do [[ -d $d ]] && dirs=("$d" "${dirs[@]}"); done  # newest first
    for d in "${dirs[@]:0:5}"; do
        echo "$(basename "$d") $(stat -c '%s bytes, %y' "$d/Witcher3.dmp" 2>/dev/null || echo 'no dump')"
    done
    echo "== last crash"
    grep -aoE '"(timeCrash|crashPatch|crashVersion|isOom|sessionLength|locationName|region)": *("[^"]*"|[^,} ]+)' \
        "$appdata/Roaming/The Witcher 3/CrashInfo.json" 2>/dev/null || echo "(none)"
}

# The report: what docs/release-testing.md asks testers to send, in one file.
cmd_report() {
    local out names proton_log=${PROTON_LOG_DIR:-$HOME}/steam-$APP_ID.log
    out="$PWD/witcher3-coop-report-$(date +%Y%m%d-%H%M%S).txt"
    # Every relay name the ini ever named (the plugin takes the last line; a BOM may lead) and the plugin logged
    names=$( {
        sed '1s/^\xEF\xBB\xBF//' "$BIN/witcher3-coop.ini" 2>/dev/null | sed -nE 's/^[[:space:]]*relay[[:space:]]*=[[:space:]]*([A-Za-z0-9.-]+).*/\1/p' || true
        sed -nE 's/.*(config relay=|relay )([A-Za-z0-9.-]+[.][A-Za-z0-9.-]+)( ->|:| not resolved).*/\2/p' "$BIN/witcher3-coop.log" 2>/dev/null || true
    } | sort -u | awk '{ print length, $0 }' | sort -rn | cut -d' ' -f2-)  # longest first: one may hold another
    # no ini or no log yet: fewer names, still a report
    {
        echo "witcher3-coop report $(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "os: $(uname -sr), launcher: linux.sh"
        cmd_paths
        echo "== mods.settings"; cat "$DOCS/mods.settings" 2>/dev/null || echo "(none)"
        echo "== dinput8.log"; cat "$BIN/dinput8.log" 2>/dev/null || echo "(none)"
        echo "== witcher3-coop.log (last 3000 lines)"; tail -n 3000 "$BIN/witcher3-coop.log" 2>/dev/null || echo "(none)"
        echo "== scriptslog.txt, the mod's lines and errors (last 3000)"
        grep -aiE 'W3C|error' "$DOCS/scriptslog.txt" 2>/dev/null | tail -n 3000 || echo "(none)"
        crash_sections
        if [[ -f $proton_log ]]; then echo "== Proton log (last 200 lines)"; tail -n 200 "$proton_log"; fi
    } | redact "$names" >"$out"
    echo "report: $out"
}

# $1: relay names, one a line ([A-Za-z0-9.-] only: the plugin takes no other). They, any IPv4 address and the user's
# name in paths (/home/<user>, Proton's Z:\home\<user>, a library under /run/media/<user>) go. Longest names first.
redact() {
    local script="" name user re='[0-9]{1,3}(\.[0-9]{1,3}){3}'
    while read -r name; do  # first and in any case: a name may hold a dotted quad (1.2.3.4.nip.io)
        [[ -z $name || $name =~ ^$re$ ]] && continue
        script+="s/${name//./\\.}/RELAY/gI; "
    done <<<"${1:-}"
    script+="s/$re/x.x.x.x/g; s#([\\/])home[\\/][^\\/ ]+#\\1home\\1USER#g"
    user=$(id -un 2>/dev/null || true)
    [[ -n $user ]] && script+="; s#([\\/])${user//./\\.}([\\/])#\\1USER\\2#g"  # a whole path component only
    sed -E "$script"
}

case ${1:-} in
    paths)   cmd_paths ;;
    setup)   cmd_setup ;;
    unsetup) cmd_unsetup ;;
    run)     shift; cmd_run "$@" ;;
    logs)    cmd_logs ;;
    report)  cmd_report ;;
    *)       sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
