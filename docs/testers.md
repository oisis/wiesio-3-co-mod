# Testing witcher3-coop: quick start

This page gets you from the release zip to a co-op session on the public test relay. The full guide, with building,
your own relay and every option, is [howto.md](howto.md).

This is a development build. Back up your saves first and play on a save you can lose.

## Before you start

- The Witcher 3: Wild Hunt Remastered from Steam, on the one game build the mod supports: see
  [native-bridge.md, Target build](re/native-bridge.md#target-build). On any other build the mod switches itself off
  and says so in its log. GOG and Epic copies have not been tried yet: if you test
  one, tell us whether the mod loaded.
- Every player in a session needs the same release, and it must match the relay's version. When the game says
  "Co-op: the relay runs another mod version", download the newest release and install it again.
- Linux or Steam Deck: Steam with Proton and `curl`; `protontricks` only if the launcher asks for the VC++ runtime.
- Windows: nothing extra. The Windows path has not been run on a real PC yet, so every report helps.

## 1. Download

From the repository's Releases page, download `witcher3-coop-<version>.zip` and `witcher3-coop-<version>.zip.sha256`
into one folder and check the zip:

```bash
sha256sum -c witcher3-coop-<version>.zip.sha256
```

```powershell
(Get-FileHash witcher3-coop-<version>.zip).Hash -eq (Get-Content witcher3-coop-<version>.zip.sha256).Split(' ')[0]
```

Unpack the zip.

Then double-click the launcher in the unpacked folder: `Witcher3Coop.exe` on Windows, `Witcher3Coop` on Linux and on
the Steam Deck (Desktop Mode). Follow its window: it does steps 2, 3 and 5 of this page. It finds the game, helps you
get WitcherNativeBridge (it opens the Nexus Mods page and picks the zip up from your Downloads folder), installs,
starts the game and writes the problem report.

- Windows: if SmartScreen says it protected your PC, choose "More info", then "Run anyway". The launcher is not signed.
- Linux and Steam Deck: start the game once from Steam before the first install, so that Proton has made the game's
  prefix (the install sets the dinput8 override there). If the file manager opens `Witcher3Coop` as text, make it
  executable (Properties, Permissions) or run `./Witcher3Coop` in a terminal in that folder. Without GTK 3, use the
  command line in a terminal in the unpacked folder: `out/launcher-cli status`, then `out/launcher-cli install`.

## 2. Install

Close the game and press Install / Update. The launcher backs up every game file it replaces. If it stops, it names
what is missing: usually WitcherNativeBridge (press Get WitcherNativeBridge) or the VC++ runtime (Windows: Get VC++
runtime; Linux and the Deck: `protontricks 292030 -q vcrun2022` from a desktop terminal). A Steam copy is found by
itself, on Windows a GOG or Epic copy too. If yours is not, press Browse and choose the game folder, the one with
`bin/x64_dx12/witcher3.exe`.

To remove the mod later, press Uninstall.

## 3. Launch

Press Play: it starts a Steam copy through Steam and a GOG or Epic copy on Windows directly. On the Steam Deck in Game
Mode (not tried yet): install in Desktop Mode, then set the game's launch options to `--launcher-skip -debugscripts`.
The scripts in `tools/launch/` start the game too: `tools/launch/linux.sh run` (Steam must be running) and
`tools\launch\windows.cmd`.

The first start after an install takes longer while the game compiles the scripts. The game connects to the public
relay `w3pvp.oisis.pl` by itself: you need no `witcher3-coop.ini`.

## 4. Play together

1. One player, the host, loads a save, opens Options → Gameplay and sets **Co-op: Online** to **New session** (the Co-op
   options are at the end of the page). Back in the game a message shows a 16-digit code and "Co-op: joined as Player
   1".
2. The host sends the code to the others privately. Anyone with the code can join.
3. Each other player loads a save, opens Options → Gameplay, enters the code in **Code digit 1** to **Code digit
   16** and sets **Online** to **On**. They get "Co-op: joined as Player 2" (3, 4, 5).
4. Meet in the same area, for example White Orchard. You see each other once you are both there.
5. To duel, stand within 10 m of another player and turn on **Co-op: Duel** in Options → Gameplay (it turns itself off
   again). The other player gets "Player N challenges you to a duel" and accepts by turning on **Duel** too. Attack
   as usual (melee); ten hits knock the loser out. Turning **Duel** on again during a duel gives it up.

To leave, set **Online** to **Off**. What to try and what is known not to work yet:
[release-testing.md](release-testing.md) and the Status section of [README.md](../README.md#status).

## 5. Report a problem

Right after the problem, press "Report a problem" in the launcher (`tools/launch/linux.sh report` and
`tools\launch\windows.cmd report` do the same). It writes `witcher3-coop-report-<time>.txt` with the mod's logs, with
addresses and your user name removed, and shows the folder. Send that file with a few lines: what you did, what you expected, what happened, and the other players'
numbers. Common problems and their fixes: [howto.md, Troubleshooting](howto.md#troubleshooting).
