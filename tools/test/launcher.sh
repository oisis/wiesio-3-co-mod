#!/usr/bin/env bash
# Level 1: the launcher's install and uninstall (out/launcher-cli, the core both windows use) against a fake release
# (fake pins, archives and out/) and a fake game dir that already has a dinput8.dll of its own; then a Steam copy on
# Linux with its Proton prefix (runtime, mods.settings, the dinput8 override, a running game or Wine).
set -euo pipefail
cd "$(dirname "$0")/../.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export W3C_PROC=$tmp/proc  # the launcher's process list: a game running on this machine is not the test's
mkdir "$W3C_PROC"
repo=$tmp/repo game=$tmp/game docs=$tmp/docs
mkdir -p "$repo/tools" "$repo/vendor" "$repo/out/scripts/sub" "$game/bin/x64_dx12" "$game/mods/modOther" "$docs"
# the loader deflated, the bridge stored: both ways a zip member can be
python3 -I - "$repo/vendor" <<'EOF'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1] + "/loader-1.0.zip", "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("dinput8.dll", "fake loader " * 100)
    z.writestr("readme.txt", "not ours")
with zipfile.ZipFile(sys.argv[1] + "/bridge-2.0.zip", "w") as z:
    z.writestr("bin/x64_dx12/Bridge.asi", "fake bridge")
EOF
pins() {  # $1: sha256 of the loader archive
    printf '# fake pins\nloader 1.0 %s dinput8.dll bin/x64_dx12/dinput8.dll https://example.invalid/loader.zip\n\n' "$1"
    printf '# get it by hand from https://example.invalid/bridge (a login)\nbridge 2.0 %s bin/x64_dx12/Bridge.asi bin/x64_dx12/Bridge.asi -\n' \
        "$(sha256sum "$repo/vendor/bridge-2.0.zip" | cut -d' ' -f1)"
}
pins "$(sha256sum "$repo/vendor/loader-1.0.zip" | cut -d' ' -f1)" >"$repo/tools/third_party.txt"
echo asi >"$repo/out/witcher3-coop.asi"
mkdir -p "$repo/out/config"
echo xml >"$repo/out/config/w3coop.xml"
printf 'LogChannel('"'"'W3C'"'"', "W3C-BUILD 9.8.7");\n' >"$repo/out/scripts/a.ws"
echo b >"$repo/out/scripts/sub/b.ws"
echo exe >"$game/bin/x64_dx12/witcher3.exe"
echo "the player's own dinput8" >"$game/bin/x64_dx12/dinput8.dll"
echo other >"$game/mods/modOther/x.ws"

snapshot() { (cd "$game" && find . -printf '%y %p\n' | sort && find . -type f -print0 | sort -z | xargs -0 sha256sum); }
cli() { out/launcher-cli --app "$repo" --pins "$repo/tools/third_party.txt" --docs "$docs" --game "$game" "$@"; }
fail() { echo "FAIL launcher: $*"; exit 1; }

before=$(snapshot)
cli status >"$tmp/log" || fail "status failed: $(cat "$tmp/log")"
grep -qx 'mod      none' "$tmp/log" || fail "status before install: $(cat "$tmp/log")"
grep -qx 'wnb      2.0 ready' "$tmp/log" || fail "status: bridge archive not ready: $(cat "$tmp/log")"
grep -qx 'page     https://example.invalid/bridge' "$tmp/log" || fail "status: no bridge page: $(cat "$tmp/log")"
cli --dry-run install >"$tmp/log" || fail "dry run failed: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "--dry-run changed the game dir"
grep -q '^\[dry-run\] backup bin/x64_dx12/dinput8.dll' "$tmp/log" || fail "dry run does not show the backup"

cli install >"$tmp/log" || fail "install failed: $(cat "$tmp/log")"
[[ $(cat "$game/bin/x64_dx12/dinput8.dll") == "$(printf 'fake loader %.0s' {1..100})" ]] || fail "loader not installed"
[[ $(cat "$game/bin/x64_dx12/dinput8.dll.w3c-backup") == "the player's own dinput8" ]] || fail "no backup of the old dinput8.dll"
[[ $(cat "$game/bin/x64_dx12/Bridge.asi") == "fake bridge" ]] || fail "bridge not installed"
[[ -f $game/bin/x64_dx12/witcher3-coop.asi && -f $game/mods/modWitcher3Coop/content/scripts/sub/b.ws ]] || fail "plugin or scripts missing"
[[ $(cat "$game/bin/config/r4game/user_config_matrix/pc/w3coop.xml") == xml ]] || fail "options page missing"
grep -qxF 'mods/modWitcher3Coop/' "$game/witcher3-coop.install" || fail "created dir not in the manifest"
! find "$game" -name '*.w3c-tmp' | grep -q . || fail "temporary file left"
cli status | grep -qx 'mod      9.8.7' || fail "status does not show the installed version"

installed=$(snapshot)
cli install >"$tmp/log" || fail "re-install failed: $(cat "$tmp/log")"
[[ $(snapshot) == "$installed" ]] || fail "a re-install changed the result (backed up our own files?)"
cli --dry-run install >"$tmp/log" || fail "dry run after install failed"
[[ $(snapshot) == "$installed" ]] || fail "--dry-run after install changed the game dir"

cli uninstall >"$tmp/log" || fail "uninstall failed: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "uninstall did not restore the game dir: $(diff <(echo "$before") <(snapshot))"


dll=$game/bin/x64_dx12/dinput8.dll
# a manifest line outside the game dir: uninstall refuses and touches nothing
echo keep >"$tmp/outside"
printf '../outside\n' >"$game/witcher3-coop.install"
if cli uninstall >"$tmp/log" 2>&1; then fail "a manifest line with .. did not abort"; fi
[[ -f $tmp/outside ]] || fail "uninstall removed a file outside the game dir"
for bad in '/etc/passwd' 'C:/x' 'a\b' 'a/./b' $'ok\t../x' './' $'ok\t\tnot-a-sha'; do
    printf '%s\n' "$bad" >"$game/witcher3-coop.install"
    if cli uninstall >"$tmp/log" 2>&1; then fail "a manifest line '$bad' did not abort"; fi
done
rm "$game/witcher3-coop.install"
# a backup that is not ours: install refuses before changing anything
echo "someone else's" >"$dll.w3c-backup"
foreign=$(snapshot)
if cli install >"$tmp/log" 2>&1; then fail "a foreign .w3c-backup did not abort"; fi
[[ $(snapshot) == "$foreign" ]] || fail "a foreign .w3c-backup changed the game dir"
rm "$dll.w3c-backup"
# a file named like our temporary copy is not ours either
echo "someone else's" >"$dll.w3c-tmp"
if cli install >"$tmp/log" 2>&1; then fail "a foreign .w3c-tmp did not abort"; fi
[[ $(cat "$dll.w3c-tmp") == "someone else's" ]] || fail "a foreign .w3c-tmp was overwritten"
rm "$dll.w3c-tmp"
# an interrupted install (manifest and backup written, our file not yet copied): uninstall restores the old file
mv "$dll" "$dll.w3c-backup"
printf 'bin/x64_dx12/dinput8.dll\tbin/x64_dx12/dinput8.dll.w3c-backup\n' >"$game/witcher3-coop.install"
cli uninstall >"$tmp/log" || fail "uninstall after an interrupted install failed: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "uninstall after an interrupted install did not restore the game dir"
# a dangling symlink is still the player's file: backed up and restored
mv "$dll" "$tmp/dinput8.dll"
ln -s nowhere.dll "$dll"
cli install >"$tmp/log" || fail "install over a dangling link failed: $(cat "$tmp/log")"
[[ $(cat "$dll") == "$(printf 'fake loader %.0s' {1..100})" && -L $dll.w3c-backup ]] || fail "the dangling link was not backed up"
cli uninstall >"$tmp/log" || fail "uninstall failed: $(cat "$tmp/log")"
[[ -L $dll && $(readlink "$dll") == nowhere.dll ]] || fail "the dangling link was not restored"
rm "$dll" && mv "$tmp/dinput8.dll" "$dll"
[[ $(snapshot) == "$before" ]] || fail "the game dir differs after the link cases"
# files another mod replaced after our install are never deleted or overwritten
asi=$game/bin/x64_dx12/witcher3-coop.asi
cli install >/dev/null || fail "install failed"
echo reshade >"$dll" && echo "player's asi" >"$asi"
changed=$(snapshot)
if cli install >"$tmp/log" 2>&1; then fail "install over a changed dinput8.dll did not abort"; fi
[[ $(snapshot) == "$changed" ]] || fail "a refused install changed the game dir"
grep -q 'dinput8.dll changed since install' "$tmp/log" || fail "no 'changed since install' line: $(cat "$tmp/log")"
[[ $(cat "$dll") == reshade && $(cat "$dll.w3c-backup") == "the player's own dinput8" ]] || fail "install overwrote a changed file or its backup"
[[ $(cat "$asi") == "player's asi" ]] || fail "install removed a changed file of ours"
if cli uninstall >"$tmp/log" 2>&1; then fail "uninstall over a changed dinput8.dll reported success"; fi
[[ $(snapshot) == "$changed" ]] || fail "a refused uninstall changed the game dir"
[[ $(cat "$dll") == reshade && $(cat "$dll.w3c-backup") == "the player's own dinput8" ]] || fail "uninstall touched a changed file"
rm "$dll" "$asi"  # the player moves the other mod away: the next uninstall finishes
cli uninstall >"$tmp/log" || fail "uninstall after the changed file was moved failed: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "the game dir differs after the changed-file cases"
[[ $changed != "$before" ]] || fail "the changed-file case changed nothing"
# a manifest without the sha256 column (older launchers): uninstall removes our files as before
cli install >/dev/null || fail "install failed"
sed -i 's/\t\{1,2\}[0-9a-f]\{64\}$//' "$game/witcher3-coop.install"
! grep -q '[0-9a-f]\{64\}' "$game/witcher3-coop.install" || fail "sha256 column still in the manifest"
cli uninstall >"$tmp/log" || fail "uninstall of an old manifest failed: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "uninstall of an old manifest did not restore the game dir"
# the game switched the mod off: install says so
printf '[modWitcher3Coop]\r\nEnabled=0\r\n' >"$docs/mods.settings"
cli install >"$tmp/log" || fail "install failed: $(cat "$tmp/log")"
grep -q 'warning: the game has disabled the mod' "$tmp/log" || fail "no mods.settings warning: $(cat "$tmp/log")"
cli status | grep -qx 'disabled yes' || fail "status does not show the disabled mod"
cli uninstall >/dev/null && rm "$docs/mods.settings"

pins 0000000000000000000000000000000000000000000000000000000000000000 >"$repo/tools/third_party.txt"
if cli install >"$tmp/log" 2>&1; then fail "a wrong sha256 did not abort"; fi
grep -q 'sha256 mismatch' "$tmp/log" || fail "no sha256 message: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "a wrong sha256 changed the game dir"

pins "$(sha256sum "$repo/vendor/loader-1.0.zip" | cut -d' ' -f1)" >"$repo/tools/third_party.txt"
mkdir "$tmp/downloads"
cp "$repo/vendor/bridge-2.0.zip" "$tmp/downloads/Witcher Native Bridge-13743-2-0.zip"
mv "$repo/vendor/bridge-2.0.zip" "$tmp/bridge.zip"
cli status | grep -qx 'wnb      2.0 missing' || fail "status does not show the missing bridge"
if cli install >"$tmp/log" 2>&1; then fail "a missing hand-downloaded archive did not abort"; fi
grep -q 'get it by hand' "$tmp/log" || fail "no hint for the missing archive: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "a missing archive changed the game dir"

# the bridge from Downloads: found by name and sha256, copied under the pinned name; another version is told apart
echo "another version" >"$tmp/downloads/WitcherNativeBridge-old.zip"
cli wnb-search "$tmp/downloads" >"$tmp/log" || fail "wnb-search missed the bridge: $(cat "$tmp/log")"
grep -qx "$tmp/downloads/Witcher Native Bridge-13743-2-0.zip" "$tmp/log" || fail "wnb-search: $(cat "$tmp/log")"
mv "$tmp/downloads/Witcher Native Bridge-13743-2-0.zip" "$tmp/bridge-copy.zip"
if cli wnb-search "$tmp/downloads" >"$tmp/log"; then fail "wnb-search took another version"; fi
grep -qx 'another version' "$tmp/log" || fail "wnb-search does not name another version: $(cat "$tmp/log")"
if cli wnb-import "$tmp/downloads/WitcherNativeBridge-old.zip" >"$tmp/log" 2>&1; then fail "wnb-import took another version"; fi
[[ ! -e $repo/vendor/bridge-2.0.zip ]] || fail "wnb-import copied another version"
cli wnb-import "$tmp/bridge-copy.zip" >"$tmp/log" || fail "wnb-import failed: $(cat "$tmp/log")"
cmp -s "$tmp/bridge.zip" "$repo/vendor/bridge-2.0.zip" || fail "wnb-import did not copy the bridge"
cli status | grep -qx 'wnb      2.0 ready' || fail "status after wnb-import"

# Linux: the game found through Steam (STEAM_ROOT), the VC++ runtime and mods.settings in its Proton prefix
st=$tmp/steam sgame="$tmp/steam/steamapps/common/The Witcher 3" pfx=$tmp/steam/steamapps/compatdata/292030/pfx
mkdir -p "$sgame/bin/x64_dx12" "$pfx/drive_c/windows/system32" "$pfx/drive_c/users/steamuser/Documents/The Witcher 3"
printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' "$st" >"$st/steamapps/libraryfolders.vdf"
touch "$st/steamapps/appmanifest_292030.acf"
echo exe >"$sgame/bin/x64_dx12/witcher3.exe"
steam_cli() { STEAM_ROOT=$st out/launcher-cli --app "$repo" --pins "$repo/tools/third_party.txt" "$@"; }
msvcp() {  # $1: minor version of a fake msvcp140.dll 14.x
    python3 -I -c 'import struct, sys; sys.stdout.buffer.write(bytes(16) + struct.pack("<IIII", 0xFEEF04BD, 0x10000, 14 << 16 | int(sys.argv[1]), 0))' "$1" \
        >"$pfx/drive_c/windows/system32/msvcp140.dll"
}
steam_cli find | grep -qxF "game     $sgame" || fail "find through STEAM_ROOT: $(steam_cli find)"
# no STEAM_ROOT: an old native Steam whose libraries lack the game does not hide the Flatpak Steam that has it
fh=$tmp/fhome fl=$tmp/fhome/.var/app/com.valvesoftware.Steam/.local/share/Steam
mkdir -p "$fh/.local/share/Steam/steamapps" "$fl/steamapps/common/The Witcher 3/bin/x64_dx12"
printf '"libraryfolders"\n{\n}\n' >"$fh/.local/share/Steam/steamapps/libraryfolders.vdf"
printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' "$fl" >"$fl/steamapps/libraryfolders.vdf"
touch "$fl/steamapps/appmanifest_292030.acf"
echo exe >"$fl/steamapps/common/The Witcher 3/bin/x64_dx12/witcher3.exe"
HOME=$fh STEAM_ROOT='' out/launcher-cli --app "$repo" find >"$tmp/log" 2>&1 || fail "Flatpak Steam not found: $(cat "$tmp/log")"
grep -qxF "game     $fl/steamapps/common/The Witcher 3" "$tmp/log" || fail "Flatpak Steam game: $(cat "$tmp/log")"
grep -qx 'store    steam' "$tmp/log" || fail "Flatpak Steam store: $(cat "$tmp/log")"
if steam_cli install >"$tmp/log" 2>&1; then fail "install without a VC++ runtime in the prefix did not abort"; fi
grep -q 'protontricks 292030 -q vcrun2022' "$tmp/log" || fail "no protontricks hint: $(cat "$tmp/log")"
msvcp 38
if steam_cli install >"$tmp/log" 2>&1; then fail "install with msvcp140 14.38 did not abort"; fi
msvcp 42
steam_cli status | grep -qx 'runtime  14.42 ok' || fail "status: runtime in the prefix: $(steam_cli status)"
printf '[modWitcher3Coop]\nEnabled=false\n' >"$pfx/drive_c/users/steamuser/Documents/The Witcher 3/mods.settings"
steam_cli status | grep -qx 'override no prefix' || fail "status: override without user.reg: $(steam_cli status)"
printf 'WINE REGISTRY Version 2\n' >"$pfx/user.reg"
# a running game (Proton: argv[0] is the Windows path), then Wine still running in the prefix: install refuses
mkdir "$W3C_PROC/4242"
printf 'S:\\steamapps\\common\\The Witcher 3\\bin\\x64_dx12\\witcher3.exe\0-debugscripts\0' >"$W3C_PROC/4242/cmdline"
if steam_cli install >"$tmp/log" 2>&1; then fail "install while the game runs did not abort"; fi
grep -q 'the game is running' "$tmp/log" || fail "no message for the running game: $(cat "$tmp/log")"
printf 'wine64-preloader\0' >"$W3C_PROC/4242/cmdline"
printf 'wineserver\n' >"$W3C_PROC/4242/comm"
printf 'HOME=/x\0WINEPREFIX=%s/\0' "$pfx" >"$W3C_PROC/4242/environ"
if steam_cli install >"$tmp/log" 2>&1; then fail "install while Wine runs in the prefix did not abort"; fi
grep -q 'Wine still runs in' "$tmp/log" || fail "no message for Wine in the prefix: $(cat "$tmp/log")"
printf 'WINEPREFIX=/sandbox/.local/share/Steam/steamapps/compatdata/292030/pfx/\0' >"$W3C_PROC/4242/environ"  # Flatpak
if steam_cli install >"$tmp/log" 2>&1; then fail "install while Wine runs in the game's sandboxed prefix did not abort"; fi
rm -r "${W3C_PROC:?}/4242"
steam_cli status | grep -qx 'override not set' || fail "status: override: $(steam_cli status)"
steam_cli install >"$tmp/log" || fail "install into the Steam copy failed: $(cat "$tmp/log")"
grep -q 'warning: the game has disabled the mod' "$tmp/log" || fail "mods.settings in the prefix not read: $(cat "$tmp/log")"
grep -qxF '"dinput8"="native,builtin"' "$pfx/user.reg" || fail "install did not set the dinput8 override"
steam_cli status | grep -qx 'override set' || fail "status: override after install: $(steam_cli status)"
steam_cli uninstall >/dev/null || fail "uninstall of the Steam copy failed"
grep -qxF '"dinput8"="native,builtin"' "$pfx/user.reg" || fail "uninstall removed the dinput8 override"

# the session password: one line on stdin becomes session=<16 hex> first in the ini, the other lines stay
pg=$tmp/pwgame ini=$tmp/pwgame/bin/x64_dx12/witcher3-coop.ini
mkdir -p "$pg/bin/x64_dx12"
printf '# mine\nrelay=example.org\nsession = 1111111111111111\nport=40101\n' >"$ini"
pw_cli() { out/launcher-cli --game "$pg" "$@"; }
session_lines() { grep -c '^session' "$ini" || true; }
printf 'correct-horse-battery-staple-x\n' | pw_cli --dry-run password >"$tmp/log" || fail "password --dry-run: $(cat "$tmp/log")"
grep -qx 'session = 1111111111111111' "$ini" || fail "password --dry-run changed the ini"
printf 'correct-horse-battery-staple-x\n' | pw_cli password >"$tmp/log" || fail "password failed: $(cat "$tmp/log")"
[[ $(session_lines) == 1 && $(sed -n 1p "$ini") == session=90332a94e2ce2696 ]] || fail "password: session line not first and alone, or not the vector"
[[ $(sed -n '2,$p' "$ini") == $'# mine\nrelay=example.org\nport=40101' ]] || fail "password: other lines not kept"
first=$(sed -n 1p "$ini")
printf '  correct-horse-battery-staple-x\r\n' | pw_cli password >/dev/null || fail "password again failed"
[[ $(sed -n 1p "$ini") == "$first" && $(session_lines) == 1 ]] || fail "the same password gave another line"
kept=$(cat "$ini")
if printf '   \n' | pw_cli password >"$tmp/log" 2>&1; then fail "an empty password was accepted"; else rc=$?; fi
[[ $rc == 11 ]] || fail "empty password: exit code $rc"
grep -qx 'password empty' "$tmp/log" || fail "empty password message: $(cat "$tmp/log")"
printf 'abcde\n' | pw_cli --dry-run password >/dev/null || fail "a 5-character password was refused"
if printf '%0200d\n' 0 | pw_cli password >"$tmp/log" 2>&1; then fail "a long password was accepted"; else rc=$?; fi
[[ $rc == 12 ]] || fail "long password: exit code $rc"
if printf '%0600d\n' 0 | pw_cli password >"$tmp/log" 2>&1; then fail "a line longer than the buffer was accepted"; else rc=$?; fi
[[ $rc == 12 && $(cat "$ini") == "$kept" ]] || fail "long line: exit code $rc or the ini changed"
pw_cli password --random >"$tmp/log" || fail "password --random failed: $(cat "$tmp/log")"
grep -qE '^([a-z]{3,6}-){5}[a-z]{3,6}$' "$tmp/log" || fail "--random printed no password: $(cat "$tmp/log")"
[[ $(sed -n 1p "$ini") =~ ^session=[0-9a-f]{16}$ && $(sed -n 1p "$ini") != "$first" && $(session_lines) == 1 ]] ||
    fail "--random did not change the session line"
if pw_cli password --random --forget >/dev/null 2>&1; then fail "--random with --forget was accepted"; else rc=$?; fi
[[ $rc == 2 ]] || fail "--random with --forget: exit code $rc"
if pw_cli password my-password-here >/dev/null 2>&1 </dev/null; then fail "a password argument was accepted"; else rc=$?; fi
[[ $rc == 2 ]] || fail "password argument: exit code $rc"
if pw_cli status --forget >/dev/null 2>&1; then fail "--forget was accepted for status"; else rc=$?; fi
[[ $rc == 2 ]] || fail "--forget for status: exit code $rc"
pw_cli password --forget >/dev/null || fail "password --forget failed"
[[ $(session_lines) == 0 && $(cat "$ini") == $'# mine\nrelay=example.org\nport=40101' ]] || fail "--forget: $(cat "$ini")"
pw_cli password --forget >/dev/null || fail "a second --forget failed"

# the update check: the relay of the game's ini answers a JOIN with its own version (out/relay, loopback)
port=$((41000 + RANDOM % 2000)) rg=$tmp/relaygame
mkdir -p "$rg/bin/x64_dx12"
printf 'relay=127.0.0.1\nport=%s\n' "$port" >"$rg/bin/x64_dx12/witcher3-coop.ini"
relay_cli() { out/launcher-cli --game "$rg" relay | sed -n 1p; }
out/relay --mod-version 9.8.7 "$port" >/dev/null & rpid=$!
trap 'kill "$rpid" 2>/dev/null || true; rm -rf "$tmp"' EXIT
sleep 0.3
[[ $(relay_cli) == 'relay    9.8.7' ]] || fail "relay version: $(relay_cli)"
kill "$rpid"; wait "$rpid" 2>/dev/null || true
out/relay "$port" >/dev/null & rpid=$! # our version: a CHALLENGE, not a reject
sleep 0.3
[[ $(relay_cli) == "relay    $(cat VERSION)" ]] || fail "relay of our version: $(relay_cli)"
kill "$rpid"; wait "$rpid" 2>/dev/null || true
[[ $(relay_cli) == 'relay    not reachable' ]] || fail "no relay: $(relay_cli)"
echo "launcher ok"
