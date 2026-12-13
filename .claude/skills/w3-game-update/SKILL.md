---
name: w3-game-update
description: Check whether the installed witcher3.exe still matches what witcher3-coop depends on (PE timestamp, WitcherNativeBridge byte patterns). Use after a game patch or Steam update, before any in-game test, when the plugin log says "exe mismatch", or when natives stop being callable from scripts.
---

# Game update check

1. Locate the game with `tools/launch/linux.sh paths`: exe is `<game>/bin/x64_dx12/witcher3.exe`,
   `buildid` is in `<library>/steamapps/appmanifest_292030.acf`.
2. Run `python3 tools/re/exe_check.py "<exe>"`. Exit 0 = bridge patterns usable, 1 = mismatch.
3. Compare with the "Target build" table in `docs/re/native-bridge.md`.
   - **Same PE timestamp**: report "no change" and stop.
   - **New timestamp, RESULT OK**: update the table (FileVersion, timestamp, buildid, date) and, once `client/` exists,
     the exe timestamp constant the plugin checks. Then run the tests `docs/testing.md` lists
     for a game update.
   - **RESULT FAIL**: do not touch the plugin. Check the WitcherNativeBridge repo for a newer
     release or commit (`git ls-remote https://github.com/rejuvenate7/WitcherNativeBridge`,
     releases page). Report which pattern failed and the options from
     `docs/re/native-bridge.md` ("Strings" / "How it finds the engine").
4. Record every finding in `docs/re/native-bridge.md`. Never invent offsets: only what the
   script printed or what the bridge source shows.
