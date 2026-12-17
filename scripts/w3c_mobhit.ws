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
var w3cMobHitMeRefused : int;

@addField(CR4Player)
var w3cMobHitMeLogWhy : array<string>;

@addMethod(CR4Player)
function W3CMobIsApplying() : bool
{
	return w3cMobApplying;
}

// What the monster's weapon deals before armour, as vanilla's attack fills it from the weapon (the attack's own name
// adds nothing for a basic swing; the attacker's power stat is applied by the processor on the member).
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

	while (w3cMobSwingAt.Size() < W3CMobSlots() * W3CMobMax())
		w3cMobSwingAt.PushBack(0.0);
	for (slot = 0; slot < W3CMobSlots(); slot += 1)
	{
		for (i = 0; i < w3cMobHostCount[slot]; i += 1)
		{
			k = slot * W3CMobMax() + i;
			npc = w3cMobHostNpc[k];
			if (!npc || !npc.IsAlive() || npc.GetHealth() <= 0.0 || now - w3cMobSwingAt[k] < W3CMobHitGap())
				continue;
			at = npc.GetWorldPosition();
			for (id = 1; id <= 5; id += 1)  // W3C_MAX_PLAYERS
			{
				// W3C_Peer reads the state of the W3C_PeerSeq call just before it
				if (id == W3C_PlayerId() || W3C_PeerSeq(id) == 0 || (int)W3C_Peer(id, 5) != area)
					continue;
				pos = Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
				if (VecDistance(at, pos) > W3CMobHitMemberReach()
					|| AbsF(AngleDistance(npc.GetHeading(), VecHeading(pos - at))) > 60.0)
					continue;
				dmg = (int)(W3CMobSwingDamage(npc) + 0.5);
				if (dmg < 1)
					break;  // a monster without a weapon's damage does not swing
				if (W3C_SendEvent(id, 4, w3cMobHostId[k], w3cMobHostEnc[slot], dmg) != 0)
				{
					w3cMobSwingAt[k] = now;  // a MOBHIT without room in the window is dropped: the next swing comes 2.5 s on
					w3cMobHitMeSent += 1;
					if (w3cMobHitMeSent <= 3 || now - w3cMobHitMeLogAt >= W3CMobHitLogGap())
					{
						w3cMobHitMeLogAt = now;
						LogChannel('W3C', "W3C mobhit sent " + IntToString(dmg) + " to " + IntToString(id) + " mob "
							+ IntToString(w3cMobHostId[k]) + ", " + IntToString(w3cMobHitMeSent) + " sent");
					}
				}
				break;  // one member per swing
			}
		}
	}
}

// T134b: the native AI fights only the authority's player (T132), so the authority drives a monster at a member itself:
// a monster of a hosted pack nearer a member's puppet (within W3CMobChaseStart()) than our player has its AI stopped
// (ForceAIBehavior, docs/re/witcherscript-api.md section 4.3) and runs at that puppet like a member's puppet runs (the
// moving agent), stopping at W3CMobChaseStop(); W3CMobHitMembers then lets it hit. It gets its AI back
// (CancelAIBehavior) when the member is gone or past W3CMobChaseEnd(), our player is nearer by 2 m, it dies, or its pack
// is no longer ours. No attack animation yet (T135).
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

@addField(CR4Player)
var w3cChaseNpc : array<CNewNPC>;

@addField(CR4Player)
var w3cChaseAi : array<int>;  // the ForceAIBehavior id

@addField(CR4Player)
var w3cChaseTo : array<int>;  // the member chased

@addField(CR4Player)
var w3cChaseAt : float;  // the previous pass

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

@addMethod(CR4Player)
function W3CMobChaseRelease(i : int, why : string) : void
{
	var npc : CNewNPC;

	npc = w3cChaseNpc[i];
	if (npc)
	{
		npc.GetMovingAgentComponent().SetGameplayRelativeMoveSpeed(0.0);
		npc.CancelAIBehavior(w3cChaseAi[i]);
	}
	LogChannel('W3C', "W3C mob chase end " + IntToString(w3cChaseTo[i]) + " " + why);
	w3cChaseNpc.Erase(i);
	w3cChaseAi.Erase(i);
	w3cChaseTo.Erase(i);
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

	dt = ClampF(now - w3cChaseAt, 0.0, 0.1);
	w3cChaseAt = now;
	for (i = w3cChaseNpc.Size() - 1; i >= 0; i -= 1)
	{
		npc = w3cChaseNpc[i];
		ours = false;
		for (k = 0; hosting && npc && k < w3cMobHostNpc.Size(); k += 1)
			if (w3cMobHostNpc[k] == npc)
				ours = true;
		if (!ours || !npc.IsAlive() || npc.GetHealth() <= 0.0)
		{
			W3CMobChaseRelease(i, "pack");
			continue;
		}
		at = npc.GetWorldPosition();
		id = W3CMobNearestMember(at, area, dm);
		if (id != w3cChaseTo[i] || dm > W3CMobChaseEnd() || VecDistance(at, GetWorldPosition()) < dm - 2.0)
		{
			W3CMobChaseRelease(i, "target");
			continue;
		}
		W3C_PeerSeq(id);  // for W3C_Peer below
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
	if (!hosting)
		return;
	for (slot = 0; slot < W3CMobSlots(); slot += 1)
	{
		for (k = slot * W3CMobMax(); k < slot * W3CMobMax() + w3cMobHostCount[slot]; k += 1)
		{
			npc = w3cMobHostNpc[k];
			if (!npc || !npc.IsAlive() || npc.GetHealth() <= 0.0 || w3cChaseNpc.Contains(npc))
				continue;
			at = npc.GetWorldPosition();
			id = W3CMobNearestMember(at, area, dm);
			if (id == 0 || dm > W3CMobChaseStart() || dm >= VecDistance(at, GetWorldPosition()))
				continue;
			tree = new CAIDoNothingAction in npc;
			tree.OnCreated();
			w3cChaseAi.PushBack(npc.ForceAIBehavior(tree, BTAP_AboveCombat));
			w3cChaseNpc.PushBack(npc);
			w3cChaseTo.PushBack(id);
			LogChannel('W3C', "W3C mob chase " + IntToString(w3cMobHostId[k]) + " to " + IntToString(id) + " at "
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
				if (w3cMobs[k] && w3cMobId[k] == id)
					puppet = w3cMobs[k];
		}
		if (!puppet)
			reason = "unknown-mob";
	}
	if (reason != "")
	{
		w3cMobHitMeRefused += 1;  // logged as HIT refusals: the first three, the first of each reason, then once per 5 s
		if (w3cMobHitMeRefused <= 3 || !w3cMobHitMeLogWhy.Contains(reason)
			|| theGame.GetEngineTimeAsSeconds() - w3cMobHitMeLogAt >= W3CMobHitLogGap())
		{
			w3cMobHitMeLogAt = theGame.GetEngineTimeAsSeconds();
			if (!w3cMobHitMeLogWhy.Contains(reason))
				w3cMobHitMeLogWhy.PushBack(reason);
			LogChannel('W3C', "W3C mobhit refused " + reason + " from " + IntToString(from) + ", "
				+ IntToString(w3cMobHitMeRefused) + " refused");
		}
		return;
	}
	before = GetStat(BCS_Vitality);
	act = new W3DamageAction in this;
	act.Initialize(puppet, this, NULL, '', EHRT_Light, CPS_AttackPower, true, false, false, false);
	act.AddDamage(theGame.params.DAMAGE_NAME_PHYSICAL, (float)value);
	w3cMobApplying = true;
	theGame.damageMgr.ProcessAction(act);
	w3cMobApplying = false;
	delete act;
	w3cMobHitMeTaken += 1;
	if (w3cMobHitMeTaken <= 3 || theGame.GetEngineTimeAsSeconds() - w3cMobHitMeLogAt >= W3CMobHitLogGap())
	{
		w3cMobHitMeLogAt = theGame.GetEngineTimeAsSeconds();
		LogChannel('W3C', "W3C mobhit " + IntToString(value) + " from " + IntToString(from) + " mob " + IntToString(id)
			+ ": health " + FloatToStringPrec(before, 1) + " -> " + FloatToStringPrec(GetStat(BCS_Vitality), 1) + ", "
			+ IntToString(w3cMobHitMeTaken) + " taken");
	}
}
