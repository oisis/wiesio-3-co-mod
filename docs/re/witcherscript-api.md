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
- No vanilla file uses annotations. `@wrapMethod` on a script method of an `import class` type works
  (VERIFIED 2026-12-13: `@wrapMethod(CR4GuiManager) function OnEnteredMainMenu()` in `scripts/w3c_core.ws`).
  Events are wrapped with the keyword `function`, not `event` (seen in WitcherOnline scripts, not yet run by us).
  Events and `timer function`s: INFERRED (see Open questions).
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
| `theSound`, `theCamera`, `theTelemetry` | native | |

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
| `public function OnTick()` | `r4Game.ws:754` | script, called natively (no script caller found) | **Per-frame candidate** (INFERRED per-frame; runs `envMgr.Update()` and `FirePostponedPreAttackEvents()`). |
| `event OnSpawnPlayerHorse()` | `r4Game.ws:1665` | script | Roach summon. |
| `function SetIsDialogOrCutscenePlaying(b)` | `r4Game.ws:1248` | script | Called on scene start/end (§7). |
| `CGame.IsPaused()/IsActivelyPaused()/IsPausedForReason(s)` | `engine/game.ws:22/49/25` | native | Pause detection. |
| `CGame.Pause(reason)/Unpause(reason)` | `engine/game.ws:34/37` | native | Menus call these from script: `commonMenu.ws:178,665`, `ingameMenu.ws:407`, `mapMenu.ws:50`, `popupMenu.ws:54`, `DeathScreenMenu.ws:31`, `tutorialPopup.ws:119`. Wrap those callers to stop menus pausing during co-op. |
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

Co-op: wrap both fast-travel functions to broadcast the destination and to gate global travel on the host.

---

## 2. Player state to send

| Data | API | file:line | Kind | Status |
|---|---|---|---|---|
| Position | `CNode.GetWorldPosition() : Vector` | `engine/node.ws:24` | native | VERIFIED |
| Rotation / yaw | `GetWorldRotation() : EulerAngles`, `GetHeading() : float` | `node.ws:27/39` | native | VERIFIED |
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
- Generic NPC presets: `gameplay\templates\characters\presets\<faction>\*.w2ent` (many in `temp.ws`).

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

---

## 5. NPCs / AI

| Topic | API | file:line | Kind / status |
|---|---|---|---|
| Enumerate | `CCommonGame.GetAllNPCs(out npcs)` | `commonGame.ws:147` | native, VERIFIED |
| By tag | `GetNPCByTag/GetNPCsByTag/GetActorByTag/GetActorsByTag`, `CGame.GetEntitiesByTag/GetNodesByTags` | `commonGame.ws:159-164`, `engine/game.ws:140-146` | native |
| Spatial | `FindGameplayEntitiesInRange(out ents, center : CNode, range, maxResults, tag, queryFlags, target, className)` (+ Sphere/Cylinder/Cone/Box) | `game/actorsStorage.ws:84-140` | native |
| Identity | `CEntity.GetGuidHash() : int` | `entity.ws:323` | native. INFERRED: stable across clients for layer-placed (editor) entities; random for dynamically spawned ones (community/encounter) |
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

Quest graphs, phases and blocks are native (`CQuestGraphBlock` `quests/blocks/questBlock.ws:10`). Scripts only
supply `quest function`s (361 in `quests/quest_function.ws`) and `CQuestScriptedCondition` subclasses
(`quests/quest_condition.ws:6`). No API to read quest-graph progress or the active phase.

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

Co-op (INFERRED): the host is in the scene and clients become spectators or are teleported/hidden. Choices go
only from the scene owner via `OnDialogOptionAccepted` → network → `SendSignal` on other clients that run the
same scene. Scene determinism across clients is unproven.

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
- **Menus pause the world** (§1.2): timers stop, so a client in its inventory freezes its own simulation.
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

---

## Open questions (runtime testing or exe-level RE)

1. Do loose-script annotations work on (a) `event`s, (b) `timer function`s, (c) script methods of
   `import class` types (`CR4Game.OnGameStarted`, `CPlayer.PlayerTick`; **(c) VERIFIED** with `CR4GuiManager`), (d) `@addMethod` of a new
   `timer function` on `CR4Player` so `AddTimer` can call it?
2. Is `CR4Game.OnTick()` called once per frame, and does it run while paused or loading?
3. Real frequency of `AddTimer(name, 0, true)`: every frame? Capped? Does `TICK_PrePhysics` vs `TICK_Main` change it?
4. Does `characters\npc_entities\main_npc\geralt_npc.w2ent` spawn cleanly via `CreateEntity` with
   `PM_DontPersist`, accept `ActionMoveToAsync`, `IssueRequiredItems`, `SetAppearance`, and stay out of
   quest logic? Which AI tree does it start with?
5. Is `GetGuidHash()` identical across machines for (a) layer-placed NPCs, (b) community-spawned NPCs,
   (c) encounter spawns, (d) containers?
6. Can a remote dialog choice be injected reliably with `SendSignal(SSST_Accept, idx)` on a client running the
   same scene? Are scenes deterministic across clients?
7. Facts DB: is there a native way (exe) to enumerate all facts for a JIP snapshot? Is a `GEC_Fact` listener
   possible without a per-name filter?
8. ~~Where does `LogChannel` write?~~ Answered: `scriptslog.txt`, see runtime-and-platforms.md. Debug console: still U.
9. Does `ExitGame()` exit cleanly (flushing our ASI) compared with `RequestExit()`?
10. Does `LoadGameInit`/`LoadLastGameInit` work when called from `CR4IngameMenu.OnConfigUI` on the main menu
    (automation)?
11. Can `Pause("menus")` be suppressed without breaking menu input, given that UI code expects a paused world?
12. Is `SetRawPlacement` safe on a CNewNPC every frame (physics/IK artefacts), compared with `ActionMoveTo` plus
    `CMovementAdjustor` correction?
13. Do `ShowOneliner`/`OnCreateOneliner` stay visible permanently (no auto-timeout) and render at long range?
    What is the distance limit in `IsTargetCloseEnough`?
14. Is `SetGameTime(t, false)` safe to call often on clients (quest time conditions, NPC schedules)?
15. Does `EnableDynamicMappin` work for a dynamically spawned tagged entity (remote players on the minimap)?

---

## Recommended hooks for the first vertical slice (see each other's position)

Goal: two clients, each sees the other's Geralt walking around. No combat, no NPC sync.

| Step | Hook / API | Where it lives | Notes |
|---|---|---|---|
| 1. Session init | `@wrapMethod(CR4Game) OnGameStarted(restored)` → `wrappedMethod(restored)`, then `W3C_SessionStart()` | `r4Game.ws:784` | Fallback if event wrapping fails: wrap `CR4Player.OnSpawned`. |
| 2. Ready flag | `@wrapMethod(CR4Game) OnAfterLoadingScreenGameStart()` | `r4Game.ws:846` | Start sending only after this. |
| 3. Tick | `@wrapMethod(CPlayer) PlayerTick(dt, id)`: call wrapped, then `coopTick(theTimer.timeDeltaUnscaled)` | `player.ws:541` (registered at :234) | Fallback: `@wrapMethod(CR4Game) OnTick()` (`r4Game.ws:754`), or `@addMethod(CR4Player) timer function CoopTick` + `AddTimer('CoopTick', 0.05, true)` in a wrapped `CR4Player.OnSpawned`. |
| 4. Send (10–20 Hz) | `pos = thePlayer.GetWorldPosition()`, `yaw = thePlayer.GetHeading()`, `spd = thePlayer.GetMovingAgentComponent().GetRelativeMoveSpeed()`, `st = thePlayer.GetCurrentStateName()` → `W3C_SendPose(pos.X, pos.Y, pos.Z, yaw, spd, st)` | `node.ws:24/39`, `movingAgentComponent.ws:84`, `object.ws:30` | Floats and a name only, all bridge-safe. Add the area: `theGame.GetCommonMapManager().GetCurrentArea()` (`commonMapManager.ws:148`). |
| 5. Receive | Each tick: `W3C_PollPeer(i) : int` plus `W3C_PeerX(i)/Y/Z/Yaw/Speed : float` | native bridge | Pull model; no callbacks into script needed. |
| 6. Spawn proxy | `tpl = (CEntityTemplate)LoadResource("characters\npc_entities\main_npc\geralt_npc.w2ent", true)`; `CreateEntity(tpl, pos, EulerAngles(0,yaw,0), true, false, false, PM_DontPersist, tags=['coop_peer_N'])` | `resource.ws:6`, `engine/game.ws:129` | Fallback template: a preset NPC from `gameplay\templates\characters\presets\...`. |
| 7. Neutralise proxy | `SetImmortalityMode(AIM_Invulnerable, AIC_Default, true)`; `SetTemporaryAttitudeGroup('friendly_to_player', AGP_Default)`; `isAttackableByPlayer = false`; `EnableCharacterCollisions(false)`; `GetComponent('talk').SetEnabled(false)`; optionally `ForceAIBehavior(new CAIIdleTree, BTAP_AboveEmergency2)` | `actor.ws:416/557/9/1030`, `npc.ws:446`, `actor.ws:1039` | Verify each in-game. |
| 8. Drive proxy | Error > 5 m → `TeleportWithRotation`; else `ActionMoveToWithHeadingAsync(target, yaw, moveTypeFromSpeed, absSpeed, 0.3)`, re-targeting with `ActionMoveToChangeTargetAsync` | `entity.ws:47`, `actor.ws:783/785` | Map relative speed to `EMoveType` (walk/run/sprint). |
| 9. Nameplate | `module = (CR4HudModuleOneliners)((CR4ScriptedHud)theGame.GetHud()).GetHudModule("OnelinersModule"); module.OnCreateOneliner(proxy, "P2", 9000+N)` | `hudModuleOneliners.ws:86` | Text built in script from an int peer id. |
| 10. Feedback | `((CR4ScriptedHud)theGame.GetHud()).HudConsoleMsg("Peer N joined")`, `LogChannel('W3Coop', ...)` | `hud.ws:1511`, `misc.ws:9` | |
| 11. Teardown | `@wrapMethod(CR4Game) OnBeforeWorldChange(world)` and `OnGameEnded()` → `proxy.Destroy()` | `r4Game.ws:832/1200`, `entity.ws:34` | Respawn after `OnAfterLoadingScreenGameStart`. |
| 12. Test cmds | `exec function coop_spawnpeer()`, `exec function coop_status()` | own file | Manual testing without a second client. |

Out of scope for slice 1 but worth wiring early: block client saves (`CreateNoSaveLock`, `commonGame.ws:197`)
and stop menu pause (§1.2) so a peer opening the inventory doesn't freeze its own updates.
