# M5 design proposal: loot, money, townspeople

Status: 2026-12-17. Proposals 1 to 4 accepted (Planowanie, under the owner's delegation; the owner may overturn them).
Proposal 1 is done (T151). It answers the M5 goal in `ROADMAP.md` ("NPCs and loot are the
same for everyone") with the facts from the M5 research sprint: `docs/re/witcherscript-api.md` §5.1 (townspeople),
§8.1 (loot, containers, money), §1.8 and §1.9 (identity).

## What each player had before M5

Every player plays their own save. Containers, gold and the village live in that save; nothing of them crosses the
wire. In combat (M4) the authority's monsters are the real ones and a member sees puppets. Before T151 the puppets had
loot switched off, so when the party killed a wolf, only the authority got its remains.

## Proposal

### 1. Monster loot: each player rolls their own (instanced)

When the authority's monster dies, every member's puppet of it dies too (already the case). Let each puppet drop its own
remains: switch loot back on for puppets, and the game rolls it locally at death (`CBTTaskDropLoot`). The authority
keeps its own roll.

- No new packet is needed, because the death already reaches every member.
- Every player gets loot from a shared fight, and nobody can take loot away from anyone else, which also holds in PvP.
- Loot is per save, so a save never holds items another player took.
- A member who reaches the corpse before the pack is released also gets loot, as with a body found in the world.
- After an authority change the new authority's pack may hold monsters that already died under the old one (M4
  handover); they come with new ids, so killing them again gives loot again. Host migration (below) has to cover it.
- Cost: the party gets more loot in total than one player would.
- Known risk: a corpse the engine removes comes back and is killed again (`w3c_mob.ws`). It must not roll twice. The
  ticket needs a test that a puppet drops loot once.

The alternative is one shared roll that the authority sends and the first taker wins. That needs a new id per remains
(their hash is dynamic, §8.1), a TAKE request with the authority's answer, and the item list on the wire, and in PvP
one player could always take the others' loot. This document does not propose it.

### 2. Containers: keep them per save

Chests, shelves and herbs stay as they are: each player loots their own copy in their own world. A shared container
would need the same container id on every machine (cross-machine hash still UNKNOWN, §1.8 part 2) and the same state in
every save, and it would empty other players' saves behind their backs. Revisit only if testers report it as a problem.

### 3. Money: per player, plus a "give gold" action later

Gold is the `'Crowns'` item in each player's inventory (§8.1). Nothing to sync. If players want to share, a later ticket
adds "give N crowns to player X": the giver removes them, and a packet tells the receiver to add them. The relay forwards
it like other player-to-player packets. This is low priority and needs a protocol bump, so it is not part of the first M5
group.

### 4. Townspeople: do not sync them yet

Around the White Orchard square there are about 55 NPCs within 60 m, 29 of the first 40 of them community villagers
(§5.1). The game can stop one (`CAIDoNothingAction`, also one at work), so making them puppets is possible. What it would
cost:

- an id that matches across machines: villagers have none (the hash is per spawn, and several share template and
  appearance, §5.1);
- a STATE stream for about 50 NPCs per player area;
- schedules and action points that are native, so a stopped villager's work cannot be resumed from script.

What players would notice without sync: a villager in a slightly different spot on each screen, which matters only when
two players talk to the same one. Proposal: leave townspeople local in M5. Sync only the NPCs that take part in play,
which are monsters in combat (done in M4) and dialog or quest NPCs (M6, where it is needed anyway).

### 4a. Identity of dialog and quest NPCs (for M6)

An NPC's hash is new every time it spawns, quest NPCs included (§5.1, T153), so it cannot name an NPC on another
machine. Quest NPCs carry tags of their own (`vesemir`, `prologue_smith`): M6 keys them by their tag, and the
receiver finds the NPC with `GetNPCByTag`. Still to check on two machines: that the tags are the same there (they come
from the templates, so they should be).

### 5. Host migration

Checked on one machine (T157, `host_leave`, 2026-12-17). The world authority is whoever has the lowest id among the
present players (`W3CWorldAuthority`). When it quits (its LEAVE), the members see that within a tick; on a lost
connection they see it after the plugin's 10 s peer timeout. Each member then releases every pack: the puppets go, the
encounter comes back on, and its own wolves are back within 30 s. The next player by id leads the world, and its own
monsters go out as MOBS. Nothing is carried over: what was hurt or killed in the fight starts again from each game's own
state. Since T158, once "Player n left the session" shows (30 s without word from it), the player also sees "Co-op: you lead the world now" (or "Player m leads").

Not done, and the reason for it: a real handover (the new authority takes over the puppets where they are, with their
health and ids) needs the old authority's full state on every member, and the loot keys (proposal 1) depend on the
authority's ids. The release is simple, it is safe and it already works. A handover waits until two-machine tests show
that a reset fight is a real problem.

## First M5 group, if the owner agrees

1. Puppets drop their own loot once (proposal 1), with an in-game scenario.
2. Spike on two machines: are container and villager hashes the same across machines? (Needed only if 2 or 4 changes.)
3. Host migration research.

## Decisions for the owner

- Instanced monster loot (proposal 1) instead of shared loot?
- Containers and townspeople stay local in M5 (proposals 2 and 4)? If yes, the M5 exit criterion "NPCs and loot are the
  same for everyone" needs rewording to "fights and their loot are fair for everyone".
