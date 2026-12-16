# Documentation

| Document | What it is for |
|---|---|
| [howto.md](howto.md) | Players and testers: build, run a relay, install, configure, launch, check the logs, play together, troubleshoot, uninstall (Linux, Steam Deck, Windows) |
| [release-testing.md](release-testing.md) | Manual scenarios testers run before a release, and how to report a failure |
| [testing.md](testing.md) | Test levels 0 to 5 and which ones to run when; the one place for the testing strategy |
| [test-automation.md](test-automation.md) | Automated test environment and scenarios, and the log contract (every log line the mod writes and what it means) |
| [protocol-security.md](protocol-security.md) | Decision record for traffic encryption: threat model, key from the session code, what the relay can see |
| [re/native-bridge.md](re/native-bridge.md) | The supported game build, WitcherNativeBridge (API, VC++ runtime, strings), ASI loading |
| [re/runtime-and-platforms.md](re/runtime-and-platforms.md) | Launching on each platform, game arguments, mod loading on Remastered, log locations, Steam Deck notes |
| [re/witcherscript-api.md](re/witcherscript-api.md) | The vanilla script API a co-op mod needs, with VERIFIED / UNKNOWN status: game lifecycle, player state, puppets, combat, NPCs, quests, dialogs, loot, UI |

Outside `docs/`:

- [../README.md](../README.md): what the mod is and its status.
- [../ROADMAP.md](../ROADMAP.md): milestones and how the team works.
- [../CLAUDE.md](../CLAUDE.md): for developers. Architecture, project rules, toolchain, commands and the feature
  workflow. Start there, then read [testing.md](testing.md).
- [../tools/third_party.txt](../tools/third_party.txt): pinned versions and checksums of the third-party binaries.
