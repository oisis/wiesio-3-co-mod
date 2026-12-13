#!/usr/bin/env bash
# Build everything that has sources. Env: ZIG (default: zig).
set -euo pipefail
cd "$(dirname "$0")/.."
shopt -s nullglob

ZIG=${ZIG:-zig}
"$ZIG" version >/dev/null 2>&1 || { echo "build: zig not runnable (set ZIG)" >&2; exit 1; }

VERSION=$(<VERSION)
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "build: bad VERSION '$VERSION'" >&2; exit 1; }

CFLAGS=(-std=c11 -Wall -Wextra -Werror -O2 "-DW3C_VERSION=\"$VERSION\"" -I shared)
WIN=(-target x86_64-windows-gnu)
LINUX=(-target x86_64-linux-musl)

rm -rf out && mkdir -p out/test  # stale outputs (deleted tests) must not survive

client=(); for f in client/*.c; do [[ $f == *_test.c ]] || client+=("$f"); done
server=(); for f in server/*.c; do [[ $f == *_test.c ]] || server+=("$f"); done

if ((${#client[@]})); then
    "$ZIG" cc "${CFLAGS[@]}" "${WIN[@]}" -shared -o out/witcher3-coop.asi "${client[@]}"
    echo "built out/witcher3-coop.asi"
fi
if ((${#server[@]})); then
    "$ZIG" cc "${CFLAGS[@]}" "${LINUX[@]}" -o out/relay "${server[@]}"
    echo "built out/relay"
fi
if [[ -f tools/fakeclient.c ]]; then
    "$ZIG" cc "${CFLAGS[@]}" "${LINUX[@]}" -o out/fakeclient tools/fakeclient.c
    echo "built out/fakeclient"
fi
for t in shared/*_test.c server/*_test.c client/*_test.c; do
    name=$(basename "$t" .c)
    "$ZIG" cc "${CFLAGS[@]}" "${LINUX[@]}" -o "out/test/$name" "$t"
    echo "built out/test/$name"
done

if [[ -d scripts ]]; then
    cp -r scripts out/scripts
    find out/scripts -name '*.ws' -exec sed -i "s/@W3C_VERSION@/$VERSION/g" {} +
    echo "built out/scripts"
fi
