// Shared nests (T129): a monster nest blown up in one game is blown up in every game of the session. A member's blown
// nest goes to the world authority as a NEST event (shared/protocol.h, kind 3: the nest's encounter hash); the authority
// checks it, blows its own (its encounter stops spawning) and sends it on to every other member. The authority's own goes
// to every member. Only the player who set the bomb gets the nest's XP. A nest is found by its linked encounter's hash
// (docs/re/witcherscript-api.md, T125); one that is not loaded in a game stays intact there.

// Set on a nest we blow for another player's NEST: its XP stays out and no NEST goes back out.
@addField(CMonsterNestEntity)
var w3cRemote : bool;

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
	if (hash == 0 || W3C_Status() != 2 || W3C_PlayerId() == 0)
		return;
	world = W3CWorldAuthority();
	if (world != 0)
		sent = W3C_SendEvent(world, 3, hash, 0, 0);
	else
		sent = W3CNestSendAll(hash, 0);
	LogChannel('W3C', "W3C nest blown " + IntToString(hash) + " here, sent " + IntToString(sent));
}

// Sends a NEST for `hash` to every member present but `except`; returns how many were queued.
function W3CNestSendAll(hash : int, except : int) : int
{
	var id : int;
	var sent : int;

	for (id = 1; id <= 5; id += 1)  // W3C_MAX_PLAYERS
		if (id != W3C_PlayerId() && id != except && W3C_PeerSeq(id) != 0)
			sent += W3C_SendEvent(id, 3, hash, 0, 0);
	return sent;
}

// A NEST from `from`. The authority takes one from a member within reach of a nest of that hash, in its area; a member
// takes one from the authority only. Refusals are logged: they are rare, one per blown nest at most from an honest peer.
@addMethod(CR4Player)
function W3CNestEvent(hosting : bool, area : int, from : int, hash : int) : void
{
	var ents : array<CGameplayEntity>;
	var nest : CMonsterNestEntity;
	var i : int;
	var reason : string;

	if (hosting)
	{
		// W3C_Peer reads the state of the W3C_PeerSeq call in W3CMobEvents' caller; the sender's nests only, within reach
		if (W3C_PeerSeq(from) == 0 || (int)W3C_Peer(from, 5) != area)
			reason = "reach";
		else
			FindGameplayEntitiesInSphere(ents, Vector(W3C_Peer(from, 0), W3C_Peer(from, 1), W3C_Peer(from, 2), 1.0),
				W3CMobHitReach(), 20, '', 0, NULL, 'CMonsterNestEntity');
	}
	else if (from != W3CWorldAuthority())
		reason = "not-authority";
	else
		FindGameplayEntitiesInRange(ents, this, 4000.0, 100, '', 0, NULL, 'CMonsterNestEntity');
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
		LogChannel('W3C', "W3C nest refused " + reason + " " + IntToString(hash) + " from " + IntToString(from));
		return;
	}
	nest.W3CNestBlow();
	LogChannel('W3C', "W3C nest blown " + IntToString(hash) + " from " + IntToString(from));
	if (hosting)
		W3CNestSendAll(hash, from);
}
