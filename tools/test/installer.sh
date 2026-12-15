#!/usr/bin/env bash
# Level 1: tools/install.ps1 in the PowerShell container, against a fake repo (fake pins, archives and out/) and a
# fake game dir that already has a dinput8.dll of its own.
set -euo pipefail
cd "$(dirname "$0")/../.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
repo=$tmp/repo game=$tmp/game
mkdir -p "$repo/tools" "$repo/vendor" "$repo/out/scripts/sub" "$game/bin/x64_dx12" "$game/mods/modOther"
cp tools/install.ps1 "$repo/tools/"
python3 -I - "$repo/vendor" <<'EOF'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1] + "/loader-1.0.zip", "w") as z:
    z.writestr("dinput8.dll", "fake loader")
with zipfile.ZipFile(sys.argv[1] + "/bridge-2.0.zip", "w") as z:
    z.writestr("bin/x64_dx12/Bridge.asi", "fake bridge")
EOF
pins() {  # $1: sha256 of the loader archive
    printf '# fake pins\nloader 1.0 %s dinput8.dll bin/x64_dx12/dinput8.dll https://example.invalid/loader.zip\n\n' "$1"
    printf '# get it by hand\nbridge 2.0 %s bin/x64_dx12/Bridge.asi bin/x64_dx12/Bridge.asi -\n' \
        "$(sha256sum "$repo/vendor/bridge-2.0.zip" | cut -d' ' -f1)"
}
pins "$(sha256sum "$repo/vendor/loader-1.0.zip" | cut -d' ' -f1)" >"$repo/tools/third_party.txt"
echo asi >"$repo/out/witcher3-coop.asi"
mkdir -p "$repo/out/config"
echo xml >"$repo/out/config/w3coop.xml"
echo a >"$repo/out/scripts/a.ws"
echo b >"$repo/out/scripts/sub/b.ws"
echo exe >"$game/bin/x64_dx12/witcher3.exe"
echo "the player's own dinput8" >"$game/bin/x64_dx12/dinput8.dll"
echo other >"$game/mods/modOther/x.ws"

snapshot() { (cd "$game" && find . -printf '%y %p\n' | sort && find . -type f -print0 | sort -z | xargs -0 sha256sum); }
install() {
    docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$tmp:/w" mcr.microsoft.com/powershell \
        pwsh -NoProfile -File /w/repo/tools/install.ps1 -GameDir /w/game "$@"
}
fail() { echo "FAIL installer: $*"; exit 1; }

before=$(snapshot)
install -DryRun >"$tmp/log" || fail "dry run failed: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "-DryRun changed the game dir"
grep -q '^\[dry-run\] backup bin/x64_dx12/dinput8.dll' "$tmp/log" || fail "dry run does not show the backup"

install >"$tmp/log" || fail "install failed: $(cat "$tmp/log")"
[[ $(cat "$game/bin/x64_dx12/dinput8.dll") == "fake loader" ]] || fail "loader not installed"
[[ $(cat "$game/bin/x64_dx12/dinput8.dll.w3c-backup") == "the player's own dinput8" ]] || fail "no backup of the old dinput8.dll"
[[ $(cat "$game/bin/x64_dx12/Bridge.asi") == "fake bridge" ]] || fail "bridge not installed"
[[ -f $game/bin/x64_dx12/witcher3-coop.asi && -f $game/mods/modWitcher3Coop/content/scripts/sub/b.ws ]] || fail "plugin or scripts missing"
[[ $(cat "$game/bin/config/r4game/user_config_matrix/pc/w3coop.xml") == xml ]] || fail "options page missing"
grep -qxF 'mods/modWitcher3Coop/' "$game/witcher3-coop.install" || fail "created dir not in the manifest"
! find "$game" -name '*.w3c-tmp' | grep -q . || fail "temporary file left"

installed=$(snapshot)
install >"$tmp/log" || fail "re-install failed: $(cat "$tmp/log")"
[[ $(snapshot) == "$installed" ]] || fail "a re-install changed the result (backed up our own files?)"
install -DryRun >"$tmp/log" || fail "dry run after install failed"
[[ $(snapshot) == "$installed" ]] || fail "-DryRun after install changed the game dir"

install -Uninstall >"$tmp/log" || fail "uninstall failed: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "uninstall did not restore the game dir: $(diff <(echo "$before") <(snapshot))"

dll=$game/bin/x64_dx12/dinput8.dll
# a manifest line outside the game dir: uninstall refuses and touches nothing
echo keep >"$tmp/outside"
printf '../outside\n' >"$game/witcher3-coop.install"
if install -Uninstall >"$tmp/log" 2>&1; then fail "a manifest line with .. did not abort"; fi
[[ -f $tmp/outside ]] || fail "uninstall removed a file outside the game dir"
rm "$game/witcher3-coop.install"
# a backup that is not ours: install refuses before changing anything
echo "someone else's" >"$dll.w3c-backup"
foreign=$(snapshot)
if install >"$tmp/log" 2>&1; then fail "a foreign .w3c-backup did not abort"; fi
[[ $(snapshot) == "$foreign" ]] || fail "a foreign .w3c-backup changed the game dir"
rm "$dll.w3c-backup"
# a file named like our temporary copy is not ours either
echo "someone else's" >"$dll.w3c-tmp"
if install >"$tmp/log" 2>&1; then fail "a foreign .w3c-tmp did not abort"; fi
[[ $(cat "$dll.w3c-tmp") == "someone else's" ]] || fail "a foreign .w3c-tmp was overwritten"
rm "$dll.w3c-tmp"
# a manifest line naming the game dir itself
printf './\n' >"$game/witcher3-coop.install"
if install -Uninstall >"$tmp/log" 2>&1; then fail "a manifest line of ./ did not abort"; fi
rm "$game/witcher3-coop.install"
# an interrupted install (manifest and backup written, our file not yet copied): uninstall restores the old file
mv "$dll" "$dll.w3c-backup"
printf 'bin/x64_dx12/dinput8.dll\tbin/x64_dx12/dinput8.dll.w3c-backup\n' >"$game/witcher3-coop.install"
install -Uninstall >"$tmp/log" || fail "uninstall after an interrupted install failed: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "uninstall after an interrupted install did not restore the game dir"
# a dangling symlink is still the player's file: backed up and restored
mv "$dll" "$tmp/dinput8.dll"
ln -s nowhere.dll "$dll"
install >"$tmp/log" || fail "install over a dangling link failed: $(cat "$tmp/log")"
[[ $(cat "$dll") == "fake loader" && -L $dll.w3c-backup ]] || fail "the dangling link was not backed up"
install -Uninstall >"$tmp/log" || fail "uninstall failed: $(cat "$tmp/log")"
[[ -L $dll && $(readlink "$dll") == nowhere.dll ]] || fail "the dangling link was not restored"
rm "$dll" && mv "$tmp/dinput8.dll" "$dll"
[[ $(snapshot) == "$before" ]] || fail "the game dir differs after the link cases"

pins 0000000000000000000000000000000000000000000000000000000000000000 >"$repo/tools/third_party.txt"
if install >"$tmp/log" 2>&1; then fail "a wrong sha256 did not abort"; fi
grep -q 'sha256 mismatch' "$tmp/log" || fail "no sha256 message: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "a wrong sha256 changed the game dir"

pins "$(sha256sum "$repo/vendor/loader-1.0.zip" | cut -d' ' -f1)" >"$repo/tools/third_party.txt"
rm "$repo/vendor/bridge-2.0.zip"
if install >"$tmp/log" 2>&1; then fail "a missing hand-downloaded archive did not abort"; fi
grep -q 'get it by hand' "$tmp/log" || fail "no hint for the missing archive: $(cat "$tmp/log")"
[[ $(snapshot) == "$before" ]] || fail "a missing archive changed the game dir"
echo "installer ok"
