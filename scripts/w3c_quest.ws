// M6 first slice (T164, docs/m6-design.md): the world authority's journal changes reach the members as notices. A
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
