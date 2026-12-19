// M11 progress together: quest experience on the world authority's word, decided by each member's own game
// (docs/protocol-security.md §4c, docs/re/witcherscript-api.md §8.3). The authority publishes only a reward NAME; a member
// takes the amount from its own game data and gives itself only the experience, through vanilla OnGiveReward (all
// scaling stays vanilla's). Once per reward name per save: GameplayFacts w3c_xpg_<name> (granted by co-op) and
// w3c_xpo_<name> (the member's own reward of that name, written only while joined with the save backup done: rule 7).

// True while we call OnGiveReward for our own grant: the wrap below must not publish it again or zero it.
@addField(CR4Game)
var w3cXpGranting : bool;

// The player's level at the first join of this game run (0 = not joined yet): co-op grants stop at two levels above it.
@addField(CR4Game)
var w3cXpBase : int;

// Seconds near the world authority per minute of engine time, 10 slots (the minute each slot counts in w3cXpMinute).
@addField(CR4Game)
var w3cXpSeconds : array<int>;

@addField(CR4Game)
var w3cXpMinute : array<int>;

// Engine time of the next presence sample (once a second).
@addField(CR4Game)
var w3cXpNext : float;

@addField(CR4Game)
var w3cXpRefused : int;

@addField(CR4Game)
var w3cXpRefusedLogAt : float;

@addField(CR4Game)
var w3cXpNoticeShown : array<string>;  // refusal reasons already shown as a notice this game run

// The authority (player id and its event stream key, a new membership in the slot has a new one) the presence seconds
// were counted near: another starts from zero.
@addField(CR4Game)
var w3cXpAuth : int;

@addField(CR4Game)
var w3cXpAuthKey : int;

// For the tests (xp_* scenarios): REWARD events handled, the last outcome ("granted" or the refusal), REWARDs sent.
@addField(CR4Game)
var w3cXpEvents : int;

@addField(CR4Game)
var w3cXpLast : string;

@addField(CR4Game)
var w3cXpSent : int;

// A quest or contract reward (q, mq, sq or mh and a digit, rewards.xml): one name per quest step. Other rewards repeat
// under one name (lw_rescuetown_nml for every place freed, hr*_repeat for every race) or come from what each player does
// alone (fistfights, gwent, races); a co-op mark on such a name would zero every later one of the member's own.
function W3CXpQuestName(key : string) : bool
{
	var n : int;

	if (StrBeginsWith(key, "q"))
		n = 1;
	else if (StrBeginsWith(key, "mq") || StrBeginsWith(key, "sq") || StrBeginsWith(key, "mh"))
		n = 2;
	else
		return false;
	return StrLen(key) > n && StrFindFirst("0123456789", StrMid(key, n, 1)) >= 0;
}

function W3CXpRange() : float
{
	return 50.0;
}

function W3CXpPresence() : int
{
	return 60;  // seconds near the authority within the last 10 minutes
}

function W3CXpLevels() : int
{
	return 2;  // levels a game run may gain from co-op grants
}

// Every reward the player gets passes here (quest graphs, scenes, places: OnGiveReward has no source field). Our own grant
// and rewards that are not a quest's pass untouched. Otherwise a reward of a name co-op already granted gives no
// experience (no double experience), the member's own reward is recorded, and the world authority tells every member.
@wrapMethod(CR4Game)
function OnGiveReward(target : CEntity, rewardName : name, rewrd : SReward)
{
	var key : string;
	var exp : int;

	key = NameToString(rewardName);
	if (target == thePlayer && GetWitcherPlayer() && !w3cXpGranting && rewrd.experience > 0 && W3CXpQuestName(key))
	{
		exp = rewrd.experience;
		if (GameplayFactsQuerySum("w3c_xpg_" + key) > 0)
		{
			rewrd.experience = 0;
			LogChannel('W3C', "W3C xp own " + key + " zeroed: granted by co-op before");
		}
		else if (W3C_Status() == 2 && W3C_BackupDone() == 1)
			GameplayFactsSet("w3c_xpo_" + key, 1);
		W3CXpPublish(rewardName, exp);
	}
	wrappedMethod(target, rewardName, rewrd);
}

// The world authority sends the reward name to every member (protocol 30 REWARD); a name the wire cannot carry goes nowhere.
@addMethod(CR4Game)
function W3CXpPublish(rewardName : name, exp : int) : void
{
	var v : array<int>;
	var id, members, sent : int;

	if (W3C_Status() != 2 || W3C_PlayerId() == 0 || W3CWorldAuthority() != 0)
		return;
	if (!W3CPackName(NameToString(rewardName), 10, v))
	{
		LogChannel('W3C', "W3C xp not sent " + NameToString(rewardName) + ": not a wire name");
		return;
	}
	for (id = 1; id <= 5; id += 1)  // W3C_MAX_PLAYERS
		if (id != W3C_PlayerId() && W3C_PeerSeq(id) != 0)
		{
			members += 1;
			if (W3C_SendReward(id, v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9]) != 0)
				sent += 1;
		}
	w3cXpSent += sent;
	if (members > 0)
		LogChannel('W3C', "W3C xp sent " + NameToString(rewardName) + " " + IntToString(exp) + " to " + IntToString(sent));
}

// From W3CNetTick, every frame: the base level at the first join, and once a second whether we are near the authority.
@addMethod(CR4Game)
function W3CXpTick(area : int, pos : Vector) : void
{
	var now : float;
	var auth, key, minute, slot : int;

	if (W3C_Status() != 2 || !GetWitcherPlayer())  // playing Ciri: no experience of ours to count
		return;
	// a save of a lower level loaded since: count from it. ponytail: a higher one keeps the old base (fewer grants, the
	// safe side); a per-save base would need a saved field
	if (w3cXpBase == 0 || GetWitcherPlayer().GetLevel() < w3cXpBase)
	{
		w3cXpBase = GetWitcherPlayer().GetLevel();
		LogChannel('W3C', "W3C xp base level " + IntToString(w3cXpBase));
	}
	now = GetEngineTimeAsSeconds();
	if (now < w3cXpNext)
		return;
	w3cXpNext = now + 1.0;
	auth = W3CWorldAuthority();
	key = 0;
	if (auth != 0)
		key = W3C_EventKey(auth);
	if (auth != w3cXpAuth || key != w3cXpAuthKey || w3cXpSeconds.Size() != 10)
	{
		w3cXpAuth = auth;
		w3cXpAuthKey = key;
		w3cXpSeconds.Clear();
		w3cXpMinute.Clear();
		w3cXpSeconds.Resize(10);
		w3cXpMinute.Resize(10);
	}
	if (auth == 0 || !W3CXpNear(auth, area, pos))
		return;
	minute = FloorF(now / 60.0);
	slot = minute % 10;
	if (w3cXpMinute[slot] != minute)
	{
		w3cXpMinute[slot] = minute;
		w3cXpSeconds[slot] = 0;
	}
	w3cXpSeconds[slot] += 1;
}

// In the authority's world and within W3CXpRange() of its last STATE. A co-op rule, not a security control: positions are
// what each player says.
@addMethod(CR4Game)
function W3CXpNear(auth : int, area : int, pos : Vector) : bool
{
	var peer : Vector;

	peer = W3CFindPeerPos(auth);
	return area != 0 && W3CFindSameWorld((int)W3C_Peer(auth, 5), area) && W3CFindPosOk(peer) && VecDistance(pos, peer) <= W3CXpRange();
}

// Seconds near the authority in the last 10 minutes of engine time.
@addMethod(CR4Game)
function W3CXpPresent() : int
{
	var minute, i, sum : int;

	minute = FloorF(GetEngineTimeAsSeconds() / 60.0);
	for (i = 0; i < w3cXpSeconds.Size(); i += 1)
		if (w3cXpMinute[i] > minute - 10)
			sum += w3cXpSeconds[i];
	return sum;
}

// Why a REWARD from player `from` gives us nothing, "" when it may (the checks in the order of docs/protocol-security.md §4c).
@addMethod(CR4Game)
function W3CXpRefusal(from : int, key : string, r : SReward) : string
{
	var area : int;

	if (from != W3CWorldAuthority())
		return "not-authority";
	if (GetInGameConfigWrapper().GetVarValue('W3Coop', 'SharedXP') == "false")
		return "off";
	if (W3C_BackupDone() == -1)
		return "backup-failed";
	if (W3C_BackupDone() != 1)
		return "backup";
	if (!GetWitcherPlayer())
		return "not-geralt";
	if (r.experience <= 0)
		return "unknown";
	if (!W3CXpQuestName(key))
		return "not-quest";
	if (GameplayFactsQuerySum("w3c_xpo_" + key) > 0)
		return "own";
	if (GameplayFactsQuerySum("w3c_xpg_" + key) > 0)
		return "granted";
	area = W3CAreaCode(GetCommonMapManager().GetCurrentArea());
	if (area == 0 || !W3CFindSameWorld((int)W3C_Peer(from, 5), area))
		return "world";
	if (!W3CXpNear(from, area, thePlayer.GetWorldPosition()))
		return "far";
	if (from != w3cXpAuth || W3C_EventKey(from) != w3cXpAuthKey || W3CXpPresent() < W3CXpPresence())
		return "presence";  // the seconds counted are this membership's of the sender (a new authority starts at 0)
	if (w3cXpBase > 0 && GetWitcherPlayer().GetLevel() >= w3cXpBase + W3CXpLevels())
		return "budget";
	return "";
}

// A REWARD (kind 8) from player `from`: the experience of our own game's definition of that reward, nothing else.
@addMethod(CR4Game)
function W3CXpEvent(from : int, rewardName : name) : void
{
	var r : SReward;
	var key, reason : string;
	var xp0 : int;
	var now : float;

	key = NameToString(rewardName);
	if (!GetReward(rewardName, r))
		r.experience = 0;  // not in our game data (a DLC we do not own): "unknown"
	reason = W3CXpRefusal(from, key, r);
	w3cXpEvents += 1;
	w3cXpLast = reason;
	if (reason != "")
	{
		now = GetEngineTimeAsSeconds();
		w3cXpRefused += 1;  // the first three, then once per 5 s
		if (w3cXpRefused <= 3 || now - w3cXpRefusedLogAt >= W3CMobHitLogGap())
		{
			w3cXpRefusedLogAt = now;
			LogChannel('W3C', "W3C xp refused " + reason + " " + key + " from " + IntToString(from) + ", " + IntToString(w3cXpRefused)
				+ " refused");
		}
		if (!w3cXpNoticeShown.Contains(reason) && reason != "not-authority" && reason != "off")
		{
			w3cXpNoticeShown.PushBack(reason);  // once per reason a game run: the log has the rest
			GetGuiManager().ShowNotification("Co-op: no shared experience for Player " + IntToString(from) + "'s reward ("
				+ W3CXpReasonText(reason) + ")", 0, true);
		}
		return;
	}
	r.gold = 0;
	r.items.Clear();
	r.achievement = 0;
	xp0 = GetWitcherPlayer().GetPointsTotal(EExperiencePoint);
	w3cXpGranting = true;
	OnGiveReward(thePlayer, rewardName, r);
	w3cXpGranting = false;
	if (GetWitcherPlayer().GetPointsTotal(EExperiencePoint) > xp0)  // vanilla scaling may give 0: then our own stays whole
		GameplayFactsSet("w3c_xpg_" + key, 1);
	w3cXpLast = "granted";
	LogChannel('W3C', "W3C xp granted " + key + " " + IntToString(GetWitcherPlayer().GetPointsTotal(EExperiencePoint) - xp0)
		+ " from " + IntToString(from));
}

// The captured REWARD's name, read (made a name) only when it comes from the world authority: others are refused anyway.
function W3CXpEventName(from : int) : name
{
	if (from != W3CWorldAuthority())
		return '';
	return W3C_EventName();
}

function W3CXpReasonText(reason : string) : string
{
	if (reason == "backup")
		return "your saves are not backed up yet";
	if (reason == "backup-failed")
		return "the save backup failed, see witcher3-coop.log; restart the game";
	if (reason == "unknown")
		return "not in your game";
	if (reason == "not-quest")
		return "not a quest reward";
	if (reason == "not-geralt")
		return "you play Ciri";
	if (reason == "own" || reason == "granted")
		return "you already had it";
	if (reason == "world")
		return "in another world";
	if (reason == "far")
		return "too far away";
	if (reason == "presence")
		return "not together long enough";
	if (reason == "budget")
		return "two levels from co-op this run";
	return reason;
}
