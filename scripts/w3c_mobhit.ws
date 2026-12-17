// T134: the authority's monsters hurt the members. The native AI hardly ever picks a player puppet (T132,
// docs/re/witcherscript-api.md section 4.3), so the authority decides a monster's hit on a member itself (PvP rule 6: never
// the member): a monster of a hosted pack, alive, within reach of a member's puppet and facing it, hits that member at
// most once per W3CMobHitGap() with what its weapon deals before the victim's armour, as vanilla fills a monster's attack
// (W3Action_Attack.FillDataFromWeapon: GetTotalWeaponDamage per damage type of its monster_weapon). The member applies it to its player as a hit from that monster's puppet, through the vanilla
// pipeline (its armour). EVENT kind 4 MOBHIT: mob id, encounter, damage (shared/protocol.h).

function W3CMobHitMemberReach() : float
{
	return 2.5;
}

function W3CMobHitGap() : float
{
	return 2.5;
}

@addField(CR4Player)
var w3cMobSwingNpc : array<CNewNPC>;  // the monster w3cMobSwingAt[k] belongs to

@addField(CR4Player)
var w3cMobSwingAt : array<float>;  // per host record (slot * W3CMobMax() + i): its last MOBHIT, engine time

@addField(CR4Player)
var w3cMobApplying : bool;  // our own MOBHIT action is running: the ProcessAction wrap lets it through

@addField(CR4Player)
var w3cMobHitMeSent : int;  // MOBHITs we sent (read by mobhit_host)

@addField(CR4Player)
var w3cMobHitMeTaken : int;  // MOBHITs we took (read by mobhit_client)

@addField(CR4Player)
var w3cMobHitMeLogAt : float;

@addField(CR4Player)
var w3cMobHitMeRefLogAt : float;  // refusals have their own: a flood of bad ones must not hide the good ones

@addField(CR4Player)
var w3cMobHitMeAt : array<float>;

@addField(CR4Player)
var w3cMobHitMeNpc : array<CNewNPC>;  // the puppet w3cMobHitMeAt[k] belongs to  // per monster puppet record: when we last took its MOBHIT

@addField(CR4Player)
var w3cMobHitMeRefused : int;

@addField(CR4Player)
var w3cMobHitMeLogWhy : array<string>;

@addMethod(CR4Player)
function W3CMobIsApplying() : bool
{
	return w3cMobApplying;
}

// T145: no bite through a wall: a static trace 1 m above the monster and the member (Terrain and Static hit buildings'
// walls and rocks, T144; vanilla's sign hits add Dynamic, Door, Destructible, which near the Hengestone nest also hit its
// place of power: left out). Collision far from our player may not be loaded: the trace then hits nothing and the bite
// goes as before. A chase is not gated: driven round the ruins a ghoul still reached the member (mobhit_chase_ghoul).
function W3CMobLineClear(a : Vector, b : Vector) : bool
{
	var groups : array<name>;
	var at : Vector;
	var normal : Vector;

	groups.PushBack('Terrain');
	groups.PushBack('Static');
	a.Z += 1.0;
	b.Z += 1.0;
	return !theGame.GetWorld().StaticTrace(a, b, at, normal, groups);
}

// What the monster's weapon deals before armour, as vanilla's attack fills it from the weapon (the attack's own name
// adds nothing for a basic swing). The member applies it as it is, with its own armour (W3CMobHitMe).
function W3CMobSwingDamage(npc : CNewNPC) : float
{
	var inv : CInventoryComponent;
	var weapons : array<SItemUniqueId>;
	var types : array<name>;
	var none : SItemUniqueId;
	var i : int;
	var sum : float;

	inv = npc.GetInventory();
	weapons = inv.GetItemsByCategory('monster_weapon');
	if (weapons.Size() == 0)
		return 0.0;
	inv.GetWeaponDTNames(weapons[0], types);
	for (i = 0; i < types.Size(); i += 1)
		sum += npc.GetTotalWeaponDamage(weapons[0], types[i], none);
	return sum;
}

// Whether a hosted monster can swing or chase: alive, not knocked down or staggered (a member's Aard, T121).
function W3CMobCanAttack(npc : CNewNPC) : bool
{
	return npc && npc.IsAlive() && npc.GetHealth() > 0.0 && !npc.HasBuff(EET_Knockdown) && !npc.HasBuff(EET_HeavyKnockdown)
		&& !npc.HasBuff(EET_KnockdownTypeApplicator) && !npc.HasBuff(EET_Stagger) && !npc.HasBuff(EET_LongStagger);
}

// Every frame on the authority: each monster of a hosted pack may hit one member it stands by.
@addMethod(CR4Player)
function W3CMobHitMembers(area : int, now : float) : void
{
	var slot : int;
	var i : int;
	var k : int;
	var id : int;
	var npc : CNewNPC;
	var pos : Vector;
	var at : Vector;
	var dmg : int;
	var swing : string;

	while (w3cMobSwingAt.Size() < W3CMobSlots() * W3CMobMax())
	{
		w3cMobSwingAt.PushBack(0.0);
		w3cMobSwingNpc.PushBack(NULL);
	}
	for (slot = 0; slot < W3CMobSlots(); slot += 1)
	{
		for (i = 0; i < w3cMobHostCount[slot]; i += 1)
		{
			k = slot * W3CMobMax() + i;
			npc = w3cMobHostNpc[k];
			if (w3cMobSwingNpc[k] != npc)  // a record reused or compacted (W3CMobHostScan): a full gap before its swing
			{
				w3cMobSwingNpc[k] = npc;
				w3cMobSwingAt[k] = now;
			}
			if (!W3CMobCanAttack(npc) || now - w3cMobSwingAt[k] < W3CMobHitGap())
				continue;
			at = npc.GetWorldPosition();
			for (id = 1; id <= 5; id += 1)  // W3C_MAX_PLAYERS
			{
				// W3C_Peer reads the state of the W3C_PeerSeq call just before it
				if (id == W3C_PlayerId() || W3C_PeerSeq(id) == 0 || (int)W3C_Peer(id, 5) != area)
					continue;
				pos = Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
				if (VecDistance(at, pos) > W3CMobHitMemberReach()
					|| AbsF(AngleDistance(npc.GetHeading(), VecHeading(pos - at))) > 60.0 || !W3CMobLineClear(at, pos))
					continue;
				dmg = (int)(W3CMobSwingDamage(npc) + 0.5);
				if (dmg < 1)
					break;  // a monster without a weapon's damage does not swing
				w3cMobSwingAt[k] = now;  // also when the window has no room: the MOBHIT is dropped, the next swing 2.5 s on
				if (W3C_SendEvent(id, 4, w3cMobHostId[k], w3cMobHostEnc[slot], dmg) != 0)
				{
					theGame.W3CDuelPackHit(id);  // a pack attacks it: a duel of it ends (w3c_duel.ws)
					swing = "native";  // its own AI attacks: vanilla animates it
					if (w3cChaseNpc.Contains(npc))
					{
						swing = "no";  // T135: its AI is stopped, so it bites on our screen only this way
						if (W3CMobSwing(npc))
							swing = "yes";
					}
					w3cMobHitMeSent += 1;
					if (w3cMobHitMeSent <= 3 || now - w3cMobHitMeLogAt >= W3CMobHitLogGap())
					{
						w3cMobHitMeLogAt = now;
						LogChannel('W3C', "W3C mobhit sent " + IntToString(dmg) + " to " + IntToString(id) + " mob "
							+ IntToString(w3cMobHostId[k]) + ", " + IntToString(w3cMobHitMeSent) + " sent, swing " + swing);
					}
				}
				break;  // one member per swing
			}
		}
	}
}

// T134b: the native AI fights only the authority's player (T132), so the authority drives a monster at a member itself:
// a monster of a hosted pack within W3CMobChaseStart() of a member's puppet, and 3 m nearer it than our player, has its
// AI stopped (ForceAIBehavior, docs/re/witcherscript-api.md section 4.3) and runs at that puppet like a member's puppet
// runs (the moving agent), stopping at W3CMobChaseStop(); W3CMobHitMembers then lets it hit. It turns to another member
// 2 m nearer than the one it chases. It gets its AI back (CancelAIBehavior) when no member is within W3CMobChaseEnd(),
// our player comes within 1 m of the member's distance, it dies, its pack is no longer ours, or a save starts. Its bite
// is W3CMobSwing (T135).
function W3CMobChaseStart() : float
{
	return 15.0;
}

function W3CMobChaseEnd() : float
{
	return 20.0;
}

function W3CMobChaseStop() : float
{
	return 1.5;
}

// A monster stays chasing, or not chasing, at least this long (a member's STATE that jumps about must not toggle its AI
// every frame), unless it dies or its pack goes.
function W3CMobChaseHold() : float
{
	return 2.0;
}

@addField(CR4Player)
var w3cChaseNpc : array<CNewNPC>;

@addField(CR4Player)
var w3cChaseAi : array<int>;  // the ForceAIBehavior id

@addField(CR4Player)
var w3cChaseTo : array<int>;  // the member chased

@addField(CR4Player)
var w3cChaseSince : array<float>;  // when the chase started

@addField(CR4Player)
var w3cChaseOffNpc : array<CNewNPC>;  // monsters whose chase ended less than W3CMobChaseHold() ago

@addField(CR4Player)
var w3cChaseOffAt : array<float>;

@addField(CR4Player)
var w3cChaseAt : float;  // the previous pass

@addField(CR4Player)
var w3cChaseLogged : int;  // chase lines: the first ten, then once per 5 s with this count

@addField(CR4Player)
var w3cChaseLogAt : float;

@addMethod(CR4Player)
function W3CMobChaseLog(line : string) : void
{
	w3cChaseLogged += 1;
	if (w3cChaseLogged > 10 && theGame.GetEngineTimeAsSeconds() - w3cChaseLogAt < W3CMobHitLogGap())
		return;
	w3cChaseLogAt = theGame.GetEngineTimeAsSeconds();
	LogChannel('W3C', line + ", " + IntToString(w3cChaseLogged) + " chase lines");
}

// The member nearest `at` in our area (0: none), its distance in `dist`.
@addMethod(CR4Player)
function W3CMobNearestMember(at : Vector, area : int, out dist : float) : int
{
	var id : int;
	var best : int;
	var d : float;

	dist = 1000000.0;
	for (id = 1; id <= 5; id += 1)  // W3C_MAX_PLAYERS
	{
		// W3C_Peer reads the state of the W3C_PeerSeq call just before it
		if (id == W3C_PlayerId() || W3C_PeerSeq(id) == 0 || (int)W3C_Peer(id, 5) != area)
			continue;
		d = VecDistance(at, Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0));
		if (d < dist)
		{
			dist = d;
			best = id;
		}
	}
	return best;
}

// Whether the member chase `i` runs at is gone from our area or farther than `beyond` from `at`.
@addMethod(CR4Player)
function W3CMobChasedGone(i : int, at : Vector, area : int, beyond : float) : bool
{
	var id : int;

	id = w3cChaseTo[i];
	// W3C_Peer reads the state of the W3C_PeerSeq call just before it
	if (W3C_PeerSeq(id) == 0 || (int)W3C_Peer(id, 5) != area)
		return true;
	return VecDistance(at, Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0)) > beyond;
}

// Every monster gets its AI back (leaving co-op, a save: a forced behaviour must not be saved).
@addMethod(CR4Player)
function W3CMobChaseReleaseAll(why : string) : void
{
	var i : int;

	for (i = w3cChaseNpc.Size() - 1; i >= 0; i -= 1)
		W3CMobChaseRelease(i, why);
}

@addMethod(CR4Player)
function W3CMobChaseRelease(i : int, why : string) : void
{
	var npc : CNewNPC;

	npc = w3cChaseNpc[i];
	if (npc)
	{
		npc.GetMovingAgentComponent().SetGameplayRelativeMoveSpeed(0.0);
		npc.GetMovingAgentComponent().UnsetGameplayMoveDirection();
		npc.CancelAIBehavior(w3cChaseAi[i]);
	}
	W3CMobChaseLog("W3C mob chase end " + IntToString(w3cChaseTo[i]) + " " + why);
	if (npc)
	{
		w3cChaseOffNpc.PushBack(npc);
		w3cChaseOffAt.PushBack(theGame.GetEngineTimeAsSeconds());
	}
	w3cChaseNpc.Erase(i);
	w3cChaseAi.Erase(i);
	w3cChaseTo.Erase(i);
	w3cChaseSince.Erase(i);
}

@addMethod(CR4Player)
function W3CMobChase(hosting : bool, area : int, now : float) : void
{
	var slot : int;
	var i : int;
	var k : int;
	var id : int;
	var npc : CNewNPC;
	var tree : CAIDoNothingAction;
	var mac : CMovingAgentComponent;
	var at : Vector;
	var pos : Vector;
	var delta : Vector;
	var dm : float;
	var dt : float;
	var ours : bool;
	var dir : float;
	var ai : int;

	dt = ClampF(now - w3cChaseAt, 0.0, 0.1);
	w3cChaseAt = now;
	for (i = w3cChaseNpc.Size() - 1; i >= 0; i -= 1)
	{
		npc = w3cChaseNpc[i];
		ours = false;
		for (slot = 0; hosting && npc && slot < W3CMobSlots(); slot += 1)
			for (k = slot * W3CMobMax(); k < slot * W3CMobMax() + w3cMobHostCount[slot]; k += 1)
				if (w3cMobHostNpc[k] == npc)
					ours = true;
		if (!ours || !W3CMobCanAttack(npc))
		{
			W3CMobChaseRelease(i, "pack");
			continue;
		}
		at = npc.GetWorldPosition();
		id = W3CMobNearestMember(at, area, dm);
		if (now - w3cChaseSince[i] >= W3CMobChaseHold())
		{
			if (id == 0 || dm > W3CMobChaseEnd() || VecDistance(at, GetWorldPosition()) < dm + 1.0)
			{
				W3CMobChaseRelease(i, "target");
				continue;
			}
			if (id != w3cChaseTo[i] && W3CMobChasedGone(i, at, area, MinF(dm + 2.0, W3CMobChaseEnd())))  // another member, 2 m nearer
			{
				w3cChaseTo[i] = id;
				w3cChaseSince[i] = now;
				W3CMobChaseLog("W3C mob chase turns to " + IntToString(id) + " at " + FloatToStringPrec(dm, 1) + " m");
			}
		}
		id = w3cChaseTo[i];
		if (W3C_PeerSeq(id) == 0 || (int)W3C_Peer(id, 5) != area)  // for W3C_Peer below; gone: it stands until released
		{
			npc.GetMovingAgentComponent().SetGameplayRelativeMoveSpeed(0.0);
			continue;
		}
		pos = Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
		delta = pos - at;
		dir = VecHeading(delta);
		mac = npc.GetMovingAgentComponent();
		mac.SetGameplayMoveDirection(dir);
		mac.AddCustomDelta(Vector(0, 0, 0, 0), EulerAngles(0, ClampF(AngleDistance(dir, npc.GetHeading()),
			-W3CMobTurnRate() * dt, W3CMobTurnRate() * dt), 0));
		mac.SetMoveType(MT_Run);
		if (VecLength2D(delta) > W3CMobChaseStop())
			mac.SetGameplayRelativeMoveSpeed(2.5);  // run (move-type units, W3CPuppetRelativeSpeed)
		else
			mac.SetGameplayRelativeMoveSpeed(0.0);
	}
	for (i = w3cChaseOffNpc.Size() - 1; i >= 0; i -= 1)
		if (now - w3cChaseOffAt[i] >= W3CMobChaseHold() || now < w3cChaseOffAt[i])
		{
			w3cChaseOffNpc.Erase(i);
			w3cChaseOffAt.Erase(i);
		}
	if (!hosting || w3cMobSaveAt > 0.0)  // no new chase while a save runs (W3CMobSaving gave every AI back)
		return;
	for (slot = 0; slot < W3CMobSlots(); slot += 1)
	{
		for (k = slot * W3CMobMax(); k < slot * W3CMobMax() + w3cMobHostCount[slot]; k += 1)
		{
			npc = w3cMobHostNpc[k];
			if (!W3CMobCanAttack(npc) || w3cChaseNpc.Contains(npc) || w3cChaseOffNpc.Contains(npc))
				continue;
			at = npc.GetWorldPosition();
			id = W3CMobNearestMember(at, area, dm);
			if (id == 0 || dm > W3CMobChaseStart() || dm + 3.0 > VecDistance(at, GetWorldPosition()))
				continue;
			tree = new CAIDoNothingAction in npc;
			tree.OnCreated();
			ai = npc.ForceAIBehavior(tree, BTAP_AboveCombat);
			if (ai <= 0)  // not stopped (T134a: a dead one gave 0): it keeps its AI, tried again after the hold
			{
				w3cChaseOffNpc.PushBack(npc);
				w3cChaseOffAt.PushBack(now);
				continue;
			}
			w3cChaseAi.PushBack(ai);
			w3cChaseNpc.PushBack(npc);
			w3cChaseTo.PushBack(id);
			w3cChaseSince.PushBack(now);
			W3CMobChaseLog("W3C mob chase " + IntToString(w3cMobHostId[k]) + " to " + IntToString(id) + " at "
				+ FloatToStringPrec(dm, 1) + " m");
		}
	}
}

// A MOBHIT from `from`: the authority's monster `id` of pack `enc` hit us for `value` before armour.
@addMethod(CR4Player)
function W3CMobHitMe(hosting : bool, from : int, id : int, enc : int, value : int) : void
{
	var slot : int;
	var k : int;
	var puppet : CNewNPC;
	var act : W3DamageAction;
	var before : float;
	var reason : string;
	var at : int;
	var now : float;
	var swung : bool;
	var swing : string;

	if (hosting || from != W3CWorldAuthority())
		reason = "not-authority";  // only the authority decides a hit on us; the authority's own come natively
	else if (value < 1)
		reason = "damage";
	else
	{
		for (slot = 0; slot < W3CMobSlots() && slot < w3cMobEnc.Size(); slot += 1)
		{
			if (w3cMobEnc[slot] != enc)
				continue;
			for (k = slot * W3CMobMax(); k < (slot + 1) * W3CMobMax() && k < w3cMobs.Size(); k += 1)
				if (w3cMobs[k] && w3cMobId[k] == id && !w3cMobKilled[k])  // a MOBHIT that outran its monster's death: none
				{
					puppet = w3cMobs[k];
					at = k;
				}
		}
		while (w3cMobHitMeAt.Size() < W3CMobSlots() * W3CMobMax())
		{
			w3cMobHitMeAt.PushBack(-100.0);
			w3cMobHitMeNpc.PushBack(NULL);
		}
		now = theGame.GetEngineTimeAsSeconds();
		if (puppet && w3cMobHitMeNpc[at] != puppet)  // the record was reused or swapped (W3CMobFind): a fresh cooldown
		{
			w3cMobHitMeNpc[at] = puppet;
			w3cMobHitMeAt[at] = -100.0;
		}
		if (!puppet)
			reason = "unknown-mob";
		else if (now - w3cMobHitMeAt[at] < 0.8 * W3CMobHitGap() && now >= w3cMobHitMeAt[at])
			reason = "cooldown";  // the authority swings a monster once per W3CMobHitGap(); faster ones would stun-lock us
		else
			w3cMobHitMeAt[at] = now;
	}
	if (reason != "")
	{
		w3cMobHitMeRefused += 1;  // logged as HIT refusals: the first three, the first of each reason, then once per 5 s
		if (w3cMobHitMeRefused <= 3 || !w3cMobHitMeLogWhy.Contains(reason)
			|| theGame.GetEngineTimeAsSeconds() - w3cMobHitMeRefLogAt >= W3CMobHitLogGap())
		{
			w3cMobHitMeRefLogAt = theGame.GetEngineTimeAsSeconds();
			if (!w3cMobHitMeLogWhy.Contains(reason))
				w3cMobHitMeLogWhy.PushBack(reason);
			LogChannel('W3C', "W3C mobhit refused " + reason + " from " + IntToString(from) + ", "
				+ IntToString(w3cMobHitMeRefused) + " refused");
		}
		return;
	}
	before = GetStat(BCS_Vitality);
	act = new W3DamageAction in this;
	// CPS_Undefined: the damage is the authority's number; the puppet's own attack power (T135 spike: 319 for a ghoul's
	// 300) must not scale it (baseAction.ws GetPowerStatValue: base 0, multiplier 1)
	act.Initialize(puppet, this, NULL, '', EHRT_Light, CPS_Undefined, true, false, false, false);
	act.AddDamage(theGame.params.DAMAGE_NAME_PHYSICAL, (float)value);
	w3cMobApplying = true;
	theGame.damageMgr.ProcessAction(act);
	w3cMobApplying = false;
	delete act;
	swung = W3CMobSwing(puppet);
	w3cMobHitMeTaken += 1;
	if (w3cMobHitMeTaken <= 3 || theGame.GetEngineTimeAsSeconds() - w3cMobHitMeLogAt >= W3CMobHitLogGap())
	{
		w3cMobHitMeLogAt = theGame.GetEngineTimeAsSeconds();
		swing = "no";
		if (swung)
			swing = "yes";
		LogChannel('W3C', "W3C mobhit " + IntToString(value) + " from " + IntToString(from) + " mob " + IntToString(id)
			+ ": health " + FloatToStringPrec(before, 1) + " -> " + FloatToStringPrec(GetStat(BCS_Vitality), 1) + ", "
			+ IntToString(w3cMobHitMeTaken) + " taken, swing " + swing);
	}
}

// T135: the monster puppet that bit us plays its bite on our screen (docs/re/witcherscript-api.md section 4.3): an
// animation on its animated component's NPC_ANIM_SLOT, which plays with its AI stopped. Only the tested templates.
@addMethod(CR4Player)
function W3CMobSwing(npc : CNewNPC) : bool
{
	var anim : name;
	var comp : CAnimatedComponent;
	var animSet : SAnimatedComponentSlotAnimationSettings;

	if (W3CMobCode(npc) == 1)
		anim = 'wolf_attack_bite';
	else if (W3CMobCode(npc) == 2)
		anim = 'attack_01';  // the nest's ghouls
	else
		return false;
	comp = npc.GetRootAnimatedComponent();
	if (!comp)
		return false;
	animSet.blendIn = 0.1;
	animSet.blendOut = 0.2;
	return comp.PlaySlotAnimationAsync(anim, 'NPC_ANIM_SLOT', animSet);
}
