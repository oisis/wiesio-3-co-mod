// Monster puppets (M4 first slice, T92): the world authority's monsters on a client. The authority sends each pack it
// owns as MOBS (shared/protocol.h): the encounter's hash, the only key both games share (docs/re/witcherscript-api.md
// section 1.9), and its monsters under ids it assigns. A client switches off its own encounter of that hash and shows the
// authority's monsters instead, AI stopped and driven to the sent positions. State only: no hits yet.

import function W3C_MobSeq(peer : int, slot : int) : int;
import function W3C_MobInt(slot : int, i : int, field : int) : int;
import function W3C_MobF(slot : int, i : int, field : int) : float;
// Host side (T95): the records of a slot first, then W3C_SetMobs publishes them as one pack (client/net.h).
import function W3C_SetMob(slot : int, i : int, id : int, template : int, hp : int, x : float, y : float, z : float,
	yaw : float, speed : float);
import function W3C_SetMobs(slot : int, encounter : int, count : int);

function W3CMobSlots() : int
{
	return 4;  // W3C_MOB_SLOTS, shared/protocol.h
}

function W3CMobMax() : int
{
	return 8;  // W3C_MOB_MAX
}

// No MOBS of a pack for this long: the client takes its encounter back (the authority left it, or went silent).
function W3CMobReleaseTime() : float
{
	return 5.0;
}

// Locomotion C does not turn a quadruped with no rider or AI: the drive turns it (as the puppet's horse, T74), deg/s.
function W3CMobTurnRate() : float
{
	return 180.0;
}

function W3CMobVelWindow() : float
{
	return 0.25;
}

// Puppets only this close to the player; a position further away (or off the map) spawns nothing.
function W3CMobRange() : float
{
	return 120.0;
}

// Our monsters this close are checked for a claimed encounter; a switched-off encounter further away is switched on again.
function W3CMobScanRange() : float
{
	return 150.0;
}

function W3CMobTag() : name
{
	return 'w3c_mob';
}

// Template codes of the protocol: append only, never renumber (both games must read a code the same way).
// The code the host sends for one of its monsters, 0 for a kind no client can show yet. The alpha (wolf_lvl1__alpha)
// goes as a plain wolf: its own template is an open item (docs/re section 1.9), a missing wolf would be worse.
function W3CMobCode(npc : CNewNPC) : int
{
	if (StrFindFirst(npc.GetReadableName(), "wolf_lvl1") >= 0)
		return 1;
	return 0;
}

function W3CMobTemplate(code : int) : string
{
	if (code == 1)
		return "characters\npc_entities\monsters\wolf_lvl1.w2ent";
	return "";
}

@addField(CR4Player)
var w3cMobAuth : int;  // the peer the packs came from

@addField(CR4Player)
var w3cMobSeq : array<int>;  // per slot: the last MOBS read

@addField(CR4Player)
var w3cMobHeard : array<float>;  // per slot: when it last changed

@addField(CR4Player)
var w3cMobEnc : array<int>;  // per slot: the encounter hash claimed, 0 none

@addField(CR4Player)
var w3cMobOff : array<CEncounter>;  // per slot: our encounter of that hash, switched off

@addField(CR4Player)
var w3cMobOffAt : array<Vector>;  // per slot: where its monster was when it was switched off

@addField(CR4Player)
var w3cMobs : array<CNewNPC>;  // slot * W3CMobMax() + record

@addField(CR4Player)
var w3cMobId : array<int>;

@addField(CR4Player)
var w3cMobKilled : array<bool>;  // IsAlive stays true for a while after Kill: kill once

@addField(CR4Player)
var w3cMobTarget : array<Vector>;  // the last sent position

@addField(CR4Player)
var w3cMobVel : array<Vector>;  // over at least W3CMobVelWindow() of sent positions

@addField(CR4Player)
var w3cMobRef : array<Vector>;  // where the velocity window started

@addField(CR4Player)
var w3cMobRefTime : array<float>;

@addField(CR4Player)
var w3cMobRel : array<float>;  // the relative speed last set (read by the mob scenarios)

@addField(CR4Player)
var w3cMobDir : array<float>;  // the move direction last set (read by the mob scenarios)

@addField(CR4Player)
var w3cMobTime : array<float>;  // when the target came

@addField(CR4Player)
var w3cMobScan : float;

// Host side (T95): per slot the encounter it sends (0 free) and its monsters (slot * 8 + i) under the ids we gave them.
// A pack keeps its slot while any of its monsters stays listed, so a client never sees it move to another.
@addField(CR4Player)
var w3cMobHostEnc : array<int>;

@addField(CR4Player)
var w3cMobHostCount : array<int>;

@addField(CR4Player)
var w3cMobHostNpc : array<CNewNPC>;

@addField(CR4Player)
var w3cMobHostId : array<int>;

@addField(CR4Player)
var w3cMobHostCode : array<int>;

@addField(CR4Player)
var w3cMobHostNext : int;  // the last id given

@addField(CR4Player)
var w3cMobHostScan : float;

@addField(CR4Player)
var w3cMobDriveAt : float;  // the previous drive pass

@addField(CR4Player)
var w3cMobTeleports : int;  // read by the mob scenarios

// Called every frame from W3CNetTick with our area code.
@addMethod(CR4Player)
function W3CMobTick(area : int) : void
{
	var auth : int;
	var slot : int;
	var seq : int;
	var k : int;
	var now : float;
	var dt : float;
	var world : int;

	if (w3cMobSeq.Size() == 0)
	{
		w3cMobSeq.Resize(W3CMobSlots());
		w3cMobHeard.Resize(W3CMobSlots());
		w3cMobEnc.Resize(W3CMobSlots());
		w3cMobOff.Resize(W3CMobSlots());
		w3cMobOffAt.Resize(W3CMobSlots());
		w3cMobs.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobId.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobKilled.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobTarget.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobVel.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobTime.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobRef.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobRefTime.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobRel.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobDir.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobHostEnc.Resize(W3CMobSlots());
		w3cMobHostCount.Resize(W3CMobSlots());
		w3cMobHostNpc.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobHostId.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobHostCode.Resize(W3CMobSlots() * W3CMobMax());
		W3CMobDestroyOrphans();
	}
	now = theGame.GetEngineTimeAsSeconds();
	world = W3CWorldAuthority();  // only the authority's packs count (any member can send MOBS)
	auth = world;
	if (auth != 0 && (area == 0 || (int)W3C_Peer(auth, 5) != area))
		auth = 0;  // its coordinates are of another world
	if (auth != w3cMobAuth)
	{
		for (slot = 0; slot < W3CMobSlots(); slot += 1)
		{
			W3CMobRelease(slot);
			w3cMobSeq[slot] = 0;  // another sender's counters
		}
		w3cMobAuth = auth;
	}
	for (slot = 0; slot < W3CMobSlots(); slot += 1)
	{
		if (auth != 0)
		{
			seq = W3C_MobSeq(auth, slot);
			// a peer keeps its last MOBS of a slot it no longer sends: only a new one counts
			if (seq != 0 && seq != w3cMobSeq[slot])
			{
				w3cMobSeq[slot] = seq;
				w3cMobHeard[slot] = now;
				W3CMobUpdate(slot, now);
			}
		}
		if (w3cMobEnc[slot] != 0 && now - w3cMobHeard[slot] > W3CMobReleaseTime())
			W3CMobRelease(slot);
		// On again while still claimed: no puppet shows the pack any more (out of range), or the player is far from it
		// (before it streams out: then its handle is gone and its saved flag stays off). The scan switches it off again
		// when puppets show the pack near the player.
		else if (w3cMobOff[slot] && (!W3CMobSlotUp(slot)
			|| VecDistance(w3cMobOffAt[slot], GetWorldPosition()) > W3CMobScanRange() + 20.0))
		{
			w3cMobOff[slot].enabled = false;  // as it was before any save set it: EnableEncounter sees a change
			w3cMobOff[slot].EnableEncounter(true);
			w3cMobOff[slot] = NULL;
			LogChannel('W3C', "W3C mob on " + IntToString(w3cMobEnc[slot]));
		}
	}
	if (w3cMobSaveAt > 0.0 && now - w3cMobSaveAt > W3CMobSaveMax())
	{
		if (W3CMobAnyOff())
			LogChannel('W3C', "W3C mob save never completed: off again");
		W3CMobSaving(false);
	}
	if (now - w3cMobScan >= 1.0)
	{
		w3cMobScan = now;
		W3CMobSwitchOff();
	}
	// we are the authority (not merely one where it is not) and in the session; a member that only listens (the recorder)
	// sends no STATE, so there is no peer check
	W3CMobHost(world == 0 && area != 0 && W3C_PlayerId() != 0, now);
	dt = 0.0;
	if (w3cMobDriveAt > 0.0)
		dt = ClampF(now - w3cMobDriveAt, 0.0, 0.2);
	w3cMobDriveAt = now;
	for (k = 0; k < w3cMobs.Size(); k += 1)
		if (w3cMobs[k] && !w3cMobKilled[k])
			W3CMobDrive(k, now, dt);
}

// The slot's snapshot (W3C_MobSeq) onto its puppets.
@addMethod(CR4Player)
function W3CMobUpdate(slot : int, now : float) : void
{
	var enc : int;
	var count : int;
	var i : int;
	var k : int;
	var id : int;
	var p : Vector;
	var dt : float;

	enc = W3C_MobInt(slot, 0, 0);
	count = W3C_MobInt(slot, 0, 1);
	if (enc != w3cMobEnc[slot])
	{
		W3CMobRelease(slot);
		w3cMobEnc[slot] = enc;
		LogChannel('W3C', "W3C mob claim " + IntToString(enc));
	}
	for (i = 0; i < W3CMobMax(); i += 1)
	{
		k = slot * W3CMobMax() + i;
		if (i >= count)
		{
			W3CMobDrop(k);
			continue;
		}
		id = W3C_MobInt(slot, i, 2);
		p = Vector(W3C_MobF(slot, i, 0), W3C_MobF(slot, i, 1), W3C_MobF(slot, i, 2), 1.0);
		if (w3cMobId[k] != id)
			W3CMobFind(slot, k, id);  // the host closed up its list: the puppet of this id moves to this record
		if (w3cMobs[k] && (w3cMobId[k] != id || VecDistance(p, GetWorldPosition()) > W3CMobRange() + 10.0))
			W3CMobDrop(k);
		if (!w3cMobs[k])
		{
			if (VecDistance(p, GetWorldPosition()) > W3CMobRange())
				continue;
			W3CMobSpawn(k, W3C_MobInt(slot, i, 3), p, W3C_MobF(slot, i, 3));
			if (!w3cMobs[k])
				continue;
			w3cMobId[k] = id;
			w3cMobVel[k] = Vector(0, 0, 0, 0);
			w3cMobRef[k] = p;
			w3cMobRefTime[k] = now;
		}
		else
		{
			// the sender's positions step (a 50 ms packet can carry a 100 ms step): two in a row give a noisy velocity
			dt = now - w3cMobRefTime[k];
			if (VecDistance2D(p, w3cMobTarget[k]) > 8.0)  // the monster jumped (teleport): no velocity across it
			{
				w3cMobVel[k] = Vector(0, 0, 0, 0);
				w3cMobRef[k] = p;
				w3cMobRefTime[k] = now;
			}
			else if (dt >= W3CMobVelWindow())
			{
				w3cMobVel[k] = (p - w3cMobRef[k]) * (1.0 / dt);
				w3cMobRef[k] = p;
				w3cMobRefTime[k] = now;
			}
		}
		w3cMobTarget[k] = p;
		w3cMobTime[k] = now;
		if (W3C_MobInt(slot, i, 4) == 0 && !w3cMobKilled[k])
		{
			w3cMobKilled[k] = true;
			w3cMobs[k].Kill('w3c', true);  // the corpse stays until the pack is released
			LogChannel('W3C', "W3C mob dead " + IntToString(id));
		}
	}
}

@addMethod(CR4Player)
function W3CMobSpawn(k : int, code : int, p : Vector, yaw : float) : void
{
	var path : string;
	var template : CEntityTemplate;
	var tags : array<name>;
	var npc : CNewNPC;
	var tree : CAIDoNothingAction;

	path = W3CMobTemplate(code);
	if (path == "")
		return;
	template = (CEntityTemplate)LoadResource(path, true);
	if (!template)
		return;
	tags.PushBack(W3CMobTag());
	npc = (CNewNPC)theGame.CreateEntity(template, p, EulerAngles(0, yaw, 0), true, false, false, PM_DontPersist, tags);
	if (!npc)
		return;
	npc.SetImmortalityMode(AIM_Invulnerable, AIC_Default, true);
	npc.SetAttackableByPlayerPersistent(false);
	npc.SetTemporaryAttitudeGroup('friendly_to_player', AGP_Default);
	npc.GetInventory().EnableLoot(false);  // loot is the authority's (shared loot: open, M5)
	tree = new CAIDoNothingAction in npc;  // AI stopped (section 1.9, T85)
	tree.OnCreated();
	npc.ForceAIBehavior(tree, BTAP_AboveCombat);
	npc.GetMovingAgentComponent().SetMoveType(MT_Run);
	w3cMobs[k] = npc;
	w3cMobKilled[k] = false;  // a corpse the engine removed comes back alive: a dead record kills it again
	LogChannel('W3C', "W3C mob up " + IntToString(k));
}

// Steer at where the authority's monster is now (its last position moved on by its velocity), a little ahead.
@addMethod(CR4Player)
function W3CMobDrive(k : int, now : float, dt : float) : void
{
	var npc : CNewNPC;
	var mac : CMovingAgentComponent;
	var pos : Vector;
	var cur : Vector;
	var delta : Vector;
	var speed : float;

	npc = w3cMobs[k];
	mac = npc.GetMovingAgentComponent();
	pos = npc.GetWorldPosition();
	cur = w3cMobTarget[k];
	speed = 0.0;
	if (now - w3cMobTime[k] < 1.0)  // a silent pack stops where it was last
	{
		cur = cur + w3cMobVel[k] * (now - w3cMobTime[k]);
		speed = VecLength2D(w3cMobVel[k]);
	}
	if (VecDistance2D(pos, cur) > 8.0 || AbsF(cur.Z - pos.Z) > 10.0)
	{
		mac.SetGameplayRelativeMoveSpeed(0.0);
		if (speed > 0.0)  // facing the way the monster moves: the turn after it is slow
			npc.TeleportWithRotation(cur, EulerAngles(0, VecHeading(w3cMobVel[k]), 0));
		else
			npc.Teleport(cur);
		w3cMobTeleports += 1;
		return;
	}
	delta = cur - pos;
	if (speed > 0.0)
		delta = delta + w3cMobVel[k] * 0.3;
	if (VecLength2D(delta) < 0.3 && speed < 0.2)
	{
		mac.SetGameplayRelativeMoveSpeed(0.0);
		w3cMobRel[k] = 0.0;
		return;
	}
	w3cMobDir[k] = VecHeading(delta);
	if (VecLength2D(delta) < 0.3)  // on the aim point while the monster moves: VecHeading of ~0 is north
		w3cMobDir[k] = VecHeading(w3cMobVel[k]);
	mac.SetGameplayMoveDirection(w3cMobDir[k]);
	mac.AddCustomDelta(Vector(0, 0, 0, 0), EulerAngles(0, ClampF(AngleDistance(w3cMobDir[k], npc.GetHeading()),
		-W3CMobTurnRate() * dt, W3CMobTurnRate() * dt), 0));
	// move-type units (walk 1, run 2.5, sprint 4; section T28 rows), the sprint's move type above the run's top (3)
	w3cMobRel[k] = W3CPuppetRelativeSpeed(speed + VecLength2D(delta));
	if (w3cMobRel[k] > 3.0)
		mac.SetMoveType(MT_Sprint);
	else
		mac.SetMoveType(MT_Run);
	mac.SetGameplayRelativeMoveSpeed(w3cMobRel[k]);
}

// Switches off our encounter of every claimed pack once one of its monsters is near (its CEncounter is found through
// them). Its monsters go within ~10 s (section 1.9).
@addMethod(CR4Player)
function W3CMobSwitchOff() : void
{
	var ents : array<CGameplayEntity>;
	var npc : CNewNPC;
	var enc : CEncounter;
	var hash : int;
	var j : int;
	var slot : int;
	var claimed : bool;

	for (slot = 0; slot < W3CMobSlots(); slot += 1)
		if (w3cMobEnc[slot] != 0 && !w3cMobOff[slot] && W3CMobSlotUp(slot))
			claimed = true;
	if (!claimed)
		return;
	FindGameplayEntitiesInRange(ents, this, W3CMobScanRange(), 1000, '', FLAG_ExcludePlayer);
	for (j = 0; j < ents.Size(); j += 1)
	{
		npc = (CNewNPC)ents[j];
		if (!npc || npc.HasTag(W3CMobTag()))
			continue;
		enc = npc.GetParentEncounter();
		if (!enc)
			continue;
		hash = enc.GetGuidHash();
		for (slot = 0; slot < W3CMobSlots(); slot += 1)
		{
			// only while its puppets show the pack: an unknown template or a pack out of range keeps ours
			// and not while a save runs: switched off now, the pack would be off in that save
			if (w3cMobEnc[slot] != hash || w3cMobOff[slot] || !W3CMobSlotUp(slot) || W3CMobHeld(hash)
				|| w3cMobSaveAt > 0.0)
				continue;
			enc.EnableEncounter(false);  // a saved var (encounter.ws:8): on again for a save, W3CMobSaving
			enc.ForceDespawnDetached();
			w3cMobOff[slot] = enc;
			w3cMobOffAt[slot] = npc.GetWorldPosition();
			LogChannel('W3C', "W3C mob off " + IntToString(hash));
			break;  // one slot holds it: two would switch it on while the other still shows the pack
		}
	}
}

// A claimed encounter is switched off through its saved flag (encounter.ws:8), so a save made during the claim would
// keep the pack off for good, also offline or without the mod (T99). The flag is on while the game writes the save.
// Every save type (auto, quick, manual, checkpoint) goes through these two events (r4Game.ws:902, 908).
@wrapMethod(CR4Game)
function OnSaveStarted(type : ESaveGameType)
{
	if (thePlayer)
		thePlayer.W3CMobSaving(true);
	wrappedMethod(type);
}

@wrapMethod(CR4Game)
function OnSaveCompleted(type : ESaveGameType, succeeded : bool)
{
	wrappedMethod(type, succeeded);
	if (thePlayer)
		thePlayer.W3CMobSaving(false);
}

// The flag alone, not EnableEncounter: switching on would spawn the pack for the moment of the save.
@addMethod(CR4Player)
function W3CMobSaving(saving : bool) : void
{
	var slot : int;

	w3cMobSaveAt = 0.0;
	if (saving)  // also with nothing off yet: no takeover may switch a pack off during the save
		w3cMobSaveAt = theGame.GetEngineTimeAsSeconds();
	for (slot = 0; slot < w3cMobOff.Size(); slot += 1)
		if (w3cMobOff[slot])
			w3cMobOff[slot].enabled = saving;
}

// Engine time of the last OnSaveStarted not completed yet (0: none). A save that never completes (seen under a
// no-save lock, T101) must not leave it on: the tick switches it off again after W3CMobSaveMax.
@addField(CR4Player)
var w3cMobSaveAt : float;

function W3CMobSaveMax() : float
{
	return 20.0;  // a PC save takes seconds; long enough not to cut one short, short enough to bound a lost one
}

@addMethod(CR4Player)
function W3CMobAnyOff() : bool
{
	var slot : int;

	for (slot = 0; slot < w3cMobOff.Size(); slot += 1)
		if (w3cMobOff[slot])
			return true;
	return false;
}

// Whether a slot already holds our encounter of this hash switched off.
@addMethod(CR4Player)
function W3CMobHeld(hash : int) : bool
{
	var slot : int;

	for (slot = 0; slot < W3CMobSlots(); slot += 1)
		if (w3cMobOff[slot] && w3cMobEnc[slot] == hash)
			return true;
	return false;
}

@addMethod(CR4Player)
function W3CMobSlotUp(slot : int) : bool
{
	var i : int;

	for (i = 0; i < W3CMobMax(); i += 1)
		if (w3cMobs[slot * W3CMobMax() + i])
			return true;
	return false;
}

// The slot's puppets and corpses go and our encounter comes back on (unless another slot now claims the same pack).
@addMethod(CR4Player)
function W3CMobRelease(slot : int) : void
{
	var i : int;
	var other : int;

	for (i = 0; i < W3CMobMax(); i += 1)
		W3CMobDrop(slot * W3CMobMax() + i);
	for (other = 0; other < W3CMobSlots() && w3cMobOff[slot]; other += 1)
	{
		if (other != slot && w3cMobEnc[other] == w3cMobEnc[slot] && !w3cMobOff[other])
		{
			w3cMobOff[other] = w3cMobOff[slot];
			w3cMobOffAt[other] = w3cMobOffAt[slot];
			w3cMobOff[slot] = NULL;
		}
	}
	if (w3cMobOff[slot])
	{
		w3cMobOff[slot].enabled = false;  // as it was before any save set it: EnableEncounter sees a change
		w3cMobOff[slot].EnableEncounter(true);
	}
	w3cMobOff[slot] = NULL;
	if (w3cMobEnc[slot] != 0)
		LogChannel('W3C', "W3C mob release " + IntToString(w3cMobEnc[slot]));
	w3cMobEnc[slot] = 0;
}

// Swaps the puppet of this id elsewhere in the slot into record k (and k's into its place), so a host that drops a
// monster from the middle of its list does not make the client respawn every later one.
@addMethod(CR4Player)
function W3CMobFind(slot : int, k : int, id : int) : void
{
	var j : int;
	var npc : CNewNPC;
	var n : int;
	var b : bool;
	var v : Vector;
	var f : float;

	for (j = slot * W3CMobMax(); j < (slot + 1) * W3CMobMax(); j += 1)
	{
		if (j == k || w3cMobId[j] != id || !w3cMobs[j])
			continue;
		npc = w3cMobs[j]; w3cMobs[j] = w3cMobs[k]; w3cMobs[k] = npc;
		n = w3cMobId[j]; w3cMobId[j] = w3cMobId[k]; w3cMobId[k] = n;
		b = w3cMobKilled[j]; w3cMobKilled[j] = w3cMobKilled[k]; w3cMobKilled[k] = b;
		v = w3cMobTarget[j]; w3cMobTarget[j] = w3cMobTarget[k]; w3cMobTarget[k] = v;
		v = w3cMobVel[j]; w3cMobVel[j] = w3cMobVel[k]; w3cMobVel[k] = v;
		v = w3cMobRef[j]; w3cMobRef[j] = w3cMobRef[k]; w3cMobRef[k] = v;
		f = w3cMobRefTime[j]; w3cMobRefTime[j] = w3cMobRefTime[k]; w3cMobRefTime[k] = f;
		f = w3cMobTime[j]; w3cMobTime[j] = w3cMobTime[k]; w3cMobTime[k] = f;
		f = w3cMobRel[j]; w3cMobRel[j] = w3cMobRel[k]; w3cMobRel[k] = f;
		f = w3cMobDir[j]; w3cMobDir[j] = w3cMobDir[k]; w3cMobDir[k] = f;
		return;
	}
}

@addMethod(CR4Player)
function W3CMobDrop(k : int) : void
{
	if (w3cMobs[k])
	{
		w3cMobs[k].Destroy();
		LogChannel('W3C', "W3C mob gone " + IntToString(k));
	}
	w3cMobs[k] = NULL;
	w3cMobId[k] = 0;
	w3cMobKilled[k] = false;
}

// A new player object starts with empty arrays: puppets an earlier one spawned would stay frozen in the world.
@addMethod(CR4Player)
function W3CMobDestroyOrphans() : void
{
	var entities : array<CEntity>;
	var i : int;

	theGame.GetEntitiesByTag(W3CMobTag(), entities);
	for (i = 0; i < entities.Size(); i += 1)
		entities[i].Destroy();
}

// Host side (T95): while we are the world authority, our monsters near us go out as MOBS, one pack per encounter (its
// hash is the key both games share). Membership is scanned every second; positions are set every frame and the plugin
// sends one slot every 50 ms (a slot not set for 500 ms stops going out).
@addMethod(CR4Player)
function W3CMobHost(hosting : bool, now : float) : void
{
	var slot : int;
	var i : int;
	var k : int;
	var npc : CNewNPC;
	var hp : int;
	var p : Vector;
	var whole : bool;

	if (!hosting)
	{
		for (slot = 0; slot < W3CMobSlots(); slot += 1)
			W3CMobHostFree(slot);
		return;
	}
	if (now - w3cMobHostScan >= 1.0)
	{
		w3cMobHostScan = now;
		W3CMobHostScan();
	}
	for (slot = 0; slot < W3CMobSlots(); slot += 1)
	{
		if (w3cMobHostCount[slot] == 0)
			continue;
		whole = true;
		for (i = 0; i < w3cMobHostCount[slot] && whole; i += 1)
		{
			k = slot * W3CMobMax() + i;
			npc = w3cMobHostNpc[k];
			if (!npc)  // destroyed since the scan: no pack this frame, the next scan drops it
			{
				whole = false;
				continue;
			}
			hp = 0;
			if (npc.IsAlive())
				hp = Clamp((int)(npc.GetHealthPercents() * 255.0 + 0.5), 1, 255);  // 0 means dead
			p = npc.GetWorldPosition();
			W3C_SetMob(slot, i, w3cMobHostId[k], w3cMobHostCode[k], hp, p.X, p.Y, p.Z, npc.GetHeading(),
				VecLength2D(npc.GetMovingAgentComponent().GetVelocity()));
		}
		if (whole)
			W3C_SetMobs(slot, w3cMobHostEnc[slot], w3cMobHostCount[slot]);
	}
}

// A slot we no longer send: closed in the plugin at once (else its last pack goes out for another 500 ms).
@addMethod(CR4Player)
function W3CMobHostFree(slot : int) : void
{
	if (w3cMobHostEnc[slot] == 0)
		return;
	LogChannel('W3C', "W3C mob host off " + IntToString(w3cMobHostEnc[slot]));
	W3C_SetMobs(slot, 0, 0);
	w3cMobHostEnc[slot] = 0;
	w3cMobHostCount[slot] = 0;
}

// The packs round us: monsters gone or far are dropped (the rest close up), new ones of a listed encounter are added,
// a new encounter takes a free slot. A corpse stays listed (hp 0) until the engine removes it.
@addMethod(CR4Player)
function W3CMobHostScan() : void
{
	var ents : array<CGameplayEntity>;
	var npc : CNewNPC;
	var other : CNewNPC;
	var enc : CEncounter;
	var code : int;
	var hash : int;
	var j : int;
	var slot : int;
	var i : int;
	var n : int;
	var k : int;
	var found : bool;
	var whole : array<int>;  // encounters we cannot send whole

	for (slot = 0; slot < W3CMobSlots(); slot += 1)
	{
		n = 0;
		for (i = 0; i < w3cMobHostCount[slot]; i += 1)
		{
			k = slot * W3CMobMax() + i;
			if (!w3cMobHostNpc[k] || VecDistance(w3cMobHostNpc[k].GetWorldPosition(), GetWorldPosition()) > W3CMobScanRange() + 20.0)
				continue;
			w3cMobHostNpc[slot * W3CMobMax() + n] = w3cMobHostNpc[k];
			w3cMobHostId[slot * W3CMobMax() + n] = w3cMobHostId[k];
			w3cMobHostCode[slot * W3CMobMax() + n] = w3cMobHostCode[k];
			n += 1;
		}
		w3cMobHostCount[slot] = n;
		if (n == 0)
			W3CMobHostFree(slot);
	}
	FindGameplayEntitiesInRange(ents, this, W3CMobScanRange(), 1000, '', FLAG_ExcludePlayer);
	for (j = 0; j < ents.Size(); j += 1)  // a pack with a monster no client can show is not sent at all: a client
	{                                     // switches off the whole encounter and would lose that one
		npc = (CNewNPC)ents[j];
		if (!npc || npc.HasTag(W3CMobTag()) || W3CMobCode(npc) != 0)
			continue;
		enc = npc.GetParentEncounter();
		if (enc && enc.GetGuidHash() != 0 && !whole.Contains(enc.GetGuidHash()))
			whole.PushBack(enc.GetGuidHash());  // here: the encounters we may not send
	}
	for (j = 0; j < ents.Size(); j += 1)
	{
		npc = (CNewNPC)ents[j];
		if (!npc || npc.HasTag(W3CMobTag()))
			continue;
		code = W3CMobCode(npc);
		enc = npc.GetParentEncounter();
		if (code == 0 || !enc)
			continue;
		hash = enc.GetGuidHash();
		if (hash == 0 || whole.Contains(hash))
			continue;
		slot = W3CMobHostSlot(hash);
		if (slot < 0)
			continue;  // a fifth pack stays ours only
		found = false;
		for (i = 0; i < w3cMobHostCount[slot] && !found; i += 1)
		{
			other = w3cMobHostNpc[slot * W3CMobMax() + i];  // an array element is compared through a variable (section 1.7)
			found = other == npc;
		}
		if (found)
			continue;
		if (w3cMobHostCount[slot] >= W3CMobMax())  // a ninth monster: the pack no longer fits, it is not sent
		{
			whole.PushBack(hash);
			continue;
		}
		k = slot * W3CMobMax() + w3cMobHostCount[slot];
		w3cMobHostNext = w3cMobHostNext % 65535 + 1;
		w3cMobHostNpc[k] = npc;
		w3cMobHostId[k] = w3cMobHostNext;
		w3cMobHostCode[k] = code;
		w3cMobHostCount[slot] += 1;
	}
	for (slot = 0; slot < W3CMobSlots(); slot += 1)
		if (w3cMobHostEnc[slot] != 0 && whole.Contains(w3cMobHostEnc[slot]))
			W3CMobHostFree(slot);
}

// The slot that sends the encounter of this hash, taking a free one for a new pack; -1 when all four are taken.
@addMethod(CR4Player)
function W3CMobHostSlot(hash : int) : int
{
	var slot : int;

	for (slot = 0; slot < W3CMobSlots(); slot += 1)
		if (w3cMobHostEnc[slot] == hash)
			return slot;
	for (slot = 0; slot < W3CMobSlots(); slot += 1)
	{
		if (w3cMobHostEnc[slot] == 0)
		{
			w3cMobHostEnc[slot] = hash;
			LogChannel('W3C', "W3C mob host " + IntToString(hash) + " slot " + IntToString(slot));
			return slot;
		}
	}
	return -1;
}
