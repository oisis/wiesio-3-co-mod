# witcher3-coop

A co-op mod for The Witcher 3: Wild Hunt Remastered on PC. Two to five players share one world: you see each
other, travel together and later fight, talk and finish quests together. PvP (invasions and similar) comes
after co-op works.

How to test it: [docs/testers.md](docs/testers.md). Everything else: [docs/howto.md](docs/howto.md).

## Status

The mod is in development. Test builds are on the [Releases](https://github.com/oisis/wiesio-3-co-mod/releases) page
and are marked as pre-releases. A public relay is the default, so a player only installs the mod; running your own
relay is optional ([docs/howto.md](docs/howto.md#run-the-relay)). Every player and the relay need the same version:
install the release named in the [CHANGELOG](CHANGELOG.md). Play on a save you can afford to lose.

What works in the code today:

- Sessions of up to 5 players on a relay. Players join with a 16-digit session code from the Co-op options in the game's
  options. Traffic is encrypted with a key derived from that code ([docs/protocol-security.md](docs/protocol-security.md)).
- Other players appear as characters in your world and move with them: walking, running, sprinting, swimming, riding
  a horse and sailing a boat. They wear the other player's equipment. You get a message when a player arrives in your
  area or leaves it.
- Time of day and weather follow one player, the world authority.
- Duels (0.11.0): turn on **Duel** in the Co-op options to challenge the nearest player. Melee only; ten hits
  knock the loser out.
- Open worlds (M9, in development): a host can turn on **Open world**, and others find it with **Open worlds**,
  **Refresh list**, and join it there with **Join world**, without typing a code. An open world is public: its code goes
  to the relay and to everyone who lists it, and anyone who joins is a full player, with no way to kick them; only a new
  session (**Online**, **New session**) closes it for good. Open a world only to people you would give the code to, and
  join only worlds you were told about (a fake entry can copy a real one's tag).
- Proximity voice chat (M9, in development, off by default): in the Co-op options set **Voice** to Push-to-talk
  (hold the key picked in **Voice**: Mouse 4, Mouse 5, Caps Lock, Insert or Pause) or Open mic. Players hear each
  other at full volume up to 5 m, fading linearly to silence at 40 m, and not at all in another area; the sound is
  panned by where they stand relative to your camera. **Voice volume** (25 to 100 %) and a **Mute or unmute** list
  per player are on the same page; mutes are not saved and clear when the session changes. Open mic sends everything
  your microphone picks up to every member of the session (the game shows a notice at every session change), and
  recording only runs while the game window has focus and no menu is open (loopback, a test mode, records without
  focus and sends nothing). Voice is encrypted end to end like the rest; the relay can see who talks and when.
- Finding each other (M10, in development): partners are a blue dot on the minimap and a pin on the world map; a party
  panel (off by default) lists their health, distance or area and connection; **Travel to** a partner from the Co-op
  page, in the same world or another one, without the autosave of fast travel.
- If the relay runs a different mod version, the game says so and the plugin keeps retrying.
- The plugin checks the game build at startup and stays off on a build it does not know.

In progress (milestones M4, "Fight together", M5, "Shared world", and M6, "Story together", in [ROADMAP.md](ROADMAP.md)):

- Monster puppets. The world authority's wolf packs show up on the other players' screens. When another player hits
  one of those wolves, the hit goes to the authority, which applies the damage the hit deals in that player's game
  (their weapon and skills, the wolf's resistances). A wolf a player hit in the last 30 s gives them its kill XP when
  it dies. Aard, Igni, crossbow bolts and bombs count too: a knockdown, stagger, burning, bleeding or poison that the hit puts
  on the wolf in that player's game is put on the authority's wolf as well, and the other players see a wolf lie down,
  burn, bleed or suffer poison on their screens too. The authority puts one effect of a kind on a wolf every 3 s at most.
  A monster nest one player blows up is blown up in every player's game; only the player who set the bomb gets its XP.
  The authority's monsters attack the other players too (tested with the common wolf and the nest's ghouls): a monster nearer another player than the authority runs
  at that player and bites them for its weapon's damage (their armour and Quen count), at most once per 2.5 s and not
  through a wall; the bitten player sees the bite on their screen.
  Only the common wolf, the ghouls of a nest and the Grapeshot bomb are tested. Keep this away from saves you care about: release scenario D1 in
  [docs/release-testing.md](docs/release-testing.md) (saving while the authority's wolves stand in for yours) has to
  pass before players get monster puppets.
- Death in a session. A player who dies while in a session is knocked out instead: they lie for about 9 s and get up
  where they fell at 30 % health, with no death screen and no loading. A second death within 15 s of getting up, a
  death on a horse, in a boat or in water, and any death outside a session are the game's own (death screen, reload).
  Each player's health and knock-out go to the others with their position.
- Attacks on the other players' screens. A player's sword swing, sign and bomb throw or crossbow shot play on their
  figure in the other players' games: a sword swing, one sign gesture (Yrden's) for every sign, and the bomb throw
  for bombs and bolts. They are only shown: hits still go to the authority as before.
- Loot from shared fights. When a monster of a shared fight dies, every player in range gets their own remains with
  their own loot, once per monster. Chests, herbs and money stay each player's own, in their own save.
- The host's quest progress. The story follows the world authority's game: when its journal changes (a new objective,
  an objective done, a quest completed), the other players get a notice with the quest's and the objective's title in
  their own game language. Their own journal, quests and saves are not changed by it.
- Conversations. When a player talks to someone (or watches a cutscene), the others get "Player 1 is talking to
  <name>", the name of the person standing next to that player in their own game. They do not see the conversation
  itself: it runs in that player's game only.

Not done yet: other NPCs, quests that progress in the other players' saves, dialogs, cutscenes, a knocked-out player shown lying on the others' screens, each sign's and the crossbow's own animation on other
players' screens, full host migration, PvP. The order is in [ROADMAP.md](ROADMAP.md).

The mod has been tested in the game on Linux (Steam + Proton), against the relay and simulated players. The
repository has no record yet of a test between two real game copies, on Windows or on a Steam Deck.

## How it works

- Scripts (WitcherScript, loose `.ws` files) hold the game logic: who the other players are, where they stand, what
  the monsters do.
- A native plugin (`.asi`, written in C) does the networking. Scripts talk to it through
  [WitcherNativeBridge](https://github.com/rejuvenate7/WitcherNativeBridge).
- A relay server (C, runs in Docker) puts players into sessions and forwards their packets. It does not simulate
  the game and cannot read the encrypted game data. The player with the lowest player id in a session (normally the
  first one to join) is the world authority.
- The network layer does not depend on Steam, so Steam, GOG and Epic copies can play together.

## Platforms

| Platform | Status |
|---|---|
| Linux (Steam + Proton) | primary dev platform, tested in the game |
| Windows (Steam, GOG, Epic) | install and launch scripts exist; the installer is tested in a PowerShell container, not yet with a real Windows game |
| Steam Deck | same as Linux; install in Desktop Mode, play in Game Mode (checked with 0.25.1) |
| macOS (CrossOver) | not supported; experimental launch script only |
| Consoles | out of scope: console mods cannot ship native code |

The mod supports one game build, listed in [docs/re/native-bridge.md](docs/re/native-bridge.md#target-build).

## Repository layout

```
client/    ASI plugin (C): UDP transport, session, exe check, bridge to the scripts
launcher/  Witcher3Coop.exe (Windows), Witcher3Coop (Linux): find the game, get WitcherNativeBridge, install, play, report
scripts/   WitcherScript, our own code only (installed as mods/modWitcher3Coop)
server/    relay server and its Dockerfile
shared/    network protocol, the one definition used by client, server and tools
config/    the Co-op options (on the Gameplay page of the game's options menu)
tools/     build, package, install, launch, test and RE helpers; fakeclient (a simulated player)
docs/      how-to, test plans, research notes
.github/   the GitHub Actions workflow: build, tests, release zips
```

## Download

Each release has two files, built by GitHub Actions from a `v*` tag on `main` (the tag must match [VERSION](VERSION)):

- `witcher3-coop-<version>.zip`, the mod for players and relay hosts, Windows and Linux alike;
- `witcher3-coop-<version>.zip.sha256`, its checksum, to check that the download is complete.

The zip has the same folder layout as this repository, so the scripts work from the unpacked folder:

```
Witcher3Coop.exe          the Windows launcher: install, play, report in one window
Witcher3Coop              the same for Linux and Steam Deck (GTK 3)
out/witcher3-coop.asi     the plugin
out/scripts/              the WitcherScript files
out/config/w3coop.xml     the Co-op options (Gameplay page of the options menu)
out/relay                 the relay server (Linux), for server/Dockerfile
out/launcher-cli          the launcher on the Linux command line (status, install, uninstall, report)
server/Dockerfile         builds the relay image from out/
tools/third_party.txt     pinned versions and checksums of the third-party files
tools/launch/             launch scripts for Windows and Linux
vendor/README.txt         where to put WitcherNativeBridge
docs/testers.md, docs/howto.md, docs/release-testing.md, README.md, LICENSE, the Monocypher licence and the Opus licence (`third_party/opus/COPYING`)
```

Two files are not in the zip because we may not ship them. The installer downloads the Ultimate ASI Loader itself.
WitcherNativeBridge needs a Nexus Mods login, so you download it and put it into `vendor/` under the name given in
`vendor/README.txt`. The installers check both against the checksums in `tools/third_party.txt`, back up the game
files they replace and record everything in `witcher3-coop.install`, so an uninstall restores the folder.

Testers: [docs/testers.md](docs/testers.md) is one page from the download to a session on the public relay. The
full guide, with your own relay and every option: [docs/howto.md](docs/howto.md).

To build from source instead: `tools/build.sh` puts the same files into `out/` (Linux, needs Zig), and
`tools/package.sh` turns them into the release zip. Details: [docs/howto.md](docs/howto.md#build).

## Documentation

[docs/README.md](docs/README.md) lists every document. Developers start with [CLAUDE.md](CLAUDE.md) (architecture,
rules, commands) and [docs/testing.md](docs/testing.md).

## Credits

- [WitcherNativeBridge](https://github.com/rejuvenate7/WitcherNativeBridge) (MIT) by rejuvenate7, used at runtime.
- [Witcher Online](https://github.com/rejuvenate7/WitcherOnline) by rejuvenate7, an existing co-op mod we
  studied for ideas. This project uses none of its code.
- [Ultimate ASI Loader](https://github.com/ThirteenAG/Ultimate-ASI-Loader) by ThirteenAG.
- [Monocypher](https://github.com/LoupVaillant/Monocypher) (CC0-1.0 or BSD-2-Clause) by Loup Vaillant and contributors,
  vendored unmodified in `third_party/monocypher` for the encryption.
- [Opus](https://opus-codec.org) 1.6.1 (BSD-3-Clause) by Xiph.Org and contributors, a subset vendored unmodified in
  `third_party/opus` for voice chat.

The Witcher 3 is a trademark of CD PROJEKT S.A. This project is not affiliated with or endorsed by CD PROJEKT RED.

## License

[MIT](LICENSE)
