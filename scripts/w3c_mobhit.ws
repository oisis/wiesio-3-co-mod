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
