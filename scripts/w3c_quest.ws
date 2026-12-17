// M6 (docs/m6-design.md): the story stays in each player's own game; the others only see it as notices. T168: a player
// in a dialog or cutscene (W3C_STATE_SCENE), and with whom. T164: the world authority's journal changes. A
// member never writes them into its own journal or facts: its save keeps its own story (docs/re/witcherscript-api.md
// section 6.2a). The QUEST event carries title string ids (ints, the same game data on every machine), so a member reads
// the title in its own language and needs no journal journalQuest of that quest.

@addField(CR4Player)
var w3cQuestSent : int;  // QUEST events queued (tests)

@addField(CR4Player)
var w3cQuestShown : int;  // notices shown (tests)

@addField(CR4Player)
var w3cQuestRefused : int;

@addField(CR4Player)
var w3cQuestRefusedLogAt : float;

@addField(CR4Player)
var w3cQuestShownLogAt : float;

@addField(CR4Player)
var w3cQuestQueueAt : float;  // start of the 5 s window of queued notices

@addField(CR4Player)
var w3cQuestQueued : int;

// The game fires these when the journal changes (a quest or one of its objectives), with the new status already set
// (vanilla's OnQuestUpdate reads JS_Success in the same event, hud.ws:1261).
@wrapMethod(CR4ScriptedHud)
function OnQuestEvent(journalQuest : CJournalQuest)
{
	wrappedMethod(journalQuest);
	if (thePlayer)
		thePlayer.W3CQuestSend(journalQuest, NULL);
}

@wrapMethod(CR4ScriptedHud)
function OnQuestObjectiveEvent(journalQuest : CJournalQuest, journalObjective : CJournalQuestObjective)
{
	wrappedMethod(journalQuest, journalObjective);
	if (thePlayer && journalObjective)  // without one it would go out as the quest's own status
		thePlayer.W3CQuestSend(journalQuest, journalObjective);
}

// Only the world authority's story leads: it sends (quest title id, objective title id or 0, status) to every member.
@addMethod(CR4Player)
function W3CQuestSend(journalQuest : CJournalQuest, objective : CJournalQuestObjective) : void
{
	var status : int;
	var title : int;
	var objId : int;
	var id : int;
	var sent : int;
	var members : int;

	if (!journalQuest || W3C_Status() != 2 || W3C_PlayerId() == 0 || W3CWorldAuthority() != 0)
		return;
	title = journalQuest.GetTitleStringId();
	if (objective)
	{
		objId = objective.GetTitleStringId();
		status = (int)theGame.GetJournalManager().GetEntryStatus(objective);
	}
	else
		status = (int)theGame.GetJournalManager().GetEntryStatus(journalQuest);
	if (title <= 0 || (objective && objId <= 0) || status < 1 || status > 3)
		return;  // an objective without a title would read as the quest's own status on members
	for (id = 1; id <= 5; id += 1)  // W3C_MAX_PLAYERS
		if (id != W3C_PlayerId() && W3C_PeerSeq(id) != 0)
		{
			members += 1;
			if (W3C_SendEvent(id, 5, title, objId, status) != 0)
				sent += 1;
		}
	if (members == 0)
		return;  // alone in the session: nobody to tell, nothing to log
	w3cQuestSent += sent;
	LogChannel('W3C', "W3C quest sent " + IntToString(title) + " " + IntToString(objId) + " " + IntToString(status) + " to "
		+ IntToString(sent));
}

@addField(CR4Player)
var w3cQuestSnapAt : array<float>;  // per peer id while we lead: when we saw it come (0 not yet, -1 snapshot sent)

@addField(CR4Player)
var w3cQuestSnapshots : int;  // tests

// Join in progress (T170): a member that comes while we lead (or all members, when we become the authority) gets our
// tracked quest and its highlighted objective once, as a QUEST with status 1, 3 s after we first see it, so that its
// own view of us (W3CWorldAuthority) is there when the QUEST arrives. Every frame per peer from W3CPuppetTick.
@addMethod(CR4Player)
function W3CQuestSnapshot(id : int, present : bool, now : float) : void
{
	var jm : CWitcherJournalManager;
	var tracked : CJournalQuest;
	var objective : CJournalQuestObjective;
	var title : int;
	var objId : int;

	if (w3cQuestSnapAt.Size() != 6)
		w3cQuestSnapAt.Resize(6);
	if (!present || W3C_Status() != 2 || W3C_PlayerId() == 0 || W3CWorldAuthority() != 0)
	{
		w3cQuestSnapAt[id] = 0.0;  // gone, or we do not lead: it gets a snapshot when it comes back or we lead
		return;
	}
	if (w3cQuestSnapAt[id] < 0.0)
		return;
	if (w3cQuestSnapAt[id] == 0.0)
	{
		w3cQuestSnapAt[id] = now;
		return;
	}
	if (now - w3cQuestSnapAt[id] < 3.0)
		return;
	w3cQuestSnapAt[id] = -1.0;
	jm = theGame.GetJournalManager();
	tracked = jm.GetTrackedQuest();
	if (!tracked)
		return;
	title = tracked.GetTitleStringId();
	objective = jm.GetHighlightedObjective();
	if (objective && objective.GetParentQuest() == tracked)
		objId = objective.GetTitleStringId();
	if (title <= 0 || objId < 0)
		return;
	if (W3C_SendEvent(id, 5, title, objId, 1) == 0)
		return;
	w3cQuestSnapshots += 1;
	LogChannel('W3C', "W3C quest snapshot " + IntToString(title) + " " + IntToString(objId) + " to " + IntToString(id));
}

// A QUEST from `from`: shown only when it comes from the world authority (not while we are the authority).
@addMethod(CR4Player)
function W3CQuestEvent(from : int, title : int, objId : int, status : int) : void
{
	var reason : string;
	var questTitle : string;
	var objTitle : string;
	var text : string;
	var now : float;

	if (from != W3CWorldAuthority())
		reason = "not-authority";
	else
	{
		questTitle = GetLocStringById(title);
		if (objId != 0)
			objTitle = GetLocStringById(objId);
		if (questTitle == "" || (objId != 0 && objTitle == ""))
			reason = "unknown-title";
	}
	now = theGame.GetEngineTimeAsSeconds();
	if (reason != "")
	{
		w3cQuestRefused += 1;  // the first three, then once per 5 s
		if (w3cQuestRefused <= 3 || now - w3cQuestRefusedLogAt >= W3CMobHitLogGap())
		{
			w3cQuestRefusedLogAt = now;
			LogChannel('W3C', "W3C quest refused " + reason + " " + IntToString(title) + " " + IntToString(objId) + " from "
				+ IntToString(from) + ", " + IntToString(w3cQuestRefused) + " refused");
		}
		return;
	}
	text = "Co-op: Player " + IntToString(from) + "'s quest " + questTitle;
	if (objId != 0 && status == 1)
		text += ", new objective: " + objTitle;
	else if (objId != 0 && status == 2)
		text += ", objective done: " + objTitle;
	else if (objId != 0)
		text += ", objective failed: " + objTitle;
	else if (status == 1)
		text += " updated";
	else if (status == 2)
		text += " completed";
	else
		text += " failed";
	w3cQuestShown += 1;  // logged the first three, then once per 5 s (a modified authority can send one every 20 ms)
	if (w3cQuestShown <= 3 || now - w3cQuestShownLogAt >= W3CMobHitLogGap())
	{
		w3cQuestShownLogAt = now;
		LogChannel('W3C', "W3C quest shown " + IntToString(title) + " " + IntToString(objId) + " " + IntToString(status)
			+ " from " + IntToString(from) + ": " + text);
	}
	// A new quest comes as several QUESTs in one frame (the quest, its first objective): queued, or each would replace
	// the one before; at most 4 in 5 s, so a flood cannot fill the queue (later ones replace the shown notice)
	if (now - w3cQuestQueueAt >= 5.0)
	{
		w3cQuestQueueAt = now;
		w3cQuestQueued = 0;
	}
	w3cQuestQueued += 1;
	theGame.GetGuiManager().ShowNotification(text, 0, w3cQuestQueued <= 4);
}

@addField(CR4Player)
var w3cSceneOn : array<bool>;  // per peer id: its last STATE had W3C_STATE_SCENE

@addField(CR4Player)
var w3cSceneAt : array<float>;  // per peer id: engine time of its last scene notice

@addField(CR4Player)
var w3cSceneShown : array<bool>;  // per peer id: a notice was shown for its current scene

@addField(CR4Player)
var w3cSceneNotices : int;  // tests

// Forgets peer id's scene quietly: offline, re-joining, or the id is ours now (a later player with it starts anew).
@addMethod(CR4Player)
function W3CSceneNoticeReset(id : int) : void
{
	if (w3cSceneOn.Size() != 6)
	{
		w3cSceneOn.Resize(6);
		w3cSceneAt.Resize(6);
		w3cSceneShown.Resize(6);
	}
	w3cSceneOn[id] = false;
	w3cSceneShown[id] = false;
	w3cSceneAt[id] = 0.0;
}

// Every frame per peer (after its STATE was read): when its scene bit comes on, "Player N is talking to <NPC>" with the
// NPC that has an interaction scene nearest to it in our own world, in our language; at most one notice per 10 s per
// peer (a scene's dialog and cutscene parts toggle the bit); the search and the log lines only come with a notice, so a
// peer flipping the bit costs nothing more. Our own game, quests and scenes are not touched (T166).
@addMethod(CR4Player)
function W3CSceneNotice(id : int, present : bool, area : int, now : float) : void
{
	var inScene : bool;
	var ents : array<CGameplayEntity>;
	var npc : CNewNPC;
	var npcName : string;
	var shownName : string;
	var best : float;
	var dist : float;
	var spot : Vector;
	var i : int;
	var text : string;

	if (w3cSceneOn.Size() != 6 || W3C_Status() != 2 || W3C_PlayerId() == 0)
	{
		W3CSceneNoticeReset(id);
		return;
	}
	if (theGame.IsLoadingScreenVideoPlaying() || !theGame.GetHud())
		return;  // the edge waits: a notice now would be lost, and the NPCs may not be there yet
	inScene = present && (((int)W3C_Peer(id, 6)) & 16) != 0;
	if (inScene == w3cSceneOn[id])
		return;
	w3cSceneOn[id] = inScene;
	if (!inScene)
	{
		if (w3cSceneShown[id])
			LogChannel('W3C', "W3C peer " + IntToString(id) + " scene off");
		w3cSceneShown[id] = false;
		return;
	}
	if (w3cSceneAt[id] > 0.0 && now - w3cSceneAt[id] < 10.0)
		return;
	if (area != 0 && (int)W3C_Peer(id, 5) == area)
	{
		spot = Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
		FindGameplayEntitiesInSphere(ents, spot, 4.0, 20, '', 0, NULL, 'CNewNPC');
		best = 5.0;
		for (i = 0; i < ents.Size(); i += 1)
		{
			npc = (CNewNPC)ents[i];
			if (!npc || !npc.HasInteractionScene() || !npc.IsAlive())
				continue;
			shownName = npc.GetDisplayName();
			dist = VecDistance(npc.GetWorldPosition(), spot);
			if (shownName != "" && dist < best)
			{
				best = dist;
				npcName = shownName;
			}
		}
	}
	LogChannel('W3C', "W3C peer " + IntToString(id) + " scene on: '" + npcName + "'");
	w3cSceneAt[id] = now;
	w3cSceneShown[id] = true;
	w3cSceneNotices += 1;
	if (npcName != "")
		text = "Co-op: Player " + IntToString(id) + " is talking to " + npcName;
	else
		text = "Co-op: Player " + IntToString(id) + " is in a conversation";
	theGame.GetGuiManager().ShowNotification(text, 0, true);  // queued: it does not replace a quest notice
}
