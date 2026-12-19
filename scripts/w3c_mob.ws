// Monster puppets (M4 first slice, T92): the world authority's monsters on a client. The authority sends each pack it
// owns as MOBS (shared/protocol.h): the encounter's hash, the only key both games share (docs/re/witcherscript-api.md
// section 1.9), and its monsters under ids it assigns. A client switches off its own encounter of that hash and shows the
// authority's monsters instead, AI stopped and driven to the sent positions. State only: no hits yet.

import function W3C_MobSeq(peer : int, slot : int) : int;
import function W3C_MobInt(slot : int, i : int, field : int) : int;
import function W3C_MobF(slot : int, i : int, field : int) : float;
// Host side (T95): the records of a slot first, then W3C_SetMobs publishes them as one pack (client/net.h).
import function W3C_SetMob(slot : int, i : int, id : int, template : int, hp : int, x : float, y : float, z : float,
	yaw : float, speed : float, bits : int);
import function W3C_SetMobs(slot : int, encounter : int, count : int);

// Reliable events (client/net.h): kind 1 = HIT (mob id, encounter hash, damage), kind 2 = EFFECT (mob id, encounter hash,
// effect code, T110), kind 3 = NEST (the nest's encounter hash, 0, 0; T129). W3C_NextEvent captures the next one,
// W3C_EventField reads it right after: 0 sender id, 1..3 the arguments, 4 the key of the stream the
// event came on (for GOLD, read before the next W3C_NextEvent).
import function W3C_SendEvent(to : int, kind : int, a : int, b : int, c : int) : int;
// A REWARD event (kind 8) to `to`: the reward name packed as W3C_SetLook's (4 ASCII codes per int, low byte first).
import function W3C_SendReward(to : int, a : int, b : int, c : int, d : int, e : int, f : int, g : int, h : int, i : int, j : int) : int;
// As W3C_SendEvent, but queued only while the stream with `to` still has `key` (0 = refused).
import function W3C_SendEventOn(to : int, key : int, kind : int, a : int, b : int, c : int) : int;
// An ITEM event (kind 9, w3c_item.ws): key 0 = any stream (returns the key), else only on that stream; the name packed
// as W3C_SendReward's, all 0 for none.
import function W3C_SendItem(to : int, key : int, a : int, b : int, c : int, n0 : int, n1 : int, n2 : int, n3 : int, n4 : int,
	n5 : int, n6 : int, n7 : int, n8 : int, n9 : int) : int;
import function W3C_EventKey(id : int) : int;
import function W3C_PeerMember(id : int) : int;
import function W3C_NextEvent() : int;
import function W3C_EventField(field : int) : int;
import function W3C_EventName() : name;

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

// A HIT from a player further from the monster than this is refused: melee reach ~3 m, the sender's puppet here trails it
// by up to ~5 m (docs/re section 1.9, T29 rows), plus crossbow and signs. Only a bound, not a hit test (PvE).
function W3CMobHitReach() : float
{
	return 30.0;
}

// The client's refusal log (the plugin queue is full or the peer unknown) at most this often.
function W3CMobHitLogGap() : float
{
	return 5.0;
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
	// T126: White Orchard's ghoul nests (docs/re, T125); the path's folder keeps an alghoul out
	if (StrFindFirst(npc.GetReadableName(), "monsters\ghoul_lvl1") >= 0)
		return 2;
	return 0;
}

function W3CMobTemplate(code : int) : string
{
	if (code == 1)
		return "characters\npc_entities\monsters\wolf_lvl1.w2ent";
	if (code == 2)
		return "characters\npc_entities\monsters\ghoul_lvl1.w2ent";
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

// M5 loot: each player rolls their own loot from a monster's death (docs/m5-design.md), once: the authority * 65536 + id
// of each puppet that dropped it here. A corpse the engine removed, or one we walked away from, is killed again without
// loot. Marked at the Kill, before the death task drops the remains (~2 s): a puppet gone in between drops none, ever.
// ponytail: never cleared; an authority's ids start at random (w3cMobHostNext), so a new one rarely meets old keys, and
// a member then misses loot, never gets it twice; a per-session key if that matters.
@addField(CR4Player)
var w3cMobLooted : array<int>;

@addField(CR4Player)
var w3cMobState : array<int>;  // the state bits last played on the puppet (T117)

@addField(CR4Player)
var w3cMobHitAt : array<float>;  // engine time of our last HIT on the puppet (0: none): its death is ours too (T111)

// A puppet we hit this recently dies as our kill (the game's own rule for a friendly helper is 30 m)
function W3CMobCreditTime() : float
{
	return 30.0;
}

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
var w3cMobHostNext : int;  // the last id given; the first is random: a new game or world does not give a member's
                            // loot keys (w3cMobLooted) the same ids again

// Monsters we stopped sending keep their id while they exist: one that comes back (a corpse we walked away from and
// back to) is not new, or a member would roll its loot again. The last 64.
@addField(CR4Player)
var w3cMobHostGoneNpc : array<CNewNPC>;

@addField(CR4Player)
var w3cMobHostGoneId : array<int>;

@addField(CR4Player)
var w3cMobHostScan : float;

@addField(CR4Player)
var w3cMobKilling : bool;  // our own Kill of a puppet is running: the ProcessAction wrap lets it through

@addField(CR4Player)
var w3cMobHitLogAt : float;  // the client's refusal log

@addField(CR4Player)
var w3cMobHostLogAt : float;  // the host's refused-HIT log

@addField(CR4Player)
var w3cMobHostLogWhy : array<string>;  // the reasons it has logged

@addField(CR4Player)
var w3cMobAppliedLogAt : float;  // the host's applied-HIT log

@addField(CR4Player)
var w3cMobHitApplied : int;  // read by the mob scenarios

@addField(CR4Player)
var w3cMobEffectApplied : int;  // T110, the host's

@addField(CR4Player)
var w3cMobEffectLogAt : float;  // the host's applied-EFFECT log

// T121: the EFFECTs the host applied in the last W3CMobEffectCooldown seconds: monster, code, engine time
@addField(CR4Player)
var w3cMobCoolNpc : array<CNewNPC>;

@addField(CR4Player)
var w3cMobCoolCode : array<int>;

@addField(CR4Player)
var w3cMobCoolAt : array<float>;

@addField(CR4Player)
var w3cMobEffectSent : int;  // read by mob_hit_client (T110)

@addField(CR4Player)
var w3cMobSendDropped : int;  // HITs and EFFECTs the plugin did not queue (window of 32 full, peer gone): lost

@addField(CR4Player)
var w3cMobHitRefused : int;

@addField(CR4Player)
var w3cMobHitSent : int;  // read by mob_hit_client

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
		w3cMobHitAt.Resize(W3CMobSlots() * W3CMobMax());
		w3cMobState.Resize(W3CMobSlots() * W3CMobMax());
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
			if (!w3cNestBlown.Contains(w3cMobEnc[slot]))  // a blown nest's encounter stays off (T129)
			{
				w3cMobOff[slot].enabled = false;  // as it was before any save set it: EnableEncounter sees a change
				w3cMobOff[slot].EnableEncounter(true);
				LogChannel('W3C', "W3C mob on " + IntToString(w3cMobEnc[slot]));
			}
			w3cMobOff[slot] = NULL;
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
	W3CMobEvents(world == 0 && area != 0 && W3C_PlayerId() != 0, area);  // hosting: as W3CMobHost below
	W3CMobHost(world == 0 && area != 0 && W3C_PlayerId() != 0, now);
	W3CMobChase(world == 0 && area != 0 && W3C_PlayerId() != 0, area, now);  // also to give the chasers back
	if (world == 0 && area != 0 && W3C_PlayerId() != 0)
		W3CMobHitMembers(area, now);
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
	var credited : bool;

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
		// another monster's record (its kill credit included) goes, even when the engine has already removed its puppet
		if (w3cMobId[k] != id || (w3cMobs[k] && VecDistance(p, GetWorldPosition()) > W3CMobRange() + 10.0))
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
		if (W3C_MobInt(slot, i, 4) == 0)
			W3CMobPlayState(k, id, 0);  // a corpse: what it had comes off, nothing new goes on
		else
			W3CMobPlayState(k, id, W3C_MobInt(slot, i, 5));
		if (W3C_MobInt(slot, i, 4) == 0 && !w3cMobKilled[k])
		{
			w3cMobKilled[k] = true;
			// the corpse stays until the pack is released. Our kill when we hit it lately: the game gives our XP for it
			// (npc.ws ShouldGiveExp); else the puppet itself is the killer, a monster, which gives none (T111). No
			// co-op experience before this game run's save backup is done (M11, client/backup.c)
			credited = w3cMobHitAt[k] > 0.0 && now - w3cMobHitAt[k] <= W3CMobCreditTime() && W3C_BackupDone() == 1;
			w3cMobHitAt[k] = 0.0;  // used up: a corpse the engine removed comes back and is killed again, without XP
			if (!w3cMobLooted.Contains(w3cMobAuth * 65536 + id))
			{
				w3cMobLooted.PushBack(w3cMobAuth * 65536 + id);
				w3cMobs[k].GetInventory().EnableLoot(true);  // rolled by the death task (btTaskDeath.ws:572)
			}
			w3cMobKilling = true;
			if (credited)
				w3cMobs[k].Kill('w3c', true, this);
			else
				w3cMobs[k].Kill('w3c', true, w3cMobs[k]);
			w3cMobKilling = false;
			if (credited)
				LogChannel('W3C', "W3C mob dead " + IntToString(id) + " credited");
			else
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
	var weapons : array<SItemUniqueId>;
	var i : int;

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
	// a monster to the player: our swings must land (T105), they reach the ProcessAction wrap and go to the authority;
	// its AI is stopped, so it never attacks back
	npc.SetAttackableByPlayerPersistent(true);
	npc.SetTemporaryAttitudeGroup('hostile_to_player', AGP_Default);
	npc.GetInventory().EnableLoot(false);  // switched on at its first death only (w3cMobLooted)
	// as the authority's monster in combat: its weapon in hand, whose stats the kill XP counts (T111; 0 XP without)
	weapons = npc.GetInventory().GetItemsByCategory('monster_weapon');
	for (i = 0; i < weapons.Size(); i += 1)
		npc.GetInventory().MountItem(weapons[i], true);
	tree = new CAIDoNothingAction in npc;  // AI stopped (section 1.9, T85)
	tree.OnCreated();
	npc.ForceAIBehavior(tree, BTAP_AboveCombat);
	npc.GetMovingAgentComponent().SetMoveType(MT_Run);
	w3cMobs[k] = npc;
	w3cMobKilled[k] = false;  // a corpse the engine removed comes back alive: a dead record kills it again
	w3cMobState[k] = 0;  // a new puppet has nothing on it: the record's bits are put on again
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
	{
		w3cMobSaveAt = theGame.GetEngineTimeAsSeconds();
		W3CMobChaseReleaseAll("save");
		W3CDownModeOff();  // immortalityFlags is saved: a save made in a session must die as vanilla's alone
	}
	for (slot = 0; slot < w3cMobOff.Size(); slot += 1)
		if (w3cMobOff[slot] && (!saving || !w3cNestBlown.Contains(w3cMobEnc[slot])))  // a blown nest's is saved off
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
	if (w3cMobOff[slot] && !w3cNestBlown.Contains(w3cMobEnc[slot]))  // a blown nest's encounter stays off (T129)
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
		f = w3cMobHitAt[j]; w3cMobHitAt[j] = w3cMobHitAt[k]; w3cMobHitAt[k] = f;
		n = w3cMobState[j]; w3cMobState[j] = w3cMobState[k]; w3cMobState[k] = n;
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
	w3cMobHitAt[k] = 0.0;
	w3cMobState[k] = 0;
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
	var bits : int;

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
			if (npc.IsAlive() && npc.GetHealth() > 0.0)  // IsAlive lags a death by a second or more
				hp = Clamp((int)(npc.GetHealthPercents() * 255.0 + 0.5), 1, 255);  // 0 means dead
			p = npc.GetWorldPosition();
			bits = 0;
			if (hp > 0)  // a corpse has nothing to show
				bits = W3CMobStateOf(npc);
			W3C_SetMob(slot, i, w3cMobHostId[k], w3cMobHostCode[k], hp, p.X, p.Y, p.Z, npc.GetHeading(),
				VecLength2D(npc.GetMovingAgentComponent().GetVelocity()), bits);
		}
		if (whole)
			W3C_SetMobs(slot, w3cMobHostEnc[slot], w3cMobHostCount[slot]);
	}
}

// T116: what the authority's monster has on it, as MOBS state bits (shared/protocol.h, W3C_MOB_*).
function W3CMobStateOf(npc : CNewNPC) : int
{
	var bits : int;

	if (npc.HasBuff(EET_Knockdown) || npc.HasBuff(EET_HeavyKnockdown) || npc.HasBuff(EET_KnockdownTypeApplicator))
		bits += 1;
	if (npc.HasBuff(EET_Burning))
		bits += 2;
	if (npc.HasBuff(EET_Bleeding))
		bits += 4;
	if (npc.HasBuff(EET_Poison))
		bits += 8;
	return bits;
}

// T117: the game's effect a state bit stands for; a puppet plays it.
function W3CMobStateEffect(bit : int) : EEffectType
{
	switch (bit)
	{
		case 1:
			return EET_Knockdown;
		case 2:
			return EET_Burning;
		case 4:
			return EET_Bleeding;
		case 8:
			return EET_Poison;
	}
	return EET_Undefined;
}

// A record's state: each bit set now is put on the puppet, each bit cleared is taken off it. A knockdown only when its bit
// comes on (put on again it would fall again); burning, bleeding and poison again whenever theirs is set and the puppet's
// own ran out (the default burning lasts ~3 s, the authority's can be renewed).
@addMethod(CR4Player)
function W3CMobPlayState(k : int, id : int, bits : int) : void
{
	var bit : int;
	var type : EEffectType;

	if (!w3cMobs[k] || w3cMobKilled[k])
		return;
	for (bit = 1; bit <= 8; bit *= 2)
	{
		type = W3CMobStateEffect(bit);
		if ((bits & bit) != 0 && ((w3cMobState[k] & bit) == 0 || (bit > 1 && !w3cMobs[k].HasBuff(type))))
			w3cMobs[k].AddEffectDefault(type, NULL, "w3c_state");
		else if ((bits & bit) == 0 && (w3cMobState[k] & bit) != 0)
			w3cMobs[k].RemoveAllBuffsOfType(type);
	}
	if (bits != w3cMobState[k])
		LogChannel('W3C', "W3C mob state " + IntToString(id) + " " + IntToString(bits));
	w3cMobState[k] = bits;
}

@addMethod(CR4Player)
function W3CMobHostForget(k : int) : void
{
	var i : int;

	if (!w3cMobHostNpc[k])
		return;
	for (i = w3cMobHostGoneNpc.Size() - 1; i >= 0; i -= 1)  // the engine's removed ones first
		if (!w3cMobHostGoneNpc[i])
		{
			w3cMobHostGoneNpc.Erase(i);
			w3cMobHostGoneId.Erase(i);
		}
	if (w3cMobHostGoneNpc.Size() >= 64)
	{
		w3cMobHostGoneNpc.Erase(0);
		w3cMobHostGoneId.Erase(0);
	}
	w3cMobHostGoneNpc.PushBack(w3cMobHostNpc[k]);
	w3cMobHostGoneId.PushBack(w3cMobHostId[k]);
}

// A slot we no longer send: closed in the plugin at once (else its last pack goes out for another 500 ms).
@addMethod(CR4Player)
function W3CMobHostFree(slot : int) : void
{
	var i : int;

	if (w3cMobHostEnc[slot] == 0)
		return;
	for (i = 0; i < w3cMobHostCount[slot]; i += 1)
		W3CMobHostForget(slot * W3CMobMax() + i);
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
			{
				W3CMobHostForget(k);
				continue;
			}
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
		w3cMobHostNpc[k] = npc;
		i = w3cMobHostGoneNpc.FindFirst(npc);
		if (i >= 0)
		{
			w3cMobHostId[k] = w3cMobHostGoneId[i];
			w3cMobHostGoneNpc.Erase(i);
			w3cMobHostGoneId.Erase(i);
		}
		else
		{
			if (w3cMobHostNext == 0)
				w3cMobHostNext = RandRange(60000);
			w3cMobHostNext = w3cMobHostNext % 65534 + 1;  // 1..65534: 0xffff is an id no monster has (fakeclient.c --hit)
			w3cMobHostId[k] = w3cMobHostNext;
		}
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

// T105: the authority's monsters are hurt by the authority only. A hit on a puppet never changes its health (every real
// hit goes through ProcessAction once, docs/re section 1.9): ours is simulated and goes to the authority as a HIT with
// what it deals, other actions are swallowed, and only our own Kill is applied. A hit that bypasses ProcessAction is stopped by the puppet's invulnerability (it deals 0 unless the
// action ignores it, as Kill does), so the puppet never dies on its own.
@wrapMethod(W3DamageManager)
function ProcessAction(act : W3DamageAction)
{
	var npc : CNewNPC;
	var src : CActor;
	var pass : bool;
	var ours : bool;
	var raw : float;
	var attacker : CNewNPC;
	var duelHit : bool;

	if (act)
	{
		npc = (CNewNPC)act.victim;
		src = (CActor)act.attacker;
	}
	// a field added to CR4Player cannot be read from another class: a method. A puppet's own action (its weapon is in
	// hand, T111) is swallowed too: the authority's monster deals its damage. Our Kill passes: an action on the puppet,
	// by us, a non-actor or itself, never one of a puppet on someone else.
	pass = !act || !thePlayer || ((!npc || !npc.HasTag(W3CMobTag())) && (!src || !src.HasTag(W3CMobTag())))
		|| (thePlayer.W3CMobIsKilling() && npc && npc.HasTag(W3CMobTag()) && (!src || !src.HasTag(W3CMobTag()) || act.attacker == act.victim))
		|| (thePlayer.W3CMobIsApplying() && act.victim == thePlayer);  // a MOBHIT (w3c_mobhit.ws): the authority's hit on us
	// a player puppet deals nothing of its own: its attack animations (T124) are display only, hits come as HIT (rule 6);
	// a damage-over-time tick of an effect a member's EFFECT put on our monster (the puppet its creator) passes. Nor does
	// a monster we chase at a member (its AI is stopped): its bite (T135) is display, the hit is the MOBHIT.
	if (pass && src && thePlayer && !act.IsDoTDamage() && ((thePlayer.W3CIsPlayerPuppet(src)
		&& !thePlayer.W3CMobIsPeerHitting()) || thePlayer.W3CMobIsChasing(src)))
		pass = false;
	// our own action on a player puppet (a duel swing that reached it): the hit is a DUEL event, not a vanilla one, which
	// would cost weapon durability and oil and put a sign's buffs on the puppet here. Not `ours` either (duelHit): no simulation, no HIT to send.
	duelHit = pass && npc && thePlayer && act.attacker == thePlayer && thePlayer.W3CIsPlayerPuppet((CActor)npc);
	if (duelHit)
		pass = false;
	// a damage-over-time tick (burning, bleeding from our hit's buffs) is swallowed: one HIT a frame would fill the
	// queue, and rounded per tick it is lost or doubled (effects on monsters: T110)
	ours = !pass && !duelHit && act.attacker == thePlayer && !act.IsDoTDamage();
	if (ours)
	{
		// T109: the vanilla processor works out what the hit deals (our power, the monster's resistances, crits) without
		// applying it; the puppet keeps its health (T112). Every other action on a puppet is swallowed.
		raw = act.GetDamageValueTotal();
		act.SetSimulateOnly(true);
		act.SetIgnoreImmortalityMode(true);  // else its invulnerability zeroes the result
	}
	// a monster that hits the authority itself: a pack attacks it, so a duel of it ends (the members' MOBHITs feed the same)
	if (src && thePlayer && act.victim == thePlayer && !act.IsDoTDamage() && !thePlayer.W3CIsPlayerPuppet(src))
	{
		attacker = (CNewNPC)src;
		if (attacker && W3CDuelHosting())
			theGame.W3CDuelPackHit(W3C_PlayerId());
	}
	// one wrappedMethod call only: a second one in the same body broke the compile (T112)
	if (pass || ours)
		wrappedMethod(act);
	if (ours)
		thePlayer.W3CMobHitSend(npc, act, raw);
}

@addMethod(CR4Player)
function W3CMobIsKilling() : bool
{
	return w3cMobKilling;
}

@addField(CR4Player)
var w3cMobPeerHitting : bool;  // we apply a member's HIT, its puppet the attacker (W3CMobApplyHit)

@addMethod(CR4Player)
function W3CMobIsPeerHitting() : bool
{
	return w3cMobPeerHitting;
}

@addMethod(CR4Player)
function W3CMobIsChasing(a : CActor) : bool
{
	var i : int;

	for (i = 0; i < w3cChaseNpc.Size(); i += 1)
		if (w3cChaseNpc[i] && (CActor)w3cChaseNpc[i] == a)
			return true;
	return false;
}

@addMethod(CR4Player)
function W3CIsPlayerPuppet(a : CActor) : bool
{
	var i : int;

	for (i = 1; i < w3cPuppets.Size(); i += 1)
		if (w3cPuppets[i] && (CActor)w3cPuppets[i] == a)
			return true;
	return false;
}

// A hit of ours on a puppet of the current pack goes to the authority: a HIT with what it deals, when at least 1, and an
// EFFECT for each kind of effect it carries that the wire knows and that passes vanilla's roll on the puppet (T110; an
// Aard deals 0 and knocks down or staggers).
@addMethod(CR4Player)
function W3CMobHitSend(npc : CNewNPC, act : W3DamageAction, raw : float) : void
{
	var k : int;
	var damage : int;
	var slot : int;
	var other : CNewNPC;
	var now : float;
	var dealt : float;
	var effects : array<SEffectInfo>;
	var codes : array<int>;
	var code : int;
	var i : int;
	var dropped : int;

	for (k = 0; k < w3cMobs.Size(); k += 1)
	{
		other = w3cMobs[k];  // an array element is compared through a variable (section 1.7)
		if (other == npc)
			break;
	}
	slot = k / W3CMobMax();
	if (k >= w3cMobs.Size() || w3cMobEnc[slot] == 0 || w3cMobAuth == 0 || w3cMobKilled[k])
		return;
	now = theGame.GetEngineTimeAsSeconds();
	dropped = w3cMobSendDropped;
	dealt = act.GetDamageDealt();
	damage = RoundMath(dealt);  // RoundF truncates (docs/re section 1.9)
	if (damage >= 1)
	{
		if (W3C_SendEvent(w3cMobAuth, 1, w3cMobId[k], w3cMobEnc[slot], damage) != 0)
		{
			w3cMobHitAt[k] = now;
			w3cMobHitSent += 1;
			LogChannel('W3C', "W3C mob hit sent " + IntToString(w3cMobId[k]) + " " + IntToString(damage) + " raw "
				+ FloatToStringPrec(raw, 2) + " dealt " + FloatToStringPrec(dealt, 2));
		}
		else
			w3cMobSendDropped += 1;
	}
	act.GetEffects(effects);
	for (i = 0; i < effects.Size(); i += 1)
	{
		code = W3CMobEffectCode(npc.W3CEffectManager().W3CRollEffect(act, effects[i]));
		if (code == 0 || codes.Contains(code))
			continue;
		codes.PushBack(code);
		if (W3C_SendEvent(w3cMobAuth, 2, w3cMobId[k], w3cMobEnc[slot], code) != 0)
		{
			w3cMobHitAt[k] = now;  // a helper's knockdown is a part in the kill too
			w3cMobEffectSent += 1;
			LogChannel('W3C', "W3C mob effect sent " + IntToString(w3cMobId[k]) + " " + IntToString(code));
		}
		else
			w3cMobSendDropped += 1;
	}
	if (w3cMobSendDropped > dropped && now - w3cMobHitLogAt >= W3CMobHitLogGap())
	{
		w3cMobHitLogAt = now;
		LogChannel('W3C', "W3C mob hit refused by the plugin, " + IntToString(w3cMobSendDropped) + " dropped");
	}
}

// T106: every received event, every frame (the queue is bounded; a client drains it too, to refuse): HIT (1), EFFECT (2),
// NEST (3, T129), MOBHIT (4, T134), QUEST (5, T164), DUEL (6, T176), GOLD (7), REWARD (8, M11), ITEM (9, M12).
@addMethod(CR4Player)
function W3CMobEvents(hosting : bool, area : int) : void
{
	var kind : int;
	var from : int;
	var id : int;
	var enc : int;
	var value : int;

	kind = W3C_NextEvent();
	while (kind != 0)
	{
		from = W3C_EventField(0);
		id = W3C_EventField(1);
		enc = W3C_EventField(2);
		value = W3C_EventField(3);
		if (kind == 1 || kind == 2)
			W3CMobHostHit(hosting, area, from, kind, id, enc, value);
		else if (kind == 3)
			W3CNestEvent(hosting, area, from, id);  // NEST: its one argument, the nest's encounter (w3c_nest.ws)
		else if (kind == 4)
			W3CMobHitMe(hosting, from, id, enc, value);  // MOBHIT: the authority's monster hit us (w3c_mobhit.ws)
		else if (kind == 5)
			W3CQuestEvent(from, id, enc, value);  // QUEST: the authority's journal changed (w3c_quest.ws)
		else if (kind == 6)
			theGame.W3CDuelEvent(from, id, enc, value);  // DUEL: op and two arguments (w3c_duel.ws)
		else if (kind == 7)
			theGame.W3CGoldEvent(from, id, enc, value, W3C_EventField(4));  // GOLD: op, transfer id, amount (w3c_gold.ws)
		else if (kind == 8)
			theGame.W3CXpEvent(from, W3CXpEventName(from));  // REWARD: the authority's reward name (w3c_xp.ws)
		else if (kind == 9)
			theGame.W3CItemEvent(from, id, enc, value, W3C_EventField(4), W3C_EventName());  // ITEM (w3c_item.ws)
		else if (kind == 10)
			theGame.W3CPartyPingEvent(from, id, enc, value, W3C_EventField(4));  // PING: a partner's map mark (w3c_party.ws)
		else if (kind == 11)
			theGame.W3CPartyFastTravelEvent(from, id, enc, value, W3C_EventField(4));  // FASTTRAVEL: an offer to follow (w3c_party.ws)
		kind = W3C_NextEvent();
	}
	W3CNestRetry();
}

// The puppet's effect manager, protected in CActor.
@addMethod(CActor)
function W3CEffectManager() : W3EffectManager
{
	return effectManager;
}

// What an effect of a simulated action would have put on this manager's owner: vanilla rolls it before it adds it
// (AddEffectsFromAction, effectManager.ws), a sign against the owner's resistance, anything else against its apply chance;
// an Aard that fails staggers. The roll runs here, on the puppet, which has the monster's template and resistances.
// EET_Undefined: nothing.
@addMethod(W3EffectManager)
function W3CRollEffect(act : W3DamageAction, info : SEffectInfo) : EEffectType
{
	var sign : W3SignEntity;
	var projectile : W3SignProjectile;

	sign = (W3SignEntity)act.causer;
	projectile = (W3SignProjectile)act.causer;
	if (!sign && projectile)
		sign = projectile.GetSignEntity();
	if (sign)
	{
		if (GetSignApplyBuffTest(sign.GetSignType(), info.effectType, act.GetPowerStatValue(), sign.IsAlternateCast(),
			(CActor)act.attacker, act.GetBuffSourceName()))
			return info.effectType;
		if (sign.GetSignType() == ST_Aard)
			return EET_Stagger;
		return EET_Undefined;
	}
	if (GetNonSignApplyBuffTest(info.applyChance))
		return info.effectType;
	return EET_Undefined;
}

// T121: the PvP floor for EFFECT. A modified client could keep a monster knocked down or burning with up to 60 EFFECTs a
// second; the host applies one effect of a kind per monster per this many seconds (a knockdown lasts about as long).
function W3CMobEffectCooldown() : float
{
	return 3.0;
}

// Knockdown and stagger share one cooldown: alternating them would keep a monster from acting just the same.
function W3CMobEffectGroup(code : int) : int
{
	if (code == 5)
		return 1;
	return code;
}

// Whether `code` (or its group) was put on `npc` (not denied) within the cooldown; drops the entries past it (at most 8 x 4 packs x 5 codes live).
@addMethod(CR4Player)
function W3CMobEffectCooling(npc : CNewNPC, code : int) : bool
{
	var i : int;
	var other : CNewNPC;
	var now : float;
	var cooling : bool;

	now = theGame.GetEngineTimeAsSeconds();
	for (i = w3cMobCoolAt.Size() - 1; i >= 0; i -= 1)
	{
		if (now - w3cMobCoolAt[i] >= W3CMobEffectCooldown())
		{
			w3cMobCoolNpc.Erase(i);
			w3cMobCoolCode.Erase(i);
			w3cMobCoolAt.Erase(i);
			continue;
		}
		other = w3cMobCoolNpc[i];  // an array element is compared through a variable (section 1.7)
		if (other == npc && w3cMobCoolCode[i] == W3CMobEffectGroup(code))
			cooling = true;
	}
	return cooling;
}

// T110: the wire's effect codes (shared/protocol.h, enum w3c_effect) and the game's effects they stand for. A knockdown
// is a plain knockdown on the authority's monster (the sign's applicator picks one by the caster's power on the sender's
// side, which the authority does not have).
function W3CMobEffectCode(type : EEffectType) : int
{
	switch (type)
	{
		case EET_KnockdownTypeApplicator:
		case EET_Knockdown:
		case EET_HeavyKnockdown:
			return 1;
		case EET_Burning:
			return 2;
		case EET_Bleeding:
			return 3;
		case EET_Poison:
			return 4;
		case EET_Stagger:
		case EET_LongStagger:
			return 5;
	}
	return 0;
}

function W3CMobEffectType(code : int) : EEffectType
{
	switch (code)
	{
		case 1:
			return EET_Knockdown;
		case 2:
			return EET_Burning;
		case 3:
			return EET_Bleeding;
		case 4:
			return EET_Poison;
		case 5:
			return EET_Stagger;
	}
	return EET_Undefined;
}

// A client's claim that it hit one of our monsters (kind 1, HIT: value the damage) or put an effect on it (kind 2, EFFECT:
// value the effect code, T110). The host checks only what it can: the sender is here, the pack and the monster are ours
// and alive, the sender is within reach. The damage is the client's word, clamped to the monster's health: one HIT at
// most kills (docs/protocol-security.md). An effect is the game's default one.
@addMethod(CR4Player)
function W3CMobHostHit(hosting : bool, area : int, from : int, kind : int, id : int, enc : int, value : int) : void
{
	var slot : int;
	var i : int;
	var k : int;
	var npc : CNewNPC;
	var attacker : CNewNPC;
	var action : W3DamageAction;
	var dmg : float;
	var maxHp : float;
	var before : float;
	var reason : string;
	var result : EEffectInteract;

	if (!hosting)  // a client of another authority, or not in a world or the session
		reason = "not-authority";
	else if (W3C_PeerSeq(from) == 0)
		reason = "absent";  // a member that left keeps its stream
	else if (kind == 1 && value < 1)
		reason = "damage";  // an honest client never sends less than 1
	else if (kind == 2 && W3CMobEffectType(value) == EET_Undefined)
		reason = "effect";  // the plugin passes known codes only
	else
	{
		slot = -1;
		for (i = 0; i < W3CMobSlots(); i += 1)
			if (w3cMobHostEnc[i] == enc)
				slot = i;
		if (slot < 0)
			reason = "unknown-pack";
		else
		{
			for (i = 0; i < w3cMobHostCount[slot]; i += 1)
			{
				k = slot * W3CMobMax() + i;
				if (w3cMobHostId[k] == id)
					npc = w3cMobHostNpc[k];
			}
			// IsAlive stays true for a while after a death: the health tells at once
			if (!npc || !npc.IsAlive() || npc.GetHealth() <= 0.0 || !npc.isAttackableByPlayer)  // as vanilla, for the player
				reason = "unknown-mob";
			// W3C_Peer reads the state of the W3C_PeerSeq call above
			else if ((int)W3C_Peer(from, 5) != area  // its coordinates are of another world
				|| VecDistance2D(Vector(W3C_Peer(from, 0), W3C_Peer(from, 1), 0.0, 1.0), npc.GetWorldPosition()) > W3CMobHitReach())
				reason = "reach";
			else if (kind == 2 && W3CMobEffectCooling(npc, value))
				reason = "cooldown";  // T121: one effect of a kind per monster per 3 s, from all members
		}
	}
	if (reason != "")
	{
		w3cMobHitRefused += 1;
		if (theGame.GetEngineTimeAsSeconds() - w3cMobHostLogAt >= W3CMobHitLogGap() || w3cMobHitRefused <= 3
			|| !w3cMobHostLogWhy.Contains(reason))
		{
			w3cMobHostLogAt = theGame.GetEngineTimeAsSeconds();  // a flood (up to 60/s) is logged once per gap
			if (!w3cMobHostLogWhy.Contains(reason))
				w3cMobHostLogWhy.PushBack(reason);  // the first of each reason at once (at most 8 of them)
			LogChannel('W3C', "W3C mob hit refused " + reason + " from " + IntToString(from));
		}
		return;
	}
	if (from < w3cPuppets.Size())
		attacker = w3cPuppets[from];  // NULL: nobody to turn on
	if (kind == 2)
	{
		// the default strength: the same with a NULL creator as with the player (docs/re section 1.9, T110 spike)
		result = npc.AddEffectDefault(W3CMobEffectType(value), attacker, "w3c_effect");
		if (result != EI_Deny && result != EI_Undefined)  // only an effect the monster got starts its cooldown
		{
			w3cMobCoolNpc.PushBack(npc);
			w3cMobCoolCode.PushBack(W3CMobEffectGroup(value));
			w3cMobCoolAt.PushBack(theGame.GetEngineTimeAsSeconds());
		}
		w3cMobEffectApplied += 1;
		if (theGame.GetEngineTimeAsSeconds() - w3cMobEffectLogAt >= W3CMobHitLogGap() || w3cMobEffectApplied <= 3)
		{
			w3cMobEffectLogAt = theGame.GetEngineTimeAsSeconds();
			LogChannel('W3C', "W3C mob effect " + IntToString(from) + " " + IntToString(id) + " " + IntToString(value) + " "
				+ IntToString((int)result));
		}
		return;
	}
	dmg = (float)value;
	maxHp = MaxF(npc.GetStatMax(BCS_Vitality), npc.GetStatMax(BCS_Essence));  // as GetKillAction (actor.ws)
	if (maxHp > 0.0)
		dmg = MinF(dmg, maxHp);
	before = npc.GetHealth();
	action = new W3DamageAction in theGame.damageMgr;
	action.Initialize(attacker, npc, theGame, "w3c_hit", EHRT_Light, CPS_Undefined, true, false, false, false);
	// direct, as Kill: any other type is scaled by the attacker's power stat, 0 for an action built here (T106 run 1)
	action.AddDamage(theGame.params.DAMAGE_NAME_DIRECT, dmg);
	w3cMobPeerHitting = true;  // the one action a player puppet may deal (ProcessAction wrap)
	theGame.damageMgr.ProcessAction(action);
	w3cMobPeerHitting = false;
	delete action;
	w3cMobHitApplied += 1;
	if (theGame.GetEngineTimeAsSeconds() - w3cMobAppliedLogAt >= W3CMobHitLogGap() || w3cMobHitApplied <= 3
		|| npc.GetHealth() <= 0.0)
	{
		w3cMobAppliedLogAt = theGame.GetEngineTimeAsSeconds();  // up to 60/s from one member: the first, then one per gap
		LogChannel('W3C', "W3C mob hit " + IntToString(from) + " " + IntToString(id) + " " + IntToString(value) + " hp "
			+ FloatToStringPrec(before, 1) + " -> " + FloatToStringPrec(npc.GetHealth(), 1));
	}
}
