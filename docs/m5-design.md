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

### 3. Money: per player, plus giving gold (3a)

Gold is the `'Crowns'` item in each player's inventory (§8.1). Nothing to sync. Players who want to share use "give
gold" (3a). The relay forwards it like other player-to-player packets and reads nothing.

### 3a. Giving gold (Group 67, protocol 23)

What the player does. In the Co-op options the player picks `GoldAmount` (10, 50, 100, 500, 1000 or 5000) and switches
`GiveGold`. It is a one-shot toggle, like Duel. It gives the amount to the nearest player within 10 m.

The exchange is an EVENT of kind 7 (GOLD) with two ops. GIVE(id, amount) goes from the giver to the receiver. GOT(id,
amount) goes back.

Giver:
1. Checks that the amount is at most `GetMoney`.
2. Queues GIVE. `W3C_SendEvent` returns the stream key; 0 means not queued, and then nothing is taken.
3. In the same frame it calls `RemoveMoney`, takes a no-save lock and records the pending give: peer, id, amount, key,
   last time the peer was seen.
4. It ends the give on the matching GOT (same peer, id, amount and the stream key the GOT came on, `W3C_EventField(4)`)
   and releases the lock. A GOT that matches nothing is logged and ignored.

Receiver: stores the stream key the GIVE came on (captured with the event when it is popped, `W3C_EventField(4)`, so the
net thread cannot change it in between). It queues GOT every frame until the plugin accepts it; GOT is queued with
`W3C_SendEventOn(from, key, ...)`, only on the gift's own stream: the plugin compares the stream key with the stored one
atomically with the queue. It returns the key when queued (`AddMoney`, a notice) and 0 when not: if the stream key
changed the entry is dropped (`dropped changed`, no gold), else the next frame retries. Applying only
after GOT is queued means a receiver never keeps gold it cannot confirm.

Refund and drop.
- The giver refunds (`AddMoney`, unlock, reason "changed" or "gone") when the stream key changed (`W3C_EventKey`: a new
  membership pair), or when the receiver has not been a member of our session (`W3C_PeerMember` is 0) for 30 s in a row.
  Never on STATE silence alone: a player in an inventory, a map or a loading screen sends no STATEs (its scripts do not
  run) and `W3C_PeerSeq` is 0 after 10 s, but its plugin still pings the relay and it applies the GIVE when it returns;
  a refund then would duplicate the gold. Membership ends only with a LEAVE, which is the relay's word that the member
  is gone (it sends one on an explicit leave and when the member times out, 10 s). Our own leave clears our view of the
  members, so the 30 s rule refunds after our own leave as well ("leave the session to take it back" is true).
- The relay's LEAVE is one unacknowledged packet. If it is lost, the membership generations in the relay's PONG
  (every second, protocol 24, one per player id, 0 = none) end the peer: a present peer whose generation the PONG lists
  as another one or 0, and that was last heard strictly before the PING the PONG answers was sent, is treated as left (with the same left mark as on a LEAVE), so the
  30 s rule counts from then (within about 1-2 s after the relay drops the member). A peer in a menu keeps its generation
  in the PONG, so its quiet STATEs never end it; a peer heard after the PING is kept (the PONG may predate its join).
- The receiver drops its entry only when the giver's stream key changed. There is no time-based drop: while the key is
  the same it retries GOT every frame, and it queues once the giver is alive again. A timeout there left the giver
  waiting for gold the receiver had dropped.
- One entry per sender. A GIVE from a sender that has an entry replaces it if the stored key differs from the current
  one (the old entry is of a dead stream), else it is ignored and logged (`ignored, one pending`, at most one line per
  5 s per sender). So there is no cap: at most 4 entries, and a member can leave only one unwanted gift of at most 5000
  crowns pending per receiver.
- Overflow: an amount above `2147483647 - GetMoney` is dropped (`dropped overflow`) without GOT; the giver keeps
  waiting. Only a cheat reaches it (the limit is 5000 per gift).

Guarantees:
- Lost or repeated packets never duplicate or lose gold. The event channel is exactly-once within a membership pair and
  never replays into a new one.
- The script never resends GIVE. A resend is the only way the script could create a duplicate, so there is none.
- No receiver dedup and no persistence are needed. The giver's no-save lock means a save never holds "taken but
  unconfirmed". After a crash the giver loads a save from before the give and has the gold back.

Accepted windows (documented, not fixed):
- (a) The receiver applied and queued GOT, then the stream changed or it left before GOT reached the giver (about one
  round trip): the giver refunds, the gold exists twice. A refund was chosen over a loss.
- (b) A network outage of either player longer than the relay timeout plus 30 s that ends in a re-join with the same
  token, while the GIVE was unprocessed or the GOT unsent: the stream key stays, membership was gone for 30 s, the giver
  refunds and the receiver still applies.
- (c) Loading an older save, or a save-load while a give is pending (the giver gets the save's gold back): gold given
  stays with the receiver. The pending give lives on in the game (CR4Game survives a load), so a later refund lands on
  top of the loaded purse.
- (d) A modded receiver that never answers keeps the giver waiting and its saves locked until the giver leaves the
  session.
- (e) An on-path attacker that blocks the giver's incoming traffic and forges LEAVEs can cause a duplicate, like
  save-scumming.
- Save-scumming, either side: load an older save to keep gold that was given.
- A receiver that crashes before its next save loses the gold, like any loot.

Cheats. A modded client can always create gold for itself or for others by editing its own inventory or by sending GIVE.
Rule 6 (hits) is not involved. There is no consent: a member can send gold to anyone near; one pending gift per sender
and 5000 per gift bound it.

The relay reads and decides nothing: it forwards the EVENT like any other.

Facts used: `docs/re/witcherscript-api.md` §8.2. Open: what the HUD shows after `AddMoney` (U1), and whether the
no-save lock also blocks the quicksave key (U2).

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
present players (`W3CWorldAuthority`). When it quits (its LEAVE), the members see that within a tick (a lost LEAVE: within about 1-2 s after the relay drops the member,
through the PONG's membership generations); on a lost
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
