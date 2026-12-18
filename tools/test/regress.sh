#!/usr/bin/env bash
# Level 4 regression: build, install and run in-game scenarios one after another from a frozen copy of a commit (a
# detached git worktree), so edits to the working tree cannot reach a running ingame.sh (bash reads a script as it runs
# it) nor mix a new harness with an old build. Logs go to this tree's test-results/. See docs/testing.md.
#
#   regress.sh [--commit REV] [scenario...]   default: HEAD and every scenario of tools/test/ingame.sh
#
# To stop between scenarios: touch test-results/regress.stop (a killed loop orphans the scenario's game, T82).
#
# Prints one line per scenario (PASS / FAIL / exit N); exit 1 if any did not pass.
set -euo pipefail

# The whole run is one function that ends in exit: bash parses it before running it and never reads past its call, so
# an edit to this file meanwhile cannot shift it (it did once, T81).
main() {
    cd "$(dirname "$0")/../.."
    root=$PWD

    rev=HEAD
    if [[ ${1:-} == --commit ]]; then
        rev=${2:?--commit needs a revision}
        shift 2
    fi
    sha=$(git rev-parse --verify "$rev^{commit}")
    tree=$(mktemp -d "${TMPDIR:-/tmp}/w3c-regress.XXXXXX")
    # shellcheck disable=SC2329  # run by the EXIT trap
    cleanup() { git -C "$root" worktree remove --force "$tree" 2>/dev/null || rm -rf "$tree"; }
    trap cleanup EXIT
    git worktree add --quiet --detach "$tree" "$sha"
    mkdir -p test-results
    ln -s "$root/test-results" "$tree/test-results"  # results stay with the working tree
    [[ -d vendor ]] && ln -s "$root/vendor" "$tree/vendor"  # pinned archives (gitignored) for the install

    scenarios=("$@")
    if ((${#scenarios[@]} == 0)); then
        # compile and smoke need no setup, so they have no case label
        mapfile -t scenarios < <(echo compile; echo smoke
            awk '/^case \$SCENARIO in/ {f = 1; next} f && /^esac/ {exit} f && match($0, /^    [a-z0-9_|]+\)/) {n = split(substr($0, 5, RLENGTH - 5), a, "|"); for (i = 1; i <= n; i++) print a[i]}' \
                "$tree/tools/test/ingame.sh")
        ((${#scenarios[@]} > 2)) || { echo "regress: no scenarios found in ingame.sh's case block" >&2; exit 2; }
    fi

    echo "regress: commit ${sha:0:7}, ${#scenarios[@]} scenarios"
    "$tree/tools/build.sh" >/dev/null
    if [[ -x $tree/tools/install.sh ]]; then  # a commit before the launcher took over the install (0.11.0)
        "$tree/tools/install.sh" >/dev/null
    else
        (cd "$tree" && out/launcher-cli install >/dev/null)
    fi
    failed=0
    rm -f test-results/regress.stop
    for sc in "${scenarios[@]}"; do
        if [[ -e test-results/regress.stop ]]; then
            rm -f test-results/regress.stop
            echo "regress: stopped before $sc"
            exit 1
        fi
        t=$SECONDS
        rc=0
        out=$(timeout 900 bash "$tree/tools/test/ingame.sh" "$sc" 2>&1) || rc=$?
        case $rc in 0) r=PASS ;; 1) r=FAIL ;; *) r="exit $rc" ;; esac
        ((rc == 0)) || failed=1
        why=$(printf '%s\n' "$out" | grep -E 'W3C-TEST|ingame:' | tail -1) || true
        ((rc == 0)) || why=$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -1)  # the reason is the last line
        echo "$sc: $r $((SECONDS - t))s (${why:0:120})"
    done
    exit "$failed"
}

main "$@"
