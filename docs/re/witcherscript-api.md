# Vanilla WitcherScript API reference for witcher3-coop

Target: The Witcher 3 Remastered, PC; build in [native-bridge.md](native-bridge.md#target-build).
Source: `<game>/content/content0/scripts` (1524 `.ws`, read-only). No other `content/*/scripts` or
`dlc/*/content/scripts` directories exist in this install; the EP1/EP2 (HoS/BaW) scripts are merged into
content0 (e.g. `dlc\bob\...` paths appear inside content0 scripts). Compiled cache: `content0/cookedfinal.redscripts`.

All paths below are relative to `content/content0/scripts/`. `file:line` points at the declaration.

Legend:
- **VERIFIED**: read in the vanilla source.
- **INFERRED**: deduced from code shape or naming; needs a runtime check.
- **native**: `import` function or event slot. Callable, cannot be wrapped from loose scripts.
- **script**: defined in `.ws`. Wrappable with `@wrapMethod(Class)`. This includes script-defined methods of
  `import class` types such as `CR4Game`, `CPlayer`, `CActor` and `CNewNPC`.

General rules seen in code (VERIFIED):
- `latent` functions run only in latent contexts (state `entry` functions, other latent functions). Every
  latent action used here has an `...Async` sibling. Use those from timers and events.
- States override entity events. `state Swimming in CR4Player` defines its own `OnPlayerTickTimer`
  (`game/player/states/swimming.ws:425`), and `Unconscious`/`UseVehicle` do too without calling the parent.
  A wrap on `CR4Player.OnPlayerTickTimer` therefore does not fire in every state. Hook timer functions or
  `CR4Game.OnTick` instead.
- No vanilla file uses annotations. What works in loose scripts is in §1.7 (VERIFIED in game, T7/T8).
  In short: wrap events and timer functions with the keyword `function`; `timer function` in a wrap and
  reading an added field through `theGame.` failed once (T99; but see the next bullets: such reads often compile).
- `any` cannot be a variable name (`var any : bool;` disables the mod with a compile error, T55, 2026-12-14).
- `state` cannot be a variable name either (keyword of `state X in Y`; compile error, T57, 2026-12-15). Nor `entry`
  (keyword of `entry function`): a parameter named `entry` disabled the mod (T304, 2026-12-20).
- `quest` (keyword of `quest function`) and `name` (a type) as names: a parameter `quest : CJournalQuest` and a
  `var quest : string` plus a `var name : string` disabled the mod; renamed together, it compiled (T164, 2026-12-17;
  which one alone breaks it is UNKNOWN). No vanilla file names a variable `quest`, `goal`, `entry` or `name`.
- A field of a call's result does not compile: `npc.GetWorldPosition().Z` disabled the mod (T159, 2026-12-17; no
  vanilla file does it). Assign the result to a variable first (`pos = npc.GetWorldPosition(); pos.Z`).
- Reading another class's added field is not always an error: `theGame.w3cLeadNotices` and `theGame.w3cPeerShown[1]`
  (`@addField(CR4Game)` in `w3c_puppet.ws`) read from `CR4Player` methods in `w3c_test.ws` compile (VERIFIED 2026-12-17,
  `host_leave`, `ghost_leave`). What made the T99 case fail is UNKNOWN (the field's file coming later in the compile
  order is one guess): prefer an accessor method, and compile once before relying on such a read.
- Main-menu hook: `CR4GuiManager.OnEnteredMainMenu()` (`game/gui/r4guimanager.ws:714`), called from
  `CR4CommonMainMenuBase.OnConfigUI` (`commonMainMenuBase.ws:25`); runs on every launch before any save is loaded.

---

## 1. Game lifecycle and entry points

### 1.1 Global objects (VERIFIED by usage; the declarations are native)
| Global | Type | Notes |
|---|---|---|
| `theGame` | `CR4Game` (`game/r4Game.ws:44`) → `CCommonGame` (`game/commonGame.ws:15`) → `CGame` (`engine/game.ws:11`) | game singleton |
| `thePlayer` | `CR4Player` (`game/player/r4Player.ws:6`) | Geralt = `W3PlayerWitcher` (`game/player/playerWitcher.ws:35`), Ciri = `W3ReplacerCiri` (`game/replacers/ciri.ws:6`) |
| `GetWitcherPlayer()` | script, `game/player/playerWitcher.ws:13001` | `(W3PlayerWitcher)thePlayer`; NULL while playing as Ciri |
| `theTimer` | `CTimerScriptKeyword` (`engine/timerKeyword.ws:6`) | `timeDelta`, `timeDeltaUnscaled` |
| `theInput` | `CInputManager` (`game/inputManager.ws:26`) | `RegisterListener(listener, eventName, actionName)` :39 |
| `theSound`, `theTelemetry` | native | |
| `theCamera` | `CCameraDirector` (`engine/cameraDirector.ws:6`), native global | `GetCameraHeading() : float` :25, `GetCameraForward()` :22, `GetCameraRight()` :23, `GetCameraUp()`, `GetCameraPosition()`, `GetCameraDirection()`. VERIFIED in the game (M9 spike S1d, 2026-12-18): with camera heading 44.7, `VecFromHeading(h)` = (-0.703, 0.711, 0), `GetCameraForward()` = (-0.692, 0.700, -0.174) and `GetCameraRight()` = (0.711, 0.703, 0) = (fy, -fx). `VecFromHeading(0)` = (0, 1, 0) and `VecFromHeading(90)` = (-1, 0, 0): heading turns counter-clockwise seen from +Z, and right = (fy, -fx) for forward (fx, fy); a point at +X of a listener facing +Y is on its right (pan > 0). `thePlayer.GetWorldRight()` follows the same rule for the player's heading. Vanilla uses `+GetCameraRight()` for "right of the player" (`btTaskTeleport.ws:501`). |

### 1.2 CR4Game events and hooks (script-defined unless marked)
| Member | file:line | Kind | When / co-op use |
|---|---|---|---|
| `event OnGameStarting(restored : bool)` | `r4Game.ws:678` | script | Before the world is up. Creates `damageMgr` (:709), the effect manager, `witcherLog`. Do not touch `thePlayer` here. |
| `event OnGameStarted(restored : bool)` | `r4Game.ws:784` | script | Game/world started (new or loaded). **Main init hook**: start networking session state. |
| `event OnAfterLoadingScreenGameStart()` | `r4Game.ws:846` | script | Loading screen gone, player controllable. Good point to announce "ready" to peers. |
| `event OnBeforeWorldChange(worldName : string)` | `r4Game.ws:832` (base `commonGame.ws:287`) | script | Fires before a world switch (global fast travel, boat to another hub). Broadcast "leaving world", despawn remote proxies. |
| `event OnHandleWorldChange()` | `r4Game.ws:826` | script | World switch handling (sets the boat flag). |
| `event OnGameEnded()` | `r4Game.ws:1200` | script | Session end (back to menu / exit). Tear down the network and proxies. |
| `event OnGameLoadInitFinished()` | `r4Game.ws:129` | script | Load request processed; `GetLoadGameProgress()` (`commonGame.ws:104`) gives `ELoadGameResult`. |
| `event OnGameLoadInitFinishedSuccess()` | `r4Game.ws:203` | script | Load succeeded. |
| `event OnSaveStarted(type)` / `OnSaveCompleted(type, ok)` | `r4Game.ws:902/908` | script | Save hooks. The host can piggyback a world-state snapshot here. |
| Scripted `SaveGame` in a test session (T101) | `commonGame.ws:119, 197` | native | **VERIFIED, the game ends (4/4 runs)**: `SaveGame(SGT_Manual, -1)` from the test timer during a co-op test session. Under our `CreateNoSaveLock` it fired `OnSaveStarted`, never `OnSaveCompleted`, wrote no file in 10 s, and a second `SaveGame` after `ReleaseNoSaveLockByName` ended the game (2/2). With the lock released before a single call the game ended without even logging `OnSaveStarted` (2/2, also without our save wraps). Cause UNKNOWN (Proton, `-debugscripts`, a call from a timer). Consequences: our production scripts never call `SaveGame`; the only production no-save locks are the duel's (`w3c_duel.ws:1195`) and the gold giver's (`w3c_gold.ws`, `w3c_gold`), both released on their end (grep, 2026-12-18); tests raise `OnSaveStarted`/`OnSaveCompleted` themselves (`mob_save`). Whether the engine writes the world after `OnSaveStarted` returns: UNKNOWN. |
| STATEs and membership while the scripts do not run (menus, loading screens) | `client/net.c:18, 99` (`STATE_MAX_AGE_MS` 500: an older script state is not sent), `client/net.c:622-638` and `client/session.c` `session_peer_alive` (`W3C_PEER_TIMEOUT_MS` 10 s), `client/session.c` LEAVE handling (clears `present`), `server/relay.c:140, 349` (LEAVE on an explicit leave and on `TIMEOUT_MS` 10 s) | plugin / relay | **VERIFIED from the code (2026-12-18)**: a peer whose scripts stop updating sends no STATEs, but its plugin keeps PINGing the relay; others see `W3C_PeerSeq` 0 after 10 s. Its membership ends only on a LEAVE (the relay's explicit leave or its timeout), which `W3C_PeerMember` reports (1 = seen and not left, whatever the STATE age; 0 after our own leave or a re-join until its next STATE). Use `W3C_PeerMember`, not `W3C_PeerSeq`, for "is the player still in the session" (the gold transfer). Exception since T380: while the Esc menu pauses a loaded world (its `CR4CommonIngameMenu` pause, not with the save panel's `IngameMenu`, not in a dialogue or cutscene) and no partner is known yet, `W3C_KeepState` sends the last state on, standing (row "A partner who joins while our menu pauses"), only while `theGame.IsActive()` (a loaded world). That `IsActive()` is false in the main menu after a quit is UNKNOWN: inferred from `engine/sound.ws:581`, which checks it before using `thePlayer`. |
| `public function OnTick()` | `r4Game.ws:754` | script, called natively (no script caller found) | **Per-frame candidate** (INFERRED per-frame; runs `envMgr.Update()` and `FirePostponedPreAttackEvents()`). |
| `event OnSpawnPlayerHorse()` | `r4Game.ws:1665` | script | Roach summon. |
| `function SetIsDialogOrCutscenePlaying(b)` | `r4Game.ws:1248` | script | Called on scene start/end (§7). |
| `CGame.IsPaused()/IsActivelyPaused()/IsPausedForReason(s)` | `engine/game.ws:22/49/25` | native | Pause detection. |
| `CGame.Pause(reason)/Unpause(reason)` | `engine/game.ws:34/37` | native | Menus call these from script: `commonMenu.ws:178,665` (`"menus"`, again on every tab switch; `Unpause` once at `:554`), `mapMenu.ws:50` (`"MapMenuNotTraveling"`), `popupMenu.ws:54` (`"Popup"`, only with `PauseGame`: books, paintings), `ItemSelectionPopup.ws:206`, `commonMenu.ws:661` (`"MeditationLock"`), `ingameMenu.ws:407` (`"IngameMenu"`, **only the save panel**), `DeathScreenMenu.ws:31`, `tutorialPopup.ws:119`. The reasons are a set, not a counter (`"menus"` is paused on each tab switch and unpaused once), and `Unpause` of a reason that is not set is normal in vanilla. **The Esc menu (`CommonIngameMenu`) has no script pause**: the exe has `CMenuPauseParam` / `EMenuPauseType` (`MPT_NoPause`, `MPT_FullPause`, `MPT_ActivePause`), so the engine pauses it from the menu's definition (`r4ingamecommonmenu.menu`: `MPT_FullPause`). The engine's reason is the menu's class name, `CR4CommonIngameMenu` (**VERIFIED 2026-12-20**, `menu_nopause` probe: `IsPausedForReason("CR4CommonIngameMenu")` true, false for `menus`, `IngameMenu`, `CommonIngameMenu`, `CommonMenu`, `menu`, `Popup`, `GamePause`, `MenuPause`, `r4ingamecommonmenu`; after `Unpause("CR4CommonIngameMenu")` `IsPaused` is false), and a script `Unpause` of it lifts the pause. The inventory does the same under `CR4InventoryMenu` (**VERIFIED 2026-12-20**, same probe; the earlier "inventory ran unpaused" was a closed inventory: `CR4CommonMenu` closes itself while `IsFading()`, `commonMenu.ws:120`, and the world fades in after the peer comes), but `Unpause("CR4InventoryMenu")` froze the game with the inventory open (2 runs of 2: no script log, no network for 10 min), so it stays paused. Which other menu classes pause so is UNKNOWN. The map ran unpaused with the script reasons lifted. Natives cannot be wrapped, so we lift the script reasons and the Esc menu's from `CR4Game.OnTick` in a session (T320, `W3CMenuNoPause`); the save panel's `IngameMenu` stays. |
| `CGame.IsStreaming()` | `engine/game.ws:182` | native | Skip proxy updates while streaming. |
| `CGame.SetTimeScale(...)` / `RemoveTimeScale` | `engine/game.ws:64/67` | native | Slow-mo sources (e.g. witcher senses, radial menu). Must be neutralised or synced in co-op. |

### 1.3 Player spawn
| Member | file:line | Kind | Notes |
|---|---|---|---|
| `CEntity.OnSpawned(spawnData : SEntitySpawnData)` | `engine/entity.ws:325` | script event | `spawnData.restored` (`engine/entity.ws:8`) is true when restored from a save. |
| `CPlayer.OnSpawned` | `game/player/player.ws:225` | script | Registers `AddTimer('PlayerTick', 0.f, true)` (:234). |
| `CR4Player.OnSpawned` | `r4Player.ws:490` | script | Calls super (:580). Shared by Geralt and Ciri, so wrap **here** to catch both. |
| `W3PlayerWitcher.OnSpawned` | `playerWitcher.ws:189` | script | Calls super (:283). |
| `W3ReplacerCiri.OnSpawned` | `replacers/ciri.ws:17` | script | Calls super (:25). |
| `CR4Player.OnDestroyed()` / `W3PlayerWitcher.OnDestroyed()` | `r4Player.ws:800` / `playerWitcher.ws:591` | script | Player teardown (world change, ChangePlayer). |
| `CCommonGame.ChangePlayer(template : String, optional appearance : name)` | `commonGame.ws:240` | native | Geralt↔Ciri swap; triggers OnDestroyed + OnSpawned. |

### 1.4 Ticks and timers
| API | file:line | Kind | Notes |
|---|---|---|---|
| `CEntity.AddTimer(timerName : name, period : float, optional repeats, scatter, group : ETickGroup, saveable, overrideExisting) : int` | `engine/entity.ws:19` | native | Calls a `timer function Name(dt : float, id : int)` on the same entity. `period = 0` + `repeats = true` = every tick (used by `PlayerTick`, `CombatComboUpdate`). Tick groups seen: `TICK_Main`, `TICK_PrePhysics` (enum is native). |
| `CEntity.AddGameTimeTimer(...)` | `engine/entity.ws:21` | native | Game-time based. |
| `CEntity.RemoveTimer(name, group)` / `RemoveTimerById` / `RemoveTimers()` | `engine/entity.ws:23/25/27` | native | |
| `CPlayer.PlayerTick(deltaTime, id)` | `player.ws:541` | script `timer function` | Every frame, all player states. Calls `OnPlayerTickTimer(theTimer.timeDeltaUnscaled)`. **Best player-side per-frame hook.** |
| `CPlayer.OnPlayerTickTimer(dt)` | `player.ws:537` (+ `r4Player.ws:1653`, `playerWitcher.ws:3934`) | script event | Overridden by states (see the general rules above). |
| `CR4ScriptedHud.OnTick(timeDelta)` | `game/gui/hud/hud.ws:69` | script event | Per-frame while the HUD exists. Good for nameplate/UI refresh. |
| `CR4Game.OnTick()` | `r4Game.ws:754` | script | See 1.2. |
| `ScheduleTimeEvent(context, "Func(params)", date : GameTime, ...)` | `engine/gameTime.ws:39` | native | Game-time scheduled callback. |

Frequency limits (INFERRED): there is no explicit cap in scripts. Timers run at most once per frame of their
tick group and do not run while the game is paused (menus pause the game, see 1.2). For network send rate,
throttle in script (accumulate `dt`, send at 10–20 Hz) or let the ASI decide.

### 1.5 Time sources
`CGame.GetEngineTimeAsSeconds()` (`engine/game.ws:58`), `GetLocalTimeAsMilliseconds()` (:79),
`GetGameTime()/SetGameTime(time, callEvents)` (:82/:85), `SetHoursPerMinute` (:88; vanilla sets 0.25 at
`r4Game.ws:694`), `CR4Game.GetUnixTimestamp()` (`r4Game.ws:318`). All native, VERIFIED.
Co-op: the host broadcasts `GetGameTime` and clients `SetGameTime(t, false)` (INFERRED safe with `callEvents=false`).

### 1.6 Area / world / fast travel
| API | file:line | Kind |
|---|---|---|
| `CCommonMapManager.GetCurrentArea() : name` | `game/commonMapManager.ws:148` | native |
| `CWorld.GetDepotPath() : string` | `engine/world.ws:80` | native (string, so encode it as an area enum for the bridge) |
| `CCommonMapManager.PerformLocalFastTravelTeleport(pinTag)` | `commonMapManager.ws:690` | script (calls `thePlayer.TeleportWithRotation` + `RequestAutoSave`) |
| `CCommonMapManager.PerformGlobalFastTravelTeleport(area, pinTag)` | `commonMapManager.ws:713` | script (calls `ScheduleWorldChangeToPosition/MapPin`) |
| `CCommonMapManager.OnFastTravelInitiated(pinTag, areaID)` | `commonMapManager.ws:1205` | script |
| `CCommonGame.ScheduleWorldChangeToMapPin(worldPath, pin)` / `...ToPosition(worldPath, pos, rot)` | `commonGame.ws:242/243` | native |
| `CWorld.StaticTrace(a, b, out pos, out normal, ...)` | `engine/world.ws:18` | native (ground snap; see exec `xy` at `player/playerCheats.ws:325`) |
| `CWorld.NavigationFindSafeSpot(pos, r, search, out spot)` / `NavigationComputeZ` | `engine/world.ws:70/74` | native |

**World change (VERIFIED in game 2026-12-14, spike T62, scenario `fast_travel`, build 5.0.17):**
- `theGame.ScheduleWorldChangeToMapPin("levels\novigrad\novigrad.w2w", '')` from a script moves the player from White
  Orchard (area code 1) to the Velen/Novigrad world (`AN_NMLandNovigrad`, code 4) at its default spawn. The vanilla
  `exec gotoNovigrad` and `PerformLocal/GlobalFastTravelTeleport` also call `RequestAutoSave`; without that call no save
  is written (user saves identical after the run).
- The player object is replaced: `CR4Player.OnSpawned` runs again (our wrap adds both timers again) and fields added to
  `CR4Player` start empty. Fields on `CR4Game` survive. `GetEngineTimeAsSeconds` advanced only ~3 s across the load.
- Puppets of the old world are gone with it (no `W3C puppet gone` line, no orphan left: one puppet per id afterwards).
- The plugin keeps the membership through the loading screen (PINGs on the network thread): one `joined`, no `rejoin:`.
- A teleport of 30 m inside the area (what a local fast travel does, minus its loading screen and autosave) keeps the
  puppet of a peer in the same area.
- Not measured: how long a traveller sends no STATE (a peer's puppet of it times out after 3 s and comes back with the
  first STATE in a shared area).

STATE area codes (wire values, append only) are the `switch` in `scripts/w3c_net.ws` `W3CAreaName`: 1..11 over the `AN_*` names in vanilla, 0 = none/unknown. White Orchard reports `AN_Prologue_Village` (code 1) and the Velen/Novigrad world `AN_NMLandNovigrad` (code 4) (VERIFIED in game 2026-12-14, scenario `fast_travel`).

Co-op: wrap both fast-travel functions to broadcast the destination and to gate global travel on the host.

### 1.6a Finding each other: map pins, HUD text, travel (M10 spike S2, 2026-12-18, scenario `m10_probe` on the local branch `spike/m10`, 2 runs: 1 compile error, 1 stopped at the world map; white-orchard fixture, screenshots in `test-results/20261218_235405-m10_probe/shots/`)

Map pins:
- **VERIFIED (screenshots):** `EnableDynamicMappin(tag, true, type, false, true)` on a puppet draws these types on the
  minimap, each following the puppet: `'QuestAvailable'` yellow "!", `'HorseRacingNPC'` small blue dot, `'Enemy'` red
  dot, `'Horse'` horse head, `'QuestReturn'` "?", `'MonsterNest'` monster head, `'Prostitute'` heart, `'Blacksmith'` anvil,
  `'NoticeBoard'` sheet, `'Herbalist'` herb. `'NPC'` and `'Player'` draw nothing. No vanilla type means "companion";
  `'HorseRacingNPC'` (a neutral blue dot, used by vanilla only for horse-race opponents) reads closest to a person.
- **VERIFIED (screenshot, log):** the world map draws a pin a script adds itself: `@wrapMethod(CR4MapMenu) function
  UpdateEntityPins(out flashArray : CScriptedFlashArray)`, after `wrappedMethod(flashArray)`, pushes a
  `red.game.witcher3.data.StaticMapPinData` object built like vanilla `UpdatePlayerPin` (`mapMenu.ws:808`) with the
  puppet's `posX`/`posY`, `areaId = NameToFlashUInt(m_shownArea)`, `type`/`filteredType` = `"NoticeBoard"`. The map
  shows the noticeboard icon at the puppet's position and counts it in the legend (noticeboards 1/2). The wrap with an
  `out` parameter compiles and runs; `UpdateEntityPins` runs twice per opening. UNKNOWN: whether the `label`
  ("Player 2") shows on hover.
- **VERIFIED (screenshot, 2026-12-19, one map with six probe pins 60 m round the player):** pushed this way, the world
  map draws `"Horse"` (horse head), `"QuestReturn"` ("?"), `"Herbalist"` and `"NoticeBoard"`; it draws nothing for
  `"HorseRacingNPC"`, `"Player"` (with `isPlayer` false) and `"MonsterNest"`. Partners use `"QuestReturn"` (T244).
- **Not seen (screenshot):** the puppet's own dynamic pin (`'QuestAvailable'` at the time) on the world map. Use the
  wrap above for the world map.
- The map opened from a script (`RequestMenuWithBackground('MapMenu', 'CommonMenu')`) shows the map tutorial on the
  fixture; one Escape (uinput) closed the tutorial and switched to the global view, but did not close the map. Scripts
  stay paused while the map is open.

### 1.6b The player's arrow for partners (83h, read from the game's Flash, 2026-12-19; not run yet)

Read from `panel_worldmap.redswf` (`content0/bundles/r4gui.bundle`) and `hud_minimap2.redswf`
(`content0/bundles/startup.bundle`): each is a CR2W file holding a zlib-compressed GFx movie (`CFX`, inflated to a
`FWS` SWF), whose AS3 bytecode was dumped with a small ABC parser (no decompiler on the machine). Facts:

| Question | Answer | Status |
|---|---|---|
| Why a pushed `"Player"` pin with `isPlayer` false draws nothing on the world map | `HubMap.showPinsFromCategory` hides every pin whose `type` is not a legend category; `"Player"` is none. A pin with `isPlayer` true is never hidden | READ |
| What the icon is | `StaticMapPinDescribed.update`: `mcIcon.mcPinIcon.gotoAndStop(data.type)`; the icon clip `PinIcon_122` has 136 frame labels: `Player` (the arrow), also `Companion`, `User1`..`User7`, `QuestReturn`, `HorseRacingNPC` | READ |
| Whether a pin can be turned | `HubMap.CreatePin`: `mcIcon.rotation = data.rotation` for any pin with a non-zero `rotation` (vanilla `UpdatePlayerPin` sends `-Yaw`, `mapMenu.ws:821`) | READ |
| What `isPlayer` does besides showing | `HubMap.processMapPins`: an `isPlayer` pin sets `m_playerWorldPos` and `_playerPinIdx` (the pin the map centres on), the last one wins; it gets no edge pointer (`PinPointersManager`) and is left out of the legend panel. `CR4MapMenu.UpdateData` pushes `UpdateEntityPins` (our wrap) before `UpdatePlayerPin`, so vanilla's own player pin comes last whenever the map shows our area (`IsCurrentAreaShown`) | READ |
| A colour for a world-map pin | **No**: `StaticMapPinData` has no colour field, nothing in the pin code reads one; the pins are unnamed display objects created in Flash, so a script (`CScriptedFlashSprite`: frames, alpha, rotation, position, scale only) cannot reach them to tint them | READ |
| The minimap's own arrow | Not a pin: the Flash module draws it from `SetPlayerPositionAndRotation` (`hudModuleMinimap2.ws:83`). Dynamic pins come from the engine by type; `'Player'` draws nothing there (§1.6a) | READ |
| Coloured shapes on the minimap | **Yes**: `CR4HudModuleMinimap2.AddMapPath(SMapPathInstance)` (via `CCommonMapManager.AddMapPathToMinimap`, `commonMapManager.ws:367`) sends `hud.minimap.paths.add`; `CommonMap.AddPath` makes a `MapPath` under the map container (it moves and turns with the map), `MapPath.DrawCurve` draws a polyline through `position + splinePoints[i]` (world metres, `WorldToMapX/Y`) with `lineStyle(lineWidth, color & 0xFFFFFF, alpha = (color >>> 24) / 255)`; an existing id is not redrawn, `DeleteMapPathsFromMinimap(ids)` removes it | READ |

So the world map can show a partner as the player's arrow, turned to its heading, but in the player's colours only;
the minimap can show a coloured outline arrow per partner. Implemented in `scripts/w3c_find.ws` (`W3CFindMapPin` with
`isPlayer` and `rotation` where the map shows our area, `W3CFindArrows`). **UNKNOWN** until a run (`map_arrows`): the
arrow's size at the minimap's zoom and the line width's units, whether a delete and add in the same frame redraw it,
the map arrow's hover label, and whether any other map code treats the extra `isPlayer` pins as the player (gamepad
selection, the centre-on-player key).

HUD text (screenshots):
- **VERIFIED:** `GetGuiManager().ShowNotification("a<br>b<br>c", 20000.0)` shows three lines in the bottom-left box,
  still on screen after 8 s. One notice at a time.
- **VERIFIED:** `CR4ScriptedHud.OnSubtitleAdded(id, "Co-op", text, false)` with three ids shows only the last one,
  centred above the bottom ("Co-op: Player 3 ..."), still there after 8 s. One subtitle line at a time; UNKNOWN whether
  `<br>` in one subtitle gives several lines, and how a dialog's subtitles interact.
- UNKNOWN: a one-liner (`CR4HudModuleOneliners.OnCreateOneliner(puppet, text, id)`) over the puppet: the module was
  found, the puppet was off screen in the screenshots.

Script compile (VERIFIED 2026-12-19, T246, two `compile` runs): inside `@wrapMethod(CR4GuiManager) function
ShowNotification(...)`, reading or writing fields we added to `CR4Game` as `theGame.w3cField` fails the script compile
(the game disables the mod, no message); the same wrap calling an `@addMethod(CR4Game)` method that touches those
fields compiles. `theGame.<added field>` from `CR4Player` methods compiles (w3c_test.ws), so the cause is UNKNOWN beyond
this wrap; in a wrap of a GUI class, call a method.

Travel (VERIFIED 2026-12-19, T247/T248, scenarios `travel_peer`, `travel_world`):
- Same world: `FadeOutAsync(0)`, `TeleportWithRotation(peer STATE position)`, 1 s later
  `GetWorld().NavigationFindSafeSpot(target, 0.5, 5.0, spot)` succeeds (0.1 m from a target on the ground 25 m away),
  `TeleportWithRotation(spot)`, `FadeInAsync(1.0)`.
- Another world: `ScheduleWorldChangeToPosition(GetWorldPathFromAreaType('AN_NMLandNovigrad'), pos, rot)` from White
  Orchard puts the player exactly at `pos` (0.0 m) when `pos` is on the ground; no save is written (user saves
  unchanged) and the plugin keeps the membership (same player id, no `rejoin:`). A `pos` in the air (z 196.85 at
  Velen's default spawn 54.85, -5.46, where the ground is at z 11) is accepted: the player falls to the ground, and
  `NavigationFindSafeSpot` round the airborne target fails for 15 s; the travel then teleports back to where the
  world change put the player (9.8 m off, "left where the world change put us", 2026-12-19).
- Same world, far: a teleport 436.6 m away in White Orchard with `SetSingleShotLoadingScreen(...)` first (as vanilla
  `PerformLocalFastTravelTeleport`, `commonMapManager.ws:690`) lands, and the safe spot is found within the retry
  window: "done at 0.2 m" (2026-12-19, `travel_peer`). Whether the loading screen shows was not captured.
- With `SetImmortalityMode(AIM_Invulnerable, AIC_SyncedAnim)` for the teleport window, the 186 m fall onto the
  airborne target leaves health at 100% (2026-12-19). Not measured: whether that fall hurts without it.
- UNKNOWN in the game: a save loaded during a travel voids it (the tick compares `thePlayer` with the player the travel
  started with); not run.

Earlier (spike S2, not reached: the run stopped at the world map). Facts from the scripts (VERIFIED in the scripts, UNKNOWN in
the game for M10): same area `TeleportWithRotation` behind `FadeOutAsync(0)` / `FadeInAsync` like
`OnTeleportPlayerToPlayableArea` (`r4Player.ws:15913`); a free spot `GetWorld().NavigationFindSafeSpot(pos, r, search,
out spot)`; gate candidates `IsActionAllowed(EIAB_FastTravel)` (and `EIAB_FastTravelGlobal` for another world),
`IsInCombat`, `IsThreatened`, `IsUsingVehicle`, `IsSwimming`, `theGame.IsDialogOrCutscenePlaying()` (vanilla
`CanMeditate`, `playerWitcher.ws:10106`). Another world: `ScheduleWorldChangeToPosition(worldPath, pos, rot)`; the
T62 facts above (no save without `RequestAutoSave`, membership kept) were measured with `...ToMapPin`.
UNKNOWN: landing height and safety of `...ToPosition`, and teleport next to a peer in the game.

### 1.7 Runtime findings (VERIFIED in game 2026-12-13, spikes T7/T8, build 5.0.17)

Each annotation was compiled in its own mod; a compile error makes 5.02 write `Enabled=false` for that mod only
(runtime-and-platforms.md, question 15). Dev machine: in-world ~9–15 fps (iGPU 780M over RDP), main menu 60 fps.

| What | Result |
|---|---|
| `@wrapMethod(CR4Game) function OnGameStarted(restored : bool)` (an `event`) | **VERIFIED**, fires on a loaded save with `restored=1`. Events are wrapped with `function`. |
| `@wrapMethod(CR4Game) function OnAfterLoadingScreenGameStart()` | **VERIFIED**, fires after the loading video. |
| `@wrapMethod(CPlayer) function PlayerTick(deltaTime : float, id : int)` (a `timer function`) | **VERIFIED** with the keyword `function`. |
| Same wrap declared as `timer function PlayerTick(...)` | **REFUTED**: compile error, mod disabled. |
| `@wrapMethod(CR4Game) function OnTick()` | **VERIFIED**: called natively once per frame in the world, on the main menu (60/s) and while paused. |
| `@addMethod(CR4Player) timer function X(dt : float, id : int)` + `AddTimer('X', 0.f, true)` in a wrapped `CR4Player.OnSpawned` | **VERIFIED**, once per frame. `AddTimer('X', 0.05, true)` also ran once per frame at 9 fps; whether it caps at 20 Hz on a fast machine is UNKNOWN. |
| `@addField(CR4Game) var x : int;` alone | **VERIFIED** compiles. |
| Reading/writing that field as `theGame.x` | **REFUTED**: compile error. Use added fields only from methods of the class itself. |
| `@addField(CR4Player) var x : int;` used inside a wrapped `CR4Player` method | **VERIFIED**. Also holds a script-class instance (`var s : MyClass;`, `s = new MyClass in this;`). |
| A bare `return;` in the body of a `@wrapMethod` function (T105, `W3DamageManager.ProcessAction`) | **VERIFIED** compile error, the mod is disabled (bisected 2026-12-16: the same body without the early `return` compiles). Write the wrap as `if (...) wrappedMethod(...); else ...`. A `return;` in an `@addMethod` function compiles. Reading an `@addField` field of another class (`thePlayer.w3cX` from a `W3DamageManager` wrap, `theGame.w3cX` from a `CR4Player` method) does not compile either (T99 bisect, `theGame.w3cTest…` from a `CR4Player` method): use an `@addMethod` accessor. |
| `state` as a variable or parameter name (T117) | **VERIFIED** compile error, the mod is disabled, no log line (2026-12-17: `var state : int` and a `state : int` parameter, renamed to `bits`, compiled). `state` is a keyword (class state machines, `state X in Y`); `type` is not (a parameter `type : EEffectType` compiles, T110). With no error in the logs, check names against keywords before bisecting. |
| Two `wrappedMethod(...)` calls in one `@wrapMethod` body (T112, in two branches of an `if`) | compile error, mod disabled; the same logic with one call (flags set before it) compiles. Changed together with dropping a bool concatenated into a string, which compiled before (T104): so the second call is the likely cause, not isolated. |
| Tick sources while paused (tutorial popup, Esc menu) | Only `CR4Game.OnTick` runs; `PlayerTick` and player timers stop. On the main menu only `OnTick` exists (no player). Engine time (`GetEngineTimeAsSeconds`) stands still while paused: a test that times a pause must use `GetLocalTimeAsMilliseconds` (VERIFIED 2026-12-19, `menu_nopause`). A method added to one class cannot assign an `@addField` of another object (`thePlayer.w3cTestDone = true` from `CR4Game`: compile error, the mod disabled; reading works): call a method of that class. |
| Character panels with a partner in the session (probe `panel_pause`, 2026-12-20: each opened with `RequestMenuWithBackground(<name>, 'CommonMenu')`, checked 5 s later with `W3CMenuNoPause` running) | **VERIFIED**: `AlchemyMenu`, `CraftingMenu`, `JournalQuestMenu`, `GlossaryBestiaryMenu`, `GlossaryEncyclopediaMenu` and `InventoryMenu` stay paused under their class name (`IsPausedForReason("CR4AlchemyMenu")` and so on true; game time and player timers stand still). `GlossaryBooksMenu` is paused too, not under `CR4GlossaryBooksMenu` nor `menus` (reason UNKNOWN). `CharacterMenu` and `PreparationMenu` did not stay open when requested this way (UNKNOWN why). Lifting the class pause by hand (probe `panel_lift`, 2026-12-20, each panel open 5 s with the partner in the session): **VERIFIED** for `CharacterMenuDupe` (the default skill tree, opened under that name; class `CR4CharacterDupeMenu`), `AlchemyMenu` and `JournalQuestMenu`: the world runs (game +75 s, timers +5 s), no freeze, and they close normally. `CraftingMenu`, `GlossaryBestiaryMenu` and `GlossaryEncyclopediaMenu` stay paused after their class pause goes, and so does `GlossaryBooksMenu`: not under `menus`, `Popup`, `tutorial`, `ItemSelectionPopup`, `IngameMenu`, `CR4CommonMenu`, `CR4ListBaseMenu`, `CR4GlossaryMenu` or `CR4TutorialPopup` (the other reason UNKNOWN; their scripts call no `Pause`). Since T382 `W3CMenuNoPause` lifts the three that run (`panel_nopause`). The legacy skill tree (`CharacterMenu`, option `UseLegacySkillTree`) and `PreparationMenu`: UNKNOWN. |
| A partner who joins while our menu pauses the world (probes `join_menu_inv`, `join_menu_esc`, 2026-12-20: the inventory or the Esc menu open, then the orbiter joins) | **VERIFIED**: for the 30 s the menu stays open `W3CMenuOthers()` is false and the world stays paused, also with the Esc menu: `W3CPeerKnown` reads `w3cPeerShown`, which the puppet code in the player's timers sets, and those timers stand still while paused. So the menu never stops pausing, no STATE goes out and the partner does not see us. 1 s after the menu closes the peer is known and its puppet is up. Deeper: with no STATE from us the peer cannot echo our instance, and the plugin drops its STATEs ("sends without our echo for 10 s"), so `W3C_PeerSeq` stays 0 too. Fixed (T380): `CR4Game.OnTick` keeps the last state fresh while a menu pauses (`W3C_KeepState`, not under a loading screen) and `W3CMenuOthers` also counts a peer the plugin hears: the Esc menu stops pausing 1.7 s after the wait began, the puppet up while it stays open (`join_menu`, VERIFIED 2026-12-20). |
| A `rider` (the mounted puppet) with the peer's look but no armour, trousers, boots or gloves (horse_rider with only hair and sword, 2026-12-20, screenshot) | **VERIFIED**: only the hair shows, floating over the saddle: no body. Our hide of the rider's own drawables leaves nothing where the peer has no item. The 11 drawables of the `rider` template (`GetName()`): `_focus_mode_internals`, `h_ma__neck_transition`, `man_average_shadowmesh`, `hb_18_ma__beard_07_01`, `t1_01_ma__novigrad_bandit` (torso), `l2_01_ma__nilfgaard_squire` (legs), `d_01_ma__novigrad_bandit`, `s_01_ma__nilfgaard_squire` (shoes), `ag_03_ma__nilfgaard_squire` (arms, gloves), `h_18_ma__skellige_villager_b02` (head), `he_18_ma__skellige_villager`: a guard's clothes, not Geralt's bare body. Cause found (S2, 2026-12-20): `W3CPuppetRiderMount` removed every item not in the peer's look when seating it. Geralt's bare body parts are the game's own items tagged `Body` (`gameplay/items/_technical_items_defs.xml` in `xml.bundle`: `Body torso 01`, `Body legs 01`, `Body underwear 01`, `Body feet 01`, `Body palms 01`, and wet or towel variants). On the rider, kept when seated, they show (**VERIFIED** by screenshot): `Body legs 01` is bare legs, `Body underwear 01` the white braies of a bare Geralt. Fixed in T381 (`W3CPuppetRiderItem`, `horse_rider_bare`). |
| `theGame.GetEngineTimeAsSeconds()` | Engine time; at 9 fps it advanced ~0.6 s per wall second (frame dt is clamped, INFERRED 1/15 s). Not a wall clock: rate-limit network sends in the plugin. |
| `thePlayer.GetHeading()` | Degrees, −180..180, equal to `GetWorldRotation().Yaw`. |
| `GetMovingAgentComponent().GetSpeed()` / `GetRelativeMoveSpeed()` | Target speed of the move type, not measured velocity: walk 2.0 / rel 0.6, run 5.38 / rel 1.0, sprint 6.66 / rel 1.5, idle 0 (0.33 / rel 0.1 when pushing into a wall). `VecLength(GetVelocity())` is the real velocity: walk ~1.7–1.9 m/s, run ~3–7 m/s (noisy at 9 fps). `GetIsWalking/Running/Sprinting` agree. `GetCurrentMoveSpeedAbs()` returned a constant 5.38: useless. |
| `theGame.LoadLastGameInit()` from a `CR4Game.OnTick` wrap ~12 s after `OnEnteredMainMenu` | **VERIFIED**: loads the newest save (non-latent call, result arrives via `OnGameStarted`). A tutorial popup (`TutorialPOIAppeared`) then pauses the world until Enter. |
| `theGame.RequestExit()` in the world | **VERIFIED**: process gone 1.4 s later; our plugin got `DLL_PROCESS_DETACH` with `reserved != NULL` (process exit), log complete. |
| `theGame.ListSavedGames(saves)` + `LoadGameInit(saves[i], false)` (T16 spike) | **VERIFIED**: a save copied into `gamesaves/` under any name (`w3cfix.sav` + `.png`) is listed (filename lowercased, no extension) and loads. Lets a test pick its fixture by name instead of "newest save". |
| Tutorial popup after a load (`TutorialPOIAppeared` on the dev save) | Appears a few seconds after `OnAfterLoadingScreenGameStart`, pauses with reason `"tutorial"`. `theGame.Unpause("tutorial")` from a `CR4Game.OnTick` wrap **VERIFIED** to unpause the world (player usable, position as saved). Closing it with `(CR4TutorialPopup)GetGuiManager().GetPopup('TutorialPopup')` + `RequestClose(true)` (`tutorialPopup.ws:317`) from the same wrap while paused for `"tutorial"`: **VERIFIED** (2026-12-17): the game logs `Closed tutorial <<TutorialPOIAppeared>>`, the world is unpaused and the panel is gone from the screen (screenshot). |
| Player timer and `RequestExit()` right after a load (T16) | A `CR4Player` timer added in `OnSpawned` already ticks while the loading screen is up; `RequestExit()` called then was ignored (game kept running, observed once). Gating on `!IsPaused() && !IsLoadingScreenVideoPlaying() && !IsFading() && !IsBlackscreen()` after `OnAfterLoadingScreenGameStart` fixed it: exit followed by itself. **VERIFIED (2026-12-19, `world_sync`, 83g)**: under the loading screen engine time stands still and the timer ticks once; the next tick already has the loading screen gone but `IsBlackscreen()` and `IsFading()` true (the black fade-in): a peer's state bound by then (the echo round trip of our first STATE) can be applied unseen. |
| Name literal with a hyphen, e.g. `s == 'send-state'` (T17) | **REFUTED**: compile error, mod disabled (probe mod, 2026-12-13). Scenario names compared in scripts use `[a-z0-9_]` only. |
| Array element of an object type compared with NULL, `return a.Size() == 6 && arr[id] != NULL;` / `if (arr[id] == NULL)` (T18) | **REFUTED**: compile error, mod disabled (bisected function by function, 2026-12-13). Truthiness compiles: `if (arr[id])`, `if (!arr[id])`, `if (arr[id] && ...)`. Vanilla never compares an array element with NULL. |
| Dress the puppet: `inv = npc.GetInventory(); ids = inv.AddAnItem('Starting Armor', 1); inv.MountItem(ids[0])`, same for `'Starting Pants'`, `'Starting Boots'`, `'Starting Gloves'`, `'Half With Tail Hairstyle'` (T19a spike) | **VERIFIED**: all return true; screenshot shows Geralt in the starting armour with white hair and ponytail. |
| Locomotion A: one `ActionMoveToDynamicNodeAsync(helper, MT_Walk, 1.5, 0.5, false)` following a hidden (`SetHideInGame(true)`) NPC teleported every frame; B: `ActionMoveToWithHeadingAsync` re-issued only when `GetCurrentActionType()` is 0 or the target moved > 1 m (T19a) | **REFUTED**: every call returns false, `GetCurrentActionType()` stays 0, the puppet never moves (2026-12-14, same as T8). Cause still UNKNOWN. |
| Locomotion C: every frame `mac = npc.GetMovingAgentComponent(); mac.SetGameplayMoveDirection(VecHeading(target - pos)); mac.SetGameplayRelativeMoveSpeed(rel)` (T19a) | **VERIFIED**: the puppet walks with the walk animation (screenshot mid-stride) and follows the target. Measured ground speed: rel 0.3 → 0.5–1.0 m/s, 0.5 → 1.34 m/s steady, 0.75 → ~1.6 m/s, 1.0 → up to 1.9 m/s with stops, 1.5 → ~1.95 m/s; no run seen (move type not changed, `SetMoveType` UNTESTED). Environment collision applies: a puppet steered into a house wall stops (v = 0), so a teleport fallback is needed. |
| `theGame.GetGuiManager().ShowNotification(text)` from a `CR4Player` timer, gated on `!IsLoadingScreenVideoPlaying()` and `GetHud()` (T20) | **VERIFIED** that the call runs without a script error in the world (`version_mismatch`, `relay_down`, `relay_restart` log their `W3C status` line right after it); the text on screen is **UNKNOWN** (no screenshot yet, owner check). |
| `mac.SetMoveType(MT_Run)` every frame with locomotion C, rel 0.5 / 1.0 / 1.5 (T19a spike 5) | **REFUTED** as a way to run with rel ≤ 1.5 (superseded by T28 below: rel stays in the walk range): ground speed stayed 1.35 / ~1.76 / ~1.96 m/s, same walk gait as without it. T19 slid peers faster than 1.9 m/s (replaced by T29). |
| `mac.SetMoveType(MT_Run)` + `SetGameplayRelativeMoveSpeed(rel)` every frame with locomotion C, rel above 1 (T28 spikes 2–3) | **VERIFIED**: run cycle on screen (spike 2 screenshot). The relative speed is in move-type units (`GetMoveTypeRelativeMoveSpeed`: walk 1, run 2.5, sprint 4), and `GetSpeed()` (target) follows rel piecewise linearly: rel 1 → 2.0, 1.5 → 2.25, 2 → 2.5, 2.5 → 3.94, 3 → 5.38 (MT_Run), 4 → 6.66 (MT_Sprint), the player's walk/run/sprint speeds; rel between 3 and 4 under MT_Sprint is interpolated, not measured. Ground speed on a 3 m circle lags the target in the turns (mean 3.05 / max 4.22 m/s at rel 3; mean 4.16 / max 6.71 at rel 4). `GetMaxSpeed()` is 2.5 for MT_Walk/MT_Run and 6.66 for MT_Sprint, not a clamp. The T19 REFUTED result came from rel ≤ 1.5, which stays in the walk range. |
| T29 puppet: gait from the desired speed (walk ≤ 1.9 m/s, MT_Run above, MT_Sprint above 5.38), peer orbiting at run speed | **VERIFIED** run gait in 30 of 30 samples. Error to the latest state: 2.9–3.8 m on a 6 m orbit at ~4 m/s (a steady ~0.8 s trail); 1.7–4.2 m on a 3 m orbit at ~3.3 m/s, peaking once a lap at the same spot. Sprint (one ad hoc run, 6 m orbit at ~6.7 m/s): gait 3 in 30 of 30 samples, error 4.2–5.0 m, no snaps once the teleport distance grows by one second of the peer's speed. Walking `ghost` stays at 0.9–1.2 m. |
| T29 puppet against a peer on engine time (T70: the orbiter's speed is the advertised one in the game's seconds; 6 m orbit, 30 samples each) | **VERIFIED**: at 4.0 and 3.2 m/s run gait, no teleport, error 2.0–3.1 / 1.6–2.9 m; at 2.4 m/s (rel ~1.8 under MT_Run) the puppet stalls (`v` 0 or ~1.3 m/s) several times a lap until the stuck teleport: 23 of 30 samples within 4.5 m, 4 teleports; same at a 9 m orbit. Walking at 0.8 m/s: mean error 0.29 m. At 4.0 m/s one run of three stalled the same way, with gait 3 (MT_Sprint) after the puppet fell behind. **Superseded by the T72 row**: the orbits crossed obstacles. |
| T72: the stalls of the T70 row, with the navmesh checked along the orbit (`NavigationLineTest(a, b, 0.2, false, true)` on 24 chords, radius 3–8 m, round the spot next to the white-orchard fixture's start) | **VERIFIED** an artefact of the test orbit, not of the gait: on the 6 m circle the chords at headings 45–90° and 120–150° are blocked (also on 5, 7 and 8 m, with others), and the puppet stopped every lap exactly there (6.32 m from the centre; the same point on an 8 m orbit); against an obstacle it stands until the stuck teleport (~1.6 s). Gait 3 in the stalled runs came after the stop: the trailing puppet's desired speed passed 5.38 m/s. On an orbit whose chords are all clear and within 1 m of the centre's height: 2.4 m/s every sample within 1.9 m, no teleport (the engine `v` reads 0.9–2.5: below the `ghost_run` mean of 2.0); 4.0 m/s run gait, within 3.3 m; a peer switching between 4.0 and 6.6 m/s every 6 s: run and sprint gait follow it, no teleport, within 4.7 m. Every 3 s: within 4.8 m, but the sprinting puppet overshoots its lead point, turns round at sprint and then stands (`v` 0, facing the right way, the same moment in each run) until the stuck teleport; steering along the peer's direction past the lead point instead (no turn) left it trailing (16 of 30 within 4.5 m at 4.0 m/s): **REFUTED** as a fix. The sprint switch follows the peer's speed smoothed over ~0.3 s: the sender reports `GetVelocity`, which swings 3–7 m/s while running (§1.7). The 3 m circle of `ghost` is clear. MT_Run with rel 1–2 runs (2.4 m/s at rel 1.83). A standing puppet starts moving ~0.5 s after the target leaves. Not verified: sprinting up a slope (one run on an orbit rising 2.4 → 5.3 m: the sprinting puppet stopped at the top and stood 3 s, because the peer passing within 1 m restarted the stuck count; the count now also runs while the peer moves, the slope itself was not reproduced since). **Correction 2026-12-16 (T78):** every measurement above on the clear orbit (2.4, 4.0, 4.0/6.6 m/s, and the sprint overshoot) ran with the orbiter at ~40 % of its advertised speed: its clock scale was taken while the world streamed in round the new spot (0.24 against 0.64 while sampling). The obstacle finding round the fixture's start predates the move and stands. |
| T77: the sprinting puppet that stops after turning round (backlog from T72), `ghost_sprint` (8 m orbit, spot 38, peer 4.0/6.6 m/s), every drive call logged, 2026-12-16 | Seen: at 6.6 m/s the puppet circles its lead point (overshoots, turns 130–160°, overshoots again), then stands facing it (`v` 0, sprint, rel 3.95) until the stuck teleport, at the same orbit moment in every run that has one; 0–1 teleport per run (one in 5 of 22 runs with the unchanged drive). Attempt 1, past the lead point go on along the peer's path at half its speed instead of turning: **REFUTED**, it fires in 25–30 % of the calls and the puppet trails (ghost_sprint mean error 3.8–4.2 m against 2.4–2.6, ghost_run 3.0 against 1.75, 3 of 5 runs failed). Attempt 2, MT_Run instead of MT_Sprint while the turn exceeds 90°: **no gain** (same error, a teleport in 3 of 3 runs). Where the puppet stops briefly on the orbit's east point (x −25.8 to −26.1, y −2.5 to −3.9, 8 m from the player), `NavigationLineTest` 1.5 m toward the lead point fails in 3 of 4 runs: an obstacle beside the orbit that the 24-chord check (radius 0.2) passes. The full stall's own position was not captured. **UNKNOWN** whether the stall is that obstacle (a test-orbit artefact, as T72) or the gait; no code change. **Correction 2026-12-16 (T78):** all of it ran with the orbiter at ~40 % of its advertised speed (the clock scale bug, T78 row): the puppet drove at the advertised 6.6 m/s after a peer moving ~2.5 m/s, which explains the circling. New hypothesis: the circling was the harness. At honest speeds (T78) ghost_sprint: mean 3.13 m, max 3.96, no teleport. |
| T78: the ghost scenarios' clock scale (`W3C-TEST-INFO clock`, the orbiter's `--time-scale`), engine/wall ratio over the whole sampling from the wall clock (`GetLocalTimeAsMilliseconds`) at each sample, 2026-12-16 | **VERIFIED** wrong where the player is moved first: measured over the 2 s right after `W3CTestGhostMove` it read 0.235–0.249 (ghost_run, ghost_sprint, ghost_horse) against 0.628–0.636 while sampling; `ghost` (a short move next to the player, no ring search) 0.559–0.570 against 0.562–0.565. Measured 2 s after the move over 3 s: 0.629–0.649 against 0.617–0.628. At honest speeds on the 8 m (6 m) clear orbit: ghost_run 4.0 m/s mean 2.57 m, max 2.93; ghost_sprint 4.0/6.6 mean 3.13, max 3.96, no teleport; horse 1.5 m/s mean 1.23, max 1.33; 3.0 m/s (trot) a steady 2.3–2.7 m behind, no teleport; 5.0 m/s (gallop) a steady 3.4–4.5 m behind (~0.8 s), no teleport, horse speed 3.0–5.3 m/s on the 8 m circle. |
| T79: a riderless puppet horse driven by locomotion C at a gallop next to hostile monsters (wolves hunting near the `ghost_gallop` spot, ~120 m from the white-orchard fixture's start), and `horse.ForceAIBehavior(tree, BTAP_AboveEmergency2)` with `tree = new CAIHorseDoNothingAction in horse; tree.OnCreated()` right after its spawn (the tree vanilla `temp.ws` forces when it spawns riders' horses), 2026-12-16 | **VERIFIED** without the tree: with 2 hostiles ~10 m away its `GetCurrentActionType()` turned from 0 to 2048 (name UNKNOWN, the enum is native), it bolted at 11.6–12.1 m/s, its yaw drifting up to 180° from the commanded heading, until the distance teleport; `GetHorseComponent().GetPanicPercent()` stayed 0. With the tree: no burst above 7 m/s in 3 gallop runs (one with combat nearby), mean error 2.94–3.05 m, max 3.66, no teleport; locomotion C and the turn still drive it, ghost_horse unchanged (mean 1.23 m). Gait speeds at relative speed (T79): ~3.0–3.5 m/s at rel ~2.5 (trot), 5.96–6.4 at rel 2.94–3 (gallop), occasionally 7.2–7.6; a peer at 5 m/s makes the horse alternate trot and gallop each second (mean 4.9 m/s, 3.5–4.7 m behind). Clear 10–20 m orbits round the fixture's start: none within 50 m; at 16 m with ≤ 1 m height the first is 120 m away (4 of 120 spots out to 200 m). |
| `theGame.CreateEntity((CEntityTemplate)LoadResource("characters\npc_entities\monsters\wolf_lvl1.w2ent", true), spot, rot, true, false, false, PM_DontPersist, tags)` four times on the galloping puppet's 16 m orbit, default (monster) attitude, player invulnerable (T83, 2026-12-16; path from the game's bundles) | **VERIFIED**: the wolves engage at once (nearest to the puppet 1.2–3 m within 4 samples). With T79's `ForceAIBehavior(CAIHorseDoNothingAction, BTAP_AboveEmergency2)`: 3 of 3 runs, max 6.40 m/s, no teleport. Without it (negative control): 2 of 2 runs the horse bolts at 11.5–12.1 m/s from the 3rd sample and the stuck/distance teleport follows. With the 9 m/s cap added: 3 of 3 PASS (max 6.77 m/s), without the fix FAIL `the horse ran 12.10 m/s in sample 3`. So `ghost_gallop` guards the T79 fix. |
| T82: the game that died ~2 s after the harness teleported the player 20 m (Sprint 23, once, no dump; not seen in 100+ runs since). Soak (temporary scenarios, 2026-12-16, white-orchard fixture, plugin joined): the player `Teleport`ed 80 times to navmesh spots 20–200 m out and back; a peer orbiting the player at 100 m / 50 m/s and 300 m / 200 m/s, so its puppet teleports every frame | **VERIFIED** a hang, not a crash: one player teleport every 2 s hangs the game after ~70 teleports (3 of 3 runs, teleport 74–75): `witcher3.exe` alive at ~100 % of one core, scriptslog silent, no dump, the harness timeout ends it. Not the spot: started near the same spot, its teleport came 8th and passed (2 of 2). Every 3 s: 80 teleports passed (2 runs, one 13.5 min). Puppet: 3643 teleports in 240 engine s (one a frame, 15 frames an engine second below 15 fps) at both radii, no hang. **UNKNOWN** whether the Sprint 23 death was this hang (that was one teleport after a load). Our code teleports the player only in the test harness, one to three times a scenario (`send_state` three). Repro: teleport the player every 2 engine s, ~70 times. |
| `theGame.CreateNoSaveLock("w3c_test", lock, true, false)` (`commonGame.ws:197`) for the test session; the game's autosave interval is `AutosaveTimeInterval=10` (min) in `bin/config/base/gameplay.ini` (T82, 2026-12-16) | **VERIFIED**: without it a 13 min scenario wrote `SGT_AutoSave` into the user's gamesaves (moved to a backup, the harness reported `user saves changed`); with it a 13.5 min scenario wrote none. Every world scenario fails with `saves are not locked` when `AreSavesLocked()` is false on a tick. |
| `ForceSetRelativeMoveSpeed(1.0)` every frame with MT_Run (T28 spike 1) | **REFUTED**: the puppet does not move (v = 0). |
| `ActionMoveToAsync(pos, MT_Run, 5, 1)` after `ActionCancelAll()`, and `ActionMoveCustomAsync(targeter)` with a `CMoveTRGScript` subclass (the vanilla follow pattern, `btTaskMove.ws:796`) (T28 spikes 1–2) | **REFUTED**: both return false on a spawned `geralt_npc`, every try (23 of 23 for MoveTo). |
| `SetAnimationSpeedMultiplier(2.0)` / `(1.5)` on a walking puppet (T28 spikes 1–2) | **VERIFIED** faster legs: ground speed swings 1.8–3.7 m/s (×2) and 1.3–2.6 (×1.5); not needed now that MT_Run works. |
| Locomotion C against a moving target, 0.5 s lead, desired speed `max(peer speed, distance to the lead point)` (T19a spike 4) | **VERIFIED** on a 3 m circle at 1.6 m/s of engine time: error 0.6–0.8 m once settled. Adding a 5 % per-frame `TeleportWithRotation` correction stops the locomotion (v = 0): **REFUTED**. Note: engine time runs ~0.6× wall time below 15 fps, so on the dev machine a peer walking 1.6 m/s of wall time outruns the puppet. |
| **Tick hook for T17** | `@addMethod(CR4Player) timer function` + `AddTimer(name, 0.f, true)` registered in a wrapped `CR4Player.OnSpawned` (re-registers on every spawn, runs in every player state, stops while paused). The plugin rate-limits sending to 20 Hz. |

Remote-player puppet (T8):

| What | Result |
|---|---|
| `LoadResource("characters\npc_entities\main_npc\geralt_npc.w2ent", true)` + `CreateEntity(..., PM_DontPersist, tags)` | **VERIFIED**: a `CNewNPC`, appearance `geralt_npc`, voicetag `None`, AI on, state `NewIdle`, sync load without a visible hitch (max frame dt 0.07 s). |
| Geralt's look | **REFUTED** as-is: Geralt's face and body, short hair instead of the ponytail, bare-chested, no armour or swords. Needs items/appearance (T18). |
| Looks (T48 spike runs 1–3, 2026-12-14, build 5.0.17, White Orchard fixture) | See "Puppet appearance" below. |
| `SetImmortalityMode(AIM_Invulnerable, AIC_Default, true)`, `SetAttackableByPlayerPersistent(false)`, `SetTemporaryAttitudeGroup('friendly_to_player', AGP_Default)`, `DisableTalking(true)` + `GetComponent("talk").SetEnabled(false)` | **VERIFIED** applied: `imm=2 attackable=0 group=friendly_to_player`, attitude to player Friendly, `CanStartTalk()=false`, never in combat during ~60 s next to the player. Fleeing and scene pull-in were not exercised (needs a sword draw / a scene). |
| `EnableCharacterCollisions(false)` | Returns false (probably the previous state). Player push measured 0 m, but the puppet never walked through the player, so collisions are UNKNOWN. |
| `Kill('reason')` on the invulnerable puppet | Kills it (`IsAlive()=false`) even without `ignoreImmortalityMode` (`CNewNPC.Kill`, `npc/npc.ws:2331`). Path not traced; it says nothing about damage from the player. |
| `ActionMoveToAsync` / `ActionMoveToWithHeadingAsync` right after spawn (target 6 m ahead, radius 0.5) | Returns true, before and after neutralising. |
| The same, re-issued every 0.1 s on a 3–5 m circle (radius 0.3, target Z from `NavigationComputeZ`), with `MT_Walk/Run/Sprint` or `MT_AbsSpeed`, with or without `ForceAIBehavior(CAIDoNothingAction, BTAP_AboveCombat)`; also `ActionMoveToChangeTargetAsync` | **Always false, the puppet never moved** (3 runs). Cause UNKNOWN: suspects are the 0.3 m radius, the computed Z, or re-issuing while a move is pending. To isolate in T19. |
| `TeleportWithRotation(pos, EulerAngles(0, yaw, 0))` every frame | **VERIFIED** smooth along the path: measured 1.50 / 4.00 m/s for 1.5 / 4.0 m/s, error 0.1–0.26 m. Idle pose slides (no step animation) and passes through walls. |
| `SetRawPlacement(pos, rot)` every frame | **REFUTED**: jumps (0–75 m/s, error up to 10 m). |
| Nameplate: `(CR4HudModuleOneliners)hud.GetHudModule("OnelinersModule")`, `OnCreateOneliner(puppet, "Player 2", 90002)` / `OnRemoveOneliner(90002)` | **VERIFIED**: text above the puppet, follows it, stays until removed. |
| `Destroy()` | **VERIFIED**: `GetEntityByTag` returns nothing afterwards. |

Driving approach for now: per-frame `TeleportWithRotation` toward the interpolated network position (works,
no walk animation). Speed → move type from the player's own `GetRelativeMoveSpeed()`: < 0.3 idle, < 0.8 walk,
< 1.25 run, else sprint (values 0.6 / 1.0 / 1.5 measured above). Animated locomotion is T19's problem.

Puppet appearance (T48 spike runs 1–3, 2026-12-14, build 5.0.17; screenshots):

| What | Result |
|---|---|
| Player's items: `GetWitcherPlayer().GetItemEquippedOnSlot(EES_Armor / EES_Pants / EES_Boots / EES_Gloves / EES_SteelSword / EES_SilverSword, out id)`, then `GetInventory().GetItemName(id)` | **VERIFIED**: `Starting Armor`, `Starting Pants`, `Starting Boots`, `Starting Gloves`, `Long Steel Sword`, `Witcher Silver Sword`; all mounted, none held. `EES_Hair` is empty. |
| Hair and scabbards: the player's mounted items of category `'hair'` (skip `Preview Hair`, as `playerWitcher.ws` and `quest_function.ws` do), `'steel_scabbards'`, `'silver_scabbards'` (`GetItemsByCategory`, `IsItemMounted`) | **VERIFIED**: `Half With Tail Hairstyle`, `scabbard_steel_nomansland_01`, `scabbard_silver_1_01`. No item of category `'beard'`. |
| Item name across the wire without strings: `StrMid(s, k, 1)` (0-based) compared with `StrChar(c)` for c 32..126 gives the character code; 4 codes per int (little end first), 12 ints; the plugin turns them back into text and `WNB_ReturnNameFromString` | **VERIFIED**: every name above came back equal (`==` on name). `StrChar(65)` is `"A"`. |
| Text above ASCII on the screen (M15 S1, 2026-12-20) | **VERIFIED** in game: `StrChar(c)` keeps only the low byte of `c` (`ż` U+017C shows `|`, `ł` U+0142 `B`); a string literal with UTF-8 letters in a `.ws` file does not survive the compiler (`StrMid` of it gives other characters); `ShowNotification` renders numeric character references, so `"&#380;"` shows `ż` (Polish letters checked by screenshot). Text for the screen: printable ASCII through `StrChar`, everything else, and `& < >`, as `&#N;`. |
| `geralt_npc`: `inv.AddAnItem(name, 1)` then `inv.MountItem(ids[0])` with the names above (a name made by the plugin) | **VERIFIED**: every call true, `IsItemMounted` true. Without the scabbard items the swords sit on the back as bare blades; with them they sit in scabbards like the player's. |
| The peer's drawn sword in the puppet's hand (83e, protocol 33: STATE bits `W3C_STATE_STEEL` / `W3C_STATE_SILVER`, sent from `GetItemEquippedOnSlot(EES_SteelSword / EES_SilverSword)` + `IsItemHeld`, as `r4Player.ws:3068`) | `inv.MountItem(id, true)` puts an NPC's item in its hand (VERIFIED on a mob's weapon, `w3c_mob.ws`). Back to the back with `MountItem(id, false)`, else `UnmountItem` + `MountItem`: UNKNOWN. Whether the puppet's own AI sheathes it, and whether its swings with a sword in hand now run `FindAttackTargets`/`DoAttack` (`actor.ws:5056-5071`; the damage is dropped by our `ProcessAction` wrap, rule 6): UNKNOWN, scenario `puppet_sword`. The scabbard (slots 7, 8) is a separate item and stays on the back. |
| Changing a puppet's item without a respawn: `UnmountItem(id, true)` + `RemoveItem(id, 1)` for every item of that name (`GetItemsByName`), then add and mount the new one | **VERIFIED**: the armour went and the puppet was bare-chested within the next screenshot; the re-added armour mounted (true). A second item of the same slot replaces the first (the earlier one reads unmounted). |

Wire representation (T49): item names as printable ASCII, at most 48 characters, one LOOK packet per slot; the plugin
converts the text to a name for the scripts.

Puppet on a horse (T30 spikes 1–4, 2026-12-14, build 5.0.17; White Orchard road):

| What | Result |
|---|---|
| `CVehicleComponent.Mount` / `IssueCommandToMount` for an NPC rider | **REFUTED** from the code: `vehicleComponent.ws` (~186) returns unless `actorToMount == thePlayer`. |
| NPC mounting: `(CAIStorageRiderData)npc.GetScriptStorageObject('RiderData')`, `.PairWithTaggedHorse(npc, tag, range)`, then `SignalGameplayEventParamInt('RidingManagerMountHorse', MT_instant \| MT_fromScript)` (spike 1) | Pairing returns true for every rider. A vanilla `LoadResource('rider')` NPC mounts (`IsUsingHorse()` true, mount status mounted); `geralt_npc` never does (status dismounted): its behaviour graph has no riding. |
| Locomotion C (`SetGameplayMoveDirection` + `SetGameplayRelativeMoveSpeed`) on a horse ridden by a vanilla `rider`, on the horse or on the rider (spikes 1–2) | **REFUTED**: the horse does not move. `ActionMoveToAsync` on the rider returned false 26 of 26 times and the rider dismounted and walked away. |
| `geralt_npc.CreateAttachment(horse, '', Vector(0, -0.1, 0.95), EulerAngles(0, 0, 0))` on a riderless `LoadResource('horse')` horse, after `EnableCollisions(false)` (spikes 2–4) | **VERIFIED**: returns true; the NPC stays on the horse (distance 0.96 m) while the horse moves. Screenshot from behind (spike 3): two Geralts seated on two horses. The pose up close (legs through the horse) is UNKNOWN. |
| Locomotion C on that riderless horse (spike 4, back and forth along a road) | **VERIFIED** follows: error 1.5–6 m at a peak target speed of 2 m/s, up to 19 m when reversing from 6 m/s (the horse turns in a wide arc). Target speed `GetSpeed()`: rel 1 → 1.77 m/s, rel 3 → 6.12 m/s; `GetMaxSpeed()` 3.19 (not a clamp). Measured `GetVelocity()` on the horse reads 0 most of the time: useless as a check. |
| The same with `CAIHorseDoNothingAction` forced (`ForceAIBehavior(ai, BTAP_AboveEmergency2, ...)`) | **REFUTED**: the horse runs off in one direction (error grows to 106 m). **Superseded 2026-12-16 (T79):** locomotion C never turned the horse then (T74); with the turn by `AddCustomDelta` the forced tree (`new CAIHorseDoNothingAction in horse`, `OnCreated()`, `BTAP_AboveEmergency2`) follows the drive and stops the horse bolting from monsters (T79 row). |
| `horse.ActionMoveToAsync(pos, MT_Walk/MT_Run, ...)` re-issued every 0.5 s | **REFUTED**: false 65 of 65 times, the horse never moves. |
| Does locomotion C turn the riderless horse? (T74 spike, 2026-12-15, `ghost_horse`, 8 m circle at 0.9 m/s, heading logged every drive call) | **REFUTED**: `GetHeading()` stays at the rotation of its last teleport for seconds while `SetGameplayMoveDirection` asks for 80–120° off; the horse walks straight on in its heading (the heading of its position change equals `GetHeading()`), leaves the circle and is teleported every 4–5 s. At times it also stands still with the right heading: the orbit crossed obstacles (as T72). `mac.SetMaxMoveRotationPerSec(180.0)` every call changes nothing (**REFUTED**). Measured with a bad yaw (until T98: the orbiter's yaw faced the centre, so each teleport turned the horse 90° off its path). **Measured again 2026-12-16 with the right yaw** (`ghost_horse` with the turn switched off): the horse still walks straight off the 8 m circle, error 0.2 → 7.5 m within 8 s, then a teleport (2 in 11 samples): the refutation stands. |
| `mac.AddCustomDelta(Vector(0, 0, 0, 0), EulerAngles(0, d, 0))` on the riderless horse every drive call, d = `AngleDistance(move direction, GetHeading())` clamped to ±3° (~14 calls/s) | **VERIFIED** turns it: heading within ~1° of the move direction. On a clear 8 m orbit: mean error 1.47 m, max 1.64, 0 teleports in 30 samples; the same orbit without it: mean 4.03, max 7.17, 7 teleports. T74 turns at 45°/s from the time between calls. **Note 2026-12-16 (T78):** T74's ghost_horse orbiter ran on wall time, not on the wrong scale: the peer moved ~1.45 m/s of engine time (0.9 m/s wall at a 0.62 ratio) while advertising 0.9. On engine time at an honest 1.5 m/s: mean 1.23 m, max 1.33, no teleport; the conclusion stands. |
| How vanilla seats an NPC rider (2026-12-19, for S2) | **VERIFIED by reading**: `CBTTaskRidingManagerVehicleMount.OnMountFinishedSuccessfully` (`behavior_tree/tasks/rider/btBaseRidingManager.ws:51-104`): `ActivateBehaviors(['VehicleHorse'])`, `SetBehaviorVariable('MountType', 0)` (instant), `RaiseForceEvent('InstantMount')`, `SetBehaviorVariable('isPassenger', 0)`, `EnableCollisions(false)`, `CreateAttachment(horse, attachSlot)`; the horse task sets `rider` 1 and `isCart` 0 (`btHorseRidingManager.ws:58,80`). The slot is `''` with no offset (`btHorseRidingManager.ws:8`; `'root'` only for carts), so the saddle height comes from the riding animation. No horse slot named for a rider exists in the scripts (`seat` / `seat_passenger` are the boat's). |
| Our puppet's pose on its horse | **VERIFIED** (owner, Deck, 2026-12-19): it looks as if it stands inside the horse: `geralt_npc` keeps its standing graph and is lifted by `W3CPuppetSeat()` (0.95 m). |
| The vanilla sequence by hand on `geralt_npc` (`ActivateBehaviorsSync(['VehicleHorse'])`, the variables, attach at `''`, `InstantMount` retried) and on a `rider` as control, horses riderless | **VERIFIED (2026-12-19, spike `horse_seat`)**: on `geralt_npc` `ActivateBehaviorsSync(['VehicleHorse'])` returns false (graphs become `NpcOverlay`/none, all four variables false), `InstantMount` false for 3 s with and without the test check; attached at `''` it stands, pelvis 0.99 m above the horse root. On `rider` the graph activates (`VehicleHorse`/`NpcOverlay`), the variables set, `InstantMount` false with the test check but true without it, and it sits: pelvis 1.86 m above the root, 0.15 m off it. **`geralt_npc` has no `VehicleHorse` graph**: a seated puppet needs a template that has it (the `rider` one, wearing the peer's look) or a swap of templates while mounted. |
| Why `geralt_npc` never mounted in spike 1 | **Answered by the row above**: its behaviour graphs have no `VehicleHorse` (the activation fails before any AI tree runs). Earlier guess: the doc said its behaviour graph has no riding; the mount runs in a behaviour-tree task (`CBTTaskRidingManagerNPCHorseMount`, `btHorseRidingManager.ws:178-202`) that the `rider` template's AI tree has and `geralt_npc`'s may not, so the cause may be the AI tree. |
| A `rider` wearing the peer's look, and a hide/show swap (spike `horse_look`, for the mounted puppet) | **VERIFIED (2026-12-20, by screenshot)**: items from our own inventory added with `AddAnItem` + `MountItem` show on a `rider` (hair, swords, and the `head` category item `head_3` gives Geralt's face), but its template outfit and head stay drawn over the armour, pants, boots and gloves. With the rider's own drawables hidden (`GetComponentsByClassName('CDrawableComponent')`, 11 of them, `SetVisible(false)`) only the mounted items show and it looks like Geralt, on foot and seated (`InstantMount` true, pelvis 1.85 m above the horse root, as without the look). The guard's own weapon item stays in its hand (to remove from its inventory). `SetHideInGame(true)` on the rider and its horse hides them with every attached item (no item left floating); `false` shows them again at once. So a mounted puppet can be a second, pre-dressed `rider` kept hidden, swapped with the `geralt_npc` puppet by hide/show (no spawn or item load at the swap). UNKNOWN: how long the item meshes take to load (a check that every mounted item has its entity never passed in 4 s; some mounted items, such as food and bolts, may have none). |
| Rider's own state while mounted: `CActor.IsUsingHorse(true)` (mount status mounted), `(CNewNPC)GetUsedVehicle()` is the horse (`actor.ws:6408/6432`) | From the code; the player's values while riding are UNKNOWN in game (owner check). |

Driving approach (T31): a mounted peer's puppet sits attached to a riderless horse; the horse is driven like a puppet on
foot (locomotion C toward the lead point, the teleport fallback) with speeds mapped through the horse's table above,
and turned toward the move direction with `AddCustomDelta` (T74).

Jump and swim (T38 spike runs 1–2, 2026-12-14, build 5.0.17; White Orchard fixture, river at x 4.8, y 48.9: water
level 0.0, ground −3.2, found by `GetWorld().GetWaterLevel(p, true)` minus a `StaticTrace` down to the ground):

| What | Result |
|---|---|
| Player teleported into that water | **VERIFIED**: state `Swimming`, `IsSwimming()` true, `IsDiving()` false, Z −1.05 (water level − 1.05), `IsInAir()` false. `IsFalling()` reads true the whole time in water: useless as a check. |
| Player teleported 4 m up on land | **VERIFIED**: `IsInAir()` true from ~0.1 s into the fall until landing (~0.7 s), then false (`explorationStateManager.ws:1489`, state `EST_OnAir`). |
| `geralt_npc` driven into deep water with locomotion C, nothing else | Walks on the river bed (Z −3.3, 2.3 m below the swimming player): out of sight, and the puppet's 2 m height teleport would fire every time it sinks back. |
| `(CMovingPhysicalAgentComponent)mac.SetSwimming(true)` + `npc.SetIsSwimming(true)` (what the player's swimming state does) | **VERIFIED**: within 1 s the NPC floats at Z −1.05, the player's swimming depth, and locomotion C moves it (1.1–1.9 m/s at rel 1). It stays upright, chest-deep, in its walking pose: `geralt_npc` has no swim animation (screenshot run 2). `SetSwimming(false)` lets it sink back to the bed within 1 s. Adding `EnablePhysicalMovement(true)` changes nothing visible. |
| `btTaskManageSwimming`'s set (gravity off, animated movement off, no navmesh snap, swimming and diving on, physical movement on) | Holds whatever Z the NPC has (stayed 2–3 m under water in run 1); after undoing it the NPC stayed at its Z instead of sinking. Not usable. |
| `RaiseForceEvent('Jump')`, `RaiseForceEvent('jump')`, `RaiseEvent('JumpStart')` on `geralt_npc` | **REFUTED**: all return false, no animation. No NPC jump animation is known; a 3 m lift falls back to the ground in ~0.45 s (gravity works). |

Seen once in `ghost_swim` (T39): the player dropped in at the water surface ended on the river bed (Z −3.07) and still
read `IsSwimming()` true in every STATE; the puppet floated at −1.05 with no teleports, so a peer under water shows as
a swimmer at the surface. The scenario now places the player at swimming depth.

Driving approach (T39): a swimming peer's puppet gets `SetSwimming(true)` and ignores the height difference for the
teleport fallback (a diving peer is deeper than the puppet floats); the in-air state is not sent, since a puppet has no
jump to play and a jump stays under the 2 m height teleport.

Swim and jump animations, second try (T54 spike runs 1–4, 2026-12-14, build 5.0.17; same fixture and river):

| What | Result |
|---|---|
| `ActivateBehaviorsSync(['PlayerSwimming'])` on `geralt_npc` (the player's swimming graph, `swimming.ws:158`) | **REFUTED**: returns false and leaves the NPC with only its `NpcOverlay` graph (`GetBehaviorGraphInstanceName(0..2)` before: `Exploration`, `NpcOverlay`); no swim pose (screenshots). `SetBehaviorVariable('isSwimming', 1)` false. |
| `ChangeStance(NS_Swim)` (the stance swimming monsters use, `npc.ws:1998`) | **REFUTED**: false. |
| `SetBehaviorVariable('DodgeDirection', 0)` + `RaiseForceEvent('Dodge')`; `SetBehaviorVariable('JumpType', 1)` + `RaiseForceEvent('Jump')` / `RaiseEvent('Jump')`; the same after `ActivateBehaviorsSync(['Exploration'])` (true) | **REFUTED**: every call false, no animation. |

No swim or jump animation is reachable on `geralt_npc`: a swimming puppet stays upright, chest-deep (T39).

Boats (T54 spike runs 1–4, 2026-12-14, build 5.0.17; same river, screenshots):

| What | Result |
|---|---|
| `theGame.CreateEntity((CEntityTemplate)LoadResource('boat'), p, rot, true, false, false, PM_DontPersist)` with `p.Z = GetWorld().GetWaterLevel(p, true)` (`boatSpawner.ws:103`) | **VERIFIED**: a `W3Boat` with a `GetBoatComponent()`, slots `seat` and `seat_passenger` (`HasSlot(name, true)`); it floats with its origin at water level − 0.2. |
| Water under a point: `GetWaterLevel(p, true)` against a `StaticTrace` down to 200 m below it (T69, 2026-12-15; the scenario runs traced from 50 m above the point, the code from 1000 m above the level) | **VERIFIED**: in the White Orchard river by the fixture the ground hit lies more than 1 m below the level (boat spawned), on the fixture's meadow the ground is above it (refused). The trace ignores the water surface. |
| `boat.TeleportWithRotation(p, EulerAngles(0, yaw, 0))` every frame along a 2.5 m circle at 0.6 m/s | **VERIFIED**: the boat follows, 0–0.21 m behind the target (once 0.67 m), Z steady at −0.2 (once −0.69), no visible jumps between screenshots. `GetBoatComponent().GetLinearVelocityXY()` reads 0 with short spikes: useless, the speed comes from positions as for a horse (T31). Its facing was measured with a bad yaw (until T98: the orbiter's yaw pointed at the circle's centre, so the boat went sideways); the position rows stand, how the boat faces along its path is not checked by any scenario. |
| `geralt_npc`: `ActivateBehaviorsSync(['VehicleBoat'])` (true), `SetBehaviorVariable('isPassenger', 0)` (true), `RaiseForceEvent('InstantMount')` (false), `EnableCollisions(false)`, `CreateAttachment(boat, 'seat')` (true) (`btBaseRidingManager.ws:67-98`) | **VERIFIED**: the NPC stays at the helm, 3.27 m from the boat's origin, while the boat moves; it stands (no sitting pose). Graphs after: `VehicleBoat`, `NpcOverlay`. |
| Such a boat and the local player: `boat.OnInteractionActivationTest("mountExplorationInteraction", thePlayer)` | Returns true: the player could board a puppet's boat (`boatComponent.ws:170` mounts when it has no user). A puppet's boat needs a guard. |
| Player on a `PM_DontPersist` boat's deck, `boat.GetBoatComponent().Mount(thePlayer, VMT_ImmediateUse, EVS_driver_slot)` (`vehicleComponent.ws:130`) | Stuck in state `MountBoat` for 15 s (runs 2–3; also 2 s after the spawn). The riding manager finds the boat by `EntityHandleSet` (`mountBoat.ws:72`), which needs a persistent entity. |
| The same on a `PM_Persist` boat (run 4; the boat destroyed at the end, saves unchanged) | **VERIFIED**: within 1 s state `Sailing`; `IsSailing()`, `IsUsingBoat()`, `IsUsingVehicle()` true; `GetUsedVehicle()` is the boat; the player is at the helm, 3.4 m from the boat's origin; `boat.GetWorldPosition()` and `GetHeading()` read the boat. |

Driving approach (T55): a sailing player sends its boat's position and heading (`(W3Boat)GetUsedVehicle()`) with speed
measured over 0.5 s; the peer's puppet stands at the helm (`seat`) of a `PM_DontPersist` boat that is teleported every
frame toward the latest state. Players cannot board a puppet's boat: its interaction components
`mountExplorationInteraction` and `mountExplorationInteractionPassenger` are switched off every frame
(`GetComponent(name).SetEnabled(false)`; `boat.ws` OnAreaEnter switches them on when the player comes close).
`@wrapMethod(W3Boat) function OnInteractionActivationTest(interactionComponentName : string, activator : CEntity) : bool`
does not compile (the game disables the mod, 2026-12-14; T55): `W3Boat` is an `import class`, which may be why.
The boat's trigger area `OnBoatTrigger` (`boat.ws` OnAreaEnter: `SetIsOnBoat(true)`, sprint and horse call blocked)
is switched off right after the spawn (`GetComponent("OnBoatTrigger").SetEnabled(false)`); VERIFIED in `ghost_boat`:
the component exists on a spawned boat, and the swimming player next to the circling boat never reads `IsOnBoat()`.

### 1.8 `GetGuidHash` stability, part 1 (VERIFIED in game 2026-12-13, spike T22a)

Setup: one save in White Orchard (village by the notice board), loaded twice in two launches on the dev
machine; `FindGameplayEntitiesInRange(ents, thePlayer, 30.0, 1000, '', FLAG_ExcludePlayer)` dumped 20 s and
60 s after the load (186 entities). Entities matched by template path and position (< 1 m).

| Kind (by cast) | n | Hash shape | Within a launch | Across launches |
|---|---|---|---|---|
| `W3Container` (layer-placed decoration sets, shelves, crates) | 37 | large, full int range | 37/37 same | **37/37 same** |
| Other gameplay entities (notice board, doors, interactive objects; most layer-placed) | 124 | large, full int range | 124/124 same | **124/124 same** |
| `CNewNPC` (community villagers, animals, a quest NPC `quests\secondary_npcs\prologue_smith.w2ent`) | 25 | small, ~66 600–68 400 | same while matched | **11 same, 8 differ by 2–4, 6 moved** |
| Dynamically created gameplay entity (`food_1_40m_vegetable_nomesh.w2ent` at 0,0,0) | 1 | small (68 181) | — | — |
| The player | 1 | small (67 443) | same | same (by chance of spawn order) |

Reading (INFERRED from the shape): entities placed in a layer carry a GUID from the world data, so their hash
is stable; runtime-spawned entities (community NPCs, animals, quest-spawned NPCs, the player) get a small
sequential id in spawn order, which shifts as soon as spawn order differs (the 8 that differ are the ones that
spawned after streaming: the smith, chickens, a group of villagers). No duplicate hashes within one dump.
Consequence: `GetGuidHash` can name layer-placed objects (containers, doors, boards) between peers if part 2
confirms it across machines; it **cannot** name NPCs. NPC identity needs another key (e.g. template path +
spawn point, or host-assigned ids).

Also verified with this spike: an `@addMethod(CR4Game)` method can be called from another class as
`theGame.Method()`, and that method reads and writes an `@addField(CR4Game)` field (only direct
`theGame.field` access fails to compile, §1.7). A pure-script autoload works this way: mark the time in
`OnEnteredMainMenu`, call `LoadLastGameInit()` from the `CR4Game.OnTick` wrap 12 s later.

### 1.9 Monster identity and control (VERIFIED in game 2026-12-16, spike T84/T85, Group 32)

Setup: white-orchard fixture; spot S = (-110.9, 16.7, 5.4), where a wild wolf pack roams (T79). Temporary probes (not
committed) dumped every `CNewNPC` within 150 m (`FindGameplayEntitiesInRange`): template (`GetReadableName()`),
position, `GetGuidHash()`, and the `GetGuidHash()` of `GetParentEncounter()`. Five launches: L1 and L2, identical loads
straight to S, dumps at 30 s and 60 s; then A (straight to S), B (first 70 m east of S for 20 s, then S) and C (as A), each
with d1 (30 s at S, 45 s in B), then one wolf killed (A, B) or the encounter switched off (C), d2 10 s later, 300 m away
on the navmesh for 60 s, back at S, d3 30 s later. One machine: "across machines" is only approximated by launches.
Wolf counts below include the alpha.

| Question | Result |
|---|---|
| Same wolf, same `GetGuidHash`, between launches? | **REFUTED**, even for identical loads: 7 vs 8 wolves, different hashes, two numbers that recur sit at other positions (spawn-order ids as in §1.8). Wolves roam, so position is no key either. |
| Within one session, while the pack stays spawned? | **VERIFIED**: d1 → d2, every wolf kept its hash (positions drifted up to 35 m); a killed one stays listed with `IsAlive()` false. |
| After leaving 300 m for 60 s and coming back? | **REFUTED**: the pack respawns with all new hashes and another count (8 → 6 in A, 8 → 7 in B). |
| Group key | **VERIFIED** stable across launches on one machine: the wolves' parent encounter hash was 2091581588 in all 5 launches, both arrivals, before and after the respawn (the village community's -1908789730 likewise). Across machines: **UNKNOWN** (INFERRED stable: a `CEncounter` is placed in the world data, like the layer entities of §1.8). One wolf in some launches has no parent encounter (0; `BTTaskEncounterCheck` sets it, `btTaskEncounterCheck.ws:16`) and survived the trip away. |
| Composition | 6–8 wolves, one of them `wolf_lvl1__alpha`, the rest `wolf_lvl1`: L1 7, L2 8, A 8 then 6 after the respawn, B 8 then 7, C 7. Counts differ, so "encounter + template + n-th" is no key either. |
| Can a client switch off its own pack? | **VERIFIED** (C): `enc.EnableEncounter(false); enc.ForceDespawnDetached();` (vanilla nests and rifts use the first, `riftEntity.ws:57`) removed all 7 wolves within 10 s, and none came back after the trip away and back. |
| `CNewNPC.IsMonster()` for a wolf | false (`actor.ws:1692`); filter by template path instead. |
| Stop a monster's AI | **VERIFIED** (T85, spawned `wolf_lvl1`): `tree = new CAIDoNothingAction in npc; tree.OnCreated(); id = npc.ForceAIBehavior(tree, BTAP_AboveCombat)` (as `DogNPC.ws:192`): it stands still (0 m in 10 s). `npc.CancelAIBehavior(id)` returns true and it walks again. Verified only on a wolf that was not fighting; under hits or signs `BTAP_AboveEmergency2` may be needed, as on the horse (T79): UNKNOWN. |
| Drive it by script | **VERIFIED**: with the AI stopped, `mac.SetMoveType(MT_Run); mac.SetGameplayMoveDirection(h); mac.SetGameplayRelativeMoveSpeed(2.0)` moved it ~6 m/s; `Teleport` works. |
| Set its health | **VERIFIED**: `SetHealthPerc(0.5)` takes a fraction (`actor.ws:948`); `GetHealthPercents()` then reads 0.500. |
| Kill by script | **VERIFIED**: `Kill('src', true)` → `IsAlive()` false, health 0. `Kill` builds a damage action and calls `theGame.damageMgr.ProcessAction` (`actor.ws:1785-1796`). |
| Intercept damage before it applies | **VERIFIED** for scripted actions: `@wrapMethod(W3DamageManager) function ProcessAction(act : W3DamageAction) : void` that returns without `wrappedMethod(act)` for a chosen victim left its health unchanged (a 50-point scripted hit; also a `Kill`, so a host's kill must pass such a block). A real hit in game (T104 spike, white-orchard fixture, wolves of encounter 2091581588, the player teleported 1.6 m from a pack wolf facing it): **VERIFIED** both ways. A wolf's bite reaches the wrap as `attacker` = the wolf, `victim` = the player, melee, one `RendingDamage` entry of 147–417 (16 hits); the player's own sword swing, started by script with `thePlayer.SetupCombatAction(EBAT_LightAttack, BS_Pressed)` (the input handler's call; it also draws the steel sword), reaches it as `attacker` = the player, melee, `BludgeoningDamage` 4.7–4.9 + `SilverDamage` 0.9–1.0, `GetDamageValueTotal` 5.6–5.9 against a dealt 4.9–5.2 (2 hits, health 75 → 69.8). One `ProcessAction` per landed hit, `causer` NULL. `GetDamageValueTotal` is the raw value before the victim's resistances; `GetDamageDealt` after the processing. `SetImmortalityMode(AIM_Invulnerable, AIC_Default)` did **not** keep the player's health (3500 → 65 in about 60 s): do not count on it in a scenario with live monsters. Bolts, signs, bombs: through `ProcessAction` by reading only (below). From the vanilla code (**VERIFIED by reading**): melee `OnPreAttackEvent` (`actor.ws:5017`) → `DoAttack` (5073, 5102; `r4Player.ws:9948`) → `Attack` (5520) → `ProcessAction` (5616; `r4Player.ws:12400` → 12416); signs `signProjectiles.ws:125, 219, 227, 240, 520`, Yrden `yrdenEntity.ws:833`, Quen `quenEntity.ws:614`; bolts `playerBoltProjectile.ws:84`, arrows `arrowProjectile.ws:620`; bombs `petard.ws:1225`; damage over time `dotEffect` → `effectManager.CacheDamage` → `PerformUpdate` → `ProcessAction` (`effectManager.ws:186`). Health drops in `CActor.OnTakeDamage` (`actor.ws:2509`), called from that processing. Direct drains outside it: fall damage (`btTaskFalling`), `btTaskDrainStat`, `heartMiniboss`, `hit_based_npc`, `phantomWeaponManager`. |
| Compile pitfall | A probe with `IntToString((int)(entity != NULL))` and a name literal passed to a `string` parameter (`Initialize(..., 'src', ...)`) failed to compile (the game disables the mod silently, §runtime 15); with an `if` and a string literal it compiled. Which of the two it was: UNKNOWN. |

Consequence for M4: no game key names one monster across launches or respawns. The host assigns ids to the monsters
it spawns or adopts and sends them; a client switches off the matching encounter (its hash as the group key) and spawns
puppets for the host's ids, AI stopped and driven like the player puppet. Hits are caught in
`W3DamageManager.ProcessAction` and sent to the host; the host's results (health, kill) are applied on the client
through a path the interception lets through. Open before M4 builds on it: the encounter hash on two machines; a real
player hit reaching the wrapper; monsters with no parent encounter (0 above); how a client finds a `CEncounter` by hash
before its pack spawns; the AI priority under combat.

Monster puppets on a client (Sprint 33, `scripts/w3c_mob.ws`, scenarios `mob_client`, `mob_fast`, `mob_nonhost`; the
fakeclient as player 1 and world authority sends the pack of encounter 2091581588 as 6 wolves on wall time):

| Question | Result |
|---|---|
| Claim and switch-off from the authority's MOBS | **VERIFIED**: the local encounter (found through a monster with that parent hash within 150 m) is switched off on the first scan after the claim; 20 s after the arrival none of our wolves of that hash is alive; 6 puppets are up. A peer that is not the authority changes nothing in 60 s (`mob_nonhost`). |
| `EnableEncounter(true)` after the release | **VERIFIED**: 30 s after the release 7 of our wolves of that hash are alive again. The release came within 6 s of the last MOBS (5 s timeout). |
| Does locomotion C turn a driven wolf with its AI stopped? | **REFUTED**, as the horse (T74): its facing stayed 117–144° off the move direction and it ran away from its target. `mac.AddCustomDelta(Vector(0,0,0,0), EulerAngles(0, d, 0))` with d = `AngleDistance(move direction, GetHeading())` clamped to 180°/s turns it (facing within 5–40°). Measured with the pack ~120 m away (see the speed row): whether a wolf next to the player turns without it is **UNKNOWN**; the turn stays (next to the player the puppets keep up with it). Measured with a bad yaw (until T98: spawned facing the centre) and 120 m from the player. **Measured again 2026-12-16 with the right yaw, the pack next to the player** (`mob_client` with the turn switched off): facing 99–149° off the move direction, moving away from the aim point (toward −0.75…−0.98), about one catch-up teleport per wolf a second, mean error 3.60 m against 2.49–2.73 with the turn: the refutation stands, the turn stays. |
| Speed of a driven wolf | **VERIFIED**, next to the player (the pack within ~30 m, `--follow`): at a trot (4–11 m circles, ~2.45 m/s of engine time) the puppet runs 4–5.5 m/s at relative speed 2.3–3.3 and trails by 2.5–2.7 m on average (6 runs; samples 1.7–4.1), no teleport while sampling. At a run (20–25 m circles, 5.8 m/s) it makes only 2.7–4.0 m/s at `MT_Sprint` and relative speed ~3.9, catches up by teleport (8 m threshold, a jump per wolf every 7–12 s) and trails by 2.2–3.1 m (2 runs). Why a wolf sprints slower than the player's 6.66 m/s at relative speed 4 is **UNKNOWN** (its move-type speeds or behaviour graph): needed for combat (M4). **Corrected 2026-12-16:** an earlier row measured 1.8–2.9 m/s at a run and a 2.8–3.0 m trail at a trot with the pack ~120 m from the player (the orbiter centred on the fixture's start): at the edge of streaming the puppets are throttled, so those numbers were not the wolf's limit. |
| `IsAlive()` right after `Kill('w3c', true)` | **VERIFIED**: stays true for a while (≥1 s): kill once, by a flag. |
| `GetInventory().EnableLoot(false)` at spawn | **INFERRED** no loot: the corpse's `GetItemCount()` 2 s after the death equals the live wolf's (1 and 1; loot comes in the death task, `btTaskDeath.ws:572`). Whether the corpse can be looted in the UI is **UNKNOWN**. |
| Player far from a switched-off encounter | Switched on again while still claimed once the player is over 150 m from the spot of the monster that revealed it (an encounter that streams out leaves a NULL handle and its saved flag off). From code only, not run in the game. |
| Host side (Sprint 34, T95, `mob_host`) | **VERIFIED**: as world authority the game finds its monsters within 150 m (`FindGameplayEntitiesInRange`, `GetReadableName()` containing `wolf_lvl1`, alpha included, sent as code 1), groups them by parent encounter hash, gives each an id and sends it: the recorder got ~1230 MOBS of 2091581588 in ~60 s, 7 wolves, one id each, all within 150 m of S (3 runs). The script sets the records, then `W3C_SetMobs` publishes them as one pack. |
| `CEncounter.enabled` is a `saved` var (`encounter.ws:8`) | Handled (T99): `OnSaveStarted` sets the flag of every claimed encounter back on (the var alone, not `EnableEncounter`), `OnSaveCompleted` sets it off again; a save that never completes is undone by the tick after 20 s; no new takeover while a save runs; on again through `EnableEncounter` only after the flag is set back off. **VERIFIED** with the events raised by the script (`mob_save`: on during, off after, off again 22 s after a lone start, none of our wolves spawned). **UNKNOWN**: whether the engine writes the world after `OnSaveStarted` returns (a scripted `SaveGame` ends the game in a test session, see the T101 row). |
| Hits on monster puppets (T105/T106, `scripts/w3c_mob.ws`, scenarios `mob_hit_client`, `mob_hit_host`) | **VERIFIED** 2026-12-16. Client: a `@wrapMethod(W3DamageManager) ProcessAction` swallows every action whose victim or attacker carries `W3CMobTag()` except our own `Kill` of the puppet (a field flag around the call, read through an `@addMethod` accessor); a hit with `attacker == thePlayer` on a puppet of the current pack runs through the vanilla processor in simulate mode and goes to the authority as a HIT with `RoundMath(GetDamageDealt())` (T109; T105 sent `RoundF(GetDamageValueTotal())`), a DoT tick is swallowed. The player's real swing (`SetupCombatAction(EBAT_LightAttack, BS_Pressed)`, 1.6 m from the puppet) lands only once the puppet is `SetAttackableByPlayerPersistent(true)` and `SetTemporaryAttitudeGroup('hostile_to_player')`: as `friendly_to_player` and not attackable (the Sprint 32 neutralisation) 60 swings with the puppet as target reached `ProcessAction` 0 times (run 2); hostile, 2 swings sent HITs of 26 and the puppets' health stayed (run 3); its AI is stopped, so it never attacks. Host: the HIT is applied as `W3DamageAction` (attacker the sender's puppet or NULL, source "w3c_hit") with `DAMAGE_NAME_DIRECT`: with `DAMAGE_NAME_PHYSICAL` 218 HITs of 40 left a wolf at 75 health (the action's power stat is 0 for an action built in script, `GetAttackersPowerMod`, and every non-direct type is scaled by it), with direct damage 75 → 35 → 0, dead. Direct damage skips the victim's resistances, so the client sends what its hit deals, resistances included (T109, next row); with the raw total instead, a remote hit landed off by the attacker's power and the monster's resistances. Effects that do not go through `ProcessAction` (an Aard knockdown, a Yrden slow) still play on the client's hostile puppet while the authority's monster is untouched: a visual desync until the next MOBS position. Our hit's effects (burning, knockdown) are not applied to the puppet; since T110 each one that passes vanilla's roll on the puppet (`AddEffectsFromAction`: a sign's power against the resistance, else the apply chance; a failed Aard staggers) goes to the authority as an EFFECT; a DoT tick of ours on a puppet would be swallowed (T110). Hostile puppets keep the player in combat mode nearby as real monsters do (no meditation, no fast travel): not checked in game. |
| Signs, bolts and bombs on a puppet (T113 spike, 3 runs, `mob_hit_client` extended) | **VERIFIED** 2026-12-16, player 1.6–6 m from a live puppet, stamina topped up, `SetForceCanAttackWhenNotInCombat(2)`. Aard: `GetWitcherPlayer().SetEquippedSign(ST_Aard)` + `SetupCombatAction(EBAT_CastSign, BS_Pressed)` reached the wrap at 2.5–4 m (not in run 1), attacker the player, `IsActionWitcherSign()`, damage 0, one effect `EET_KnockdownTypeApplicator` (enum value 10, duration 0, chance 1): no HIT (damage below 1); before T110 the knockdown never reached the authority. Igni (same calls, `ST_Igni`): reached the wrap at 2.5 m only (two actions, not at 4 m), dealt 100 (fire), one effect `EET_Burning` (18): sent as HIT 100; the burning was not sent before T110. Crossbow: `AddAnItem('Crossbow 1')`, `EquipItem`, `SelectQuickslotItem(EES_RangedWeapon)`, `SetIsAimingCrossbow(true)`, `SetupCombatAction(EBAT_ItemUse, BS_Pressed)`, then `BS_Released` 0.5 s later: every bolt landed on a puppet (not always the one faced), `IsActionRanged()`, raw 9, dealt 10.05–11.30, no effect: sent as HIT. Bomb (`Grapeshot 1`, ammo 2, `EES_Petard1`, selected, delay 0, pressed then released 0.7 s later): not thrown, ammo still 2: why the input path does not throw is **UNKNOWN**; a direct throw works (next row). In all runs the puppet's health stayed 75 and `GetBuffs()` on it stayed empty: an effect in our simulated action is not applied to the puppet. |
| A bomb thrown by script at a puppet (T119 spike, `mob_hit_client`) | **VERIFIED** 2026-12-17, 1 run: as the horseback throw does it (`useVehicle.ws`), no input: `ids = GetInventory().AddAnItem('Grapeshot 1', 1)`, `petard = (W3Petard)GetInventory().GetDeploymentItemEntity(ids[0], <hand height>, , true)`, `petard.Initialize(this, ids[0])`, `petard.ThrowProjectile(<target>)`. The explosion's action (`petard.ws` ProcessEffect: `Initialize(GetOwner(), target, this, 'petard', ...)`, attacker the thrower, causer the petard) reached the wrap as ours on the first throw from 4 m and went out as a HIT. A bomb's own effects (burning, poison) go through the same roll as any non-sign effect (`applyChance`, T110): by reading, not run (Grapeshot has none). Bolts at an orbiting puppet: aim where it will be (its velocity × 0.8 s), else 6 of 6 missed once (T120). |
| Monster nests round the `white-orchard` fixture (T125 spike, scenario `nest_find`) | **VERIFIED** 2026-12-17, 1 run. `FindGameplayEntitiesInRange(ents, this, 4000.0, 100, '', 0, NULL, 'CMonsterNestEntity')` from the fixture's start finds 3 nests, all ghoul nests, `interactionOnly` 1 (only a bomb by interaction or our script blows them; `OnFireHit`/`OnAardHit` do nothing): `lw_hengestone_ghoulnest_pin` at (-29.6, 417.9, 14.2), 435 m away, encounter `GetGuidHash` -1439519343; `lw_monster_nest_ghoul5` (550.8, 33.8, 14.1), -681126541; `lw_ghouls_nest01` (499.9, 235.8, 20.0), -1345245114. 25 s after a teleport 12 m from the first: two `characters\npc_entities\monsters\ghoul_lvl1.w2ent` of that encounter, 13.8 and 21 m from the nest (a black bear of another encounter 71 m away). Blown by script without the player's animation, from `@addMethod(CMonsterNestEntity)`: `GetEncounter(); wasExploded = true; interactionComponent.SetEnabled(false); GotoState('Explosion')`: 15 s later `wasExploded` 1, tag `WasDestroyed`, state `NestRebuilding` (this nest rebuilds: `NestDestroyed` calls `encounter.EnableEncounter(false)`, then the game-time schedule `nestRebuildSchedule` re-enables it once the player is out of the encounter area). `encounter.IsEnabled()` still read 1 after it: whether the encounter spawns again before the rebuild is **UNKNOWN**. Reading or setting the nest's fields (`nest.wasExploded`, `nest.encounter`, `nest.interactionComponent`) from a `CR4Player` method did not compile (the mod was disabled, no log line; not bisected): go through an `@addMethod(CMonsterNestEntity)`. Explosion also gives the local player the nest's XP and adds its facts. |
| Burning added by script on the authority's wolf (T110 spike, `mob_host` extended) | **VERIFIED** 2026-12-16: `npc.AddEffectDefault(EET_Burning, NULL, "w3c")` and `AddEffectDefault(EET_Burning, thePlayer, "w3c")` on two live wolves (level 5, 75 health; player level 1) both returned 3 and burned the same: 3 s, 75 → 73.0 → 70.9 → 68.7 → 67.1 (about 2.6 a second), then the buff was gone. The default strength does not depend on the creator here. Whether a player's Igni burning (sign intensity, skills) burns harder than the default: **UNKNOWN** (Igni's 100 damage kills a 75-health wolf at once). |
| `RoundF(x)` (core/math.ws, imported) | **VERIFIED** 2026-12-16: truncates, as the T109 check found: 24.93 → 24, 31.99 → 31, 27.95 → 27. Rounding to nearest is `RoundMath(x)` (core/math.ws:175, script; vanilla rounds kill XP with it). |
| Simulated damage on a puppet (T112 spike, T109) | **VERIFIED** 2026-12-16: `act.SetSimulateOnly(true)` + `act.SetIgnoreImmortalityMode(true)` before the vanilla `ProcessAction` (`wrappedMethod`) on an invulnerable puppet: its health stays (75 → 75, 4 hits), `GetDamageDealt()` is what the hit deals with the attacker's power, crits and the victim's resistances: 27.8, 25.8, 29.8, 31.2 against `GetDamageValueTotal()` 23.2, 26.8, 24.8, 25.9 (the raw total is before the power stat, so it is neither an upper nor a lower bound), `GetEffectsCount()` 0. Reading `act.processedDmg` from our wrap did not compile (with an `int` concatenated without `IntToString` in the same change: not isolated). |
| Kill XP for a puppet (T112 spike, T111) | **VERIFIED** 2026-12-16: `CalculateExperiencePoints()` on a puppet was 0 (modDamage 0), on the authority's wolf of the same template 3 (modDamage 1500): the authority's wolf holds `mon_wolf_weapon` (category `monster_weapon`) in hand, whose abilities carry `RendingDamage`; the puppet has the item unmounted. `MountItem(id)` alone: still 0; `MountItem(id, true)` (to hand, `IsItemHeld` true): 3, RendingDamage 150 against 300 on the authority's (its weapon abilities are listed twice: why, **UNKNOWN**; the XP cap of 5 + 4 × level evens it out for low levels). Vanilla awards kill XP in `npc.ws` `OnDeath` when `ShouldGiveExp(attacker)`: the victim hostile to the player and the attacker the player, or friendly within 30 m, or within 20 m an attacker that is not an actor (NULL included) or is in the party; so `Kill(source, true, thePlayer)` awards it (with the fatal-blow bonus) and `Kill(source, true, <the monster itself>)` does not. XP is relative to the receiving player's level (`lvlDiff`, ÷4 below level 30, ÷2 from it, rules from 35): each client works it out for itself. Accepted limits: credit counts a HIT the plugin queued, also one the authority then refuses (XP is local to the player and changes no one else's game); a puppet killed twice (the engine removed its corpse) gives XP once. Effects in our simulated action (Aard's knockdown, Igni's burning) were not applied to the puppet (T113 spike, next rows); heavy attacks and oils are not checked, as is a puppet's own damage action reaching the wrap (swallowed by the attacker's tag, not observed). A DoT tick of ours on a puppet (`IsDoTDamage`, attacker the effect's creator) is swallowed, not sent: one HIT a frame would fill the event queue, and rounded per tick it is lost or doubled (T110). |
| What stops a puppet dying outside our wrap (T105) | **UNKNOWN in game until the first run; chosen by reading.** The puppets keep `AIM_Invulnerable` (set at spawn, not `AIM_Immortal`): `ProcessActionDamage` (`damageManagerProcessor.ws:482-495`) sets all processed damage to 0 for an invulnerable victim unless `action.GetIgnoreImmortalityMode()`; `AIM_Immortal` only clamps to 1 health left (`:498-504`) and would let a bypassing hit lower the puppet's health. `Kill('w3c', true)` builds its action with `SetIgnoreImmortalityMode(true)` (`actor.ws:1779`), so it kills an invulnerable actor too (the direct-damage branch, `:530`, also lets it through; `mob_client` already kills puppets this way). What remains if it does not hold (T104: invulnerability did not keep the player's health, cause unknown): a hit that bypasses `ProcessAction` (bolts, signs, bombs, heavy attack were read as going through it, not run in game; fall damage and the drains listed above do not) lowers the puppet's local health only; the authority's monster is untouched. If it ever kills the puppet the client has a corpse that MOBS keeps moving: **a desync**, not a missed hit. It is never a double hit: a hit through `ProcessAction` is swallowed and sent once. Bolts, signs, bombs and the heavy attack stay UNKNOWN in game (T104 ran a wolf bite and a light swing only). |
| Clocks | The puppet's velocity is the change of the sent positions over the receiver's engine time (window ≥ 0.25 s: the sender's positions step); the drive uses the same clock, so a sender on another engine/wall ratio needs no conversion. |


---

## 2. Player state to send

| Data | API | file:line | Kind | Status |
|---|---|---|---|---|
| Position | `CNode.GetWorldPosition() : Vector` | `engine/node.ws:24` | native | VERIFIED |
| Rotation / yaw | `GetWorldRotation() : EulerAngles`, `GetHeading() : float` | `node.ws:27/39` | native | VERIFIED |
| Heading convention | `VecFromHeading(h)` (`core/math.ws:386`) points along heading `h` in degrees counter-clockwise from +Y | native | **VERIFIED** (Sprint 34, T97): a filter `VecDot2D(VecNormalize2D(step), VecFromHeading(yaw)) > 0.9` rejected every step of a counter-clockwise orbit (x = r cos a, y = r sin a) sent with yaw a + 90°, and passed them with yaw a (7 scenarios). Until then the orbiter sent a + 90°: its puppets faced the orbit's centre after a teleport, while standing and at spawn (see the rows marked "bad yaw"). |
| Another machine's engine clock | **VERIFIED** (Sprint 34, T97/T98): our engine time runs 0.58-0.67 of wall time here, so a peer's speed (m/s of its engine time) is off on our clock by the ratio of the clocks. The puppet measures that ratio: distance of the peer's on-foot STATEs along its heading over sent speed times our time, per 10 m, windows outside 0.4-2.5 skipped, smoothed by halves. Measured 0.605-0.621 for an orbiter at 0.6, 1.566-1.633 at 1.6, 1.539-1.585 on wall time, 0.996-1.036 on our clock. Without it a peer whose clock runs slower is shown sprinting while it runs, and one whose clock runs faster never sprints and trails 4-7 m (`ghost_skew_slow`, `ghost_skew_fast`). Measured on foot only: a peer that stays on a horse or in a boat keeps ratio 1 until it walks 10 m (UNKNOWN whether that shows in play). |
| Speed (m/s) | `CMovingAgentComponent.GetSpeed()`, `GetCurrentMoveSpeedAbs()` | `game/components/movingAgentComponent.ws:81/23` | native | VERIFIED |
| Relative speed (0..~2: walk/run/sprint) | `GetRelativeMoveSpeed()` | `movingAgentComponent.ws:84` | native | VERIFIED |
| Velocity vector | `GetVelocity()` | `movingAgentComponent.ws:110` | native | VERIFIED |
| Component access | `CActor.GetMovingAgentComponent()` | `game/actor.ws:1012` | native | VERIFIED |
| On ground / physics state | `CMovingPhysicalAgentComponent.IsOnGround()`, `GetPhysicalState()` | `movingAgentComponent.ws:257/209` | native | VERIFIED |
| Run/walk/sprint flags | `CPlayer.GetIsRunning()`, `GetIsWalking()`, `GetIsSprinting()` | `player.ws:1445/1455/1384` | script | VERIFIED |
| High-level state | `GetCurrentStateName() : name` | `core/object.ws:30` | native | VERIFIED. Player states: Exploration, Combat, CombatSteel, CombatSilver, CombatFists, CombatSword, Swimming, HorseRiding, MountHorse, DismountHorse, Sailing, SailingPassive, MountBoat, DismountBoat, PlayerDialogScene, Meditation, MeditationWaiting, Unconscious, TraverseExploration, AimThrow, Skating, UseGenericVehicle, Attached, ... (`game/player/states/*`). Good compact "animation class" to send as a `name`. |
| Combat | `CActor.IsInCombat()` | `actor.ws:562` | native | VERIFIED |
| Combat state/stance | `CPlayer.IsInCombatState()`, `CR4Player.GetPlayerCombatStance()`, `GetCurrentMeleeWeaponType() : EPlayerWeapon` | `player.ws:460`, `r4Player.ws:10026/3084` | script | VERIFIED |
| Target | `CActor.GetTarget() : CActor` | `actor.ws:538` | native | VERIFIED |
| Health | `CActor.GetHealth()`, `GetMaxHealth()`, `GetCurrentHealth()` | `actor.ws:2391/2414/2429` | script | VERIFIED |
| Stamina / toxicity / any stat | `GetStat(EBaseCharacterStats, optional ignoreLock)`, `GetStatMax`, `GetStatPercents` (`BCS_Vitality`, `BCS_Stamina`, `BCS_Toxicity`, `BCS_Essence`, ...) | `actor.ws:2470/2478/2495` | script | VERIFIED (the enum itself is native) |
| Level | `W3PlayerWitcher.GetLevel()` | `playerWitcher.ws:9348` | script | VERIFIED |
| Equipped item ids | `GetItemEquippedOnSlot(EEquipmentSlots, out id)`, `GetEquippedItems()` | `playerWitcher.ws:5972/6015` | script | VERIFIED |
| Item name | `inv.GetItemName(id) : name` | `components/inventoryComponent.ws:589` | native | VERIFIED. Send names, not `SItemUniqueId`s (ids are local). |
| Appearance | `CActor.GetAppearance() : name` / `SetAppearance(name)` | `actor.ws:1224/1221` | native | VERIFIED |
| Horse | `CPlayer.GetIsHorseMounted()`, `CActor.IsUsingHorse()`, `CR4Player.GetHorseCurrentlyMounted() : CNewNPC`, `GetHorseWithInventory()` | `player.ws:1607`, `actor.ws:6432`, `r4Player.ws:14870/14866` | script | VERIFIED |
| Vehicle | `CActor.GetUsedVehicle()`, `IsUsingVehicle()`, `IsUsingBoat()` | `actor.ws:6408/6421/6456` | script | VERIFIED |
| Boat | `CPlayer.IsSailing()` | `player.ws:2476` | script | VERIFIED |
| Swimming / diving | `CActor.IsSwimming()`, `IsDiving()`, `CR4Player.IsInShallowWater()` | `actor.ws:6764/6766`, `r4Player.ws:15190` | script | VERIFIED |
| In air | `CActor.IsInAir()` | `actor.ws:716` | script | VERIFIED |
| Is Ciri | `CR4Player.IsCiri()` | `r4Player.ws:1440` | script | VERIFIED |
| Interior | `CR4Player.IsInInterior()` | `r4Player.ws:434` | native | VERIFIED |
| Behaviour graph var | `CEntity.GetBehaviorVariable(name, default) : float` | `engine/entity.ws:220` | native | VERIFIED. Useful vars, by usage count: `playerSpeedForOverlay`, `combatActionType`, `AttackType`, `playerAttackType`, `DodgeDirection`, `isHoldingWeaponR`, `SelectedWeapon`, `inJumpState`. |
| Anim events | `CGameplayEntity.AddAnimEventCallback(event, funcName)` | `game/gameplayEntity.ws:99` | native | VERIFIED (player registers `EquipItem`, `UseItem`, ... at `player.ws:269+`). |

Mount/dismount events (script, wrappable): `CVehicleComponent.OnMountStarted(entity, slot)` / `OnMountFinished` /
`OnDismountStarted` / `OnDismountFinished` (`game/vehicles/vehicleComponent.ws:36/53/67/68`), overridden in
`W3HorseComponent` (`game/vehicles/horse/horseComponent.ws:272/322/356/388`).

---

## 3. Spawning and driving remote players

### 3.1 Creating / destroying
| API | file:line | Kind | Notes |
|---|---|---|---|
| `LoadResource(path : string, optional isDepotPath : bool) : CResource` | `core/resource.ws:6` | native | `isDepotPath=true` for full paths. Without it, the argument is an alias (e.g. `LoadResource("barrel")`, `temp.ws:7612`). `LoadResourceAsync` (:9) is latent. |
| `CGame.CreateEntity(template, pos, optional rot, useAppearancesFromIncludes, forceBehaviorPose, doNotAdjustPlacement, persistanceMode : EPersistanceMode, tagList : array<name>) : CEntity` | `engine/game.ws:129` | native | Sync. Use `PM_DontPersist` for proxies (example `temp.ws:7591`). |
| `CCommonGame.CreateEntityAsync(helper : CCreateEntityHelper, template, pos, rot, ..., tagList) : int` | `commonGame.ws:78` | native | Callback via `helper.SetPostAttachedCallback(obj, 'Func')` (`engine/game.ws:347`); example `r4Game.ws:1676`. |
| `CEntity.Destroy()` / `DestroyAfter(t)` | `engine/entity.ws:34/392` | native / script | |
| `CEntity.GetGuidHash() : int` | `engine/entity.ws:323` | native | |
| `CNode.AddTag(tag)` / `CEntity.RemoveTag(tag)` / `HasTag` / `SetTags` | `node.ws:56`, `entity.ws:412`, `node.ws:45/51` | script/native | Tag proxies, e.g. `'coop_peer_2'`, for lookup via `theGame.GetEntityByTag` (`engine/game.ws:137`). |
| `EntityHandleGet/Set` | `engine/entity.ws:519/520` | native | Safe weak handles. |

Templates (VERIFIED in scripts unless noted):
- `characters\player_entities\geralt\geralt_player.w2ent`, `characters\player_entities\ciri\ciri_player.w2ent`,
  `characters\npc_entities\animals\horse\player_horse.w2ent` (`game/gui/menus/testMenu.ws:22-24`).
  A **player** template spawned as a second entity creates another `CR4Player`. That is very likely unsafe
  (single `thePlayer`, input, camera). INFERRED: do not use it.
- `characters\npc_entities\main_npc\geralt_npc.w2ent`, `characters\npc_entities\main_npc\ciri.w2ent`
  are VERIFIED to exist in the file table of `content0/bundles/blob.bundle` (not referenced by scripts).
  **Recommended remote-player proxy** (CNewNPC with Geralt's model). INFERRED: needs a runtime test that it
  spawns without quest-only AI or scene locks.
- Generic NPC presets: `gameplay\templates\characters\presets\<faction>\*.w2ent` (listed in `game/tmp_templates.ws`,
  e.g. `novigrad\nov_1h_club.w2ent` at :1083).
- In-game result for `geralt_npc`: §1.7.

### 3.2 Moving proxies
| API | file:line | Kind | Use |
|---|---|---|---|
| `CEntity.Teleport(pos)` / `TeleportWithRotation(pos, rot)` | `entity.ws:44/47` | native | Hard snap (join, large error, world change). |
| `CEntity.SetRawPlacement(pos, rot)` | `entity.ws:91` | native | Raw transform set. INFERRED cheaper than Teleport; may bypass physics/IK. |
| `CActor.ActionMoveToAsync(target, optional moveType : EMoveType, absSpeed, radius, failureAction) : bool` | `actor.ws:778` | native | Locomotion-driven move with proper animations. Re-issue with `ActionMoveToChangeTargetAsync(target, moveType, absSpeed, range)` (:785) each update. |
| `ActionMoveToWithHeadingAsync(target, heading, ...)` | `actor.ws:783` | native | Same plus final heading. |
| `ActionSlideToWithHeadingAsync(target, heading, duration, rot)` | `actor.ws:815` | native | Short corrections. |
| `ActionRotateToAsync(target)` | `actor.ws:832` | native | |
| `ActionCancelAll()` | `actor.ws:679` | native | |
| `ActionPlaySlotAnimationAsync(slot, anim, blendIn, blendOut, continue)` | `actor.ws:839` | native | One-shot anims (emotes, attacks for display). |
| `CMovingAgentComponent.SetMoveType(EMoveType)`, `ForceSetRelativeMoveSpeed(f)`, `SetGameplayRelativeMoveSpeed(f)`, `SetGameplayMoveDirection(yaw)`, `UnsetGameplayMoveDirection()` | `movingAgentComponent.ws:15/90/93/96/99` | native | Direct locomotion control. Alternative to ActionMoveTo for dead-reckoning. |
| `CMovingAgentComponent.PredictWorldPosition(t)` | `movingAgentComponent.ws:135` | native | Extrapolation helper. |
| `CMovingAgentComponent.SnapToNavigableSpace(bool)`, `SetGravity` (physical) | `:124`, `:216` | native | |
| `CMovementAdjustor` (`GetMovementAdjustor()` :132): `CreateNewRequest(name)`, `SlideTo(ticket, pos)`, `RotateTo(ticket, yaw)`, `MaxLocationAdjustmentSpeed`, `AdjustmentDuration`, `Cancel*` | `game/movement/movementAdjustor.ws:19-127` | native | Smooth error correction on top of animation. |
| `EnableCollisions(b)` / `EnableCharacterCollisions(b)` / `EnablePhysicalMovement(b)` | `actor.ws:998/1030/1020` | native | Turn off pushing between the proxy and the local player. |

### 3.3 Animation / behaviour
| API | file:line | Kind |
|---|---|---|
| `SetBehaviorVariable(name, float, optional inAllInstances) : bool` / `SetBehaviorVectorVariable` | `entity.ws:226/229` | native |
| `RaiseEvent(name)` / `RaiseForceEvent(name)` (+ `...WithoutTestCheck`) | `entity.ws:58/61/64/65` | native |
| `ActivateBehaviorsSync(names)` / `AttachBehaviorSync(name)` / `DetachBehavior` | `entity.ws:202/214/217` | native |
| `CActor.SetAnimationSpeedMultiplier(mul, overrideId) : int` | `actor.ws:1239` | script |
| `CActor.IssueRequiredItems(left, right)` / `SetRequiredItems` | `actor.ws:1333/1334` | native: draw/holster weapons by item **name** on NPC proxies |
| `CInventoryComponent.AddAnItem(name, qty, ...)` + `MountItem(id, toHand, force)` / `UnmountItem` | `inventoryComponent.ws:937/1155/1158` | script / native: mirror the remote player's gear |
| `SignalGameplayEvent*(name, ...)` | `actor.ws:520-531` | native. AI signals, e.g. `'RidingManagerMountHorse'` with `MT_instant|MT_fromScript` mounts an NPC on a horse (`temp.ws:6930`) |

Note (INFERRED): an NPC behaviour graph does not support player-only moves (sign casting, dodge
variants, player combos). Expect an approximation: locomotion + slot anims + `IssueRequiredItems`.

Attack animations on a player puppet (T122 spike, 2026-12-17, 5 runs; build 5.0.17; a `geralt_npc` puppet standing still,
the right weapon bone's distance to `pelvis` sampled for 2.5 s after the call against 3 s at rest):

| What | Result |
|---|---|
| `npc.ActionPlaySlotAnimationAsync(slot, anim, 0.1, 0.2)` on `NPC_ANIM_SLOT`, `GAMEPLAY_SLOT`, `PLAYER_SLOT`, `MANUAL_DIALOG_SLOT`, also after `ActionCancelAll()` | **REFUTED**: false every time, nothing plays (the puppet is driven by `SetGameplayMoveDirection`, no action runs). |
| `npc.GetRootAnimatedComponent().PlaySlotAnimationAsync(anim, 'NPC_ANIM_SLOT', settings)` (`components.ws:363`; blend 0.1 / 0.2) with `man_geralt_sword_attack_fast_1_rp_40ms`, `_fast_2_lp_40ms`, `_fast_3_rp_40ms` | **VERIFIED**: true each time, also repeated 4 s apart; the hand moves 0.59-0.93 m (rest 0.03-0.21 m). |
| The same with `man_geralt_yrden_ground` (`man_geralt_signs.w2anims`) and `man_geralt_petard_aim_shoot_rp` (`man_geralt_petard.w2anims`) | **VERIFIED**: true; hand 0.48 m and 0.35 m (rest 0.14 m, 0.03 m). |
| The same with `man_geralt_aard_front`, `_ignii_front`, `_quen_front` (also `_sword`), `_aard_ground`, `_yrden_ground_sword`, `_axii_release`, `_axii_fail`, `man_geralt_gabriel_aim_shoot_rp` / `_lp`, `man_geralt_ex_gabriel_shoot_additive_right`, `man_geralt_sword_attack_close_combo_r_2`, `man_geralt_attack_close_30ms_r_1` | **REFUTED**: false, nothing plays: not in the puppet's animation sets. |
| The component call on `GAMEPLAY_SLOT`, `PLAYER_SLOT`, `NPC_ANIM_STATIONARY_SLOT`, `GESTURE_RIGHT_HAND_SLOT` | **REFUTED**: false. |

Animation names come from the game's `.w2anims` files (bundles, zlib), not from the scripts; the crossbow set is
`man_geralt_gabriel`, bombs `man_geralt_petard`. A puppet shows a sword swing, one sign gesture (Yrden's) for every
sign and the bomb throw for bombs and crossbow shots (T124). Other sign and crossbow animations: UNKNOWN (another
template or the player's behaviour graph).

Where the local player's actions start (vanilla, VERIFIED by reading): `PerformCombatAction` (`playerWitcher.ws`,
`r4Player.ws:10928`) calls `CR4Player.SetCombatAction(action)` when an action was performed (`EBAT_LightAttack`,
`EBAT_HeavyAttack`, `EBAT_SpecialAttack_Light/Heavy`, `EBAT_CastSign`, `EBAT_ItemUse`); T123 hooks there.
`OnCombatActionStart()` (`r4Player.ws:13047`) is also called from several states and does not say which action. A
special attack is set on its press and again on its release; an item use too (press: aim or wind-up, release: the throw
or shot, `r4Player.ws:10703-10750`; a quick tap sends both, 14084-14088). `OnCombatActionEndComplete` sets
`EBAT_EMPTY` (13364), also between an item use's press and release (UNKNOWN when). So T123 counts swings and signs
there, and throws and shots where they leave: `CR4Player.BombThrowRelease` (r4Player.ws:14651; vanilla aborts it with
`throwStage` `TS_Stop` when a friendly is in the way, else `TS_End`) and `RangedWeapon.OnWeaponShootStart`
(rangedWeapon.ws:106; the aim state calls it once the button is up, 1435). With real input: UNKNOWN (scenarios call
`SetCombatAction` directly; the throw and shot hooks are not reached by any scenario).

### 3.4 Making proxies safe
| Need | API | file:line | Kind |
|---|---|---|---|
| Non-hostile | `CActor.SetTemporaryAttitudeGroup(group, EAttitudeGroupPriority)` (`'friendly_to_player'`, `'hostile_to_player'` seen), `SetBaseAttitudeGroup`, `SetAttitude(actor, AIA_Friendly/Neutral/Hostile)` | `actor.ws:557/555/547` | native |
| Global groups | `CCommonGame.GetGlobalAttitude/SetGlobalAttitude(src, dst, att)` | `commonGame.ws:54/57` | native |
| Immortal | `CActor.SetImmortalityMode(AIM_Invulnerable/AIM_Immortal, AIC_Default, lock)` | `actor.ws:416` (enums `game/types.ws:6,14`) | script |
| Not attackable by local player | `CActor.isAttackableByPlayer` (import var) | `actor.ws:9`; enforced at `damageManager.ws:28` | native var |
| Stop AI | `CActor.ForceAIBehavior(tree : IAITree, BTAP_*, eventName) : int` + `CancelAIBehavior(id)`; idle tree class `CAIIdleTree` (`behavior_tree/ai_parameters/baseParams.ws:14`); example with `CAIHorseDoNothingAction` at `temp.ws:6928` | `actor.ws:1039/1040` | native |
| AI state | `CNewNPC.IsAIEnabled()` | `npc.ws:3828` | native (no setter found in scripts) |
| No talk | `GetComponent('talk').SetEnabled(false)` (`npc.ws:446`), `SetInteractionPriority` | `actor.ws:1376` | native |
| Hide | `CEntity.SetHideInGame(hide, immediate)`, `CActor.SetVisibility(b)` | `entity.ws:241`, `actor.ws:1208` | native |
| Map marker | `CCommonMapManager.EnableDynamicMappin(tag, enable, type : name, useAgents, showAlways)` | `commonMapManager.ws:140` | native. INFERRED: any tagged entity can get a dynamic pin, e.g. type `'QuestAvailable'` (see `quest_function.ws:6138`) |
| Focus-mode highlight | `CGameplayEntity.SetFocusModeVisibility(FMV_*)` | `gameplayEntity.ws:131` | native |

---

## 4. Combat and damage

### 4.1 Pipeline (all script, VERIFIED)
```
anim event (native) → CR4Game.OnPreAttackEvent(entity,...)       r4Game.ws:2023 (queued)
  → CR4Game.FirePostponedPreAttackEvents()                        r4Game.ws:2036 (from OnTick)
  → CActor.OnPreAttackEvent(animEvent, type, data, animInfo)      actor.ws:5017 (NPC override npc.ws:329)
       AET_DurationEnd: hitTargets = FindAttackTargets(data)      actor.ws:4892   <- WHO is hit
                        TestParryAndCounter(...)                  actor.ws:5410 (player r4Player.ws:9663, witcher playerWitcher.ws:3983)
  → DoAttack(...)                                                 actor.ws:5509 (player r4Player.ws:9705)
  → Attack(hitTarget, ...)                                        actor.ws:5610 (r4Player.ws:12400, playerWitcher.ws:3509)
  → PrepareAttackAction(..., out W3Action_Attack)                 actor.ws:5626 (npc.ws:1182, playerWitcher.ws:3949)
  → theGame.damageMgr.ProcessAction(action)                       damage/damageManager.ws:8   <- SINGLE CHOKEPOINT
  → W3DamageManagerProcessor.ProcessAction(act)                   damage/damageManagerProcessor.ws:22
       ProcessActionDamage()                                      :328 (CalculateDamage :2648, resist :2532)
       ProcessActionDamage_DealDamage()                           :2923
         → victim.OnTakeDamage(action)                            :2958 (horse: :2954)
       ProcessActionReaction / ProcessActionBuffs                 :3114 / :3612
  → CActor.OnTakeDamage(action)                                   actor.ws:2509 (npc.ws:5405, playerWitcher.ws:2535)
       ReduceDamage                                               actor.ws:5735 (r4Player.ws:9076, playerWitcher.ws:2392)
  → OnDeath(damageAction)                                         actor.ws:3331, npc.ws:2791, r4Player.ws:1698, playerWitcher.ws:1794, player.ws:1068
```
- `theGame.damageMgr` is `public var damageMgr : W3DamageManager` (`r4Game.ws:354`), created in `OnGameStarting`
  (:709). `W3DamageManager` is a plain script class, so **`@wrapMethod(W3DamageManager) ProcessAction` sees
  every damage event**: melee, `Kill()` (`actor.ws:1785` → `damageMgr.ProcessAction`), and 114 call sites in
  total (signs, projectiles, DoTs, quests, console).
- Damage that bypasses it: direct stat writes `DrainVitality` (`actor.ws:2188`), `ForceSetStat` (`actor.ws:2218`,
  `npc.ws:1724`), `SetHealth` (`actor.ws:965`). Rare; mostly quest/cheat code (INFERRED).
- `W3DamageAction` (`gameplay/actions/baseAction.ws:37`) extends native `CDamageData` (:14) with import vars
  `attacker`, `victim`, `causer`, `processedDmg`, `hitLocation`. Useful setters: `SetSimulateOnly` (:667),
  `ClearDamage` (:440), `SetAllProcessedDamageAs` (:601), `SetHitAnimationPlayType` (:306),
  `SetProcessBuffsIfNoDamage` (:632). `W3Action_Attack` (`attackAction.ws:6`) adds weapon/attack name.
- Kill: `CActor.Kill(source : name, optional ignoreImmortalityMode, optional attacker)` (`actor.ws:1785`;
  NPC override `npc.ws:2331`). `CActor.SetAlive(flag)` (`actor.ws:981`) is native.

### 4.2 Authority interception (design, INFERRED)
- Co-op PvE, client attacks a host-owned NPC: wrap `W3DamageManager.ProcessAction`. If `victim` is a networked
  NPC and we are not the host, do not call `wrappedMethod`. Send `(victimNetId, attackName, weaponItemName,
  hitTime)` to the host; the host rebuilds the action through the attacker's proxy and runs it. Show local
  hit FX optimistically (`SetSimulateOnly(true)` path, or play the hit anim only).
- Proxy as attacker: a proxy NPC must never deal damage locally. Drop actions whose `attacker` is a proxy.
  Damage to the local player comes only from the authority's message.
- PvP, "host must not adjudicate hits against himself": hit detection is `FindAttackTargets`, which runs on
  the **attacker's** machine. Make the attacker's client the claimant and a neutral party the judge (the
  victim's client validates against its own state, or a relay-side check of distance/timing). Wrap
  `CActor.FindAttackTargets` or `DoAttack` on the local player to capture claimed targets, and
  `W3PlayerWitcher.OnTakeDamage` / `ReduceDamage` on the victim to apply accepted hits.
- Parry/dodge is decided attacker-side in `TestParryAndCounter` using the victim's local state. In PvP the
  victim's own `PerformParryCheck` (`playerWitcher.ws:10767`) has to be evaluated on the victim's machine.

### 4.3 A monster against a player puppet (T132 spike, 2026-12-17, 5 runs, White Orchard wolves)
- VERIFIED: `wolf.SetAttitude(puppet, AIA_Hostile)` takes (`GetAttitude` reads 2) on a puppet whose group is
  `friendly_to_player`; `NoticeActor(puppet)` compiles and runs. `IsMonster()` is false for `wolf_lvl1`: no wolf
  matched it (run 1).
- VERIFIED: a wolf's hit on an invulnerable puppet goes through `W3DamageManager.ProcessAction` with the wolf as
  attacker; before processing it carried `RendingDamage=163.1` (`wolf_lvl1`, fixture level), not DoT.
- VERIFIED: the native AI hardly ever picks the puppet: 1 hit in 150 s with every wolf hostile to it, neutral to us and
  told to notice it, us (and the puppet following us) teleported 3 m from a wolf every 20 s; `GetTarget()` of a wolf
  never read the puppet or us. Vanilla's `CBehTreeCombatTargetSelectionTask` scores only noticed actors, by distance,
  and its definition defaults `targetOnlyPlayer = true` (`btTaskCombatTargetSelection.ws`); which wolves' trees set
  it false: UNKNOWN. So the authority's monsters cannot be relied on to attack a member's puppet.
- VERIFIED: a scripted hit on the local player, `W3DamageAction.Initialize(wolf, thePlayer, NULL, '', EHRT_Light,
  CPS_AttackPower, true, false, false, false)` + `AddDamage(DAMAGE_NAME_PHYSICAL, 163.1)` +
  `theGame.damageMgr.ProcessAction`, took 142.1 of 3500 health: the player's armour applies.
- How a script makes a monster with its AI stopped play an attack: not reached in the T132 spike's 5 runs; T135 below
  (an animated component's slot animation).
- VERIFIED (T134, `mobhit_host`): a monster's swing as vanilla fills it from its weapon (`W3Action_Attack.
  FillDataFromWeapon`: `GetTotalWeaponDamage` per `GetWeaponDTNames` type of its `monster_weapon`) is 300 for
  `wolf_lvl1` at the fixture; the one native wolf hit sampled carried 163.1 (T132). Why they differ (attack name,
  which attack): UNKNOWN; members take about 1.8 times a native bite until it is tuned. Scaling the 300 by the wolf's
  `GetPowerStatValue(CPS_AttackPower)` as `CalculateDamage` does (T140 try, 1 run) gave 600-665: further from 163.1,
  so the native bite's lower number comes from elsewhere (UNKNOWN).
- VERIFIED (T134a spike, 3 runs, a live `wolf_lvl1` 4-6 m from us): `ForceAIBehavior(new CAIDoNothingAction, 
  BTAP_AboveCombat)` on the authority's own monster returns an id (1) and stops it (moved at most 0.97 m in 20 s in one
  run; 7.18 m in another, sliding while hit or pushed); `CancelAIBehavior(id)` returns true and gives its AI back: in 30 s
  it moved 60 m and `GetTarget()` read us again. On a dead wolf the id was 0 and nothing changed.
- VERIFIED: with its AI stopped this way the wolf's behaviour graph takes no event: `RaiseForceEvent` and `RaiseEvent`
  returned false for `Hit`, `Attack`, `AttackStart`, `Attack1`, `AttackLight`, `3StateAttack`, `CombatAction`,
  `CombatTaunt`, `CounterAttack` (`AttackType` set to 0 first). NPC attack event names live in the behaviour tree
  resources, not in scripts (only `3StateAttack` is a script default). An attack animation on a stopped monster:
  see the next point.
- VERIFIED (T135 spike, 2 runs, `mobhit_client`): a member's monster puppet plays its bite through its animated
  component, as a player puppet does (section 3.3): `GetRootAnimatedComponent().PlaySlotAnimationAsync('wolf_attack_bite',
  'NPC_ANIM_SLOT', settings)` on a `wolf_lvl1` puppet and `'attack_01'` on a nest ghoul's returned true at the first
  try (`animations\animals\wolf\wolf_animation.w2anims`, `animations\monsters\monster_ghoul.w2anims`). In that run a
  MOBHIT of 300 by a ghoul puppet took 319 health (a wolf's: under 300, our armour): the attacker's own stats count.
  Since T140 the member's action is `CPS_Undefined` (`GetPowerStatValue` then gives base 0, multiplier 1: the number
  sent is the number applied before armour); `mobhit_client_ghoul` checks it.

---

### 4.3a A line between a monster and a member (T144 spike, 2026-12-17, 1 run, scenario then `mob_wall`)

- VERIFIED: `theGame.GetWorld().StaticTrace(a, b, out position, out normal, groups)` (`engine/world.ws:18`) with groups
  `'Terrain'`, `'Static'` (as vanilla's `btAerialSpaceIsFree`) hits buildings' walls: from the `white-orchard` fixture's
  spot (4.8, -15.1, 1.36), 1 m up, 20 m rays every 22.5 degrees hit wood (`wood_solid`, `wood_hollow`) at 3.6-15.1 m in 7
  of 16 directions, a notice board (a gameplay entity) at 0.5-0.9 m in 6; 0, 22.5, 90 degrees nothing.
- VERIFIED: the same rings round spots 120 m and 430 m away (the wolves' clearing, the Hengestone nest) hit nothing in any
  direction. INFERRED: collision far from the player is not loaded; whether those spots are open: UNKNOWN.
- VERIFIED: 100 traces in one frame took under 1 ms of wall time.

### 4.3b The player's attack against a player puppet (T173 spike `duel_probe`, 2026-12-17, 5 runs, 2 lost to our compile errors)
- VERIFIED: `puppet.SetTemporaryAttitudeGroup('hostile_to_player', AGP_Default)` turns `GetAttitudeBetween(puppet,
  thePlayer)` from 0 to 2 (hostile); `SetImmortalityMode(AIM_None, ...)`, `SetAttackableByPlayerPersistent(true)` and
  `SetTatgetableByPlayer(true)` take (`IsInvulnerable` 0, `IsAttackableByPlayer` 1, `IsTargetableByPlayer` 1).
- "You cannot attack this target" near a puppet (owner, 2026-12-19): VERIFIED by reading, `CR4Player.AllowAttack`
  (`r4Player.ws:10484`, check at :10497-10502) shows `panel_hud_message_cant_attack_this_target` and refuses the swing
  when the target `IsTargetableByPlayer()` but not `IsAttackableByPlayer()`, which was the puppet outside a duel.
  `SetTatgetableByPlayer(false)` (vanilla's spelling, `actor.ws:104`, a script field, default true) also keeps it out of
  `FindMoveTarget` (`CanBeTargeted`, r4Player.ws:6080) and the display target. Since 83d the puppet and its horse are
  not targets outside a duel; whether the native `FindTarget` can still pick it: UNKNOWN.
- VERIFIED: a player puppet has no `BCS_Vitality` and no `BCS_Essence` (`GetStat` returns -1 for both).
- VERIFIED: 13 `SetupCombatAction(EBAT_LightAttack, BS_Pressed)` at 1.3-3.8 m from the moving (orbiting) puppet, the
  player teleported to face it each time: the player swings unarmed (state `CombatFists`, our action counter +1 per
  swing; with a drawn sword: not tried, UNKNOWN), but
  `GetTarget()` stays empty and no action with the puppet as victim reaches `W3DamageManager.ProcessAction`. Why the
  target selection skips the puppet: UNKNOWN (not looked into further; candidates: no stats, character collisions off
  until the same frame, the puppet's entity template). So a duel cannot use vanilla hits on a player puppet; the
  attacker's game decides "it reached" by script, as the authority does for a monster's swing (T134: reach, facing,
  line, `scripts/w3c_mobhit.ws`).
- VERIFIED (T176b `duel_attack`, vanilla `r4Player.ws:10431` and `:10489`): `SetupCombatAction` asks `AllowAttack`,
  which refuses (no swing, "can't attack this target" message) when the display target is targetable but not
  attackable by the player. A puppet made only hostile (attitude) is such a target: in `CombatFists` the counter
  stayed 0. A duel's puppet is therefore made attackable too (`SetAttackableByPlayerPersistent(true)`, undone by
  `W3CPuppetNeutralise`); it stays `AIM_Invulnerable`, so a swing that reaches it costs it nothing.
- VERIFIED (T176b `duel_attack` runs): in `CombatFists` a `TeleportWithRotation(spot, rotation)` moves the player one
  frame later (read back in the same frame: the old spot), and the rotation given is not taken: the player keeps its
  heading. A test that must face a target places the player along its own heading (`VecFromHeading(GetHeading())`)
  and swings a later frame.

### 4.3c Signs cast by the player (T182 spike `sign_probe`, 2026-12-18, 3 runs, white-orchard fixture)

Paths are relative to `content/content0/scripts`.

| Fact | Status |
|---|---|
| A committed cast reaches `W3PlayerWitcher.OnSignCastPerformed(signType, isAlternate)` (`game/player/playerWitcher.ws:9557`, a `public function` overriding `CActor`'s empty one, `game/actor.ws:7269`); `@wrapMethod(W3PlayerWitcher)` works. Callers: Aard `aardEntity.ws:271` (both modes), Igni `igniEntity.ws:366` (normal), `:500` (channel start, `true`), and the short-channel fallback throw `signEntity.ws:742` (a second call for the same cast) | VERIFIED (Igni, logged `sign=2 alt=0`); Aard from the scripts only |
| A scripted cast as the input does it (`SetEquippedSign` + `SetupCombatAction(EBAT_CastSign, BS_Pressed)`, `game/player/playerInput.ws:2860-2861`): the first Igni of a run reached `OnSignCastPerformed` 0.46 s later. A second cast 0.3 or 1.0 s after it, of either sign, never did (3 s wait), even with stamina refilled. Aard by script never did, first or not (no hostile target near: likely `CastSignFriendly`, a gesture without a throw, `r4Player.ws:11201`) | VERIFIED (first Igni), UNKNOWN why the later ones stop |
| Igni aspects on the live entity (`W3IgniEntity.aspects`, `editable var`, readable from our code): 0 normal cone 60, distance 5; 1 channel cone 22.5, distance 5; 3 entries (2: Glyphword 7 sphere). `cone` is the full angle (the fallback throw uses `ShootCakeProjectileAtPosition(60, ...)` with 5 m, `signEntity.ws:723,732`) | VERIFIED |
| Aard aspects: the entity exists only while Aard is cast; no Aard was cast by script, so its cone, distance and sphere radius are UNKNOWN. Vanilla's own "can attack" heuristic uses 9 m for Aard and 6 m for Igni (`r4Player.ws:11052-11078`) | UNKNOWN |
| `AddEffectDefault(EET_Stagger, NULL, "...")` on the player returns `EI_Pass` (3), `HasBuff(EET_Stagger)` is true 2 s later and vitality is unchanged (3500 before and after) | VERIFIED |
| `PlayEffect('critical_burning')` on the player: `IsEffectActive` true at once and still true 2 s later although `AddTimer('Runeword1DisableFireFX', 1.0)` ran: that timer stops the FX only through the burning buff's logic, so our code must call `StopEffect('critical_burning')` itself. No `EET_Burning` buff, vitality unchanged | VERIFIED |
| Script pitfall seen while writing the spike: `theGame.W3CTestWorldScenario()` (a global function called as a method), a name literal for a `string` parameter (`'x'` for `srcName`), and a long `LogChannel` with `FloatToStringPrec(theGame.GetEngineTimeAsSeconds(), 2)` inside the wrap each disabled the mod (no message in `scriptslog.txt`). The shortened wrap compiled | VERIFIED (compile), exact cause of the last one UNKNOWN |
| Writing a `CR4Player` field from a `CR4Game` method as `thePlayer.w3cField = 0;` disabled the mod (T187 review, 2026-12-18); a `CR4Player` method that sets it, called as `thePlayer.W3CMethod()`, compiles. Reading `theGame` fields from `CR4Player` code works | VERIFIED (compile) |

### 4.3d Yrden and Axii cast by the player in a duel (T204 spike `sign_probe_yrden` / `sign_probe_axii`, 2026-12-18, one run each, white-orchard fixture)

`ESignType` is `ST_Aard 0, ST_Yrden 1, ST_Igni 2, ST_Quen 3, ST_Axii 4, ST_None 5` (`game/player/playerTypes.ws:817`).

| Fact | Status |
|---|---|
| A scripted Yrden (the first cast of a run, as 4.3c) at a hostile duel puppet 2 m ahead reaches `OnSignCastPerformed(ST_Yrden, false)` 0.66 s after the press (`yrdenEntity.ws:266`, after the trap is placed) | VERIFIED |
| A scripted Axii at the puppet 4 m ahead reaches `OnSignCastPerformed(ST_Axii, false)` 0.99 s after the press (`axiiEntity.ws:386`, `OnEnded`); the live `W3AxiiEntity` has `distance` 5 and, at 1.06 s, one target (the puppet) | VERIFIED |
| Yrden's trap range, `CalculateAttributeValue(GetSkillAttributeValue(S_Magic_3, 'range', false, true))` (`yrdenEntity.ws:146`), is 2.70 m for the fixture's player; it grows with skills (`S_Magic_s42`, `:151`) | VERIFIED (fixture value) |
| The range grows with the skill `S_Magic_s42`: `range *= 1 + attr.valueMultiplicative * GetSkillLevel(S_Magic_s42)` when `CanUseSkill(S_Magic_s42)`, `attr = GetSkillAttributeValue(S_Magic_s42, 'range', false, true)` (`yrdenEntity.ws:149-153`), and, with the Gryphon set bonus 2 (`IsSetBonusActive(EISB_Gryphon_2)`), by `trigger_scale` (`.valueAdditive`) of ability `GryphonSetBonusYrdenEffect` (`yrdenEntity.ws:962-973`) | VERIFIED (read in the scripts) |
| Axii affects only the targets it picked: the slide target if valid, else the nearest valid actors in a 270-degree cone of 15 m, up to its projectile count (`axiiEntity.ws:169-220`, array `targets`, `:21`); they are used at `OnEnded` (`:386`), where the hook fires | VERIFIED (read in the scripts) |
| The duel puppet stays hostile (`GetAttitudeBetween` 2) 1 s and 4 s after a Yrden or an Axii and keeps following its STATE | VERIFIED |
| `AddEffectCustom` of `EET_SlowdownFrost`, duration 2.0, on the player returns `EI_Pass` (3); `HasBuff` true at 0.5 s and false at 3 s; vitality unchanged (3500). It only scales the animation speed (`slowdownFrost.ws:20`); the multiplier is not readable from scripts (`actor.ws:1275` is private) | VERIFIED |
| Real casts from the input (and the Axii target choice by the vanilla cone, `axiiEntity.ws:184`) | UNKNOWN, D11 |

### 4.3e Bombs thrown by the player in a duel (T212 spike `bomb_probe`, 2026-12-18, one run, white-orchard fixture)

| Fact | Status |
|---|---|
| The fixture's player has no bombs (`GetItemsByTag('Petard')` empty); `AddAnItem('Grapeshot 1')` and `AddAnItem('Dancing Star 1')` add one each with 2 charges (`SingletonItemGetAmmo`) | VERIFIED |
| After `EquipItem(id, EES_Petard1)` and `SelectQuickslotItem(EES_Petard1)` (`playerWitcher.ws:6079`, `:5051`), a scripted `SetupCombatAction(EBAT_ItemUse, BS_Pressed)` throws the bomb: `BombThrowRelease` runs with `throwStage` `TS_End` 0.4 s after the press, before our scripted release (so `W3CActionNote(3)` fires; a tap throws), and a second time with `TS_End` 0.46 s later without a second bomb: kind 3 could be noted twice per throw. Fixed in 9d80324: `BombThrowRelease` notes the action only on the change of `throwStage` to `TS_End`; `duel_bomb_attack` shows claim counters 1 and 2 for two throws | VERIFIED |
| `W3Petard.ProcessEffect(optional explosionPosition, optional collidedTarget)` (`petard.ws:571`) can be wrapped; the wrap sees `GetOwner() == thePlayer`, the protected `itemName` and `isCluster` (`petard.ws:42`, `:48`) from an `@addMethod(W3Petard)`. A thrown bomb explodes about 0.5 s after the press at 3-6 m | VERIFIED |
| A Grapeshot thrown at the puppet 6 m ahead hit it directly: `collidedTarget` is the puppet (`characters\npc_entities\main_npc\geralt_npc.w2ent`), explosion 1.4 m from its centre. A Dancing Star at the puppet 3 m ahead (the puppet orbits) hit the ground 4.0 m from it: `collidedTarget` none | VERIFIED |
| Ranges (`GetImpactRange()` / `GetAoERange()`, `petard.ws:1445-1446`): Grapeshot 1 4 / 0, Dancing Star 1 3 / 2. Other bombs and higher levels | VERIFIED for these two, UNKNOWN for the rest |
| The duel puppet stays hostile (`GetAttitudeBetween` 2) 1 s and 4 s after either bomb and keeps following its STATE | VERIFIED |
| The player's vitality stayed 3500 after both bombs (whether the player was inside the Dancing Star's range is not known: self-damage by the thrower's own bomb is not shown) | UNKNOWN |
| Real throws from the input (aim, hold, the throw delay of 2 s per slot), clusters (`S_Alchemy_s11`), the other bomb types | UNKNOWN, D11 |

### 4.3f Crossbow bolts shot by the player in a duel (T225 spike `bolt_probe`, 2026-12-18, 4 game runs (1 compile error, 1 `compile`, 1 placement failure, 1 full), white-orchard fixture)

Setup as `duel_bomb_attack`: the orbiter is the host (player 1), the duel starts at 80 s, we shoot at its puppet (2 m orbit, ~0.35 m/s) from 2, 6 and 20 m, aimed along our own heading with `SetupCombatAction(EBAT_ItemUse, BS_Pressed)`, `BS_Released` 0.5 s later. Only the default bolt could be tested (see the equip row). Log: `test-results/20261218_182206-bolt_probe/scriptslog.txt`, lines `W3C-TEST-INFO bolt ...`.

| Fact | Status |
|---|---|
| `W3BoltProjectile.ProcessDamageAction` (`playerBoltProjectile.ws:55`, protected) can be wrapped with `@wrapMethod(W3BoltProjectile)`; an `@addMethod(W3BoltProjectile)` reads `caster`, `itemId` (protected in `CThrowable`, `throwable.ws:9`), `wasShotUnderWater`, `isActive` and `ShouldPierceVictim` | VERIFIED |
| A default (`Bodkin Bolt`) bolt that hits the duel puppet calls `ProcessDamageAction` once: `caster == thePlayer`, victim `characters\npc_entities\main_npc\geralt_npc.w2ent` (the puppet, `W3CDuelPuppet(1)`), `GetAttitudeBetween(thePlayer, victim)` 2 (hostile), `GetItemName(itemId)` `Bodkin Bolt`. So a hook on this method sees a puppet hit, as the bomb hook sees a blast. The first shot at 6 m hit; the wrap runs before the vanilla `ProcessAction`, where our wrap swallows it as `duelHit` (not logged here: by reading) | VERIFIED (1 hit) |
| Flight: the hit came 0.20 s after `OnWeaponShootStart` at 5.2 m (puppet origin to us; placed 6.0 m away, the puppet moved) | VERIFIED, 1 sample; includes the time from the shoot event to the release of the bolt, so the flight alone is shorter. 20 m: **UNKNOWN** (no hit) |
| Hit rate of a scripted shot at the orbiting puppet: 1 hit in 10 shots (6 m: 1 of 4, 17-20 m: 0 of 4, 2 m: 0 of 1, aimed past: 0 of 1). Aim is the player's heading without a camera; the puppet moves ~0.35 m/s and the release is 0.5 s after the press. A real player aims with the camera: the rate here says nothing about real play, only that a miss calls nothing (next row) | VERIFIED |
| A bolt that misses (ground, wall, past the puppet) calls no `ProcessDamageAction`: 9 of 9 misses logged 0 calls (aimed 90 degrees away included) | VERIFIED for the default bolt |
| Pierce: after the call `isActive` was still true and `ShouldPierceVictim(puppet)` false. Whether the bolt stopped at the puppet or flew on: **UNKNOWN** (no second victim to see) | UNKNOWN |
| One press-release is at most one `OnWeaponShootStart`: 12 presses gave 10 shoot events (2 presses after a teleport did not shoot) and never 2 | VERIFIED |
| One shot notes one action (`W3CActionNote(3)`, `w3c_action.ws:59`): the counter moved by 1 in 9 of 10 shots. In the 10th it moved by 2: a melee swing noted after the last bolt (the duel log has swings 11-14, "missed reach", then a claim), cause **UNKNOWN** (the probe's own input after the aim was dropped is the suspect; no bolt was involved) | VERIFIED, 1 unexplained |
| The puppet stays hostile (`GetAttitudeBetween` 2 before and after every shot) and keeps orbiting (it moved 0.5-1.7 m in the 4.5 s after every shot, hit or not) | VERIFIED |
| The player's vitality stayed 3500 after every shot (the bolt's own explosion does not hurt the shooter: by reading `explosiveBolt.ws:101`, `GetAttitudeBetween(thePlayer, thePlayer)` is not hostile, so the player is skipped, `S_Perk_16` or not) | VERIFIED for the default bolt; explosive self-damage **UNKNOWN in game**, INFERRED by reading |
| `EquipItem(id, EES_Bolt)` for `Broadhead Bolt`, `Split Bolt`, `Explosive Bolt` did nothing: `EquipItemInGivenSlot` (`playerWitcher.ws:6305`) returns false unless `HasRequiredLevelToEquipItem` (`r4Player.ws:11729`: item level <= player level); the bolt levels are Broadhead 10, Split 15, Explosive 20 (`gameParams.ws:985-988`), the fixture's player is below 10 (all 10 shots logged `Bodkin Bolt` as the equipped bolt). To test them the player's level must be raised first (`levelManager.AddPoints(EExperiencePoint, ...)`, `levelManager.ws:209`: not tried) | VERIFIED (cause by reading, effect in game) |
| Explosive bolt: calls per shot (the sphere, `explosionRange`), whether the puppet is in it, Split Bolt's calls per shot (2 or 3 by `split_count`), Broadhead, self-damage at 2 m | UNKNOWN in game; by reading only (`explosiveBolt.ws:61-100`: one call per hostile or animal entity with line of sight in the sphere, the shooter skipped; `playerBoltProjectile.ws:259-285`: `split_count` 2 or 3 duplicates the bolt, each calls once per victim) |
| Underwater: `ThrowProjectile` sets `wasShotUnderWater` from `IsDiving()`; the throw range there is 5 m (`UNDERWATER_THROW_RANGE`) and the speed x0.6 by reading; a bolt shot under water at the surface is dropped in `explosiveBolt.ws:30-60` | UNKNOWN in game |

Verdict for the host: a duel bolt is judged from `ProcessDamageAction` on the shooter's side (caster the player, victim the puppet): it is the one hook that sees the hit; nothing else does, a miss calls nothing. The shot is noted as kind 3 (one action per shot, no second note). Special bolts are not tested (level 10/15/20 needed).

### 4.3g A player puppet's own AI (83f, from code; scenario `puppet_noai`, not run yet)

A player puppet is `geralt_npc` spawned as a `CNewNPC` and keeps that NPC's AI unless it is stopped. The owner saw it
"behave like an NPC" on the Steam Deck. What that AI does on its own, from the vanilla scripts:

| Behaviour | Source | Status |
|---|---|---|
| Reactions to the player: a drawn sword (fear, backing away), rain, the player's presence, greetings | the NPC's reaction tree under its AI (`CNewNPC` behaviour trees) | **UNKNOWN** which ones ran on the Deck; all go with the AI |
| Its own combat as a `hostile_to_player` NPC in a duel (`W3CDuelHostile`) | the combat tree | **INFERRED** from the attitude; stopped with the AI |
| The head following the player (look-at) | `actor.ws:1815-1824` | `DisableLookAt()` at the spawn |
| Talking, voice | `DisableTalking`, the `talk` component off; voicetag None | **VERIFIED** earlier (Sprint 32) |

The fix (`W3CPuppetStopAI`, at the spawn only): `CAIDoNothingAction` forced with `ForceAIBehavior(tree, BTAP_AboveCombat)`,
as a monster puppet's (section 1.9), then `DisableLookAt()`. With its AI stopped, locomotion C does not turn a driven
wolf (section 1.9): a puppet on foot is turned with `AddCustomDelta` at `W3CMobTurnRate()` (`W3CPuppetFace`), moving or
standing, toward its move direction or the peer's yaw. **UNKNOWN** until a game run: whether the human puppet turns
without that, whether its slot animations (`NPC_ANIM_SLOT`, the actions of `w3c_action.ws`) still play (`puppet_attack`),
and whether the horse, boat and swimming transitions still work (`ghost_horse`, `ghost_boat`, `ghost_swim`,
`ghost_transitions`).

### 4.4 The player's death and a revive without the death screen (T137 spike, 2026-12-17, 2 runs)

- VERIFIED (vanilla `player/player.ws:1068`): `CPlayer.OnDeath` pushes state `Unconscious` instead of dying when
  `WillBeUnconscious()` (`actor.ws:266`: the pure immortality flags are only "unconscious" bits, `> 0 && < 256`), the
  player is not on a vehicle, not swimming and not under water (`GetSubmergeDepth() > -0.5`); otherwise it dies:
  `SetAlive(false)`, `Death` event, fade out and the death screen after `DEATH_SCREEN_OPEN_DELAY`. `CR4Player.OnDeath`
  (`r4Player.ws:1698`) takes the no-save lock `player_death` either way; `OnRevived` releases it.
- VERIFIED (`player/states/unconscious.ws`): the `Unconscious` state plays the unconscious animation, fades out and in,
  waits ~9 s and goes back (`GotoStateAuto`); leaving it calls `Revive()`.
- VERIFIED (run 2, `SetImmortalityMode(AIM_Unconscious, AIC_Fistfight)`, then `Kill('...', false)`): state
  `Unconscious`, `IsAlive()` false, health 0 at once; after 8.5 s state `Exploration`, alive, health back to full
  (3500 of 3500), no menu open (no death screen), no reload.
- VERIFIED (run 1): the White Orchard fixture's player has the lock bit of channel `AIC_Default` set (flags 16777216),
  so `SetImmortalityMode(..., AIC_Default)` without `lockMode` does nothing there (mode stayed 0) and `Kill` killed
  for real (death screen; the test tick stopped). `immortalityFlags` is a `saved var` (`actor.ws:87`): a mode left on
  goes into the save.
- Vanilla uses `AIC_Fistfight` for the fist-fight minigame (`r4Player.ws:4015`, `npc.ws:1798`) and clears it with
  `AIM_None` at its end; any channel can be cleared by vanilla code that uses it.
- UNKNOWN: a death on a horse or boat or in water in a session (vanilla's real death path; T139 leaves it vanilla).
- UNKNOWN: a `Kill()` from a kill zone or a fall in a session: with the mode on it knocks out too (and
  `IsImmuneToInstantKill`, `actor.ws:4025`); the player gets up where it fell, so a zone that kills again may loop.
  Leaving the session ends it (the mode goes off once the player is up). T139 keeps the mode off for 15 s after
  getting up, so a second death that soon is vanilla's (death screen, reload): no loop.
- VERIFIED (T138, `peer_health`): a player puppet (our `CNewNPC` of the player's look) has `GetStatMax` 0 for both
  `BCS_Vitality` and `BCS_Essence`: there is no health to set on it.
- VERIFIED (T139, `player_death`, AIM_Unconscious on `AIC_Fistfight` in a session): killed, down at once, up after
  8.1 s; `ForceSetStat(BCS_Vitality, 30 %)` right after holds (1050 of 3500).

## 5. NPCs / AI

| Topic | API | file:line | Kind / status |
|---|---|---|---|
| Enumerate | `CCommonGame.GetAllNPCs(out npcs)` | `commonGame.ws:147` | native, VERIFIED |
| By tag | `GetNPCByTag/GetNPCsByTag/GetActorByTag/GetActorsByTag`, `CGame.GetEntitiesByTag/GetNodesByTags` | `commonGame.ws:159-164`, `engine/game.ws:140-146` | native |
| Spatial | `FindGameplayEntitiesInRange(out ents, center : CNode, range, maxResults, tag, queryFlags, target, className)` (+ Sphere/Cylinder/Cone/Box) | `game/actorsStorage.ws:84-140` | native |
| Identity | `CEntity.GetGuidHash() : int` | `entity.ws:323` | native. Same-machine result in §1.8. For NPCs: per spawn, new after a stream-out, quest NPCs too (§5.1); key NPCs by quest tag |
| Identity | `GetTags()`, `CActor.GetVoicetag() : name`, `GetDisplayName()` | `node.ws:48`, `actor.ws:995`, `gameplayEntity.ws:81` | native |
| Persistent ref | `PersistentRefSetNode/GetEntity/...` | `engine/persistentReference.ws:11-26` | native |
| Spawn hook | `CNewNPC.OnSpawned(spawnData)` | `npc.ws:420` | script: register NPCs with the network layer here (host) |
| Despawn hook | `CGameplayEntity.OnDestroyed()` | `gameplayEntity.ws:189` | script |
| Encounters | `CEncounter.EnableEncounter(b)`, `ForceDespawnDetached()`, `SetSpawnPhase`; global `ForceCleanupAllEncounters()` | `gameplay/encounter/encounter.ws:6,15,17,18,500` | native |
| Community | `GetCommunitySystem()` | `commonGame.ws:21` | native, opaque to scripts |
| Position/health write | `Teleport*`, `ForceSetStat(stat, val)` | `npc.ws:1724` | script |
| Level | `CNewNPC.GetLevel()/SetLevel(l)` | `npc.ws:2362/713` | script |
| Stop AI | `ForceAIBehavior(idleTree, BTAP_AboveEmergency2, ...)` | `actor.ws:1039` | native. INFERRED: the strongest scriptable way to make a client-side NPC a puppet |

Non-host strategy (INFERRED): (a) disable encounter spawns on clients, and let the host spawn creatures and
tell clients to spawn puppets with a net id; (b) for story/layer NPCs keyed by GUID hash + tag, force an idle
AI tree on clients and drive them from host snapshots. No script-visible API turns the community spawner off
globally.

### 5.1 Townspeople (T148 read, T149 spike m5_probe, 4 runs, 2026-12-17)

Read in the vanilla scripts (VERIFIED): community NPCs run the idle tree `CAINpcWorkIdle` with a native
`CCommunityActionPointSelector` (`gameplay/encounter/encounterInitializers.ws:155-197`,
`behavior_tree/ai_parameters/npcParams.ws:558`); action points, job trees and day/night schedules are native and opaque
to scripts; the only daytime condition in a script tree (`behavior_tree/conditions/btCondDaytime.ws:15-25`) always
returns true; wandering is random (`behavior_tree/tasks/movement/btTaskWander.ws:38-41`). Scenes take a civilian over
with `ForceAIBehavior(moveTo, BTAP_Emergency)` and hand it back with `SignalGameplayEvent('AI_ForceLastWork')`
(`scenes/scenePlayer.ws:457/470`). Reactions (flee, gossip) go through `CBehTreeReactionManager.SuppressReactions`
(`behavior_tree/behTreeReactionManager.ws:20`).

In the game (fixture white-orchard, the village square, no session):
- VERIFIED: `GetAllNPCs` gives 78 NPCs, 53–56 of them within 60 m: 29 of the first 40 are community villagers
  (`gameplay\community\community_npcs\prologue\...`), the rest quest NPCs (Vesemir, the innkeeper, the smith), a cat, a
  dog and a Nilfgaardian guard.
- VERIFIED: the same 40 NPCs have the same `GetGuidHash` (66523–67928), voicetag, appearance and template on 4 launches of
  the same save on one machine; their positions differ only for some (wander). Across two machines: UNKNOWN.
- `GetNPCType()` as int: 1 for villagers and the innkeeper, 2 for quest NPCs (Vesemir, the smith), 3 for the guard, 0
  for the cat, the dog and two quest women (INFERRED: 0 Enemy default, 1 Commoner, 2 Quest, 3 Guard; the enum is native).
  `IsHuman()` is true for all people, false for the cat and the dog.
- VERIFIED: `ForceAIBehavior(CAIDoNothingAction, BTAP_AboveCombat)` stops a villager, also one at work (the innkeeper,
  `IsAtWork` true): it moved 0.47–0.79 m in the next 10 s while a free one walked 17–35 m; `CancelAIBehavior` returns true.
  Whether it goes back to its schedule afterwards, and the cost of driving many: not measured.
- VERIFIED (T153, spike m5_ident, 1 run): the hashes are per spawn, not per character. After 40 s at the ghoul nest
  (410 m away: 39 NPCs left spawned) and back, all 52 NPCs met again within 60 m had a new `GetGuidHash` (Vesemir
  67884 → 68919, the smith 67925 → 68852), quest NPCs included; the same hashes on 4 launches only meant the same spawn
  order at load. What stays: the template (`GetReadableName`), the appearance and, for quest NPCs, their tags
  (`vesemir`, `prologue_smith`, `mq0005_arsonist`; vanilla finds them with `GetNPCByTag`). Villagers have no unique
  key: several share template and appearance (two `temerian_boy` `boy_03`).

---

## 6. Quests and world state

### 6.1 Facts DB (all native, VERIFIED `game/facts.ws`)
| Function | Line |
|---|---|
| `FactsAdd(ID : string, optional value : int, optional validFor : int, optional telemetryEvent : bool, optional storyScenePlayer)` | 14 |
| `FactsQuerySum(ID) : int` | 17 |
| `FactsQuerySumSince(ID, sinceTime : EngineTime) : int` | 21 |
| `FactsQueryLatestValue(ID) : int` | 24 |
| `FactsDoesExist(ID) : bool` | 27 |
| `FactsRemove(ID) : bool` | 30 |

- Native and taking **strings**, so they cannot be wrapped. **No script function enumerates all facts.** A
  full-state dump for join-in-progress needs exe-level RE (facts DB iteration) or the savegame.
- Script helpers on top: `FactsSet` (`facts.ws:32`: Remove, then Add; `validFor` 0 becomes -1) and `FactsSubstract`
  (:43). `validFor` -1 is forever (`hitLogging.ws:16-18`), otherwise game seconds (`r4Game.ws:1288` converts real
  seconds); what 0 does natively is UNKNOWN, vanilla passes -1 for it (`facts.ws:37`, `temp.ws:6020`). T161 read,
  2026-12-17.
- Saved with the game: INFERRED yes (the prologue's `q001_nightmare_ended` is read much later:
  `quests/tutorialManager/tutorialManager.ws:1469`, `player/playerWitcher.ws:9725`).
- Quest fact names are not in the scripts: none of `mq0005_*` / `q002_*` appears (only the item `q002_griffin_trophy`,
  `temp.ws:2629`). They live in the `.w2quest`/`.w2phase` resources; finding them needs a bundle dump or logging in
  the game. UNKNOWN for White Orchard (T161).
- Change notification: `CR4GlobalEventsScriptsDispatcher` (`globalEventsScriptsDisptacher.ws:69`, via
  `theGame.GetGlobalEventsManager()` `r4Game.ws:253`) with `AddListenerFilterString(GEC_Fact, listener,
  factName)`. Example `quests/conditions/questItemUsed.ws:32`. Listener base class
  `IGlobalEventScriptedListener.OnGlobalEventString(cat, type, param)` (:25). Filtered per fact name only
  (VERIFIED usage); no wildcard seen.
- Scene-side natives `CStoryScenePlayer.DbFactAdded/DbFactRemoved(factName)` (`scenes/scenePlayer.ws:83/85`).
- Script-side "gameplay facts" (separate store saved in CR4Game): `GameplayFactsAdd/Set/Remove/QuerySum`
  (`r4Game.ws:1736/1769/1787/1824`), script and wrappable. Dialog choice state lives there
  (`'dialog_choice_is_set'`, `'dialog_choice_flags'`, see `quests/conditions/questDialogChoiceCondition.ws`).

### 6.2 Journal / quests
| API | file:line | Kind |
|---|---|---|
| `theGame.GetJournalManager() : CWitcherJournalManager` | `r4Game.ws:236` | native |
| `CJournalManager.ActivateEntry(entry, status, showInfo, activateParents)` | `journal.ws:213` | native |
| `GetEntryStatus(entry) : EJournalStatus` | `journal.ws:214` | native |
| `GetActivatedOfType(type : name, out entries)`: `'CJournalQuest'`, `'CJournalCreature'`, `'CJournalCharacter'` | `journal.ws:223` (usage `playerWitcher.ws:11823`) | native |
| `GetEntryByTag(tag)` / `GetEntryByString(str)` / `GetEntryByGuid(guid)` | `journal.ws:230-232` | native |
| `CJournalBase.GetUniqueScriptTag() : name` | `journal.ws:13` | native. **Network key for journal entries** (name-typed, bridge-safe) |
| `GetTrackedQuest()`, `GetQuestObjectiveCount(guid)/Set...` | `journal.ws:388/407` | native |
| Quest change events: `CR4ScriptedHud.OnQuestEvent(quest)`, `OnQuestObjectiveEvent(quest, objective)`, `OnTrackedQuestUpdated`, `OnTrackedQuestObjectivesUpdated` | `gui/hud/hud.ws:1211/1217/1399/1415` | script events (native-fired), wrappable |

Writes besides `ActivateEntry`: `SetEntryUnread` (:218), `SetTrackedQuest` (:387), `SetHighlightedObjective` (:391),
`SetQuestObjectiveCount(guid, n)` (:408), `SetHuntingClueFoundForQuest` (:397); there is no `SetEntryStatus`. Statuses
`JS_Inactive/JS_Active/JS_Success/JS_Failed` (`gui/hud/modules/hudModuleJournalUpdate.ws:395-407`, enum native).

Quest graphs, phases and blocks are native (`CQuestGraphBlock` `quests/blocks/questBlock.ws:10`). Scripts only
supply `quest function`s (386 in `quests/quest_function.ws`, `latent` ones included; facts: `ModifyFactValueQuest`
:209, `ResetFactQuest` :3111, `RemoveFactQuest` :3120, `CloneFactQuest` :3127, `TryToAddUniqueFact` :5197; global
functions, so `@wrapMethod` does not reach them) and `CQuestScriptedCondition` subclasses
(`quests/quest_condition.ws:6`). No API to read quest-graph progress or the active phase.

In the game (T163 spike `quest_probe`, 1 run, 2026-12-17, fixture white-orchard, Polish game; probe diff not committed):
- Five quests are active on the fixture; `GetTrackedQuest()` is "Q001 Find Yennefer". The journal tree is quest ->
  phase -> objective -> map pin; `GetAllChildren` walks it. VERIFIED.
- `GetUniqueScriptTag()` is never empty there: for quests and objectives it is the `baseName` ("Q001 Find Yennefer",
  "Ask Nilfgaardians about Yennefer"); some phases and description groups add a GUID ("prologue village 439B8ECE-…",
  53 characters). Tags hold spaces. VERIFIED.
- `GetEntryByTag(tag)` gives the same entry back only for activated entries (status above 0); for inactive ones it
  returns NULL. A member can thus title a host's quest from its own journal only when it has that quest active.
- Status as int: 0 inactive, 1 active, 2 success (3 failed by the enum's order, not seen).
- Titles: `GetLocStringById(quest.GetTitleStringId())` gives the localized title ("Bez i agrest").
- `ActivateEntry(objective, JS_Active, true, false)` on an inactive objective fires, at once and in the same call,
  `OnTrackedQuestObjectivesUpdated` and `OnQuestObjectiveEvent(quest, objective)` (vanilla's `Journal` log lines).
  Loading the fixture fires only `OnQuestTrackingStarted` and `OnTrackedQuestObjectiveHighlighted`, no `OnQuestEvent`.
- In the event the entry's new status is already set: `GetEntryStatus(objective)` read in a wrapped
  `OnQuestObjectiveEvent` gave 1 after `ActivateEntry(obj, JS_Active)` and 2 after `ActivateEntry(obj, JS_Success)`,
  which fires the event again (T164 `quest_host`, VERIFIED 2026-12-17).
- `ActivateEntry(quest, JS_Success)` on an active quest (mq0003, title id 1025961) fires `OnQuestObjectiveEvent` for
  its active objective with status 2 (the objective is closed with it), then `OnQuestEvent` with the quest at status 2
  (T167 `quest_host`, VERIFIED 2026-12-17).
- Title string ids: Q001 "Find Yennefer" 546202, its objective "go with Nilfgaardians" 351665 (the supported build, `docs/re/native-bridge.md`).
  `GetLocStringById` returns the text in the game's language and `""` for an id with no string (2147483647; T164
  `quest_member`, VERIFIED).

### 6.2a Two saves that differ (T161 read, INFERRED from the API)
- Safe to mirror from another game: reading journal status, the tracked quest and its objectives; the HUD quest
  events to show progress; `GameplayFacts*` under our own `w3c_*` keys.
- Breaks the other save, and cannot be undone: `FactsAdd`/`FactsSet`/`FactsRemove`/`ModifyFactValueQuest` on quest
  facts (the member's quest graph waits on fact conditions: a foreign fact can close a branch it never started or skip
  a phase without its scenes and spawns; `FactsRemove` does not restore the old sum). `ActivateEntry` with
  `JS_Success`/`JS_Failed` and `SetQuestObjectiveCount` change the journal but not the graph (journal and quest
  disagree). Calling `quest function`s on a member doubles rewards (`FactBasedRewardQuest` :705). `SetTrackedQuest`
  on an entry the member does not have: UNKNOWN.

### 6.3 Join-in-progress dump (INFERRED plan)
1. Journal: iterate `GetActivatedOfType('CJournalQuest')` plus children (`GetAllChildren`, `journal.ws:228`)
   and send `(GetUniqueScriptTag, GetEntryStatus)`.
2. Facts: a whitelist of fact names known to matter, or native facts-DB enumeration (exe RE).
3. Simplest robust option: the host saves (`SaveGame`, `commonGame.ws:119`) and the file is transferred, then
   the client loads it (`LoadGameInit`). This needs ASI-side file transfer; savegame path/format are exe-level.

---

## 7. Dialogs, scenes, cutscenes

| Event / API | file:line | Kind | Use |
|---|---|---|---|
| `CStoryScenePlayer.OnBlockingSceneStarted(scene : CStoryScene)` | `scenes/scenePlayer.ws:44` | script event | Scene start; `scene.GetPath()` (`core/resource.ws:16`) identifies it (string). |
| `CStoryScenePlayer.OnBlockingSceneEnded(output : CStorySceneOutput)` | `scenePlayer.ws:88` | script event | Scene end. |
| `OnCustceneStarted()` (sic) / `OnCutsceneEnded()` | `scenePlayer.ws:117/122` | script events | Cutscene sections. |
| `CPlayer.OnBlockingSceneStarted(scene)` / `OnBlockingSceneEnded(output)` | `player.ws:1018/1033` | script events | Player-side; pushes state `PlayerDialogScene`. |
| `CR4Game.SetIsDialogOrCutscenePlaying(b)` / `IsDialogOrCutscenePlaying()` | `r4Game.ws:1248/1341` | script | Single flag hook (called from `scenePlayer.ws:57/103`). |
| `CGame.IsCurrentlyPlayingNonGameplayScene()` | `engine/game.ws:179` | native | |
| `CR4ScriptedHud.OnDialogChoicesSet(choices : array<SSceneChoice>, alt)` | `gui/hud/hud.ws:938` | script event | Choices shown; `SSceneChoice.description` (`hudModuleDialog.ws:8`). |
| `CR4ScriptedHud.OnDialogSentenceSet(text, alt)` | `hud.ws:878` | script event | Subtitle line. |
| `CR4HudModuleDialog.OnDialogOptionSelected(index)` / `OnDialogOptionAccepted(index)` | `gui/hud/modules/hudModuleDialog.ws:106/115` | script events | **Choice made locally**: broadcast the index. |
| `CStorySceneSystem.SendSignal(SSST_Accept / SSST_Highlight, index)` | `scenePlayer.ws:276` (used `hudModuleDialog.ws:113/134`) | native | **Apply a remote choice**: `theGame.GetStorySceneSystem().SendSignal(SSST_Accept, idx)`. |
| `CStorySceneSystem.PlayScene(scene, input)` | `scenePlayer.ws:275` | native | Start a scene by resource (spectator replication, INFERRED). |
| `CGame.PlayCutsceneAsync(csName, actorNames, actorEntities, pos, rot, cam)` | `engine/game.ws:176` | native | |
| `CStorySceneSpawner.OnInteraction(action, activator)` | `scenePlayer.ws:298` | script event | Scene trigger by interaction. |

In the game (T166 spike `dialog_probe`, 3 runs, 2026-12-17, fixture white-orchard, Polish game; probe diff not
committed):
- Near the fixture spot, NPCs with `HasInteractionScene()`: Willi (the blacksmith, tag `ShopkeeperEntity`), Vesemir
  (`Vesemir`), Elza, the Q001 inn patrons (`q001_inn_peasant_01/02`), `q001_academic`. `CanTalk(true)` is false at
  20 m or more and true at 1.2 m. VERIFIED.
- `npc.PlayDialog()` started by script, the player teleported 1.2 m away, returns true and plays the NPC's scene
  (Willi: the mq0005 arson talk). `CR4Game.SetIsDialogOrCutscenePlaying(true/false)` (wrapped) marks its start and end;
  `IsDialogOrCutscenePlaying()` reads it. VERIFIED.
- `CR4ScriptedHud.OnDialogSentenceSet(text, alt)` gives each line's text and `OnDialogChoicesSet(choices, alt)` the
  choices (`description` text in the game's language, `disabled`, `dialogAction`: 1 talk, 8192 the goodbye),
  `choices.Size()` 0 when they go. Both wrappable. VERIFIED. No string id comes with a line or a choice.
- `SendSignal(SSST_Skip, 0)` from script every 2 s moved the lines on (about 10 lines in 25 s). VERIFIED.
- A choice from script: `SendSignal(SSST_Accept, i)` alone takes the highlighted option, the first, whatever `i` is;
  `SendSignal(SSST_Highlight, i)` then `SendSignal(SSST_Accept, i)` takes option `i` (the UI does the same,
  `hudModuleDialog.ws:113/134`). VERIFIED. `CR4HudModuleDialog.OnDialogOptionAccepted` does not fire for a choice
  made by script; for a real click it is the vanilla path (not seen: no input over remote desktop).
- A choice changes the story: "Mogę poszukać tego podpalacza" started the arson contract (mq0005) in that game.

Co-op (decided in T166, `docs/m6-design.md`): a member's own scene must not be driven by the host's choices. Its scene
for that NPC is the one of its own story point, and a choice there writes its own quest state, which proposal 1
forbids. The text of a line or a choice is in the host's language with no string id and cannot cross the bridge
(ASCII only, `W3CLookSet`). What a member gets: that a player is in a conversation and with whom (the NPC found in
its own world, in its own language). Whether one scene plays the same on two machines stays UNKNOWN.

---

## 8. Loot and inventory

| API | file:line | Kind |
|---|---|---|
| `CInventoryComponent` | `components/inventoryComponent.ws:47` | import class |
| `event OnItemAdded(data : SItemChangedData)` (`itemName`, `quantity`, `ids`, `informGui`) | `:4640` (struct :39) | script event |
| `event OnItemRemoved(itemId, quantity)` / `OnItemAboutToGive(itemId, qty)` | `:4339/:4327` | script events |
| `event OnInventoryScriptedEvent(type : EInventoryEventType, itemId, qty, fromAssociated)` | `:5190` | script event |
| `AddAnItem(name, qty, dontInformGui, dontMarkAsNew, showAsReward, forceAdd) : array<SItemUniqueId>` | `:937` | script |
| `RemoveItem(id, qty)` (native) / `RemoveItemByName(name, qty)` | `:984/:1022` | |
| `GetMoney()/AddMoney(n)/RemoveMoney(n)/GiveMoneyTo(inv, qty, gui)` | `:149/167/180/742` | script |
| `GiveItemTo(otherInv, id, qty, ...)` | `:750` | script |
| `GetAllItems(out ids)`, `GetItemName`, `GetItemQuantity` | `:211/589/638` | native |
| `W3Container` | `gameplay/containers/container.ws:6` | import class with script events |
| `W3Container.OnItemTaken(itemId, qty)` / `TakeAllItems()` / `OnContainerClosed()` / `OnInteraction(action, activator)` | `container.ws:224/406/1012/474` | script |
| `CR4Game.OnGiveReward(target, rewardName, reward)` / `GiveReward(name, entity)` | `r4Game.ws:1004`, `commonGame.ws:63` | script / native |

Co-op (INFERRED): containers are world entities keyed by GUID hash + tag. Send "taken (containerKey, itemName,
qty)" so the host removes the item and clients mirror it. Rewards and money are per player, so do not sync
by default.

### 8.1 Loot, containers and money (T146 read, T147 spike m5_probe, 4 runs, 2026-12-17)

Read in the vanilla scripts (VERIFIED, file:line under `content0/scripts/game/`):
- A monster's loot is rolled when it dies: `CBTTaskDropLoot.LootDrop` (`behavior_tree/tasks/high_level/btTaskDeath.ws:538`)
  calls `inventory.UpdateLoot()` (:572), then `ThrowAwayLootableItems(true)` (:573), which spawns a `W3ActorRemains`
  holding the items; `LootDropped(owner)` (:580) records the dead actor (`W3ActorRemains.GetOwner()`,
  `gameplay/containers/actorRemains.ws:43`) and the remains destroy themselves after
  `CONTAINER_DYNAMIC_DESTROY_TIMEOUT` = 900 s. A spawn tree may add a loot definition at spawn
  (`gameplay/encounter/encounterInitializers.ws:471-497`, script `RandRange`). The roll itself is native; no seed is
  reachable from script.
- A container rolls in `UpdateContainer` (`gameplay/containers/container.ws:259`, on spawn and stream-in) and again when
  the player opens it (:156). Emptied: `DisableIfEmpty` (:1021) switches it off (`saved isEnabled`,
  `lockableEntity.ws:21`), dynamic ones are destroyed.
- Every take ends in `GiveItemTo(playerInv, ...)` (`gui/popups/LootPopup.ws:518`, `container.ws:445`,
  `gui/hud/modules/hudModuleLootPopup.ws:365`); the container then gets `W3Container.OnItemTaken(itemId, qty)`
  (`container.ws:224`) through `CInventoryComponent.OnItemRemoved` (`components/inventoryComponent.ws:4339`, :4403).
- Gold is the item `'Crowns'`: `GetMoney` = `GetItemQuantityByName('Crowns')` (`inventoryComponent.ws:149`),
  `AddMoney/RemoveMoney/GiveMoneyTo` (:167/180/742). Shops use `AddMoney/RemoveMoney`
  (`gui/_old/components/guiShopInventoryComponent.ws:82-118`), rewards `inv.AddMoney` (`r4Game.ws:1125`), but quests and
  scenes add `'Crowns'` with `AddAnItem` (`quests/quest_function.ws:666`, `scenes/scene_functions.ws:1080`) and chests
  give it with `GiveItemTo`: only the player inventory's `OnItemAdded/OnItemRemoved` with `'Crowns'` see every change.

In the game (fixture white-orchard, no session):
- VERIFIED: the 30 containers within 40 m (the query capped at 30) of the player have the same `GetGuidHash` and the same content on two launches
  (shelves, crates, herbs; 0–3 items each). Whether the content is rolled the same or was rolled once and saved in the
  fixture save: UNKNOWN (both give the same answer here).
- VERIFIED: script edits a container's inventory: `AddAnItem('Crowns', 7)` then `RemoveItemByName('Crowns', 7)` on a
  shelf: money 0 → 7 → 0.
- VERIFIED: a wolf carries only its weapon item before it dies (`mon_alpha_wolf_weapon`); 8 s after `Kill` there is one
  `W3ActorRemains` whose `GetOwner()` is the wolf, holding the loot (Wolf liver + Raw meat for the alpha, Dog tallow for a
  common wolf on another launch); its hash is a fresh dynamic one (69049, 69080). Same wolf, same loot on two launches:
  UNKNOWN (the two launches killed different wolves); the remains' key must come from our monster id, not its hash.
- VERIFIED: `IsMonster()` and `IsAnimal()` are both false for `wolf_lvl1(__alpha)`: filter monsters by template
  (`W3CMobCode`), not by these.

---

## 9. UI and feedback

| API | file:line | Kind | Notes |
|---|---|---|---|
| `theGame.GetGuiManager().ShowNotification(text, optional duration, optional queue)` | `gui/r4guimanager.ws:1389` | script | Top-screen notification. |
| `CR4ScriptedHud.HudConsoleMsg(text)` (+ exec `HudConsoleMsg`) | `gui/hud/hud.ws:1511/1965` | script | Bottom-left HUD log. Good for "Player 2 joined". |
| `CR4Player.DisplayHudMessage(text)` | `r4Player.ws:11243` | script | Centre message. |
| `theGame.witcherLog.AddCombatMessage(...)` | used `damageManagerProcessor.ws:108` | script | Combat log. |
| `CR4Hud.ShowOneliner(text, entity)` / `HideOneliner(entity)` | `hud.ws:9/10` | native | **Text above an entity**: candidate nameplate. |
| `CR4HudModuleOneliners.OnCreateOneliner(target, text, id)` / `OnRemoveOneliner(id)` | `gui/hud/modules/hudModuleOneliners.ws:86/109` | script | Same feature with ids; follows the target each tick (:52); hidden when far (`IsTargetCloseEnough` :126). Exec `sayoneliner2(tag, text, id)` (:167) shows usage. **Nameplate recommendation.** |
| `CVisualDebug.AddText(dbgName, text, pos, absolutePos, line, color, background, timeout)`, `AddSphere/AddLine/AddArrow/AddBar` | `engine/visualDebug.ws:9-79` | native | Via `CActor.GetVisualDebug()` (`actor.ws:907`). INFERRED: only rendered with debug show flags, so not for release. |
| `OnVisualDebug(frame : CScriptedRenderFrame, flag)` + `frame.DrawText/DrawSphere/DrawLine` | `visualDebug.ws:104-113`, e.g. `r4Player.ws:15726` | script event / native | Needs `EnableVisualDebug(SHOW_*, true)` (`gameplayEntity.ws:136`); debug-only (INFERRED). |
| `RequestMenu(name, initData)` / `RequestPopup` / `GetGuiManager().IsAnyMenu()` | `commonGame.ws:246/248`, `r4guimanager.ws:208` | native | |
| `GetGuiManager().ShowUserDialog(id, title, msg, type)` | `r4guimanager.ws:1221` | script | Modal (pauses). |
| `CR4MenuBase.OnConfigUI()` / `OnClosingMenu()` | `gui/menus/menuBase.ws:87/439` | script events | Menu open/close detection. |

**Console `exec function`** (VERIFIED: 872 occurrences): a global `exec function name(args)` defined in a mod
script becomes a console command, e.g. `spawn` (`temp.ws:6820`), `god` (`temp.ws:6059`), `addfact`
(`temp.ws:6010`), `xy` (`playerCheats.ws:325`), `killall` (`playerCheats.ws:9`). Use `exec function coop_*`
for manual tests. How the console is enabled on this build is exe/config-level (Open questions).

**Text and settings input from scripts (spike T59, VERIFIED in game 2026-12-15, build 5.0.17, Proton, keyboard and
mouse):**

| Path | Result |
|---|---|
| `theInput.OpenVirtualKeyboard(config, 15.0)` (latent, `inputManager.ws:152`) from an entry function of a plain `statemachine class`, `config.defaultStr` set | **REFUTED on PC**: returns `''` at once, `IsVirtualKeyboardActive()` stays false; no keyboard appears (`GetPlatform()` 0). The mod menu's search box (`modMenuStates.ws:630`) uses the same call: a gamepad / Steam Deck path. |
| Our own options group: an XML file in `<game>/bin/config/r4game/user_config_matrix/pc/` (no file list needed), `<Group id="W3Coop">` with a `TOGGLE` and an `OPTIONS` var of 16 options | **VERIFIED**: `GetInGameConfigWrapper().GetGroupIdx("W3Coop")` 14, `IsGroupVisible` true, `GetVarOptionsNum` 16, type `OPTIONS`. `GetVarValue` before any value: `'-1'` for OPTIONS, `''` for TOGGLE; `SetVarValue('W3Coop', 'D0', "11")` reads back `'11'`, a TOGGLE `"true"` reads back `'true'`; `SaveUserSettings()` writes `[W3Coop]` with both into `Documents/The Witcher 3/dx12user.settings`. A var the XML does not declare is neither stored nor read (`''`). |
| What the group looks like in Options (menu entry, raw `displayName` keys without a `.w3strings` file) | **VERIFIED by reading (2026-12-19)**: the group's entry gets `label = GetLocStringByKeyExt("panel_" + displayName)` (`IngameMenu_FetchAndGenerateGroupMenuObject`, `game/gui/main_menu/ingamemenu/igmOptions.ws:336`), with no fallback; an unknown key reads `""` (vanilla's own fallbacks test for it: `CreateMenuItem`, `inGameMenu_TryLocalize` `igmOptions.ws:1672`). Without a `.w3strings` file the Co-op entry has an empty label. On the Steam Deck (0.25.1) the owner's Settings list shows no Co-op entry; whether a blank row is there is UNKNOWN. Var labels fall back to `"##option_" + displayName`, option values to `"##" + value` (`inGameMenu_TryLocalize`), unless the var has the tag `nonLocalizedName` (label as written) or `nonLocalized` (values as written) (`igmOptions.ws:1018, 1162`). The group tag `customDisplayName` only drops the `panel_` prefix; it is still a key. Other mods name the group `Mods.<Name>` and ship `panel_Mods`, `panel_<Name>`, `option_<Var>` in their `.w3strings`. |
| Two groups with one `displayName` (our fix: `W3Coop` with `displayName="gameplay"`) | **VERIFIED by reading**: `IngameMenu_FetchAndGenerateGroupMenuObject` finds the existing entry by `id` (`GetObjectFromArrayWithLabel`) and returns it, so `IngameMenu_FillSubMenuOptionsList` appends our vars to the end of the same Gameplay page (after the `Gameplay` group, which has a lower index); no second entry. Each option carries its own `groupID` (`igmOptions.ws`, `SetMemberFlashInt("groupID", groupID)`), so changes reach `W3Coop`. Vanilla does the same with its DLC groups (`FillSubMenuOptionsList` into `gameplay`). In the pause menu the difficulty options are added after ours. How it looks in the game: UNKNOWN until checked |
| The Deck's Settings list | `-runningOnSteamDeck` appears in no vanilla script (grep); the Deck shows "Key bindings", which `igmOptions.ws:152` adds only for `Platform_PC` / `Platform_PC_GDK`, so `GetPlatform()` is PC there too. Every visible config group is added by the same loop (`igmOptions.ws` after `GetGroupsNum`) on both: VERIFIED by reading and the owner's screenshot |
| `BUTTON` display type (one vanilla use, `gameplay.xml:115`) | UNKNOWN: how a script learns that it was pressed. |

So T60 enters the session code as 16 hex digits in an options page (keyboard, mouse and gamepad alike), with toggles
for "online" and "new code"; the script watches the values and calls the join natives.

**The main menu and the pause menu, and text in the UI (read 2026-12-19 for M15, VERIFIED by reading unless marked):**

| Fact | file:line | Status |
|---|---|---|
| Both menus are one script-built list: `IngameMenuStructureCreator.PopulateMenuData()` returns the `CScriptedFlashArray` of top-level entries (`isMainMenu` picks Continue/New game/Mods/Credits or Resume/Save/Quit); `CR4IngameMenu.PopulateMenuData` hands it to Flash as `ingamemenu.entries` | `game/gui/main_menu/ingamemenu/igmStructureCreator.ws:58`, `ingameMenu.ws:4254` | VERIFIED (reading) |
| An entry is a Flash object `red.game.witcher3.menus.mainmenu.IngameMenuEntry` with `id`, `label`, `tag`, `type` (`IGMActionType_*`, `ingameMenu.ws:8-52`) and `subElements`; `CreateMenuItem` falls back to `"#" + key` for a label without a string | `igmStructureCreator.ws:21` | VERIFIED (reading) |
| The Options page fills a config group into any array: `IngameMenu_FillArrayFromConfigGroup(storage, groupID, rootArray, isMainMenu)` (a `MenuLastHolder` named by the group's display name with one item per var) | `ingamemenu/igmOptions.ws:292, 336, 717` | VERIFIED (reading) |
| A changed option reaches `CR4IngameMenu.OnOptionValueChanged(groupId, optionName, optionValue)` whatever entry it sits under; the values are saved when the menu closes (`OnClosingMenu` → `SaveChangedSettings` → `SaveUserSettings`) | `ingameMenu.ws:1861, 616-628, 3495` | VERIFIED (reading) |
| So `@wrapMethod(IngameMenuStructureCreator) function PopulateMenuData()` can append a top-level "Co-op" entry filled from `W3Coop`, in the main menu and the pause menu, without replacing a vanilla file | — | INFERRED; whether Flash draws toggles one level below the top list outside the Options panel (`showOptionsPanel`) is UNKNOWN until a spike |
| In game (T304, 2026-12-20, `coop_menu` PASS with screenshots): the wrap inserts a "Co-op" entry right after Options (shifting the array with `PushBackFlashObject` and `SetElementFlashObject`, `label` set as written) in the main menu and the pause menu; the other entries stay and keep their order. An entry of type `IGMActionType_Options` with our own tag runs the vanilla Options code (`OnItemActivated`, wrapped with the keyword `function`); right after it, `SetFlashArray("ingamemenu.options.entries", ...)` with only `IngameMenu_FillArrayFromConfigGroup(GetGroupIdx("W3Coop"))` makes the panel show that one group (its folder relabelled "Co-op") | `scripts/w3c_menu.ws` | VERIFIED (in game) |
| The vanilla "Mods" entry (`IGMActionType_ModMenu`) opens the mod.io browser (`CR4ModMenu`), not a settings page for installed mods; it is greyed out without mod.io | `igmStructureCreator.ws:191`, `menus/modMenu.ws:60` | VERIFIED (reading) |
| Option var types the menu knows: TOGGLE, OPTIONS, SLIDER, BUTTON and a few special ones; no text field | `igmOptions.ws:33` | VERIFIED (reading) |
| The only text fields in the UI are in the mod.io Flash panels (search `OnSearchInputAddWord(filterIndex, word)`, report `OnSubmitReport(modid, desc)`); on a gamepad they call `OnUseTextInput` → `theInput.OpenVirtualKeyboard` (also on PC, then `WaitForVKBClose`). `CR4MenuPopup.OnSetText(NewText)` exists but is empty | `menus/modMenu.ws:383, 463, 1040`, `modmenu_states/modMenuStates.ws:630`, `menus/popupMenu.ws:334` | VERIFIED (reading); which popup content (`GetContentRef`) has a text field is UNKNOWN (it is in the SWF) |
| `OpenVirtualKeyboard` on a desktop under Proton returns `''` at once (spike T59, above); on a Steam Deck in Game Mode or in Steam Big Picture | — | UNKNOWN |
| `CInGameConfigWrapper.WriteIniFile(iniFileName, key, newValue)` is a native no vanilla script calls; which file it writes and where | `game/inGameConfigWrapper.ws:45` | UNKNOWN |
| WitcherScript has no other file-writing API found; the scripts reach the plugin through int natives (strings are unreliable, [native-bridge.md](native-bridge.md)) or through `dx12user.settings`, which the plugin could read itself | — | VERIFIED (grep of `import` functions), the plugin reading `dx12user.settings` untried |

---

## 10. Logging, debugging, automation

| API | file:line | Kind | Notes |
|---|---|---|---|
| `Log(text : string)` | `core/misc.ws:6` | native | |
| `LogChannel(channel : name, text : string)` | `core/misc.ws:9` | native | Used 676 times; channels e.g. `'Save'`, `'DIALOG'`, `'MODS'`. Our channel and line format: [test-automation.md](../test-automation.md#log-contract). |
| `LogAssert(cond, text)`, `LogQuest`, `LogDMHits(str, action)` | `misc.ws:59/125/154` | script | |
| `Trace()`, `DebugBreak()` | `misc.ws:15/18` | native | |
| `CGame.IsFinalBuild()` | `engine/game.ws:16` | native | `CR4Game.CanLog()` = `logEnabled && !IsFinalBuild()` (`r4Game.ws:227`), so vanilla verbose logging is gated off in retail (INFERRED: IsFinalBuild is true on retail). Do not gate our logs on `CanLog`. |
| exec `EnableLog(bool)` | `r4Game.ws:2688` | script | |
| Quit | `CGame.ExitGame()` | `engine/game.ws:46` | native, immediate (INFERRED) |
| Quit (menu flow) | `CCommonGame.RequestExit()` / `RequestEndGame()` (to main menu) | `commonGame.ws:138/137` | native; used by `ingameMenu.ws:924/1494` |
| Load save | `ListSavedGames(out infos, optional saveType) : bool` → `LoadGameInit(info : SSavegameInfo, isFromDeathScreen : bool)` | `commonGame.ws:106/90` | native; `SSavegameInfo.filename/slotType/slotIndex` (`r4Game.ws:6-10`); menu usage `ingameMenu.ws:3732` |
| Load latest | `LoadLastGameInit(optional fromDeathScreen)` | `commonGame.ws:89` | native; usage `ingameMenu.ws:1460` |
| New game | `RequestNewGame(theGame.GetNewGameDefinitionFilename())` = `"game/witcher3.redgame"` | `commonGame.ws:136`, `r4Game.ws:1485` | native |
| Save | `SaveGame(type : ESaveGameType, slot)`, `RequestAutoSave(reason, force)` | `commonGame.ws:119/267` | native |
| Block saving (clients) | `CreateNoSaveLock(reason, out lock, unique, allowCheckpoints)` / `ReleaseNoSaveLock(lock)` / `AreSavesLocked()` | `commonGame.ws:197/200/207` | native |
| Mods flag | `CGame.AreModsEnabled()` | `engine/game.ws:305` | native |
| Crash test | `CR4Game.DebugForceCrash(type) : bool` | `r4Game.ws:614` | native |

Automation hook (INFERRED): wrap `CR4IngameMenu.OnConfigUI` (`gui/main_menu/ingameMenu.ws:231`; `isMainMenu`
set at :337). When an automation flag is set (from the native bridge, e.g. `W3C_AutoLoad() : int`), call
`theGame.LoadLastGameInit()` once. In game, `OnAfterLoadingScreenGameStart` marks "ready". `ExitGame()` ends
the test.

`-debugscripts` / script-log file: nothing in scripts references it (grep `debugscripts|DBGConsole`: no hits).
Where `Log/LogChannel` output goes on the retail exe is exe-level.

---

## 11. Other notable findings

- **No multiplayer code in scripts.** grep `multiplayer|lobby|IsMultiplayer` finds nothing relevant. Online
  features are GOG Galaxy / telemetry / mod.io only:
  - `CR4GuiManager` Galaxy imports `gui/r4guimanager.ws:228-242`: `VisitSignInPage`, `GalaxyMyRewardsInitiate`,
    `GalaxyQRSignInCancel`, `GalaxyUnlinkAccounts`, `SyncGalaxySlot(idx)`, `ShowCloudModal`,
    `GetGalaxyRewardsList`, `GetGalaxyRewardDesc`, `GetGalaxyPendingRewards`, `GetNamePersona() : string`,
    `GalaxyOpenTelemetryTakeoutLink`, `EvaluateStartupLaunchCriteria`, `ForceProcessFlashStorage`.
  - `CR4Game`: `GetPlatform()`, `GetGalaxyPf()`, `UsesRedLauncher()`, `IsGalaxyUserSignedIn()`,
    `HasInternetConnection()`, `GetGalaxyUserDisplayName() : string` (`r4Game.ws:487-618`).
  - `CR4TelemetryScriptProxy` (`engine/telemetryKeyword.ws:6`): `LogWithName/Label/Value`, `AddSessionTag`.
  - `CModHandlerSystem` (`game/systems/modHandlerSystem.ws:95`, `theGame.GetModHandlerSystem()`): mod.io
    integration (`GetInstalledModList`, `IsModdedSave`, `GetModNamesInSave`).
  None of these is a usable transport. The UDP relay via ASI remains the only option.
- **Strings across the bridge**: core has `StrChar(code) : string` (`core/string.ws:63`), `IntToString`,
  `StringToInt`, `NameToString` (:66), but **no `StringToName` and no char-code function**. Decoding ints to
  text in script is possible (StrChar per char); encoding text to ints needs a 95-entry lookup with
  `StrMid` + `StrChar` comparison. Prefer `name` and `int` ids on the wire.
- **Single player entity**: `thePlayer` is one native global; Geralt/Ciri swap via `ChangePlayer`. Remote
  players must be NPC puppets (§3).
- **Menus pause the world** (§1.2): timers stop, so a client in its inventory freezes its own simulation. Since T320
  the script pauses and the Esc menu's engine pause go in a session with another player (saving still pauses).
  Wrap `Pause` callers or accept it and keep the network running in the ASI thread.
- **Death flow**: `CPlayer.OnDeath` (`player.ws:1068`) → `hud.StartDeathTimer` (:1151, `hud.ws:208`) →
  `RequestMenu('DeathScreenMenu')` (`hud.ws:237`) → `LoadLastGameInit(true)` (`DeathScreenMenu.ws:195`,
  `hudModuleDeathScreen.ws:146`). In co-op, wrap `CPlayer.OnDeath` or the HUD death timer so a death does not
  reload a save. Replace it with a downed/respawn flow.
- **Weather**: `GetWeatherConditionName()`, `RequestWeatherChangeTo(name, blend, questPause)`
  (`engine/environment.ws:53-54`), native. The host can sync weather.
- **Debug cheats** for tests: `god_internal()` (`temp.ws:6064`), `spawn(name, qty, dist, hostile, level)`
  (`temp.ws:6820`).
- **Time scale** effects (`CR4Game.SetTimescaleSources` `r4Game.ws:393`) slow the local sim (witcher senses,
  radial menu). This breaks the shared clock unless disabled in co-op.


### 8.2 Gold API for giving gold (T191 read, Group 67, 2026-12-18)

Paths under `content0/scripts/`. VERIFIED from the scripts unless marked.

| Fact | Where | Status |
|---|---|---|
| `CInventoryComponent.GetMoney() : int` returns `GetItemQuantityByName('Crowns')` | `game/components/inventoryComponent.ws:149-152` | VERIFIED |
| `AddMoney(amount)` does nothing for `amount <= 0`; otherwise `AddAnItem('Crowns', amount)` with the GUI informed (`dontInformGui` is not set), plus telemetry for the player | `inventoryComponent.ws:167-178`; `AddAnItem` `:937-981` | VERIFIED |
| `RemoveMoney(amount)` returns void and ignores the bool of `RemoveItemByName`; does nothing for `amount <= 0` | `inventoryComponent.ws:180-191` | VERIFIED |
| `RemoveItemByName(name, qty)` returns false (removes nothing) when the total is below `qty` or `qty == 0` | `inventoryComponent.ws:1022-1050` | VERIFIED. Check `GetMoney` first: `RemoveMoney` never reports a failure. |
| `CPlayer.GetMoney/AddMoney/RemoveMoney` forward to `inv` | `game/player/player.ws:2141-2154` | VERIFIED |
| Quest rewards show coins with `thePlayer.DisplayItemRewardNotification('Crowns', n)` after `inv.AddMoney` | `game/r4Game.ws:1125, 1132`; `game/player/r4Player.ws:11480-11485`; `game/gui/hud/hud.ws:1330` (`OnItemRecivedDuringScene`) | VERIFIED |
| The save menus honour no-save locks: `theGame.AreSavesLocked()` | `game/gui/main_menu/ingameMenu.ws:832, 3520`; `game/gui/main_menu/ingamemenu/igmStructureCreator.ws:178` | VERIFIED |
| U1: what the HUD shows after `AddMoney` alone (a popup, or only the counter) | | UNKNOWN (scenario or owner check) |
| U2: whether a no-save lock also blocks the quicksave key | | INFERRED (the menus check it; the key path was not read), owner check |

### 8.3 Quest rewards (M11 spike S3, 2026-12-19, scenario `reward_probe` on the local branch `spike/m11`, 7 runs, white-orchard fixture, Polish game)

The probe wrapped `CR4Game.OnGiveReward` (logging, then `wrappedMethod`). Fixture state: level 1, 618 experience, no
gold, difficulty 1, no NG+. Active quests: "Q001 Find Yennefer" (objective "Ask Nilfgaardians about Yennefer"),
"mq0003: Noonwraith", "MQ0001 Missing Brother". The inn fistfight (`q001_2_after_bandits`, 350) is already done there.

| Fact | Evidence | Status |
|---|---|---|
| Reward definitions are `gameplay\rewards\rewards.xml` in `content0/bundles/xml.bundle` (zlib): 622 `<reward name level experience gold achievement>` entries, some with `<items>`. Every name is ASCII `[A-Za-z0-9_]`, at most 39 characters, no duplicates. Experience 0 to 4000; 26 have an achievement | Read from the bundle. TOC: `POTATO70`, TOC size at 0x10, entries of 0x130 bytes from 0x20 (name 0x100, MD5 16, offset u32 at 0x110, size at 0x118, compressed size at 0x11c) | VERIFIED |
| `theGame.GetReward(name, out r)` returns the definition and does not apply it. Unknown name: false, all zeros. Logged: `q001_1_after_dream` 250 xp, level 1; `mq0004_01_returned_pan` 10 xp + 5 each of Baked apple, Bread, Apple juice; `mq0005_02_arsonists_pay` 50 xp, 20 gold; `q002_1_helped_herbalist` 350 xp, 50 gold, level 2, 3 items; `q002_5_after_emhyr` 150 xp, achievement 1; `mh101_final_reward` 235 xp, 235 gold, level 8 | (a), every run | VERIFIED |
| A real quest-graph `CQuestRewardBlock` raises `CR4Game.OnGiveReward` and our wrap: mq0004 "A Frying Pan, Spick and Span", block `Reward [mq0004_01_returned_pan]` after `PLAYER has mq0004_frying_pan > 0`; target `thePlayer`, the full definition (10 xp, 0 gold, 3 items); `IsDialogOrCutscenePlaying()` false at that moment. The probe talked to the old woman by script (`PlayDialog`, "Dobrze, pomogę ci." sets `mq0004_quest_accepted`), set `mq0004_breakable_door_destroyed` in place of the Aard hits, teleported through the door triggers and added the pan with `AddAnItem`; the reward block itself is the game's | (b), run `20261219_115018` | VERIFIED (gate passed) |
| `theGame.GiveReward(name, thePlayer)` called from script raises the same event synchronously, the vanilla amounts applied (`mq0005_02_arsonists_pay`: +50 xp, +20 gold) | (b), runs `114824`, `115018` | VERIFIED |
| `theGame.OnGiveReward(thePlayer, name, r)` called directly, with `r` from `GetReward` and `gold = 0`, `items.Clear()`, `achievement = 0`: only experience is added (`q002_1_helped_herbalist`: +350 xp, gold +0, inventory +0). A direct call goes through our wrap too, so a wrap that publishes rewards must tell its own grant apart | (c), every run | VERIFIED |
| Reward names of the expansions (Hearts of Stone, Blood and Wine): M11 shares only names of `q`, `mq`, `sq` or `mh` and a digit, checked against the base game's `rewards.xml` only (622 names: repeatable ones are `lw_rescuetown_*` and `hr*_regular_reward_repeat`; fistfights `ff`, `br`, gwent `cg`, races `hr` are per player) | not read | UNKNOWN |
| `CR4Game.GameplayFactsSet(name, value)` / `GameplayFactsQuerySum(name)` (`r4Game.ws:1769`, `1824`): a `string` key of any length, kept in `private saved var gameplayFacts` (`r4Game.ws:60`), so it is written into the save; `GameplayFactsAdd` ignores values below 0. M11 keeps its once-per-reward marks there (`w3c_xpg_<reward>`, `w3c_xpo_<reward>`) | read | VERIFIED (source); persistence across a save and load not run |
| Vanilla scaling in `OnGiveReward` applied to these: none visible at level 1 to 2 against reward levels 1 to 2 (amounts equal the definitions). The level-gap, NG+ and difficulty branches (`r4Game.ws:1025-1094`) were not exercised | (b), (c) | UNKNOWN in game (read only) |
| The plugin in the game process under Proton: `SHGetKnownFolderPath(FOLDERID_Documents)` = `C:\users\steamuser\Documents` (S_OK), `USERPROFILE` = `C:\users\steamuser`; `<Documents>\The Witcher 3\gamesaves\*.sav` lists the saves (4 on the dev machine, the newest `w3cfixture.sav`, 223314 bytes); the exe path is `S:\steamapps\common\The Witcher 3\bin\x64_dx12\witcher3.exe` | (d), plugin log, every run | VERIFIED (Proton). Windows, OneDrive-redirected Documents, GOG and Epic: UNKNOWN |
| Quest NPCs of an inactive community are not loaded: `GetEntityByTag('mq0004_old_woman')` was NULL at the fixture spot and found her ("Staruszka", interaction scene) after a teleport next to her house | (b) | VERIFIED |


### 8.4 Items between players (M12 spike S4, 2026-12-19, scenario `item_probe` on the local branch `spike/m12`, 7 runs, white-orchard fixture, Polish game)

The probe added items with `thePlayer.inv.AddAnItem`, raised the player from level 1 to 38 with
`GetWitcherPlayer().AddPoints(EExperiencePoint, 60000, false)` and compared copies. Runs: `20261219_132514` (compile
error, see below), `132630` (no menu tick), `133204` ((d)), `133355`, `133617`, `133825`, `134054` (damage, rolls, the
fixed-values check). Item definitions are read from `gameplay\items\*.xml` in `content0/bundles/xml.bundle`.

| Fact | Evidence | Status |
|---|---|---|
| Attribute values with a range (`min` < `max` in the ability's XML) are rolled per item instance: two `'Short sword 1'` (tag `Autogen`) added at level 1 have the same abilities (`Default weapon _Stats`, `Short sword 1 _Stats`, `autogen_steel_base`, `autogen_steel_dmg`) and level 1, but `SlashingDamage` 32.25 and 29.82 (also 29.24 / 29.71 in another run). Two `'Nilfgaardian sword 1_crafted'` (quality 3) have damage 85 each (fixed in `_Stats`) but random `MA_*` enhancements (`AddRandomEnhancementToItem`, `inventoryComponent.ws:4839`) with rolled values (`MA_QuenIntensity` `spell_power_quen` mult 0.0124) | runs `133355` to `134054` | VERIFIED |
| `AddItemCraftedAbility(id, name, true)` rolls the ability's ranged values again: rebuilding a copy to the original's exact ability multiset (remove extras with `RemoveItemCraftedAbility`, add missing ones) gives the same names and level but other values: Autogen damage 32.43 or 27.69 against the original's 29.24 or 32.25; `MA_QuenIntensity` 0.0165 against 0.0124, `MA_ArmorPenetration` `armor_reduction` 14.90 against 11.77. `RemoveItemCraftedAbility` removes one instance per call and lowers an Autogen item's level with the `autogen_*_dmg` count (level 30 with 34 of them, level 1 with one) | runs `133355`, `133825` | VERIFIED |
| `CInventoryComponent` has no script setter for an item's attribute values: its imports read them (`GetItemAttributeValue` `:682`, `GetItemAbilityAttributeValue` `:197`, `GetItemAttributes` `:688`, `GetItemBaseAttributes` `:685`), none writes them | `inventoryComponent.ws` imports | VERIFIED (source) |
| **(b) outcome**: an Autogen item, or one with a random enhancement, cannot be rebuilt exactly on another inventory. An item whose every ability has fixed values can: two `'Starting Armor'` give armor 15 and 15, all 8 attributes equal | runs `133617`, `134054` | VERIFIED |
| The check "nothing rolled": for each name in `GetItemAbilities(id)`, for each attribute in `theGame.GetDefinitionsManager().GetAbilityAttributes(ability, out attributes)`, `GetAbilityAttributeValue(ability, attribute, out min, out max)` has equal `valueBase`, `valueAdditive` and `valueMultiplicative`. It reported `fixed` for `'Starting Armor'`, and `rolled` for `autogen_steel_base.SlashingDamage` and `autogen_steel_dmg.SlashingDamage` (Autogen swords, including `'Nilfgaardian sword 1'`, which is Autogen) and `MA_CriticalDamage.critical_hit_damage_bonus` 0.01..0.1 (a crafted quality-3 sword) | run `134054` | VERIFIED |
| Item level: an Autogen item gets a level from the player's level when added (`GenerateItemLevel`, `inventoryComponent.ws:4415`): at player level 38, 30 and 26 in two runs. `'Nilfgaardian sword 1_crafted'` (not Autogen) stays level 7 at player levels 1 and 38 | runs `133355`, `134054` | VERIFIED |
| Level after the rebuild (M12 Codex point 5, T280): `'Short sword 1'` rebuilt by `W3CItemRebuild` to `autogen_steel_base` ×1 and `autogen_steel_dmg` ×5 at player level 1 was level 4 in 33 of 40 copies and 5 in 7 (damage 55..64; vanilla `GetItemLevel` reads the rolled damage, `inventoryComponent.ws:310`); the copy `item_receive` got was level 4 (damage 58.17). A plain `AddAnItem` copy at player level 1 has `autogen_steel_dmg` ×1 and level 1. So the rebuild keeps the giver's level within one step | `item_receive` with a probe on `fix/m12-codex`, run `20261219_181921` | VERIFIED |
| Reading damage: `inv.GetItemPrimaryStat(id, out label, out value)` (`inventoryComponent.ws:3271`) gives what the inventory shows (label `Obrażenia` or `Pancerz` in the Polish game); `GetItemAttributeValue(id, 'SlashingDamage').valueBase` gives the same number. `CalculateAttributeValue(GetItemAttributeValue(...))` returned 0 for these base-only values (`valueMultiplicative` 0), so it is not a damage reading | runs `133355`, `133617` | VERIFIED |
| (c) `inv.SetItemDurabilityScript(id, GetItemMaxDurability(id) * 0.5)` then `GetItemDurability` reads 50 of 100 | every run from `132630` | VERIFIED |
| (d) `@wrapMethod(CR4InventoryMenu) function FinalDropItem(item, quantity) : bool` returning true without `wrappedMethod` replaces the drop: called directly and through the menu's `DropItem(item, 1)` (`inventoryMenu.ws:3223`), both calls reached the wrap and the item stayed (`IsIdValid` and quantity 1). The calls were made from a wrap of the menu's `event OnConfigUI()` (`inventoryMenu.ws:130`, wrapped with `function`), with the menu opened by `theGame.RequestMenuWithBackground('InventoryMenu', 'CommonMenu')` | run `133204` and every later run | VERIFIED (gate passed) |
| A wrap of `CR4InventoryMenu`'s `event OnTick(timeDelta)` (`inventoryMenu.ws:1610`) logged nothing in 300 s with the menu requested as above | run `132630` | VERIFIED once; why is UNKNOWN (menu not ticking under the background request, or the wrap not reached) |
| (e) `AddAnItem('w3c_no_such_item', 1)` returns an array of one id, not an empty one. That id is not valid: `IsIdValid` false, `GetItemName` `None`, `GetItemCategory` `None`, `GetItemQuantity` 0 (a real one: `'Short sword 1'`, `steelsword`). Check a received item with `ids.Size() > 0 && inv.IsIdValid(ids[0]) && inv.GetItemName(ids[0]) == name` | every run from `133355` | VERIFIED |
| `IsItemSingletonItem` is false for `'Short sword 1'` | every run | VERIFIED |
| Writing an `@addField(CR4Game)` field through `theGame.` from a function of another class (`theGame.w3cProbeDrop = 1` in a `CR4InventoryMenu` wrap and in a `CR4Player` method) disabled the mod with a compile error; the same reads and writes through `@addMethod(CR4Game)` accessors compiled. Which statement failed is UNKNOWN (one launch; the game logs no compile message, `runtime-and-platforms.md`, open question 15) | run `132514` | VERIFIED once |
| `NameToString('')` returns `"None"`, not an empty string: an empty name sent as text gives the word None (`W3CItemSend` therefore packs a name only when `IsNameValid(n)`, `core/misc.ws:53`) | scenario `item_receive` on `feature/trade` (M12), 2026-12-19, a debug line in the installed scripts; before the fix every GOT and BACK of `item_receive` was refused by the plugin (a GOT with the name None) | VERIFIED |
| `AddAnItem('Dwarven spirit', 1)` while the player has a stack of it returns the id of that stack (it was in `GetItemsIds` before the add); for a singleton the player has, `AddAnItem` returns the ids it has without adding (`inventoryComponent.ws:944`) | scenario `item_receive` (BACK `merged`), 2026-12-19; the singleton case read only | VERIFIED (stack); singleton read in the script |
| A `@wrapMethod(CR4InventoryMenu) function OnConfigUI()` that calls `wrappedMethod()`, then `DropItem(item, 1)` into a local and closes with the menu's own `GetRootMenu().CloseMenu()` (`menuBase.ws:612`, protected, usable in a wrap) compiles and runs: the drop goes through `FinalDropItem` and the whole menu closes (scenario `item_give`, M12). The same wrap with an early `return;` and `theGame.GetGuiManager().GetRootMenu().CloseMenu()` (`CR4Menu`, `r4guimanager.ws:209`) disabled the mod; which of the two did it was not isolated | `feature/trade` runs, 2026-12-19 | VERIFIED (working form); cause UNKNOWN |

---

### 8.5 Fast travel together and map pings (M13 spike S5, 2026-12-19, scenarios `ft_probe` and `pin_probe` on the local branch `spike/m13`, white-orchard fixture, Polish game)

Runs: `20261219_154602` (compile error), `154644` to `154737` (`compile`, bisecting it), `154804` (no peer: the
harness started the orbiter only on a `waiting for peer` info line), `155257` and `160849` (stuck on a black loading
screen, see below), `161936` (stopped), `162635` (`ft_probe` PASS), `163114` (`pin_probe`, screenshots). The user's
saves were copied in full before the first run; their sha256 were the same after every run.

| Fact | Evidence | Status |
|---|---|---|
| `@wrapMethod(CCommonMapManager) function PerformLocalFastTravelTeleport(destinationPinTag : name)` and `function PerformGlobalFastTravelTeleport(destinationArea : name, destinationPinTag : name)` compile and run (`CCommonMapManager` is an `import abstract class`; its script functions take `@wrapMethod`). Each fired once per fast travel | run `162635` | VERIFIED (gate passed) |
| The arrival, computed in the wrap before `wrappedMethod` with `GetFastTravelPointPosition(worldPath, tag, !thePlayer.IsSailing(), pos, rot)` (`commonMapManager.ws:1072`; local: `theGame.GetWorld().GetDepotPath()`, global: `GetWorldPathFromAreaType(destinationArea)`), is where the player lands: local 384 m to `woesong_bridge`, 0.01 m (earlier run 293 m to `woodcutters_lodge`, 0.07 m); global from Velen (world 4) to White Orchard, 0.01 m | runs `155257`, `162635` | VERIFIED |
| `GetWorldPathFromAreaType` takes the `areaName` of `GetAreaMapPins()` (`'AN_Prologue_Village'` for White Orchard); `GetEntityMapPins(worldPath)` lists the signposts with `entityType == 'RoadSign'`, `entityName` the pin tag and `fastTravelTeleportWayPointPosition` the landing spot | run `162635` | VERIFIED |
| A reliable EVENT (`W3C_SendEvent`) queued in the global wrap, before `wrappedMethod` starts the world change, reached the fakeclient between two STATEs still sent from the old world (Velen position) | run `162635`, `fakeclient.log:2709` | VERIFIED |
| Vanilla's `RequestAutoSave("fast travel", true)` in both Perform* wrote no save while the test session held its no-save lock (`AreSavesLocked`): `gamesaves` unchanged after a local and a global fast travel. Whether `force = true` passes the lock in other states is UNKNOWN; the plan sends nothing that saves | run `162635` | VERIFIED (with the lock) |
| M10 travel (`W3CFindTravelStart` body) to a given position, same world 293 m with a loading screen: done 0.2 m from the target after 2.4 s; to Velen: arrived 0.0 m, done 0.1 m after 4.2 s | run `162635` | VERIFIED |
| `W3CFindTravelTick` runs only from `W3CMenuTimer`, which `OnSpawned` (`scripts/w3c_net.ws`) adds for no scenario or a listed one. A scenario outside the list that starts an M10 travel leaves the screen black with the loading text for good (the fade-in never comes) | runs `155257`, `160849` | VERIFIED |
| `@wrapMethod(CR4MapMenu) function OnUserMapPinSet(posX, posY, type, fromSelectionPanel, insideBounds)` (`mapMenu.ws:1812`, an `event`) compiles and runs; called from the map's `OnConfigUI` wrap with a world position it got `x -55.2 y -35.1 type 0 panel 0 inside 1`, `m_shownArea` and `m_currentArea` `AN_Prologue_Village`, user pins 0 -> 1, and `GetUserMapPinByIndex(0, ...)` gave the same area, x, y and type | run `163114` | VERIFIED (gate passed) |
| In a `@wrapMethod` of an `event` (`OnConfigUI` of `CR4MapMenu`, wrapped with `function`), a bare `return;` disabled the mod; the same wrap with the code in an `if` block compiled. This is probably the M12 failure of §8.4 (early return), not `theGame.GetGuiManager().GetRootMenu()` | runs `154602` to `155257` (bisected: only that part failed, and only that line changed) | VERIFIED |
| World map ping pins pushed from the `UpdateEntityPins` wrap (as §1.6a) at the player + (60, 30), + (100, 30), + (140, 30) drew as `"NoticeBoard"`, `"Herbalist"` and `"Horse"` icons in one row 40 m apart, at the expected scale | run `163114`, screenshot | VERIFIED |
| Whether the user pin set this way draws on the open map is UNKNOWN (a diamond icon in the screenshot is about 20 m from its position). Whether clicking a pushed ping pin changes `GetUserMapPinCount` is UNKNOWN (no click in a script run) | run `163114` | UNKNOWN |
| Minimap marker: a `LoadResource("lootbag")` entity created with `PM_DontPersist` and a tag 39 m away, `SetHideInGame(true)`, then `EnableDynamicMappin(tag, true, 'NoticeBoard', false, true)`: `CreateEntity` returned an entity, but the minimap showed no new icon (screenshots with and without it are the same). Why (the hidden entity, the template, the minimap's range) is UNKNOWN | run `163114` | VERIFIED (not shown) |
| `OnUserMapPinSet(x, y, 0, false, true)` twice at two spots leaves one user pin (count 0 -> 1): the second moves the type 0 pin; at the first spot again it moves back. `ToggleUserMapPin` is native (`commonMapManager.ws:142`); vanilla passes it the world's area from `GetAreaFromWorldPath` when the map shows the current world, `m_shownArea` otherwise (`mapMenu.ws:1825`) | `ping_send` run on `feature/party`, 2026-12-19 | VERIFIED (type 0 only) |
| A local variable named `name` (`var name : string;`, the type's own word) disabled the mod; renamed, the same file compiled | `feature/party` compile runs, 2026-12-19 (only that line changed between them) | VERIFIED |
| Save and load after a ping (point 7) was not run: a scripted `SaveGame` ends the game (T101). By construction a ping never calls `ToggleUserMapPin` and draws only from the `UpdateEntityPins` wrap | read | INFERRED; owner check D18 |

## Open questions (runtime testing or exe-level RE)

1. ~~Annotations on events, timer functions, import-class methods, `@addMethod` timer?~~ Answered in §1.7: all work
   when written with `function`.
2. ~~Is `CR4Game.OnTick()` per frame, and does it run while paused?~~ Answered in §1.7: yes and yes. Loading: U.
3. ~~Frequency of `AddTimer(name, 0, true)`?~~ Every frame (§1.7). A 0.05 s period capping at 20 Hz above 20 fps: U.
   `TICK_PrePhysics` vs `TICK_Main`: U.
4. Partly answered in §1.7: spawns with `PM_DontPersist`, starts in `NewIdle`, bald and unarmoured. Open:
   why re-issued `ActionMoveTo*` returns false, `IssueRequiredItems`/`SetAppearance`, quest/scene isolation.
5. Is `GetGuidHash()` identical across machines for (a) layer-placed NPCs, (b) community-spawned NPCs,
   (c) encounter spawns, (d) containers? Part 1 (same machine, two launches) answered in §1.8; (c) answered in §1.9:
   not even between launches on one machine, so not across machines. The encounter's own hash is stable across launches
   on one machine; across machines U, as (a) and (d).
6. Can a remote dialog choice be injected reliably with `SendSignal(SSST_Accept, idx)` on a client running the
   same scene? Are scenes deterministic across clients?
7. Facts DB: is there a native way (exe) to enumerate all facts for a JIP snapshot? Is a `GEC_Fact` listener
   possible without a per-name filter?
8. ~~Where does `LogChannel` write?~~ Answered: `scriptslog.txt`, see runtime-and-platforms.md. Debug console: still U.
9. ~~Does the game exit cleanly?~~ `RequestExit()` does (§1.7); `ExitGame()` untested and not needed.
10. ~~Does `LoadLastGameInit` work from the main menu?~~ Yes, from a `CR4Game.OnTick` wrap (§1.7).
11. Can `Pause("menus")` be suppressed without breaking menu input, given that UI code expects a paused world? Lifted
    from `OnTick` (T320); CommonMenu keeps gameplay input blocked itself (`theInput.StoreContext('EMPTY_CONTEXT')`,
    `commonMenu.ws:384`). How the menus behave unpaused in the game: UNKNOWN until `menu_nopause` runs.
12. ~~`SetRawPlacement` every frame?~~ No: it jumps (§1.7). `TeleportWithRotation` every frame is smooth.
13. ~~Oneliner timeout and range?~~ No timeout, stays until `OnRemoveOneliner` (VERIFIED in game). Hidden beyond 45 m
    (`VISIBILITY_DISTANCE_SQUARED = 2025`, `hudModuleOneliners.ws:21`, VERIFIED in source).
14. ~~Game time and weather for T57?~~ Partly answered (VERIFIED in game 2026-12-15, spike T63, White Orchard,
    scripts log):
    - `theGame.GetGameTime()` runs 15 game seconds per engine second (`GetHoursPerMinute()` = 0.25); hours, minutes
      and seconds of the day from `GameTimeHours/Minutes/Seconds`.
    - `theGame.SetGameTime(t, false)` takes effect in the same frame, forwards (+2 h) and backwards (-1 h, and to 00:30
      of the same day), and the clock runs on from there. Five +30 s sets in a row: no error in the log.
    - `GetWeatherConditionName()` (global) names the current weather (`WT_Mid_Clouds` in the fixture).
      `RequestWeatherChangeTo(name, blend, false)` (global) returns true for a known name and false for an unknown
      one; with a 5 s blend the name changed 5 s later, with 0 s within 1 s. `GetWeatherBlendTime` returned true, 0.
    - Weather names: the 19 `WT_*` names in the vanilla scripts (table in `scripts/w3c_world.ws`); which of them each
      area accepts is UNKNOWN (an area may refuse another area's weather: T57 asks only while both are in one area).
    - UNKNOWN: whether a visible sky jump, quest time conditions or NPC schedules suffer from `SetGameTime`
      (`callEvents = false` skips the time events); whether `RequestWeatherChangeTo(..., false)` from T57 fights a
      quest's own weather that is not paused (T57 asks again every 10 s while the weather differs, but not while
      `IsWeatherPauseRequested()` is true: quests and scenes pause it with `questPause = true`, meditation reads it). A following player's fast travel is
      overridden by the authority's clock; while it meditates (states `Meditation`, `MeditationWaiting`) T57 leaves its
      clock alone, and corrects it afterwards. Setting back across midnight would run the day counter back: T57 waits
      for the authority to pass midnight when it is at most an hour behind, and otherwise moves forward to its time of
      day on the same day. T57 sets the clock only when it is more than 300 game seconds
      (20 s at the default rate) off.
15. ~~Does `EnableDynamicMappin` work for a dynamically spawned tagged entity?~~ Yes, with `useAgents = false`
    (VERIFIED in game 2026-12-14, spike T56, screenshots of scenario `ghost`):
    `GetCommonMapManager().EnableDynamicMappin(tag, true, 'QuestAvailable', false, true)` right after `CreateEntity`
    shows a "!" pin on the minimap that follows the entity; `useAgents = true` (the vanilla call for actors,
    `EDM_QuestAvailable`) shows nothing for our puppet. `enable = false` removes it (scenario `area_change`). Only
    pin types the HUD already knows have an icon (`hudModuleMinimap2.ws`, `mapMenu.ws`); none means "player". Icons
    per type and the world map: §1.6a (M10 spike S2).
16. ~~Can players collide with each other's puppets?~~ Yes (VERIFIED in game 2026-12-15, spike T61, two runs; the
    orbiter circled 0.5 m around the standing player, samples every 0.25 s):
    - Collisions as before (`EnableCharacterCollisions(false)`): the walking puppet passes 0.16-0.34 m from the
      player's centre, through the player; the player is never pushed.
    - After `EnableCharacterCollisions(true)` on the puppet (returns false, the previous state): the puppet never
      comes closer than ~1.0 m (0.98-2.4 m over 80 samples), keeps walking (no stuck teleport, error ~1 m). A puppet
      that keeps walking into the standing player pushes it: 0.4 m over 25 s, then 0.91 m within one second (T62,
      `ghost_bump`, puppet at 0.72-1.6 m). So T62 also keeps the puppet's goal out of the player's body (moved to
      1.2 m from the player's centre): the puppet waits beside the player instead of pushing. A waiting puppet that
      starts to move swings into the player on its first steps (0.75 m push, also with its path bent round the body
      along a tangent), so a body that moves within 1 m of the player's body has no collisions until it stands again
      or is clear (`ghost_bump`: it then passes the player at 0.13 m without moving it). The one push seen (1.28 m) came at the switch itself, when the puppet
      stood inside the player: overlapping bodies are separated by moving the player.
    - The puppet's horse (`LoadResource('horse')`) already collides with the player without any call:
      `EnableCharacterCollisions(true)` on it returns false and changes nothing seen; a horse teleported next to the
      player (the stuck fallback on a 1.5 m orbit) pushed the player 0.62 m. The seated puppet has
      `EnableCollisions(false)`.
    So T62 turns character collisions on for a body that stands still, or moves more than 1 m clear of the player's
    body, and never while it may overlap the player (off at spawn and at each teleport); the puppet's goal is kept out
    of the player's body. A standing puppet blocks the player; a moving one near the player does not. Blocking is
    local and visual only (CLAUDE.md, rule 6).

---

## Recommended hooks for the first vertical slice (see each other's position)

Goal: two clients, each sees the other's Geralt walking around. No combat, no NPC sync.

| Step | Hook / API | Where it lives | Notes |
|---|---|---|---|
| 1. Session init | `@wrapMethod(CR4Game) OnGameStarted(restored)` → `wrappedMethod(restored)`, then `W3C_SessionStart()` | `r4Game.ws:784` | Fallback if event wrapping fails: wrap `CR4Player.OnSpawned`. |
| 2. Ready flag | `@wrapMethod(CR4Game) OnAfterLoadingScreenGameStart()` | `r4Game.ws:846` | Start sending only after this. |
| 3. Tick | `@addMethod(CR4Player) timer function CoopTick(dt : float, id : int)` + `AddTimer('CoopTick', 0.f, true)` in a wrapped `CR4Player.OnSpawned` (chosen, §1.7) | `entity.ws:19`, `r4Player.ws:490` | Alternatives that also work: `@wrapMethod(CPlayer) function PlayerTick(...)`, `@wrapMethod(CR4Game) function OnTick()` (also runs paused and on the main menu). |
| 4. Send (10–20 Hz) | `pos = thePlayer.GetWorldPosition()`, `yaw = thePlayer.GetHeading()`, `spd = thePlayer.GetMovingAgentComponent().GetRelativeMoveSpeed()`, `st = thePlayer.GetCurrentStateName()` → `W3C_SendPose(pos.X, pos.Y, pos.Z, yaw, spd, st)` | `node.ws:24/39`, `movingAgentComponent.ws:84`, `object.ws:30` | Floats and a name only, all bridge-safe. Add the area: `theGame.GetCommonMapManager().GetCurrentArea()` (`commonMapManager.ws:148`). |
| 5. Receive | Each tick: `W3C_PollPeer(i) : int` plus `W3C_PeerX(i)/Y/Z/Yaw/Speed : float` | native bridge | Pull model; no callbacks into script needed. |
| 6. Spawn proxy | `tpl = (CEntityTemplate)LoadResource("characters\npc_entities\main_npc\geralt_npc.w2ent", true)`; `CreateEntity(tpl, pos, EulerAngles(0,yaw,0), true, false, false, PM_DontPersist, tags=['coop_peer_N'])` | `resource.ws:6`, `engine/game.ws:129` | Fallback template: a preset NPC from `gameplay\templates\characters\presets\...`. |
| 7. Neutralise proxy | `SetImmortalityMode(AIM_Invulnerable, AIC_Default, true)`; `SetTemporaryAttitudeGroup('friendly_to_player', AGP_Default)`; `isAttackableByPlayer = false`; `EnableCharacterCollisions(false)`; `GetComponent('talk').SetEnabled(false)`; optionally `ForceAIBehavior(new CAIIdleTree, BTAP_AboveEmergency2)` | `actor.ws:416/557/9/1030`, `npc.ws:446`, `actor.ws:1039` | Verify each in-game. |
| 8. Drive proxy | Per-frame `TeleportWithRotation` toward the interpolated position (VERIFIED smooth, no step animation). Re-issued `ActionMoveTo*` returned false in T8 (§1.7); animated locomotion is open (T19) | `entity.ws:47`, `actor.ws:783/785` | Speed → move type thresholds in §1.7. |
| 9. Nameplate | `module = (CR4HudModuleOneliners)((CR4ScriptedHud)theGame.GetHud()).GetHudModule("OnelinersModule"); module.OnCreateOneliner(proxy, "P2", 9000+N)` | `hudModuleOneliners.ws:86` | Text built in script from an int peer id. |
| 10. Feedback | `((CR4ScriptedHud)theGame.GetHud()).HudConsoleMsg("Peer N joined")`, `LogChannel('W3Coop', ...)` | `hud.ws:1511`, `misc.ws:9` | |
| 11. Teardown | `@wrapMethod(CR4Game) OnBeforeWorldChange(world)` and `OnGameEnded()` → `proxy.Destroy()` | `r4Game.ws:832/1200`, `entity.ws:34` | Respawn after `OnAfterLoadingScreenGameStart`. |
| 12. Test cmds | `exec function coop_spawnpeer()`, `exec function coop_status()` | own file | Manual testing without a second client. |

Out of scope for slice 1 but worth wiring early: block client saves (`CreateNoSaveLock`, `commonGame.ws:197`)
and stop menu pause (§1.2) so a peer opening the inventory doesn't freeze its own updates.
