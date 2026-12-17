#!/usr/bin/env bash
# Prints the release text for VERSION: its section of CHANGELOG.md and where the install steps are.
# Fails when CHANGELOG.md has no section for it, so a release never goes out without one.
set -euo pipefail
cd "$(dirname "$0")/.."

version=${1:?usage: tools/release-notes.sh X.Y.Z}
section=$(awk -v h="## $version" '$0 == h {on = 1; next} on && /^## / {exit} on' CHANGELOG.md)
[[ -n ${section//[[:space:]]/} ]] || { echo "CHANGELOG.md has no '## $version' section" >&2; exit 1; }
printf '%s\n\nHow to install and test: docs/testers.md, in the zip or in the repository.\n' "$(sed -e '/./,$!d' <<<"$section")"
