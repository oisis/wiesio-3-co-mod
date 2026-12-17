# M6 design proposal: quests and story together

Status: 2026-12-17. Proposals 1 and 2 decided (proposal 3 deferred) by the implementing session under the owner's delegation (the owner may
overturn them; Planowanie reviews). It answers the M6 goal in `ROADMAP.md` ("quests progress for the whole party")
with the facts from the T161 read: `docs/re/witcherscript-api.md` §6 (facts, journal, quest graphs, two saves), §7
(dialogs and scenes), and `docs/m5-design.md` section 4a (quest NPCs keep their tags).

## What the game gives a script

- Quest progress lives in quest graphs. Their phases and blocks are native, and no script can read the active phase.
- The graphs wait on facts (the facts DB, saved with the game). A script can add, read and remove a fact by name, and
  listen to one fact by name. It cannot list all facts, and the White Orchard fact names are not in the scripts.
- The journal (quest entries and their status) can be read and changed, but changing it does not move the graph.
- Dialog choices can be read where they are made and sent to a scene that runs elsewhere
  (`OnDialogOptionAccepted`, `SendSignal`). Whether a scene runs the same on two machines is not proven.
- Quest NPCs keep their tags across spawns (T154). Whether the tags are the same on another machine is not proven
  (T22b, part of the owner's final acceptance).

Writing facts or quest-function results into a save that is at another point of the story can break it in ways that
cannot be undone (§6.2a), so none of the proposals below writes quest state into a member's save by default.

## Proposal

### 1. The host's story leads, and members' saves keep their own

In a session, quests move only in the host's game (the world authority of M4 and M5, by the same rule: the lowest
id). Members watch and help. Their saves never get quest facts, journal changes or quest rewards from the session.
Their own story stays where it was, and they keep what they earned in combat (XP, loot) as in M4 and M5.

- Nothing can break a member's save, and nothing needs to be undone after a session.
- It works when the players are at different points of the story, the usual case.
- Cost: a member who wants the quest done in their own save plays it again alone. Proposal 3 can change that later
  for chosen quests.

### 2. First slice: members see the host's quest progress

The host sends a short QUEST event when its journal changes (`CR4ScriptedHud.OnQuestEvent` and
`OnQuestObjectiveEvent`, wrapped): the quest's and the objective's title string ids (`GetTitleStringId()`, ints)
and the status. A member shows it as a notice ("Co-op: Player 1's quest <title>, new objective: <objective>"), the
titles from `GetLocStringById` in its own language. It never writes it to its own journal.

- Built in T164 (protocol 19). Title ids, not the entry's tag: a tag is a name, which an EVENT (three ints) cannot
  carry, and a member could title it only from its own journal with that quest active (`GetEntryByTag` gives NULL
  for inactive entries, T163). The ids are game data, the same on every machine of one game version (INFERRED; part
  of the owner's final acceptance).
- One reliable event kind, so the protocol and the VERSION change; the relay is not touched.
- Tested on one machine: an objective activated in memory on the fixture save fires `OnQuestObjectiveEvent` at once
  (T163, `docs/re` §6.2; loading the save fires no `OnQuestEvent`), so the game as host sends a QUEST; the fakeclient
  as host sends one to the game (`quest_host`, `quest_member`).
- Next, by risk: dialogs (2a), then join-in-progress (2b). Quest NPCs by tag are not needed (2b).

### 2a. Dialogs: members see that a player is talking, and to whom (T166 decided, T168)

The T166 spike (`docs/re` §7) showed that a script can drive a scene: `SendSignal(SSST_Highlight, i)` then
`SSST_Accept` takes choice `i`. That is not used on members: a member's scene for that NPC is the one of its own
story point, and a choice there writes its own quest state (a choice started a contract in the spike), which
proposal 1 forbids. The lines and choices are text in the host's language with no string id, which the bridge cannot
carry. So:

- Each player's STATE says whether it is in a dialog or cutscene (`IsDialogOrCutscenePlaying()`, a flags bit; protocol
  change, VERSION bump). A STATE goes 20 times a second, so a member that joins mid-talk sees it too.
- A member shows "Co-op: Player 1 is talking to <NPC>" when the bit comes on: the NPC with an interaction scene
  nearest to that player's position in the member's own world, in its own language; "is in a conversation" when
  there is none (a cutscene, or another story point). Nothing else changes in the member's game.
- Later, if the owner wants more: a "join the conversation" spectator view, or the choice's index; both need a check
  on two machines first (the same scene, the same choices).

### 2b. Join in progress, and why no quest NPCs by tag (T170, T171)

- A member that comes while the authority leads, or every member when a new player becomes the authority (the host
  left), gets the authority's tracked quest and its highlighted objective once, as a QUEST with status 1, when it has
  been there 3 s and the authority has led 12 s (out of loading screens): every member has the authority's STATE by then and has timed out a
  departed host (10 s), so the QUEST is not refused as `not-authority` (§2). A lower player that is only quiet (a
  loading screen) keeps the lead, so nothing is sent; a member's own loading screens bring no second snapshot. The member shows it as the usual notice ("Player 1's quest X, new objective: Y"; " updated"
  when no objective is highlighted). No protocol change. Tested by `quest_host` (the snapshot reaches the orbiter
  before the other QUESTs); a re-join by `snapshot_rejoin`, a lead change with three players by `snapshot_lead` (T172b).
- Quest NPCs by tag (ROADMAP M5, T154) are not built: nothing in M6 needs an NPC's identity across machines. Quest
  progress travels as title ids (§2); a dialog's NPC is named from the member's own world (2a); members never play
  the host's scenes. They come back only with proposal 3, if a mirrored quest needs an NPC moved on members.

### 3. Later, only if a quest needs it: shared facts by a per-quest list

For a quest the owner wants done in both saves, a list of its facts (found by logging, since they are not in the
scripts) is mirrored from the host to members who are at the same point of that quest. It needs the fact names first
(a bundle dump or in-game logging), a check that both saves are at the same phase, and a backup of the member's save
before the session (hard rule 7). Not planned until proposals 1 and 2 have been played.

## Not done, and why

- No save transfer (the host's save sent to members). It would make the session identical, but it needs a file
  transfer in the plugin and replaces the member's progress.
- No journal writes on members: the journal and the graph would disagree.

## First M6 group

1. Spike (game, at most 5 runs): `OnQuestEvent` and `OnQuestObjectiveEvent` on a fixture save. Which tags and
   statuses come when a White Orchard quest starts or updates, and whether the wrap fires during scenes.
2. QUEST event (protocol, VERSION bump): host side from the wrap, member side as a notice. A scenario with the
   fakeclient as host and one with the game as host.
3. docs/release-testing.md: what only two machines can check (the notices during a real quest, the tags).

## Decisions for the owner

- Proposal 1 (the host's story; members' saves untouched). Decided this way because any write into a save at another
  point of the story can break it for good (§6.2a).
- Whether a member should ever get quest rewards (gold, items) from the host's quest. Proposed: no, as for quest facts.
