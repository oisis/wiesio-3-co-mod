#!/usr/bin/env python3
"""Check a witcher3.exe build against what witcher3-coop depends on.

Prints the exe version and PE timestamp, then counts the byte patterns that
WitcherNativeBridge (MIT, github.com/rejuvenate7/WitcherNativeBridge,
src/NativeBridge.cpp) scans for. Exit code 0 = bridge patterns look usable,
1 = something does not match, 2 = usage error.

Usage: exe_check.py <path/to/witcher3.exe>
"""
import re
import struct
import sys
from collections import Counter

REGISTRATION = (
    "BA F8 00 00 00 48 8D 4D F0 41 B8 10 00 00 00 E8 ?? ?? ?? ?? "
    "48 8B 7D F0 33 D2 4C 8B 45 F8 48 8B CF E8 ?? ?? ?? ?? "
    "48 85 FF 74 ?? E8 ?? ?? ?? ?? 48 8D 15 ?? ?? ?? ?? "
    "48 8B C8 E8 ?? ?? ?? ?? 4C 8D 05 ?? ?? ?? ?? "
    "89 45 10 48 8D 55 10 48 8B CF E8 ?? ?? ?? ?? "
    "48 8B F8 EB ?? 48 8B FB E8 ?? ?? ?? ?? "
    "48 8B D7 48 8B C8 E8 ?? ?? ?? ??"
)
STRING_501C = (
    "8B 15 ?? ?? ?? ?? 33 C9 41 B9 0E 00 00 00 89 54 24 ?? 41 B8 01 00 00 00 "
    "E8 ?? ?? ?? ?? 44 8B 44 24 ?? 48 8B C8 48 8B 15 ?? ?? ?? ?? 48 89 44 24 ?? E8 ?? ?? ?? ??"
)
STRING_OLD = (
    "8B 15 ?? ?? ?? ?? 33 C9 41 B9 0E 00 00 00 89 54 24 ?? 41 B8 01 00 00 00 "
    "48 C7 44 24 20 00 00 00 00 E8 ?? ?? ?? ?? 44 8B 44 24 ?? 48 8B C8 48 8B 15 ?? ?? ?? ?? "
    "48 89 44 24 ?? E8 ?? ?? ?? ??"
)
# Offsets of rel32 call sites inside REGISTRATION (NativeBridge.cpp kOffset*).
CALL_OFFSETS = {"alloc": 15, "memset": 33, "name_pool": 43, "add_name": 58,
                "function_ctor": 80, "script_system": 93, "register_global": 104}
REGISTER_GLOBAL_PROLOGUE = bytes.fromhex("48896c2410 4889742418 57 4883ec20".replace(" ", ""))
MIN_REGISTRATION_SITES = 32  # WNB refuses to hook with fewer matches


def pattern(text):
    parts = [b"." if t == "??" else re.escape(bytes([int(t, 16)])) for t in text.split()]
    return re.compile(b"".join(parts), re.S)


def call_target(data, site, offset):
    rel = struct.unpack_from("<i", data, site + offset + 1)[0]
    return site + offset + 5 + rel  # file offset; fine for consistency checks


def file_version(data):
    i = data.find(struct.pack("<I", 0xFEEF04BD))  # VS_FIXEDFILEINFO signature
    if i < 0:
        return "unknown"
    ms, ls = struct.unpack_from("<II", data, i + 8)
    return f"{ms >> 16}.{ms & 0xFFFF}.{ls >> 16}.{ls & 0xFFFF}"


def main():
    if len(sys.argv) != 2:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    data = open(sys.argv[1], "rb").read()
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    print(f"file_version     {file_version(data)}")
    print(f"pe_timestamp     0x{struct.unpack_from('<I', data, pe + 8)[0]:08x}")

    ok = True
    sites = [m.start() for m in pattern(REGISTRATION).finditer(data)]
    print(f"registration     {len(sites)} sites (need >= {MIN_REGISTRATION_SITES})")
    ok &= len(sites) >= MIN_REGISTRATION_SITES
    for name, off in CALL_OFFSETS.items():
        targets = Counter(call_target(data, s, off) for s in sites)
        agree = len(targets) == 1
        print(f"  {name:<15} {'consistent' if agree else f'{len(targets)} different targets'}")
        ok &= agree
    if sites:
        reg = Counter(call_target(data, s, CALL_OFFSETS["register_global"]) for s in sites).most_common(1)[0][0]
        prologue_ok = data[reg:reg + len(REGISTER_GLOBAL_PROLOGUE)] == REGISTER_GLOBAL_PROLOGUE
        print(f"  register_global prologue {'match' if prologue_ok else 'MISMATCH'}")
        ok &= prologue_ok

    new, old = len(pattern(STRING_501C).findall(data)), len(pattern(STRING_OLD).findall(data))
    print(f"string pattern   5.01c={new} old={old} (WNB release v2.0.0-remastered knows only 'old')")
    ok &= new > 0 or old > 0
    print("RESULT           " + ("OK" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
