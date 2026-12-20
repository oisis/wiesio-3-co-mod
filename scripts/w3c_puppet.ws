// Remote-player puppets (T18, T19, T29, T31): one geralt_npc per peer id 1..5, spawned, driven and removed from the
// peer's STATEs. A mounted peer's puppet sits attached to a riderless horse, and the horse is driven instead.
// Facts: docs/re/witcherscript-api.md, section 1.7 (remote-player puppet, puppet on a horse).

// Metres of the peer's walk on foot per measurement of its clock (T97): the distance its STATEs cover on our engine
// clock against the speed it sends (m/s of its own engine time) times our time between them. One STATE's speed is
// noisy (GetVelocity swings 3-7 m/s while running), a few metres' sum is not.
function W3CPuppetClockSpan() : float
{
	return 10.0;
}

// Lowest clock ratio taken as one (its inverse the highest): our test machine's engine runs 0.58-0.67 of wall time.
// A window outside (a peer held at a wall while it says it runs) is skipped.
function W3CPuppetClockMin() : float
{
	return 0.4;
}

// Seconds of peer motion the puppet steers ahead of the latest state.
function W3CPuppetLead() : float
{
	return 0.5;
}

// Seconds of our engine time without a new STATE before the puppet is removed.
function W3CPuppetTimeout() : float
{
	return 3.0;
}

// Farther than this from the target (m) plus one second of motion (the peer's speed or the puppet's own target speed,
// whichever is higher: a running puppet trails ~0.8 s, section 1.7, and keeps catching up after the peer stops):
// teleport instead of walking.
function W3CPuppetTeleportDistance() : float
{
	return 5.0;
}

// Height difference to the target (m) walking cannot fix (another floor, a ledge): teleport.
function W3CPuppetTeleportHeight() : float
{
	return 2.0;
}

// Blocked: farther than StuckDistance (m) from the target (or nearer while a peer on foot moves at 1 m/s or more), slower
// than StuckSpeed (m/s) for StuckTime (s): teleport.
function W3CPuppetStuckDistance() : float
{
	return 1.0;
}

function W3CPuppetStuckSpeed() : float
{
	return 0.2;
}

function W3CPuppetStuckTime() : float
{
	return 1.5;
}

// Closer than this (m) with a peer slower than this (m/s): stand still and face the peer's heading.
function W3CPuppetIdleDistance() : float
{
	return 0.3;
}

function W3CPuppetIdleSpeed() : float
{
	return 0.3;
}

// Faster peers (m/s; a sprint is 6.66, so a horse or a boat) are followed by a per-frame teleport: no gait fits.
function W3CPuppetMaxFootSpeed() : float
{
	return 7.0;
}

// A puppet's body (or its horse's) blocks the local player once it is this far from the player's centre: switched on
// any closer it could overlap the player and push the player away (T61: 1.3 m seen; the closest a blocked puppet came
// was 0.98 m). The horse is longer than a walker; its separation is a guess with margin.
function W3CPuppetSeparation(horse : bool) : float
{
	if (horse)
		return 2.5;
	return 1.2;
}

// Cap on a sailing peer's speed for the lead point and the teleport distance: a huge reported speed (a fast travel
// while seated, a hostile peer) would throw the boat far ahead. ponytail: a boat's top speed is UNKNOWN, 20 m/s is
// a guess well above it; measure one if a fast boat ever teleports.
function W3CPuppetMaxBoatSpeed() : float
{
	return 20.0;
}

// Ground speed (m/s) to SetGameplayRelativeMoveSpeed in move-type units (walk 1, run 2.5, sprint 4), piecewise linear:
// up to 1.9 through the T19a walk measurements, above through the T28 target speeds (2.5 at rel 2, 5.38 at 3,
// 6.66 at 4; section 1.7).
function W3CPuppetRelativeSpeed(mps : float) : float
{
	if (mps <= 0.0)
		return 0.0;
	if (mps < 1.34)
		return 0.5 * mps / 1.34;
	if (mps < 1.6)
		return 0.5 + 0.25 * (mps - 1.34) / 0.26;
	if (mps < 1.9)
		return 0.75 + 0.25 * (mps - 1.6) / 0.3;
	if (mps < 2.5)
		return 1.0 + (mps - 1.9) / 0.6;
	if (mps < 5.38)
		return 2.0 + (mps - 2.5) / 2.88;
	if (mps < 6.66)
		return 3.0 + (mps - 5.38) / 1.28;
	return 4.0;
}

// Horse ground speed (m/s) to its relative speed, piecewise linear through the T30 target speeds (rel 1 -> 1.77,
// rel 3 -> 6.12, section 1.7); faster peers get rel 3 and the teleport fallback.
function W3CPuppetHorseRelativeSpeed(mps : float) : float
{
	if (mps <= 0.0)
		return 0.0;
	if (mps < 1.77)
		return mps / 1.77;
	return MinF(1.0 + 2.0 * (mps - 1.77) / 4.35, 3.0);
}

// Degrees a second the puppet's horse turns toward its move direction (T74 spike: 3 degrees per drive call at ~14 calls
// a second kept it within ~1 degree of the commanded heading on an 8 m circle at a walk).
function W3CPuppetHorseTurnRate() : float
{
	return 45.0;
}

function W3CPuppetHorseRetry() : float
{
	return 5.0;
}

// Where the puppet sits on the horse (T30 spikes 2-4: '' slot, this offset).
function W3CPuppetSeat() : Vector
{
	return Vector(0.0, -0.1, 0.95);
}

// Gait for a relative speed: 1 walk, 2 run (MT_Run lets rel go above 1), 3 sprint (MT_Sprint above 3).
function W3CPuppetGaitFor(rel : float) : int
{
	if (rel > 3.0)
		return 3;
	if (rel > 1.0)
		return 2;
	return 1;
}

// Peer speeds (m/s) that switch the puppet to MT_Sprint and back: the player runs at up to 5.38 and sprints at 6.66
// (T28). A puppet that only catches up stays under MT_Run, so it shows the peer's own gait (T72).
function W3CPuppetSprintFrom() : float
{
	return 6.0;
}

function W3CPuppetSprintUntil() : float
{
	return 5.6;
}

// Oneliner ids are 90000 + peer id.
function W3CPuppetOnelinerId(id : int) : int
{
	return 90000 + id;
}

// The puppet's minimap dot of earlier versions ('HorseRacingNPC', witcherscript-api.md §1.6a), switched off: a save
// made while a peer was here keeps it. The minimap shows each partner as a coloured arrow now (W3CFindArrows, §1.6b).
function W3CPuppetPinOff(id : int) : void
{
	theGame.GetCommonMapManager().EnableDynamicMappin(W3CPuppetTag(id), false, 'HorseRacingNPC', false, true);
}

// No hyphens in name literals (REFUTED in game, T17); no string-to-name function exists in the vanilla scripts.
function W3CPuppetTag(id : int) : name
{
	switch (id)
	{
		case 1:
			return 'w3c_peer_1';
		case 2:
			return 'w3c_peer_2';
		case 3:
			return 'w3c_peer_3';
		case 4:
			return 'w3c_peer_4';
		default:
			return 'w3c_peer_5';
	}
}

function W3CPuppetHorseTag(id : int) : name
{
	switch (id)
	{
		case 1:
			return 'w3c_horse_1';
		case 2:
			return 'w3c_horse_2';
		case 3:
			return 'w3c_horse_3';
		case 4:
			return 'w3c_horse_4';
		default:
			return 'w3c_horse_5';
	}
}

// Tag of a peer's boat; every puppet boat also has 'w3c_boat'.
function W3CPuppetBoatTag(id : int) : name
{
	switch (id)
	{
		case 1:
			return 'w3c_boat_1';
		case 2:
			return 'w3c_boat_2';
		case 3:
			return 'w3c_boat_3';
		case 4:
			return 'w3c_boat_4';
		default:
			return 'w3c_boat_5';
	}
}

// Players cannot board a puppet's boat: it has no user, so the vanilla activation test would offer it (T54), and the
// boat's own trigger enables the mount interactions when the player comes close (boat.ws OnAreaEnter). A wrap of
// W3Boat.OnInteractionActivationTest does not compile, so they are switched off every frame instead. True if one was on.
function W3CPuppetBoatInteractions(boat : W3Boat) : bool
{
	var wasOn : bool;
	var c : CComponent;

	c = boat.GetComponent("mountExplorationInteraction");
	if (c && c.IsEnabled())
	{
		wasOn = true;
		c.SetEnabled(false);
	}
	c = boat.GetComponent("mountExplorationInteractionPassenger");
	if (c && c.IsEnabled())
	{
		wasOn = true;
		c.SetEnabled(false);
	}
	return wasOn;
}

function W3CPuppetOneliners() : CR4HudModuleOneliners
{
	var hud : CR4ScriptedHud;

	hud = (CR4ScriptedHud)theGame.GetHud();
	if (!hud)
		return NULL;
	return (CR4HudModuleOneliners)hud.GetHudModule("OnelinersModule");
}

// Index = peer id (0 unused). Empty after a load: the puppets are PM_DontPersist and the player spawns anew.
@addField(CR4Player)
var w3cPuppets : array<CNewNPC>;

@addField(CR4Player)
var w3cPuppetSeq : array<int>;

// Latest state of the peer: the position the puppet walks to, its heading (degrees) and speed (m/s).
@addField(CR4Player)
var w3cPuppetTarget : array<Vector>;

// Peer ground velocity (m/s), from the direction between the last two targets and the sent speed.
@addField(CR4Player)
var w3cPuppetVel : array<Vector>;

@addField(CR4Player)
var w3cPuppetYaw : array<float>;

// The peer's speed on our clock: its sent speed times its clock ratio.
@addField(CR4Player)
var w3cPuppetSpeed : array<float>;

// The peer's clock against ours (T97): its engine seconds per our engine second, from distance over sent speed (0: not
// measured yet, 1 is used). Another machine's engine runs at another rate (FPS, load): its speeds, in its seconds,
// would make the puppet lag or overshoot and choose the wrong gait.
@addField(CR4Player)
var w3cPuppetClock : array<float>;

// The current measurement: distance (m) of the peer's on-foot STATEs and the sum of sent speed times our time.
@addField(CR4Player)
var w3cPuppetClockDist : array<float>;

@addField(CR4Player)
var w3cPuppetClockSent : array<float>;

// Our engine time of the peer's previous STATE (0: none since the puppet spawned).
@addField(CR4Player)
var w3cPuppetStoreTime : array<float>;

// The peer's speed smoothed over ~0.3 s of engine time for the sprint switch (the sender's GetVelocity swings 3-7 m/s
// while running), and when it was last updated (0: start again).
@addField(CR4Player)
var w3cPuppetGaitSpeed : array<float>;

@addField(CR4Player)
var w3cPuppetGaitTime : array<float>;

// Move type last set on the puppet: 0 none yet, else W3CPuppetGaitFor.
@addField(CR4Player)
var w3cPuppetGait : array<int>;

// Engine time since the puppet has been blocked, 0 when it is not.
@addField(CR4Player)
var w3cPuppetStuckSince : array<float>;

// The peer's latest state has W3C_STATE_MOUNTED (shared/protocol.h).
@addField(CR4Player)
var w3cPuppetMounted : array<bool>;

// The peer's latest state has W3C_STATE_SWIMMING.
@addField(CR4Player)
var w3cPuppetSwimming : array<bool>;

// SetSwimming(true) is on for the puppet (T38: it floats at swimming depth).
@addField(CR4Player)
var w3cPuppetSwimSet : array<bool>;

// The peer's latest state has W3C_STATE_SAILING.
@addField(CR4Player)
var w3cPuppetSailing : array<bool>;

// The puppet's boat while the peer sails, else NULL; engine time of the last boat spawn (a peer toggling its flag gets
// at most one a second) and of the last boat move.
@addField(CR4Player)
var w3cPuppetBoat : array<W3Boat>;

@addField(CR4Player)
var w3cPuppetBoatSpawned : array<float>;

// Engine time of the last horse spawn: at most one a second, as the boat (a peer flipping its mounted flag cannot churn
// entities), and how many were spawned (read by ghost_toggle).
@addField(CR4Player)
var w3cPuppetHorseSpawned : array<float>;

@addField(CR4Player)
var w3cPuppetHorseSpawns : array<int>;

@addField(CR4Player)
var w3cPuppetBoatTime : array<float>;

// The puppet was put in a boat (VehicleBoat graph, no collisions); stays true if the engine removes the boat, so the
// puppet still goes back on foot.
@addField(CR4Player)
var w3cPuppetInBoat : array<bool>;

// The puppet's driven body (the puppet, or its horse while it rides) has character collisions on (T62); it was told to
// stand still this frame.
@addField(CR4Player)
var w3cPuppetCollide : array<bool>;

@addField(CR4Player)
var w3cPuppetStill : array<bool>;

// Engine time a puppet on foot was last turned (W3CPuppetFace), 0 before its first turn.
@addField(CR4Player)
var w3cPuppetFaceAt : array<float>;

// The puppet's horse while the peer rides, else NULL.
@addField(CR4Player)
var w3cPuppetHorse : array<CNewNPC>;

// The puppet's rider (83c): geralt_npc has no VehicleHorse graph and stands on a horse, a `rider` sits (docs/re, spikes
// horse_seat and horse_look). Spawned hidden with the puppet and dressed with it; while the peer rides it sits on the
// horse in sight and the puppet is hidden. NULL when its spawn failed: the peer then rides as the standing puppet.
@addField(CR4Player)
var w3cPuppetRider : array<CNewNPC>;

// The rider is in sight on the horse and the puppet hidden.
@addField(CR4Player)
var w3cPuppetRiding : array<bool>;

// Engine time of the last failed horse attachment: the next try waits W3CPuppetHorseRetry seconds.
@addField(CR4Player)
var w3cPuppetHorseFailed : array<float>;

// Position and engine time of the driven entity at the start of the speed window: a horse's GetVelocity mostly reads 0
// (T30), and its position moves in steps a few frames apart (T31), so its speed is measured over >= 0.5 s.
@addField(CR4Player)
var w3cPuppetPrevPos : array<Vector>;

@addField(CR4Player)
var w3cPuppetPrevTime : array<float>;

// Ground speed (m/s) of the driven entity over the last speed window.
@addField(CR4Player)
var w3cPuppetMeasured : array<float>;

// Teleports of the puppet or its horse since it appeared (read by ghost_horse).
@addField(CR4Player)
var w3cPuppetTeleports : array<int>;

// Engine time of the last new seq of the peer; kept after the puppet is gone (read by ghost_leave).
@addField(CR4Player)
var w3cPuppetSeqTime : array<float>;

// Area code of each peer's latest state with a known area, -1 before the first one: a change tells the player where
// the peer went. Code 0 (unknown) is no news and keeps the last one; so does a silence (a peer's long world load
// times it out in the plugin). Taken only when the player can be told (no loading screen, a HUD).
@addField(CR4Player)
var w3cPuppetArea : array<int>;

// Look version applied to the puppet (W3C_PeerLook), 0 = still the default dress.
@addField(CR4Player)
var w3cPuppetLookVer : array<int>;

// Engine time the look was last applied: at most once a second, as often as an honest peer changes it (W3CLookTick),
// so a peer flooding LOOKs cannot make us re-dress every frame or fill the engine's name pool.
@addField(CR4Player)
var w3cPuppetLookTime : array<float>;

// Item the puppet wears per look slot, index id * 9 + slot ('' = nothing).
@addField(CR4Player)
var w3cPuppetWorn : array<name>;

// The peer's drawn sword from its STATE (0 none, 1 steel, 2 silver; W3C_STATE_STEEL/SILVER, protocol 33), the one the
// puppet holds (-1: not applied yet, so W3CPuppetSyncSword puts it right), and when it last tried.
@addField(CR4Player)
var w3cPuppetSword : array<int>;

@addField(CR4Player)
var w3cPuppetSwordShown : array<int>;

@addField(CR4Player)
var w3cPuppetSwordAt : array<float>;

@addMethod(CR4Player)
function W3CPuppetUp(id : int) : bool
{
	if (w3cPuppets.Size() != 6)
		return false;
	if (w3cPuppets[id])
		return true;
	return false;
}

// The last boat spawn for peer id was refused for want of water (ghost_boat_land).
@addMethod(CR4Player)
function W3CPuppetBoatRefused(id : int) : bool
{
	if (w3cPuppetBoatRefused.Size() != 6)
		return false;
	return w3cPuppetBoatRefused[id];
}

// Peer id rides as its rider: seated in sight, the puppet hidden (horse_rider).
@addMethod(CR4Player)
function W3CPuppetRiderShown(id : int) : bool
{
	if (w3cPuppetRiding.Size() != 6)
		return false;
	return w3cPuppetRiding[id];
}

// Horses spawned for peer id's puppets so far (ghost_toggle).
@addMethod(CR4Player)
function W3CPuppetHorseSpawns(id : int) : int
{
	if (w3cPuppetHorseSpawns.Size() != 6)
		return 0;
	return w3cPuppetHorseSpawns[id];
}

@addMethod(CR4Player)
function W3CPuppetSeqTime(id : int) : float
{
	return w3cPuppetSeqTime[id];
}

@addMethod(CR4Player)
function W3CPuppetNeutralise(puppet : CNewNPC) : void
{
	puppet.SetImmortalityMode(AIM_Invulnerable, AIC_Default, true);
	puppet.SetAttackableByPlayerPersistent(false);
	// not a target either (actor.ws, the setter's name is vanilla's): else a swing near it shows "you cannot attack this
	// target" and AllowAttack (r4Player.ws) stops the attack; a duel makes it a target again (W3CDuelHostile)
	puppet.SetTatgetableByPlayer(false);
	puppet.SetTemporaryAttitudeGroup('friendly_to_player', AGP_Default);
	puppet.DisableTalking(true);
	puppet.GetComponent("talk").SetEnabled(false);
	puppet.EnableCharacterCollisions(false);
}

// A puppet does what the STATEs say and nothing of its own (83f): an NPC's AI reacts to a drawn sword, rain, the player
// near it (greetings, look-at) and fights as a hostile NPC in a duel. The AI is stopped as a monster puppet's
// (w3c_mob.ws, section 1.9), the head no longer follows the player. Once per puppet, at its spawn.
function W3CPuppetStopAI(puppet : CNewNPC) : void
{
	var tree : CAIDoNothingAction;

	tree = new CAIDoNothingAction in puppet;
	tree.OnCreated();
	puppet.ForceAIBehavior(tree, BTAP_AboveCombat);
	puppet.DisableLookAt();
}

// Turns a puppet on foot toward a heading: with its AI stopped locomotion C does not turn an NPC (the wolf, section
// 1.9), so it turns it as a monster puppet is turned, at most W3CMobTurnRate() degrees a second.
@addMethod(CR4Player)
function W3CPuppetFace(id : int, mac : CMovingAgentComponent, heading : float, now : float) : void
{
	var dt : float;

	dt = 0.0;
	if (w3cPuppetFaceAt[id] > 0.0)
		dt = ClampF(now - w3cPuppetFaceAt[id], 0.0, 0.2);
	w3cPuppetFaceAt[id] = now;
	mac.AddCustomDelta(Vector(0, 0, 0, 0), EulerAngles(0, ClampF(AngleDistance(heading, w3cPuppets[id].GetHeading()),
		-W3CMobTurnRate() * dt, W3CMobTurnRate() * dt), 0));
}

// Stores the peer's latest snapshot (read after W3C_PeerSeq(id)).
@addMethod(CR4Player)
function W3CPuppetStoreTarget(id : int, now : float) : void
{
	var next : Vector;
	var step : Vector;
	var sent : float;
	var ratio : float;
	var dt : float;

	next = Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
	step = next - w3cPuppetTarget[id];
	sent = MaxF(W3C_Peer(id, 4), 0.0);  // the wire only checks finiteness
	dt = now - w3cPuppetStoreTime[id];
	// On foot only (a vehicle's speed is measured another way; a swimmer's too, it is not running), moving (a standing
	// peer's position jitters), along its heading (pushed, knocked back or sliding along a wall it runs into: the step
	// is not its own walk), and no long gap (lost packets while it turns or speeds up).
	if (w3cPuppetStoreTime[id] > 0.0 && dt > 0.0 && dt <= 0.5 && (((int)W3C_Peer(id, 6)) & 7) == 0 && sent >= 0.5
		&& VecLength2D(step) < W3CPuppetTeleportDistance() && VecLength2D(step) > 0.01
		&& VecDot2D(VecNormalize2D(step), VecFromHeading(W3C_Peer(id, 3))) > 0.9)
	{
		w3cPuppetClockDist[id] += VecLength2D(step);
		w3cPuppetClockSent[id] += sent * dt;
		if (w3cPuppetClockSent[id] >= W3CPuppetClockSpan())
		{
			ratio = w3cPuppetClockDist[id] / w3cPuppetClockSent[id];
			if (ratio >= W3CPuppetClockMin() && ratio <= 1.0 / W3CPuppetClockMin())  // else blocked, not a clock: skipped
			{
				if (w3cPuppetClock[id] > 0.0)
					ratio = w3cPuppetClock[id] + (ratio - w3cPuppetClock[id]) * 0.5;
				w3cPuppetClock[id] = ratio;
			}
			w3cPuppetClockDist[id] = 0.0;
			w3cPuppetClockSent[id] = 0.0;
		}
	}
	// The same sample sent again (the sender's frame is longer than a STATE interval): the time runs on to the next
	// position, so a step and the time it took are measured over the same stretch.
	if (VecLength2D(step) > 0.01 || sent < 0.5)
		w3cPuppetStoreTime[id] = now;
	if (w3cPuppetClock[id] > 0.0)
		sent *= w3cPuppetClock[id];
	if (VecLength2D(step) > 0.01 && VecLength2D(step) < W3CPuppetTeleportDistance())
		w3cPuppetVel[id] = VecNormalize2D(step) * sent;
	else
		w3cPuppetVel[id] = Vector(0.0, 0.0, 0.0, 0.0);
	w3cPuppetTarget[id] = next;
	w3cPuppetYaw[id] = W3C_Peer(id, 3);
	w3cPuppetSpeed[id] = sent;
	w3cPuppetMounted[id] = (((int)W3C_Peer(id, 6)) & 1) != 0;
	w3cPuppetSwimming[id] = (((int)W3C_Peer(id, 6)) & 2) != 0;
	w3cPuppetSailing[id] = (((int)W3C_Peer(id, 6)) & 4) != 0;
	w3cPuppetSword[id] = 0;
	if ((((int)W3C_Peer(id, 6)) & 32) != 0)  // W3C_STATE_STEEL
		w3cPuppetSword[id] = 1;
	else if ((((int)W3C_Peer(id, 6)) & 64) != 0)  // W3C_STATE_SILVER
		w3cPuppetSword[id] = 2;
	W3CPuppetHealthUpdate(id);  // T138
	W3CPuppetActionUpdate(id);  // T124
}

// 2D distance from the puppet to the peer's latest position, -1 without a puppet.
@addMethod(CR4Player)
function W3CPuppetError(id : int) : float
{
	if (!W3CPuppetUp(id))
		return -1.0;
	if (w3cPuppetBoat[id])  // the boat carries the peer's state; the puppet stands at its helm, 3.3 m off (T54)
		return VecLength2D(w3cPuppetTarget[id] - w3cPuppetBoat[id].GetWorldPosition());
	return VecLength2D(w3cPuppetTarget[id] - w3cPuppets[id].GetWorldPosition());
}

// Ground speed (m/s) the engine reports for the puppet, -1 without one (a teleport gives none). On a horse: the
// horse's measured speed (W3CPuppetMeasured).
@addMethod(CR4Player)
function W3CPuppetGroundSpeed(id : int) : float
{
	if (!W3CPuppetUp(id))
		return -1.0;
	if (w3cPuppetHorse[id] || w3cPuppetBoat[id])
		return w3cPuppetMeasured[id];
	return VecLength2D(w3cPuppets[id].GetMovingAgentComponent().GetVelocity());
}

// 1 when the puppet sits on its horse, 0 on foot, -1 without a puppet.
@addMethod(CR4Player)
function W3CPuppetRiding(id : int) : int
{
	if (!W3CPuppetUp(id))
		return -1;
	if (w3cPuppetHorse[id])
		return 1;
	return 0;
}

@addMethod(CR4Player)
function W3CPuppetTeleports(id : int) : int
{
	return w3cPuppetTeleports[id];
}

// 1 when the puppet's driven body has character collisions on, 0 when not, -1 without a puppet (read by ghost_bump).
@addMethod(CR4Player)
function W3CPuppetColliding(id : int) : int
{
	if (!W3CPuppetUp(id))
		return -1;
	if (w3cPuppetCollide[id])
		return 1;
	return 0;
}

// 1 when the puppet stands in its boat, 0 when not, -1 without a puppet (read by ghost_boat).
@addMethod(CR4Player)
function W3CPuppetSails(id : int) : int
{
	if (!W3CPuppetUp(id))
		return -1;
	if (w3cPuppetBoat[id])
		return 1;
	return 0;
}

// Switches off a puppet boat's trigger area; true if it was on.
function W3CPuppetBoatTrigger(boat : W3Boat) : bool
{
	var c : CComponent;

	c = boat.GetComponent("OnBoatTrigger");
	if (c && c.IsEnabled())
	{
		c.SetEnabled(false);
		return true;
	}
	return false;
}

// The puppet's boat has the trigger and both mount interactions W3CPuppetBoatTrigger and W3CPuppetBoatInteractions
// switch off (read by ghost_boat: a wrong name would do nothing).
@addMethod(CR4Player)
function W3CPuppetBoatHasComponents(id : int) : bool
{
	var boat : W3Boat;

	if (!W3CPuppetUp(id) || !w3cPuppetBoat[id])
		return false;
	boat = w3cPuppetBoat[id];
	if (boat.GetComponent("OnBoatTrigger") && boat.GetComponent("mountExplorationInteraction")
		&& boat.GetComponent("mountExplorationInteractionPassenger"))
		return true;
	return false;
}

// A mount interaction or the trigger of the puppet's boat is on, so the player could board it (read by ghost_boat;
// switches them off).
@addMethod(CR4Player)
function W3CPuppetBoatBoardable(id : int) : bool
{
	if (!W3CPuppetUp(id) || !w3cPuppetBoat[id])
		return false;
	return W3CPuppetBoatInteractions(w3cPuppetBoat[id]) || W3CPuppetBoatTrigger(w3cPuppetBoat[id]);
}

// 1 when the puppet swims, 0 when not, -1 without a puppet (read by ghost_swim).
@addMethod(CR4Player)
function W3CPuppetSwims(id : int) : int
{
	var npc : CNewNPC;

	if (!W3CPuppetUp(id))
		return -1;
	npc = w3cPuppets[id];
	if (w3cPuppetSwimSet[id] && npc.IsSwimming())
		return 1;
	return 0;
}

// How deep the puppet is below the water surface (read by ghost_swim; a swimmer floats 1.05 m deep, T38).
@addMethod(CR4Player)
function W3CPuppetDepth(id : int) : float
{
	var pos : Vector;

	if (!W3CPuppetUp(id))
		return 0.0;
	pos = w3cPuppets[id].GetWorldPosition();
	return theGame.GetWorld().GetWaterLevel(pos, true) - pos.Z;
}

// A swimming peer's puppet floats at swimming depth: SetSwimming, as the player's own swimming state does (T38).
// geralt_npc has no swim animation, so it stays upright, chest-deep. Never on a horse.
@addMethod(CR4Player)
function W3CPuppetSyncSwim(id : int) : void
{
	var swim : bool;
	var npc : CNewNPC;
	var mac : CMovingPhysicalAgentComponent;

	swim = w3cPuppetSwimming[id];
	if (w3cPuppetHorse[id] || w3cPuppetBoat[id])
		swim = false;
	if (swim == w3cPuppetSwimSet[id])
		return;
	npc = w3cPuppets[id];
	mac = (CMovingPhysicalAgentComponent)npc.GetMovingAgentComponent();
	if (!mac)
		return;
	mac.SetSwimming(swim);
	npc.SetIsSwimming(swim);
	w3cPuppetSwimSet[id] = swim;
}

// A horse under the puppet when the peer mounts, gone when the peer dismounts.
@addMethod(CR4Player)
function W3CPuppetSyncHorse(id : int, now : float) : void
{
	var npc : CNewNPC;
	var horse : CNewNPC;
	var tree : CAIHorseDoNothingAction;
	var template : CEntityTemplate;
	var tags : array<name>;

	npc = w3cPuppets[id];
	horse = w3cPuppetHorse[id];
	if (w3cPuppetMounted[id] && !horse && !w3cPuppetBoat[id] && (w3cPuppetHorseFailed[id] == 0.0 || now - w3cPuppetHorseFailed[id] > W3CPuppetHorseRetry())
		&& (w3cPuppetHorseSpawned[id] == 0.0 || now - w3cPuppetHorseSpawned[id] > 1.0))
	{
		w3cPuppetHorseFailed[id] = now;  // cleared below once the puppet sits on its horse
		w3cPuppetHorseSpawned[id] = now;
		template = (CEntityTemplate)LoadResource('horse');
		if (!template)
		{
			LogChannel('W3C', "W3C puppet horse attach failed " + IntToString(id));
			return;
		}
		tags.PushBack(W3CPuppetHorseTag(id));
		horse = (CNewNPC)theGame.CreateEntity(template,
			W3CPuppetClear(npc.GetWorldPosition(), w3cPuppetTarget[id], true), EulerAngles(0, w3cPuppetYaw[id], 0),
			true, false, false, PM_DontPersist, tags);
		if (!horse)
		{
			LogChannel('W3C', "W3C puppet horse attach failed " + IntToString(id));
			return;
		}
		w3cPuppetHorseSpawns[id] += 1;
		horse.SetImmortalityMode(AIM_Invulnerable, AIC_Default, true);
		horse.SetAttackableByPlayerPersistent(false);
		horse.SetTatgetableByPlayer(false);
		horse.SetTemporaryAttitudeGroup('friendly_to_player', AGP_Default);
		horse.GetHorseComponent().SetMountableByPlayer(false);  // horseComponent.ws: disables the horseMount interaction
		// Its own AI bolts from monsters at ~12 m/s whatever locomotion C asks (T79: wolves 10 m away); the tree vanilla
		// forces on spawned horses (temp.ws) keeps it still for our drive.
		tree = new CAIHorseDoNothingAction in horse;
		tree.OnCreated();
		horse.ForceAIBehavior(tree, BTAP_AboveEmergency2);
		horse.EnableCharacterCollisions(false);  // spawned where the puppet stands, maybe on the player (T61)
		W3CPuppetCollideOff(id);
		npc.GetMovingAgentComponent().SetGameplayRelativeMoveSpeed(0.0);
		npc.EnableCollisions(false);
		if (!npc.CreateAttachment(horse, '', W3CPuppetSeat(), EulerAngles(0, 0, 0)))
		{
			horse.Destroy();
			npc.EnableCollisions(true);
			npc.EnableCharacterCollisions(false);  // off until W3CPuppetSyncCollide
			LogChannel('W3C', "W3C puppet horse attach failed " + IntToString(id));
			return;
		}
		w3cPuppetHorse[id] = horse;
		w3cPuppetHorseFailed[id] = 0.0;
		w3cPuppetGait[id] = 0;
		w3cPuppetStuckSince[id] = 0.0;
		W3CPuppetResetSpeed(id);
		LogChannel('W3C', "W3C puppet mounted " + IntToString(id));
		W3CPuppetRiderMount(id, horse);
	}
	else if (!w3cPuppetMounted[id] && (horse || w3cPuppetRiding[id]))  // riding: its horse may be gone
	{
		W3CPuppetDropHorse(id);
		npc.TeleportWithRotation(W3CPuppetClear(npc.GetWorldPosition(), w3cPuppetTarget[id], false),
			EulerAngles(0, w3cPuppetYaw[id], 0));
		LogChannel('W3C', "W3C puppet dismounted " + IntToString(id));
	}
}

@addMethod(CR4Player)
function W3CPuppetDropHorse(id : int) : void
{
	if (!w3cPuppetHorse[id] && !w3cPuppetRiding[id])  // riding without a horse: one the engine took
		return;
	if (w3cPuppetRiding[id])
		W3CPuppetRiderDismount(id);
	if (w3cPuppets[id])
	{
		w3cPuppets[id].BreakAttachment();
		w3cPuppets[id].EnableCollisions(true);
		w3cPuppets[id].EnableCharacterCollisions(false);  // on again once clear of the player (W3CPuppetSyncCollide)
		w3cPuppetCollide[id] = false;
		w3cPuppetGait[id] = 0;
		w3cPuppetGaitTime[id] = 0.0;
		w3cPuppetStuckSince[id] = 0.0;
		W3CPuppetResetSpeed(id);
	}
	if (w3cPuppetHorse[id])
		w3cPuppetHorse[id].Destroy();
	w3cPuppetHorse[id] = NULL;
}

// Open water at pos: the static ground under it lies at least 1 m below the water level (a boat floats at the level
// - 0.2; docs/re/witcherscript-api.md, T38 and T69: water level minus a StaticTrace down). No ground within 200 m below
// the level (collision not loaded, a forged position) is not water; the trace starts 1000 m above the level. Under a bridge the first hit is the bridge: refused
// (UNKNOWN in game).
function W3CPuppetOnWater(pos : Vector) : bool
{
	var level : float;
	var top : Vector;
	var bottom : Vector;
	var hit : Vector;
	var normal : Vector;

	level = theGame.GetWorld().GetWaterLevel(pos, true);
	top = pos;
	top.Z = level + 1000.0;  // from far above, whatever height the peer reports
	bottom = pos;
	bottom.Z = level - 200.0;
	if (!theGame.GetWorld().StaticTrace(top, bottom, hit, normal))
		return false;
	return hit.Z < level - 1.0;
}

@addField(CR4Player)
var w3cPuppetBoatRefused : array<bool>;

// A boat under the puppet when the peer sails, gone when it disembarks (T54: PM_DontPersist boat at water level,
// VehicleBoat graph, puppet attached at the helm). Not while the puppet rides.
@addMethod(CR4Player)
function W3CPuppetSyncBoat(id : int, now : float) : void
{
	var npc : CNewNPC;
	var boat : W3Boat;
	var pos : Vector;
	var tags : array<name>;
	var graphs : array<name>;
	var template : CEntityTemplate;

	npc = w3cPuppets[id];
	if (!w3cPuppetSailing[id])
		w3cPuppetBoatRefused[id] = false;  // the next sailing over land is a new refusal streak, logged again
	if (w3cPuppetInBoat[id] && !w3cPuppetBoat[id])  // the engine removed the boat
	{
		W3CPuppetDropBoat(id);
		LogChannel('W3C', "W3C puppet disembarked " + IntToString(id));
		return;
	}
	if (w3cPuppetSailing[id] && !w3cPuppetMounted[id] && !w3cPuppetBoat[id] && !w3cPuppetHorse[id]
		&& (w3cPuppetBoatSpawned[id] == 0.0 || now - w3cPuppetBoatSpawned[id] > 1.0))
	{
		w3cPuppetBoatSpawned[id] = now;
		pos = w3cPuppetTarget[id];
		if (!W3CPuppetOnWater(pos))  // a sailing flag over land: the puppet stays on foot
		{
			if (!w3cPuppetBoatRefused[id])
				LogChannel('W3C', "W3C puppet boat refused " + IntToString(id) + ": no water");
			w3cPuppetBoatRefused[id] = true;
			return;
		}
		w3cPuppetBoatRefused[id] = false;
		pos.Z = theGame.GetWorld().GetWaterLevel(pos, true);
		tags.PushBack(W3CPuppetBoatTag(id));
		tags.PushBack('w3c_boat');
		template = (CEntityTemplate)LoadResource('boat');
		if (template)
			boat = (W3Boat)theGame.CreateEntity(template, pos, EulerAngles(0, w3cPuppetYaw[id], 0), true, false, false,
				PM_DontPersist, tags);
		if (!boat)
		{
			LogChannel('W3C', "W3C puppet boat failed " + IntToString(id));
			return;
		}
		// Its trigger would make a local player close by "on board" (boat.ws OnAreaEnter: walk only, no horse call, mount
		// interactions on), and nothing undoes that if the boat goes while the player is inside.
		W3CPuppetBoatTrigger(boat);
		W3CPuppetCollideOff(id);
		npc.GetMovingAgentComponent().SetGameplayRelativeMoveSpeed(0.0);
		graphs.PushBack('VehicleBoat');
		npc.ActivateBehaviorsSync(graphs);
		npc.SetBehaviorVariable('isPassenger', 0.0);
		npc.EnableCollisions(false);
		if (!npc.CreateAttachment(boat, 'seat'))
		{
			boat.Destroy();
			W3CPuppetOnFoot(npc);
			LogChannel('W3C', "W3C puppet boat failed " + IntToString(id));
			return;
		}
		w3cPuppetBoat[id] = boat;
		w3cPuppetInBoat[id] = true;
		w3cPuppetBoatTime[id] = now;
		w3cPuppetGait[id] = 0;
		w3cPuppetStuckSince[id] = 0.0;
		W3CPuppetResetSpeed(id);
		LogChannel('W3C', "W3C puppet boarded " + IntToString(id));
	}
	else if ((!w3cPuppetSailing[id] || w3cPuppetMounted[id]) && w3cPuppetBoat[id])
	{
		W3CPuppetDropBoat(id);
		npc.TeleportWithRotation(W3CPuppetClear(npc.GetWorldPosition(), w3cPuppetTarget[id], false),
			EulerAngles(0, w3cPuppetYaw[id], 0));
		LogChannel('W3C', "W3C puppet disembarked " + IntToString(id));
	}
}

// Back on foot after a boat: walking graph, character collisions off until W3CPuppetSyncCollide.
function W3CPuppetOnFoot(npc : CNewNPC) : void
{
	var graphs : array<name>;

	graphs.PushBack('Exploration');
	npc.ActivateBehaviorsSync(graphs);
	npc.EnableCollisions(true);
	npc.EnableCharacterCollisions(false);
}

@addMethod(CR4Player)
function W3CPuppetDropBoat(id : int) : void
{
	if (!w3cPuppetInBoat[id] && !w3cPuppetBoat[id])
		return;
	w3cPuppetInBoat[id] = false;
	if (w3cPuppets[id])
	{
		w3cPuppets[id].BreakAttachment();
		W3CPuppetOnFoot(w3cPuppets[id]);
		w3cPuppetCollide[id] = false;
		w3cPuppetGait[id] = 0;
		w3cPuppetGaitTime[id] = 0.0;
		w3cPuppetStuckSince[id] = 0.0;
		W3CPuppetResetSpeed(id);
	}
	if (w3cPuppetBoat[id])
		w3cPuppetBoat[id].Destroy();
	w3cPuppetBoat[id] = NULL;
}

// A boat cannot be steered by script (T54): it glides toward the peer's lead point, closing a quarter of the gap every
// 0.1 s, and turns the same way; teleported when farther than the teleport distance.
@addMethod(CR4Player)
function W3CPuppetDriveBoat(id : int, now : float) : void
{
	var boat : W3Boat;
	var pos : Vector;
	var goal : Vector;
	var k : float;
	var lead : float;
	var speed : float;

	boat = w3cPuppetBoat[id];
	W3CPuppetBoatInteractions(boat);
	pos = boat.GetWorldPosition();
	W3CPuppetMeasure(id, pos, now);
	speed = MinF(w3cPuppetSpeed[id], W3CPuppetMaxBoatSpeed());
	lead = W3CPuppetLead();
	if (now - w3cPuppetSeqTime[id] > lead)  // no new state for longer than the lead: the last known position
	{
		speed = 0.0;
		lead = 0.0;
	}
	goal = w3cPuppetTarget[id];
	if (VecLength2D(w3cPuppetVel[id]) > 0.0)  // the velocity's direction at the capped speed
		goal = goal + VecNormalize2D(w3cPuppetVel[id]) * speed * lead;
	goal.Z = theGame.GetWorld().GetWaterLevel(goal, true) - 0.2;  // where a boat floats (T54)
	k = MinF(1.0, (now - w3cPuppetBoatTime[id]) * 2.5);
	w3cPuppetBoatTime[id] = now;
	if (VecDistance2D(goal, pos) > W3CPuppetTeleportDistance() + speed)
	{
		k = 1.0;
		w3cPuppetTeleports[id] += 1;
		W3CPuppetResetSpeed(id);
	}
	boat.TeleportWithRotation(pos + (goal - pos) * k, EulerAngles(0, LerpAngleF(k, boat.GetHeading(), w3cPuppetYaw[id]), 0));
}

// Speed of the driven entity over a window of >= 0.5 s (a horse's or boat's GetVelocity reads 0, T30 and T54).
@addMethod(CR4Player)
function W3CPuppetMeasure(id : int, pos : Vector, now : float) : void
{
	if (w3cPuppetPrevTime[id] == 0.0 || now - w3cPuppetPrevTime[id] >= 0.5)
	{
		if (w3cPuppetPrevTime[id] > 0.0)
			w3cPuppetMeasured[id] = VecDistance2D(pos, w3cPuppetPrevPos[id]) / (now - w3cPuppetPrevTime[id]);
		w3cPuppetPrevPos[id] = pos;
		w3cPuppetPrevTime[id] = now;
	}
}

// The separation for the local player's body: a puppet's horse or the player's own is longer than a walker.
@addMethod(CR4Player)
function W3CPuppetRoom(horse : bool) : float
{
	return W3CPuppetSeparation(horse || IsUsingHorse(true));
}

// A point inside the local player's body moved out to its edge, on the side `from` is on (T62): the puppet stops
// beside the player instead of walking into it (a body walking into the player shoved it 0.9 m in a second). Players
// walking side by side stay that far apart. A point more than the teleport height above or below (another floor, a
// bridge) is left alone.
@addMethod(CR4Player)
function W3CPuppetClear(from : Vector, p : Vector, horse : bool) : Vector
{
	var me : Vector;
	var side : Vector;
	var r : float;

	me = GetWorldPosition();
	if (AbsF(p.Z - me.Z) > W3CPuppetTeleportHeight())
		return p;
	r = W3CPuppetRoom(horse);
	side = p - me;
	side.Z = 0.0;
	if (VecLength2D(side) >= r)
		return p;
	if (VecLength2D(side) < 0.01)  // on the centre: stay on the puppet's side
	{
		side = from - me;
		side.Z = 0.0;
		if (VecLength2D(side) < 0.01)  // all on one spot: behind the player
			side = VecFromHeading(GetHeading() + 180.0);
	}
	side = VecNormalize2D(side) * r;
	return Vector(me.X + side.X, me.Y + side.Y, p.Z, 1.0);
}

// Character collisions off on the puppet and its horse, before a teleport or a change of the driven body.
@addMethod(CR4Player)
function W3CPuppetCollideOff(id : int) : void
{
	if (w3cPuppets[id])
		w3cPuppets[id].EnableCharacterCollisions(false);
	if (w3cPuppetHorse[id])
		w3cPuppetHorse[id].EnableCharacterCollisions(false);
	w3cPuppetCollide[id] = false;
}

// The driven body blocks the local player (T61, T62) while it stands, or moves more than 1 m clear of the player's body:
// one that starts moving beside the player swings into it on its first steps and shoved it 0.75 m, so it loses its
// collisions until it is clear again. Never switched on inside the player's body. Not in a boat: the seated puppet has
// no collisions at all. Local and visual only: no hit is decided from it (CLAUDE.md, rule 6).
@addMethod(CR4Player)
function W3CPuppetSyncCollide(id : int) : void
{
	var body : CNewNPC;
	var horse : bool;
	var d : float;
	var room : float;

	if (w3cPuppetBoat[id] || !w3cPuppets[id])
		return;
	body = w3cPuppets[id];
	horse = false;
	if (w3cPuppetHorse[id])
	{
		body = w3cPuppetHorse[id];
		horse = true;
	}
	d = VecDistance2D(body.GetWorldPosition(), GetWorldPosition());
	room = W3CPuppetRoom(horse);
	if (w3cPuppetCollide[id])
	{
		if (!w3cPuppetStill[id] && d < room + 1.0)
			W3CPuppetCollideOff(id);
		return;
	}
	// W3CPuppetClear leaves the body right at the separation distance: 0.1 m of slack, still clear of the 0.98 m contact
	if (d < room - 0.1 || (!w3cPuppetStill[id] && d < room + 1.0))
		return;
	body.EnableCharacterCollisions(true);
	w3cPuppetCollide[id] = true;
}

// Starts a new speed window: after a teleport or a change of the driven entity the old position says nothing.
@addMethod(CR4Player)
function W3CPuppetResetSpeed(id : int) : void
{
	w3cPuppetPrevTime[id] = 0.0;
	w3cPuppetMeasured[id] = 0.0;
}

// Default item of a look slot until the peer's look arrives (T19a spike, VERIFIED): the Geralt NPC spawns bald and
// bare-chested.
function W3CPuppetDefaultItem(slot : int) : name
{
	switch (slot)
	{
		case 0:
			return 'Starting Armor';
		case 1:
			return 'Starting Pants';
		case 2:
			return 'Starting Boots';
		case 3:
			return 'Starting Gloves';
		case 6:
			return 'Half With Tail Hairstyle';
		default:
			return '';
	}
}

// Puts an item on the puppet in place of the one it wears in that slot (T48: no respawn needed).
@addMethod(CR4Player)
function W3CPuppetWear(id : int, slot : int, item : name) : void
{
	var old : name;

	old = w3cPuppetWorn[id * 9 + slot];
	if (item == old)
		return;
	w3cPuppetWorn[id * 9 + slot] = item;
	if (slot == 4 || slot == 5)
		w3cPuppetSwordShown[id] = -1;  // a new sword goes on the back: in hand again if drawn
	W3CPuppetWearOn(w3cPuppets[id], old, item);
	W3CPuppetWearOn(w3cPuppetRider[id], W3CPuppetRiderItem(slot, old), W3CPuppetRiderItem(slot, item));
	W3CPuppetRiderSight(id);  // the new item on the hidden one hides too (horse_rider changes the look while riding)
}

// Shows the rider or the puppet, whichever stands for the peer now, and hides the other with its items; the drawn sword
// goes to the one shown (W3CPuppetSyncSword).
@addMethod(CR4Player)
function W3CPuppetRiderSight(id : int) : void
{
	w3cPuppetSwordShown[id] = -1;
	if (w3cPuppetRider[id])
		w3cPuppetRider[id].SetHideInGame(!w3cPuppetRiding[id]);
	if (w3cPuppets[id])
		w3cPuppets[id].SetHideInGame(w3cPuppetRiding[id]);
}

function W3CPuppetWearOn(npc : CNewNPC, old : name, item : name) : void
{
	var inv : CInventoryComponent;
	var ids : array<SItemUniqueId>;

	if (!npc)
		return;
	inv = npc.GetInventory();
	if (old != '')
	{
		ids = inv.GetItemsByName(old);
		if (ids.Size() > 0)  // one: another slot may hold an item of the same name
		{
			inv.UnmountItem(ids[0], true);
			inv.RemoveItem(ids[0], 1);
		}
	}
	if (item == '')
		return;
	ids = inv.AddAnItem(item, 1);  // an unknown name adds nothing
	if (ids.Size() > 0)
		inv.MountItem(ids[0]);
}

// The drawn sword in the puppet's hand, the other ones on its back (83e): the item of look slot 4 (steel) or 5 (silver)
// goes to the hand with MountItem(id, true), as a mob's weapon (w3c_mob.ws); back with MountItem(id, false), and if it
// is still held, unmounted and mounted again. Only when the wanted sword changes, the look changes it, or the puppet no
// longer holds it (its AI may sheathe it), at most once a second; a sword the look has not brought yet waits for it.
// On the horse it is the rider's (the hidden puppet keeps what it held).
@addMethod(CR4Player)
function W3CPuppetSyncSword(id : int, now : float) : void
{
	var inv : CInventoryComponent;
	var ids : array<SItemUniqueId>;
	var slot : int;
	var hand : bool;

	if (w3cPuppetSword[id] == w3cPuppetSwordShown[id] && w3cPuppetSword[id] == 0)
		return;
	inv = w3cPuppets[id].GetInventory();
	if (w3cPuppetRiding[id])  // the rider stands for the peer on its horse (T332)
		inv = w3cPuppetRider[id].GetInventory();
	if (w3cPuppetSword[id] == w3cPuppetSwordShown[id])
	{
		ids = inv.GetItemsByName(w3cPuppetWorn[id * 9 + 3 + w3cPuppetSword[id]]);
		if (ids.Size() > 0 && inv.IsItemHeld(ids[0]))
			return;
	}
	if (w3cPuppetSwordAt[id] > 0.0 && now - w3cPuppetSwordAt[id] < 1.0)
		return;
	w3cPuppetSwordAt[id] = now;
	for (slot = 4; slot <= 5; slot += 1)
	{
		hand = w3cPuppetSword[id] == slot - 3;
		ids.Clear();
		if (w3cPuppetWorn[id * 9 + slot] != '')
			ids = inv.GetItemsByName(w3cPuppetWorn[id * 9 + slot]);
		if (ids.Size() == 0)
		{
			if (hand)
				return;  // not in the look yet: tried again later
			continue;
		}
		if (hand && !inv.IsItemHeld(ids[0]))
			inv.MountItem(ids[0], true);
		else if (!hand && inv.IsItemHeld(ids[0]))
		{
			inv.MountItem(ids[0], false);
			if (inv.IsItemHeld(ids[0]))
			{
				inv.UnmountItem(ids[0], false);
				inv.MountItem(ids[0]);
			}
		}
	}
	w3cPuppetSwordShown[id] = w3cPuppetSword[id];
	LogChannel('W3C', "W3C puppet sword " + IntToString(id) + " " + IntToString(w3cPuppetSword[id]));
}

// What the rider wears for a look slot: the peer's item, or for an empty armour, trousers, boots or gloves slot Geralt's
// bare body part (the game's own items tagged Body, gameplay/items/_technical_items_defs.xml). geralt_npc shows its own
// body where it wears nothing; the rider's own meshes are a guard's and hidden (horse_look), so it would show nothing.
function W3CPuppetRiderItem(slot : int, item : name) : name
{
	if (item != '')
		return item;
	switch (slot)
	{
		case 0:
			return 'Body torso 01';
		case 1:
			return 'Body underwear 01';  // Body legs 01 is bare (VERIFIED by screenshot)
		case 2:
			return 'Body feet 01';
		case 3:
			return 'Body palms 01';
		default:
			return '';
	}
}

// The rider's face: the look has no head slot, and the puppet shows geralt_npc's own (Geralt's heads are head_0..,
// questGeraltHeadCondition.ws:69).
function W3CPuppetRiderHead() : name
{
	return 'head_0';
}

// The riders' tag: not the puppet's (its map pin and tests look it up) nor the horse's (ghost_transitions checks no horse
// is left), for W3CPuppetDestroyOrphans.
function W3CPuppetRiderTag() : name
{
	return 'w3c_rider';
}

// Spawns the puppet's rider, hidden (horse_look: the template is a hostile guard), in place of a rider left from an
// earlier puppet of this id (one the engine destroyed).
@addMethod(CR4Player)
function W3CPuppetRiderSpawn(id : int, pos : Vector) : void
{
	var template : CEntityTemplate;
	var rider : CNewNPC;
	var tags : array<name>;
	var ids : array<SItemUniqueId>;

	W3CPuppetRiderGone(id);
	template = (CEntityTemplate)LoadResource('rider');
	tags.PushBack(W3CPuppetRiderTag());
	if (template)
		rider = (CNewNPC)theGame.CreateEntity(template, pos, EulerAngles(0, W3C_Peer(id, 3), 0), true, false, false,
			PM_DontPersist, tags);
	if (!rider)
	{
		LogChannel('W3C', "W3C puppet rider failed " + IntToString(id));
		return;
	}
	rider.SetHideInGame(true);
	W3CPuppetNeutralise(rider);
	W3CPuppetStopAI(rider);
	rider.EnableCollisions(false);
	ids = rider.GetInventory().AddAnItem(W3CPuppetRiderHead(), 1);
	if (ids.Size() > 0)
		rider.GetInventory().MountItem(ids[0]);
	w3cPuppetRider[id] = rider;
}

// Seats the rider on the puppet's horse as vanilla seats an NPC rider (btBaseRidingManager.ws:51-104; the variables and
// InstantMount without the test check as in horse_seat), then shows it in place of the puppet. Its template's own items
// (the guard's weapon) go and its own meshes hide: they draw over the peer's (horse_look).
@addMethod(CR4Player)
function W3CPuppetRiderMount(id : int, horse : CNewNPC) : void
{
	var rider : CNewNPC;
	var inv : CInventoryComponent;
	var ids : array<SItemUniqueId>;
	var meshes : array<CComponent>;
	var graphs : array<name>;
	var item : name;
	var keep : bool;
	var i, slot : int;

	rider = w3cPuppetRider[id];
	if (!rider)
		return;
	inv = rider.GetInventory();
	inv.GetAllItems(ids);
	for (i = 0; i < ids.Size(); i += 1)
	{
		item = inv.GetItemName(ids[i]);
		keep = item == W3CPuppetRiderHead();
		for (slot = 0; slot < 9; slot += 1)
			keep = keep || item == W3CPuppetRiderItem(slot, w3cPuppetWorn[id * 9 + slot]);
		if (!keep)
			inv.RemoveItem(ids[i], inv.GetItemQuantity(ids[i]));
	}
	graphs.PushBack('VehicleHorse');
	rider.EnableCollisions(false);
	// Any step failing leaves it hidden and the puppet standing on the horse in sight, as before riders.
	if (!rider.ActivateBehaviorsSync(graphs) || !rider.CreateAttachment(horse, '', Vector(0, 0, 0), EulerAngles(0, 0, 0)))
	{
		LogChannel('W3C', "W3C puppet rider seat failed " + IntToString(id));
		return;
	}
	rider.SetBehaviorVariable('MountType', 0);
	rider.SetBehaviorVariable('isPassenger', 0);
	rider.SetBehaviorVariable('rider', 1);
	rider.SetBehaviorVariable('isCart', 0);
	if (!rider.RaiseForceEventWithoutTestCheck('InstantMount'))
	{
		rider.BreakAttachment();
		LogChannel('W3C', "W3C puppet rider seat failed " + IntToString(id));
		return;
	}
	w3cPuppetRiding[id] = true;
	W3CPuppetRiderSight(id);
	meshes = rider.GetComponentsByClassName('CDrawableComponent');  // after the show: it may make them visible again
	for (i = 0; i < meshes.Size(); i += 1)
		((CDrawableComponent)meshes[i]).SetVisible(false);
	LogChannel('W3C', "W3C puppet rider seated " + IntToString(id));
}

@addMethod(CR4Player)
function W3CPuppetRiderGone(id : int) : void
{
	if (w3cPuppetRider[id])
		w3cPuppetRider[id].Destroy();
	w3cPuppetRider[id] = NULL;
	w3cPuppetRiding[id] = false;
}

// Off the horse: the rider hides where it is and the puppet shows again.
@addMethod(CR4Player)
function W3CPuppetRiderDismount(id : int) : void
{
	if (w3cPuppetRider[id])
		w3cPuppetRider[id].BreakAttachment();
	w3cPuppetRiding[id] = false;
	W3CPuppetRiderSight(id);
}

@addMethod(CR4Player)
function W3CPuppetDress(id : int) : void
{
	var slot : int;

	w3cPuppetLookVer[id] = 0;
	for (slot = 0; slot < 9; slot += 1)
	{
		w3cPuppetWorn[id * 9 + slot] = '';
		W3CPuppetWear(id, slot, W3CPuppetDefaultItem(slot));
	}
}

// The peer's look, once all of it arrived and whenever it changes. An item the game does not know (AddAnItem adds
// nothing) is not retried: the same name fails again.
@addMethod(CR4Player)
function W3CPuppetLook(id : int, now : float) : void
{
	var look : int;
	var slot : int;

	look = W3C_PeerLook(id);
	if (look == 0 || look == w3cPuppetLookVer[id] || (w3cPuppetLookVer[id] != 0 && now - w3cPuppetLookTime[id] < 1.0))
		return;
	w3cPuppetLookVer[id] = look;
	w3cPuppetLookTime[id] = now;
	for (slot = 0; slot < 9; slot += 1)
		W3CPuppetWear(id, slot, W3C_PeerItem(id, slot));
	LogChannel('W3C', "W3C puppet look " + IntToString(id));
}

// Every frame: teleport when far, stand when arrived, slide after a peer faster than a sprint, else walk, run or sprint
// toward the target (locomotion C, VERIFIED T19a and T28). A mounted puppet's horse is driven the same way (T30).
@addMethod(CR4Player)
function W3CPuppetDrive(id : int, now : float) : void
{
	var npc : CNewNPC;
	var mac : CMovingAgentComponent;
	var pos : Vector;
	var delta : Vector;
	var dist : float;
	var mps : float;
	var moving : float;
	var speed : float;
	var lead : float;
	var rel : float;
	var gait : int;
	var sprint : bool;
	var horse : bool;
	var afloat : bool;
	var target : Vector;
	var me : Vector;
	var dt : float;
	var heading : float;

	if (w3cPuppetBoat[id])
	{
		W3CPuppetDriveBoat(id, now);
		return;
	}
	npc = w3cPuppets[id];
	horse = false;
	if (w3cPuppetHorse[id])  // an array element cannot be compared with NULL (section 1.7)
	{
		horse = true;
		npc = w3cPuppetHorse[id];
	}
	pos = npc.GetWorldPosition();
	W3CPuppetMeasure(id, pos, now);
	w3cPuppetStill[id] = false;
	target = W3CPuppetClear(pos, w3cPuppetTarget[id], horse);
	delta = target - pos;
	dist = VecLength2D(delta);
	// The peer stands where the local player is (its own game blocks it at our puppet, or it lags): a puppet already
	// clear of the player's body and close to it waits beside it (one inside first walks out to the edge). Chasing the
	// edge point round the player's body cuts chords into it (0.75 m push, T62).
	me = GetWorldPosition();
	if (AbsF(w3cPuppetTarget[id].Z - me.Z) <= W3CPuppetTeleportHeight() && AbsF(pos.Z - me.Z) <= W3CPuppetTeleportHeight()
		&& VecDistance2D(w3cPuppetTarget[id], me) < W3CPuppetRoom(horse)
		&& VecDistance2D(pos, me) >= W3CPuppetRoom(horse) - 0.1 && VecDistance2D(pos, me) < W3CPuppetRoom(horse) + 0.6)
	{
		w3cPuppetStuckSince[id] = 0.0;
		w3cPuppetStill[id] = true;
		mac = npc.GetMovingAgentComponent();
		mac.SetGameplayRelativeMoveSpeed(0.0);
		mac.SetGameplayMoveDirection(w3cPuppetYaw[id]);
		if (!horse)
			W3CPuppetFace(id, mac, w3cPuppetYaw[id], now);
		return;
	}
	// Water holds a swimming puppet's height (a diving peer is deeper); one still on a ledge above the water is not afloat.
	afloat = w3cPuppetSwimSet[id] && pos.Z < theGame.GetWorld().GetWaterLevel(pos, true);
	mac = npc.GetMovingAgentComponent();
	moving = VecLength2D(mac.GetVelocity());
	if (horse)
		moving = w3cPuppetMeasured[id];
	// No new state for longer than the lead: walk to the last known position instead of past it.
	speed = w3cPuppetSpeed[id];
	lead = W3CPuppetLead();
	if (now - w3cPuppetSeqTime[id] > lead)
	{
		speed = 0.0;
		lead = 0.0;
	}
	dt = 0.0;  // since the previous drive call
	if (w3cPuppetGaitTime[id] > 0.0)
	{
		dt = ClampF(now - w3cPuppetGaitTime[id], 0.0, 0.2);
		w3cPuppetGaitSpeed[id] += (MinF(speed, W3CPuppetMaxFootSpeed()) - w3cPuppetGaitSpeed[id])
			* ClampF((now - w3cPuppetGaitTime[id]) / 0.3, 0.0, 1.0);
	}
	else
		w3cPuppetGaitSpeed[id] = MinF(speed, W3CPuppetMaxFootSpeed());
	w3cPuppetGaitTime[id] = now;
	// Blocked (walls stop locomotion C, T19a): no ground speed while still away from the target, or on foot while the peer
	// moves at a walk or faster (a sprinting peer ran past a puppet stopped on a slope and restarted the count, T72).
	if ((dist < W3CPuppetStuckDistance() && (horse || speed < 1.0)) || moving > W3CPuppetStuckSpeed())
		w3cPuppetStuckSince[id] = 0.0;
	else if (w3cPuppetStuckSince[id] == 0.0)
		w3cPuppetStuckSince[id] = now;
	if (dist > W3CPuppetTeleportDistance() + MinF(MaxF(speed, mac.GetSpeed()), W3CPuppetMaxFootSpeed())
		|| (!afloat && AbsF(delta.Z) > W3CPuppetTeleportHeight())
		|| (w3cPuppetStuckSince[id] > 0.0 && now - w3cPuppetStuckSince[id] > W3CPuppetStuckTime()))
	{
		w3cPuppetStuckSince[id] = 0.0;
		w3cPuppetGait[id] = 0;  // set the move type again after a teleport
		w3cPuppetTeleports[id] += 1;
		W3CPuppetResetSpeed(id);
		W3CPuppetCollideOff(id);
		mac.SetGameplayRelativeMoveSpeed(0.0);
		npc.TeleportWithRotation(target, EulerAngles(0, w3cPuppetYaw[id], 0));
		if (w3cPuppetSwimSet[id])  // whether a teleport keeps the swimming state is UNKNOWN: apply it again
			((CMovingPhysicalAgentComponent)mac).SetSwimming(true);
		return;
	}
	if (dist < W3CPuppetIdleDistance() && speed < W3CPuppetIdleSpeed())
	{
		w3cPuppetStill[id] = true;
		mac.SetGameplayRelativeMoveSpeed(0.0);
		mac.SetGameplayMoveDirection(w3cPuppetYaw[id]);
		if (!horse)
			W3CPuppetFace(id, mac, w3cPuppetYaw[id], now);
		return;
	}
	if (!horse && speed > W3CPuppetMaxFootSpeed())  // a horse keeps its gallop and the distance teleport
	{
		w3cPuppetGait[id] = 0;
		w3cPuppetStuckSince[id] = 0.0;
		w3cPuppetTeleports[id] += 1;
		W3CPuppetCollideOff(id);
		mac.SetGameplayRelativeMoveSpeed(0.0);
		npc.TeleportWithRotation(target, EulerAngles(0, w3cPuppetYaw[id], 0));
		if (w3cPuppetSwimSet[id])  // whether a teleport keeps the swimming state is UNKNOWN: apply it again
			((CMovingPhysicalAgentComponent)mac).SetSwimming(true);
		return;
	}
	// Steer at where the peer will be shortly (pure pursuit cuts corners and lags on curves).
	delta = W3CPuppetClear(pos, w3cPuppetTarget[id] + w3cPuppetVel[id] * lead, horse) - npc.GetWorldPosition();
	mps = MaxF(speed, VecLength2D(delta));
	heading = w3cPuppetYaw[id];  // on the lead point: VecHeading of a zero vector is north
	if (VecLength2D(delta) >= 0.05)
		heading = VecHeading(delta);
	mac.SetGameplayMoveDirection(heading);
	if (!horse)
		W3CPuppetFace(id, mac, heading, now);
	if (horse)  // the horse's own gaits follow its relative speed (T30)
	{
		// Locomotion C never turns a riderless horse: it walks on in the heading of its last teleport (T74 spike).
		mac.AddCustomDelta(Vector(0, 0, 0, 0), EulerAngles(0, ClampF(AngleDistance(heading, npc.GetHeading()),
			-W3CPuppetHorseTurnRate() * dt, W3CPuppetHorseTurnRate() * dt), 0));
		// Catch up gently: T31 saw a galloping horse overshoot curves (before T74 it never turned; turning at a gallop is
		// unmeasured), the teleport fallback covers larger gaps.
		mac.SetGameplayRelativeMoveSpeed(W3CPuppetHorseRelativeSpeed(MinF(mps, speed * 1.5 + 1.0)));
		return;
	}
	sprint = w3cPuppetGaitSpeed[id] > W3CPuppetSprintFrom()
		|| (w3cPuppetGait[id] == 3 && w3cPuppetGaitSpeed[id] > W3CPuppetSprintUntil());
	if (sprint)  // above the run's 5.38 m/s: MT_Sprint, also through a noisy sample
		mps = MaxF(mps, w3cPuppetGaitSpeed[id]);
	rel = W3CPuppetRelativeSpeed(mps);
	gait = W3CPuppetGaitFor(rel);
	if (gait == 3 && !sprint)
	{
		gait = 2;  // the peer does not sprint: catch up at the top of the run (rel 3, 5.38 m/s)
		rel = MinF(rel, 3.0);
	}
	W3CPuppetSetGait(id, mac, gait);
	mac.SetGameplayRelativeMoveSpeed(rel);
}

// The move type only on a change (T28: MT_Run/MT_Sprint let the relative speed reach the run and sprint cycles).
@addMethod(CR4Player)
function W3CPuppetSetGait(id : int, mac : CMovingAgentComponent, gait : int) : void
{
	if (gait == w3cPuppetGait[id])
		return;
	w3cPuppetGait[id] = gait;
	if (gait == 3)
		mac.SetMoveType(MT_Sprint);
	else if (gait == 2)
		mac.SetMoveType(MT_Run);
	else
		mac.SetMoveType(MT_Walk);
}

// Move type last set on a live puppet (read by the ghost scenarios), 0 without one or before its first step.
@addMethod(CR4Player)
function W3CPuppetGait(id : int) : int
{
	if (!W3CPuppetUp(id))
		return 0;
	return w3cPuppetGait[id];
}

@addMethod(CR4Player)
function W3CPuppetSpawn(id : int, now : float) : void
{
	var template : CEntityTemplate;
	var tags : array<name>;
	var pos : Vector;
	var module : CR4HudModuleOneliners;

	// No HUD yet (loading screen): spawn on a later state, so the puppet gets its name.
	module = W3CPuppetOneliners();
	if (!module)
		return;
	template = (CEntityTemplate)LoadResource("characters\npc_entities\main_npc\geralt_npc.w2ent", true);
	if (!template)
		return;
	tags.PushBack(W3CPuppetTag(id));
	pos = Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
	// spawned clear of the local player's body (a peer arriving on the same signpost): its collisions come on there
	w3cPuppets[id] = (CNewNPC)theGame.CreateEntity(template, W3CPuppetClear(pos, pos, false),
		EulerAngles(0, W3C_Peer(id, 3), 0), true, false, false, PM_DontPersist, tags);
	if (!w3cPuppets[id])
		return;
	w3cPuppetTarget[id] = pos;  // no lead velocity from a previous puppet's last state
	w3cPuppetClock[id] = 0.0;  // the id may be another player now
	if (w3cPuppetHealth.Size() > id)
	{
		w3cPuppetHealth[id] = -1;  // a new puppet takes the peer's health at once
		w3cPuppetHealthLogged[id] = false;
	}
	W3CPuppetActionReset(id);  // T124: the first STATE's action is from before the puppet
	w3cPuppetClockDist[id] = 0.0;
	w3cPuppetClockSent[id] = 0.0;
	w3cPuppetStoreTime[id] = 0.0;
	W3CPuppetNeutralise(w3cPuppets[id]);
	W3CPuppetStopAI(w3cPuppets[id]);
	w3cPuppetFaceAt[id] = 0.0;
	w3cPuppetCollide[id] = false;  // W3CPuppetNeutralise switched them off: it may stand on the player
	W3CPuppetRiderSpawn(id, W3CPuppetClear(pos, pos, false));
	W3CPuppetDress(id);
	W3CPuppetStoreTarget(id, now);
	w3cPuppetGait[id] = 0;
	w3cPuppetGaitTime[id] = 0.0;
	w3cPuppetStuckSince[id] = 0.0;
	W3CPuppetResetSpeed(id);
	w3cPuppetTeleports[id] = 0;
	w3cPuppetHorseFailed[id] = 0.0;
	w3cPuppetSwimSet[id] = false;  // a new NPC
	module.OnCreateOneliner(w3cPuppets[id], "Player " + IntToString(id), W3CPuppetOnelinerId(id));
	LogChannel('W3C', "W3C puppet up " + IntToString(id));
}

@addMethod(CR4Player)
function W3CPuppetDespawn(id : int) : void
{
	var module : CR4HudModuleOneliners;

	module = W3CPuppetOneliners();
	if (module)
		module.OnRemoveOneliner(W3CPuppetOnelinerId(id));
	if (w3cPuppetHealth.Size() > id)
		w3cPuppetHealth[id] = -1;
	W3CPuppetPinOff(id);
	W3CPuppetDropHorse(id);
	W3CPuppetDropBoat(id);
	w3cPuppetBoatRefused[id] = false;  // the next puppet of this id logs its own refusal
	W3CPuppetRiderGone(id);
	if (w3cPuppets[id])
		w3cPuppets[id].Destroy();
	w3cPuppets[id] = NULL;
	LogChannel('W3C', "W3C puppet gone " + IntToString(id));
}

// A peer changed area: tell the player when it left ours or came into it. Changes between two other areas are silent.
@addMethod(CR4Player)
function W3CPuppetAreaNotice(id : int, from : int, to : int, area : int) : void
{
	var text : string;
	var where : string;

	if (from == area && to != area)
	{
		where = W3CAreaDisplayName(to);
		LogChannel('W3C', "W3C peer left " + IntToString(id) + " " + IntToString(to) + " \"" + where + "\"");
		if (where == "")
			text = "Player " + IntToString(id) + " left the area";  // no world map name for that area
		else
			text = "Player " + IntToString(id) + " left for " + where;
	}
	else if (to == area && from != area)
	{
		LogChannel('W3C', "W3C peer arrived " + IntToString(id));
		text = "Player " + IntToString(id) + " is here";
	}
	else
		return;
	theGame.GetGuiManager().ShowNotification(text);
}

// T156: who is in the session, wherever they are, and a hint when nobody else is: two players with different codes or
// relays each sit alone in a session of their own, and nothing else would tell them. On the game object: a load does not
// announce the peers again.
@addField(CR4Game)
var w3cPeerShown : array<bool>;

@addField(CR4Game)
var w3cPeerGoneSince : array<float>;  // engine time a shown peer went quiet, 0 = not quiet

@addField(CR4Game)
var w3cAloneSince : float;

@addField(CR4Game)
var w3cAloneShown : bool;

@addField(CR4Game)
var w3cPeerLeftNotices : int;  // "left the session" notices shown (read by ghost_leave)

function W3CNetAloneTime() : float
{
	return 60.0;
}

// Peer id was announced and has not left (W3CPeerNotice).
@addMethod(CR4Game)
function W3CPeerKnown(id : int) : bool
{
	return w3cPeerShown.Size() == 6 && w3cPeerShown[id];
}

// Peer id was announced, is quiet now (no STATE), and has not been quiet W3CPeerGoneTime yet.
@addMethod(CR4Game)
function W3CPeerQuiet(id : int) : bool
{
	return W3CPeerKnown(id) && W3C_PeerSeq(id) == 0;
}

// A shown peer quiet this long left (a load or fast travel keeps it quiet longer than the plugin's 10 s peer timeout).
function W3CPeerGoneTime() : float
{
	return 30.0;
}

// The world authority (W3CWorldAuthority: monsters, time and weather) the player was last told of, 0 = we or none.
@addField(CR4Game)
var w3cLeadShown : int;

@addField(CR4Game)
var w3cLeadNotices : int;  // "you lead" / "Player m leads" notices shown (read by host_leave)

// The authority left (no STATE, or its LEAVE): the next player by id leads the world now, and its packs went back to
// each player's own game (W3CMobTick) at once. Said once W3CPeerNotice said it left (W3CPeerGoneTime: a loading screen
// is not leaving, and its lead comes back unsaid); one moving to another world keeps the lead.
@addMethod(CR4Game)
function W3CLeadNotice() : void
{
	var lead : int;
	var top : int;
	var i : int;
	var text : string;

	if (W3C_Status() != 2 || W3C_PlayerId() == 0)
	{
		w3cLeadShown = 0;
		return;
	}
	if (IsLoadingScreenVideoPlaying() || !GetHud() || w3cPeerShown.Size() != 6)
		return;  // W3CPeerNotice sizes it, earlier in the same tick
	lead = W3CWorldAuthority();
	if (lead == w3cLeadShown || (lead != 0 && !w3cPeerShown[lead]))
		return;  // the same, or a peer W3CPeerNotice has not announced yet
	top = lead;
	if (top == 0)
		top = W3C_PlayerId();
	for (i = 1; i <= 5; i += 1)
		if ((i < top || i == w3cLeadShown) && w3cPeerShown[i] && W3C_PeerSeq(i) == 0)
			return;  // the old lead or a peer before the new one is quiet, not yet gone: the lead may go back to it
	if (w3cLeadShown != 0 && W3C_PeerSeq(w3cLeadShown) == 0)
	{
		if (lead == 0)
			text = "Co-op: you lead the world now (monsters, time and weather)";
		else
			text = "Co-op: Player " + IntToString(lead) + " leads the world now";
		LogChannel('W3C', "W3C lead from " + IntToString(w3cLeadShown) + " to " + IntToString(lead));
		GetGuiManager().ShowNotification(text);
		w3cLeadNotices += 1;
	}
	w3cLeadShown = lead;
}

// A session switch (W3CNetNoticeReset) starts anew, so does our own id (we may take a former peer's): nothing is said.
@addMethod(CR4Game)
function W3CPeerNoticeReset(id : int) : void
{
	if (w3cPeerShown.Size() != 6)
	{
		w3cPeerShown.Resize(6);
		w3cPeerGoneSince.Resize(6);
	}
	if (id > 0)
	{
		w3cPeerShown[id] = false;
		w3cPeerGoneSince[id] = 0.0;
		if (w3cLeadShown >= id)
			w3cLeadShown = 0;  // a lead has a lower id than ours: with our new id, nobody left
		return;
	}
	for (id = 1; id <= 5; id += 1)
	{
		w3cPeerShown[id] = false;
		w3cPeerGoneSince[id] = 0.0;
	}
	w3cLeadShown = 0;
	w3cAloneSince = 0.0;
	w3cAloneShown = false;
}

// The peer's presence (its PeerSeq is not 0) against what the player was told; called for each peer after its update.
@addMethod(CR4Game)
function W3CPeerNotice(id : int, present : bool, area : int) : void
{
	var text : string;
	var where : string;
	var peerArea : int;

	if (w3cPeerShown.Size() != 6)
	{
		w3cPeerShown.Resize(6);
		w3cPeerGoneSince.Resize(6);
	}
	if (W3C_Status() != 2 || W3C_PlayerId() == 0)  // offline or re-joining: peers we lose say nothing
	{
		w3cPeerShown[id] = false;
		w3cPeerGoneSince[id] = 0.0;
		w3cAloneSince = 0.0;
		w3cAloneShown = false;
		return;
	}
	if (IsLoadingScreenVideoPlaying() || !GetHud())
		return;
	if (present == w3cPeerShown[id])
	{
		w3cPeerGoneSince[id] = 0.0;  // back within W3CPeerGoneTime(): nothing said
		return;
	}
	if (!present && w3cPeerGoneSince[id] == 0.0)
		w3cPeerGoneSince[id] = GetEngineTimeAsSeconds();
	if (!present && GetEngineTimeAsSeconds() - w3cPeerGoneSince[id] < W3CPeerGoneTime())
		return;  // its loading screen (no STATE for longer than the peer timeout) is not leaving
	w3cPeerGoneSince[id] = 0.0;
	w3cPeerShown[id] = present;
	if (present)
	{
		LogChannel('W3C', "W3C peer in session " + IntToString(id));
		text = "Player " + IntToString(id) + " is in the session";
		peerArea = (int)W3C_Peer(id, 5);
		where = W3CAreaDisplayName(peerArea);
		if (peerArea != 0 && peerArea != area && where != "")
			text += ", in " + where;
	}
	else
	{
		LogChannel('W3C', "W3C peer left session " + IntToString(id));
		text = "Player " + IntToString(id) + " left the session";
		w3cPeerLeftNotices += 1;
	}
	GetGuiManager().ShowNotification(text);  // not in w3cNetNotices: those count status notices (tests)
}

// After every peer's W3CPeerNotice: the hint once a minute alone in a session since we joined it.
@addMethod(CR4Game)
function W3CAloneNotice(anyone : bool) : void
{
	if (W3C_Status() != 2 || W3C_PlayerId() == 0 || IsLoadingScreenVideoPlaying() || !GetHud())
		return;  // W3CPeerNotice reset it
	if (anyone)
		w3cAloneSince = -1.0;  // someone is or was here since we joined: no hint
	else if (w3cAloneSince == 0.0)
		w3cAloneSince = GetEngineTimeAsSeconds();
	else if (w3cAloneSince > 0.0 && !w3cAloneShown && GetEngineTimeAsSeconds() - w3cAloneSince > W3CNetAloneTime())
	{
		w3cAloneShown = true;
		LogChannel('W3C', "W3C alone in session");
		GetGuiManager().ShowNotification("Co-op: nobody else in this session yet. Everyone needs the same code and relay");
	}
}

// One peer per call; W3C_PeerSeq first, the W3C_Peer fields read its snapshot.
@addMethod(CR4Player)
function W3CPuppetUpdate(id : int, area : int, now : float) : void
{
	var seq : int;
	var peerArea : int;
	var inOurArea : bool;

	seq = W3C_PeerSeq(id);
	if (seq == 0)
		w3cPuppetArea[id] = -1;  // gone from the session: whoever takes its id next starts anew (no "left for")
	peerArea = (int)W3C_Peer(id, 5);
	inOurArea = seq != 0 && peerArea != 0 && peerArea == area;
	if (seq != 0 && peerArea != 0 && peerArea != w3cPuppetArea[id] && area != 0 && !theGame.IsLoadingScreenVideoPlaying()
		&& theGame.GetHud())
	{
		if (w3cPuppetArea[id] != -1)
			W3CPuppetAreaNotice(id, w3cPuppetArea[id], peerArea, area);
		w3cPuppetArea[id] = peerArea;
	}
	if (seq != w3cPuppetSeq[id])
	{
		theGame.W3CDuelNotePeer(id, seq != 0);  // the referee notes a melee swing, puppet or not (w3c_duel.ws)
		w3cPuppetSeq[id] = seq;
		if (seq != 0)
			w3cPuppetSeqTime[id] = now;
		if (inOurArea && !w3cPuppets[id])
			W3CPuppetSpawn(id, now);
		else if (inOurArea)
			W3CPuppetStoreTarget(id, now);
	}
	if (w3cPuppets[id] && (!inOurArea || now - w3cPuppetSeqTime[id] > W3CPuppetTimeout()))
		W3CPuppetDespawn(id);
	if (!w3cPuppets[id])  // the puppet went another way (destroyed by the engine): no riderless horse or boat left
	{
		W3CPuppetDropHorse(id);
		W3CPuppetDropBoat(id);
		W3CPuppetRiderGone(id);
	}
	// the engine took the rider (the puppet stands on the horse again) or the horse (it shows until a new one seats it)
	if (w3cPuppetRiding[id] && (!w3cPuppetRider[id] || !w3cPuppetHorse[id]))
	{
		w3cPuppetRiding[id] = false;
		W3CPuppetRiderSight(id);
	}
	if (w3cPuppets[id])
	{
		W3CPuppetSyncHorse(id, now);
		W3CPuppetSyncBoat(id, now);
		W3CPuppetSyncSwim(id);
		W3CPuppetLook(id, now);
		W3CPuppetSyncSword(id, now);
		W3CPuppetDrive(id, now);
		W3CPuppetSyncCollide(id);
	}
}

// A new player object starts with empty arrays; puppets an earlier player object spawned (for example
// before a player replacer swap) would stay frozen in the world.
@addMethod(CR4Player)
function W3CPuppetDestroyOrphans() : void
{
	var entities : array<CEntity>;
	var horses : array<CEntity>;
	var module : CR4HudModuleOneliners;
	var id, i : int;

	module = W3CPuppetOneliners();
	for (id = 1; id <= 5; id += 1)
	{
		W3CPuppetPinOff(id);  // a save made while a peer was here keeps its pin
		entities.Clear();
		theGame.GetEntitiesByTag(W3CPuppetTag(id), entities);
		for (i = 0; i < entities.Size(); i += 1)
			entities[i].Destroy();
		horses.Clear();
		theGame.GetEntitiesByTag(W3CPuppetHorseTag(id), horses);
		for (i = 0; i < horses.Size(); i += 1)
			horses[i].Destroy();
		horses.Clear();
		theGame.GetEntitiesByTag(W3CPuppetBoatTag(id), horses);
		for (i = 0; i < horses.Size(); i += 1)
			horses[i].Destroy();
		if (entities.Size() > 0 && module)
			module.OnRemoveOneliner(W3CPuppetOnelinerId(id));
	}
	horses.Clear();
	theGame.GetEntitiesByTag(W3CPuppetRiderTag(), horses);
	for (i = 0; i < horses.Size(); i += 1)
		horses[i].Destroy();
}

// Called every frame from W3CNetTick.
@addMethod(CR4Player)
function W3CPuppetTick(area : int) : void
{
	var id : int;
	var now : float;
	var anyone : bool;

	if (w3cPuppets.Size() != 6)
	{
		w3cPuppets.Resize(6);
		w3cPuppetSeq.Resize(6);
		w3cPuppetSeqTime.Resize(6);
		w3cPuppetTarget.Resize(6);
		w3cPuppetVel.Resize(6);
		w3cPuppetYaw.Resize(6);
		w3cPuppetSpeed.Resize(6);
		w3cPuppetClock.Resize(6);
		w3cPuppetClockDist.Resize(6);
		w3cPuppetClockSent.Resize(6);
		w3cPuppetStoreTime.Resize(6);
		w3cPuppetGaitSpeed.Resize(6);
		w3cPuppetGaitTime.Resize(6);
		w3cPuppetStuckSince.Resize(6);
		w3cPuppetGait.Resize(6);
		w3cPuppetMounted.Resize(6);
		w3cPuppetSwimming.Resize(6);
		w3cPuppetSwimSet.Resize(6);
		w3cPuppetHorseFailed.Resize(6);
		w3cPuppetHorse.Resize(6);
		w3cPuppetRider.Resize(6);
		w3cPuppetRiding.Resize(6);
		w3cPuppetPrevPos.Resize(6);
		w3cPuppetPrevTime.Resize(6);
		w3cPuppetMeasured.Resize(6);
		w3cPuppetTeleports.Resize(6);
		w3cPuppetArea.Resize(6);
		w3cPuppetSailing.Resize(6);
		w3cPuppetBoat.Resize(6);
		w3cPuppetBoatSpawned.Resize(6);
		w3cPuppetHorseSpawned.Resize(6);
		w3cPuppetHorseSpawns.Resize(6);
		w3cPuppetBoatRefused.Resize(6);
		w3cPuppetBoatTime.Resize(6);
		w3cPuppetInBoat.Resize(6);
		w3cPuppetCollide.Resize(6);
		w3cPuppetStill.Resize(6);
		w3cPuppetFaceAt.Resize(6);
		w3cPuppetLookVer.Resize(6);
		w3cPuppetLookTime.Resize(6);
		w3cPuppetWorn.Resize(6 * 9);
		w3cPuppetSword.Resize(6);
		w3cPuppetSwordShown.Resize(6);
		w3cPuppetSwordAt.Resize(6);
		for (id = 0; id <= 5; id += 1)
			w3cPuppetArea[id] = -1;
		W3CPuppetDestroyOrphans();
	}
	now = theGame.GetEngineTimeAsSeconds();
	anyone = false;
	for (id = 1; id <= 5; id += 1)
	{
		if (id != W3C_PlayerId())
		{
			W3CPuppetUpdate(id, area, now);
			theGame.W3CPeerNotice(id, w3cPuppetSeq[id] != 0, area);
			W3CSceneNotice(id, w3cPuppetSeq[id] != 0, area, now);
			theGame.W3CQuestSnapshot(id, w3cPuppetSeq[id] != 0, now);
			anyone = anyone || w3cPuppetSeq[id] != 0;
		}
		else
		{
			w3cPuppetArea[id] = -1;  // a re-join gave us a former peer's id: a later peer with it starts anew
			theGame.W3CPeerNoticeReset(id);
			W3CSceneNoticeReset(id);
			if (w3cPuppets[id])
				W3CPuppetDespawn(id);
		}
	}
	theGame.W3CAloneNotice(anyone);
	theGame.W3CLeadNotice();
	theGame.W3CDuelTick(now);
	theGame.W3CGoldTick(now);
	theGame.W3CItemTick(now);
	W3CFindArrows(now);
}
