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
mapfile -t sh_files < <(find tools -name '*.sh' | sort)
docker run --rm -v "$PWD:/mnt:ro" -w /mnt koalaman/shellcheck:stable "${sh_files[@]}"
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
tools/test/installer.sh

if ((net)); then
    echo "== level 2: network"
    if [[ -x tools/test/net.sh ]]; then tools/test/net.sh; else echo "level 2: no tests yet"; fi
fi

echo "all tests passed"
