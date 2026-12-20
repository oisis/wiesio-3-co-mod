// M7 duels (docs/m7-design.md, T176a): melee duels between two players, refereed by the world authority ("the host").
// The host keeps the table (challenges, duels, noted swings, claims); its own requests and notices go through the same code
// without a packet (the plugin never sends to ourselves). Every game keeps its own duel state on CR4Game: the player
// entity is replaced when we travel to another world, the session is not. The wire is the DUEL event (kind 6,
// shared/protocol.h): op, then two ints. Ops: 1 challenge, 2 accept, 3 start, 4 end, 5 forfeit, 6 hit claim, 7 hit,
// 8 cancel; reasons as W3CDuelReasonName.

function W3CDuelStartPoints() : int
{
	return 10;  // W3C_DUEL_POINTS
}

function W3CDuelRange() : float
{
	return 10.0;  // a challenge and an accept: players at most this far apart
}

function W3CDuelReach() : float
{
	return 2.5;  // the attacker's own game: how far its swing reaches
}

function W3CDuelHostReach() : float
{
	return 4.5;  // the host: reach plus 2 m for both moving between two STATEs
}

function W3CDuelHostHeight() : float
{
	return 2.0;
}

function W3CDuelLapse() : float
{
	return 30.0;  // a challenge unanswered
}

function W3CDuelFarDistance() : float
{
	return 30.0;
}

function W3CDuelFarTime() : float
{
	return 10.0;
}

function W3CDuelQuietTime() : float
{
	return 10.0;  // the host: no STATE from a player. As long as the local silence: a player in the options menu (the game is
	// paused there, its timers stop and so do its STATEs) forfeits or accepts with the Duel toggle
}

// A Duel toggle this soon after our own duel ended starts nothing: it was turned on in the options menu, where the game
// is paused, and read only when the menu closed, after the duel had ended meanwhile.
function W3CDuelToggleGuard() : float
{
	return 15.0;
}

function W3CDuelHeardTime() : float
{
	return 10.0;  // every game: no DUEL event or STATE from the opponent
}

function W3CDuelHitGap() : float
{
	return 0.5;  // at most one accepted hit per attacker in this time
}

function W3CDuelSignWindow() : float
{
	return 2.0;  // a sign's claim matches a sign action noted at most this long before (the cast lands about 0.5 s after the press)
}

function W3CDuelBombWindow() : float
{
	return 4.0;  // a bomb's claim matches a throw noted at most this long before (it explodes within about 1 s of the release); our pending bomb lives as long
}

function W3CDuelSignGap() : float
{
	return 1.0;  // at most one accepted sign hit per attacker in this time (a bomb counts as a sign)
}

// The kind of action a claim's sign stands for (W3C_ACTION_*): 0 sword = 1, 1..4 a sign = 2, 5..10 a bomb and 11 a bolt = 3.
function W3CDuelSignKind(sign : int) : int
{
	if (sign == 0)
		return 1;
	if (sign <= 4)
		return 2;
	return 3;
}

// The sign of a bomb by its item's base name (levels 1..3 share it): 5 Grapeshot, 6 Dancing Star, 7 Devil's Puffball, 8 Samum,
// 9 White Frost (Northern Wind), 10 Dragon's Dream; 0 for the rest (Dimeritium, Silver Dust, ...): no claim.
function W3CDuelBombSign(item : name) : int
{
	var text : string;

	text = NameToString(item);
	if (StrBeginsWith(text, "Grapeshot"))
		return 5;
	if (StrBeginsWith(text, "Dancing Star"))
		return 6;
	if (StrBeginsWith(text, "Devils Puffball"))
		return 7;
	if (StrBeginsWith(text, "Samum"))
		return 8;
	if (StrBeginsWith(text, "White Frost"))
		return 9;
	if (StrBeginsWith(text, "Dragons Dream"))
		return 10;
	return 0;
}

// Signs on the wire (CLAIM arg 2 = counter | sign * 256, HIT arg 2 = points left | effect * 256): sign 0 sword, 1 Aard,
// 2 Igni, 3 Yrden, 4 Axii, 5..10 the bombs (W3CDuelBombSign), 11 a crossbow bolt (no effect); the effect is a shared/protocol.h w3c_effect code, 0 none,
// 2 burning, 5 stagger, 6 slowdown.
function W3CDuelSignEffect(sign : int) : int
{
	if (sign == 1 || sign == 4 || sign == 5 || sign == 8)
		return 5;
	if (sign == 2 || sign == 6)
		return 2;
	if (sign == 3 || sign == 9)
		return 6;
	return 0;
}

// How far the sign reaches from the caster (vanilla's aspects, docs/re 4.3c; Aard's are the owner's numbers): the Aard
// alternate is a sphere. Yrden's is its range cap and Axii's the live W3AxiiEntity distance (docs/re 4.3d); the host cannot
// know the attacker's Yrden skills, so it takes the cap. A bomb's reach is the host's cap from the thrower's position.
function W3CDuelSignReach(sign : int, alt : bool) : float
{
	if (sign >= 5)
		return 30.0;  // a bomb or a bolt: the throw's 25 m plus 5 m, the cap of a bomb's or an Explosive Bolt's blast
	if (sign == 1 && alt)
		return 4.0;
	if (sign == 1)
		return 6.0;
	return 5.0;
}

// Half the angle (degrees) the target may be off our heading; 180 = no facing check (the Aard sphere).
function W3CDuelSignHalfCone(sign : int, alt : bool) : float
{
	if (sign == 3 || sign >= 5 || (sign == 1 && alt))  // Yrden's trap lies at the caster, a bomb flies where it will: no cone
		return 180.0;
	if (sign == 2 && alt)
		return 11.25;
	return 30.0;
}

function W3CDuelClaimHold() : float
{
	return 0.5;  // a claim waits this long for the STATE of its swing
}

function W3CDuelSwingWindow() : float
{
	return 1.0;  // a claim matches a swing noted at most this long before
}

function W3CDuelPackTime() : float
{
	return 5.0;  // a MOBHIT to a player: a pack attacks it this long
}

function W3CDuelReasonName(reason : int) : string
{
	switch (reason)
	{
		case 1: return "knockout";
		case 2: return "forfeit";
		case 3: return "cancel";
		case 4: return "left";
		case 5: return "distance";
		case 6: return "area";
		case 7: return "mount";
		case 8: return "quiet";
		case 9: return "pack";
		case 10: return "down";
		case 11: return "busy";
		case 12: return "far";
		case 13: return "lapsed";
		case 14: return "self";
	}
	return "unknown";
}

// We are the world authority, in a session: the referee.
function W3CDuelHosting() : bool
{
	return W3C_Status() == 2 && W3C_PlayerId() != 0 && W3CWorldAuthority() == 0;
}

// ---- state (CR4Game) ----

// Our own duel: the opponent (0 none), the challenger of the pending challenge to us, the target of our pending challenge,
// and the world authority they belong to (0 = us).
@addField(CR4Game)
var w3cDuelOpp : int;

@addField(CR4Game)
var w3cDuelFrom : int;

@addField(CR4Game)
var w3cDuelTo : int;

@addField(CR4Game)
var w3cDuelAuth : int;

@addField(CR4Game)
var w3cDuelStartHealth : float;

@addField(CR4Game)
var w3cDuelMyId : int;  // our player id when the duel or challenge began: a new session may give us another

@addField(CR4Game)
var w3cDuelTickAt : float;  // the previous W3CDuelTick (0 none)

@addField(CR4Game)
var w3cDuelEndedAt : float;  // when our last duel ended (0 none)

@addField(CR4Game)
var w3cDuelPendingAt : float;  // when our pending challenge was sent or received

@addField(CR4Game)
var w3cDuelLock : int;  // the no-save lock

@addField(CR4Game)
var w3cDuelLocked : bool;

@addField(CR4Game)
var w3cDuelHeard : float;  // engine time of the last DUEL event from the authority or the opponent

@addField(CR4Game)
var w3cDuelPuppet : CNewNPC;  // the opponent's puppet we made hostile

@addField(CR4Game)
var w3cDuelKnocked : bool;  // the duel's knock-out runs: the health and the lock wait until we are up

@addField(CR4Game)
var w3cDuelRefused : int;

@addField(CR4Game)
var w3cDuelRefusedAt : float;

// The host's sends that found the reliable window full, retried every frame (start and end must arrive).
@addField(CR4Game)
var w3cDuelOutTo : array<int>;

@addField(CR4Game)
var w3cDuelOutOp : array<int>;

@addField(CR4Game)
var w3cDuelOutA : array<int>;

@addField(CR4Game)
var w3cDuelOutB : array<int>;

// The host's table, per player id: the target of its pending challenge, when it was made; its opponent in a duel and its
// duel points; since when the two are more than W3CDuelFarDistance() apart; its last accepted hit; when a pack last hit it.
@addField(CR4Game)
var w3cDuelChTo : array<int>;

@addField(CR4Game)
var w3cDuelChAt : array<float>;

@addField(CR4Game)
var w3cDuelWith : array<int>;

@addField(CR4Game)
var w3cDuelLeft : array<int>;

@addField(CR4Game)
var w3cDuelFarAt : array<float>;

@addField(CR4Game)
var w3cDuelHitAt : array<float>;

@addField(CR4Game)
var w3cDuelPackAt : array<float>;

@addField(CR4Game)
var w3cDuelSignAt : array<float>;  // per attacker: its last accepted sign hit

@addField(CR4Game)
var w3cDuelEffectAt : array<float>;  // our own game, per W3CMobEffectGroup: when a duel effect last landed on us

@addField(CR4Game)
var w3cDuelFireStopAt : float;  // when our fire effect from a duel Igni hit stops (0 none)

@addField(CR4Game)
var w3cDuelSwingSeq : array<int>;  // per attacker: the counter last noted, -1 none

// Noted actions, 8 per attacker (index id * 8 + ring slot): counter, arrival, the attacker's position and area then, used.
@addField(CR4Game)
var w3cDuelSwNext : array<int>;

@addField(CR4Game)
var w3cDuelSwCnt : array<int>;

@addField(CR4Game)
var w3cDuelSwAt : array<float>;

@addField(CR4Game)
var w3cDuelSwPos : array<Vector>;

@addField(CR4Game)
var w3cDuelSwArea : array<int>;

@addField(CR4Game)
var w3cDuelSwUsed : array<bool>;

@addField(CR4Game)
var w3cDuelSwKind : array<int>;  // 1 sword, 2 sign, 3 bomb or shot

// Held claims, 2 per attacker (index id * 2 + slot): counter, arrival, victim. HoldAt 0 = free.
@addField(CR4Game)
var w3cDuelHoldCnt : array<int>;

@addField(CR4Game)
var w3cDuelHoldAt : array<float>;

@addField(CR4Game)
var w3cDuelHoldVictim : array<int>;

@addField(CR4Game)
var w3cDuelHoldSign : array<int>;

@addMethod(CR4Game)
function W3CDuelSize() : void
{
	var id : int;

	if (w3cDuelWith.Size() == 6)
		return;
	w3cDuelChTo.Resize(6);
	w3cDuelChAt.Resize(6);
	w3cDuelWith.Resize(6);
	w3cDuelLeft.Resize(6);
	w3cDuelFarAt.Resize(6);
	w3cDuelHitAt.Resize(6);
	w3cDuelPackAt.Resize(6);
	w3cDuelSignAt.Resize(6);
	w3cDuelEffectAt.Resize(7);  // indexed by W3CMobEffectGroup(code): codes 1..6, so 7 slots
	w3cDuelSwingSeq.Resize(6);
	w3cDuelSwNext.Resize(6);
	w3cDuelSwCnt.Resize(48);
	w3cDuelSwAt.Resize(48);
	w3cDuelSwPos.Resize(48);
	w3cDuelSwArea.Resize(48);
	w3cDuelSwUsed.Resize(48);
	w3cDuelSwKind.Resize(48);
	w3cDuelHoldCnt.Resize(12);
	w3cDuelHoldAt.Resize(12);
	w3cDuelHoldVictim.Resize(12);
	w3cDuelHoldSign.Resize(12);
	for (id = 0; id < 6; id += 1)
		w3cDuelSwingSeq[id] = -1;
}

// What the tests read.
@addMethod(CR4Game)
function W3CDuelOpponent() : int
{
	return w3cDuelOpp;
}

@addMethod(CR4Game)
function W3CDuelChallenger() : int
{
	return w3cDuelFrom;
}

@addMethod(CR4Game)
function W3CDuelTarget() : int
{
	return w3cDuelTo;
}

@addMethod(CR4Game)
function W3CDuelLocked() : bool
{
	return w3cDuelLocked;
}

@addMethod(CR4Game)
function W3CDuelHealthAtStart() : float
{
	return w3cDuelStartHealth;
}

// The host's table: duel points of player id (0 when it is in no duel).
@addMethod(CR4Game)
function W3CDuelPointsOf(id : int) : int
{
	W3CDuelSize();
	if (id < 1 || id > 5 || w3cDuelWith[id] == 0)
		return 0;
	return w3cDuelLeft[id];
}

@addMethod(CR4Game)
function W3CDuelHostWith(id : int) : int
{
	W3CDuelSize();
	if (id < 1 || id > 5)
		return 0;
	return w3cDuelWith[id];
}

@addMethod(CR4Game)
function W3CDuelHostChallenge(id : int) : int
{
	W3CDuelSize();
	if (id < 1 || id > 5)
		return 0;
	return w3cDuelChTo[id];
}

@addMethod(CR4Game)
function W3CDuelNotice(text : string) : void
{
	if (IsLoadingScreenVideoPlaying() || !GetHud())
		return;  // as the mod's other notices: nobody would see it
	GetGuiManager().ShowNotification(text, 0, true);  // queued: it does not replace another notice
}

// Refusals and drops are logged like HIT refusals: the first three, then once per 5 s.
@addMethod(CR4Game)
function W3CDuelRefuse(line : string) : void
{
	var now : float;

	now = GetEngineTimeAsSeconds();
	w3cDuelRefused += 1;
	if (w3cDuelRefused <= 3 || now - w3cDuelRefusedAt >= W3CMobHitLogGap() || now < w3cDuelRefusedAt)
	{
		w3cDuelRefusedAt = now;
		LogChannel('W3C', line + ", " + IntToString(w3cDuelRefused) + " refused");
	}
}

// ---- what a player id is doing now: ours from the game, a peer's from its STATE ----

@addMethod(CR4Game)
function W3CDuelPresent(id : int) : bool
{
	if (id < 1 || id > 5)
		return false;
	return id == W3C_PlayerId() || W3C_PeerSeq(id) != 0;
}

@addMethod(CR4Game)
function W3CDuelPos(id : int) : Vector
{
	if (id == W3C_PlayerId())
		return thePlayer.GetWorldPosition();
	if (W3C_PeerSeq(id) == 0)
		return Vector(0.0, 0.0, 0.0, 1.0);
	return Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
}

@addMethod(CR4Game)
function W3CDuelArea(id : int) : int
{
	if (id == W3C_PlayerId())
		return W3CAreaCode(GetCommonMapManager().GetCurrentArea());
	if (W3C_PeerSeq(id) == 0)
		return 0;
	return (int)W3C_Peer(id, 5);
}

// STATE flags bits 0..3: mounted 1, swimming 2, sailing 4, down 8.
@addMethod(CR4Game)
function W3CDuelBits(id : int) : int
{
	if (id == W3C_PlayerId())
		return thePlayer.W3CDuelOwnBits();
	if (W3C_PeerSeq(id) == 0)
		return 0;
	return ((int)W3C_Peer(id, 6)) & 15;
}

@addMethod(CR4Player)
function W3CDuelOwnBits() : int
{
	var bits : int;

	if (IsUsingVehicle())
		bits = 1;
	if (IsSwimming())
		bits += 2;
	if (W3CDuelIsDown())
		bits += 8;
	return bits;
}

// Down for M4 (w3cDown), or already dead: Kill sets w3cDown only a tick later.
@addMethod(CR4Player)
function W3CDuelIsDown() : bool
{
	return w3cDown || !IsAlive();
}

// Back to neutral after a duel, with the collisions M4's sync (W3CPuppetSyncCollide) thinks are off, as at the spawn.
@addMethod(CR4Player)
function W3CDuelNeutralise(id : int, puppet : CNewNPC) : void
{
	W3CPuppetNeutralise(puppet);
	w3cPuppetCollide[id] = false;
}

@addMethod(CR4Player)
function W3CDuelPuppet(id : int) : CNewNPC
{
	if (w3cPuppets.Size() != 6)
		return NULL;
	return w3cPuppets[id];
}

@addMethod(CR4Game)
function W3CDuelPackRecent(id : int) : bool
{
	return w3cDuelPackAt[id] > 0.0 && GetEngineTimeAsSeconds() - w3cDuelPackAt[id] < W3CDuelPackTime();
}

// Called where the authority sends a MOBHIT to member id (w3c_mobhit.ws): a pack attacks it.
@addMethod(CR4Game)
function W3CDuelPackHit(id : int) : void
{
	W3CDuelSize();
	w3cDuelPackAt[id] = GetEngineTimeAsSeconds();
}

// ---- sending: ours go straight to our own state, a peer's to the plugin (retried while its window is full) ----

@addMethod(CR4Game)
function W3CDuelSendTo(to : int, op : int, a : int, b : int) : void
{
	if (to == W3C_PlayerId())
	{
		W3CDuelOwn(op, a, b);
		return;
	}
	if (!w3cDuelOutTo.Contains(to) && W3C_SendEvent(to, 6, op, a, b) != 0)  // behind an earlier entry of the peer: its order
		return;
	if (!W3CDuelOutPeerRoom(to, op))  // 4 per peer, 4 peers: the outbox holds 16 at most
		return;
	w3cDuelOutTo.PushBack(to);
	w3cDuelOutOp.PushBack(op);
	w3cDuelOutA.PushBack(a);
	w3cDuelOutB.PushBack(b);
}

@addMethod(CR4Game)
function W3CDuelOutErase(i : int) : void
{
	w3cDuelOutTo.Erase(i);
	w3cDuelOutOp.Erase(i);
	w3cDuelOutA.Erase(i);
	w3cDuelOutB.Erase(i);
}

// A peer holds at most 4 queued entries of any op (5 players: 4 peers x 4 = 16), so no peer can fill the outbox and
// take the room of the others' starts and ends. At 4 a new entry evicts one of the peer's own: a new op 7 only an
// older op 7, else it is refused (false); a new op 1 an older op 7, else an older op 1; a new op 3 or op 4 an older 7,
// else an older 1, else the peer's oldest 3 or 4. A peer that holds 4 unacked entries is not reading them (a player
// that acks holds one start and one end of a duel at most), so what it would get no longer matters.
@addMethod(CR4Game)
function W3CDuelOutPeerRoom(to : int, op : int) : bool
{
	var i : int;
	var count : int;
	var evict : int;

	for (i = 0; i < w3cDuelOutTo.Size(); i += 1)
		if (w3cDuelOutTo[i] == to)
			count += 1;
	if (count < 4)
		return true;
	for (evict = 0; evict < 3; evict += 1)  // an older 7, then an older 1, then an older 3 or 4
	{
		if ((op == 7 && evict >= 1) || (op == 1 && evict >= 2))
			return false;
		for (i = 0; i < w3cDuelOutTo.Size(); i += 1)
			if (w3cDuelOutTo[i] == to && ((evict == 0 && w3cDuelOutOp[i] == 7) || (evict == 1 && w3cDuelOutOp[i] == 1)
				|| (evict == 2 && (w3cDuelOutOp[i] == 3 || w3cDuelOutOp[i] == 4))))
			{
				W3CDuelOutErase(i);
				return true;
			}
	}
	return false;
}

@addMethod(CR4Game)
function W3CDuelOutboxClear() : void
{
	w3cDuelOutTo.Clear();
	w3cDuelOutOp.Clear();
	w3cDuelOutA.Clear();
	w3cDuelOutB.Clear();
}

// Every frame: each entry goes unless its peer's window is full; a peer whose entry failed gets no later one this frame
// (its order), the other peers are not held up.
@addMethod(CR4Game)
function W3CDuelOutbox() : void
{
	var i : int;
	var blocked : array<int>;

	while (i < w3cDuelOutTo.Size())
	{
		if (W3C_PeerSeq(w3cDuelOutTo[i]) == 0)
			W3CDuelOutErase(i);
		else if (blocked.Contains(w3cDuelOutTo[i]))
			i += 1;
		else if (W3C_SendEvent(w3cDuelOutTo[i], 6, w3cDuelOutOp[i], w3cDuelOutA[i], w3cDuelOutB[i]) == 0)
		{
			blocked.PushBack(w3cDuelOutTo[i]);
			i += 1;
		}
		else
			W3CDuelOutErase(i);
	}
}

// ---- the host: challenges ----

// The challenger of the pending challenge to player id, 0 none.
@addMethod(CR4Game)
function W3CDuelIncoming(id : int) : int
{
	var c : int;

	for (c = 1; c <= 5; c += 1)
		if (w3cDuelChTo[c] == id)
			return c;
	return 0;
}

// Why a and b may not duel now (a reason code), 0 when they may. At an accept the pending challenge between them is the one.
@addMethod(CR4Game)
function W3CDuelRefusal(a : int, b : int, accept : bool) : int
{
	var bits : int;
	var area : int;

	if (a == b || !W3CDuelPresent(a) || !W3CDuelPresent(b))
		return 14;
	if (w3cDuelWith[a] != 0 || w3cDuelWith[b] != 0
		|| (!accept && (w3cDuelChTo[a] != 0 || w3cDuelChTo[b] != 0 || W3CDuelIncoming(a) != 0 || W3CDuelIncoming(b) != 0)))
		return 11;
	bits = W3CDuelBits(a) | W3CDuelBits(b);
	if ((bits & 8) != 0)
		return 10;
	if ((bits & 7) != 0)
		return 7;
	if (W3CDuelPackRecent(a) || W3CDuelPackRecent(b))
		return 9;
	area = W3CDuelArea(a);
	if (area == 0 || area != W3CDuelArea(b))
		return 6;
	if (VecDistance(W3CDuelPos(a), W3CDuelPos(b)) > W3CDuelRange())
		return 12;
	return 0;
}

@addMethod(CR4Game)
function W3CDuelHostOp(from : int, op : int, a : int, b : int) : void
{
	if (op == 1)
		W3CDuelHostChallengeOp(from, a);
	else if (op == 2)
		W3CDuelHostAccept(from, a);
	else if (op == 5)
		W3CDuelHostForfeit(from, a);
	else if (op == 6)
		W3CDuelClaim(from, a, b);
	else if (op == 8)
		W3CDuelHostCancel(from, a);
}

@addMethod(CR4Game)
function W3CDuelHostChallengeOp(ch : int, tgt : int) : void
{
	var reason : int;
	var line : string;

	line = "W3C duel challenge from " + IntToString(ch) + " to " + IntToString(tgt);
	// two players challenging each other: the second challenge counts as the accept
	if (tgt >= 1 && tgt <= 5 && w3cDuelChTo[tgt] == ch && w3cDuelChTo[ch] == 0)
	{
		W3CDuelHostAccept(ch, tgt);
		return;
	}
	reason = W3CDuelRefusal(ch, tgt, false);
	if (reason != 0)
	{
		W3CDuelRefuse(line + " refused " + W3CDuelReasonName(reason));
		W3CDuelSendTo(ch, 4, 0, reason);
		return;
	}
	w3cDuelChTo[ch] = tgt;
	w3cDuelChAt[ch] = GetEngineTimeAsSeconds();
	LogChannel('W3C', line);
	W3CDuelSendTo(tgt, 1, ch, 0);
}

@addMethod(CR4Game)
function W3CDuelHostAccept(acc : int, ch : int) : void
{
	var reason : int;
	var line : string;

	line = "W3C duel accept from " + IntToString(acc) + " of " + IntToString(ch);
	if (ch >= 1 && ch <= 5 && w3cDuelWith[acc] == ch)
		return;  // a second press while the start is on its way
	if (ch < 1 || ch > 5 || w3cDuelChTo[ch] != acc)
	{
		W3CDuelRefuse(line + " refused " + W3CDuelReasonName(13));
		W3CDuelSendTo(acc, 4, 0, 13);  // the challenge lapsed, was cancelled or never was
		return;
	}
	reason = W3CDuelRefusal(acc, ch, true);
	if (reason != 0)
	{
		W3CDuelRefuse(line + " refused " + W3CDuelReasonName(reason));
		W3CDuelHostDrop(ch, reason);
		return;
	}
	LogChannel('W3C', line);
	w3cDuelChTo[ch] = 0;
	w3cDuelWith[acc] = ch;
	w3cDuelWith[ch] = acc;
	w3cDuelLeft[acc] = W3CDuelStartPoints();
	w3cDuelLeft[ch] = W3CDuelStartPoints();
	w3cDuelFarAt[acc] = 0.0;
	w3cDuelFarAt[ch] = 0.0;
	W3CDuelClearSwings(acc);
	W3CDuelClearSwings(ch);
	LogChannel('W3C', "W3C duel host start " + IntToString(ch) + " vs " + IntToString(acc));
	W3CDuelSendTo(ch, 3, acc, 0);
	W3CDuelSendTo(acc, 3, ch, 0);
}

@addMethod(CR4Game)
function W3CDuelHostCancel(ch : int, tgt : int) : void
{
	if (tgt == 0 || w3cDuelChTo[ch] != tgt)
	{
		W3CDuelRefuse("W3C duel cancel from " + IntToString(ch) + " refused " + W3CDuelReasonName(13));
		if (w3cDuelWith[ch] == 0)
			W3CDuelSendTo(ch, 4, 0, 3);  // not a start on its way: its pending challenge is gone here
		return;
	}
	LogChannel('W3C', "W3C duel cancel from " + IntToString(ch) + " to " + IntToString(tgt));
	W3CDuelHostDrop(ch, 3);
}

@addMethod(CR4Game)
function W3CDuelHostForfeit(id : int, opp : int) : void
{
	if (opp == 0 || w3cDuelWith[id] != opp)
	{
		W3CDuelRefuse("W3C duel forfeit from " + IntToString(id) + " refused no-duel");
		if (w3cDuelWith[id] == 0)
			W3CDuelSendTo(id, 4, 0, 2);  // its duel is gone here: its own end may have been lost
		return;
	}
	W3CDuelHostEnd(id, opp, 2);
}

// Ends the pending challenge of ch: both players are told (op 4, no winner).
@addMethod(CR4Game)
function W3CDuelHostDrop(ch : int, reason : int) : void
{
	var tgt : int;

	tgt = w3cDuelChTo[ch];
	if (tgt == 0)
		return;
	w3cDuelChTo[ch] = 0;
	LogChannel('W3C', "W3C duel challenge dropped " + IntToString(ch) + " to " + IntToString(tgt) + " reason "
		+ W3CDuelReasonName(reason));
	W3CDuelSendTo(ch, 4, 0, reason);
	W3CDuelSendTo(tgt, 4, 0, reason);
}

// Ends the duel of player id: both are told, the waiting claims are dropped.
@addMethod(CR4Game)
function W3CDuelHostEnd(id : int, winner : int, reason : int) : void
{
	var other : int;

	other = w3cDuelWith[id];
	if (other == 0)
		return;
	w3cDuelWith[id] = 0;
	w3cDuelWith[other] = 0;
	W3CDuelClearHolds(id);
	W3CDuelClearHolds(other);
	LogChannel('W3C', "W3C duel host end " + IntToString(id) + " vs " + IntToString(other) + " winner "
		+ IntToString(winner) + " reason " + W3CDuelReasonName(reason));
	W3CDuelSendTo(id, 4, winner, reason);
	W3CDuelSendTo(other, 4, winner, reason);
}

// Player id is gone (or is us and leaving): its duel and its challenges end.
@addMethod(CR4Game)
function W3CDuelHostLeave(id : int, reason : int) : void
{
	var c : int;

	W3CDuelHostEnd(id, 0, reason);
	W3CDuelHostDrop(id, reason);
	c = W3CDuelIncoming(id);
	if (c != 0)
		W3CDuelHostDrop(c, reason);
}

@addMethod(CR4Game)
function W3CDuelHostReset() : void
{
	var id : int;

	for (id = 0; id < 6; id += 1)
	{
		w3cDuelChTo[id] = 0;
		w3cDuelWith[id] = 0;
		W3CDuelClearHolds(id);
	}
}

// A new duel starts with no swing of an earlier one and no waiting claim.
@addMethod(CR4Game)
function W3CDuelClearSwings(id : int) : void
{
	var j : int;

	for (j = id * 8; j < id * 8 + 8; j += 1)
		w3cDuelSwAt[j] = 0.0;
	w3cDuelSignAt[id] = 0.0;
	W3CDuelClearHolds(id);
}

@addMethod(CR4Game)
function W3CDuelClearHolds(id : int) : void
{
	w3cDuelHoldAt[id * 2] = 0.0;
	w3cDuelHoldAt[id * 2 + 1] = 0.0;
}

// ---- the host: swings and claims ----

// Every new STATE of peer id (W3CPuppetUpdate, right after W3C_PeerSeq(id)), with or without its puppet and in any area:
// a new melee or sign counter is an action, noted while it duels, with where it stood. The counter of the first STATE is an old
// action (-1 until then); a peer that is gone starts anew.
@addMethod(CR4Game)
function W3CDuelNotePeer(id : int, present : bool) : void
{
	var kind : int;
	var cnt : int;
	var prev : int;
	var pos : Vector;
	var area : int;

	W3CDuelSize();
	if (!present)
	{
		w3cDuelSwingSeq[id] = -1;
		return;
	}
	kind = (int)W3C_Peer(id, 10);
	cnt = (int)W3C_Peer(id, 11);
	prev = w3cDuelSwingSeq[id];
	w3cDuelSwingSeq[id] = cnt;
	if (prev < 0 || prev == cnt || (kind < 1 || kind > 3) || w3cDuelWith[id] == 0)  // the table is empty unless we host
		return;
	pos = Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
	area = (int)W3C_Peer(id, 5);
	W3CDuelNoteSwing(id, cnt, pos, area, kind);
}

@addMethod(CR4Game)
function W3CDuelNoteSwing(id : int, cnt : int, pos : Vector, area : int, kind : int) : void
{
	var j : int;
	var h : int;
	var k : int;

	j = id * 8 + w3cDuelSwNext[id];
	w3cDuelSwNext[id] = (w3cDuelSwNext[id] + 1) % 8;
	w3cDuelSwCnt[j] = cnt;
	w3cDuelSwAt[j] = GetEngineTimeAsSeconds();
	w3cDuelSwPos[j] = pos;
	w3cDuelSwArea[j] = area;
	w3cDuelSwUsed[j] = false;
	w3cDuelSwKind[j] = kind;
	for (h = 0; h < 2; h += 1)  // a claim that came before its swing's STATE
	{
		k = id * 2 + h;
		if (w3cDuelHoldAt[k] > 0.0 && w3cDuelHoldCnt[k] == cnt && W3CDuelSignKind(w3cDuelHoldSign[k]) == kind && w3cDuelSwAt[j] - w3cDuelHoldAt[k] <= W3CDuelClaimHold())  // an older one expires
		{
			w3cDuelHoldAt[k] = 0.0;
			W3CDuelJudge(id, w3cDuelHoldVictim[k], j, w3cDuelHoldSign[k]);
			return;
		}
	}
}

// The noted action of attacker id with counter cnt and the claim's kind (W3CDuelSignKind of its sign) that
// nothing has used yet: its index, -1 none, -2 only a used one.
@addMethod(CR4Game)
function W3CDuelFindSwing(id : int, cnt : int, sign : int, now : float) : int
{
	var j : int;
	var used : bool;
	var window : float;
	var kind : int;

	kind = W3CDuelSignKind(sign);
	window = W3CDuelSwingWindow();
	if (kind == 2)
		window = W3CDuelSignWindow();
	if (kind == 3)
		window = W3CDuelBombWindow();
	for (j = id * 8; j < id * 8 + 8; j += 1)
	{
		if (w3cDuelSwCnt[j] != cnt || w3cDuelSwKind[j] != kind || w3cDuelSwAt[j] <= 0.0 || now - w3cDuelSwAt[j] > window)
			continue;
		if (!w3cDuelSwUsed[j])
			return j;
		used = true;
	}
	if (used)
		return -2;
	return -1;
}

// The attacker's claim (op 6, or ours as the host): the victim, the swing's counter | sign * 256.
@addMethod(CR4Game)
function W3CDuelClaim(from : int, victim : int, packed : int) : void
{
	var cnt : int;
	var sign : int;
	var j : int;
	var h : int;
	var k : int;
	var now : float;
	var line : string;

	now = GetEngineTimeAsSeconds();
	cnt = packed & 255;
	sign = packed / 256;
	line = "W3C duel claim from " + IntToString(from) + " refused ";
	if (victim < 1 || victim > 5 || w3cDuelWith[from] != victim)
	{
		W3CDuelRefuse(line + "no-duel");
		return;
	}
	if (sign > 11)
	{
		W3CDuelRefuse(line + "no-swing");
		return;
	}
	j = W3CDuelFindSwing(from, cnt, sign, now);
	if (j >= 0)
	{
		W3CDuelJudge(from, victim, j, sign);
		return;
	}
	for (h = 0; h < 2 && j == -1; h += 1)  // its swing's STATE may still be on its way (-2: the swing was counted already)
	{
		k = from * 2 + h;
		if (w3cDuelHoldAt[k] == 0.0)
		{
			w3cDuelHoldCnt[k] = cnt;
			w3cDuelHoldAt[k] = now;
			w3cDuelHoldVictim[k] = victim;
			w3cDuelHoldSign[k] = sign;
			return;
		}
	}
	W3CDuelRefuse(line + "no-swing");
}

// The claim against swing j of attacker `from`: one hit per swing; rate, then the reach by the STATEs the host has.
@addMethod(CR4Game)
function W3CDuelJudge(from : int, victim : int, j : int, sign : int) : void
{
	var now : float;
	var reach : float;
	var effect : int;
	var suffix : string;
	var swing : Vector;
	var there : Vector;
	var line : string;
	var far : bool;

	now = GetEngineTimeAsSeconds();
	w3cDuelSwUsed[j] = true;
	line = "W3C duel claim from " + IntToString(from) + " refused ";
	if (((W3CDuelBits(from) | W3CDuelBits(victim)) & 8) != 0)
	{
		W3CDuelRefuse(line + "down");
		return;
	}
	if ((now - w3cDuelHitAt[from] < W3CDuelHitGap() && now >= w3cDuelHitAt[from])
		|| (sign > 0 && now - w3cDuelSignAt[from] < W3CDuelSignGap() && now >= w3cDuelSignAt[from]))
	{
		W3CDuelRefuse(line + "rate");
		return;
	}
	reach = W3CDuelHostReach();
	if (sign > 0)
		reach = W3CDuelSignReach(sign, false) + 2.0;  // as a swing's: plus 2 m for both moving; no facing check, the caster turns during the cast
	swing = w3cDuelSwPos[j];
	there = W3CDuelPos(victim);
	if (sign >= 5)  // a bomb or a bolt flies from a ledge or down a slope: its reach is in 3D, no height cap
		far = VecDistance(swing, there) > reach;
	else
		far = VecDistance2D(swing, there) > reach || AbsF(swing.Z - there.Z) > W3CDuelHostHeight();
	if (w3cDuelSwArea[j] == 0 || w3cDuelSwArea[j] != W3CDuelArea(victim) || far)
	{
		W3CDuelRefuse(line + "reach");
		return;
	}
	w3cDuelHitAt[from] = now;
	if (sign > 0)
	{
		w3cDuelSignAt[from] = now;
		suffix = " sign " + IntToString(sign);
	}
	w3cDuelLeft[victim] -= 1;
	LogChannel('W3C', "W3C duel claim from " + IntToString(from) + " on " + IntToString(victim) + " swing "
		+ IntToString(w3cDuelSwCnt[j]) + " accepted, " + IntToString(w3cDuelLeft[victim]) + " left" + suffix);
	if (w3cDuelLeft[victim] <= 0)
		W3CDuelHostEnd(from, from, 1);  // the tenth hit: knock-out, no op 7
	else
	{
		effect = W3CDuelSignEffect(sign);
		W3CDuelSendTo(victim, 7, from, w3cDuelLeft[victim] + effect * 256);
	}
}

// ---- the host: every frame ----

@addMethod(CR4Game)
function W3CDuelHostTick(now : float) : void
{
	var id : int;
	var k : int;
	var tgt : int;

	for (id = 1; id <= 5; id += 1)
	{
		tgt = w3cDuelChTo[id];
		if (tgt != 0 && (!W3CDuelPresent(id) || !W3CDuelPresent(tgt)))
			W3CDuelHostDrop(id, 4);
		else if (tgt != 0 && now - w3cDuelChAt[id] > W3CDuelLapse())
			W3CDuelHostDrop(id, 13);
		if (w3cDuelWith[id] > id)  // each pair once
			W3CDuelHostCheck(id, w3cDuelWith[id], now);
	}
	for (k = 2; k < 12; k += 1)
		if (w3cDuelHoldAt[k] > 0.0 && now - w3cDuelHoldAt[k] > W3CDuelClaimHold())
		{
			w3cDuelHoldAt[k] = 0.0;
			W3CDuelRefuse("W3C duel claim from " + IntToString(k / 2) + " refused no-swing");
		}
}

// The ends of a running duel that are the host's (design section 4 step 4).
@addMethod(CR4Game)
function W3CDuelHostCheck(a : int, b : int, now : float) : void
{
	var bits : int;
	var reason : int;
	var apart : bool;

	if (!W3CDuelPresent(a) || !W3CDuelPresent(b))
		reason = 4;
	else if (W3CDuelArea(a) == 0 || W3CDuelArea(a) != W3CDuelArea(b))
		reason = 6;
	else
	{
		bits = W3CDuelBits(a) | W3CDuelBits(b);
		apart = VecDistance(W3CDuelPos(a), W3CDuelPos(b)) > W3CDuelFarDistance();
		if (!apart)
			w3cDuelFarAt[a] = 0.0;
		else if (w3cDuelFarAt[a] == 0.0)
			w3cDuelFarAt[a] = now;
		if ((bits & 8) != 0)
			reason = 10;
		else if ((bits & 7) != 0)
			reason = 7;
		else if (W3CDuelPackRecent(a) || W3CDuelPackRecent(b))
			reason = 9;
		else if ((a != W3C_PlayerId() && now - thePlayer.W3CPuppetSeqTime(a) > W3CDuelQuietTime())
			|| (b != W3C_PlayerId() && now - thePlayer.W3CPuppetSeqTime(b) > W3CDuelQuietTime()))
			reason = 8;
		else if (apart && now - w3cDuelFarAt[a] > W3CDuelFarTime())
			reason = 5;
	}
	if (reason != 0)
		W3CDuelHostEnd(a, 0, reason);
}

// ---- events ----

// A DUEL event from `from` (w3c_mob.ws): ops 1, 3, 4 and 7 only from the current authority, the host takes ops 1, 2, 5, 6
// and 8 from members only for its table.
@addMethod(CR4Game)
function W3CDuelEvent(from : int, op : int, a : int, b : int) : void
{
	var auth : int;
	var why : string;

	W3CDuelSize();
	auth = W3CWorldAuthority();
	if (W3C_Status() != 2 || W3C_PlayerId() == 0)
		why = "no-session";
	else if (auth == 0 && (from == W3C_PlayerId() || !W3CDuelPresent(from) || op == 3 || op == 4 || op == 7))
		why = "not-member";
	else if (auth != 0 && (from != auth || op == 2 || op == 5 || op == 6 || op == 8))
		why = "not-authority";
	if (why != "")
	{
		W3CDuelRefuse("W3C duel op " + IntToString(op) + " refused " + why + " from " + IntToString(from));
		return;
	}
	if (from == auth || from == w3cDuelOpp)
		w3cDuelHeard = GetEngineTimeAsSeconds();
	if (auth == 0)
		W3CDuelHostOp(from, op, a, b);
	else
		W3CDuelOwn(op, a, b);
}

// ---- our own game: what the authority (or we, as the host) told us ----

@addMethod(CR4Game)
function W3CDuelOwn(op : int, a : int, b : int) : void
{
	if (op == 1)
		W3CDuelIncomingChallenge(a);
	else if (op == 3)
		W3CDuelBegin(a);
	else if (op == 4)
		W3CDuelOwnEnd(a, b);
	else if (op == 7)
		W3CDuelApplyHit(a, b);
}

// A duel or a challenge begins for us: whose, and when.
@addMethod(CR4Game)
function W3CDuelPending() : void
{
	w3cDuelAuth = W3CWorldAuthority();
	w3cDuelMyId = W3C_PlayerId();
	w3cDuelHeard = GetEngineTimeAsSeconds();
	w3cDuelPendingAt = w3cDuelHeard;
}

@addMethod(CR4Game)
function W3CDuelIncomingChallenge(ch : int) : void
{
	if (ch < 1 || ch > 5 || ch == W3C_PlayerId())
	{
		W3CDuelRefuse("W3C duel op 1 refused not-a-player from " + IntToString(ch));
		return;
	}
	if (w3cDuelOpp != 0 || w3cDuelFrom != 0)
		return;
	if (w3cDuelTo == ch)
	{
		W3CDuelRequest(2, ch);  // crossed challenges: the host starts the duel on the second one, our accept is the same
		return;
	}
	w3cDuelFrom = ch;
	W3CDuelPending();
	LogChannel('W3C', "W3C duel challenged by " + IntToString(ch));
	W3CDuelNotice("Player " + IntToString(ch) + " challenges you to a duel");
}

// Our health to the full ten points, a no-save lock, the opponent's puppet hostile.
@addMethod(CR4Game)
function W3CDuelBegin(opp : int) : void
{
	if (w3cDuelOpp != 0 || opp < 1 || opp > 5)
		return;
	if (opp == W3C_PlayerId() || (opp != w3cDuelTo && opp != w3cDuelFrom))
	{
		W3CDuelRefuse("W3C duel op 3 refused not-asked from " + IntToString(opp));  // we neither asked nor were asked
		return;
	}
	w3cDuelFrom = 0;
	w3cDuelTo = 0;
	w3cDuelOpp = opp;
	w3cDuelEffectAt[1] = 0.0;
	w3cDuelEffectAt[2] = 0.0;
	w3cDuelEffectAt[6] = 0.0;
	thePlayer.W3CDuelSignForget();  // a sign pressed before the duel claims nothing in it
	W3CDuelPending();
	// Getting up from an earlier duel's knock-out: the health now is not ours to remember. The earlier start health stays
	// and w3cDuelKnocked too, so that knock-out's getting up still restores it and releases the one lock. Down outside a
	// duel (a fall before the host knew): we get up at M4's health, so that is the one to give back at the end.
	if (!w3cDuelKnocked && !thePlayer.W3CDuelIsDown())
		w3cDuelStartHealth = thePlayer.GetStat(BCS_Vitality);
	else if (!w3cDuelKnocked)
		w3cDuelStartHealth = thePlayer.GetStatMax(BCS_Vitality) * W3CHealthUpPercent() / 100.0;
	if (!w3cDuelLocked)
	{
		CreateNoSaveLock("w3c_duel", w3cDuelLock, true, false);
		w3cDuelLocked = true;
	}
	thePlayer.ForceSetStat(BCS_Vitality, thePlayer.GetStatMax(BCS_Vitality));
	W3CDuelHostile();
	LogChannel('W3C', "W3C duel start " + IntToString(W3C_PlayerId()) + " vs " + IntToString(opp));
	W3CDuelNotice("Duel with Player " + IntToString(opp) + ": start");
}

// The opponent's puppet is hostile for the duel (it stays invulnerable: the hits are ours); a puppet that respawned
// meanwhile is made hostile again.
@addMethod(CR4Game)
function W3CDuelHostile() : void
{
	var puppet : CNewNPC;

	if (w3cDuelOpp == 0)
		return;
	puppet = thePlayer.W3CDuelPuppet(w3cDuelOpp);
	if (puppet && puppet != w3cDuelPuppet)
	{
		puppet.SetTemporaryAttitudeGroup('hostile_to_player', AGP_Default);
		puppet.SetAttackableByPlayerPersistent(true);  // else vanilla AllowAttack refuses the swing (docs/re 4.3b)
		puppet.SetTatgetableByPlayer(true);  // a target only in the duel (W3CPuppetNeutralise)
		w3cDuelPuppet = puppet;
	}
}

// A hit on us (op 7): the health is the duel points left, 10 % of the maximum each. Only the opponent's, only from the
// authority (W3CDuelEvent); the damage manager is not used, so our dodge, parry and Quen have no say (rule 6).
@addMethod(CR4Game)
function W3CDuelApplyHit(attacker : int, packed : int) : void
{
	var why : string;
	var left : int;
	var effect : int;

	left = packed & 255;
	effect = packed / 256;
	if (w3cDuelOpp == 0)
		why = "no-duel";
	else if (attacker != w3cDuelOpp)
		why = "not-opponent";
	else if (left < 1 || left >= W3CDuelStartPoints())
		why = "points";
	if (why != "")
	{
		W3CDuelRefuse("W3C duel op 7 refused " + why + " from " + IntToString(attacker));
		return;
	}
	thePlayer.ForceSetStat(BCS_Vitality, thePlayer.GetStatMax(BCS_Vitality) * (float)left / (float)W3CDuelStartPoints());
	LogChannel('W3C', "W3C duel hit from " + IntToString(attacker) + ", " + IntToString(left) + " left");
	if (effect != 0)
		W3CDuelEffect(effect);
}

// The effect of a sign hit on us (docs/re 4.3c, 4.3d): codes of shared/protocol.h w3c_effect, 2 burning, 5 stagger and 6
// slowdown only. One effect group per W3CMobEffectCooldown(), as the monsters' (T121). Stagger is vanilla's buff, which
// costs no health; fire is the FX alone (no burning buff), stopped by W3CDuelFireTick; slowdown is EET_SlowdownFrost for 2 s
// (no health cost), removed with the duel by W3CDuelFireTick.
@addMethod(CR4Game)
function W3CDuelEffect(code : int) : void
{
	var group : int;
	var now : float;
	var result : EEffectInteract;
	var params : SCustomEffectParams;
	var outcome : string;

	if (code != 2 && code != 5 && code != 6)
	{
		LogChannel('W3C', "W3C duel effect " + IntToString(code) + " unknown");
		return;
	}
	now = GetEngineTimeAsSeconds();
	group = W3CMobEffectGroup(code);
	if (w3cDuelEffectAt[group] > 0.0 && now - w3cDuelEffectAt[group] < W3CMobEffectCooldown() && now >= w3cDuelEffectAt[group])
	{
		LogChannel('W3C', "W3C duel effect " + IntToString(code) + " cooling");
		return;
	}
	outcome = "applied";
	if (code == 5)
	{
		result = thePlayer.AddEffectDefault(EET_Stagger, NULL, "w3c_duel");  // actor.ws:3909
		if (!EffectInteractionSuccessfull(result))  // effectTypes.ws:109
			outcome = "denied";
	}
	else if (code == 6)
	{
		params.effectType = EET_SlowdownFrost;  // effectTypes.ws:187
		params.creator = thePlayer;
		params.sourceName = "w3c_duel";
		params.duration = 2.0;
		result = thePlayer.AddEffectCustom(params);  // actor.ws:3900, SCustomEffectParams effectTypes.ws:9
		if (!EffectInteractionSuccessfull(result))
			outcome = "denied";
	}
	else if (!thePlayer.IsEffectActive('critical_burning'))  // entity.ws:270; a real fire's FX is not ours to stop
	{
		thePlayer.PlayEffect('critical_burning');  // entity.ws:261
		w3cDuelFireStopAt = now + 2.0;
	}
	if (outcome == "applied")
		w3cDuelEffectAt[group] = now;
	LogChannel('W3C', "W3C duel effect " + IntToString(code) + " " + outcome);
}

// The fire of a duel Igni hit ends after 2 s, or with the duel: nothing else stops it (docs/re 4.3c). A duel Yrden's
// slowdown ends by itself after 2 s; a duel's end removes it at once.
@addMethod(CR4Game)
function W3CDuelFireTick(now : float, force : bool) : void
{
	if (w3cDuelFireStopAt > 0.0 && (force || now >= w3cDuelFireStopAt))
	{
		thePlayer.StopEffect('critical_burning');  // entity.ws:263
		w3cDuelFireStopAt = 0.0;
	}
	if (force)
		thePlayer.RemoveBuff(EET_SlowdownFrost, true, "w3c_duel");  // actor.ws:3924; a no-op without that buff
}

// op 4: the duel ends, or the pending challenge does.
@addMethod(CR4Game)
function W3CDuelOwnEnd(winner : int, reason : int) : void
{
	if (w3cDuelOpp != 0)
	{
		W3CDuelFinish(winner, reason);
		return;
	}
	if (w3cDuelFrom == 0 && w3cDuelTo == 0)
		return;
	if (reason == 14 || (reason >= 6 && reason <= 7) || (reason >= 9 && reason <= 12))  // a refusal: of our own challenge
	{
		if (w3cDuelTo != 0)
			w3cDuelTo = 0;  // a challenge to us that came meanwhile stays
		else
			w3cDuelFrom = 0;  // the refusal of our accept
	}
	else if (w3cDuelFrom != 0 && w3cDuelTo != 0)
		w3cDuelFrom = 0;  // the host ends the incoming challenge first (our own goes on until its own end)
	else
	{
		w3cDuelFrom = 0;
		w3cDuelTo = 0;
	}
	LogChannel('W3C', "W3C duel challenge ended " + W3CDuelReasonName(reason));
	W3CDuelNotice("Duel challenge ended: " + W3CDuelReasonName(reason));
}

// Every end of our duel: the puppet neutral, then the health and the lock, or (the loser) the knock-out first.
@addMethod(CR4Game)
function W3CDuelFinish(winner : int, reason : int) : void
{
	var opp : int;
	var puppet : CNewNPC;
	var knock : bool;

	opp = w3cDuelOpp;
	w3cDuelEndedAt = GetEngineTimeAsSeconds();
	W3CDuelFireTick(w3cDuelEndedAt, true);
	LogChannel('W3C', "W3C duel end " + IntToString(W3C_PlayerId()) + " vs " + IntToString(opp) + " winner "
		+ IntToString(winner) + " reason " + W3CDuelReasonName(reason));
	if (winner != 0)
		W3CDuelNotice("Player " + IntToString(winner) + " wins the duel");
	else
		W3CDuelNotice("Duel ended: " + W3CDuelReasonName(reason));
	puppet = thePlayer.W3CDuelPuppet(opp);
	if (puppet)
		thePlayer.W3CDuelNeutralise(opp, puppet);
	w3cDuelPuppet = NULL;
	w3cDuelOpp = 0;
	w3cDuelAuth = 0;
	knock = reason == 1 && winner != 0 && winner != W3C_PlayerId() && thePlayer.W3CDuelCanKnockOut();
	if (reason == 1 && winner != W3C_PlayerId() && !knock)
		LogChannel('W3C', "W3C duel knockout skipped");
	if (knock)
	{
		w3cDuelKnocked = true;  // the health and the lock wait until we are up (W3CDuelKnockDone)
		LogChannel('W3C', "W3C duel knockout");
		thePlayer.W3CDuelKnockOut();
	}
	else if (thePlayer.W3CDuelIsDown())
	{
		w3cDuelKnocked = true;  // down outside the duel (M4): its getting up restores the health and releases the lock
		LogChannel('W3C', "W3C duel cleanup waits, down");
	}
	else
		W3CDuelCleanup();
}

// The health back to what it was at the start, and only then the no-save lock.
@addMethod(CR4Game)
function W3CDuelCleanup() : void
{
	var released : string;

	w3cDuelKnocked = false;
	if (thePlayer.IsAlive())
		thePlayer.ForceSetStat(BCS_Vitality, w3cDuelStartHealth);
	released = "no lock";
	if (w3cDuelLocked)
	{
		ReleaseNoSaveLock(w3cDuelLock);
		w3cDuelLocked = false;
		released = "lock released";
	}
	LogChannel('W3C', "W3C duel cleanup health " + IntToString(RoundMath(thePlayer.GetStat(BCS_Vitality))) + " " + released);
}

// W3CHealthTick, when we get up: after a duel's knock-out the start health, in place of M4's 30 %.
@addMethod(CR4Game)
function W3CDuelUpHealth(normal : float) : float
{
	if (w3cDuelKnocked)
		return w3cDuelStartHealth;
	return normal;
}

// W3CHealthTick, at its end (the mode is as M4 wants it by then): once we are up, the duel's cleanup finishes.
@addMethod(CR4Game)
function W3CDuelKnockDone(up : bool) : void
{
	if (w3cDuelKnocked && up)
		W3CDuelCleanup();
}

// What vanilla's OnDeath checks before it knocks the player out instead of killing it (player.ws:1068, docs/re section 4.4).
@addMethod(CR4Player)
function W3CDuelCanKnockOut() : bool
{
	var agent : CMovingPhysicalAgentComponent;

	agent = (CMovingPhysicalAgentComponent)GetMovingAgentComponent();
	if (!agent)
		return false;
	return IsAlive() && !IsUsingVehicle() && !IsSwimming() && agent.GetSubmergeDepth() > -0.5;
}

// The knock-out as M4 does it (T137), also inside the 15 s grace after getting up: W3CHealthTick sees us down.
@addMethod(CR4Player)
function W3CDuelKnockOut() : void
{
	SetImmortalityMode(AIM_Unconscious, AIC_Fistfight);
	w3cDownMode = true;
	Kill('w3c_duel', false);
}

// ---- the trigger and our swings ----

// The Duel toggle (w3c_menu.ws): by our state, in this order, forfeit, accept, cancel, challenge.
@addMethod(CR4Game)
function W3CDuelToggle() : void
{
	var target : int;
	var ago : float;
	var wait : int;

	W3CDuelSize();
	W3CDuelPauseCheck(GetEngineTimeAsSeconds());
	ago = GetEngineTimeAsSeconds() - w3cDuelEndedAt;
	if (W3C_Status() != 2 || W3C_PlayerId() == 0)
		W3CDuelNotice("Duel: not in a session");
	else if (w3cDuelOpp != 0)
		W3CDuelRequest(5, w3cDuelOpp);
	else if (w3cDuelFrom != 0)
		W3CDuelRequest(2, w3cDuelFrom);
	else if (w3cDuelTo != 0)
		W3CDuelRequest(8, w3cDuelTo);
	else if (w3cDuelEndedAt > 0.0 && ago >= 0.0 && ago < W3CDuelToggleGuard())  // only a NEW challenge waits
	{
		wait = (int)(W3CDuelToggleGuard() - ago);
		if ((float)wait < W3CDuelToggleGuard() - ago)
			wait += 1;  // rounded up
		LogChannel('W3C', "W3C duel toggle ignored, ended " + IntToString(RoundMath(ago)) + " s ago");
		W3CDuelNotice("Duel: wait " + IntToString(wait) + " s to challenge again");
	}
	else
	{
		target = W3CDuelNearest();
		if (target == 0)
			W3CDuelNotice("Duel: no player within " + IntToString((int)W3CDuelRange()) + " m");
		else
			W3CDuelRequest(1, target);
	}
}

// The nearest present player in our area within W3CDuelRange(), 0 none.
@addMethod(CR4Game)
function W3CDuelNearest() : int
{
	var id : int;
	var best : int;
	var area : int;
	var dist : float;
	var d : float;
	var here : Vector;

	area = W3CDuelArea(W3C_PlayerId());
	here = thePlayer.GetWorldPosition();
	dist = W3CDuelRange();
	for (id = 1; id <= 5; id += 1)
	{
		if (id == W3C_PlayerId() || !W3CDuelPresent(id) || area == 0 || W3CDuelArea(id) != area)
			continue;
		d = VecDistance(here, W3CDuelPos(id));
		if (d <= dist)
		{
			dist = d;
			best = id;
		}
	}
	return best;
}

// Our request as a member goes to the authority; as the host it is the table's own.
@addMethod(CR4Game)
function W3CDuelRequest(op : int, a : int) : void
{
	var auth : int;

	W3CDuelSize();
	auth = W3CWorldAuthority();
	if (op == 1)  // before the host's answer: its refusal comes as op 4 and clears it
	{
		w3cDuelTo = a;
		W3CDuelPending();
	}
	if (auth == 0)
	{
		W3CDuelHostOp(W3C_PlayerId(), op, a, 0);
		return;
	}
	if (W3C_SendEvent(auth, 6, op, a, 0) == 0)
	{
		if (op == 1)
			w3cDuelTo = 0;
		W3CDuelNotice("Duel: not now, try again");
	}
}

// Our own melee action, kind 1 (W3CActionNote), in a duel: does the swing reach the opponent's puppet? The attacker's game
// decides that, as the authority does for a monster's swing (design section 2).
@addMethod(CR4Player)
function W3CDuelOwnSwing() : void
{
	var opp : int;
	var puppet : CNewNPC;
	var mine : Vector;
	var theirs : Vector;
	var dist : float;
	var dz : float;
	var angle : float;
	var why : string;

	opp = theGame.W3CDuelOpponent();
	if (opp == 0)
		return;
	puppet = W3CDuelPuppet(opp);
	if (!puppet)
	{
		theGame.W3CDuelRefuse("W3C duel swing " + IntToString(w3cActionSeq) + " missed no-puppet");
		return;
	}
	mine = GetWorldPosition();
	theirs = puppet.GetWorldPosition();
	dist = VecDistance2D(mine, theirs);
	dz = AbsF(mine.Z - theirs.Z);
	angle = AbsF(AngleDistance(GetHeading(), VecHeading(theirs - mine)));
	why = "";
	if (dist > W3CDuelReach() || dz > W3CDuelHostHeight())
		why = "reach";
	else if (angle > 60.0)
		why = "facing";
	else if (!W3CMobLineClear(mine, theirs))
		why = "line";
	if (why != "")  // why a swing in a duel claims nothing (D11 reads these)
	{
		theGame.W3CDuelRefuse("W3C duel swing " + IntToString(w3cActionSeq) + " missed " + why + ": dist "
			+ FloatToStringPrec(dist, 2) + ", dz " + FloatToStringPrec(dz, 2) + ", angle " + FloatToStringPrec(angle, 1));
		return;
	}
	theGame.W3CDuelOwnClaim(opp, w3cActionSeq, 0);
}

// A sign we cast (OnSignCastPerformed, vanilla playerWitcher.ws:9557; our press, W3CActionNote(2), noted the counter): in
// a duel, does an Aard, Igni, Yrden or Axii reach the opponent's puppet? Same decision as a swing's, with the sign's own reach and cone.
@wrapMethod(W3PlayerWitcher)
function OnSignCastPerformed(signType : ESignType, isAlternate : bool)
{
	wrappedMethod(signType, isAlternate);
	W3CDuelOwnSign(signType, isAlternate);
}

@addMethod(CR4Player)
function W3CDuelOwnSign(signType : ESignType, alt : bool) : void
{
	var opp : int;
	var sign : int;
	var cnt : int;
	var puppet : CNewNPC;
	var mine : Vector;
	var theirs : Vector;
	var dist : float;
	var dz : float;
	var angle : float;
	var reach : float;
	var why : string;
	var axii : W3AxiiEntity;

	cnt = w3cSignPending - 1;
	w3cSignPending = 0;  // one claim per press: the fallback throw's second call of the same cast finds nothing
	opp = theGame.W3CDuelOpponent();
	if (opp == 0 || cnt < 0)
		return;
	if (signType == ST_Aard)
		sign = 1;
	else if (signType == ST_Igni)
		sign = 2;
	else if (signType == ST_Yrden && !alt)  // the alternate Yrden places its trap after the channel, past the claim window
		sign = 3;
	else if (signType == ST_Axii && !alt)
		sign = 4;
	else
		return;
	puppet = W3CDuelPuppet(opp);
	if (!puppet)
	{
		theGame.W3CDuelRefuse("W3C duel sign " + IntToString(cnt) + " missed no-puppet");
		return;
	}
	mine = GetWorldPosition();
	theirs = puppet.GetWorldPosition();
	dist = VecDistance2D(mine, theirs);
	dz = AbsF(mine.Z - theirs.Z);
	angle = AbsF(AngleDistance(GetHeading(), VecHeading(theirs - mine)));
	why = "";
	reach = W3CDuelSignReach(sign, alt);
	if (sign == 3)  // the trap lies at the caster: its range, capped as the host's
		reach = MinF(W3CDuelYrdenRange(), reach);
	if (sign == 4)
		axii = (W3AxiiEntity)GetWitcherPlayer().GetSignEntity(ST_Axii);  // playerWitcher.ws:2246
	if (dist > reach || dz > W3CDuelHostHeight())
		why = "reach";
	else if (angle > W3CDuelSignHalfCone(sign, alt))
		why = "facing";
	else if (!W3CMobLineClear(mine, theirs))
		why = "line";
	else if (sign == 4 && axii && !axii.W3CAxiiHas(puppet))  // vanilla's Axii affects only the targets it picked. A real cast
		why = "target";  // has its entity at the hook (docs/re 4.3d); only duel_sign_attack's simulated hook has none
	if (why != "")
	{
		theGame.W3CDuelRefuse("W3C duel sign " + IntToString(cnt) + " missed " + why + ": dist "
			+ FloatToStringPrec(dist, 2) + ", dz " + FloatToStringPrec(dz, 2) + ", angle " + FloatToStringPrec(angle, 1));
		return;
	}
	theGame.W3CDuelOwnClaim(opp, cnt, sign);
}

// Yrden's trap range as vanilla computes it (yrdenEntity.ws:146-153, 962-973): the sign's range, times the skill s42's
// modifier, times the Gryphon set's trigger scale.
@addMethod(CR4Player)
function W3CDuelYrdenRange() : float
{
	var range : float;
	var attr : SAbilityAttributeValue;
	var min : SAbilityAttributeValue;
	var max : SAbilityAttributeValue;

	range = CalculateAttributeValue(GetSkillAttributeValue(S_Magic_3, 'range', false, true));  // r4Player.ws:12151
	if (CanUseSkill(S_Magic_s42))  // r4Player.ws:12201
	{
		attr = GetSkillAttributeValue(S_Magic_s42, 'range', false, true);
		range *= 1 + attr.valueMultiplicative * GetSkillLevel(S_Magic_s42);  // r4Player.ws:12029
	}
	if (GetWitcherPlayer().IsSetBonusActive(EISB_Gryphon_2))  // playerWitcher.ws:10958
	{
		theGame.GetDefinitionsManager().GetAbilityAttributeValue('GryphonSetBonusYrdenEffect', 'trigger_scale', min, max);  // definitionsManager.ws:214
		if (min.valueAdditive > 0.0)  // a missing definition must not shrink the trap to nothing
			range *= min.valueAdditive;
	}
	return range;
}

// Is npc one of the targets this Axii picked (axiiEntity.ws:21, 169-220; the hook fires in its OnEnded, :386)?
@addMethod(W3AxiiEntity)
function W3CAxiiHas(npc : CActor) : bool
{
	return targets.Contains(npc);
}

@addMethod(CR4Player)
function W3CDuelSignForget() : void
{
	w3cSignPending = 0;
	w3cBombPending = 0;
	w3cBoltPending = 0;
}

@addField(CR4Player)
var w3cSignPending : int;  // the counter of our last sign press + 1 until its cast claims it (W3CActionNote), 0 none

@addField(CR4Player)
var w3cBombPending : int;  // the counter of our last bomb throw + 1 until a blast claims it (W3CDuelBombThrown), 0 none

@addField(CR4Player)
var w3cBombAt : float;  // engine seconds of that throw

@addField(CR4Player)
var w3cBombPos : Vector;  // where we stood at that throw: the host judges its own bomb from there, as a member's from its STATE

// The release of our bomb (BombThrowRelease, w3c_action.ws, after W3CActionNote(3)): in a duel its blast may claim the
// action just noted. It runs once per throw, on the change of throwStage to TS_End (docs/re 4.3e).
@addMethod(CR4Player)
function W3CDuelBombThrown() : void
{
	var now : float;

	if (theGame.W3CDuelOpponent() == 0)
		return;
	now = theGame.GetEngineTimeAsSeconds();
	w3cBombPending = w3cActionSeq + 1;
	w3cBombAt = now;
	w3cBombPos = GetWorldPosition();
}

// A bomb of ours blew at pos (the W3Petard.ProcessEffect wrap below) with the sign of its kind and the blast's range: does it
// reach the opponent's puppet? Hit directly, or inside the range, within the height and in line of sight. A cluster child's miss keeps the
// pending (another child may still hit), any other miss clears it; it lapses after W3CDuelBombWindow().
@addMethod(CR4Player)
function W3CDuelBombBlast(sign : int, pos : Vector, hit : CGameplayEntity, range : float, cluster : bool) : void
{
	var opp : int;
	var cnt : int;
	var now : float;
	var puppet : CNewNPC;
	var struck : CNewNPC;
	var theirs : Vector;
	var dist : float;
	var dz : float;
	var how : string;
	var why : string;

	cnt = w3cBombPending - 1;
	now = theGame.GetEngineTimeAsSeconds();
	opp = theGame.W3CDuelOpponent();
	if (opp == 0 || cnt < 0 || now - w3cBombAt > W3CDuelBombWindow() || now < w3cBombAt)
	{
		w3cBombPending = 0;
		return;
	}
	puppet = W3CDuelPuppet(opp);
	if (!puppet)
	{
		if (!cluster)
			w3cBombPending = 0;
		theGame.W3CDuelRefuse("W3C duel bomb " + IntToString(cnt) + " missed no-puppet");
		return;
	}
	theirs = puppet.GetWorldPosition();
	dist = VecDistance2D(pos, theirs);
	dz = AbsF(pos.Z - theirs.Z);
	struck = (CNewNPC)hit;
	how = "direct";
	why = "";
	if (struck != puppet)
	{
		how = "blast";
		if (dist > range || dz > W3CDuelHostHeight())
			why = "reach";
		else if (!W3CMobLineClear(pos, theirs))
			why = "line";
	}
	if (why != "")
	{
		if (!cluster)  // only another child of a cluster bomb can still hit
			w3cBombPending = 0;
		theGame.W3CDuelRefuse("W3C duel bomb " + IntToString(cnt) + " missed " + why + ": dist "
			+ FloatToStringPrec(dist, 2) + ", dz " + FloatToStringPrec(dz, 2) + ", range " + FloatToStringPrec(range, 1));
		return;
	}
	w3cBombPending = 0;
	LogChannel('W3C', "W3C duel bomb " + IntToString(cnt) + " sign " + IntToString(sign) + " " + how + ": dist "
		+ FloatToStringPrec(dist, 2));
	theGame.W3CDuelOwnClaim(opp, cnt, sign);
}

@addField(CR4Player)
var w3cBoltPending : int;  // the counter of our last crossbow shot + 1 until a bolt of it hits the puppet (W3CDuelBoltShot), 0 none

@addField(CR4Player)
var w3cBoltAt : float;  // engine seconds of that shot

@addField(CR4Player)
var w3cBoltPos : Vector;  // where we stood at that shot: the host judges its own bolt from there

@addMethod(CR4Player)
function W3CDuelBoltPos() : Vector
{
	return w3cBoltPos;
}

// Our crossbow shot (RangedWeapon.OnWeaponShootStart, w3c_action.ws, after W3CActionNote(3)): in a duel a bolt of it that
// hits the opponent's puppet claims the action just noted (docs/m7-design.md section 10).
@addMethod(CR4Player)
function W3CDuelBoltShot() : void
{
	if (theGame.W3CDuelOpponent() == 0)
		return;
	w3cBoltPending = w3cActionSeq + 1;
	w3cBoltAt = theGame.GetEngineTimeAsSeconds();
	w3cBoltPos = GetWorldPosition();
}

// A bolt of ours reached victim (the W3BoltProjectile.ProcessDamageAction wrap below; a miss calls nothing): the opponent's
// puppet claims the pending shot once, sign 11. Another victim keeps it (a Split Bolt's other bolt may still hit the puppet).
@addMethod(CR4Player)
function W3CDuelBoltHit(victim : CGameplayEntity) : void
{
	var opp : int;
	var cnt : int;
	var now : float;
	var puppet : CNewNPC;

	cnt = w3cBoltPending - 1;
	if (cnt < 0)
		return;
	now = theGame.GetEngineTimeAsSeconds();
	opp = theGame.W3CDuelOpponent();
	if (opp == 0 || now - w3cBoltAt > W3CDuelBombWindow() || now < w3cBoltAt)
	{
		w3cBoltPending = 0;
		return;
	}
	puppet = W3CDuelPuppet(opp);
	if (!puppet || (CNewNPC)victim != puppet)
		return;
	w3cBoltPending = 0;
	LogChannel('W3C', "W3C duel bolt " + IntToString(cnt) + " hit: dist " + FloatToStringPrec(VecDistance(w3cBoltPos,
		puppet.GetWorldPosition()), 2));
	theGame.W3CDuelOwnClaim(opp, cnt, 11);
}

// playerBoltProjectile.ws:55, called once per actor a bolt reaches (docs/re 4.3f). Ours in a duel: handed to the player
// after vanilla's action, which our ProcessAction wrap swallows on a player puppet (w3c_mob.ws), as a sign's cast is.
@wrapMethod(W3BoltProjectile)
function ProcessDamageAction(victim : CGameplayEntity, pos : Vector, boneName : name)
{
	var ours : bool;

	ours = false;
	if (thePlayer && caster == thePlayer)
		ours = true;
	wrappedMethod(victim, pos, boneName);
	if (ours)
		thePlayer.W3CDuelBoltHit(victim);
}

// petard.ws:571. Our own bomb in a duel: its kind and blast, handed to the player (a parent of cluster bombs blows nothing).
// Vanilla's water drop (petard.ws:584: isInWater and isInDeepWater are private, stopCollisions is set before the call by
// StopFlying) cannot be read: a bomb lost in water may still claim.
@wrapMethod(W3Petard)
function ProcessEffect(optional explosionPosition : Vector, optional collidedTarget : CGameplayEntity)
{
	W3CDuelBombReport(explosionPosition, collidedTarget);
	wrappedMethod(explosionPosition, collidedTarget);
}

@addMethod(W3Petard)
function W3CDuelBombReport(explosionPosition : Vector, collidedTarget : CGameplayEntity) : void
{
	var sign : int;
	var pos : Vector;
	var range : float;

	if (GetOwner() != thePlayer || thePlayer.w3cBombPending == 0)
		return;
	if (!isCluster && !ignoreBombSkills && (W3PlayerWitcher)GetOwner() && GetWitcherPlayer().CanUseSkill(S_Alchemy_s11) && !HasTag('Snowball'))
		return;  // vanilla's condition (petard.ws:609): it splits into clusters and blows nothing itself
	sign = W3CDuelBombSign(itemName);
	if (sign == 0)
		return;
	pos = explosionPosition;
	if (pos == Vector(0, 0, 0))  // as petard.ws:616
		pos = GetWorldPosition();
	range = MinF(MaxF(GetImpactRange(), GetAoERange()), 5.0);
	thePlayer.W3CDuelBombBlast(sign, pos, collidedTarget, range, isCluster);
}

// The claim of our swing: to the host, or (we are the host) noted and judged here.
@addMethod(CR4Game)
function W3CDuelOwnClaim(victim : int, cnt : int, sign : int) : void
{
	var auth : int;
	var kind : int;
	var suffix : string;
	var pos : Vector;

	W3CDuelSize();
	auth = W3CWorldAuthority();
	if (auth == 0)
	{
		kind = W3CDuelSignKind(sign);
		pos = thePlayer.GetWorldPosition();
		if (sign == 11)
			pos = thePlayer.W3CDuelBoltPos();  // where the bolt left, as a member's shot is noted from its STATE
		else if (kind == 3)
			pos = thePlayer.w3cBombPos;  // where the bomb left, as a member's throw is noted from its STATE
		W3CDuelNoteSwing(W3C_PlayerId(), cnt, pos, W3CDuelArea(W3C_PlayerId()), kind);
		W3CDuelClaim(W3C_PlayerId(), victim, cnt + sign * 256);
		return;
	}
	if (sign > 0)
		suffix = " sign " + IntToString(sign);
	if (W3C_SendEvent(auth, 6, 6, victim, cnt + sign * 256) != 0)
		LogChannel('W3C', "W3C duel claim sent on " + IntToString(victim) + " swing " + IntToString(cnt) + suffix);
	else
		W3CDuelRefuse("W3C duel claim send failed on " + IntToString(victim) + " swing " + IntToString(cnt) + suffix);
}

// ---- every frame (W3CPuppetTick, after the peers' STATEs were read) ----

@addMethod(CR4Game)
function W3CDuelTick(now : float) : void
{
	W3CDuelSize();
	W3CDuelFireTick(now, false);
	W3CDuelPauseCheck(now);
	if (W3CDuelHosting())
	{
		W3CDuelLocalEnds(now);  // first: a host back from a loading screen ends its own duels before it reads the claims
		W3CDuelOutbox();
		W3CDuelHostTick(now);
	}
	else
	{
		W3CDuelOutboxClear();
		W3CDuelHostReset();  // not the authority: no duels of anyone's (the new one starts with none)
		W3CDuelLocalEnds(now);
	}
	W3CDuelHostile();
}

// The referee's own pause: menus stop the player's timers, so no tick (and no STATE of ours) for a while. The duels the
// host itself is in end without a winner and the partner is told, before this tick reads any claim, and before a Duel
// toggle read on closing the menu is handled (W3CDuelToggle checks it too: the menu timer may run first).
@addMethod(CR4Game)
function W3CDuelPauseCheck(now : float) : void
{
	var gap : float;
	var own : int;

	gap = now - w3cDuelTickAt;
	if (w3cDuelTickAt > 0.0 && gap > W3CDuelQuietTime() && W3CDuelHosting())
	{
		own = W3C_PlayerId();
		if (w3cDuelWith[own] != 0)
			LogChannel('W3C', "W3C duel host paused " + IntToString(RoundMath(gap)) + " s: ending its own duel");
		W3CDuelHostEnd(own, 0, 8);
	}
	w3cDuelTickAt = now;
}

// The ends every game makes itself (design section 4 step 5): the authority changed, we left the session or are in a
// loading screen, or nothing came from the opponent for W3CDuelHeardTime().
@addMethod(CR4Game)
function W3CDuelLocalEnds(now : float) : void
{
	var reason : int;
	var last : float;

	if (w3cDuelOpp == 0 && w3cDuelFrom == 0 && w3cDuelTo == 0)
		return;
	if (W3C_Status() != 2 || W3C_PlayerId() != w3cDuelMyId || IsLoadingScreenVideoPlaying()
		|| W3CWorldAuthority() != w3cDuelAuth)
		reason = 4;
	else if (w3cDuelOpp == 0 && now - w3cDuelPendingAt > W3CDuelLapse() + 5.0 && now >= w3cDuelPendingAt)
		reason = 13;  // the host's op 4 never came
	else if (w3cDuelOpp != 0)
	{
		last = MaxF(w3cDuelHeard, thePlayer.W3CPuppetSeqTime(w3cDuelOpp));
		if (now - last > W3CDuelHeardTime() && now >= last)
			reason = 8;
	}
	if (reason == 0)
		return;
	if (W3CDuelHosting())
		W3CDuelHostLeave(W3C_PlayerId(), reason);  // the other player is told as well
	W3CDuelOwnEnd(0, reason);
}
