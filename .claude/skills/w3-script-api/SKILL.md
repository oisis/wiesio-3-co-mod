---
name: w3-script-api
description: Find and verify vanilla WitcherScript classes, functions, events and fields of The Witcher 3 before writing or reviewing mod scripts (.ws). Use whenever a script needs a game API (player, entities, combat, quests, facts, dialogs, UI, timers) or when deciding where to hook with @wrapMethod/@addMethod/@addField.
---

# WitcherScript API lookup

Never write a call to a game API from memory. Verify it in the vanilla source first.

1. Read `docs/re/witcherscript-api.md`. If the API is there, use it and cite its file:line.
2. Otherwise grep the vanilla scripts (read-only, never copy them into the repo):
   `<game>/content/content0/scripts`, where `<game>` is the `game` line of `tools/launch/linux.sh paths`
   - Definition: `rg -n "function\s+Name\b|event\s+Name\b|class\s+Name\b" <scripts>`
   - Callers: `rg -n "Name\(" <scripts> | head`
   - DLC scripts may live in other `content/*/scripts` or `dlc/*/content/scripts` folders.
3. Classify what you found:
   - `import function` / `import class` / `import ... function` is native. Callable, but it
     **cannot** be wrapped from a loose script. Hook the nearest script-defined caller instead.
   - Script-defined method: hook with an annotation in our own file under `scripts/`:
     `@wrapMethod(Class) function Name(...)` (call `wrappedMethod(...)`), `@addMethod(Class)`,
     `@addField(Class)`. Avoid `@replaceMethod`: it breaks other mods. Never edit a vanilla file.
   - `latent` functions run only in latent contexts (entry functions, state code).
4. Add each new verified finding to `docs/re/witcherscript-api.md` in the right section,
   with file:line and VERIFIED/INFERRED.
5. Behaviour that only the running game can confirm (timing, tick frequency, what an event
   really fires on): mark it UNKNOWN and add it to that doc's "Open questions".
