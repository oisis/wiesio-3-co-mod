// Shared nests (T129): a monster nest blown up in one game is blown up in every game of the session. A member's blown
// nest goes to the world authority as a NEST event (shared/protocol.h, kind 3: the nest's encounter hash); the authority
// checks it, blows its own (its encounter stops spawning) and sends it on to every other member. The authority's own goes
// to every member. Only the player who set the bomb gets the nest's XP. A nest is found by its linked encounter's hash
// (docs/re/witcherscript-api.md, T125); one that is not loaded in a game stays intact there.

// Set on a nest we blow for another player's NEST: its XP stays out and no NEST goes back out.
@addField(CMonsterNestEntity)
var w3cRemote : bool;

@addField(CR4Player)
var w3cNestRefused : int;

@addField(CR4Player)
var w3cNestLogAt : float;

@addField(CR4Player)
var w3cNestLogWhy : array<string>;

// A member's nests within 4000 m, found at most once a second for the authority's NESTs (a flood costs one wide
// search a second, an honest burst none of its NESTs).
@addField(CR4Player)
var w3cNestSearchAt : float;

@addField(CR4Player)
var w3cNestFound : array<CGameplayEntity>;

// The nests blown in this game this session, by encounter hash: a pack of one of them taken over from the authority
// leaves its encounter off when it is released or saved (vanilla's NestDestroyed switched it off; T129 review).
// ponytail: session only; a blown nest rebuilt (game days later) stays off after the next takeover of its pack.
@addField(CR4Player)
var w3cNestBlown : array<int>;

// NESTs the reliable window had no room for (HIT bursts at the nest fill it): sent again every frame until queued.
@addField(CR4Player)
var w3cNestPendTo : array<int>;

@addField(CR4Player)
var w3cNestPendHash : array<int>;

// The bomb takes ~4 s to go off after the player gets moving again (vanilla explodeAfter), and a player runs from it:
// a NEST is taken from a member up to this far from the nest's sphere centre.
function W3CNestReach() : float
{
	return 50.0;
}

@addMethod(CMonsterNestEntity)
function W3CNestHash() : int
{
	GetEncounter();
	if (!encounter)
		return 0;
	return encounter.GetGuidHash();
}

@addMethod(CMonsterNestEntity)
function W3CNestBlown() : bool
{
	return wasExploded;
}

// What OnInteraction sets before the player's bomb animation, then the vanilla explosion (T125 spike): appearance,
// facts, map pin, loot container and the encounter switched off in NestDestroyed.
@addMethod(CMonsterNestEntity)
function W3CNestBlow() : void
{
	GetEncounter();
	w3cRemote = true;
	wasExploded = true;
	theGame.CreateNoSaveLock('nestSettingExplosives', saveLockIdx);  // as OnInteraction: Explosion releases it
	if (interactionComponent)
		interactionComponent.SetEnabled(false);
	GotoState('Explosion');
}

// The state Explosion gives the XP here, for every blow in this game: the one our player made goes out as a NEST.
@wrapMethod(CMonsterNestEntity)
function AddExp()
{
	if (w3cRemote)
		w3cRemote = false;  // another player's nest: no XP, and it came from the network
	else
	{
		wrappedMethod();
		thePlayer.W3CNestBlownHere(this);
	}
}

// Our player blew `nest`: the authority sends it to every member, a member to the authority.
@addMethod(CR4Player)
function W3CNestBlownHere(nest : CMonsterNestEntity) : void
{
	var hash : int;
	var world : int;
	var sent : int;

	hash = nest.W3CNestHash();
	if (hash != 0 && !w3cNestBlown.Contains(hash))
		w3cNestBlown.PushBack(hash);
	if (hash == 0 || W3C_Status() != 2 || W3C_PlayerId() == 0)
		return;
	world = W3CWorldAuthority();
	if (world != 0)
		sent = W3CNestSend(world, hash);
	else
		sent = W3CNestSendAll(hash, 0);
	LogChannel('W3C', "W3C nest blown " + IntToString(hash) + " here, sent " + IntToString(sent));
}

// Queues a NEST for `hash` to `to`, or keeps it for W3CNestRetry; 1 when queued now.
@addMethod(CR4Player)
function W3CNestSend(to : int, hash : int) : int
{
	if (W3C_SendEvent(to, 3, hash, 0, 0) != 0)
		return 1;
	w3cNestPendTo.PushBack(to);
	w3cNestPendHash.PushBack(hash);
	return 0;
}

// Sends a NEST for `hash` to every member present but `except`; returns how many were queued now.
@addMethod(CR4Player)
function W3CNestSendAll(hash : int, except : int) : int
{
	var id : int;
	var sent : int;

	for (id = 1; id <= 5; id += 1)  // W3C_MAX_PLAYERS
		if (id != W3C_PlayerId() && id != except && W3C_PeerSeq(id) != 0)
			sent += W3CNestSend(id, hash);
	return sent;
}

// Every frame: the kept NESTs again, dropped once their member has left.
@addMethod(CR4Player)
function W3CNestRetry() : void
{
	var i : int;

	for (i = w3cNestPendTo.Size() - 1; i >= 0; i -= 1)
	{
		if (W3C_PeerSeq(w3cNestPendTo[i]) != 0 && W3C_SendEvent(w3cNestPendTo[i], 3, w3cNestPendHash[i], 0, 0) == 0)
			continue;
		w3cNestPendTo.Erase(i);
		w3cNestPendHash.Erase(i);
	}
}

// A NEST from `from`. The authority takes one from a member within reach of a nest of that hash, in its area; a member
// takes one from the authority only. Refusals are rare from an honest peer (one per blown nest at most).
@addMethod(CR4Player)
function W3CNestEvent(hosting : bool, area : int, from : int, hash : int) : void
{
	var ents : array<CGameplayEntity>;
	var nest : CMonsterNestEntity;
	var i : int;
	var reason : string;
	var sent : int;

	if (hosting && W3C_BackupDone() != 1)
		reason = "backup";  // a blown nest writes facts, a map pin and loot into the save (hard rule 7, client/backup.c)
	else if (hosting)
	{
		// W3C_Peer reads the state of the W3C_PeerSeq call just before it; the sender's nests only, within reach
		if (W3C_PeerSeq(from) == 0 || (int)W3C_Peer(from, 5) != area)
			reason = "reach";
		else
			FindGameplayEntitiesInSphere(ents, Vector(W3C_Peer(from, 0), W3C_Peer(from, 1), W3C_Peer(from, 2), 1.0),
				W3CNestReach(), 20, '', 0, NULL, 'CMonsterNestEntity');
	}
	else if (from != W3CWorldAuthority())
		reason = "not-authority";
	else if (area == 0)
		reason = "loading";  // no world to look in (between worlds, a loading screen)
	else if (W3C_BackupDone() != 1)
		reason = "backup";  // a blown nest writes facts, a map pin and loot into the save (hard rule 7, client/backup.c)
	else
	{
		if (w3cNestSearchAt == 0.0 || theGame.GetEngineTimeAsSeconds() - w3cNestSearchAt >= 1.0)
		{
			w3cNestSearchAt = theGame.GetEngineTimeAsSeconds();
			w3cNestFound.Clear();
			FindGameplayEntitiesInRange(w3cNestFound, this, 4000.0, 100, '', 0, NULL, 'CMonsterNestEntity');
		}
		ents = w3cNestFound;
	}
	for (i = 0; i < ents.Size() && !nest; i += 1)
	{
		nest = (CMonsterNestEntity)ents[i];
		if (nest && nest.W3CNestHash() != hash)
			nest = NULL;
	}
	if (reason == "" && !nest)
		reason = "unknown-nest";  // not loaded here, or (hosting) not within reach of the sender
	else if (reason == "" && nest.W3CNestBlown())
		reason = "blown";
	if (reason != "")
	{
		w3cNestRefused += 1;  // logged as HIT refusals: the first three, the first of each reason, then once per 5 s
		if (w3cNestRefused <= 3 || !w3cNestLogWhy.Contains(reason)
			|| theGame.GetEngineTimeAsSeconds() - w3cNestLogAt >= W3CMobHitLogGap())
		{
			w3cNestLogAt = theGame.GetEngineTimeAsSeconds();
			if (!w3cNestLogWhy.Contains(reason))
				w3cNestLogWhy.PushBack(reason);
			LogChannel('W3C', "W3C nest refused " + reason + " " + IntToString(hash) + " from " + IntToString(from) + ", "
				+ IntToString(w3cNestRefused) + " refused");
		}
		return;
	}
	if (!w3cNestBlown.Contains(hash))
		w3cNestBlown.PushBack(hash);
	nest.W3CNestBlow();
	sent = 0;
	if (hosting)
		sent = W3CNestSendAll(hash, from);
	LogChannel('W3C', "W3C nest blown " + IntToString(hash) + " from " + IntToString(from) + ", sent " + IntToString(sent));
}
