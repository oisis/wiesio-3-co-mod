#!/usr/bin/env bash
# Level 1: the launcher's Windows build (out/launcher-cli.exe, the core of Witcher3Coop.exe) under wine: the game found
# in Steam, then GOG, then Epic, each with a candidate on a drive that is gone listed first (two tester bugs were
# exactly that); an install and uninstall in folders with non-ASCII names; a report in Documents; the Linux build's
# dinput8 override read back by Wine. Skipped without wine.
set -euo pipefail
cd "$(dirname "$0")/../.."

command -v wine >/dev/null || { echo "SKIP launcher under wine: wine is not installed"; exit 0; }
tmp=$(mktemp -d)
export W3C_PROC=$tmp/proc  # the launcher's process list: a game running on this machine is not the test's
mkdir -p "$W3C_PROC"
trap 'wineserver -k 2>/dev/null || true; rm -rf "$tmp"' EXIT
# Its own HOME: wine links the prefix's Documents to the real home's, and the report must not land there
mkdir -p "$tmp/home"
export HOME=$tmp/home XDG_CONFIG_HOME=$tmp/home/.config WINEPREFIX=$tmp/pfx WINEDEBUG=-all
export WINEDLLOVERRIDES='mscoree,mshtml='  # no Mono/Gecko install prompts
fail() { echo "FAIL launcher-wine: $*"; exit 1; }
win() { printf 'Z:%s' "${1//\//\\}"; }  # wine maps / to Z:
cli() { wine out/launcher-cli.exe "$@" 2>/dev/null | tr -d '\r'; }
reg() { wine reg "$@" >/dev/null 2>&1 || fail "wine reg $*"; }
mkgame() { mkdir -p "$1/bin/x64_dx12" && echo exe >"$1/bin/x64_dx12/witcher3.exe"; }

wineboot -i >/dev/null 2>&1
for d in "$WINEPREFIX"/drive_c/users/*/*; do  # any folder still linked out of the prefix becomes a plain one
    if [[ -L $d ]]; then rm "$d" && mkdir "$d"; fi
done
# Steam: the first library on drive Q: (gone), the second with the game
mkdir -p "$tmp/steam/steamapps" "$tmp/lib/steamapps"
mkgame "$tmp/lib/steamapps/common/The Witcher 3"
touch "$tmp/lib/steamapps/appmanifest_292030.acf"
lib=$(win "$tmp/lib")
printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"Q:\\\\SteamLibrary"\n\t}\n\t"1"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' \
    "${lib//\\/\\\\}" >"$tmp/steam/steamapps/libraryfolders.vdf"
reg add 'HKCU\Software\Valve\Steam' /v SteamPath /t REG_SZ /d "$(win "$tmp/steam")" /f
cli find >"$tmp/log" || fail "Steam copy not found: $(cat "$tmp/log")"
grep -q '^store    steam$' "$tmp/log" || fail "Steam: $(cat "$tmp/log")"
grep -q '^game     .*lib.steamapps.common.The Witcher 3$' "$tmp/log" || fail "Steam: $(cat "$tmp/log")"

# GOG: Steam's folder on a drive that is gone, the first GOG key on one too
reg add 'HKCU\Software\Valve\Steam' /v SteamPath /t REG_SZ /d 'Q:/Steam' /f
mkgame "$tmp/gog"
reg add 'HKLM\SOFTWARE\WOW6432Node\GOG.com\Games\1111' /v path /t REG_SZ /d 'Q:\GOG Games\The Witcher 3' /f
reg add 'HKLM\SOFTWARE\WOW6432Node\GOG.com\Games\2222' /v path /t REG_SZ /d "$(win "$tmp/gog")" /f
cli find >"$tmp/log" || fail "GOG copy not found: $(cat "$tmp/log")"
grep -qxF "game     $(win "$tmp/gog")" "$tmp/log" || fail "GOG: $(cat "$tmp/log")"
grep -q '^store    other$' "$tmp/log" || fail "GOG: $(cat "$tmp/log")"

# Epic: a broken manifest and one on a drive that is gone first
reg delete 'HKLM\SOFTWARE\WOW6432Node\GOG.com\Games\2222' /f
mkgame "$tmp/epic"
man=$WINEPREFIX/drive_c/ProgramData/Epic/EpicGamesLauncher/Data/Manifests
mkdir -p "$man"
printf '{ broken' >"$man/A.item"
printf '{"InstallLocation": "Q:\\\\Epic Games\\\\TheWitcher3"}' >"$man/B.item"
epic=$(win "$tmp/epic")
printf '{"DisplayName": "The Witcher 3", "InstallLocation": "%s"}' "${epic//\\/\\\\}" >"$man/C.item"
cli find >"$tmp/log" || fail "Epic copy not found: $(cat "$tmp/log")"
grep -qF "game     $epic" "$tmp/log" || fail "Epic: $(cat "$tmp/log")"
rm "$man/C.item"
if cli find >"$tmp/log"; then fail "found a game where there is none: $(cat "$tmp/log")"; fi

# install and uninstall through the wide-character file calls: release and game in folders with non-ASCII names
repo="$tmp/wydanie ąę" game="$tmp/Wiedźmin 3"
mkdir -p "$repo/vendor" "$repo/out/config" "$repo/out/scripts"
mkgame "$game"
echo "the player's own dinput8" >"$game/bin/x64_dx12/dinput8.dll"
python3 -I - "$repo/vendor/loader-1.0.zip" <<'EOF'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("dinput8.dll", "fake loader")
EOF
printf 'loader 1.0 %s dinput8.dll bin/x64_dx12/dinput8.dll https://example.invalid/l.zip\n' \
    "$(sha256sum "$repo/vendor/loader-1.0.zip" | cut -d' ' -f1)" >"$repo/pins.txt"
echo asi >"$repo/out/witcher3-coop.asi"
echo xml >"$repo/out/config/w3coop.xml"
printf '"W3C-BUILD 1.2.3"\n' >"$repo/out/scripts/a.ws"
snapshot() { (cd "$game" && find . -printf '%y %p\n' | sort && find . -type f -print0 | sort -z | xargs -0 sha256sum); }
before=$(snapshot)
args=(--app "$(win "$repo")" --pins "$(win "$repo/pins.txt")" --game "$(win "$game")")
cli "${args[@]}" install >"$tmp/log" || fail "install failed: $(cat "$tmp/log")"
[[ $(cat "$game/bin/x64_dx12/dinput8.dll") == "fake loader" && -f $game/mods/modWitcher3Coop/content/scripts/a.ws ]] ||
    fail "install: $(cat "$tmp/log")"
cli "${args[@]}" status >"$tmp/log"
grep -qx 'mod      1.2.3' "$tmp/log" || fail "status: $(cat "$tmp/log")"
grep -q '^runtime  [0-9]' "$tmp/log" || fail "status: no runtime version from System32: $(cat "$tmp/log")"
cli "${args[@]}" uninstall >"$tmp/log" || fail "uninstall failed: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "uninstall did not restore the game dir"

# the report goes to Documents\The Witcher 3; crash info from AppData (a dump time in 100 ns steps: as stat %y shows it)
user=$WINEPREFIX/drive_c/users/$(id -un)
mkdir -p "$user/AppData/Local/REDEngine/ReportQueue/Witcher3_20261217_101500123" "$user/AppData/Roaming/The Witcher 3"
dump=$user/AppData/Local/REDEngine/ReportQueue/Witcher3_20261217_101500123/Witcher3.dmp
printf 'dump' >"$dump" && touch -d '2026-12-17 11:15:00.123456700' "$dump"
printf '{"Data": {"postMortem": {"crashVisitId": "visit-4242", "timeCrash": "2026-12-17T10:15:00Z", "isOom": true}}}' \
    >"$user/AppData/Roaming/The Witcher 3/CrashInfo.json"
cli "${args[@]}" report >"$tmp/log" || fail "report failed: $(cat "$tmp/log")"
report=$(ls "$user"/Documents/The\ Witcher\ 3/witcher3-coop-report-*.txt 2>/dev/null) || fail "no report in Documents: $(cat "$tmp/log")"
for want in "Witcher3_20261217_101500123 $(stat -c '%s bytes, %y' "$dump")" '"timeCrash": "2026-12-17T10:15:00Z"' '"isOom": true'; do
    grep -qxF "$want" <(tr -d '\r' <"$report") || fail "missing '$want' in $report"
done
! grep -q visit-4242 "$report" || fail "crashVisitId in $report"

# Linux: the native launcher's install writes the dinput8 override into a real prefix's user.reg, and Wine reads it
sl=$tmp/steam-linux
mkgame "$sl/steamapps/common/The Witcher 3"
mkdir -p "$sl/steamapps/compatdata/292030"
ln -s "$WINEPREFIX" "$sl/steamapps/compatdata/292030/pfx"
touch "$sl/steamapps/appmanifest_292030.acf"
printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' "$sl" >"$sl/steamapps/libraryfolders.vdf"
wineserver -w
STEAM_ROOT=$sl out/launcher-cli --app "$repo" --pins "$repo/pins.txt" install >"$tmp/log" ||
    fail "Linux install into a Wine prefix failed: $(cat "$tmp/log")"
wine reg query 'HKCU\Software\Wine\DllOverrides' /v dinput8 2>/dev/null | grep -q 'native,builtin' ||
    fail "Wine does not read the dinput8 override the launcher wrote"
# the session password through the Windows build: stdin in, session= out, then --forget
pg=$tmp/pwgame
mkgame "$pg"
printf 'relay=example.org\n' >"$pg/bin/x64_dx12/witcher3-coop.ini"
printf 'correct-horse-battery-staple-x\n' | cli --game "$(win "$pg")" password >"$tmp/log" || fail "password failed: $(cat "$tmp/log")"
[[ $(tr -d '\r' <"$pg/bin/x64_dx12/witcher3-coop.ini" | tr '\n' ' ') == 'session=90332a94e2ce2696 relay=example.org ' ]] ||
    fail "password: ini is $(cat "$pg/bin/x64_dx12/witcher3-coop.ini")"
cli --game "$(win "$pg")" password --forget >/dev/null || fail "password --forget failed"
[[ $(cat "$pg/bin/x64_dx12/witcher3-coop.ini") == relay=example.org ]] || fail "--forget: ini is $(cat "$pg/bin/x64_dx12/witcher3-coop.ini")"
echo "launcher-wine ok"
