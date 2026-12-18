#!/usr/bin/env bash
# Package a release zip for testers: dist/witcher3-coop-<VERSION>.zip + .sha256. Run tools/build.sh first.
# The zip keeps the repo-relative layout, so tools/launch/* work from the unpacked folder.
# Never contains third-party binaries (WitcherNativeBridge, ASI loader). The launchers sit at the top: Witcher3Coop.exe
# (Windows) and Witcher3Coop (Linux, Steam Deck) find out/ and vendor/ next to themselves; out/launcher-cli is the
# Linux command line for a machine without GTK 3.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(<VERSION)
for f in out/witcher3-coop.asi out/relay out/config/w3coop.xml out/scripts out/Witcher3Coop.exe out/Witcher3Coop \
    out/launcher-cli; do
    [[ -e $f ]] || { echo "package: $f missing, run tools/build.sh first (out/Witcher3Coop needs the GTK 3 development files: pkg-config gtk+-3.0)" >&2; exit 1; }
done
read -r wnb_name wnb_ver _ < <(grep '^wnb ' tools/third_party.txt)
name=witcher3-coop-$VERSION
mkdir -p dist
rm -f "dist/$name.zip" "dist/$name.zip.sha256"

# Python zipfile: zip(1) is not on every machine. Sorted entries and a fixed mtime make the zip reproducible.
python3 -I - "dist/$name.zip" "$name" "vendor/$wnb_name-$wnb_ver.zip" <<'PY'
import os, sys, zipfile
dest, prefix, wnb = sys.argv[1:]
files = ["LICENSE", "README.md", "docs/howto.md", "docs/testers.md", "docs/release-testing.md", "server/Dockerfile", "third_party/monocypher/LICENCE.md", "third_party/opus/COPYING",
         "tools/third_party.txt", "tools/launch/windows.cmd", "tools/launch/windows.ps1", "tools/launch/linux.sh",
         "out/witcher3-coop.asi", "out/relay", "out/launcher-cli", "out/config/w3coop.xml"]
for root, _, names in os.walk("out/scripts"):  # only our scripts: no stray files, no symlinks out of the tree
    files += [p for p in (os.path.join(root, n) for n in names) if p.endswith(".ws") and not os.path.islink(p)]
readme = ("Witcher3Coop.exe (Windows) and Witcher3Coop (Linux, Steam Deck) put WitcherNativeBridge here for you:\r\n"
          "press Get WitcherNativeBridge. By hand: the download from Nexus Mods (mods/13743), named exactly\r\n"
          f"{os.path.basename(wnb)}\r\nSee docs/testers.md.\r\n")
with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as z:
    def add(path, data, mode):
        i = zipfile.ZipInfo(f"{prefix}/{path}", (2020, 1, 1, 0, 0, 0))
        i.external_attr = (0o100000 | mode) << 16
        i.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(i, data)
    for f in sorted(files):
        add(f, open(f, "rb").read(), os.stat(f).st_mode & 0o777 | 0o644)
    add("vendor/README.txt", readme, 0o644)
    add("Witcher3Coop.exe", open("out/Witcher3Coop.exe", "rb").read(), 0o755)
    add("Witcher3Coop", open("out/Witcher3Coop", "rb").read(), 0o755)
PY
(cd dist && sha256sum "$name.zip" >"$name.zip.sha256")
echo "packaged dist/$name.zip"
