#!/usr/bin/env bash
# Install witcher3-coop into the game dir (Linux / Steam Deck): ASI loader, WitcherNativeBridge, our plugin, our scripts.
#
#   install.sh [--dry-run] [--uninstall]
#
# Env: GAME_DIR overrides the game dir from `tools/launch/linux.sh paths` (used for tests against a fake dir).
# Pins (version, sha256, url): tools/third_party.txt. Archives live in vendor/ (gitignored).
#
# Manifest $GAME_DIR/witcher3-coop.install, one line per thing we put there, paths relative to the game dir:
#   <dir>/                  directory we created (trailing slash), listed parent first
#   <file>                  file we added
#   <file><TAB><backup>     file that replaced an existing one; the old file is kept as <backup>
# Uninstall works from the manifest only.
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
    GAME_DIR=$(tools/launch/linux.sh paths | sed -n 's/^game  *//p')
fi
[[ -f $GAME_DIR/bin/x64_dx12/witcher3.exe ]] || die "no bin/x64_dx12/witcher3.exe in '$GAME_DIR'"
MANIFEST=$GAME_DIR/witcher3-coop.install

uninstall() {
    if [[ ! -f $MANIFEST ]]; then echo "nothing installed (no $MANIFEST)"; return; fi
    local lines=() line rel backup i
    mapfile -t lines <"$MANIFEST"
    for line in "${lines[@]}"; do
        [[ /$line/ != */../* ]] || die "bad manifest line: $line"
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
REL=() SRC=() MEM=()  # destination (relative), source file, zip member ('' = plain file)
notes=
while IFS= read -r line; do
    case $line in
        '#'*) notes+="  ${line#\# }"$'\n'; continue ;;
        '') notes=; continue ;;
    esac
    read -r name version sha member dest url <<<"$line"
    zip=vendor/$name-$version.zip
    if [[ ! -f $zip ]]; then
        [[ $url != - ]] || die "$zip is missing, get it by hand:"$'\n'"$notes"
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
if [[ -d out/scripts ]]; then
    while IFS= read -r -d '' f; do
        REL+=("mods/modWitcher3Coop/content/scripts/${f#out/scripts/}"); SRC+=("$f"); MEM+=('')
    done < <(find out/scripts -type f -print0 | sort -z)
fi

for rel in "${REL[@]}"; do
    [[ -e $GAME_DIR/$rel.w3c-backup || -L $GAME_DIR/$rel.w3c-backup ]] || continue
    # ours from a previous install: the uninstall below restores it first
    grep -qsxF -- "$rel"$'\t'"$rel.w3c-backup" "$MANIFEST" || die "backup $rel.w3c-backup already exists, resolve by hand"
done

# ---- install
[[ ! -f $MANIFEST ]] || uninstall  # a re-install must never back up our own files

manifest_add() { log "write manifest: ${1//$'\t'/ <- }"; if ((!DRY)); then printf '%s\n' "$1" >>"$MANIFEST"; fi; }

# create missing parent dirs of $1 (relative), recording each one
ensure_dir() {
    local rel=$1 parent
    [[ $rel != . && ! -d $GAME_DIR/$rel ]] || return 0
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
        if [[ -n ${MEM[i]} ]]; then unzip -p "${SRC[i]}" "${MEM[i]}" >"$tmp"; else cp "${SRC[i]}" "$tmp"; fi
        mv -f "$tmp" "$GAME_DIR/$rel"
    fi
done

# Logs the plugin and the bridge write at runtime: ours, removed on uninstall.
for rel in bin/x64_dx12/witcher3-coop.log bin/x64_dx12/WitcherNativeBridge.log; do
    manifest_add "$rel"
done
