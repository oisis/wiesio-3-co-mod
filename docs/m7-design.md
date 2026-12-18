# M7 design: duels between players

Status: decided (T173, Sprint 62), after the spike in section 6 and two rounds of review. Implementation: Sprints
63-64.

## 1. Scope

- A duel is opt-in: one player challenges another in the same session, and the duel starts only when the other
  accepts. One duel per player at a time; any number of duels in a session.
- Losing a duel is a knock-out (the M4 `Unconscious` state): the loser gets up again. No death, no loot, no XP, no
  reputation. Health goes back at the end to what it was at the start, and no save is made from the start until that
  is done, so nothing of the duel reaches either save.
- Melee, four signs, Aard, Igni, Yrden and Axii (not Quen, section 8), and six bombs (section 9): the player's light and
  heavy attacks, with a sword or with fists (our action kind 1, `scripts/w3c_action.ws`), sign casts (action kind 2,
  section 8), thrown bombs (action kind 3, section 9) and crossbow bolts (action kind 3, section 10).
- Not in M7: invasions, matchmaking, team fights, duels on horseback, on a boat or in water (they end the duel,
  section 4).

## 2. Who decides a hit (CLAUDE.md rule 6)

Rule 6: a client never decides hits against itself, and the host does not decide hits against the host. The world
authority (W3CWorldAuthority, "the host" below) is the referee of every duel; there are three cases:

| Attacker | Victim | Who sees the hit | Who decides | Who applies |
|---|---|---|---|---|
| member A | member B | A's game (its swing reaches B's puppet) | the host, from A's claim | B's game |
| the host | member B | the host's game | the host | B's game |
| member A | the host | A's game | A (its claim); the host only refuses impossible ones | the host's game |

- The attacker's game decides "my swing reached" by script. The spike (section 6) found that the player's attacks never
  pick a player puppet as their target, so no action on it reaches the `W3DamageManager.ProcessAction` wrap. On each
  of its own melee actions (the 8-bit action counter, which STATE already carries in the flags' bits 16..27 with the
  action kind) the attacker's game checks the duel opponent's puppet as the authority checks a monster's swing at a
  member (T134, `scripts/w3c_mobhit.ws`): within 2.5 m, within 60 degrees of the attacker's heading, and a clear line
  (`W3CMobLineClear`). At most one claim per swing, and the claim names the swing's counter value.
- Defence counts the way the attacker saw it: the attacker's game shows the victim's puppet where its STATEs put it,
  so a dodge that moved the victim out of the swing is a miss there. This favours the attacker by the latency (about
  100-200 ms), the same for every pair. The victim's own game never has a say: its dodge, parry and Quen do not apply
  to a duel hit (section 3), so it cannot dodge by lying.
- The host checks every claim against the STATEs it has, never against the victim's word:
  - both players are in a duel with each other, and neither is down;
  - the swing: the host notes each new melee action in an attacker's STATEs (a change of the counter with kind 1)
    with its arrival time, only while the duel runs. A claim matches a swing noted at most 1 s before it, or one that
    arrives up to 0.5 s after it (a reliable EVENT can overtake the unreliable STATE that carries its swing); each
    noted swing counts once. The counter stays in STATE until the next action, so a lost STATE is made good by the
    next one; a second action within one STATE interval (about 0.1 s) hides the first, which then cannot hit. The
    1 s window keeps the 8-bit counter from matching an old swing after it wraps. At most two claims of an attacker
    wait at a time, and waiting claims are dropped when the duel ends;
  - the attacker's STATE with that swing and the victim's latest STATE are in the same area, at most 4.5 m apart on
    the ground (2.5 m of reach plus 2 m for both moving in the time between two STATEs) and at most 2 m apart in
    height;
  - at most one hit per 0.5 s per attacker.

  A hit against the host passes the same checks; the host cannot add any of its own (a parry, a dodge), which would
  be deciding a hit against itself. What it can do, as the authority, is refuse every claim: a modified host can win
  every duel it is in. This is the trust model of the whole mod (the host runs the world,
  `docs/protocol-security.md` section 1), and a member who does not trust the host does not duel it.
- Damage is the host's, not the attacker's: every accepted hit takes one of the victim's ten duel points, whatever the
  gear. Gear and stats live in each player's save; trusting them would let a modified client claim any number.

## 3. Protocol (one change, VERSION bump)

EVENTs are already addressed to one peer and carry the sender's id (`W3C_SendEvent(to, ...)`, `W3C_EventField(0)`).
One new EVENT kind DUEL (reliable, three ints):

| op (arg 1) | From → to | arg 2 | arg 3 |
|---|---|---|---|
| 1 challenge | player → host, then host → the challenged player | the other player | 0 |
| 2 accept | player → host | the challenger | 0 |
| 3 start | host → both | the opponent | 0 |
| 4 end | host → each player the challenge or duel concerned | the winner, 0 none | the reason |
| 5 forfeit | player → host | the opponent | 0 |
| 6 hit claim | attacker → host | the victim | the action's counter value (bits 0..7) \| the sign << 8 (sections 8 and 9) |
| 7 hit | host → victim | the attacker | the victim's duel points left, 1..9 (bits 0..7) \| the effect << 8 (section 8) |
| 8 cancel | challenger → host | the challenged player | 0 |

- `w3c_event_valid` bounds: op 1..8; a player id 1..5 (0 for "none" only as op 4's winner); op 4's reason one of the
  codes below; op 6's counter 0..255 in bits 0..7 and the sign (`enum w3c_duel_sign`: 0 sword, 1 Aard, 2 Igni, 3 Yrden, 4 Axii, 5..10 the bombs of section 9) in bits 8.. with
  nothing above; op 7's points 1..9 in bits 0..7 and the effect in bits 8.. (0 none, `W3C_EFFECT_BURNING`, `W3C_EFFECT_STAGGER` or `W3C_EFFECT_SLOWDOWN` of `enum w3c_effect`) with
  nothing above; arg 3 = 0 where the table says 0. The tenth hit sends op 4
  (`knockout`) only, no op 7.
- A game takes ops 1, 3, 4 and 7 only from the current authority, and op 7 only for its current opponent; anything else
  is logged and dropped, so a member cannot hurt another member by sending op 7 itself. The host takes ops 1, 2, 5, 6
  and 8 from members only for its own table, and its own requests and notices go through the same code locally,
  without a packet (the relay never delivers to ourselves): the host challenging, accepting, forfeiting, being hit
  and attacking are all cases of the tests in section 7.
- The host sends start and end with a retry next frame while the reliable window is full, as the quest snapshot does
  (T170); a player who never gets them is caught by the ends of section 4 (`quiet`, `left`).
- The victim applies op 7 itself, outside the damage manager: its health is set to its share of the duel points
  (`ForceSetStat(BCS_Vitality, ...)`, 10 % of the maximum per point), and a hit reaction plays if the game allows one
  by script (which call: found at implementation). Decided: if no call plays one without the damage manager, the hit
  shows as the health bar dropping and the attacker's swing animation, and nothing more; a reaction that needs the
  damage manager would bring back the victim's dodge, parry and Quen, which rule 6 keeps out. Armour, dodge, parry and
  Quen do not change it.
- Reasons for op 4 and for refusals (logged like HIT refusals, first three, then once per 5 s): `knockout`, `forfeit`,
  `cancel`, `left`, `distance`, `area`, `mount` (mounted, swimming or sailing), `quiet` (no STATE for 10 s: a loading
  screen), `pack` (a monster pack attacks), `down` (knocked out outside the duel), `busy` (in a duel, or a challenge
  pending), `far` (more than 10 m at a challenge or accept), `lapsed` (no answer in 30 s), `self` (a challenge to
  oneself or to an absent player); for hit claims `no-duel`, `no-swing`, `reach`, `rate`, `down`.
- The host's outbox for DUEL events whose reliable window is full holds 16 entries, at most 4 per player (4 peers):
  a player's fifth entry evicts one of its own (an older hit, then an older challenge notice, then its oldest start or
  end). A member that withholds its acks and repeats requests the host refuses, or starts and forfeits duels with a
  second client of its own, only pushes out its own entries; the starts and ends of the others keep their room.

## 4. The duel's life

1. The trigger is a one-shot "Duel" toggle on the mod's Co-op options page (section 6). What turning it on does depends
   on the player's state, in this order:
   - in a duel: forfeit (op 5);
   - a challenge to me is pending: accept it. The notice named the challenger ("Player 1 challenges you to a duel");
   - my own challenge is pending: cancel it (op 8);
   - otherwise: challenge the nearest present player within 10 m.

   A Duel toggle within 15 s after our own duel ended (any reason) starts nothing (notice, log `toggle ignored`): the
   toggle is read only when the options menu closes, and the duel may have ended meanwhile (`quiet`).

   The host refuses a challenge (op 4 to the challenger, with the reason) when either player is in a duel, has a
   challenge pending (sent or received), is down, is mounted, swimming or sailing, or is under attack by a monster
   pack, when the two are in different areas or more than 10 m apart, or when the target is the challenger or not
   present. Two players challenging each other: the second challenge counts as the accept. The host checks the same
   again at the accept, so neither can walk off, mount or go down in between. A pending challenge ends with op 4 to
   both players (`cancel`, `lapsed` after 30 s, `left`, or the refusal at the accept), so neither keeps a stale one;
   an accept that arrives after that is refused, and accepting a newer challenge from the same player is the same
   consent to duel that player.
2. Start: the host sends start to both. Each game remembers its health at this moment (a player who is down outside
   a duel, a fall the host did not know of yet, remembers M4's get-up health, 30 %, as it gets up at that), takes a no-save lock
   (`theGame.CreateNoSaveLock`, `game/commonGame.ws:197`), sets its health to the full ten points (the maximum), and
   turns the opponent's puppet hostile (`hostile_to_player`) and attackable, as vanilla refuses a swing at a targetable
   puppet that is not (`docs/re/witcherscript-api.md` section 4.3b); it stays invulnerable, as hits are ours. Both get "Duel with Player N: start".
3. Hits as in section 2. The tenth hit ends the duel: the host sends end (`knockout`) to both with the winner. The
   loser's own game checks, just before, that vanilla would knock it out rather than kill it (`docs/re/
   witcherscript-api.md` section 4.4: alive, not on a vehicle, not swimming, `GetSubmergeDepth() > -0.5`); if so, it
   knocks itself out the way M4 does (`AIM_Unconscious` on channel `AIC_Fistfight`, then `Kill`), even inside M4's
   15 s grace after getting up; if not, it skips the knock-out and only cleans up (step 6). Both get "Player N wins the
   duel".
4. The host also ends a duel on a forfeit, either player leaving the session, more than 30 m apart for 10 s,
   different areas, either player mounted, swimming or sailing, either knocked out outside the duel (`down`, as by a
   monster), no STATE from either for 10 s (a loading screen, or the options menu: the game is paused there, so its player timers
   stop and no STATE goes out while a player forfeits or accepts with the Duel toggle; a visit over 10 s ends the duel
   without a winner), or a monster pack attacking either (the pack is the host's
   world, and both fight it). A host that was paused itself (the options menu stops its timers for over 10 s) or was in a loading screen ends its own
   duels first (no winner, `quiet`), before it reads the
   claims queued meanwhile.
5. Every game also ends its own duel, and drops a pending challenge, without waiting for the host: when the world
   authority changes (the host left, or a lower id joined), when it leaves the session or joins another one, when it
   enters a loading screen, and when no DUEL event or STATE from the opponent has come for 10 s. The new authority
   starts with no duels and ignores claims for old ones, and events from the old authority are dropped by the sender
   check of section 3.
6. Every end, whatever the path: the puppet goes back to neutral (`W3CPuppetNeutralise`), and health goes back to what
   it was at the start (for the loser, once it is up, in place of M4's 30 %). The no-save lock is released only after
   that, once the player is up and the knock-out's `AIC_Fistfight` mode is back to what M4 wants, so no save can catch
   a duel's health or mode. A puppet that respawns during a duel is made hostile again; after the duel it spawns
   neutral as always. Health lost to anything else during a duel (a fall) is reset with the rest: the duel is one span
   of time, put back as it was. UNKNOWN: whether a no-save lock id survives loading a save during a duel (a loading
   screen ends the duel, and the cleanup releases the lock it took).
   Known effect, to fix when the load case is handled: loading a save during a duel (or a real death that ends in a
   load) lets the cleanup write the duel's start health into the loaded player.

## 5. Signs, bombs and bolts

Aard, Igni, Yrden and Axii are in (section 8), and so are bombs (section 9) and crossbow bolts (section 10). A sign's or
bomb's effect on the victim is only the part we can show without the game's damage: a stagger, a fire effect or a 2 s
slowdown (section 8). A bolt has none: a special bolt's buffs (burning, knockdown) are game-made and would have to be
rebuilt from a kind code, as M4 did for monsters in T110 and T121; one point without an effect is enough for now.

## 6. Spike (Sprint 62, `duel_probe`, 5 runs) and the trigger

1. Can the player's attack hit a player puppet through the vanilla pipeline? No (`docs/re/witcherscript-api.md`
   section 4.3b): with the puppet hostile, vulnerable, attackable and targetable, 13 scripted light attacks at
   1.3-3.8 m swung (unarmed, state `CombatFists`) but never targeted it, and a player puppet has no health stat at all.
   With a drawn sword: not tried (UNKNOWN), and not needed, as the reach check of section 2 does not depend on it.
   The check is the rule the authority already uses for a monster's swing; it keeps the puppet invulnerable and its
   stats out of it. A real swing with a keyboard is the owner's check (D11).
2. The trigger needs no spike: the mod's options page (`config/w3coop.xml`, `scripts/w3c_menu.ws`, T60) already has a
   one-shot toggle, New session, which the script reads as "true" and sets back to "false". "Duel" is a second one.
   A key binding was the alternative; it needs `input.settings` changes in the player's documents, which the
   installer would have to merge.

## 7. Tests

- Unit: `w3c_event_valid` for the new kind, each op's bounds (section 3); the relay is not touched (an EVENT is
  forwarded as today).
- Game with fakeclients (`tools/test/ingame.sh`, T176b). The fakeclient's `--duel-at S OP ARG2 ARG3` sends any DUEL op to
  the peer it orbits at S seconds of its STATE clock, so a claim can be timed before or after the STATE of a swing
  (`--attack 1 --attack-every E` puts action n at n * E s):
  - `duel_host`: the game is the host and the referee. Refusals of a challenge (`self`), a cancel and a lapse; then the
    fakeclient challenges and the script accepts (toggle). The fakeclient claims hits: accepted ones, a claim sent
    before its STATE (held, then accepted), the same counter twice (`no-swing`), a counter never seen (`no-swing`),
    `reach`, `rate` and, after the end, `no-duel`. The tenth accepted hit ends the duel with the game's player down and
    up, health back to the start value, the puppet neutral and no save lock left.
  - `duel_member`: the fakeclient is the host (EARLY, `--world`). The game challenges, the fakeclient starts the duel and
    sends op 7 hits; the game's health follows the points, the end knocks the player out and cleans up; an op 7 from a
    non-authority peer is dropped.
  - `duel_attack`: the game attacks the fakeclient host's puppet with scripted swings; its claims, with the counter
    values, reach the fakeclient. The host ends the duel by `distance` (no winner): health back to its 60 % at the
    start, the puppet neutral and not attackable, no lock.
  - `duel_referee`: three players, two fakeclients; the game referees a duel between them: accept, three hits that
    reach only the victim, the forfeit ends it; the referee itself has no duel, lock or health change.
  - Not automated, D11 in `docs/release-testing.md`: the host as the attacker (`W3CDuelOwnClaim` with the authority 0: each
    side once as the host), the refusal `far`, an authority change and the `quiet` local end,
    the referee's `distance` end and a player leaving.
- Signs (section 8). Unit: the packing of op 6 and op 7, good and bad (a sign or an effect out of range, bits above,
  the sword's values unchanged). Game, with scripted casts (one real Igni per run, then direct `OnSignCastPerformed`
  calls, `docs/re/witcherscript-api.md` section 4.3c):
  - `duel_sign_host`: the game is the host and the victim. The fakeclient claims sign hits (Aard, Igni, Yrden, Axii) after its
    sign actions: accepted ones with the effect (stagger, fire, slowdown, stagger), a claim with no sign action of the same kind
    (`no-swing`), a second sign hit within 1 s (`rate`), `reach`; the game applies the stagger, fire and slowdown effects.
  - `duel_sign_attack`: the game attacks the fakeclient host's puppet with scripted casts (Aard, Igni, Yrden from 2 m, Axii; Yrden from 4 m and Quen claim nothing) and a HIT with
    the slowdown effect (buff on, off after 3 s); its claims carry the sign
    in bits 8.. and one counter value per cast, the second fallback call for the same cast sends nothing.
- Bombs (section 9). Unit: the sign values 5..10 in op 6, good and bad. Game:
  - `duel_bomb_host`: the game is the host and the victim. The fakeclient sends actions of kinds 1, 2 and 3 in turn and
    claims bomb hits after them: a bomb claim for a sword action is `no-swing`; Grapeshot, Dancing Star, Northern Wind and
    Devil's Puffball are accepted with the effects stagger, fire, slowdown and none; the game applies the first three.
  - `duel_bomb_attack`: the game attacks the fakeclient host's puppet with a Grapeshot (thrown again until its blast
    claims) and a Dancing Star; the claims reach the fakeclient with the bomb's sign, and exactly one Grapeshot blast claims.
- Owner's final acceptance on two machines: D11, a duel from challenge to knock-out, each side once as the host.

## 8. Signs (Aard, Igni, Yrden, Axii; not Quen)

Facts: `docs/re/witcherscript-api.md` sections 4.3b, 4.3c and 4.3d.

**Attacker.** The attacker's game claims a sign hit as it claims a swing (section 2), from
`W3PlayerWitcher.OnSignCastPerformed`, for Aard, Igni, Yrden or Axii, during a duel, and only for a cast our action hook
`W3CActionNote(2)` noted: one claim per action counter, so the second fallback call for the same cast is ignored. It
checks the opponent's puppet by script: 2D distance, height at most 2 m, angle within half the cone, a clear line
(`W3CMobLineClear`). The Aard alternate cast is a sphere: no angle. It sends op 6 with arg 3 = counter (bits 0..7) |
sign << 8, `enum w3c_duel_sign { NONE = 0 (sword), AARD = 1, IGNI = 2, YRDEN = 3, AXII = 4 }`. Axii also needs the opponent's puppet among the
targets of the live `W3AxiiEntity` (vanilla affects only those, `axiiEntity.ws:169-220`); the claim is refused `target` otherwise.

| Cast | Reach | Cone | Status |
|---|---|---|---|
| Igni | 5 m | 60 degrees (+-30) | measured, kept short on purpose |
| Igni channel | 5 m | 22.5 degrees (+-11.25) | one claim, at the channel start only |
| Aard | 6 m | +-30 degrees | UNKNOWN: no scripted Aard cast (4.3c), D11 checks it |
| Aard sphere | 4 m | none | UNKNOWN, as above |
| Yrden | the trap's range (vanilla `range` of `S_Magic_3`, 2.70 m measured, times the `S_Magic_s42` and Gryphon set modifiers), at most 5 m, round the caster | none | 4.3d; normal cast only |
| Axii | 5 m (the live entity's `distance`) | +-30 degrees | 4.3d; normal cast only |

The values are conservative: they miss rather than hit.

**Host.** The host matches the claim to the attacker's action of the same kind (sword with kind 1, sign with kind 2),
within 1 s for a sword and 2 s for a sign (press to perform measured 0.46 s). It checks reach with its own view: the
sign's reach plus 2 m, no facing check, because the STATE heading is from before the cast turns the caster
(`playerWitcher.ws:7230`). The existing limit of 0.5 s per attacker applies, plus 1 s between two sign hits. A sign hit
is one point, like a sword hit. The host sends op 7 with arg 3 = points left (bits 0..7) | effect << 8, the effect
from `enum w3c_effect`: Aard 5 (stagger), Igni 2 (burning), Yrden 6 (slowdown, protocol 25), Axii 5, sword 0. The host
checks Yrden and Axii against 5 m + 2 m: it cannot know the attacker's skills. The tenth point sends op 4 only, as before.

**Victim.** It applies the effect only from op 7 of the authority for its own duel (section 3):
- stagger: `AddEffectDefault(EET_Stagger)`, VERIFIED to cost no health;
- slowdown: `EET_SlowdownFrost` for 2 s (animation speed only, no health, 4.3d), removed at the duel's end;
- burning: the fire effect only, `PlayEffect('critical_burning')` and its own `StopEffect` after 2 s. No `EET_Burning`
  buff: its damage over time takes real health;
- 3 s cooldown per effect group;
- Quen or Mutagen 8 may deny the stagger. That is cosmetic: the host counts the point.

Rule 6 holds: no client decides a hit against itself, and the host does not decide hits against the host (its own hits
are its claims, checked by the host as for melee).

**Decisions.**
- Quen counts for nothing: a shield would be the victim's game deciding that a hit against it is absorbed (rule 6), and
  the STATE tells the host only that a sign was cast, not which (section 2: Quen does not apply).
- Yrden and Axii count only as normal casts: the alternate Yrden places its trap after the channel, and the alternate
  Axii ends with it, both later than the host's 2 s window.
- Axii staggers rather than confuses: `W3ConfuseEffect` blocks attacks, dodges and signs, which would give free points.
- Aard staggers, it does not knock down: a knockdown of 2-3 s would give 3-4 free sword points.
- Igni is fire effect only: the burning damage takes real health and could end a duel by `down`.
- No new op: the same packing and one code path for sword and sign.
- No facing check on the host, for the reason above.

**Known limits.**
- An Igni channel counts only at its start.
- A modded client can claim sign hits up to the host's reach (8 m for Aard, 7 m for Igni, from any side: the host
  checks no facing, and an Aard sphere is checked as an Aard cone), as often as the pace limits allow (a sign hit a
  second, any hit every 0.5 s): the host does not see stamina. Each Aard hit staggers the victim at most every 3 s.
  The knock-out still takes ten accepted hits, about 5 s at the earliest, as for melee. This is the trust model of
  `docs/protocol-security.md` (a member's claims are checked for possibility, not proven); the host's own checks are
  what limits a cheat.
- Yrden and Axii: the host checks 5 m + 2 m = 7 m from any side, as it cannot know the attacker's skills. The attacker's
  game caps Yrden's range (its own `S_Magic_s42` skill and the Gryphon set change it, 4.3d) at 5 m.
- Axii shares the 3 s stagger cooldown with Aard.
- Axii counts only when the opponent is vanilla's own target of that cast (the attacker's script checks the entity's
  target list); the host cannot check it.
- The Aard values are guesses until D11.

## 9. Bombs (Grapeshot, Dancing Star, Devil's Puffball, Samum, Northern Wind, Dragon's Dream)

Facts: `docs/re/witcherscript-api.md` section 4.3e. Code: `scripts/w3c_duel.ws`, `scripts/w3c_action.ws`.

**Attacker.** A throw is an action of kind 3. `BombThrowRelease` notes it (`W3CActionNote(3)`) only on the change of
`throwStage` to `TS_End`, so one throw is one action. In a duel it also sets the pending bomb: the counter of that action
plus 1, and the time. The claim is made by the blast, not by the throw: the game wraps `W3Petard.ProcessEffect`, and the
wrap acts only when:
- the bomb's owner is the player and a bomb is pending;
- the bomb is not the parent of a cluster (with `S_Alchemy_s11` the parent splits into cluster bombs and blows nothing
  itself; its children are checked);
- the bomb has a sign (below). Dimeritium and Moon Dust claim nothing.

P is the explosion point (the bomb's position when the engine gives none). R is the larger of `GetImpactRange()` and
`GetAoERange()`, at most 5 m. The bomb hits when `collidedTarget` is the opponent's puppet, or
when the 2D distance from P to the puppet is at most R, the height difference is at most 2 m and the line from P to the
puppet is clear (`W3CMobLineClear`). A hit sends op 6 with the counter and the sign and clears the pending. A cluster
child's miss keeps it, so another child can still hit; any other miss clears it. The pending lapses 4 s after the throw, on the next throw, and wherever the sign
pending is forgotten (`W3CDuelSignForget`).

| Sign | Bomb | Effect on the victim |
|---|---|---|
| 5 | Grapeshot | stagger (5) |
| 6 | Dancing Star | fire effect (2), as Igni |
| 7 | Devil's Puffball | none |
| 8 | Samum | stagger (5) |
| 9 | Northern Wind | slowdown (6), 2 s |
| 10 | Dragon's Dream | none |

The levels of a bomb share its sign. The effects are those of section 8 (same victim code, same cooldown per effect group).

**Host.** The host matches the claim to the attacker's action of kind 3 within 4 s (a bomb explodes within about 1 s of
the release, and the claim follows the blast). It checks reach from the attacker's STATE (a host that throws: from where it stood at the release): 25 m of throw, 5 m of blast and
2 m for both moving, 32 m in all, measured in 3D with no separate height cap (a bomb is thrown from a ledge or down a
slope), and no facing check (a bomb flies where it is thrown). A bomb is one point, like a sword or
a sign hit. The pace of section 8 applies: 0.5 s per attacker, and 1 s between two sign or bomb hits (bombs share the
gap with signs). The noted actions are a ring of 8 per attacker. The effect and the tenth point are as in section 8.

**Not covered.**
- Water: vanilla drops a bomb that lands in deep water, or in water when the bomb has `noLoopEffectIfHitWater`
  (`petard.ws:584`). Its flags are private and `stopCollisions` is set before the call (`StopFlying`), so the wrap cannot
  tell, and such a bomb can still claim.
- The thrower's own bomb hurts the thrower as in vanilla; not verified (D11).
- Real input throws (aim, hold, the throw delay), cluster bombs and the other bomb types are D11
  (`docs/release-testing.md`). The ranges are measured for Grapeshot and Dancing Star only (4.3e).
- Bolts: section 10.

## 10. Crossbow bolts

Facts: `docs/re/witcherscript-api.md` section 4.3f. Code: `scripts/w3c_duel.ws`, `scripts/w3c_action.ws`.

**Attacker.** A shot is an action of kind 3, as a bomb throw: the wrap of `RangedWeapon.OnWeaponShootStart` notes it
(`W3CActionNote(3)`, one action per shot). In a duel it also sets the pending bolt: the counter of that action plus 1, the
time and where we stood. The claim is made by the hit, not by the shot: the game wraps
`W3BoltProjectile.ProcessDamageAction`, the one call that sees a bolt reach an actor (a miss calls nothing), and after
the vanilla call (which our `ProcessAction` wrap swallows on a puppet) it claims when:
- the bolt's caster is the player and a bolt is pending, at most 4 s old;
- the victim is the opponent's puppet.

The claim sends op 6 with the counter and sign 11 and clears the pending. So one shot claims at most once: the other
calls of the same shot (a Split Bolt's two or three bolts, an Explosive Bolt's blast on several actors) find nothing
pending. A bolt that hits something else (a monster) keeps the pending, so another bolt of the same shot can still claim.
The pending lapses 4 s after the shot, on the next shot, and wherever the sign pending is forgotten
(`W3CDuelSignForget`). Every bolt counts the same: the default Bodkin Bolt and the special ones (Broadhead, Split,
Explosive, ...), one point per shot.

**Host.** As for a bomb (section 9): the claim matches the attacker's action of kind 3 within 4 s (a bolt flies 25 m in
well under a second). Reach from the attacker's STATE (a host that shoots: from where it stood at the shot): the bomb's
cap, 25 m of throw range (`MAX_THROW_RANGE`), 5 m for an Explosive Bolt's blast and 2 m for both moving, 32 m in 3D, no
height cap and no facing check. One point, no
effect (HIT effect 0). The pace of section 8 applies: 0.5 s per attacker and 1 s between two sign, bomb or bolt hits.

**Protocol 27.** The sign 11 (`W3C_DUEL_SIGN_BOLT`) is new: a protocol 26 game refuses it in `w3c_duel_valid`, so the
version goes up. Nothing else changes on the wire.

**Not covered.**
- The host cannot tell a bomb's action from a bolt's (both kind 3): a claim of either sign matches either action. One
  point per action either way.
- Under water the throw range is 5 m (`UNDERWATER_THROW_RANGE`); the host keeps 32 m (a duel in water ends anyway,
  section 4).
- One pending shot: a bolt still in flight when the next shot leaves claims the newer shot's action, and if both hit,
  the second finds nothing pending. A bolt flies 25 m in under a second, so this needs two shots within its flight; it
  can lose a point, never add one.
- Special bolts are not tested in the game (their levels 10 to 20 are above the fixture's player): by reading they call
  the same method. Real aiming with the camera, special bolts and explosive self-damage are D11
  (`docs/release-testing.md`).
