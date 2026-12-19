#!/usr/bin/env bash
# Build everything that has sources. Env: ZIG (default: zig).
set -euo pipefail
cd "$(dirname "$0")/.."
shopt -s nullglob

ZIG=${ZIG:-zig}
"$ZIG" version >/dev/null 2>&1 || { echo "build: zig not runnable (set ZIG)" >&2; exit 1; }

VERSION=$(<VERSION)
# Each part 0-255 without leading zeros: they become C integer literals and one byte each of W3C_MOD_VERSION.
part='(0|[1-9][0-9]{0,2})'
IFS=. read -r V_MAJOR V_MINOR V_PATCH <<<"$VERSION"
if ! [[ $VERSION =~ ^$part\.$part\.$part$ ]] || ((V_MAJOR > 255 || V_MINOR > 255 || V_PATCH > 255)); then
    echo "build: bad VERSION '$VERSION'" >&2; exit 1
fi

CFLAGS=(-std=c11 -Wall -Wextra -Werror -O2 "-DW3C_VERSION=\"$VERSION\"" -DW3C_VERSION_MAJOR="$V_MAJOR"
        -DW3C_VERSION_MINOR="$V_MINOR" -DW3C_VERSION_PATCH="$V_PATCH" -I shared)
WIN=(-target x86_64-windows-gnu)
LINUX=(-target x86_64-linux-musl)

# A running tools/test/ingame.sh uses out/ (its fakeclient, the installed copy's sources): never pull it away.
if pid=$(cat test-results/out-in-use.pid 2>/dev/null) && [[ $pid =~ ^[1-9][0-9]*$ ]] && kill -0 "$pid" 2>/dev/null; then
    echo "build: an in-game test (pid $pid) is using out/; wait for it to finish" >&2; exit 1
fi
rm -rf out && mkdir -p out/test out/obj  # stale outputs (deleted tests) must not survive

# Monocypher (third_party/monocypher, vendored unmodified) is compiled on its own: its flags, no -Werror. The plugin,
# the fakeclient and the tests link it; the relay never does (it never decrypts).
MC_INC=(-I third_party/monocypher)
"$ZIG" cc -std=c99 -O2 "${WIN[@]}" -c third_party/monocypher/monocypher.c -o out/obj/monocypher-win.o
"$ZIG" cc -std=c99 -O2 "${LINUX[@]}" -c third_party/monocypher/monocypher.c -o out/obj/monocypher-linux.o

# Opus (third_party/opus, the unmodified subset of third_party/opus/VERSION) the same way: its own flags, no -Werror,
# one archive per target, the compiles in parallel (at most nproc). The plugin, the fakeclient and the tests link it; the relay never does.
OPUS_INC=(-I third_party/opus/include)
opus_lib() { # target flags..., then the archive
    local out=${*: -1} flags=("${@:1:$#-1}") running=0 f
    local dir=${out%.a}
    mkdir -p "$dir"
    for f in third_party/opus/celt/*.c third_party/opus/silk/*.c third_party/opus/silk/float/*.c third_party/opus/src/*.c; do
        if ((running >= $(nproc))); then
            wait -n # fails the build when that compile failed (set -e)
            running=$((running - 1))
        fi
        "$ZIG" cc -std=gnu99 -O2 "${flags[@]}" -DOPUS_BUILD -DUSE_ALLOCA -DHAVE_LRINTF -DENABLE_HARDENING '-DPACKAGE_VERSION="1.6.1"' \
            -I third_party/opus/include -I third_party/opus/celt -I third_party/opus/silk -I third_party/opus/silk/float \
            -c "$f" -o "$dir/$(echo "${f#third_party/opus/}" | tr / _).o" &
        running=$((running + 1))
    done
    while ((running > 0)); do
        wait -n
        running=$((running - 1))
    done
    "$ZIG" ar rcs "$out" "$dir"/*.o
}
opus_lib "${WIN[@]}" out/obj/opus-win.a
opus_lib "${LINUX[@]}" out/obj/opus-linux.a

client=(); for f in client/*.c; do [[ $f == *_test.c ]] || client+=("$f"); done
server=(); for f in server/*.c; do [[ $f == *_test.c ]] || server+=("$f"); done

if ((${#client[@]})); then
    "$ZIG" cc "${CFLAGS[@]}" "${WIN[@]}" -shared -o out/witcher3-coop.asi "${MC_INC[@]}" "${OPUS_INC[@]}" "${client[@]}" out/obj/monocypher-win.o \
        out/obj/opus-win.a -lws2_32 -lbcrypt -lwinmm -lshell32 -lole32 -luser32
    echo "built out/witcher3-coop.asi"
fi
if ((${#server[@]})); then
    # public-facing: position-independent (ASLR) static binary with stack canaries and zeroed locals; zig cc links
    # -pie statically (it refuses -static-pie). musl's static-pie start never applies RELRO: .got stays writable.
    "$ZIG" cc "${CFLAGS[@]}" "${LINUX[@]}" -fPIE -pie -fstack-protector-strong -ftrivial-auto-var-init=zero -s \
        -o out/relay "${server[@]}"
    echo "built out/relay"
fi
if [[ -f tools/fakeclient.c ]]; then
    "$ZIG" cc "${CFLAGS[@]}" "${LINUX[@]}" "${MC_INC[@]}" "${OPUS_INC[@]}" -o out/fakeclient tools/fakeclient.c out/obj/monocypher-linux.o \
        out/obj/opus-linux.a
    echo "built out/fakeclient"
fi
for t in shared/*_test.c server/*_test.c client/*_test.c; do
    name=$(basename "$t" .c)
    "$ZIG" cc "${CFLAGS[@]}" "${LINUX[@]}" "${MC_INC[@]}" "${OPUS_INC[@]}" -o "out/test/$name" "$t" out/obj/monocypher-linux.o out/obj/opus-linux.a
    echo "built out/test/$name"
done

# The launcher (launcher/): sha256, crc32 and inflate from Zig's standard library, one object per target; the pins
# (tools/third_party.txt) built in as a C string. The Linux command-line build and launcher_test run in tools/test.sh.
{
    echo 'static const char core_pins_builtin[] ='
    sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/^/    "/' -e 's/$/\\n"/' tools/third_party.txt
    echo '    ;'
} >out/obj/pins.h
"$ZIG" build-obj -OReleaseSmall -fstrip "${WIN[@]}" -femit-bin=out/obj/zigstd-win.obj launcher/zigstd.zig
"$ZIG" build-obj -OReleaseSmall -fstrip "${LINUX[@]}" -femit-bin=out/obj/zigstd-linux.o launcher/zigstd.zig
LAUNCHER=("${CFLAGS[@]}" "${MC_INC[@]}" -I client -I out/obj)
"$ZIG" cc "${LAUNCHER[@]}" "${LINUX[@]}" -s -o out/launcher-cli launcher/cli.c launcher/core.c launcher/sys_posix.c \
    client/config.c out/obj/zigstd-linux.o out/obj/monocypher-linux.o
"$ZIG" cc "${LAUNCHER[@]}" "${LINUX[@]}" -o out/test/launcher_test launcher/core_test.c client/config.c \
    out/obj/zigstd-linux.o out/obj/monocypher-linux.o
WIN_LIBS=(client/config.c -lwinhttp -lws2_32 -lshell32 -lole32 -ladvapi32 -lbcrypt)
"$ZIG" cc "${LAUNCHER[@]}" "${WIN[@]}" -o out/launcher-cli.exe launcher/cli.c launcher/core.c launcher/sys_win.c \
    out/obj/zigstd-win.obj out/obj/monocypher-win.o "${WIN_LIBS[@]}"
# -s: no PDB and no build path in the exe we ship
"$ZIG" cc "${LAUNCHER[@]}" "${WIN[@]}" -s -Wl,--subsystem,windows -o out/Witcher3Coop.exe launcher/win.c launcher/core.c \
    launcher/sys_win.c launcher/app.rc out/obj/zigstd-win.obj out/obj/monocypher-win.o "${WIN_LIBS[@]}" -lcomdlg32 -lgdi32 -luser32
echo "built out/launcher-cli, out/launcher-cli.exe, out/test/launcher_test, out/Witcher3Coop.exe"
# The Linux window: GTK 3 of this machine, linked against glibc 2.31's symbols so it also starts on older distros and
# SteamOS (libgtk-3.so.0 comes from the player's system). Headers as -isystem: -Werror is for our code.
if command -v pkg-config >/dev/null && pkg-config --exists gtk+-3.0; then
    GTK=(-target x86_64-linux-gnu.2.31)
    read -ra gtk_flags < <(pkg-config --cflags --libs gtk+-3.0 | sed -E 's/(^| )-I/\1-isystem /g')
    "$ZIG" build-obj -OReleaseSmall -fstrip "${GTK[@]}" -femit-bin=out/obj/zigstd-gtk.o launcher/zigstd.zig
    "$ZIG" cc -std=c99 -O2 "${GTK[@]}" -c third_party/monocypher/monocypher.c -o out/obj/monocypher-gtk.o
    "$ZIG" cc "${LAUNCHER[@]}" "${GTK[@]}" -s -o out/Witcher3Coop launcher/gtk.c launcher/core.c launcher/sys_posix.c \
        client/config.c out/obj/zigstd-gtk.o out/obj/monocypher-gtk.o -L"$(pkg-config --variable=libdir gtk+-3.0)" "${gtk_flags[@]}"
    echo "built out/Witcher3Coop"
else
    echo "skip out/Witcher3Coop: no GTK 3 development files (pkg-config gtk+-3.0)"
fi

if [[ -d scripts ]]; then
    cp -r scripts out/scripts
    find out/scripts -name '*.ws' -exec sed -i "s/@W3C_VERSION@/$VERSION/g" {} +
    echo "built out/scripts"
fi
mkdir -p out/config
cp config/w3coop.xml out/config/w3coop.xml  # the options page (T60)
echo "built out/config"
