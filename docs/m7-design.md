# M7 design: duels between players

Status: decided (T173, Sprint 62), after the spike in section 6 and one round of review. Implementation: Sprints 63-64.

## 1. Scope

- A duel is opt-in: one player challenges another in the same session, and the duel starts only when the other
  accepts. One duel per player at a time; any number of duels in a session.
- Losing a duel is a knock-out (the M4 `Unconscious` state): the loser gets up again. No death, no loot, no XP, no
  reputation. Health goes back at the end to what it was at the start, and no save is made during a duel, so nothing
  of the duel reaches either save.
- Melee only: the player's light and heavy attacks, with a sword or with fists (our action kind 1,
  `scripts/w3c_action.ws`). Signs, bombs and crossbows come later (section 5).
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
  of its own melee actions (the action counter, which STATE already carries in the flags' bits 16..27) the attacker's
  game checks the duel opponent's puppet as the authority checks a monster's swing at a member (T134,
  `scripts/w3c_mobhit.ws`): within 2.5 m, within 60 degrees of the attacker's heading, and a clear line
  (`W3CMobLineClear`). At most one claim per swing, and the claim names the swing's counter value.
- Defence counts the way the attacker saw it: the attacker's game shows the victim's puppet where its STATEs put it,
  so a dodge that moved the victim out of the swing is a miss there. This favours the attacker by the latency (about
  100-200 ms), the same for every pair. The victim's own game never has a say: its dodge, parry and Quen do not apply
  to a duel hit (section 3), so it cannot dodge by lying.
- The host checks every claim against the STATEs it has, never against the victim's word:
  - both players are in a duel with each other, and neither is down;
  - the claim's counter value is a melee action the host has seen in the attacker's STATEs, and is not used yet (each
    swing counts once). A claim may arrive before the STATE that carries its swing (EVENTs are reliable, STATEs are
    not): the host holds it up to 0.5 s and refuses it if the swing has not shown by then;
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
One new EVENT kind DUEL (reliable, three ints, `w3c_event_valid` checks each field):

| op (arg 1) | From → to | arg 2 | arg 3 |
|---|---|---|---|
| 1 challenge | player → host, then host → the challenged player | the other player | 0 |
| 2 accept | player → host | the challenger | 0 |
| 3 start | host → both | the opponent | 0 |
| 4 end | host → both, or to the challenger for a refused challenge | the winner, 0 none | the reason |
| 5 forfeit or cancel | player → host | the opponent or the challenged player | 0 |
| 6 hit claim | attacker → host | the victim | the swing's counter value |
| 7 hit | host → victim | the attacker | the victim's duel points left |

- A game takes ops 1, 3, 4 and 7 only from the current authority, and op 7 only for its current opponent; anything else
  is logged and dropped, so a member cannot hurt another member by sending op 7 itself. The host takes ops 1, 2, 5 and
  6 from members only for its own duel table.
- The victim applies op 7 itself, outside the damage manager: its health is set to its share of the duel points
  (`ForceSetStat(BCS_Vitality, ...)`, 10 % of the maximum per point, at least 1), and a hit reaction plays if the
  game allows one by script (which call: found at implementation). Armour, dodge, parry and Quen do not change it.
- Reasons for op 4 and for refusals (logged like HIT refusals, first three, then once per 5 s): `knockout`, `forfeit`,
  `left`, `distance`, `area`, `mount` (mounted, swimming or sailing), `quiet` (no STATE for 2 s: a loading screen),
  `pack` (a monster pack attacks), `busy` (already in a duel or challenged), `far` (more than 10 m at a challenge),
  `lapsed` (no answer in 30 s), and for hit claims `no-duel`, `no-swing`, `reach`, `rate`, `down`.

## 4. The duel's life

1. The trigger is a one-shot "Duel" toggle on the mod's Co-op options page (section 6). What turning it on does depends
   on the player's state, in this order:
   - in a duel: forfeit;
   - a challenge to me is pending: accept it. The notice named the challenger ("Player 1 challenges you to a duel");
     only the newest challenge to a player is pending, and a newer one replaces it with its own notice;
   - my own challenge is pending: cancel it;
   - otherwise: challenge the nearest present player within 10 m.

   The host refuses a challenge to a player who is in a duel, has a challenge pending, is down, is mounted, swimming
   or sailing, is in another area or is more than 10 m away, and tells the challenger why (op 4 with the reason). Two
   players challenging each other: the second challenge counts as the accept. A challenge lapses after 30 s.
2. Start: the host sends start to both. Each game remembers its health at this moment, takes a no-save lock
   (`theGame.CreateNoSaveLock`, `game/commonGame.ws:197`) and turns the opponent's puppet hostile
   (`hostile_to_player`; it stays invulnerable, as hits are ours; in the spike the player's attacks then ran in
   state `CombatFists`). Both start with ten duel points. Both get "Duel with Player N: start".
3. Hits as in section 2. The tenth hit ends the duel: the host sends end (`knockout`) to both with the winner, and the
   loser's own game knocks itself out the way M4 does (`AIM_Unconscious` on channel `AIC_Fistfight`, then `Kill`,
   `docs/re/witcherscript-api.md` section 4.4). It does this for the duel even inside M4's 15 s grace after getting
   up, and never when mounted, swimming or sailing (those end the duel earlier, step 4). Both get "Player N wins the
   duel".
4. The host also ends a duel on a forfeit, either player leaving the session, more than 30 m apart for 10 s,
   different areas, either player mounted, swimming or sailing, no STATE from either for 2 s (a loading screen), or a
   monster pack attacking either (the pack is the host's world, and both fight it).
5. Every game ends its own duel without waiting for the host when the world authority changes (the host left, or a
   lower id joined): the new authority starts with no duels and ignores claims for old ones, and events from the old
   authority are dropped by the sender check of section 3.
6. Every end, whatever the path: the puppet goes back to neutral (`W3CPuppetNeutralise`), the no-save lock is
   released, and health goes back to what it was at the start (after the loser gets up, in place of M4's 30 %). A
   puppet that respawns during a duel is made hostile again; after the duel it spawns neutral as always.

## 5. Why melee only (for now)

Signs, bombs and bolts have buffs (burning, knockdown) whose effects on the victim are game-made: the host would have
to rebuild each from a kind code, as M4 did for monsters in T110 and T121 with cooldowns per effect. A melee hit is one
duel point. Signs come after the first duel is played on two machines, reusing the EFFECT kinds and their cooldowns.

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

- Unit: `w3c_event_valid` for the new kind and each op's fields; the relay is not touched (an EVENT is forwarded as
  today).
- Game with fakeclients (Sprints 63-64; the fakeclient sends DUEL ops by option, as it sends NEST and QUEST today):
  - `duel_host`: the game is the host and the referee. The fakeclient challenges and the script accepts (toggle);
    the fakeclient claims hits: accepted ones, then `no-swing` (a counter value never seen), `reach`, `rate` and
    `no-duel` refusals; the tenth accepted hit ends the duel with the game's player down and up, health back to the
    start value, the puppet neutral and no save lock left.
  - `duel_member`: the fakeclient is the host (EARLY, `--world`). The game challenges, the fakeclient starts the duel
    and sends op 7 hits; the game's health follows the points, a tenth hit and end knock the player out, and an op 7
    from a non-authority peer is dropped.
  - `duel_attack`: the game attacks the fakeclient's puppet with scripted swings (as `duel_probe` did) and its claims,
    with the counter values, reach the fakeclient as host.
  - `duel_referee`: three players, two fakeclients; the game referees a duel between them: the hit reaches only the
    victim, and the non-knock-out ends (forfeit, `distance`, one of them leaving) end it for both.
- Owner's final acceptance on two machines: D11, a duel from challenge to knock-out, each side once as the host.
