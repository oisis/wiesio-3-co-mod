# M7 design: duels between players

Status: decided (T173, Sprint 62), after the spike in section 6. Implementation: Sprints 63-64.

## 1. Scope

- A duel is opt-in: one player challenges another in the same session, and the duel starts only when the other
  accepts. One duel per player at a time; any number of duels in a session.
- Losing a duel is a knock-out (M4 down mode, `W3C_STATE_DOWN`): the loser gets up again. No death, no loot, no XP, no
  reputation, nothing written to either save.
- Not in M7: invasions, matchmaking, team fights, duels on horseback or in water, damage from signs, bombs and
  crossbows (sword hits only; section 5 says why).

## 2. Who decides a hit (CLAUDE.md rule 6)

Rule 6: a client never decides hits against itself, and the host does not decide hits against the host. The world
authority (W3CWorldAuthority, "the host" below) is the referee of every duel; there are three cases:

| Attacker | Victim | Who sees the hit | Who decides | Who applies |
|---|---|---|---|---|
| member A | member B | A's game (its swing reaches B's puppet) | the host, from A's claim | B's game |
| the host | member B | the host's game | the host | B's game |
| member A | the host | A's game | A (its claim), the host only refuses impossible ones | the host's game |

- The attacker's game decides "my swing reached" by script, not by a vanilla hit: the spike (section 6) found that
  the player's sword never picks a player puppet as its target, so no action on it reaches the
  `W3DamageManager.ProcessAction` wrap. On each of its own sword actions (the counter in `scripts/w3c_action.ws` that
  STATE already carries) the attacker's game checks the duel opponent's puppet as the authority checks a monster's
  swing at a member (T134, `scripts/w3c_mobhit.ws`): within 2.5 m, within 60 degrees of the attacker's heading, and a
  clear line (`W3CMobLineClear`). One claim per swing at most. The victim's own game never has a say, so it cannot
  dodge by lying.
- Defence counts the way the attacker saw it: the attacker's game shows the victim's puppet where its STATEs put it
  and with its actions (T124), so a dodge that moved the victim out of the swing is a miss there. This favours the
  attacker by the latency (about 100-200 ms), the same for every pair.
- The host checks every claim against facts it holds, not against the victim's word: both are in a duel with each
  other, the attacker's last STATE is within 2.5 m (the reach above) plus the distance both can move in 0.3 s of the
  victim's last STATE, the attacker's last STATEs carry a sword action, at most one hit per 0.5 s per attacker, and
  neither is knocked out. A hit against the host
  passes the same checks; the host cannot add any of its own (a parry, a dodge), which would be deciding a hit
  against itself. What it can do, as the authority, is refuse every claim: a modified host can win every duel it is
  in. This is the trust model of the whole mod (the host runs the world, `docs/protocol-security.md` section 1), and a
  member who does not trust the host does not duel it.
- Damage is the host's, not the attacker's: a fixed share of the victim's maximum health per hit (proposal: 10 %, so
  a duel is ten clean hits), whatever the gear. Gear and stats live in each player's save; trusting them would let a
  modified client claim any number.

## 3. Protocol (one change, VERSION bump)

One new EVENT kind DUEL (reliable, three ints, `w3c_event_valid` checks each field), and hits reuse HIT where it fits:

- `DUEL(op, other, 0)`: op 1 challenge (to the host, which forwards it to `other`), op 2 accept, op 3 the host's
  start to both, op 4 end (the host's, to both; arg 1 the winner, 0 none; arg 2 the reason, section 4), op 5 forfeit
  (a player gives up). The host keeps the only duel table; a member's own idea of a duel is what the host last said.
- `DUELHIT(victim, 0, 0)`: the attacker's claim, to the host; when the host itself attacks, no packet. The host
  answers the victim with `DUELHIT(attacker, damage_permille, 0)`, and the victim's game applies it through the
  vanilla damage path with the attacker's puppet as attacker, as a MOBHIT (`scripts/w3c_mobhit.ws`, whose apply path
  it reuses; the hit reaction plays). Damage type: direct, so the share is the same for every victim; whether the
  victim's armour still lowers direct damage is checked by `duel_member` (UNKNOWN until then). Whether DUELHIT is an op of
  DUEL or its own kind is decided at implementation by `w3c_event_valid`'s readability; either way one kind number.
- Refusals are logged like HIT refusals (first three, then once per 5 s), with reasons `no-duel`, `reach`, `rate`,
  `down`.

## 4. The duel's life

1. Challenge: a player turns on "Duel" on the mod's Co-op options page (section 6: the trigger). Its game sends the
   challenge for the nearest present player within 10 m. The target sees "Player 1 challenges you to a duel" and
   accepts the same way within 30 s, else it lapses. Turning it on while in a duel is a forfeit.
2. Start: the host sends start to both. Each game turns the other's puppet hostile (`hostile_to_player`; it stays
   invulnerable, as hits are ours; in the spike the player's attacks then ran in state `CombatFists`) and starts the
   swing check of section 2. Both get "Duel with Player N: start".
3. Hits as in section 2. A knocked-out victim's STATE carries `W3C_STATE_DOWN`: the host ends the duel with the other
   player as the winner, both get "Player N wins the duel", and the loser gets up as after any knock-out (M4).
4. Other ends: a forfeit, either player leaving the session, more than 30 m apart for 10 s, a loading screen, or a
   monster pack attacking either (the pack is the host's world, and both fight it). Each end says why.
5. Health: each player's own health, as the vanilla game has it. A knock-out heals as M4 does; otherwise a duel leaves
   the health where it is (potions are allowed: they are the player's own).

## 5. Why sword hits only (for now)

Signs, bombs and bolts reach the wrap as other action types with buffs (burning, knockdown) whose effects on the victim
are game-made: the host would have to rebuild each effect from a kind code, which M4 did for monsters in T110 and
T121 with cooldowns per effect. A sword hit is one number. Signs come after the first duel is played on two machines,
reusing the EFFECT kinds and their cooldowns.

## 6. Spike (Sprint 62, `duel_probe`, 5 runs) and the trigger

1. Can the player's sword hit a player puppet through the vanilla pipeline? No (`docs/re/witcherscript-api.md`
   section 4.3b): with the puppet hostile, vulnerable, attackable and targetable, 13 scripted light attacks at
   1.3-3.8 m swung but never targeted it, and a player puppet has no health stat at all. Hence the scripted reach
   check of section 2, the same rule the authority already uses for a monster's swing, which also keeps the
   puppet invulnerable and its stats out of it. A real swing with a keyboard is the owner's check (D11).
2. The trigger needs no spike: the mod's options page (`config/w3coop.xml`, `scripts/w3c_menu.ws`, T60) already has a
   one-shot toggle, New session, which the script reads as "true" and sets back to "false". "Duel" is a second one.
   A key binding was the alternative; it needs `input.settings` changes in the player's documents, which the
   installer would have to merge.

## 7. Tests

- Unit: `w3c_event_valid` for the new kind; the relay is not touched (an EVENT is forwarded as today).
- Game with the fakeclient (Sprints 63-64): `duel_host` (the game is the host and the referee: the fakeclient
  challenges, accepts, claims hits; reach, rate and no-duel refusals; ten hits end it with a knock-out message),
  `duel_member` (the fakeclient is the host and sends the game's player DUELHITs; the game applies them and goes down),
  `duel_attack` (the game attacks the fakeclient's puppet with a scripted sword action and its claim reaches the
  fakeclient as host).
- `duel_attack` uses the scripted reach check, not a vanilla hit (section 6).
- Owner's final acceptance on two machines: D11, a duel from challenge to knock-out, each side once as the host.
