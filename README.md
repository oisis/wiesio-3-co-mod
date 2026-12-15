# witcher3-coop

A co-op mod for The Witcher 3: Wild Hunt Remastered on PC. Two to five players share one world: you see each
other, travel together and later fight, talk and finish quests together. PvP (invasions and similar) comes
after co-op works.

The project is in planning and there is no playable build yet. So far the repository has research notes, a
test plan and helper scripts for launching the game.

## How it will work

- Scripts (WitcherScript, loose `.ws` files) hold the game logic: who the other players are, where
  they stand, what NPCs and quests do.
- A native plugin (`.asi`, written in C) does the networking. Scripts talk to it through
  [WitcherNativeBridge](https://github.com/rejuvenate7/WitcherNativeBridge).
- A relay server (C, runs in Docker) puts players into sessions and forwards their packets. It does not
  simulate the game. The party host is authoritative over NPCs and quests.
- The network layer does not depend on Steam, so Steam, GOG and Epic copies can play together.

## Platforms

| Platform | Status |
|---|---|
| Windows (Steam, GOG, Epic) | planned |
| Linux (Proton) | planned, primary dev platform |
| Steam Deck | planned |
| macOS (CrossOver) | not supported; experimental launch script only |
| Consoles | out of scope: console mods cannot ship native code |

The mod targets the current Remastered patch. It checks the game build at startup and stays off on a build
it does not know.

## Repository layout

```
client/    ASI plugin (planned)
scripts/   WitcherScript, our own code only (planned)
server/    relay server and Dockerfile (planned)
shared/    network protocol shared by client and server (planned)
tools/     launch scripts, RE helpers, later build and test scripts
docs/      research notes and test plans
```

## Installing

There are no release packages yet. `tools/build.sh` builds the plugin and the scripts into `out/` (Linux, needs Zig).
The installers copy them into the game folder together with the Ultimate ASI Loader and WitcherNativeBridge. They
check every third-party archive against its pinned sha256 before they change anything, back up files they replace
and record everything in `witcher3-coop.install`, so an uninstall restores the folder.

The ASI loader is downloaded automatically. WitcherNativeBridge needs a Nexus login, so download "Witcher Native
Bridge API - Remastered" 2.0.2 from [Nexus Mods](https://www.nexusmods.com/witcher3/mods/13743) yourself and save
it as `vendor/wnb-2.0.2.zip`.

On Linux and Steam Deck:

```bash
tools/install.sh --dry-run      # show what would change
tools/install.sh                # install
tools/install.sh --uninstall    # restore the game folder
```

On Windows, copy the repository with its `out/` folder to the PC and double-click `tools\install.cmd`, or run
`install.cmd -DryRun` or `install.cmd -Uninstall` from a command prompt. For GOG or Epic, add
`-GameDir "C:\path\to\The Witcher 3"`. The installer also checks that the VC++ 2015–2022 x64 runtime is 14.40 or newer,
which WitcherNativeBridge needs.

## Launching the game with the mod

Each platform has a launch script in `tools/launch/`. The scripts add the arguments the mod needs, warn when
a file is missing and show where the logs are.

On Linux and Steam Deck (Steam + Proton):

```bash
tools/launch/linux.sh paths     # what was detected
tools/launch/linux.sh setup     # once: let Proton load the ASI loader
tools/launch/linux.sh run       # start the game
tools/launch/linux.sh logs      # follow the logs
```

On Windows, double-click `tools\launch\windows.cmd`, or run `windows.cmd paths|run|logs` (extra game arguments go after `run`). For GOG or Epic,
add `-GameDir "C:\path\to\The Witcher 3"`.

On macOS, `tools/launch/macos.sh` launches the game in a CrossOver bottle. It is untested, and the game
itself needs community fixes to run there.

## Joining a session

Everyone who wants to play together writes the same relay address into `bin/x64_dx12/witcher3-coop.ini` in the
game folder. The session code can go there too, or be set in the game:

```ini
relay=203.0.113.10
port=40100
session=<16 hex digits, see below>
```

`relay` is the relay's full host name (such as `relay.example.org`, with at least one dot) or IPv4 address. IPv6
does not work yet. `port` is optional and defaults to 40100. `session` is optional and is
exactly 16 hex digits, not all 0. Anyone who knows the code can join, so share it only with your group. One player makes the
code and sends it to the others.

In the game, the options menu has a Co-op page:

- New session draws a random code, shows it in a notification and on the page, and joins it.
- Code digit 1 to 16 hold the code. A player who got a code picks its 16 digits here.
- Online joins the code on the page when turned on and leaves the session when turned off. Changing a digit while
  online joins the new code.

Changes on the page take effect within a second once you are back in the game. The page keeps its values for the next start, in `Documents/The Witcher 3/dx12user.settings`; that file holds the
code too, so do not share it. Until Online is used, the plugin joins the code from the ini file, and the
page shows that code at the start of the game. The plugin joins the ini's code at every start, before the page takes
over in the game, so once you use the page, remove the `session` line from the ini file. The page does nothing without a `relay` line in the ini file.

To make a code outside the game:

On Linux or macOS:

```bash
od -An -N8 -tx8 /dev/urandom | tr -d ' \n'; echo
```

On Windows (PowerShell):

```powershell
$b = [byte[]]::new(8); [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); -join ($b | ForEach-Object { $_.ToString("x2") })
```

Positions and looks are encrypted with a key derived from the session code, so neither someone on the same network
path nor whoever runs the relay can read them or learn the code. They can still see who plays together, when, from
which IP address, and how much traffic flows, and they can disconnect a player. A relay cannot replay a recording
made before you joined to make a past player appear. Anyone who knows the code can read
the session, including traffic they recorded earlier, so start a New session when someone leaves the group. A code
from New session or the commands above is strong; a code typed by hand, such as `1111111111111111`, can be guessed.
Codes used before version 9 of the protocol went over the network unencrypted: draw a new code after updating. The
details are in [docs/protocol-security.md](docs/protocol-security.md).

If the code is not 16 hex digits, the plugin turns networking off and writes `net off: bad session` to
`bin/x64_dx12/witcher3-coop.log`.

## Documentation

- [ROADMAP.md](ROADMAP.md): milestones and how we work
- [docs/re/native-bridge.md](docs/re/native-bridge.md): the game executable, WitcherNativeBridge, loading ASI plugins
- [docs/re/witcherscript-api.md](docs/re/witcherscript-api.md): the vanilla script API a co-op mod needs
- [docs/re/runtime-and-platforms.md](docs/re/runtime-and-platforms.md): launching, logs and mod loading on every platform
- [docs/testing.md](docs/testing.md): which tests run when
- [docs/test-automation.md](docs/test-automation.md): automated test environment and scenarios
- [docs/release-testing.md](docs/release-testing.md): scenarios for testers before a release

## Credits

- [WitcherNativeBridge](https://github.com/rejuvenate7/WitcherNativeBridge) (MIT) by rejuvenate7, used at runtime.
- [Witcher Online](https://github.com/rejuvenate7/WitcherOnline) by rejuvenate7, an existing co-op mod we
  studied for ideas. This project uses none of its code.
- [Ultimate ASI Loader](https://github.com/ThirteenAG/Ultimate-ASI-Loader) by ThirteenAG.

The Witcher 3 is a trademark of CD PROJEKT S.A. This project is not affiliated with or endorsed by CD PROJEKT RED.

## License

[MIT](LICENSE)
