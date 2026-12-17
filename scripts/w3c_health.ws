// Players' health and death in a session (Group 45). T138: each STATE carries our health in percent (flags bits
// 8..15, shared/protocol.h); we keep each peer's.

function W3CHealthLogGap() : float
{
	return 5.0;
}

// Our health in percent (0..100) for STATE, in the flags' bits 8..15 as percent + 1.
@addMethod(CR4Player)
function W3CHealthFlags() : int
{
	var max : float;
	var pct : int;

	max = GetStatMax(BCS_Vitality);
	if (max <= 0.0)
		return 0;  // unknown
	pct = Clamp(RoundF(100.0 * GetStat(BCS_Vitality) / max), 0, 100);
	return (pct + 1) * 256;
}

@addField(CR4Player)
var w3cPuppetHealth : array<int>;  // per player id with a puppet: its health in percent, -1 none yet

@addField(CR4Player)
var w3cPuppetHealthLogAt : float;

// A peer's STATE came in (W3CPuppetStoreTarget): we keep its health for whatever shows it. A player puppet has no
// health stat to set (T138: GetStatMax of vitality and essence are 0 on it), and it takes no damage path.
@addMethod(CR4Player)
function W3CPuppetHealthUpdate(id : int) : void
{
	var pct : int;

	while (w3cPuppetHealth.Size() < 6)
		w3cPuppetHealth.PushBack(-1);
	pct = (int)W3C_Peer(id, 9);  // -1 unknown; W3C_Peer reads the state of the W3C_PeerSeq call before it
	if (!w3cPuppets[id] || pct < 0 || pct == w3cPuppetHealth[id])
		return;
	if (w3cPuppetHealth[id] < 0 || theGame.GetEngineTimeAsSeconds() - w3cPuppetHealthLogAt >= W3CHealthLogGap())
	{
		w3cPuppetHealthLogAt = theGame.GetEngineTimeAsSeconds();
		LogChannel('W3C', "W3C peer " + IntToString(id) + " health " + IntToString(pct) + " %");
	}
	w3cPuppetHealth[id] = pct;
}

// T139: in a session a death knocks the player out instead (vanilla's Unconscious state, docs/re/witcherscript-api.md
// section 4.4): down ~9 s, no death screen, no reload; up again at W3CHealthUpPercent(). Alone it is vanilla's death.
// The mode sits on channel AIC_Fistfight (AIC_Default is locked in saves, section 4.4): put back each tick while in a
// session (the fist-fight minigame clears it at its end), taken off outside one and while a save runs
// (immortalityFlags is saved). Water, horse and boat deaths stay vanilla's (player.ws OnDeath).
function W3CHealthUpPercent() : float
{
	return 30.0;
}

@addField(CR4Player)
var w3cDownMode : bool;  // we put AIM_Unconscious on AIC_Fistfight

@addField(CR4Player)
var w3cDown : bool;  // knocked out now

@addField(CR4Player)
var w3cDownCount : int;

// Every net tick, before our STATE goes out; returns the STATE flags' W3C_STATE_DOWN bit.
@addMethod(CR4Player)
function W3CHealthTick(saving : bool) : int
{
	var want : bool;
	var channels : array<EActorImmortalityChannel>;

	want = W3C_PlayerId() != 0 && !saving && !IsFistFightMinigameEnabled();
	channels = GetImmortalityModeChannels(AIM_Unconscious);
	if (want && !w3cDown && !channels.Contains(AIC_Fistfight))
	{
		SetImmortalityMode(AIM_Unconscious, AIC_Fistfight);
		if (!w3cDownMode)
			LogChannel('W3C', "W3C down mode on");
		w3cDownMode = true;
	}
	else if (!want && !IsFistFightMinigameEnabled())
		W3CDownModeOff();
	// not a lost fist fight (vanilla knocks out and restores it by its own rules); a guard's knock-out in a session gets up at 30 % too
	if (!w3cDown && w3cDownMode && !IsFistFightMinigameEnabled() && !IsAlive() && GetCurrentStateName() == 'Unconscious')
	{
		w3cDown = true;
		w3cDownCount += 1;
		LogChannel('W3C', "W3C down, " + IntToString(w3cDownCount) + " down");
	}
	else if (w3cDown && IsAlive() && GetCurrentStateName() != 'Unconscious')
	{
		w3cDown = false;
		ForceSetStat(BCS_Vitality, GetStatMax(BCS_Vitality) * W3CHealthUpPercent() / 100.0);
		LogChannel('W3C', "W3C up at " + FloatToStringPrec(GetStat(BCS_Vitality), 1) + " of "
			+ FloatToStringPrec(GetStatMax(BCS_Vitality), 1));
	}
	if (w3cDown)
		return 8;  // W3C_STATE_DOWN, shared/protocol.h
	return 0;
}

// Takes our mode off (outside a session, a save starting); not while we are down: the Unconscious state needs it.
@addMethod(CR4Player)
function W3CDownModeOff() : void
{
	if (!w3cDownMode || w3cDown)
		return;
	SetImmortalityMode(AIM_None, AIC_Fistfight);
	w3cDownMode = false;
	LogChannel('W3C', "W3C down mode off");
}
