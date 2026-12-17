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
- Linux or Steam Deck: Steam with Proton, plus `protontricks`, `unzip`, `sha256sum`, `python3` and `curl`.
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

**Windows:** double-click `Witcher3Coop.exe` in the unpacked folder and follow its window. It does steps 2, 3 and 5 of
this page: it finds the game, helps you get WitcherNativeBridge (it opens the Nexus Mods page and picks the zip up from
your Downloads folder), installs, starts the game and writes the problem report. If Windows SmartScreen says it
protected your PC, choose "More info", then "Run anyway": the launcher is not signed. Then go on with
[4. Play together](#4-play-together). The scripts below still work on Windows too.

**Linux and Steam Deck:** download "Witcher Native Bridge API - Remastered" from
[Nexus Mods](https://www.nexusmods.com/witcher3/mods/13743) (it needs a free Nexus account) in the version and under
the file name that `vendor/README.txt` in the unpacked folder gives, and save it there without unpacking. The installer
checks its sha256.

## 2. Install

Close the game. In the unpacked folder:

| Linux | Steam Deck (Desktop Mode) | Windows |
|---|---|---|
| `tools/install.sh` | `tools/install.sh` | `Witcher3Coop.exe`, Install / Update (or double-click `tools\install.cmd`) |

The installer backs up every game file it replaces. If it stops, it names what is missing: usually the VC++ runtime.
On Linux and the Deck that is `protontricks 292030 -q vcrun2022` from a desktop terminal; on Windows, install
<https://aka.ms/vs/17/release/vc_redist.x64.exe>. The installer finds a Steam, GOG or Epic copy by itself. If it
does not, give it the game folder, the one with `bin\x64_dx12\witcher3.exe`: `tools\install.cmd -GameDir "D:\Games\The Witcher 3"`,
and the same `-GameDir` to `tools\launch\windows.cmd run`.

To remove the mod later: `tools/install.sh --uninstall`, or Uninstall in `Witcher3Coop.exe` (`tools\install.cmd -Uninstall`).

## 3. Launch

| Linux | Steam Deck | Windows |
|---|---|---|
| once: `tools/launch/linux.sh setup`, then every time: `tools/launch/linux.sh run` (Steam must be running) | Desktop Mode: as on Linux. Game Mode (not tried yet): run `setup` once in Desktop Mode, then set the game's launch options to `--launcher-skip -debugscripts` | `Witcher3Coop.exe`, Play (or double-click `tools\launch\windows.cmd`) |

The first start after an install takes longer while the game compiles the scripts. The game connects to the public
relay `w3pvp.oisis.pl` by itself: you need no `witcher3-coop.ini`.

## 4. Play together

1. One player, the host, loads a save, opens Options, picks the **Co-op** page and turns on **New session**. Back in
   the game a message shows a 16-digit code and "Co-op: joined as Player 1".
2. The host sends the code to the others privately. Anyone with the code can join.
3. Each other player loads a save, opens Options → **Co-op**, enters the code in **Code digit 1** to **Code digit
   16** and turns **Online** on. They get "Co-op: joined as Player 2" (3, 4, 5).
4. Meet in the same area, for example White Orchard. You see each other once you are both there.
5. To duel, stand within 10 m of another player and turn on **Duel** on the **Co-op** page (it turns itself off
   again). The other player gets "Player N challenges you to a duel" and accepts by turning on **Duel** too. Attack
   as usual (melee); ten hits knock the loser out. Turning **Duel** on again during a duel gives it up.

To leave, turn **Online** off. What to try and what is known not to work yet: [release-testing.md](release-testing.md)
and the Status section of [README.md](../README.md#status).

## 5. Report a problem

Right after the problem, run `tools/launch/linux.sh report` (Linux, Deck) or press "Report a problem" in
`Witcher3Coop.exe` (Windows; `tools\launch\windows.cmd report` does the same). It writes `witcher3-coop-report-<time>.txt` with the mod's logs, with addresses and your user name
removed. Send that file with a few lines: what you did, what you expected, what happened, and the other players'
numbers. Common problems and their fixes: [howto.md, Troubleshooting](howto.md#troubleshooting).
