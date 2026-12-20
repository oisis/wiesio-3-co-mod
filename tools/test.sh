#!/usr/bin/env bash
# Usage: tools/test.sh [--net]. Env: ZIG (see build.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
shopt -s nullglob

net=0
case "${1:-}" in
    "") ;;
    --net) net=1 ;;
    *) echo "usage: tools/test.sh [--net]" >&2; exit 2 ;;
esac
(($# <= 1)) || { echo "usage: tools/test.sh [--net]" >&2; exit 2; }

echo "== level 0: static"
tools/build.sh
# T108: while an in-game test lives, build.sh must leave out/ alone (this shell stands in for the test)
mkdir -p test-results && echo "$$" >test-results/out-in-use.pid
if tools/build.sh 2>/dev/null || [[ ! -f out/fakeclient ]]; then
    rm -f test-results/out-in-use.pid; echo "FAIL build.sh rebuilt out/ during an in-game test" >&2; exit 1
fi
rm -f test-results/out-in-use.pid
# The relay image tag is the chart's appVersion and the relay accepts only its own mod version: it must equal VERSION
chart_app=$(sed -nE 's/^appVersion: *"?([0-9.]+)"?.*/\1/p' deploy/helm/witcher3-coop-relay/Chart.yaml)
[[ "$chart_app" == "$(<VERSION)" ]] || { echo "FAIL Chart.yaml appVersion '$chart_app' != VERSION $(<VERSION)" >&2; exit 1; }
# The game disables the mod on a script compile error without a log line: catch unbalanced braces here
tools/test/ws_braces.py scripts/*.ws
mapfile -t sh_files < <(find tools -name '*.sh' | sort)
# A shellcheck on PATH (GitHub runners have one) avoids Docker Hub, whose anonymous pulls fail on shared runner IPs
if command -v shellcheck >/dev/null; then
    shellcheck --version | sed -n 2p
    shellcheck "${sh_files[@]}"
else
    docker run --rm -v "$PWD:/mnt:ro" -w /mnt koalaman/shellcheck:stable "${sh_files[@]}"
fi
mapfile -t ps_files < <(find tools -name '*.ps1' | sort)
if ((${#ps_files[@]})); then
    docker run --rm -e "PS_FILES=${ps_files[*]}" -v "$PWD:/mnt:ro" -w /mnt mcr.microsoft.com/powershell pwsh -NoProfile -Command '
        $failed = $false
        foreach ($f in $env:PS_FILES -split " ") {
            $errors = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $f), [ref]$null, [ref]$errors)
            if ($errors.Count -gt 0) { $failed = $true; Write-Host "${f}:"; $errors | ForEach-Object { Write-Host $_.Message } }
        }
        if ($failed) { exit 1 }'
fi

echo "== level 1: unit"
for t in out/test/*; do
    [[ -x $t ]] || continue
    echo "run $t"
    "$t"
done
tools/test/launcher.sh
tools/test/launcher-wine.sh
tools/test/report.sh

if ((net)); then
    echo "== level 2: network"
    if [[ -x tools/test/net.sh ]]; then tools/test/net.sh; else echo "level 2: no tests yet"; fi
fi

echo "all tests passed"
