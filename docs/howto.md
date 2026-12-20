# How to run witcher3-coop

This guide takes you from the source code to two players in one world. Each step has a Linux / Steam Deck part and a
Windows part. Read [Status](../README.md#status) first: this is a development build, so play on a save you can lose
and back up your saves before you start.

What a player needs: the game with the mod installed and a session code that everybody in the group shares. The
public relay is the default, so a player needs no `witcher3-coop.ini`. The relay and the ini are for running your own
relay: one small server in Docker that every player can reach over UDP, and an ini file on every PC that names it.

Everyone, the relay included, must run the same version: install the release named in the
[CHANGELOG](../CHANGELOG.md). The relay refuses a player of another version.

### Back up your saves

Copy the `gamesaves` folder before you play:

- Linux / Steam Deck (Proton): `~/.local/share/Steam/steamapps/compatdata/292030/pfx/drive_c/users/steamuser/Documents/The Witcher 3/gamesaves`
- Windows: `Documents\The Witcher 3\gamesaves` in your user folder

Steam Cloud syncs this folder: a bad save can overwrite the good copy in the cloud, so switch Steam Cloud off for the
game while you test, or keep a copy outside the folder.

Windows players can follow this path from start to finish: [what you need](#what-you-need) → [get the build](#on-windows) →
[install](#install-on-windows) →
[launch](#launch-on-windows) → [check the logs](#check-that-the-mod-loaded) → [play together](#play-together).
If you also host the relay on Windows, read [Relay on Windows](#relay-on-windows).

## What you need

You need The Witcher 3: Wild Hunt Remastered from Steam, GOG or Epic, on the one build the mod supports. That
build (version and PE timestamp) is listed in [docs/re/native-bridge.md](re/native-bridge.md#target-build). On any
other build the plugin switches itself off (see [Troubleshooting](#the-game-build-is-not-supported)). To check your
copy, if you have Python 3:

```bash
python3 tools/re/exe_check.py "$HOME/.local/share/Steam/steamapps/common/The Witcher 3/bin/x64_dx12/witcher3.exe"
```

It prints the exe version and PE timestamp and checks the byte patterns WitcherNativeBridge needs. Exit code 0 means
the bridge should work.

The VC++ 2015-2022 x64 runtime must be 14.40 or newer, because WitcherNativeBridge crashes the game on an older one
([details](re/native-bridge.md#wnb-202-needs-vc-runtime--1440-verified-2026-12-13-t4)). Both installers check it and
stop with the fix:

- Linux: the runtime lives in the game's Proton prefix. Fix: `protontricks 292030 -q vcrun2022`, run from a desktop
  terminal (the VC++ installer needs a display).
- Windows: install the latest runtime from <https://aka.ms/vs/17/release/vc_redist.x64.exe>.

The installer cannot fetch WitcherNativeBridge, because Nexus needs a login. Download "Witcher
Native Bridge API - Remastered" from [Nexus Mods](https://www.nexusmods.com/witcher3/mods/13743) and save the zip as
`vendor/wnb-<version>.zip` in the repository, with the version from the `wnb` line of
[tools/third_party.txt](../tools/third_party.txt). For the current pin that is `vendor/wnb-2.0.2.zip`. The installer
refuses the file if its sha256 differs from the pin. The Ultimate ASI Loader is downloaded and checked automatically.

Tools per task:

| Task | Needs |
|---|---|
| Build | Linux with bash and Zig (the version is in [CLAUDE.md](../CLAUDE.md#toolchain-and-commands)) |
| Install on Linux or Steam Deck | Steam with Proton, GTK 3 for the window (else `out/launcher-cli`), `curl`; `protontricks` only for the VC++ runtime (Arch: `pacman -S protontricks`; Steam Deck: from Discover) |
| Install on Windows | Windows PowerShell, which comes with Windows |
| Relay | a machine with Docker that all players can reach, normally on a public IPv4 address |

## Build

On Linux, in the repository:

```bash
tools/build.sh
```

Set `ZIG=/path/to/zig` if `zig` is not on your `PATH`. The build replaces `out/` with:

| File | What it is |
|---|---|
| `out/witcher3-coop.asi` | the plugin (Windows DLL, also used under Proton) |
| `out/scripts/` | the mod's scripts, version stamped in |
| `out/config/w3coop.xml` | the Co-op options (Gameplay page of the options menu) |
| `out/relay` | the relay server (static Linux binary) |
| `out/fakeclient`, `out/test/` | developer tools and unit tests, not needed to play |

The version comes from the [VERSION](../VERSION) file. To run the tests: [docs/testing.md](testing.md).

### On Windows

#### Download a release

Testers need read access to the repository. On the repository's Releases page, download
`witcher3-coop-<version>.zip` and `witcher3-coop-<version>.zip.sha256`. In PowerShell, in the download folder,
check that the zip arrived intact. This prints `True` when the hashes match:

```powershell
(Get-FileHash witcher3-coop-<version>.zip).Hash -eq (Get-Content witcher3-coop-<version>.zip.sha256).Split(' ')[0]
```

Unpack the zip, put the WitcherNativeBridge zip into its `vendor\` folder (see
[What you need](#what-you-need)), then continue with [Install on Windows](#install-on-windows). The release has no
WitcherNativeBridge or ASI loader; the installer fetches the loader itself.

#### Build it yourself

`tools/build.sh` is a bash script, and nobody has tried it on Windows. Build on a Linux machine, then copy the whole
repository folder to the Windows PC, with `out/` and `vendor/` in it. The installer reads `out\` and `vendor\` next to
`tools\`. `tools/package.sh` turns a finished build into the release zip.

Building inside WSL with Zig for Linux may work, since the script only needs bash, Zig and standard tools. That is
not verified on Windows yet.

## Run the relay

One player, or a server the group shares, runs the relay. It needs the `out/relay` binary from the build.

### Relay on Linux

Build the image, then start it:

```bash
docker build -f server/Dockerfile -t witcher3-coop-relay out
docker run -d --name witcher3-coop-relay --restart unless-stopped -p 0.0.0.0:40100:40100/udp \
    --cap-drop=ALL --read-only --security-opt=no-new-privileges --memory=64m --pids-limit=16 \
    --log-driver local --log-opt max-size=10m --log-opt max-file=3 --log-opt mode=non-blocking \
    witcher3-coop-relay
```

The flags between the port and the image name are the hardening the tests use as well (`RELAY_HARDENING` in
[tools/test/relay.sh](../tools/test/relay.sh)). If they ever differ, that file is the one that counts.

Check that it runs:

```bash
docker logs -f witcher3-coop-relay
```

You should see `listening 40100`. Each player who joins adds a line such as `join s=1a2b... p=1 203.0.113.7:51234`
(the first 4 hex digits of the session's routing id, never the code; the player id; the player's address). Leaving and
timeouts show as `leave ...` and `timeout ...`.

Options go after the image name: `--max-per-ip N` (players from one source address, default 8) and a port number
(default 40100). For example, `witcher3-coop-relay --max-per-ip 16`.

Network rules:

- Every player must reach UDP port 40100. Open it in the host's firewall or the cloud provider's
  security group. If the relay runs at home, forward UDP 40100 on your router to the relay machine.
- The relay and the plugin speak IPv4 only.
- Use rootful Docker on a bridge network, published on `0.0.0.0`. Then Docker passes every player's real source
  address to the relay, which needs it for the per-address limit. With docker-proxy (loopback, hairpin NAT, IPv6 → IPv4) or
  rootless Docker with its default port driver, every player arrives from one shared address. Then the ninth player on
  the whole relay (default limit 8) gets "no free slot"; raise `--max-per-ip` if you cannot avoid that setup.

To update the relay after a new build, remove the old container and start again:

```bash
docker stop witcher3-coop-relay
docker rm witcher3-coop-relay
docker build -f server/Dockerfile -t witcher3-coop-relay out
# then the docker run command above
```

### Relay on Windows

This is not verified on Windows yet. The simplest option is to run the relay on a Linux machine or a small Linux VPS as
above. All players connect to it the same way, whatever system they play on.

Docker Desktop for Windows can build the image from the same `out\` folder (`out\relay` is a Linux binary, which
Docker Desktop runs in its Linux VM). The `docker build` and `docker run` commands are the same. Docker Desktop forwards
ports through its own proxy, so all players probably arrive from one address, as with docker-proxy above. Watch for
"no free slot" and raise `--max-per-ip` if it shows up.

Windows Firewall has to let UDP 40100 in on the relay PC. One way, in an administrator PowerShell (not tested with the
relay):

```powershell
New-NetFirewallRule -DisplayName "witcher3-coop relay" -Direction Inbound -Protocol UDP -LocalPort 40100 -Action Allow
```

## Install the mod

Close the game first, start the launcher in the unpacked release (`Witcher3Coop.exe` on Windows, `Witcher3Coop` on
Linux and the Steam Deck) and press Install / Update. Its window finds the game, shows what is missing, helps you get
WitcherNativeBridge from Nexus Mods (it opens the page and takes the zip from your Downloads folder or the file you
choose, checking its sha256), and has Install / Update, Uninstall, Play and "Report a problem". The window is in
English or Polish (Polish on a Polish system).

Install:

- checks the VC++ runtime and the sha256 of every third-party archive before it changes anything;
- downloads the Ultimate ASI Loader into `vendor/` if it is not there;
- copies into the game folder:
  - `bin/x64_dx12/dinput8.dll` (the ASI loader)
  - `bin/x64_dx12/WitcherNativeBridge.asi`
  - `bin/x64_dx12/witcher3-coop.asi` (our plugin)
  - `bin/config/r4game/user_config_matrix/pc/w3coop.xml` (the Co-op options)
  - `mods/modWitcher3Coop/content/scripts/` (our scripts)
- moves any file it would overwrite aside as `<file>.w3c-backup`, for example an existing `dinput8.dll`;
- records every file, folder and backup in `witcher3-coop.install` in the game folder. Uninstall works from that file
  alone and puts the backups back. Installs made by the old `tools/install.sh` and `tools/install.ps1` (0.11.0 and
  earlier) use the same file, so the launcher uninstalls them too;
- on Linux, sets `dinput8=native,builtin` in the game's Proton prefix (`user.reg`, the old file kept as
  `user.reg.w3c-backup`), so that Wine loads the ASI loader. Uninstall leaves that setting: without the loader's
  `dinput8.dll` Wine uses its own.

Installing again first uninstalls the old copy, so it never backs up its own files. It also warns when the game has
disabled the mod in `mods.settings` (see [Troubleshooting](#the-mod-does-nothing)). It refuses to run while the game
is running.

### Install on Linux and Steam Deck

A Steam copy and its Proton prefix (`<library>/steamapps/compatdata/292030/pfx`) are found the same way
`tools/launch/linux.sh paths` finds them. Start the game once from Steam before the first install: until then the
prefix does not exist, the runtime check is skipped and the override cannot be set, and the launcher says so. For a
copy outside Steam (Heroic, Lutris), press Browse; the launcher then has no prefix and you set
`WINEDLLOVERRIDES=dinput8=n,b` for the game in that launcher yourself, and start the game there (Play is only for
the Steam copy).

`Witcher3Coop` needs GTK 3, which most desktops have. Whether SteamOS has it is not verified yet. Without it, use the
command line from the unpacked folder:

```bash
out/launcher-cli status              # what was found and what is missing
out/launcher-cli --dry-run install   # show what would change, change nothing
out/launcher-cli install
out/launcher-cli --game "$HOME/Games/The Witcher 3" install   # a copy outside Steam
```

On a Steam Deck, do this in Desktop Mode.

### Install on Windows

A game folder under `Program Files` (GOG's and Epic's defaults) needs administrator rights: the launcher offers to
restart itself as administrator. It looks for the game in this order: Steam (its registry entry and library list), GOG
(the `GOG.com\Games` registry keys that GOG's installers and Galaxy write), Epic (the launcher's manifests in
`%ProgramData%\Epic\EpicGamesLauncher\Data\Manifests`). The first folder that holds `bin\x64_dx12\witcher3.exe` wins.
GOG Galaxy's usual folder is under `C:\Program Files (x86)\GOG Galaxy\Games\`; Epic installs where you told its
launcher to. If you are not sure, find `witcher3.exe`: the game folder is the one that contains its `bin` folder.

`out\launcher-cli.exe` is not in the release zip; a build (`tools/build.sh`) makes it, with the same commands as
`out/launcher-cli` above.

## Use your own relay (optional)

By default the game uses the public relay `w3pvp.oisis.pl` (port 40100), so you can skip this section. To use your own
relay, every player creates a text file `witcher3-coop.ini` in the game's `bin/x64_dx12` folder (next to `witcher3.exe`).
The installer does not create it, and uninstall leaves it in place.

```ini
relay=relay.example.org
port=40100
```

| Key | Value |
|---|---|
| `relay` | The relay's IPv4 address (such as `203.0.113.10`) or full host name with at least one dot (such as `relay.example.org`). `localhost` also works, for a relay on the same PC. No IPv6. Optional: without it the plugin uses the public relay `w3pvp.oisis.pl`. For your own relay, set it to that relay's address. |
| `port` | Optional, 1 to 65535, default 40100. |
| `session` | Optional, exactly 16 hex digits, not all 0. Joins that session at every game start. The launcher's session password writes and removes this line (see "Session password" below); most players leave it to the launcher or use the options page. |

Lines starting with `#` are comments; unknown keys are ignored. A bad value switches networking off and says which key
was wrong in the plugin log (`net off: bad relay`, `bad port` or `bad session`).

On Windows, make sure the file is really called `witcher3-coop.ini` and not `witcher3-coop.ini.txt`: in Notepad,
choose "All files" as the type when you save. A UTF-8 byte order mark and Windows line endings are fine.

Two other names in that folder are for the automated tests: `witcher3-coop.test` and the `test=` key. Do not use them.

## Launch the game

Play in the launcher and the launch scripts start the game with `--launcher-skip -debugscripts`. The first skips the REDlauncher window. The
second makes the game write the script log, which you need to check that the mod loaded. The first start after an
install takes longer while the game compiles the scripts.

### Launch on Linux

Play in `Witcher3Coop` starts the game through Steam (`steam -applaunch 292030 --launcher-skip -debugscripts`, or the
Steam flatpak). Steam starts first if it is not running. The script does the same from a terminal, with Steam
running:

```bash
tools/launch/linux.sh paths     # what was detected: Steam, game, prefix, Documents, override, loader, mod
tools/launch/linux.sh run       # start the game through Steam
tools/launch/linux.sh logs      # follow the script and plugin logs
tools/launch/linux.sh report    # write witcher3-coop-report-<time>.txt to send after a test
```

Without the `dinput8` override that the install sets in the prefix, Wine uses its own `dinput8` and no ASI plugin
loads. `run` warns when the override, the loader or the mod is missing. Extra game arguments go after `run`.
`STEAM_ROOT` overrides where the launcher and the script look for Steam.

The script handles the Steam copy. For GOG or Epic copies under Heroic, Lutris or umu, see
[runtime-and-platforms.md, section 1.3](re/runtime-and-platforms.md#13-linux-gog-and-epic-copies); none of that is
scripted or tested.

### Launch on Steam Deck

Install in Desktop Mode, as on Linux. The override stays in the prefix and also applies in Game Mode. In Desktop Mode
Play in `Witcher3Coop` and `tools/launch/linux.sh run` work as on Linux.

In Game Mode you start the game from the library. To get the same arguments, set the game's launch options in Steam
to `--launcher-skip -debugscripts`. That this loads the mod in Game Mode is not verified on a Deck yet. More:
[runtime-and-platforms.md, section 6](re/runtime-and-platforms.md#6-steam-deck-specifics).

### Launch on Windows

Play in `Witcher3Coop.exe` starts the game the same way as the script below.

Double-click `tools\launch\windows.cmd`. For a Steam copy it starts the game through `steam.exe -applaunch 292030
--launcher-skip -debugscripts`. For any other copy it starts `bin\x64_dx12\witcher3.exe -debugscripts` directly. Windows
loads `dinput8.dll` from the game folder by itself; no override is needed.

From a command prompt:

```bat
tools\launch\windows.cmd paths
tools\launch\windows.cmd run
tools\launch\windows.cmd run -GameDir "D:\Games\The Witcher 3"
tools\launch\windows.cmd logs
tools\launch\windows.cmd report
```

`paths` shows the game folder, the store, the Documents folder and whether the loader and the mod are there. Extra
game arguments go after `run`. `logs` follows only the first log it finds (the script log if it exists). `report` writes
`witcher3-coop-report-<time>.txt` (Linux: in the current folder; Windows: in `Documents\The Witcher 3`, shown in
Explorer; "Report a problem" in the launcher: in `Documents/The Witcher 3`, on Linux the one in the Proton prefix): the plugin and ASI loader logs, the mod's lines of the script
log and `mods.settings`, with the relay address, IPv4 addresses and your user name replaced. The session code is never
logged, and the ini is not included. The report also lists the game's newest crash report folders and the last crash's
time, place and version; the crash dumps and the copy of the save that the game keeps with each crash are never in it.

Starting from Steam, GOG Galaxy or the Epic launcher with the usual Play button is not verified on Windows yet.
Without `-debugscripts` there is no script log either way. If you try it, put `--launcher-skip -debugscripts` in the
store's launch options (Steam: game properties; GOG Galaxy and Epic: the game's manage or settings menu).

### Launch on macOS

`tools/launch/macos.sh paths|setup|unsetup|run|logs` launches the game in a CrossOver bottle (`W3_BOTTLE`, default
`Witcher3`). It is experimental and untested, and the game itself needs community fixes to run there. macOS is not a
supported platform: [runtime-and-platforms.md, section 1.5](re/runtime-and-platforms.md#15-macos).

## Check that the mod loaded

Since patch 5.02 the game does not show an error when a mod's scripts fail to compile. It turns the mod off and runs
the vanilla game. Reaching the main menu does not mean the mod is on, so check the logs.

| Log | Linux / Steam Deck (Proton) | Windows |
|---|---|---|
| Script log `scriptslog.txt` | `<prefix>/drive_c/users/steamuser/Documents/The Witcher 3/` (`linux.sh paths` prints it as `docs`) | `Documents\The Witcher 3\` in your user folder (`windows.cmd paths` prints it) |
| Plugin log `witcher3-coop.log` | `<game>/bin/x64_dx12/` | `<game>\bin\x64_dx12\` |
| Bridge log `WitcherNativeBridge.log` | `<game>/bin/x64_dx12/` | `<game>\bin\x64_dx12\` |
| Mod list `mods.settings` | next to `scriptslog.txt` | next to `scriptslog.txt` |

For a Steam copy on Linux, `<prefix>` is `~/.local/share/Steam/steamapps/compatdata/292030/pfx` and `<game>` is
`~/.local/share/Steam/steamapps/common/The Witcher 3` (or the same paths in another Steam library). If OneDrive moved
your Documents folder on Windows, the game may write there instead; not verified.

A good start, in the plugin log:

| Line | Meaning |
|---|---|
| `witcher3-coop <version> loaded` | the ASI loader loaded the plugin |
| `exe ok` | the game build is the supported one |
| `bridge ok api 2` | the plugin registered its functions with WitcherNativeBridge |
| `config relay=<relay>:<port>, no session: off until one is joined` | the ini was read; waiting for a session from the options page |
| `config relay=<relay>:<port> session=<4 hex digits>...` | the same, with a `session=` from the ini |
| `relay <relay> -> <a.b.c.d>` | the relay's name resolved to this address |
| `joined p=<n>` | the relay accepted you as player `n` |

In the script log, on the main menu:

```
[W3C] W3C-BUILD <version>
[W3C] W3C-PING 41 -> 42
```

`W3C-BUILD` means our scripts compiled and run. `W3C-PING 41 -> 42` means scripts, bridge and plugin talk to each other.

Every log line the mod writes is listed in the
[log contract in docs/test-automation.md](test-automation.md#log-contract).

## Play together

### Who is the host

The relay gives each player the lowest free player id, 1 to 5. The player with the lowest id is the world
authority: time of day, weather and (for now) the wolf packs follow that player's game. In practice the first player
to join is player 1 and the authority. If player 1 leaves, the next lowest id takes over time, weather and monsters.
Nothing else moves over yet (full host migration is milestone M5). Nothing in the game shows who the authority is
apart from the "joined as Player n" message.

### Step by step

1. With your own relay: it runs (`docker logs witcher3-coop-relay` shows `listening 40100`) and every player can reach
   its UDP port. The default public relay needs nothing.
2. Every player has installed the same build, uses the same relay (the default one, or `relay=` in `witcher3-coop.ini`) and starts the game with the launch
   script.
With a session password (below) steps 3 to 5 are not needed: every player sets the same password in the launcher
before **Play**, and the game joins that session at the start.

3. Player 1, the host, loads a save, opens Options → Gameplay (or **Co-op** in the Esc menu) and sets **Co-op: Online**
   to **New session**.
   Close the menu: changes take effect within a second once you are back in the game. A message shows the new code in
   four groups of 4 hex digits, then "Co-op: joined as Player 1".
4. Player 1 sends the 16-digit code to the others over a private channel. Anyone who has the code can join and read
   the session.
5. Every other player loads a save, opens Options → Gameplay, scrolls to the **Co-op:** options at the end, sets **Code
   digit 1** to **Code digit 16** to the code, and sets **Online** to **On**. After closing the menu they see "Co-op:
   joined as Player 2" (3, 4, 5).
6. Meet in the same world area, such as White Orchard. The other player's character appears once you are both there.
   You get "Player n is here" when someone arrives and "Player n left for <place>" when they leave. Time of day and
   weather move to the authority's.

In a session with another player, the world map, the Esc menu, a book you read and the character, alchemy and journal
panels do not pause the game: the world goes on, and your character stands where it is and can be hit. The inventory,
crafting, the glossary (bestiary, encyclopedia, the books tab) and saving still pause.

To leave, set **Online** to **Off**. Changing a code digit while online joins the new code. The page keeps its values
for the next start, in `Documents/The Witcher 3/dx12user.settings`. That file holds the code, so do not share it.

Status messages you may see:

| Message | Meaning |
|---|---|
| Co-op: joined as Player n | in the session as player n |
| Co-op: offline | left the session |
| Co-op: connection lost, reconnecting | the relay stopped answering; the plugin joins again on its own |
| Co-op: relay unreachable, still trying | no answer from the relay at all |
| Co-op: relay address not found, still trying | the `relay=` name does not resolve |
| Co-op: the relay runs another mod version | the relay (or you) runs another version; see [Troubleshooting](#version-mismatch) |
| Co-op: no free slot, retrying | the session already has 5 players, or the relay is full (on your own relay: its per-address limit is reached) |
| Co-op: networking is off, see witcher3-coop.log | the options page cannot go online: the plugin switched networking off, usually a bad key in the ini |
| Co-op: set all 16 code digits (not all 0) or pick New session | Online was set to On without a full code |
| Player n is in the session (, in <place>) | another player is in your session, in your area or in the place named |
| Player n left the session | no word from that player for 30 s: went offline, quit the game or lost the connection (a shorter loading screen says nothing) |
| Co-op: you lead the world now (monsters, time and weather) / Co-op: Player m leads the world now | after "Player n left the session" when that player's game led the world: its monsters went from each game at once (not after the 30 s) and each game's own ones come back soon after, the next player by number leads |
| Co-op: nobody else in this session yet. Everyone needs the same code and relay | a minute in the session alone: if the others are online too, someone has another code or another `relay=` |

### Session password (launcher)

Typing 16 hex digits into the game is slow. The launcher can make the code from a password instead:

1. One player presses **Random password** in the launcher. The password (six words, such as
   `otter-lamp-quartz-ferry-basil-moss`) appears in the box and is set. Send it to the other players privately: a direct
   message, not a public chat or a stream.
2. Every other player types the same password in the box and presses **Set**. Capital letters and spaces inside the
   password count; spaces at the start and end do not. A password of your own can be any length; a short one is easy
   to guess (below).
3. Everybody presses **Play**. The game joins the session at the start: the Co-op options show its code once, and
   **Online** and **New session** work as before, until the next start: while a password is set, every start joins
   its session again. Press **Forget** to go back to codes from the game.

The launcher writes only the code made from the password, as `session=` in `witcher3-coop.ini` (game folder,
`bin/x64_dx12`), and never stores the password. **Forget** removes the line; then the code digits in the game are used
again for new codes. The page may still hold the password's code with **Online** on from this or an earlier launch:
set **Online** to **Off** (or to **New session**) in the game if you do not want to join it again. The status above
the box says whether a password is set.

On the command line (Linux: `out/launcher-cli`; Windows: `out\launcher-cli.exe`):

```bash
out/launcher-cli password            # type the password, then Enter
out/launcher-cli password --random   # prints a new password once and sets it
out/launcher-cli password --forget
```

The password is read from the keyboard, never from the command line, so it does not end up in the shell history.
Making the code takes well under a second (Argon2id with 64 MiB of memory). Everybody with the password is in the
session, so choose a new one when someone leaves the group. A short password made of common words can be guessed
by anyone who sees the relay's traffic or a plugin log (see [docs/protocol-security.md](protocol-security.md), section
2); a **Random password** is far harder to guess. On Windows, `launcher-cli.exe` reads the console in its own code page:
type passwords with letters outside English (ą, ż, é) in the launcher window instead.

### Session password in the game

The password can also be typed in the game, with no launcher step:

1. Open the Esc menu, pick **Co-op**, open the **Co-op** folder and set **Online** to **Type password**. (Picked in
   the main menu, typing starts once a save has loaded.)
2. Close the menu. A message shows the password as you type it, letters such as ą and ż included. While you type,
   keys go only to the password; Alt+F4 still closes the game.
3. **Enter** joins the password's session and puts its code on the options page, as **New session** does. **Esc**
   cancels.

Everyone who types or sets the same password joins the same session, in the game or in the launcher. The game keeps
no copy of the password and writes it to no log or file, but it is on the screen while you type: hide the game when
you stream or record. On a Steam Deck in Game Mode or in Steam Big Picture the plugin
also asks Steam for its text input; whether that opens has not been checked on a Deck yet. A keyboard plugged into the
Deck works as on a PC.

### The session code

Use **New session** in the game, or make a code outside it:

```bash
od -An -N8 -tx8 /dev/urandom | tr -d ' \n'; echo
```

```powershell
$b = [byte[]]::new(8); [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); -join ($b | ForEach-Object { $_.ToString("x2") })
```

A code you type by hand, such as `1111111111111111`, can be guessed. A code from New session or the commands above
cannot.

A code can also go into the ini as `session=` (the launcher's session password writes it). The plugin joins it at every
start, and at the first moment in the game the Co-op options take its code and turn **Online** on, whatever they
had saved; for the rest of that launch the options work as usual. Like any code joined from the options, it may
stay there for later starts. To use codes from the options again, remove the line (**Forget**).

Your positions, looks and hits are encrypted with a key derived from the code. Neither the relay operator nor someone
on the network path can read them or learn the code. They can still see who plays together, when, from which address
and how much traffic flows, and they can disconnect a player. Anyone who knows the code can read the session, including
traffic recorded earlier, so start a **New session** when someone leaves the group. The details are in
[docs/protocol-security.md](protocol-security.md).

### Open worlds (in development)

- **Open world** in the Co-op options lists your session on the relay, so others can join it without the code. Only
  the host can open it (otherwise you see "only the host can open the world" and the toggle goes off). It turns itself off
  when the session changes, when you load a save or travel to another region, and at every start of the game.
- To find one, pick **Refresh list** in **Open worlds** and close the menu: up to 4 open worlds show as messages ("World
  1: ABCD, Velen, 2 players"). Pick **Join world** with that number in **Open worlds** and close the menu. The list goes
  back to "-" once it has acted.
- An open world is public. Its code goes to the relay and to everyone who lists it, and they can read and join the session
  until you start a **New session**, also after you close it to the list. Anyone who joins is a full player and there is
  no kick. Open a world only to people you would give the code to, and join only worlds you were told about: an entry can
  copy another's 4-character tag ([docs/protocol-security.md](protocol-security.md), section 4a).

### Voice chat (in development)

Voice is off by default: nothing records and nothing is sent until you turn it on.

1. Open Options, Gameplay, and in the Co-op options at the end set **Voice** to **Push-to-talk** or **Open mic**.
   **Loopback (test)** plays your own microphone back to you and sends nothing; use it to check that the microphone
   works.
2. Push-to-talk: pick the key in **Voice** (Mouse 4, Mouse 5, Caps Lock, Insert or Pause, none of them bound by the
   game) and hold it while you speak.
3. Open mic: the game shows "Co-op: microphone is open, everyone in the session hears you". Everyone in the session
   hears everything your microphone picks up until you set **Voice** back to Off or to Push-to-talk. Use it only
   with people you want to hear you all the time.
4. Set **Voice volume** (25, 50, 75 or 100 %) for how loud the other players are. Picking a player in **Mute or unmute**
   mutes them, or unmutes them if they were muted; a notice says which, and the list goes back to "-". Mutes are not
   saved: they clear when the session changes or the game starts. When another player takes a muted slot, the mute
   clears with a notice ("Co-op: player N changed, mute cleared"); pick them again to mute the newcomer.
5. Other players are at full volume up to 5 m from you, fade out linearly to silence at 40 m, and are silent in another
   area. Their voice is panned left or right by where they stand relative to your camera.

Push-to-talk and open mic record only while the game window has focus and you are in the game, not in a menu or a
loading screen; the last 200 ms after you release the key are still sent, so a word is not cut off. Opening a menu
or switching away from the game stops recording at once, and open mic starts again about a second after the menu
closes, so a **Voice** change made in the menu applies first. Loopback records even without focus, and sends nothing. On Windows, a denied microphone access ("Let desktop apps
access your microphone" under Privacy settings) leaves you silent; the plugin log then has `voice: mic unavailable`.

Every session member receives all voice; distance only changes the playback volume. Voice is encrypted end to end like
the rest of the session, but the relay can see who talks and when. Talking uses about 53 kbps upload, and each talking
player about 53 kbps download. Every player and the relay need the same version (protocol 32).

### Finding each other (in development)

- In your area the other players show as arrows pointing where they face: on the minimap in their own colour (player 1
  green, 2 blue, 3 yellow, 4 red, 5 violet), at the minimap's edge pointing their way once they are farther than it
  shows; on the world map as the game's own player arrow. On the world map of another area they are a "?" (Player N).
- **Party panel** in the Co-op options (off by default) shows a notice with one line per player, refreshed every 5 s:
  their health, the distance to them (or their area), and how long ago their last update came (more than a second or
  two: a bad connection). The first line has your own round trip to the relay. The panel waits until other notices,
  queued ones too, have had 5 s each on screen, so it never covers one.
- Travel to a player: pick them in **Travel to** (the list goes back to "-"), then leave the menu. In the same world you
  are moved next to them behind a short fade (a loading screen when they are over 100 m away); in another world (White
  Orchard, Velen and Novigrad, Skellige, Kaer Morhen, Toussaint) the game loads that world. The game does not save for
  this travel, unlike fast travel. It is refused in combat, on a horse or a boat, swimming, in a scene, in a duel or
  with a duel challenge open, and where the game blocks fast travel; the notice says why. If there is no safe spot next
  to them, you are put back where you were (in your own world) or stay where the loading put you (in theirs, "could not
  get closer"). Loading a save while travelling cancels the travel.

### Fast travel together and map marks (in development)

- When a player fast travels from a signpost, everyone else in the same world sees "Co-op: player N fast travelled ..."
  with the distance and direction, or the region. Turn on **Follow** in the Co-op options within 60 s (it turns itself
  off again) and leave the menu: you travel to the same signpost the way **Travel to** does, with the same refusals and
  no save. Follow takes the newest offer and uses it up once the travel starts (refused, say on a horse, you can try
  again); an offer you do not follow simply runs out. Their own fast travel still saves their game as usual.
- A mark you put on the world map is sent to the others while **Share map marks** is on (the
  default). They see it on their world map as a notice board pin, "Marked by player N", for 2 minutes, and a notice
  with how far and which way it is. A new mark from the same player replaces the old one; it disappears when that
  player leaves. It is drawn only on the map of the world it was set in, the mod never adds it to their own map pins,
  and nothing about it is saved. Taking your mark off again does not take it off their maps; it runs out after the
  2 minutes. With Share map marks off you neither send marks nor see the others'. There is no minimap marker.

### Shared experience (in development)

- **Shared XP** in the Co-op options is on by default. When the player who leads the world (the lowest player number in
  it) gets a quest reward, every other player near them gets that reward's experience as their own game defines it:
  within 50 m, after at least a minute near them in the last ten minutes. Only experience: no gold, items or
  achievements. A reward co-op already gave you gives no experience again, and one you got yourself while in a session
  is not shared to you later. A quest you finished alone, or before installing the mod, can give its experience once
  more. Shared rewards stop once you are two levels above your level at your first join in the game session. Playing
  as Ciri you get none.
- At your first join in a game session the mod copies your five newest saves (with their pictures) to
  `Documents\The Witcher 3\witcher3-coop-backup\<date_time>`. Until the copy is done no shared or monster kill
  experience is given; if the copy fails (`backup failed` in `witcher3-coop.log`), none is given until you restart the
  game. The mod never deletes these copies: each game session with a join adds one, so remove old
  ones yourself.
- Only quest and contract rewards are shared. Fistfights, gwent, races and freed places are not.
- A refused reward shows one notice per reason and game session ("Co-op: no shared experience for Player n's reward
  (...)"), none when Shared XP is off. The script log has the first three refusals, then one every 5 s.

### Giving gold (in development)

- Pick the amount in **Give gold** (10, 50, 100, 500, 1000 or 5000 crowns) in the Co-op options and leave the menu
  (the list goes back to "-"). The nearest player within 10 m gets it: they see the coins and "Player n
  gave you n crowns", you see "Player n received n crowns". Your game does not save until then. One gift at a time.
- If that player leaves the session first, the gold comes back to you 30 s later ("Gold for player n came back"). If that
  player's game crashes, the gold comes back about 45 s later. Do not load a save while a gift is on its way: the save
  has the gold you had then (release scenario D12 in [release-testing.md](release-testing.md), not passed yet).

### Giving items (in development)

- Turn on **Drop gives** in the Co-op options (off by default). While it is on, dropping an item in your inventory
  gives it to the nearest player within 10 m instead: they see it arrive and "Player n gave you ...", you see "Player n
  received ...". Turn it off to drop items on the ground again. Your game does not save until the gift arrives. One
  gift at a time; a stack goes whole or as the amount you pick.
- The item arrives with its level and its bonuses (the same crafted abilities), and its durability. The exact numbers
  inside each bonus roll again in the receiver's game, inside the range the game gives that item, as for any copy of it
  you could loot. So passing an item back and forth can change its damage or bonus a little each time, up or down.
- Not given (a notice says why, and the item stays): quest items, potions, oils and bombs, unique items, Gwent cards,
  what you have equipped, and items with runes or glyphs, an enchantment or a dye.
- If the other player's game does not know the item (an expansion they do not have), it comes back to you at once. If
  they leave the session first, it comes back 30 s later ("Item for player n came back"). An item that comes back is
  rebuilt like a received one, so its numbers roll again too.

### Duels (in development)

- To duel, stand within 10 m of another player in the same area and turn on **Duel** in the Co-op options (it turns
  itself off again). That challenges the nearest player, who sees "Player n challenges you to a duel" and accepts by
  turning on **Duel** too; turned on during a duel it forfeits, and with your own challenge waiting it cancels it. Ten
  hits on one player end the duel: the loser is knocked out, gets up with the health it had at the start, and nobody
  can save until then. Aard, Igni, Yrden and Axii count as hits too: Aard and Axii stagger the other player, Igni
  shows fire on them without burning their health, Yrden slows them for 2 s when you cast it with them inside its circle, and each counts
  as one hit. Thrown bombs count too: Grapeshot, Dancing Star, Devil's Puffball, Samum, Northern Wind and Dragon's Dream take one
  point when they hit the other player or blow up within 5 m of them (Grapeshot and Samum stagger, Dancing Star shows
  fire, Northern Wind slows for 2 s). Quen does not protect you in a duel (release scenario D11 in [release-testing.md](release-testing.md), not passed yet).

### Monsters (in development)

While the authority is near a pack of common wolves, the other players near it see the authority's wolves in place of
their own, and their hits on them go to the authority. This is meant for testing only: a save made while the
authority's wolves stand in for yours may lose your own pack (release scenario D1 in
[release-testing.md](release-testing.md), not passed yet). Do not save near a wolf pack during a session on a save you
care about.

## Troubleshooting

### The mod does nothing

Check, in this order:

1. No plugin log: the ASI loader did not load. On Linux, run `tools/launch/linux.sh paths`: `override` must
   say `set` and `loader` must say `present`; install again if not (the launcher's status line says the same). On Windows, check that `bin\x64_dx12\dinput8.dll`
   exists. Another mod that brings its own `dinput8.dll` gets backed up as `dinput8.dll.w3c-backup` by our installer.
2. The plugin log ends after `exe mismatch`: see [the game build is not supported](#the-game-build-is-not-supported).
3. `bridge failed: ...` in the plugin log, or the game closes about 2 s after start: WitcherNativeBridge is
   missing or the VC++ runtime is older than 14.40. Install again: it checks both.
4. No `W3C-BUILD` in `scriptslog.txt`. No `scriptslog.txt` at all means the game was started without
   `-debugscripts`; use Play in the launcher or the launch script. With a log but no `W3C-BUILD`, the game has disabled the mod. Open
   `mods.settings` (next to `scriptslog.txt`). If it has a `[modWitcher3Coop]` section (any case) with
   `Enabled=false`, the game turned the mod off after a script compile failure. It stays off even after the cause is
   fixed: delete that section, or the whole file, and start again. The usual cause is a missing bridge (step 3). Other
   script mods that change the same game code can also break compilation: test with no other script mods.
5. `net off: bad relay`, `bad port` or `bad session` in the plugin log: a bad value in `witcher3-coop.ini`. On
   Windows, check for a hidden `.txt` extension.

### The game build is not supported

The plugin log shows `exe mismatch 0x<timestamp>` and `plugin inert`. The game runs, but the plugin does nothing. This
happens after a game patch, or with a different store build. Run `tools/re/exe_check.py` on your `witcher3.exe` and
compare with [the target build](re/native-bridge.md#target-build). The mod has to be updated for the new build; there
is no switch to force it. The mod's scripts call the plugin's functions, so the game will probably also disable the
scripts in `mods.settings` while the plugin is inert. That is expected but not verified; clear that entry once a
matching build is installed.

### Cannot reach the relay

The plugin log shows `relay unreachable, still trying`, or the game says "relay unreachable".

- The relay runs: `docker ps` lists `witcher3-coop-relay` and `docker logs witcher3-coop-relay` shows `listening`.
- The address in `relay=` is the one players can reach: the public IPv4 address for players outside your home, not a
  LAN address. IPv6 does not work.
- UDP 40100 is open in the relay host's firewall or cloud security group, and forwarded on the router if the relay
  runs at home.
- If the relay log shows no `join` line for a player at all, the packets do not arrive: firewall or port forwarding.
- On a player's PC, the plugin only sends outbound UDP. Windows Firewall normally allows that, so the client needs no
  rule. That is not verified on Windows yet; if your firewall blocks outbound traffic, allow UDP to port 40100.
- `relay <name> not resolved, still trying` in the plugin log: the host name does not resolve. Use a full name with a
  dot, or the IPv4 address.

### The game crashes

Run the report (`tools/launch/linux.sh report` on Linux; Windows: `windows.cmd report`) right after the crash and
send that file. On Linux it lists the recent crash reports and the last crash's time, place and version. The crash
dumps stay on your PC. The game's crash folder (`AppData/Local/REDEngine/ReportQueue` in the Proton prefix) also holds
a copy of the save you had loaded, so never post it publicly. Send a dump only when asked, and privately.

### Version mismatch

The game says "Co-op: the relay runs another mod version" and the plugin log shows `rejected version, trying again
every 30 s`. On the public relay, install the release named in the [CHANGELOG](../CHANGELOG.md). If the newest
release is still refused, the relay is being updated: report it. On your own relay: build everything from the
same commit, install the new build on every PC and rebuild and restart the relay (see
[Run the relay](#relay-on-linux)). The plugin joins by itself once the relay matches.

### "No free slot"

The session has 5 players already, or the relay counts more than `--max-per-ip` players (default 8, across all
sessions) from one source address. The second case happens when Docker hides the players' real addresses (docker-proxy,
rootless Docker, probably Docker Desktop). Fix the Docker setup as in [Relay on Linux](#relay-on-linux), or start the
relay with a higher `--max-per-ip`. The plugin keeps retrying and joins when a slot frees up.

### Windows: antivirus or SmartScreen

Not verified on Windows yet. The plugin and the ASI loader are unsigned DLLs (`witcher3-coop.asi`, `dinput8.dll`), and
security software may quarantine them. If `windows.cmd paths` says `loader missing` right after an install, or the
plugin log never appears, check your antivirus quarantine and restore those two files. Do not exclude the whole folder.
SmartScreen may also warn about the `.cmd` files from a downloaded folder.

## Uninstall

Press Uninstall in the launcher (or `out/launcher-cli uninstall`, `--dry-run` first to see what would change). It reads
`witcher3-coop.install`, removes what the install added, puts the `.w3c-backup` files back and removes the folders it
created, if they are empty. The manifest keeps the sha256 of every file the launcher installed: a file that another mod
(ReShade, another ASI loader) or you replaced since then stays where it is; a re-install moves it aside as
`.w3c-backup` like any file it replaces. If the game's original of that file is still in `.w3c-backup`, uninstall and
install stop before changing anything and say so: move either file out of the game folder, then try again.

Not removed: the `dinput8` override in the Proton prefix (to drop it, delete the `"dinput8"="native,builtin"` line under
`[Software\\Wine\\DllOverrides]` in its `user.reg` with the game closed; `user.reg.w3c-backup` is the whole file from
before the install, so restoring it also undoes later changes), your `witcher3-coop.ini`, the Co-op option values in `dx12user.settings`, the `mods.settings`
entry and the game's compiled script cache (`content/content0/x64.final.redscripts`, which the game rebuilds). Delete
the ini by hand if you no longer need it. Saves made with the mod should load without it; release scenario A4 in
[release-testing.md](release-testing.md) checks that.

Stop and remove the relay:

```bash
docker stop witcher3-coop-relay
docker rm witcher3-coop-relay
```
