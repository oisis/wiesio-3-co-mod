# Runtime and platforms: launching, observing and testing TW3 Remastered with mods

Scope: The Witcher 3: Wild Hunt Remastered (PC, Steam app 292030), local `bin/x64_dx12/witcher3.exe`
build: see [native-bridge.md](native-bridge.md#target-build). Mod layout: loose scripts in
`<game>/mods/modWitcher3Coop/content/scripts/`, ASI plugins loaded by Ultimate ASI Loader as `bin/x64_dx12/dinput8.dll`.

Research date: 2026-12-13. Nothing was launched or modified. All local checks were read-only.

**Legend**
- **V-local**: verified on the dev machine (file, string in a binary, log line).
- **V-src**: stated by the cited source. Community sources are marked as such.
- **U**: unknown or inferred. Must be checked on first run (see the last section).

---

## 0. Local facts (dev machine, CachyOS)

| Fact | Evidence | Status |
|---|---|---|
| Game root: `~/.local/share/Steam/steamapps/common/The Witcher 3` | `ls` | V-local |
| Remastered is **DX12 only**. Only `bin/x64_dx12/` exists, and `launcher-configuration.json` lists one executable (`bin\x64_dx12\witcher3.exe`, `"editions": [{"name": "remasteredEdition"}]`) | file | V-local |
| Steam's launch config runs `redprelauncher.exe` (one "Launch" entry) | `appcache/appinfo.vdf` strings | V-local |
| No `mods/` directory, no `dinput8.dll`, no `*.asi` yet | `ls` | V-local |
| Prefix: `~/.local/share/Steam/steamapps/compatdata/292030/pfx`, Proton `11.0-100` (Proton - Experimental), Wine 11.0 | `compatdata/292030/version`, `config_info`, REDlauncher.log | V-local |
| No Steam launch options set for 292030 (no `LaunchOptions` key in `userdata/<steamid3>/config/localconfig.vdf`) | grep | V-local |
| `user.reg` `[Software\\Wine\\DllOverrides]` holds only Proton's `api-ms-win-crt-*` entries, no `dinput8` | grep | V-local |
| Installed tools: `protontricks 1.14.1`, `umu-run 1.4.3`, `gamescope 3.17.1` (has `--backend headless`), `gamescopectl`, `spectacle`, ImageMagick `import`. **Not installed:** `xdotool`, `ydotool`, flatpak | `which` | V-local |
| GPU: AMD HawkPoint iGPU (Radeon 780M class). Relevant for running two instances | `lspci` | V-local |
| Launcher mod toggle already on: `REDlauncher/config/launcher.ini` → `[UserGameModsEnabled] 0\witcher3=true` | file | V-local |
| `dx12user.settings` has `[ContentManager/Mods] Enabled=true` and `[Scripts] DebugScriptsForceFlush=true`, `DebugScriptsLogDir=` (empty) | file | V-local |
| Vanilla script sources ship loose in `content/content0/scripts/{core,engine,game}`, plus `content/content0/cookedfinal.redscripts` | `ls` | V-local |

### Prefix file map (read-only listing, no secrets printed)

```
pfx/drive_c/users/steamuser/
  Documents/The Witcher 3/
    dx12user.settings(.bak)   # user settings, INI-like, [Section] key=value
    input.settings            # key bindings
    profile.settings(.bak)    # [Telemetry] ids only
    gamesaves/*.sav + *.png   # saves (Steam Cloud: steam_autocloud.vdf present)
    steam_autocloud.vdf       # => this folder is Steam Cloud synced
  AppData/Roaming/The Witcher 3/CrashInfo.json   # the last crash only, see section 4
  AppData/Local/REDEngine/ReportQueue/           # one folder per crash, see section 4
  AppData/Local/Programs/CD Projekt Red/REDlauncher/
    config/launcher.ini       # UserGameModsEnabled, ExecutablesLastPlayed
    logs/REDprelauncher.log   # prelauncher argument parsing
    logs/REDlauncher.log      # launcher (mods-mode, headless flags)
```
`mods.settings` and `scriptslog.txt` do not exist yet. They are expected in `Documents/The Witcher 3/` (see §3 and §4).

---

## 1. Launching per platform

### 1.1 Linux, native Steam + Proton (dev machine)

**How Steam starts the game.** Steam runs `REDprelauncher.exe` under Proton (V-local). The prelauncher understands
`--launcher-skip`, `--launcher-headless`, `--launcher-force-reinstall` and others, and logs
`Skipping REDlauncher due to commandline options.` (V-local, strings in `REDprelauncher.exe`). It also contains
`Failed to adapt arguments before directly starting the game` and `Unknown arguments: {}` (V-local). This suggests it
forwards unknown arguments such as `-debugscripts` to `witcher3.exe`. **V-local (2026-12-13, T2 run)**: `linux.sh run`
logged `Skipping REDlauncher due to commandline options.` / `Requested to launch the game.` in `REDprelauncher.log`, and the
running process was `witcher3.exe -debugscripts` (`pgrep -af`): `--launcher-skip` is consumed, other args are forwarded.

**Finding the game process.** **VERIFIED (2026-12-14, Proton, `/proc`)**: the game's command line starts with its
Windows path, `S:\steamapps\common\The Witcher 3\bin\x64_dx12\witcher3.exe -debugscripts`, and its `comm` is
`MainThread`. So `pgrep -x witcher3.exe` finds nothing, and `pgrep -f witcher3.exe` also matches any command that
mentions the name (a reviewer CLI whose prompt quotes it made `ingame.sh` report "already running"). Match the
anchored path instead: `pgrep -f '^[A-Za-z]:\\.*\\witcher3\.exe( |$)'` (`GAME_RE` in `tools/test/ingame.sh`).

**A launch Steam holds.** **VERIFIED (2026-12-17, `~/.local/share/Steam/logs/console_log.txt`)**: every `-applaunch`
of 292030 (413 in the log) stops at `LaunchApp waiting for user response to ShowInterstitials`, nothing shows on screen,
and goes on with `continues with user response "ShowInterstitials"`. Usually that takes 0-15 s; at 02:47:47 it took
3 min and at 02:58:48 3.5 min; both ended soon after a later run's `-applaunch` (02:50:56 at once, 03:02:17 24 s
after it), but at 03:03:36 an `-applaunch` every 3 s did not end a 17 s hold early. Whether another `-applaunch`
releases a hold: UNKNOWN, and at 03:41:38 a hold lasted 6 min 40 s through 22 of them (every 30 s, two runs).
**VERIFIED**: it keeps the same launch (same ActionID, one game process), so sending it again is safe.
`tools/test/ingame.sh` sends it every 30 s until the game process exists, for up to 600 s.

**Ways a script can start the game**

| Method | Command | Env from calling shell reaches game? | Notes |
|---|---|---|---|
| `steam -applaunch` | `steam -applaunch 292030 --launcher-skip -debugscripts` | **No**, while a Steam client is already running: the request goes over IPC and the game inherits the client's environment. If Steam is *not* running, this starts Steam with the caller's env, and the game inherits it | Args are appended after Steam's launch options (V-src: [Valve wiki: Command line options](https://developer.valvesoftware.com/wiki/Command_line_options_(Steam))). Env behaviour: V-src community ([Proton PR #2605](https://github.com/ValveSoftware/Proton/pull/2605), [Steam forum](https://steamcommunity.com/app/221410/discussions/8/3887225762855226571)). Re-check with an `env` dump wrapper (U) |
| `steam://run/292030//<args>/` | `xdg-open 'steam://run/292030//--launcher-skip -debugscripts/'` | No | Steam may show a "launch with custom arguments" confirmation dialog (V-src community, [Steam forum](https://steamcommunity.com/discussions/forum/0/4625856213666517789/?l=english)). That blocks automation. U for the current client |
| Steam launch option + wrapper script | Launch option set once: `<repo>/tools/w3-wrap.sh %command%` | Yes, the wrapper sets env itself | Fallback, not used now: `tools/launch/linux.sh` uses the prefix override plus `steam -applaunch` with args, and test mode goes through a control file (see [test-automation.md](../test-automation.md)). The wrapper runs on the host before `reaper`/pressure-vessel/proton, so it can read a control file (env, extra args, test mode) written by the test script. It can also rewrite `REDprelauncher.exe` to `bin/x64_dx12/witcher3.exe` to bypass the launcher. V-src: [Arch wiki: Launch option](https://wiki.archlinux.org/title/Launch_option) for `%command%` semantics |
| Proton or umu directly | `umu-run "<game>/bin/x64_dx12/witcher3.exe" -debugscripts` with `WINEPREFIX`, `PROTONPATH`, `GAMEID=umu-292030`, `STORE=steam` | Yes | Runs in the Steam Runtime container without Steam's launch path (V-src: [umu README](https://cdn.jsdelivr.net/gh/open-wine-components/umu-launcher@main/README.md)). Steam DRM: `steam_api64.dll` most likely needs the Steam client running and logged in (U). Do **not** point umu at Steam's `compatdata/292030` (prefix layout/version clash, U). Use a copied prefix |
| `protontricks-launch` | `protontricks-launch --appid 292030 "<game>/bin/x64_dx12/witcher3.exe" -debugscripts` | Yes | Uses the game's own prefix and Proton (V-local `--help`). Meant for tools such as `wcc_lite` (V-src: [v1ld gist](https://gist.github.com/v1ld/2b9bad413bc7fc3d1c453a58ea7c153e)). Running the game itself this way is U |

**Making Wine load our `dinput8.dll`.** Wine ships a builtin `dinput8`, so an override to `native,builtin` is required.
Every ASI-on-Proton guide relies on this, and WitcherOnline troubleshooting covers dinput8/winmm (V-src).

| Mechanism | How | Robust? | Reversible? |
|---|---|---|---|
| Launch-option env `WINEDLLOVERRIDES="dinput8=n,b"` | In launch options or exported by the wrapper | Yes. Proton keeps user overrides and appends its own | Remove the option |
| Prefix registry | `protontricks -c 'wine reg add "HKCU\Software\Wine\DllOverrides" /v dinput8 /d native,builtin /f' 292030` | Yes. Persists across launches, independent of how the game is started (Steam, protontricks, a copied prefix). Survives Proton updates in practice (U for this prefix: re-check after a Proton update) | `... reg delete "HKCU\Software\Wine\DllOverrides" /v dinput8 /f` |
| Edit `user.reg` | Add `"dinput8"="native,builtin"` under `[Software\\Wine\\DllOverrides]`, or append that section with the line when it is missing | VERIFIED (wine 11.23, scratch prefix, 2026-12-17): with wineserver stopped, both an added line and a new section without a time stamp are read by `wine reg query` and kept when wineserver rewrites the file. Works only while that prefix's wineserver is stopped: it rewrites the file on exit. The launcher does this on install (it refuses while the game or a wineserver with that `WINEPREFIX` runs), so nothing needs protontricks | Restore `user.reg.w3c-backup`, which the launcher keeps |
| `winmm.dll` / `version.dll` loader name | Same override with that DLL name | Fallback if dinput8 conflicts (V-src: [WitcherOnline troubleshooting](https://rejuvenate.gitbook.io/witcheronline/guides/troubleshooting)) | Same |

**Most robust and reversible:** the prefix registry override. The launcher writes it into `user.reg` itself (no
protontricks on the Deck); `protontricks -c ... reg add` does the same by hand. It is idempotent and does not depend
on the launch path. Combine it with one wrapper-script launch option for args and env.

**Steam launch options storage.** They live in `~/.local/share/Steam/userdata/<steamid3>/config/localconfig.vdf` →
`UserLocalConfigStore > Software > Valve > Steam > apps > 292030 > LaunchOptions` (V-local: file present; the key is absent
until set). Editing it from a script is fragile:
- Steam holds the file in memory and rewrites it on exit, so edits must be made with Steam fully closed.
- The file is large, hand-written VDF with per-account state and some cloud-synced settings.
- The format and location can change with any client update.

Set the launch option **once**, by hand, to the wrapper, and control everything else through the wrapper's control file.

**Relay host names.** **VERIFIED (2026-12-14, Proton, T52 in-game runs)**: the plugin's `getaddrinfo(AF_INET)` on its
network thread resolves `localhost` to 127.0.0.1 (every relay scenario logs `relay localhost -> 127.0.0.1`) and fails
at once for a `.invalid` name (`relay_unresolved`). On native Windows: U.

**Processes under Proton.** VERIFIED (2026-12-17, the running game on the dev machine): the game's
`/proc/<pid>/comm` is `MainThread` (Proton renames the main thread), while argv[0] in `cmdline` is the Windows path
(`S:\steamapps\common\The Witcher 3\bin\x64_dx12\witcher3.exe`). The launcher therefore detects the game by the base
name of argv[0]. The prefix's `wineserver` has comm `wineserver` and `WINEPREFIX=<library>/steamapps/compatdata/292030/pfx/`
in its environment; the launcher refuses to edit `user.reg` while one runs for that prefix.

**Proton diagnostics:** `PROTON_LOG=1` (set by the wrapper) writes `~/steam-292030.log`. Add `WINEDEBUG=+loaddll` to
confirm that `dinput8.dll` loads as native (V-src: [Proton README](https://github.com/ValveSoftware/Proton#runtime-config-options)).

### 1.2 Steam Deck (SteamOS)

- The mechanisms are the same: Proton prefix, launch options, `WINEDLLOVERRIDES`, `protontricks` (Desktop Mode only;
  available as a flatpak/Discover app). Launch options and prefix registry apply in both Game Mode and Desktop Mode
  (V-src: same Steam client). Game Mode runs the game under gamescope.
- Paths: internal `/home/deck/.local/share/Steam/steamapps/{common,compatdata}/...`. For a game on an SD card, `compatdata`
  lives in that library: `/run/media/<mount>/steamapps/compatdata/292030` (mount name varies by SteamOS version, U).
- Flatpak Steam (desktop Linux, not the Deck default): `~/.var/app/com.valvesoftware.Steam/.local/share/Steam/...`. Use
  `flatpak run com.github.Matoking.protontricks` and grant filesystem access to the library (U, not installed here).

### 1.3 Linux, GOG and Epic copies

| Launcher | Args | Env / DLL override | Script control |
|---|---|---|---|
| Heroic (GOG via gogdl, Epic via legendary) | Game settings → "Launch options / arguments" | Game settings → environment variables; WINEDLLOVERRIDES works. Prefix default `~/Games/Heroic/Prefixes/default/<game>` | Heroic URL scheme `heroic://launch/...` exact syntax U. For GOG: skip Heroic and run `umu-run` on the exe with Heroic's prefix. **GOG is DRM-free** (V-src: GOG policy), so direct launch works |
| Lutris | Game options → Arguments | System options → env, Runner options → DLL overrides | `lutris lutris:rungame/<slug>` (U for exact slug) |
| Epic direct | `legendary launch <app> --dry-run` prints the full command (U for exact flags) | via legendary/Heroic env | The Epic copy may need EOS auth args from legendary. Running the exe bare is U |
| umu-run (any store) | argv | env, `GAMEID`, `STORE=gog|egs` | Fully scriptable (V-src: umu README) |

### 1.4 Windows

- No DLL override is needed. Windows loads `dinput8.dll` from the exe directory before System32 (standard DLL search order).
- Steam: `steam://run/292030//--launcher-skip -debugscripts/` or `steam.exe -applaunch 292030 --launcher-skip -debugscripts`.
  Same caveats as on Linux: the possible confirmation dialog, and env is not passed.
- Directly: `"<game>\bin\x64_dx12\witcher3.exe" -debugscripts` (the cwd does not matter for most REDengine titles; U).
  - Steam copy: the Steam client must be running. If `SteamAPI_RestartAppIfNecessary` relaunches through Steam,
    a dev-only `steam_appid.txt` containing `292030` next to the exe prevents that (Steamworks behaviour, V-src;
    whether TW3 calls it is U).
  - GOG copy is DRM-free and runs directly.
- GOG Galaxy: Manage installation → Configure → custom arguments (community, U for the current Galaxy build).
  Epic: Library → game → Manage → launch arguments.
- Finding the install folder (`tools/launch/windows.ps1`, and the launcher the same way), in this order:
  - Steam: `HKCU\Software\Valve\Steam\SteamPath`, then `steamapps\libraryfolders.vdf` and `appmanifest_292030.acf`.
  - GOG: one subkey per game under `HKLM\SOFTWARE\WOW6432Node\GOG.com\Games` (`HKLM\SOFTWARE\GOG.com\Games` on 32-bit
    Windows), install folder in the value `path` (some titles spell it `Path`; PowerShell property names ignore case),
    also `gameName`, `gameID`, `exe`. Community-documented (GameFinder wiki, game-scanner crate, GOG forum), U for
    the Witcher 3 Remastered entry.
  - Epic: `%ProgramData%\Epic\EpicGamesLauncher\Data\Manifests\*.item`, JSON, install folder in `InstallLocation`
    (also `LaunchExecutable`, `DisplayName`). Community-documented (game-scanner, game-detector crates); the folder can
    be missing. U for the Witcher 3 entry.
  - A candidate counts only if `bin\x64_dx12\witcher3.exe` exists in it, so the value names are the only assumption.
- WitcherOnline's install guide uses a GOG path (`C:\Program Files (x86)\GOG Galaxy\Games\The Witcher 3 Wild Hunt GOTY`) and
  only ASI + loader files. No launch flags are required (V-src: [Installing Witcher Online](https://rejuvenate.gitbook.io/witcheronline/guides/client-setup/installing-witcher-online)).

### 1.5 macOS

- **There is no native or official Mac version**, neither classic nor Remastered (V-src community: [Mac Game Guide 2026](https://macgameguide.com/blog/the-witcher-3-on-mac-2026)).
- Remastered is DX12-only (V-local). On macOS that means **D3DMetal** (CrossOver / Apple GPTK). DXMT and DXVK are D3D11
  translation layers, so they do not cover the Remastered exe. Guides that recommend DXMT predate Remastered or describe DX11 (V-src: inferred from the Dellety and TOSA pages, which use D3DMetal only).
- Status on 5.01: it needs a community fix on CrossOver 26.x with D3DMetal (V-src: [Dellety/witcher3-501-crossover-fix](https://github.com/Dellety/witcher3-501-crossover-fix), [TOSA notes](https://tosa.io/notes/witcher-3-crossover-debugging-quest/)):
  - a `d3d12.dll` proxy in `bin/x64_dx12` with a `d3d12=native,builtin` override
  - an `amd_fidelityfx_loader_dx12.dll` proxy
  - a `bin/x64 → x64_dx12` symlink, because CrossOver rewrites the launch path
  - FSR and DLSS do not work

  5.02 compatibility is U.
- ASI loading: Wine-based like Proton, so `dinput8` with a `native,builtin` override in the bottle should work (U). The
  existing fix already proxies `d3d12.dll` and the FFX loader, so our loader must not use those names (dinput8 is fine).
- Whisky was archived in 2025. Its developer recommends CrossOver (V-src: [MacRumors](https://www.macrumors.com/2025/04/23/whisky-ends-mac-gaming-tool-crossover/)). Kegworks looks superseded by Sikarugir (V-src community, U). GPTK 3/4 is a developer evaluation tool, not a player runtime.
- Settings path in CrossOver: `~/Library/Application Support/CrossOver/Bottles/<bottle>/drive_c/users/crossover/Documents/The Witcher 3/` (U for the user name).
- **Realistic support status: unsupported, best effort only.** Do not promise macOS. Revisit after the Linux and Windows builds are stable.

---

## 2. witcher3.exe arguments relevant to dev and testing

Source for all "string present" entries: `strings` on the local `witcher3.exe` (V-local that the string exists). Semantics
come from the classic REDengine/community and are **U on Remastered** unless noted.

| Arg | Meaning | Status |
|---|---|---|
| `--launcher-skip` | REDprelauncher arg: skip REDlauncher and start the game | V-local (prelauncher strings) |
| `--launcher-headless` | Run REDlauncher headless | V-local string, effect U |
| `-debugscripts` | Enable script log output (`scriptslog.txt`) and debugger hooks | V-local string. Classic: `-net -debugscripts` → `Documents\The Witcher 3\scriptslog.txt` (V-src community: [Fandom Script Studio](https://witcher.gamepedia.com/Script_Studio)) |
| `-net` | Network debug channel for Script Studio | V-local (`-net` string). U on Remastered |
| `-forcescriptcompilation` | Force recompilation of scripts | V-local string, U |
| `-verifyscriptsandexit` (also misspelled `-verifyscripsandexit`) | Compile scripts and exit, which would make a **headless compile check** possible | V-local string, **U, high value: test first** |
| `-disablemods` | Start without mods | V-local string, U |
| `-silentscripts`, `-show_script_log_channels`, `-scriptdefines=`, `-undefines=`, `-noscriptcrc`, `-compile_nonstrict`, `-dumpscripts` | Script compiler/log controls | V-local strings, U |
| `-windowed`, `-window`, `-borderless`, `-noborder`, `-width`, `-height` | Window mode and resolution | V-local strings, U (Settings: `[Viewport] Resolution="3840x2160"`, `FullScreenMode=2` in dx12user.settings, V-local) |
| `-silentcrash`, `-noninteractivecrash`, `-silentassert`, `-noassert` | Suppress crash/assert dialogs, **needed so CI does not block on a dialog** | V-local strings, U |
| `-nolog`, `-logpriority` | Engine log control | V-local strings, U |
| `-displayfps`, `-performancetest`, `-memstats` | Perf overlays and benchmark mode | V-local strings, U |
| `-world`, `-position`, `-noplayer` | Dev: start directly in a world at a position (classic editor flags) | V-local strings, U (likely needs uncooked data; do not rely on it) |
| `-ignoreCommandLineTxt` | Implies the game reads extra args from a **`commandline.txt`** | V-local strings (`commandline.txt` present). Location U (likely next to the exe). Useful when the launch path cannot pass args |
| `-modiologverbose` | Verbose mod.io logging | V-local string |
| Skip intro / load a save by CLI | No dedicated flag found. Saves load from script: `theGame.LoadLastGameInit()` / `LoadGameInit(SSavegameInfo, bool)` + `ListSavedGames()` | V-local: `content0/scripts/game/commonGame.ws:89-106` |

**Debug console**
- WitcherOnline (Remastered docs): add `DBGConsoleOn=true` to `bin\config\base\general.ini`, then open the console with the
  backtick key. V-src: [In-Game Debug Console](https://rejuvenate.gitbook.io/witcheronline/general-information/commands/in-game-debug-console).
- Local `general.ini` contains only `[General] ConfigVersion=7` (V-local). The `DBGConsoleOn` string exists in the exe (V-local).
- `hud.ini` already has `ConsoleModule=true` (V-local).
- Alternative: `[General] DBGConsoleOn=true` in `Documents/The Witcher 3/dx12user.settings`. Community reports say the game
  may rewrite the file and drop the key (V-src community, [Nexus thread](https://forums.nexusmods.com/topic/13123983-debug-console-with-v404)). U on 5.02.
- Note: editing `general.ini` modifies a game file. A Steam "verify files" or a game update reverts it. Back it up first.
- Settings file locations:

| Platform | Path |
|---|---|
| Windows | `%USERPROFILE%\Documents\The Witcher 3\` (OneDrive may redirect Documents, U) |
| Proton (Steam) | `compatdata/292030/pfx/drive_c/users/steamuser/Documents/The Witcher 3/` (V-local) |
| Heroic/umu | `<prefix>/drive_c/users/steamuser/Documents/The Witcher 3/` (U) |
| CrossOver | see §1.5 |

---

## 3. Mod loading on Remastered

- **Launcher toggle:** REDlauncher keeps `[UserGameModsEnabled] 0\witcher3=true` (V-local, already on) and logs
  `mods-mode parameter 'not passed'` / `GogModsMode=no` (V-local). `REDprelauncher.exe` also reads `UserGameModsEnabled`
  (V-local string). With `--launcher-skip`, loose mods in `<game>/mods` load (**V-local 2026-12-13**: `W3C-BUILD` from `mods/modWitcher3Coop`).
- **In-game flag:** `dx12user.settings [ContentManager/Mods] Enabled=true`, `MaxNameLength=64` (V-local). The `AreModsEnabled`
  string and the message "Mod management is disabled and mod collection is locked" are in the exe (V-local). Keep `Enabled=true`.
  Folder names must stay ≤ 64 characters (`modWitcher3Coop` is fine).
- **mod.io integration:** Remastered has a built-in mod.io client (V-local strings: `disableModio`, `modsList`, `mods_enabled`).
  The in-game Mods screen only browses mod.io and does not manage local mods (V-src: [v1ld gist](https://gist.github.com/v1ld/2b9bad413bc7fc3d1c453a58ea7c153e)).
- **Local mods:** `<game>/mods/<modName>/content/scripts/**.ws` are compiled by the game at launch. Changed scripts are
  recompiled automatically and there is no cache to delete (V-src gist). The exe contains `\mods\`, `\content\scripts\`,
  `precompiled.rsblob` and `-forcescriptcompilation` (V-local).
- **Load order / priority:** `Documents/The Witcher 3/mods.settings`, one section per mod with `Enabled=` and `Priority=`.
  The lower Priority number wins when two mods ship the same vanilla file (V-src gist and the [Nexus 5.02 thread](https://forums.nexusmods.com/topic/13549987-witcher-3-%E2%80%94-502-mod-compatibility-findings-and-solutions/), community). The file is created on first launch with mods (U).
  **Check disabled entries.** The game can disable mods by itself.
- **5.02 auto-disable:** since 5.02, outdated or failing mods are **disabled with a warning instead of a compile-error crash**
  (V-src: [TechTimes on 5.02 patch notes](https://www.techtimes.com/articles/331666/20261127/witcher-3-remastered-patch-502-fixes-mod-installs-that-emptied-geralts-inventory.htm)).
  WitcherOnline recommends "Script Compilation Window Restored" ([Nexus 15972](https://www.nexusmods.com/witcher3/mods/15972)) "to see more script
  compilation errors and not have mods automatically disabled on startup" (V-src). **Consequence for testing:** a
  successful launch does **not** mean our mod loaded. Every test must assert a build-marker log line from our scripts.
- **Compile errors:** the exe contains `Script compilation error`, `Retry Script Compilation`, `ScriptPopupWindow` and
  `Compiling scripts (parsing file %i/%i)...` (V-local). Errors show in a popup (pre-5.02) or as a warning plus auto-disable (5.02).
  The game's compile log names the file. Whether it goes to `scriptslog.txt` is U.
- **Offline compile check without the game:** REDkit `wcc_lite compilescripts <vanilla+mods> -out=<dir>`, run under Proton with
  `protontricks-launch --appid 292030 ./wcc_lite.exe ...`. It needs `..\gameconf.cfg` relative to the cwd. To suppress the EULA dialog, set
  `HKCU\Software\CD Projekt Red\Mod Tools\1.0\DoNotShowEula=1` (V-src gist). **This is the best CI-able script check.**
- **Do not test in the launch that compiled the scripts:** launch, compile, quit, relaunch, then test. Item values can be
  missing otherwise (V-src gist, community).
- Mod-related scripts constraints (wrap/replace rules, natives): see `docs/re/witcherscript-api.md`.
- WitcherOnline layout for reference: `bin/x64_dx12/WitcherOnlineClient.asi` + `dinput8.dll`, config `bin/WitcherOnline/config.xml`,
  and a requirement for **v5.02** (V-src: [Getting Started](https://rejuvenate.gitbook.io/witcheronline/guides/getting-started)). Our local
  build's patch label (5.00/5.01/5.02) cannot be read from FileVersion `5.0.17.31492`. Check the main menu version string (U).

---

## 4. Logs and crash artefacts

| Artefact | Location | Status |
|---|---|---|
| Script log `scriptslog.txt` (`LogChannel(...)` output) | Default: `Documents/The Witcher 3/scriptslog.txt` when started with `-debugscripts`. Remastered adds `[Scripts] DebugScriptsLogDir=` (set to redirect) and `DebugScriptsForceFlush=true` (unbuffered, good for tailing) | String `scriptslog.txt` + settings keys V-local. Default dir U |
| Engine breadcrumbs | `breadcrumbs.log` (dir U, probably Documents or AppData) | V-local string |
| Crash info | `AppData/Roaming/The Witcher 3/CrashInfo.json`: only the last crash. `Data.postMortem.{crashVisitId, crashVersion, crashPatch, timeCrash (UTC), sessionLength, isOom, location{locationName, region, X, Y, Z}}`. `crashVisitId` identifies the player: never in a report | VERIFIED 2026-12-17 (Proton prefix, 6 crashes; earlier "0 bytes" was before the first crash) |
| Crash report queue | `AppData/Local/REDEngine/ReportQueue/Witcher3_<UTC yyyymmdd_hhmmssmmm>/` per crash: `Witcher3.dmp` (0.4 to 1.3 MB), `sysinfo.json` (disks, CPU, RAM, GPU, locale), `version.txt` (Build 5.0.1145604), `integrity.json`, `.ready` and **a copy of the loaded save** (a private file: never in a report). Sent by `bin/x64_dx12/crashreporter/CrashReporter.exe`; entries are kept 7 days ("Storage period is set to 7 days") | VERIFIED 2026-12-17 |
| GPU crash dumps | `AppData/Local/REDEngine/GPUCrashDumps/Witcher3_<...>/`: exist, empty in all 6 crashes | VERIFIED 2026-12-17 |
| Crash reporter log | `AppData/Local/REDEngine/CrashReporter.log`: holds the ClientId (from `CrashClientId.txt`) and paths: never in a report | VERIFIED 2026-12-17 |
| Crash reporter after a crash | `bin/x64_dx12/crashreporter/CrashReporter.exe` starts after the game dies and shows a dialog ("The Witcher 3 crashed", Send report / Don't send, plus a Jira repro field). Until it is answered or stopped, Steam's reaper for app 292030 stays alive and every later `-applaunch` ends in `WaitingPrevProcess` → `Completed` without a game (console_log.txt). Its command line starts with its Windows path. Stopping it (SIGTERM) sends nothing and frees the launch. `tools/test/ingame.sh` does that | VERIFIED 2026-12-18 |
| Crash artefacts on Windows | `%LOCALAPPDATA%\REDEngine\ReportQueue`, `%APPDATA%\The Witcher 3\CrashInfo.json`: inferred from the prefix, same layout expected. Check with `dir` after a crash on real Windows | UNKNOWN |
| Known engine crashes at fixture load | Two signatures in `witcher3.exe` itself, on a worker thread, in the first ~20-50 s after the fixture save loads (before the second player joins): access violation at `witcher3.exe+0x1efb491` (stack +0x1d335e4, +0x1c2b82d; a variant at +0x1f1d509 via +0x1efb0fe) and at `witcher3.exe+0x1f2f6b4` (read of 0xf8, stack +0x1efb66e, +0x1d1c15c). No frame of our ASI, WitcherNativeBridge or dinput8 on the faulting thread or the main thread; seen with mod 0.1.0, 0.7.0 and 0.16.0 in ghost_run, ghost_gallop and mob_ghoul, about 4 in 1800 runs; 10 reruns of ghost_run and ghost_gallop on 0.16.0 all passed. `CrashInfo.json` names the player's spot ("near woesong_bridge", prolog_village). Cause inside the engine: UNKNOWN (maybe the harness teleport while the world still streams) | VERIFIED 2026-12-18 (minidumps, exception record and stacks) |
| Crash times | Crash folder names are UTC, our plugin log uses local time (`client/log.c`). The plugin logs nothing at process exit (DllMain handles ATTACH only), so a crash shows as a log that stops | VERIFIED 2026-12-17 (code) |
| Prelauncher / launcher | `AppData/Local/Programs/CD Projekt Red/REDlauncher/logs/REDprelauncher.log`, `REDlauncher.log` | V-local |
| ASI loader | `[GlobalSets] DebugLog=1` in `dinput8.ini` (or `global.ini`) → `dinput8.log` next to the loader. Also has a `CrashDumps` folder option | V-src: [Ultimate-ASI-Loader README](https://github.com/ThirteenAG/Ultimate-ASI-Loader) |
| Our ASI plugin | Our own file log, e.g. `bin/x64_dx12/witcher3-coop.log` (we control this) | design |
| WitcherNativeBridge | README says nothing about logs | V-src: [repo](https://github.com/rejuvenate7/WitcherNativeBridge) |
| Proton | `${PROTON_LOG_DIR:-$HOME}/steam-292030.log` with `PROTON_LOG=1` (not present on the dev machine unless set); `linux.sh report` appends its last 200 lines | V-src Proton README |
| Game screenshots | `bin/screenshots/` exists (empty). Exe has `screenshots\take%i\frame0000.png` | V-local |

On Proton, every Windows path above is under `compatdata/292030/pfx/drive_c/users/steamuser/`. Tail the script log from
the host: `tail -F ".../Documents/The Witcher 3/scriptslog.txt"`.

---

## 5. Test automation feasibility

| Step | Approach | Feasibility |
|---|---|---|
| Start | Wrapper launch option + `steam -applaunch 292030` (Steam), or `umu-run` (GOG / copied prefix). Args `--launcher-skip -debugscripts -silentcrash -noninteractivecrash` | High (flag effects U) |
| Skip menus, load save | **Script-side, V-local:** `theGame.LoadLastGameInit()` from a `CR4Game.OnTick` wrap ~12 s after `OnEnteredMainMenu` loads the newest save (witcherscript-api.md §1.7). The intro movies play on every launch (~3 min) unless skipped (Space via uinput; `tools/test/ingame.sh` does it until the main menu); no flag found. The first load of the dev save shows a tutorial popup that pauses the world until Enter | High |
| Pick save | Copy a fixture `.sav` (+ `.png`, `.json` sidecar) into `gamesaves/` before the run. **Disable Steam Cloud for 292030 on the test account**, or Cloud may overwrite fixtures | High |
| Run scenario | Script state machine driven by a test-mode flag. The flag comes from an env var or file read by our ASI and exposed through the native bridge, or from `-scriptdefines=` if it works (U) | High |
| Assert | log lines defined in [test-automation.md](../test-automation.md#log-contract) → `scriptslog.txt`; ASI log; relay-server logs (Docker) | High |
| Quit | `theGame.RequestExit()` (`commonGame.ws:138`) or `ExitGame()` (`engine/game.ws:46`). Watchdog: `timeout` in the harness, then `kill` | High |
| Compile-only check | `wcc_lite compilescripts` (V-src) or `witcher3.exe -verifyscriptsandexit` (U) | High / U |
| Input injection | Not needed if the scenario is script-driven. **V-local (2026-12-13):** `/dev/uinput` is writable by the desktop user (ACL), so a stdlib-only Python virtual keyboard reaches the focused game, also with the owner on RDP. Keys that worked: Space skips the intro movies, Enter closes tutorial popups (Esc does not always), W/A/S/D move, LCtrl toggles walk, LShift sprints, Esc opens the pause menu. Input is global: it goes to whatever window has focus | Medium, spikes only |
| Screenshots | Script `theGame.TakeScreenshot()` (`r4Game.ws:316`, writes `bin/screenshots`?, U). gamescope `Super+S` (V-local help). `spectacle -b -n -o file.png` (KDE) / `import -window root` (X11 only) | Medium |
| Two instances, one machine | Steam refuses a second launch of the same appid. The exe has `Game is already running.` and a `Global\PH71828182845_%x` mutex (V-local). Named mutexes are per wineserver, so **instance 2 in a separate prefix** (umu-run, copied prefix) avoids the mutex. Whether the Steam API accepts a second process for 292030 is **U**. GOG copy has no DRM, which makes this easier. iGPU 780M: two DX12 instances at 720p/low is the realistic ceiling (U) | Medium, verify early |
| Headless / CI | Needs a real GPU + Vulkan (vkd3d-proton), the Steam client logged in (Steam copy) and a Steam license. GitHub-hosted runners: not feasible. **Self-hosted runner on the dev machine:** feasible as a user service in the logged-in session, running the game under `gamescope --backend headless -w 1280 -h 720 -- <launch>` (V-local: backend exists; game under headless is U). Lavapipe (CPU Vulkan) is not realistic for DX12 | Medium |

The chosen harness design is in [test-automation.md](../test-automation.md).

---

## 6. Steam Deck specifics

- **Performance target:** CDPR reportedly targets 800p / 30 fps, no RT, FSR Performance. Reviews report about 40–60 fps on
  the default preset (V-src low-authority: [gamingonsteam](https://gamingonsteam.com/2026/09/29/the-witcher-3-remastered-on-steam-deck-performance-and-settings/), [games.gg](https://games.gg/news/witcher-3-remastered-steam-deck-confirmed/)).
  Deck Verified status for the Remastered build is disputed (U). Budget: the co-op ASI + scripts must not cost more than a few ms/frame at 30 fps.
- **Desktop Mode vs Game Mode:** develop and deploy in Desktop Mode (KDE, terminal, protontricks, file access). Run
  acceptance tests in **Game Mode**, because that is how players run it: gamescope, Steam Input, the performance overlay. Launch
  options and prefix overrides are shared between modes.
- **Where to put mods:** the same as desktop, in `<library>/steamapps/common/The Witcher 3/mods/...` and `bin/x64_dx12/`.
  Plus the `dinput8` override in that library's `compatdata/292030` prefix.
- **SSH for logs:** in Desktop Mode run `passwd` (set the deck user's password), then `sudo systemctl enable --now sshd`.
  Then `rsync deck@steamdeck:"~/.local/share/Steam/steamapps/compatdata/292030/pfx/drive_c/users/steamuser/Documents/The Witcher 3/scriptslog.txt" .`
  (standard SteamOS/Arch; exact steps U per SteamOS version). sshd keeps running in Game Mode.
- Deck as the **second co-op client** is the cheapest way to get two real instances (it avoids the same-machine issues in §5).
- **Launch as a library start does it** (V-local, 2026-12-19, desktop Linux, 0.25.0): after `launcher-cli install` and
  `launcher-cli password --random`, `steam -applaunch 292030 --launcher-skip` (no `-debugscripts`) loads the plugin
  (`witcher3-coop 0.25.0 loaded`, `exe ok`, `bridge ok`), takes the session from the ini and joins the public relay
  (`joined p=1`), and the game reaches the main menu with no script error. Without `-debugscripts` the game writes no
  `scriptslog.txt`; `bin/x64_dx12/witcher3-coop.log` is written either way. So Game Mode needs no step beyond the
  Desktop Mode install; without `--launcher-skip` REDlauncher shows first and needs its Play button. Game Mode itself
  (gamescope, Steam Input) and the GTK window on SteamOS (it links `libgtk-3` and `libjson-glib-1.0`): see the next point.
- **Game Mode on a Deck** (V-local, 2026-12-19, SteamOS 3.9.8, 0.25.1): the release zip unpacked in `~`, `launcher-cli
  install` and `password` over SSH, then a library start in Game Mode with empty launch options: REDlauncher, then
  `witcher3.exe -runningOnSteamDeck ...`, the plugin loads (`exe ok`, `bridge ok`) and joins the public relay with the
  ini session. The GTK window runs on SteamOS Desktop Mode (both libraries present) and fits 1280x800. Two traps seen:
  Steam pauses a game update when the disk is short (`content_log.txt`: "Not enough disk space"), so the old exe stays
  and the plugin is inert; and a launch option that loads `lsfg-vk` (Lossless Scaling frame generation) kills the game
  before the plugin loads when its `Lossless.dll` is newer than the layer ("Shader not found ... Is Lossless Scaling
  up to date?" in `console-linux.txt`). Neither is the mod's.

---

## 7. Audio inside witcher3.exe (M9 voice spike S1, 2026-12-18)

Dev machine: CachyOS, PipeWire 1.6.12 (PulseAudio server), Steam Proton, the game in `white-orchard` (`voice_probe`
scenario, a probe thread in the plugin, local branch `spike/voice`, never merged). Logs: `test-results/20261218_210140-voice_probe`,
`20261218_2114*` and `20261218_2124*` (`witcher3-coop.log`, lines `voice-probe:`).

| Question | Status | Evidence |
|---|---|---|
| S1a: Opus 1.6.1 builds with zig 0.17.1 | **V-local** | `opus-1.6.1.tar.gz` from downloads.xiph.org, 10 472 813 bytes, sha256 `6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1` (the value opus-codec.org/downloads lists). License: `COPYING`, BSD-3-Clause (Xiph.Org and others), MIT-compatible; a binary release must reproduce the notice. The 137 files of `CELT_SOURCES`, `SILK_SOURCES`, `SILK_SOURCES_FLOAT`, `OPUS_SOURCES`, `OPUS_SOURCES_FLOAT` (no `dnn/` path) compile with `-O2 -DOPUS_BUILD -DUSE_ALLOCA -DHAVE_LRINTF -Iinclude -Icelt -Isilk -Isilk/float -Isrc` for `x86_64-windows-gnu` and `x86_64-linux-musl` with no warning. 16 jobs in parallel: about 1.9 s (windows) and 2.0 s (linux) with a cold zig cache, 0.2-0.3 s warm. `libopus.a` 2.9 MB (windows), 2.6 MB (linux). The plugin grows from 340 KB to 758 KB. `opus_get_version_string()` says `libopus unknown` unless `PACKAGE_VERSION` is defined. |
| S1b: waveIn 48 kHz mono 16-bit through `WAVE_MAPPER` | **V-local** (open, delivery, format); speech from a real microphone **U** (no microphone on the dev machine) | `waveInGetNumDevs` = 4: `Microphone (PulseAudio Input)` (the default), `Microphone (Monitor of Radeon H...` (HDMI output monitor), `Microphone (Ryzen HD Audio Cont...` (analog input), `Microphone (Monitor of Ryzen HD...`, each 2 channels, formats 0x000fffff. `waveInOpen` returns 0 in 17-29 ms, `CALLBACK_EVENT` buffers of 40 ms arrive from 40-52 ms after `waveInStart`, 48 000 samples a second, `waveInClose` 0. The format conversion is right: the HDMI monitor (the game's own sound) gives smooth samples, peak about 1 500 and rms about 370, and the idle analog-output monitor exact zeros. The default device and the analog input give full-scale noise (peak 32 768, rms about 20 000): its active port is `analog-input-internal-mic` (availability unknown, no microphone on this desktop) at 100 % volume over a base volume of -60 dB, so +60 dB of gain on an open input; not a Wine fault. What a denied Windows microphone permission does: **U** (needs a Windows tester). |
| S1c: `xaudio2_9.dll` from our thread | **V-local** (progress; audibility not checked) | `CoInitializeEx` 0 (MTA), `LoadLibraryA("xaudio2_9.dll")` loads `C:\windows\system32\xaudio2_9.dll` (Wine builtin, FAudio), `XAudio2Create` 0, mastering voice 0 with 2 channels at 48 kHz in 13-18 ms. A mono 48 kHz source voice with a 1 s tone: `SetOutputMatrix` 1x2 0, submit 0, start 0; 500 ms later 24 000 samples played and 1 buffer queued, the buffer is done after 1.0-1.05 s. After `XAUDIO2_END_OF_STREAM` `SamplesPlayed` reads 0 again (it counts from the last end of stream), so read it before the end. The game's own audio goes to the HDMI sink (`alsa_output...hdmi-stereo`, RUNNING) as three `The Witcher 3` streams. |
| S1e: free push-to-talk key | **V-local** | Neither the shipped bindings (`bin/config/r4game/legacy/base/input_qwerty.ini`, `input_qwertz.ini`, `input_azerty.ini`, `override_input_switch2.ini`) nor the player's `Documents/The Witcher 3/input.settings` bind `IK_CapsLock`, `IK_Mouse4`, `IK_Mouse5`, `IK_Pause`, `IK_Insert`, `IK_End`, `IK_PageUp`, `IK_F8`, `IK_F10`, `IK_F11`, `IK_F12` (F12 is Steam's screenshot key). Bound: V (HighlightObjective, TrackQuest), B (Bestiary), T (DrinkPotion3), N (Meditation, user file), Z (CameraLock), Home (ToggleHud). |
| S1e: `GetAsyncKeyState` sees keys injected through XTest | **No** on this setup (V-local), cause **U** | XTest (XWayland `:0`) pressed mouse button 8, then Pause, then Insert, 1 s each, while `GetForegroundWindow` was the game's: `GetAsyncKeyState` for `VK_XBUTTON1`, `VK_XBUTTON2`, `VK_PAUSE`, `VK_INSERT` never had bit 15 set in 30 s (two runs). Whether real keys reach it under Proton: **U** (the owner drives the game over RDP; check by hand). Automated tests therefore need a test-only transmit switch, not key injection. |
| S1f: CPU of one encode and 4 decodes per 40 ms frame | **V-local** | In the running game (Proton, this CPU), 10 s of a speech-like signal, 24 kbps VBR, wideband cap, `OPUS_APPLICATION_VOIP`: complexity 5, encode 196-203 us and 4 decodes 102-107 us per frame on average, worst frame 0.56-1.0 ms, about 0.8 % of one core; complexity 9, 169 + 81 us. Packets 109 B average, 135 B max (140 B at complexity 9), below the 160 B cap. Encoder state from `opus_encoder_get_size(1)` and decoder state fit 64 KiB and 32 KiB static buffers. |

## 8. Text input for the session password (M15 spike S1, 2026-12-19)

| Fact | Status |
|---|---|
| The Steam build's `bin/x64_dx12/steam_api64.dll` exports `SteamAPI_SteamUtils_v011` (interface `SteamUtils011`), `SteamAPI_ISteamUtils_ShowGamepadTextInput`, `..._GetEnteredGamepadTextLength`, `..._GetEnteredGamepadTextInput`, `..._DismissGamepadTextInput`, `..._ShowFloatingGamepadTextInput`, `..._DismissFloatingGamepadTextInput`, `..._IsSteamInBigPictureMode`, `SteamAPI_RegisterCallback`, `SteamAPI_RunCallbacks`, `SteamAPI_ManualDispatch_Init` (1064 exports read from the PE export table) | VERIFIED (static) |
| It has no `IsSteamRunningOnSteamDeck` export: the plugin cannot ask whether it runs on a Deck through this DLL | VERIFIED (static) |
| `ShowGamepadTextInput` / `ShowFloatingGamepadTextInput` return false on desktop Steam outside Big Picture (`pw steam text input 0 floating keyboard 0 big picture 0`) | VERIFIED (oisis-pc, 2026-12-20) |
| The Steam text input's dismissed callback (GamepadTextInputDismissed_t, id 714, `SteamAPI_RegisterCallback`; the game calls `SteamAPI_RunCallbacks`) on the Deck or in Big Picture | UNKNOWN: the owner's Deck check |
| Under Proton the game window's procedure gets `WM_KEYDOWN`, `WM_CHAR` (UTF-16, Polish letters included) and `WM_INPUT` for keys sent with `SendInput`; swallowed there while typing, the map, inventory and journal keys and Esc do not reach the game, and no menu opens; the Argon2id hash on its own thread takes about 220 ms (pw_input PASS, 2026-12-20). The same with real keys from a uinput keyboard (Linux layout `pl`, Polish letters with AltGr) into the focused game window: PASS, same text and code (one probe run, 2026-12-20) | VERIFIED (SendInput and uinput) |
| A second launch on the same Steam account while it plays on another device: Steam holds `-applaunch` at `LaunchApp waiting for user response to KickingOtherSession` (`<Steam>/logs/console_log.txt`); answering it stops the game on the other device. `tools/test/ingame.sh` stops with exit 2 when it sees that line | VERIFIED (2026-12-19, oisis-pc while the owner played on the Deck) |
| Showing the typed text: `StrChar` above 127 and non-ASCII literals fail, numeric character references work (`witcherscript-api.md`, "Text above ASCII on the screen") | VERIFIED |

## Recommended launch strategy per platform

| Platform | Primary | Fallback |
|---|---|---|
| Linux Steam (dev) | Install with the launcher (`Witcher3Coop` or `out/launcher-cli install`): it sets the prefix override `dinput8=native,builtin` in `user.reg`. Then Play or `tools/launch/linux.sh run` (`steam -applaunch 292030 --launcher-skip -debugscripts`) | Launch option `WINEDLLOVERRIDES="dinput8=n,b" %command% --launcher-skip -debugscripts`, then `steam -applaunch 292030` |
| Linux, 2nd instance / GOG | `umu-run` with a **separate** prefix (copy of the Steam prefix or a fresh one), `WINEDLLOVERRIDES=dinput8=n,b`, exe `bin/x64_dx12/witcher3.exe` + args | Heroic with per-game env and args |
| Steam Deck | Same as Linux Steam (registry override + launch option), deploy over SSH/rsync, test in Game Mode | Desktop Mode + the same launch option |
| Windows Steam | Drop the files in. `steam.exe -applaunch 292030 --launcher-skip -debugscripts`, or Steam launch options `--launcher-skip -debugscripts` | Run `bin\x64_dx12\witcher3.exe -debugscripts` directly with Steam running (+ dev-only `steam_appid.txt` if it relaunches) |
| Windows GOG/Epic | GOG: run `witcher3.exe -debugscripts` directly. Epic: launch args in the Epic launcher | Galaxy custom arguments; `winmm.dll` loader name if dinput8 is blocked |
| macOS | Not supported. If attempted: CrossOver 26.x, D3DMetal, the community 5.0x fix, `dinput8` native override in the bottle | Remote Windows/Linux machine. Cloud streaming services cannot load our mod |

## Open questions to verify on first run

1. ~~Does REDprelauncher forward unknown args with `--launcher-skip`?~~ **Answered (V-local, 2026-12-13)**: yes, see §1.1.
2. ~~Do loose mods load with `--launcher-skip`?~~ **Answered (V-local, 2026-12-13)**: yes. `mods.settings` was not
   created by a launch with one loose mod. Compiling changed scripts rewrites `content/content0/x64.final.redscripts`
   in the game dir (a game-managed cache, not tracked by the install).
3. ~~Where is `scriptslog.txt` written?~~ **Answered (V-local, 2026-12-13)**: `Documents/The Witcher 3/scriptslog.txt` in
   the prefix, with `-debugscripts` and an empty `DebugScriptsLogDir`; lines look like `[W3C] W3C-BUILD 0.1.0`.
4. Does `-verifyscriptsandexit` compile all mods and exit with a usable exit code or log? Does `-forcescriptcompilation` work?
5. Where does the compiled script cache go (`%s.%s.redscripts`, e.g. `x64.final.redscripts`?): `find <game> <pfx> -newer <stamp> -name '*.redscripts*'`.
6. Does `DBGConsoleOn=true` work from `bin/config/base/general.ini` (WitcherOnline docs) and/or `dx12user.settings [General]` on our build?
   Still U: tried both on 2026-12-13, but the owner drives the machine over RDP and the console key does not reach the
   game. Tests therefore never depend on the console (script-driven checks in the log instead).
7. Is a Steam `-applaunch`/`steam://run` launch with args blocked by a confirmation dialog in the current client?
8. Does `dinput8.log` (ASI loader `DebugLog=1`) list both `.asi` files? **Partly answered (V-local, 2026-12-13)**: with the
   `dinput8=native,builtin` override and `--launcher-skip`, Ultimate ASI Loader v10.1.2 loads our `.asi` (plugin log
   `exe ok` 0.3 s after the prelauncher started the game). Without an ini the loader writes no `dinput8.log`.
9. Does the registry `dinput8` override survive a Proton update (`compatdata/292030/version` change)?
10. Do `-windowed -width 1280 -height 720`, `-silentcrash` and `-noninteractivecrash` work, and does the crash dialog stay suppressed?
11. Is there a `commandline.txt` the game reads (next to the exe?) as an alternative way to inject args?
12. Can a second instance run in a separate prefix via `umu-run` while the Steam instance runs (Steam API ownership, `Game is already running.`)?
13. Does the game run under `gamescope --backend headless` (for a self-hosted CI runner)? Does `gamescopectl` offer a screenshot command?
14. Which patch label does the local build show (WitcherOnline requires 5.02; WitcherNativeBridge targets 5.01c, see native-bridge.md)?
15. ~~Does 5.02 auto-disable our mod on a compile error?~~ **Answered (V-local, 2026-12-13)**: yes. With
   `WitcherNativeBridge.asi` removed, `import function W3C_Ping` does not resolve; the game writes
   `[modwitcher3coop] Enabled=false` to `Documents/The Witcher 3/mods.settings`, logs nothing about it in
   `scriptslog.txt`, and runs vanilla (intro movie, no crash, no dialog seen). The entry stays after the cause is
   fixed: the mod remains off until the section is deleted. The launcher warns about it.
   Bisecting a compile error (V-local, 2026-12-13, T18): the game writes `Enabled=false` into `mods.settings` about 15 s
   after a Steam launch, so one check is: install one script variant as our mod, launch, wait 60 s for `mods.settings`,
   kill. Only one candidate mod per launch: with several broken mods the disabled list was not a reliable signal, and a
   direct `proton run witcher3.exe` (outside Steam) did not reach the menu.
16. Does Steam Cloud rewrite fixture saves in `gamesaves/`? Decide whether to disable Cloud for the test account.
