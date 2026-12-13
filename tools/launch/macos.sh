#!/usr/bin/env bash
# Launch The Witcher 3 with witcher3-coop on macOS through CrossOver. EXPERIMENTAL, UNTESTED.
# There is no native Mac version; Remastered (DX12) needs CrossOver 26.x with D3DMetal and the
# community 5.0x fix. macOS is not a supported platform: docs/re/runtime-and-platforms.md (1.5).
#
#   macos.sh paths            show detected paths
#   macos.sh setup            one-time: dinput8=native,builtin override in the bottle
#   macos.sh unsetup          remove that override
#   macos.sh run [args...]    start the game (Steam inside the bottle, or witcher3.exe directly)
#   macos.sh logs             follow script, plugin and ASI loader logs
#
# Env: W3_BOTTLE (CrossOver bottle name, default "Witcher3"), W3_GAME_DIR (game root inside the
# bottle as a macOS path; default: Steam for Windows in the bottle).
set -euo pipefail

BOTTLE=${W3_BOTTLE:-Witcher3}
WINE=/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine
BOTTLE_DIR="$HOME/Library/Application Support/CrossOver/Bottles/$BOTTLE"
STEAM_DIR="$BOTTLE_DIR/drive_c/Program Files (x86)/Steam"
GAME_DIR=${W3_GAME_DIR:-$STEAM_DIR/steamapps/common/The Witcher 3}
BIN="$GAME_DIR/bin/x64_dx12"
DOCS="$BOTTLE_DIR/drive_c/users/crossover/Documents/The Witcher 3"
DEFAULT_ARGS=(--launcher-skip -debugscripts)

die() { echo "error: $*" >&2; exit 1; }
[[ -x $WINE ]] || die "CrossOver not found at /Applications/CrossOver.app"
[[ -d $BOTTLE_DIR ]] || die "bottle '$BOTTLE' not found, set W3_BOTTLE"

wine() { "$WINE" --bottle "$BOTTLE" "$@"; }
override_set() { grep -q '^"dinput8"="native,builtin"' "$BOTTLE_DIR/user.reg" 2>/dev/null; }

case ${1:-} in
    paths)
        printf '%-9s %s\n' bottle "$BOTTLE_DIR" game "$GAME_DIR" docs "$DOCS"
        printf '%-9s %s\n' override "$(override_set && echo set || echo 'not set (run: setup)')"
        printf '%-9s %s\n' loader "$([[ -f $BIN/dinput8.dll ]] && echo present || echo missing)"
        ;;
    setup)
        override_set && { echo "dinput8 override already set"; exit 0; }
        wine reg add 'HKCU\Software\Wine\DllOverrides' /v dinput8 /d native,builtin /f
        ;;
    unsetup)
        wine reg delete 'HKCU\Software\Wine\DllOverrides' /v dinput8 /f
        ;;
    run)
        shift
        override_set || echo "warning: dinput8 override not set (run: setup)" >&2
        if [[ -z ${W3_GAME_DIR:-} && -f $STEAM_DIR/steam.exe ]]; then
            wine "$STEAM_DIR/steam.exe" -applaunch 292030 "${DEFAULT_ARGS[@]}" "$@" &
        else
            # Direct launch (GOG): --launcher-* flags belong to REDprelauncher, not to witcher3.exe.
            (cd "$BIN" && wine witcher3.exe -debugscripts "$@" &)
        fi
        ;;
    logs)
        tail -n 50 -F "$DOCS/scriptslog.txt" "$BIN/witcher3-coop.log" "$BIN/dinput8.log" 2>/dev/null
        ;;
    *)
        sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
