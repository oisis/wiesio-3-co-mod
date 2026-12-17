---
name: w3-run
description: Launch The Witcher 3 with witcher3-coop on the dev machine, follow its logs and judge whether the mod loaded and a test passed. Use for in-game checks (script compile, smoke test, in-game scenarios), when the user asks to run or test the mod in the game, or when diagnosing "the mod does nothing".
---

# Run the mod in the game

Launching takes over the user's screen. Ask before the first launch in a session, unless the
user already asked for an in-game run.

1. **Preflight** (no side effects):
   - `tools/launch/linux.sh paths`: override `set`, loader `present`, mod `present`.
     If the override is not set, ask the user to install with `out/launcher-cli install` (it changes the Proton prefix).
   - `python3 tools/re/exe_check.py "<game>/bin/x64_dx12/witcher3.exe"` → `RESULT OK`.
     On FAIL, stop and use the `w3-game-update` skill.
   - Build and install the current tree first (`tools/build.sh`, then `out/launcher-cli install`).
2. **Launch**: `tools/launch/linux.sh run [extra args]` (adds `--launcher-skip -debugscripts`).
   For automated scenarios use `tools/test/ingame.sh <scenario>` once it exists (`docs/test-automation.md`).
3. **Follow logs** with a timeout, never an open-ended tail:
   `grep -m1 -E 'W3C-TEST (PASS|FAIL)' < <(timeout 300 tools/launch/linux.sh logs)`
   (process substitution: a plain pipe keeps `tail -F` alive after the match). Log lines: `docs/test-automation.md`, "Log contract".
   Files: `scriptslog.txt` (Documents in the Proton prefix), `bin/x64_dx12/witcher3-coop.log`, `dinput8.log`.
4. **Judge**:
   - No `W3C-BUILD` line → the mod did not load. Check in this order: `dinput8.log` lists our `.asi`;
     plugin log says `exe ok`; `Documents/The Witcher 3/mods.settings` does not have our mod disabled
     (patch 5.02 disables mods whose scripts fail to compile); the script compile error in `scriptslog.txt`.
   - The launch that compiled changed scripts is not a valid test run: relaunch, then judge.
5. **Report** PASS/FAIL with the decisive log lines (file:line). Copy logs to `test-results/<timestamp>-<name>/`
   when the run failed. Unknowns you resolved (args forwarded, log paths, flags) go into
   `docs/re/runtime-and-platforms.md`, "Open questions", marked as answered.
6. Close the game if it is still running (`RequestExit` from the scenario, otherwise ask the user).
