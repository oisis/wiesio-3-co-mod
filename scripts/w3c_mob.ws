// Monster puppets (M4 first slice, T92): the world authority's monsters on a client. The authority sends each pack it
// owns as MOBS (shared/protocol.h): the encounter's hash, the only key both games share (docs/re/witcherscript-api.md
// section 1.9), and its monsters under ids it assigns. A client switches off its own encounter of that hash and shows the
// authority's monsters instead, AI stopped and driven to the sent positions. State only: no hits yet.

import function W3C_MobSeq(peer : int, slot : int) : int;
import function W3C_MobInt(slot : int, i : int, field : int) : int;
import function W3C_MobF(slot : int, i : int, field : int) : float;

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
		W3CMobDestroyOrphans();
	}
	now = theGame.GetEngineTimeAsSeconds();
	auth = W3CWorldAuthority();  // only the authority's packs count (any member can send MOBS)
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
			w3cMobOff[slot].EnableEncounter(true);
			w3cMobOff[slot] = NULL;
			LogChannel('W3C', "W3C mob on " + IntToString(w3cMobEnc[slot]));
		}
	}
	if (now - w3cMobScan >= 1.0)
	{
		w3cMobScan = now;
		W3CMobSwitchOff();
	}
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
			if (w3cMobEnc[slot] != hash || w3cMobOff[slot] || !W3CMobSlotUp(slot) || W3CMobHeld(hash))
				continue;
			// a saved var (encounter.ws:8): a save made now keeps it off, open item (docs/re section 1.9)
			enc.EnableEncounter(false);
			enc.ForceDespawnDetached();
			w3cMobOff[slot] = enc;
			w3cMobOffAt[slot] = npc.GetWorldPosition();
			LogChannel('W3C', "W3C mob off " + IntToString(hash));
			break;  // one slot holds it: two would switch it on while the other still shows the pack
		}
	}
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
		w3cMobOff[slot].EnableEncounter(true);
	w3cMobOff[slot] = NULL;
	if (w3cMobEnc[slot] != 0)
		LogChannel('W3C', "W3C mob release " + IntToString(w3cMobEnc[slot]));
	w3cMobEnc[slot] = 0;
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
