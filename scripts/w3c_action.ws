// Players' attacks on their puppets (Group 44). T123: each STATE carries the kind of our last combat action and a counter
// that changes with each one (flags bits 16..27, shared/protocol.h); T124: a peer's puppet plays it. Display only: hits
// stay EVENTs (rule 6). A puppet has three animations to show (docs/re/witcherscript-api.md section 3.3, T122).

@addField(CR4Player)
var w3cActionKind : int;  // W3C_ACTION_*: 1 sword, 2 sign, 3 throw or shot; 0 none yet

@addField(CR4Player)
var w3cActionSeq : int;  // 0..255, changes with each action

@addMethod(CR4Player)
function W3CActionNote(kind : int) : void
{
	w3cActionKind = kind;
	w3cActionSeq = (w3cActionSeq + 1) % 256;
	if (kind == 2)
		w3cSignPending = w3cActionSeq + 1;  // its cast claims it (w3c_duel.ws)
	if (kind == 1)
		W3CDuelOwnSwing();  // in a duel: does it reach the opponent? (w3c_duel.ws)
}

// Vanilla calls this when a combat action was performed (playerWitcher.ws PerformCombatAction, r4Player.ws:10928): a
// swing or a sign. A bomb or crossbow use is set on its press (aim) too, so throws and shots count where they leave.
@wrapMethod(CR4Player)
function SetCombatAction(action : EBufferActionType)
{
	var kind : int;
	var prev : EBufferActionType;

	prev = GetCombatAction();
	wrappedMethod(action);
	if (action == EBAT_LightAttack || action == EBAT_HeavyAttack)
		kind = 1;
	else if ((action == EBAT_SpecialAttack_Light || action == EBAT_SpecialAttack_Heavy) && prev != action)
		kind = 1;  // a special attack is set on its press and again on its release (PerformCombatAction): one swing
	else if (action == EBAT_CastSign)
		kind = 2;
	if (kind != 0)
		W3CActionNote(kind);
}

// A bomb leaves on the release unless vanilla aborts it (a friendly in the way: BombThrowAbort sets TS_Stop,
// r4Player.ws:14651). The stage stays TS_End until BombThrowCleanUp (r4Player.ws:14526), and a release can call this
// again meanwhile (docs/re 4.3e): only the change to TS_End is a throw.
@wrapMethod(CR4Player)
function BombThrowRelease()
{
	var before : float;

	before = GetBehaviorVariable('throwStage');
	wrappedMethod();
	if (before != (float)(int)TS_End && GetBehaviorVariable('throwStage') == (float)(int)TS_End)
	{
		W3CActionNote(3);
		W3CDuelBombThrown();  // its blast claims it (w3c_duel.ws)
	}
}

// The crossbow's shot (the aim state calls it once the button is up, rangedWeapon.ws:1435).
@wrapMethod(RangedWeapon)
function OnWeaponShootStart()
{
	wrappedMethod();
	if (isPlayer && ownerPlayer == thePlayer)
	{
		thePlayer.W3CActionNote(3);
		thePlayer.W3CDuelBoltShot();  // a bolt of it that hits the duel puppet claims it (w3c_duel.ws)
	}
}

// Our last action for STATE, in the flags' bits 16..27.
@addMethod(CR4Player)
function W3CActionFlags() : int
{
	return w3cActionKind * 65536 + w3cActionSeq * 1048576;
}

// At most one action a puppet shows in this time (a peer's counter can change every STATE).
function W3CPuppetActionGap() : float
{
	return 0.4;
}

@addField(CR4Player)
var w3cPuppetActionSeq : array<int>;  // per player id: the counter last seen, -1 none yet (the puppet's first STATE)

@addField(CR4Player)
var w3cPuppetActionAt : array<float>;  // per player id: when its puppet last played one

@addField(CR4Player)
var w3cPuppetActionCount : array<int>;  // per player id: actions played since its puppet spawned

@addField(CR4Player)
var w3cPuppetActionPlayed : array<int>;  // per player id: actions whose animation started (puppet_attack)

@addField(CR4Player)
var w3cPuppetActionLogAt : array<float>;  // per player id

// Reset when a player id gets a new puppet.
@addMethod(CR4Player)
function W3CPuppetActionReset(id : int) : void
{
	W3CPuppetActionSize();
	w3cPuppetActionSeq[id] = -1;
	w3cPuppetActionCount[id] = 0;
	w3cPuppetActionPlayed[id] = 0;
	w3cPuppetActionAt[id] = 0.0;
	w3cPuppetActionLogAt[id] = 0.0;
}

@addMethod(CR4Player)
function W3CPuppetActionSize() : void
{
	while (w3cPuppetActionSeq.Size() < 6)
	{
		w3cPuppetActionSeq.PushBack(-1);
		w3cPuppetActionAt.PushBack(0.0);
		w3cPuppetActionCount.PushBack(0);
		w3cPuppetActionPlayed.PushBack(0);
		w3cPuppetActionLogAt.PushBack(0.0);
	}
}

// A peer's STATE came in (W3CPuppetStoreTarget): a new counter plays its action on the puppet. The counter of the
// puppet's first STATE is an action from before it spawned: kept, not played.
@addMethod(CR4Player)
function W3CPuppetActionUpdate(id : int) : void
{
	var kind : int;
	var seq : int;
	var now : float;
	var anim : name;
	var comp : CAnimatedComponent;
	var animSet : SAnimatedComponentSlotAnimationSettings;
	var ok : bool;
	var played : string;

	W3CPuppetActionSize();
	if (!w3cPuppets[id])
		return;
	kind = (int)W3C_Peer(id, 10);  // W3C_Peer reads the state of the W3C_PeerSeq call before it
	seq = (int)W3C_Peer(id, 11);
	if (seq == w3cPuppetActionSeq[id])
		return;
	now = theGame.GetEngineTimeAsSeconds();
	// mounted, swimming, sailing or knocked out (W3C_STATE_* bits 0..3), or its horse or boat not gone yet (synced after
	// this STATE): no pose of its own to swing from
	if (w3cPuppetActionSeq[id] < 0 || kind < 1 || kind > 3 || (((int)W3C_Peer(id, 6)) & 15) != 0
		|| (w3cPuppetHorse.Size() > id && w3cPuppetHorse[id]) || (w3cPuppetBoat.Size() > id && w3cPuppetBoat[id]))
	{
		w3cPuppetActionSeq[id] = seq;
		return;
	}
	if (now - w3cPuppetActionAt[id] < W3CPuppetActionGap() && now >= w3cPuppetActionAt[id])
		return;  // too soon: the counter stays unseen, so the latest action plays once the gap is over
	w3cPuppetActionSeq[id] = seq;
	w3cPuppetActionAt[id] = now;
	if (kind == 1 && seq % 2 == 0)
		anim = 'man_geralt_sword_attack_fast_1_rp_40ms';
	else if (kind == 1)
		anim = 'man_geralt_sword_attack_fast_2_lp_40ms';
	else if (kind == 2)
		anim = 'man_geralt_yrden_ground';  // the only sign gesture a puppet has (T122)
	else
		anim = 'man_geralt_petard_aim_shoot_rp';  // bombs and crossbow shots (T122)
	animSet.blendIn = 0.1;
	animSet.blendOut = 0.2;
	comp = w3cPuppets[id].GetRootAnimatedComponent();
	if (comp)
		ok = comp.PlaySlotAnimationAsync(anim, 'NPC_ANIM_SLOT', animSet);
	w3cPuppetActionCount[id] += 1;
	if (ok)
		w3cPuppetActionPlayed[id] += 1;
	if (w3cPuppetActionCount[id] <= 10 || now - w3cPuppetActionLogAt[id] >= 5.0 || now < w3cPuppetActionLogAt[id])
	{
		w3cPuppetActionLogAt[id] = now;
		played = "no";
		if (ok)
			played = "yes";
		LogChannel('W3C', "W3C puppet " + IntToString(id) + " action " + IntToString(kind) + " played " + played + ", "
			+ IntToString(w3cPuppetActionCount[id]) + " actions");
	}
}
