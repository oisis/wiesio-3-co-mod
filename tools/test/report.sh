#!/usr/bin/env bash
# Level 1: the launch scripts' report (linux.sh here, windows.ps1 in the PowerShell container) against fake game and
# Documents folders: the sections are there, the relay name, IPv4 addresses and the user's home folder are not.
set -euo pipefail
cd "$(dirname "$0")/../.."

tmp=$(mktemp -d)
export W3C_PROC=$tmp/proc  # the launcher's process list: a game running on this machine is not the test's
mkdir -p "$W3C_PROC"
trap 'rm -rf "$tmp"' EXIT
fail() { echo "report test: $*" >&2; exit 1; }

# $1: Documents folder, $2: bin folder
fake_logs() {
    mkdir -p "$1" "$2"
    # a BOM, an older relay line that is part of the newer name (the plugin takes the last), a port of its own: as
    # config.c reads them
    printf '\xef\xbb\xbfrelay=example.org\nrelay=relay.example.org\nport=40100\nsession=0123456789abcdef\n' >"$2/witcher3-coop.ini"
    printf 'config relay=relay.example.org:40100\nrelay relay.example.org -> 203.0.113.7\nrelay 198.51.100.9.nip.io not resolved, still trying\nRelay.Example.org and example.org mentioned\njoin session=0123...\n' >"$2/witcher3-coop.log"
    printf 'Z:\\home\\alice\\x and /run/media/%s/lib "/mnt/%s" /media/%s\n' "$(id -un)" "$(id -un)" "$(id -un)" >"$2/dinput8.log"
    printf '[W3C] W3C-BUILD 0.7.0\n[Other] a line of another mod\nError in /home/alice/x.ws\n' >"$1/scriptslog.txt"
    printf '[modWitcher3Coop]\nEnabled=1\n' >"$1/mods.settings"
}

check() {  # $1: report file
    [[ -f $1 ]] || fail "no report written"
    for want in 'W3C-BUILD 0.7.0' 'Enabled=1' 'relay RELAY -> x.x.x.x' 'relay RELAY not resolved' 'Error in'; do
        grep -qF "$want" "$1" || fail "missing '$want' in $1"
    done
    for leak in example.org Example.org nip.io 203.0.113.7 0123456789abcdef 'another mod'; do
        ! grep -qF "$leak" "$1" || fail "'$leak' is in $1"
    done
}

# linux.sh: a fake Steam root with the game in its own library
lib=$tmp/steam
mkdir -p "$lib/steamapps/common/The Witcher 3/bin/x64_dx12"
printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' "$lib" >"$lib/steamapps/libraryfolders.vdf"
touch "$lib/steamapps/appmanifest_292030.acf"
fake_logs "$lib/steamapps/compatdata/292030/pfx/drive_c/users/steamuser/Documents/The Witcher 3" \
    "$lib/steamapps/common/The Witcher 3/bin/x64_dx12"
(cd "$tmp" && STEAM_ROOT=$lib "$OLDPWD/tools/launch/linux.sh" report >/dev/null)
report=$(ls "$tmp"/witcher3-coop-report-*.txt)
check "$report"
for leak in /home/alice 'home\alice' "/media/$(id -un)" "/mnt/$(id -un)"; do
    ! grep -qF "$leak" "$report" || fail "'$leak' is in $report"
done
# no ini and no logs yet (before setup, after an uninstall): still a report
rm "$lib/steamapps/common/The Witcher 3/bin/x64_dx12/"* "$lib/steamapps/compatdata/292030/pfx/drive_c/users/steamuser/Documents/The Witcher 3/"*
rm "$report"
(cd "$tmp" && STEAM_ROOT=$lib "$OLDPWD/tools/launch/linux.sh" report >/dev/null)
report=$(ls "$tmp"/witcher3-coop-report-*.txt)
grep -q '(none)' "$report" || fail "no report without ini and logs"
echo "PASS report linux.sh"

# windows.ps1: -GameDir; Documents (MyDocuments) is XDG_DOCUMENTS_DIR in the Linux container
win=$tmp/win
mkdir -p "$win/home"
fake_logs "$win/home/The Witcher 3" "$win/game/bin/x64_dx12"
printf 'Error in C:\\Users\\Alice Smith\\x.ws and c:/users/alice/y.ws\n' >>"$win/home/The Witcher 3/scriptslog.txt"
cp tools/launch/windows.ps1 "$win/"
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/w/home -e XDG_DOCUMENTS_DIR=/w/home -v "$win:/w" -w /w mcr.microsoft.com/powershell \
    pwsh -NoProfile -File /w/windows.ps1 report -GameDir /w/game >/dev/null
report=$(ls "$win/home/The Witcher 3"/witcher3-coop-report-*.txt)
check "$report"
for leak in 'Alice Smith' 'users/alice'; do
    ! grep -qF "$leak" "$report" || fail "'$leak' (Windows user) is in $report"
done
# no ini, no logs, no Documents\The Witcher 3 yet (before the game's first start)
rm -r "$win/home/The Witcher 3" "$win/game/bin/x64_dx12/"*
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/w/home -e XDG_DOCUMENTS_DIR=/w/home -v "$win:/w" -w /w mcr.microsoft.com/powershell \
    pwsh -NoProfile -File /w/windows.ps1 report -GameDir /w/game >/dev/null
grep -q '(none)' "$(ls "$win/home/The Witcher 3"/witcher3-coop-report-*.txt)" || fail "windows.ps1: no report without ini and logs"
echo "PASS report windows.ps1"

# The launcher (out/launcher-cli, the core of both windows): a fake Steam root as for linux.sh, Documents in the prefix
lc=$tmp/launcher
game="$lc/steamapps/common/The Witcher 3" docs="$lc/steamapps/compatdata/292030/pfx/drive_c/users/steamuser/Documents/The Witcher 3"
printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' "$lc" >"$lc.vdf"
fake_logs "$docs" "$game/bin/x64_dx12"
mv "$lc.vdf" "$lc/steamapps/libraryfolders.vdf"
touch "$lc/steamapps/appmanifest_292030.acf" "$game/bin/x64_dx12/witcher3.exe"
printf 'Error in C:\\Users\\Alice Smith\\x.ws and c:/users/alice/y.ws\n' >>"$docs/scriptslog.txt"
STEAM_ROOT=$lc out/launcher-cli report >/dev/null
report=$(ls "$docs"/witcher3-coop-report-*.txt)
check "$report"
for leak in 'Alice Smith' 'users/alice' /home/alice 'home\alice' "/media/$(id -un)" "/mnt/$(id -un)"; do
    ! grep -qF "$leak" "$report" || fail "'$leak' (user) is in $report"
done
rm -r "$docs" "$game/bin/x64_dx12/"{witcher3-coop.*,dinput8.log}
STEAM_ROOT=$lc out/launcher-cli report >/dev/null
grep -q '(none)' "$(ls "$docs"/witcher3-coop-report-*.txt)" || fail "launcher: no report without ini and logs"
echo "PASS report launcher"
