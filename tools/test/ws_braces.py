#!/usr/bin/env python3
"""Usage: ws_braces.py FILE.ws... Fails when the {} braces of a WitcherScript file do not balance.

Comments, "strings" and 'names' are skipped. The game reports a script compile error with no log line,
so an unbalanced brace (a bad merge) is caught here instead of in a game run."""
import sys


def unbalanced(text):
    """Returns (line, why) of the first problem, or None."""
    depth, line, i, n = 0, 1, 0, len(text)
    opened = []
    while i < n:
        c = text[i]
        if c == "\n":
            line += 1
        elif text.startswith("//", i):
            i = text.find("\n", i)
            if i < 0:
                break
            continue
        elif text.startswith("/*", i):
            end = text.find("*/", i + 2)
            end = n if end < 0 else end + 2
            line += text.count("\n", i, end)
            i = end
            continue
        elif c in "\"'":
            i += 1
            while i < n and text[i] != c and text[i] != "\n":
                i += 2 if text[i] == "\\" else 1
            if i >= n or text[i] == "\n":
                return line, "unterminated quote"
        elif c == "{":
            opened.append(line)
        elif c == "}":
            if not opened:
                return line, "'}' with no open '{'"
            opened.pop()
        i += 1
    if opened:
        return opened[-1], "'{' never closed"
    return None


def selftest():
    assert unbalanced("function f() {\n\tif (a) { b(); }\n}\n") is None
    assert unbalanced("// }\n/* { */ x = \"}\"; y = '{';\n") is None
    assert unbalanced("function f() {\n\tg();\n\nfunction h() {\n}\n") == (1, "'{' never closed")
    assert unbalanced("}\n") == (1, "'}' with no open '{'")
    assert unbalanced("a = \"x\\\"}\";\n") is None


def main(paths):
    selftest()
    failed = False
    for p in paths:
        with open(p, encoding="utf-8", errors="replace") as f:
            bad = unbalanced(f.read())
        if bad:
            failed = True
            print(f"FAIL {p}:{bad[0]}: {bad[1]}", file=sys.stderr)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
