# CLAUDE.md: witcher3-coop

Seamless co-op mod (2–5 players, PvP later) for The Witcher 3: Wild Hunt Remastered, PC only
(Steam, GOG and Epic in one session). The global `~/.claude/CLAUDE.md` workflow applies. This file adds
the project rules.

## Architecture

```
witcher3.exe
  ├─ scripts/  WitcherScript (.ws)    co-op logic; host is authoritative for NPCs and quests
  │      │ import function W3C_*      int/float/bool/name only (strings unreliable, see docs/re/native-bridge.md)
  ├─ WitcherNativeBridge.asi          third-party, loaded at runtime, never linked
  └─ client/  ASI plugin (C, zig cc)  UDP transport, packet queues, version check
launcher/  Witcher3Coop[.exe] (C)     Win32 and GTK 3 windows over one portable core: detect, install, play, report
         │ UDP, binary packets
     server/  relay (C, Docker)       sessions, party, forwarding; no game simulation
shared/  protocol.h                   the only protocol definition, compiled by client, server and tools
tools/   build, test, launch, RE helpers
docs/    re/ (verified facts), testing docs
```

## Principles

- **YAGNI.** Build what the current ticket needs. No code, options, abstraction layers or tests "for
  later". An abstraction appears at its second real use, not the first.
- **Single source of truth.** Each fact lives in one place; everything else links to it or is generated from it:

  | Fact | Source |
  |---|---|
  | Wire protocol (packet types, layout, protocol version) | `shared/protocol.h` |
  | Supported exe build (PE timestamp, version) | `docs/re/native-bridge.md` + one constant in `client/exe_build.h` |
  | Bridge byte patterns | `tools/re/exe_check.py` |
  | Pinned third-party binaries (URL, version, sha256) | one manifest (`tools/third_party.txt`) built into the launcher (the only install implementation) |
  | Game script API facts | `docs/re/witcherscript-api.md` |
  | Launch, logs, platform facts | `docs/re/runtime-and-platforms.md` |
  | What to test and when | `docs/testing.md` |
  | Milestones, sprint process | `ROADMAP.md` (backlog: local `docs/tickets.md`) |
  | Feature workflow, review gates | `CLAUDE.md`, "Workflow" |
  | Mod version | one place, read by build, plugin and relay |

- **KISS and DRY.** Boring C, short functions, the smallest diff that solves the ticket. Fix broken
  logic where it is; never layer a workaround on top.
- **Verify, then write.** Never call a game API, engine flag or path from memory: check the vanilla
  scripts, the docs in `docs/re/` or the running game first, and record new findings there with
  VERIFIED / UNKNOWN status.

## Hard rules

1. No CDPR files in the repo: vanilla scripts, game assets and binaries stay in the game folder. Our
   scripts change the game only through annotations (`@wrapMethod`, `@addMethod`, `@addField`) in our own
   files. Never ship a modified vanilla `.ws`; avoid `@replaceMethod`.
2. License is MIT. WitcherOnline is GPL-3.0: read it for ideas, never copy its code or scripts.
3. Third-party binaries (Ultimate ASI Loader, WitcherNativeBridge) are fetched by the launcher (`launcher/core.c`) from
   pinned URLs with sha256 checks. Never commit them.
4. The plugin stays inert on an unknown exe build (PE timestamp check), logs why, and never crashes the game.
5. Native functions are registered with WitcherNativeBridge right at plugin load; later registrations are
   silently lost.
6. Protocol is designed for PvP from day one: a client never decides hits against itself; the host does
   not decide hits against the host.
7. Never touch the user's saves without a backup. Tests use fixture saves and Steam Cloud off.
8. `docs/tickets.md` and `docs/tickets/` are local planning files (gitignored). Never commit them.

## Toolchain and commands

- Zig 0.17.1 (`ZIG` env var or `zig` on `PATH`), target `x86_64-windows-gnu` for the plugin,
  `x86_64-linux-musl` for the relay and the fakeclient. Docker for the relay and for linters
  (`koalaman/shellcheck:stable`, `mcr.microsoft.com/powershell`).
- Game on the dev machine: Steam + Proton, `~/.local/share/Steam/steamapps/common/The Witcher 3`.
- `tools/launch/linux.sh paths|run|logs|report` (Linux, Steam Deck), `tools/launch/windows.cmd`,
  `tools/launch/macos.sh` (CrossOver, experimental).
- Relay image (after `tools/build.sh`): `docker build -f server/Dockerfile -t witcher3-coop-relay out`. Public
  deploy: `docker run -d --name witcher3-coop-relay --restart unless-stopped -p 0.0.0.0:40100:40100/udp`, the flags of
  `RELAY_HARDENING` in `tools/test/relay.sh` (tests run the relay as deployed), then `witcher3-coop-relay`. Rootful
  Docker on a bridge network, published on `0.0.0.0` only: external IPv4 is DNATed with the player's source IP, which
  `--max-per-ip` (default 8) needs. docker-proxy (loopback, hairpin, IPv6 → IPv4) and rootless Docker with its default
  `builtin` port driver make every player share one address; the relay and the plugin are IPv4 only. Loopback tests
  share the gateway address.
- `python3 tools/re/exe_check.py <witcher3.exe>`: does the installed build still match the bridge?
- `tools/build.sh`: builds what has sources into `out/` (plugin, relay, fakeclient, launcher `Witcher3Coop.exe`, `Witcher3Coop` (GTK 3, skipped without its dev files) and `launcher-cli[.exe]`, unit tests, `scripts/` with the version stamped in). `ZIG` env var selects the compiler.
- `tools/test.sh [--net]`: level 0 (build, shellcheck, PowerShell parse) and level 1 (unit tests); `--net` adds level 2.
- `out/launcher-cli [--game DIR] [--dry-run] status|install|uninstall|report|play` (from the release or repo root): installs ASI loader, WitcherNativeBridge, plugin and scripts into the game dir, tracked in `witcher3-coop.install` (backups as `*.w3c-backup`), and on Linux the dinput8 override in the Proton prefix's `user.reg`. The game is found through Steam (`STEAM_ROOT` overrides), GOG and Epic; pins (sha256, url) only in `tools/third_party.txt`, archives in `vendor/`. `W3C_PROC` replaces `/proc` for tests. The windows run the same core.
- `tools/test/ingame.sh <scenario> [timeout_s]`: runs `compile` or `smoke` in the real game (Linux, Steam + Proton); exit 0 PASS, 1 FAIL, 2 timeout or mod not loaded; logs in `test-results/`.

## Testing

What to run and when: `docs/testing.md` (the only source). Log lines tests rely on: `docs/test-automation.md`, "Log contract".

## Workflow (overrides the global ticket workflow where they differ)

One feature = one ticket group = one branch `feature/<name>`. Reviews run in sequence, not in parallel:
the external models only see code that already passed our own review.

1. **Research**: verify facts (vanilla scripts, `docs/re/`, docs, web), record new ones in `docs/re/`.
2. **Analysis**: scope, acceptance criteria, tickets in `docs/tickets.md`. **STOP**: the owner approves.
3. **Implementation**, ticket by ticket. Each ticket: automated tests at its level pass (`docs/testing.md`),
   then a local commit on the feature branch. Local commits are checkpoints; nothing reaches `main` or a
   remote before step 9.
4. **`/code-review <base>..HEAD`** on the whole feature once all its tickets are done and the full
   automated suite passes.
5. **Fix** confirmed findings (verify each one in the code first), as separate commits, tests green.
6. **`/code-review` again** on the same range. Max 2 rounds of steps 4–6; if findings remain, **STOP** and
   show them to the owner.
7. **External review** with the `cross-review` skill: Codex (ChatGPT) and Antigravity (Gemini) on
   `<base>..HEAD`, both in parallel. They see only the diff and changed files, so verify every finding in
   the code: confirmed / rejected (one-line reason) / owner decision.
8. **Fix** confirmed findings as separate commits, tests green. Run step 7 again only if the fixes changed
   behaviour; max 2 rounds.
9. **Hand over** to the owner: one table of all review findings and their status, what is not verified,
   and copy-paste manual test instructions. **STOP**.
10. **Game tests**: automated in-game scenarios (levels 3–4) first, then the owner's manual check. A bug
    found here goes back to step 3. Merge to `main` (and push, once a remote exists) only after the owner's OK.

Trivial changes (typo, docs wording, a few lines without behaviour risk) skip steps 4–8: one `/code-review`
is enough. Never send secrets to external reviewers: `cross-review.sh` refuses a diff that matches secret
patterns; never work around it.

## Project skills

- `w3-script-api`: look up and verify vanilla WitcherScript APIs before using them.
- `w3-run`: launch the game with the mod, follow logs, judge PASS/FAIL.
- `w3-game-update`: after a game patch, check the exe against the bridge patterns.

## Conventions

- C: C11, 4-space indent, `snake_case`, warnings as errors, no dynamic allocation in per-frame paths.
- WitcherScript: tabs, our symbols prefixed `W3C_` (natives) / `W3C` (classes) / `w3c` (exec functions).
- Shell scripts: bash, `set -euo pipefail`, shellcheck-clean. PowerShell for Windows tools.
- Commands handed to the user must work in fish.
