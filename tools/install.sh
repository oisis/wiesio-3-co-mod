#!/usr/bin/env bash
# Install witcher3-coop into the game dir (Linux / Steam Deck): ASI loader, WitcherNativeBridge, our plugin, our scripts.
#
#   install.sh [--dry-run] [--uninstall]
#
# Env: GAME_DIR overrides the game dir from `tools/launch/linux.sh paths` (used for tests against a fake dir).
#      PREFIX is the Proton prefix for the VC++ runtime check; with GAME_DIR set and no PREFIX the check is skipped.
# Pins (version, sha256, url): tools/third_party.txt. Archives live in vendor/ (gitignored).
#
# Manifest $GAME_DIR/witcher3-coop.install, one line per thing we put there, paths relative to the game dir:
#   <dir>/                  directory we created (trailing slash), listed parent first
#   <file>                  file we added
#   <file><TAB><backup>     file that replaced an existing one; the old file is kept as <backup>
# Uninstall works from the manifest only.
# Dry-run after an existing install shows the uninstall, then predicts against the current state.
set -euo pipefail
cd "$(dirname "$0")/.."

DRY=0 UNINSTALL=0
for arg in "$@"; do
    case $arg in
        --dry-run) DRY=1 ;;
        --uninstall) UNINSTALL=1 ;;
        *) echo "usage: $0 [--dry-run] [--uninstall]" >&2; exit 2 ;;
    esac
done

die() { echo "error: $*" >&2; exit 1; }
log() { if ((DRY)); then echo "[dry-run] $*"; else echo "$*"; fi; }
# run a state-changing command (logged by the caller)
do_() { [[ $DRY == 1 ]] || "$@"; }

if [[ -z ${GAME_DIR:-} ]]; then
    paths=$(tools/launch/linux.sh paths)
    GAME_DIR=$(sed -n 's/^game  *//p' <<<"$paths")
    PREFIX=${PREFIX:-$(sed -n 's/^prefix  *//p' <<<"$paths")}
fi
[[ -f $GAME_DIR/bin/x64_dx12/witcher3.exe ]] || die "no bin/x64_dx12/witcher3.exe in '$GAME_DIR'"
MANIFEST=$GAME_DIR/witcher3-coop.install

uninstall() {
    if [[ ! -f $MANIFEST ]]; then echo "nothing installed (no $MANIFEST)"; return; fi
    local lines=() line rel backup field i
    mapfile -t lines <"$MANIFEST"
    for line in "${lines[@]}"; do
        IFS=$'\t' read -r rel backup <<<"$line"
        [[ -n $rel ]] || die "bad manifest line: $line"
        for field in "$rel" "$backup"; do
            [[ -z $field || ( $field != /* && /$field/ != */../* && /$field/ != */./* ) ]] || die "bad manifest line: $line"
        done
    done
    for line in "${lines[@]}"; do
        [[ $line == */ ]] && continue
        IFS=$'\t' read -r rel backup <<<"$line"
        if [[ -z $backup ]]; then
            log "remove $rel"
            do_ rm -f "$GAME_DIR/$rel"
        elif [[ -e $GAME_DIR/$backup || -L $GAME_DIR/$backup ]]; then
            # mv -f replaces our file in one step, so an interrupted uninstall can simply run again
            log "restore $backup -> $rel"
            do_ mv -f "$GAME_DIR/$backup" "$GAME_DIR/$rel"
        else
            echo "  backup $backup missing, kept $rel"
        fi
    done
    for ((i = ${#lines[@]} - 1; i >= 0; i--)); do  # created dirs, deepest first
        [[ ${lines[i]} == */ ]] || continue
        log "rmdir ${lines[i]}"
        do_ rmdir "$GAME_DIR/${lines[i]}" 2>/dev/null || echo "  kept ${lines[i]} (not empty)"
    done
    log "remove manifest"
    do_ rm -f "$MANIFEST"
}

if ((UNINSTALL)); then uninstall; exit 0; fi

# ---- plan and verify everything before touching the game dir
for tool in unzip sha256sum python3; do
    command -v "$tool" >/dev/null || die "missing tool: $tool"
done

# WitcherNativeBridge 2.0.2 is built with MSVC 14.40 and crashes on an older VC++ runtime (docs/re/native-bridge.md)
if [[ -z ${PREFIX:-} ]]; then
    echo "skip runtime check (no PREFIX)"
else
    fix=$'\n'"fix: protontricks 292030 -q vcrun2022 (from a desktop terminal; over SSH/RDP set DISPLAY=:0 and XAUTHORITY to /run/user/<uid>/xauth_*)"
    dll=$PREFIX/drive_c/windows/system32/msvcp140.dll
    ver=
    [[ ! -f $dll ]] || ver=$(python3 -I -c '
import struct, sys
d = open(sys.argv[1], "rb").read()
i = d.find(struct.pack("<I", 0xFEEF04BD))
if i >= 0:
    ms, ls = struct.unpack_from("<II", d, i + 8)
    print("%d.%d" % (ms >> 16, ms & 0xFFFF))
' "$dll")
    [[ -n $ver ]] || die "no VC++ runtime version in '$dll'$fix"
    IFS=. read -r vmajor vminor <<<"$ver"
    if ((vmajor < 14 || (vmajor == 14 && vminor < 40))); then
        die "msvcp140.dll is $ver, WitcherNativeBridge needs >= 14.40$fix"
    fi
    log "verify runtime msvcp140 $ver"
fi

REL=() SRC=() MEM=()  # destination (relative), source file, zip member ('' = plain file)
notes=
while IFS= read -r line; do
    case $line in
        '#'*) notes+="  ${line#\# }"$'\n'; continue ;;
        '') notes=; continue ;;
    esac
    read -r name version sha member dest url <<<"$line"
    [[ -n $dest && $dest != /* && $dest != *\\* && /$dest/ != */../* && /$dest/ != */./* ]] || die "bad destination in tools/third_party.txt: $dest"
    zip=vendor/$name-$version.zip
    if [[ ! -f $zip ]]; then
        [[ $url != - ]] || die "$zip is missing, get it by hand:"$'\n'"$notes"
        command -v curl >/dev/null || die "missing tool: curl"
        log "download $url -> $zip"
        if ((!DRY)); then
            mkdir -p vendor
            curl -fL --proto '=https' -o "$zip.part" "$url"
            echo "$sha  $zip.part" | sha256sum -c --status - || { rm -f "$zip.part"; die "sha256 mismatch for $url"; }
            mv "$zip.part" "$zip"
        fi
    fi
    if [[ -f $zip ]]; then
        log "verify $zip"
        echo "$sha  $zip" | sha256sum -c --status - || die "sha256 mismatch for $zip"
    fi
    REL+=("$dest"); SRC+=("$zip"); MEM+=("$member")
    notes=
done <tools/third_party.txt

[[ -f out/witcher3-coop.asi ]] || die "out/witcher3-coop.asi missing, run tools/build.sh first"
REL+=(bin/x64_dx12/witcher3-coop.asi); SRC+=(out/witcher3-coop.asi); MEM+=('')
[[ -f out/config/w3coop.xml ]] || die "out/config/w3coop.xml missing, run tools/build.sh first"
REL+=(bin/config/r4game/user_config_matrix/pc/w3coop.xml); SRC+=(out/config/w3coop.xml); MEM+=('')  # options page
[[ -n $(find out/scripts -name '*.ws' -print -quit 2>/dev/null) ]] || die "out/scripts missing, run tools/build.sh first"
while IFS= read -r -d '' f; do
    REL+=("mods/modWitcher3Coop/content/scripts/${f#out/scripts/}"); SRC+=("$f"); MEM+=('')
done < <(find out/scripts -type f -print0 | sort -z)

for rel in "${REL[@]}"; do
    # the temporary copy is deleted after use: never overwrite or delete a file of that name that is not ours
    [[ ! -e $GAME_DIR/$rel.w3c-tmp && ! -L $GAME_DIR/$rel.w3c-tmp ]] || die "$rel.w3c-tmp already exists, resolve by hand"
    [[ -e $GAME_DIR/$rel.w3c-backup || -L $GAME_DIR/$rel.w3c-backup ]] || continue
    # ours from a previous install: the uninstall below restores it first
    grep -qsxF -- "$rel"$'\t'"$rel.w3c-backup" "$MANIFEST" || die "backup $rel.w3c-backup already exists, resolve by hand"
done

# ---- install
[[ ! -f $MANIFEST ]] || uninstall  # a re-install must never back up our own files

pending_tmp=
trap '[[ -z $pending_tmp ]] || rm -f "$pending_tmp"' EXIT

manifest_add() { log "write manifest: ${1//$'\t'/ <- }"; if ((!DRY)); then printf '%s\n' "$1" >>"$MANIFEST"; fi; }

# create missing parent dirs of $1 (relative), recording each one; a dry run creates nothing, so it remembers what it announced
declare -A announced=()
ensure_dir() {
    local rel=$1 parent
    [[ $rel != . && ! -d $GAME_DIR/$rel && -z ${announced[$rel]:-} ]] || return 0
    announced[$rel]=1
    parent=$(dirname "$rel")
    ensure_dir "$parent"
    log "mkdir $rel"
    do_ mkdir "$GAME_DIR/$rel"
    manifest_add "$rel/"
}

for i in "${!REL[@]}"; do
    rel=${REL[i]}
    ensure_dir "$(dirname "$rel")"
    if [[ -e $GAME_DIR/$rel || -L $GAME_DIR/$rel ]]; then  # -L: a dangling symlink is still the user's file
        manifest_add "$rel"$'\t'"$rel.w3c-backup"  # manifest first: an interrupted run stays uninstallable
        log "backup $rel -> $rel.w3c-backup"
        do_ mv "$GAME_DIR/$rel" "$GAME_DIR/$rel.w3c-backup"
    else
        manifest_add "$rel"
    fi
    log "copy ${SRC[i]}${MEM[i]:+:${MEM[i]}} -> $rel"
    if ((!DRY)); then
        tmp=$GAME_DIR/$rel.w3c-tmp  # write then rename: the game never sees a half-written DLL
        pending_tmp=$tmp
        if [[ -n ${MEM[i]} ]]; then unzip -p "${SRC[i]}" "${MEM[i]}" >"$tmp"; else cp "${SRC[i]}" "$tmp"; fi
        mv -f "$tmp" "$GAME_DIR/$rel"
        pending_tmp=
    fi
done

# Logs the plugin and the bridge write at runtime: ours (removed on uninstall) unless they existed before this
# install; a re-install has already uninstalled above, so an existing log belongs to someone else.
for rel in bin/x64_dx12/witcher3-coop.log bin/x64_dx12/WitcherNativeBridge.log; do
    [[ -e $GAME_DIR/$rel || -L $GAME_DIR/$rel ]] || manifest_add "$rel"
done

# The game disables a mod whose scripts failed to compile (e.g. no bridge) and keeps it disabled.
settings=${PREFIX:+$PREFIX/drive_c/users/steamuser/Documents/The Witcher 3/mods.settings}
if [[ -n $settings && -f $settings ]] && tr -d '\r' <"$settings" |
    awk 'tolower($0) == "[modwitcher3coop]" {in_sec = 1; next} /^\[/ {in_sec = 0} in_sec && (tolower($0) == "enabled=false" || tolower($0) == "enabled=0") {found = 1} END {exit !found}'; then
    echo "warning: the game has disabled the mod in '$settings'; delete that section (or the file) to re-enable it" >&2
fi
