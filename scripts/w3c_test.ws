// World test mode (docs/test-automation.md): load the fixture save, then run the scenario from a player timer.
// Active only when the control file names a world scenario; normal play adds no timer and loads nothing.

function W3CIsWorldScenario(scenario : name) : bool
{
	return scenario == 'connect' || scenario == 'pw_input' || scenario == 'send_state' || scenario == 'ghost_leave' || scenario == 'ghost' || scenario == 'ghost_run'
		|| scenario == 'ghost_horse' || scenario == 'ghost_gallop' || scenario == 'ghost_swim' || scenario == 'ghost_boat' || scenario == 'version_mismatch' || scenario == 'relay_down'
		|| scenario == 'relay_unresolved' || scenario == 'relay_restart' || scenario == 'fast_travel'
		|| scenario == 'area_change' || scenario == 'ghost_look' || scenario == 'puppet_sword' || scenario == 'puppet_noai' || scenario == 'ghost_bump' || scenario == 'world_sync' || scenario == 'join_ingame' || scenario == 'ghost_toggle' || scenario == 'ghost_boat_land'
		|| scenario == 'ghost_transitions' || scenario == 'ghost_sprint' || scenario == 'mob_client' || scenario == 'mob_nonhost' || scenario == 'dialog_host' || scenario == 'dialog_member' || scenario == 'quest_host' || scenario == 'quest_member' || scenario == 'host_leave' || scenario == 'mob_fast' || scenario == 'mob_host' || scenario == 'mob_save'
		|| scenario == 'mob_hit_client' || scenario == 'mob_hit_host' || scenario == 'nest_find' || scenario == 'horse_seat' || scenario == 'horse_look' || scenario == 'horse_rider' || scenario == 'horse_rider_bare' || scenario == 'mob_wall' || scenario == 'peer_health' || scenario == 'player_death' || scenario == 'puppet_attack'
		|| scenario == 'mob_ghoul' || scenario == 'mob_host_nest' || scenario == 'nest_host' || scenario == 'nest_fanout' || scenario == 'nest_client' || scenario == 'snapshot_rejoin' || scenario == 'snapshot_lead' || scenario == 'lead_handover' || scenario == 'mobhit_host' || scenario == 'mobhit_client' || scenario == 'mobhit_client_ghoul' || scenario == 'mobhit_chase' || scenario == 'mobhit_chase_ghoul'
		|| scenario == 'ghost_wall' || scenario == 'ghost_skew_slow' || scenario == 'ghost_skew_fast'
		|| scenario == 'duel_host' || scenario == 'duel_member' || scenario == 'duel_attack' || scenario == 'duel_referee'
		|| scenario == 'duel_sign_host' || scenario == 'duel_sign_attack' || scenario == 'duel_bomb_host' || scenario == 'duel_bomb_attack' || scenario == 'duel_bolt_host' || scenario == 'duel_bolt_attack' || scenario == 'gold_give' || scenario == 'gold_receive' || scenario == 'item_give' || scenario == 'item_receive'
		|| scenario == 'world_open' || scenario == 'world_browse' || scenario == 'voice_hear'
		|| scenario == 'map_pins' || scenario == 'map_arrows' || scenario == 'party_panel' || scenario == 'travel_peer' || scenario == 'travel_world'
		|| scenario == 'menu_nopause' || scenario == 'join_menu' || scenario == 'panel_nopause' || scenario == 'coop_menu' || scenario == 'xp_host' || scenario == 'xp_member' || W3CIsPartyScenario(scenario);
}

@addField(CR4Game)
var w3cTestScenario : name;

// 0 off, 1 waiting for the load, 2 load requested
@addField(CR4Game)
var w3cTestPhase : int;

@addField(CR4Game)
var w3cTestMenuTime : float;

@addField(CR4Game)
var w3cTestWorldUp : bool;

@addField(CR4Game)
var w3cTestTutorialLogged : bool;

@addMethod(CR4Game)
function W3CTestOnMenu(scenario : name) : void
{
	w3cTestScenario = scenario;
	w3cTestPhase = 1;
	w3cTestMenuTime = GetEngineTimeAsSeconds();
}

@addMethod(CR4Game)
function W3CTestWorldScenario() : name
{
	return w3cTestScenario;
}

// The player is controllable: the fixture is loaded and no loading screen, fade or pause is in the way.
// Exit requests during the loading screen are ignored by the game.
@addMethod(CR4Game)
function W3CTestWorldReady() : bool
{
	return w3cTestWorldUp && !IsPaused() && !IsLoadingScreenVideoPlaying() && !IsFading() && !IsBlackscreen();
}

@addMethod(CR4Game)
function W3CTestLoadFixture() : void
{
	var saves : array<SSavegameInfo>;
	var i : int;

	w3cTestPhase = 2;
	ListSavedGames(saves);
	for (i = 0; i < saves.Size(); i += 1)
	{
		if (saves[i].filename == "w3cfixture")
		{
			LoadGameInit(saves[i], false);
			return;
		}
	}
	LogChannel('W3C', "W3C-TEST FAIL " + NameToString(w3cTestScenario) + ": no fixture save");
	RequestExit();
}

@addMethod(CR4Game)
function W3CTestOnTick() : void
{
	var popup : CR4TutorialPopup;

	if (w3cTestScenario == 'menu_nopause')
		W3CTestNoPause();
	else if (w3cTestScenario == 'coop_menu')
		W3CTestCoopMenu();
	else if (w3cTestScenario == 'join_menu')
		W3CTestJoinMenu();
	else if (w3cTestScenario == 'panel_nopause')
		W3CTestPanelNoPause();

	if (w3cTestPhase == 1 && GetEngineTimeAsSeconds() - w3cTestMenuTime >= 12.0)
		W3CTestLoadFixture();

	// The tutorial popup after the load pauses the world and covers the left of the screen: closed as by the player
	// (vanilla RequestClose unpauses "tutorial" itself, tutorialPopup.ws:317); without it, only the pause goes.
	if (w3cTestWorldUp && IsPausedForReason("tutorial"))
	{
		popup = (CR4TutorialPopup)GetGuiManager().GetPopup('TutorialPopup');
		if (popup)
			popup.RequestClose(true);
		if (IsPausedForReason("tutorial"))
			Unpause("tutorial");
		if (!w3cTestTutorialLogged)
		{
			w3cTestTutorialLogged = true;
			if (popup)
				LogChannel('W3C', "W3C-TEST-INFO tutorial closed");
			else
				LogChannel('W3C', "W3C-TEST-INFO tutorial unpaused");
		}
	}
}

@addMethod(CR4Game)
function W3CTestOnWorldUp() : void
{
	var lock : int;

	if (w3cTestPhase != 2)
		return;
	w3cTestWorldUp = true;
	// The game autosaves every 10 min (bin/config/base/gameplay.ini AutosaveTimeInterval) into the user's saves: a
	// 13 min scenario wrote one (T82). The lock lives as long as the test session; the game exits at its end.
	CreateNoSaveLock("w3c_test", lock, true, false);
}

@wrapMethod(CR4Game)
function OnAfterLoadingScreenGameStart() : void
{
	wrappedMethod();
	W3CTestOnWorldUp();
}

@addField(CR4Player)
var w3cTestTime : float;

@addField(CR4Player)
var w3cTestDone : bool;

// send_state: step 0 = not started, 1..3 = teleported to point <step>
@addField(CR4Player)
var w3cTestStep : int;

@addField(CR4Player)
var w3cTestStepTime : float;

@addField(CR4Player)
var w3cTestStepLogged : bool;

@addField(CR4Player)
var w3cTestStart : Vector;

@addField(CR4Player)
var w3cTestTarget : Vector;

// Teleports to the next point, P0 + (5,0,0), (0,5,0), (5,5,0). Returns false after point 3.
@addMethod(CR4Player)
function W3CTestNextPoint() : bool
{
	var target : Vector;

	if (w3cTestStep == 3)
		return false;
	if (w3cTestStep == 0)
		w3cTestStart = GetWorldPosition();
	w3cTestStep += 1;
	target = w3cTestStart;
	if (w3cTestStep != 2)
		target.X += 5;
	if (w3cTestStep != 1)
		target.Y += 5;
	Teleport(target);
	w3cTestTarget = target;
	w3cTestStepTime = w3cTestTime;
	w3cTestStepLogged = false;
	return true;
}

// The harness checks the STATEs the recording fakeclient got; this only proves the script ran.
@addMethod(CR4Player)
function W3CTestSendState() : bool
{
	var pos : Vector;

	if (w3cTestStep == 0)
		W3CTestNextPoint();
	if (!w3cTestStepLogged && w3cTestTime - w3cTestStepTime >= 1.0)
	{
		pos = GetWorldPosition();
		if (VecDistance2D(pos, w3cTestTarget) > 0.5)
		{
			LogChannel('W3C', "W3C-TEST FAIL send_state: point " + IntToString(w3cTestStep) + " not reached");
			return true;
		}
		LogChannel('W3C', "W3C-TEST-INFO point " + IntToString(w3cTestStep) + " " + FloatToStringPrec(pos.X, 3) + " " + FloatToStringPrec(pos.Y, 3) + " " + FloatToStringPrec(pos.Z, 3));
		w3cTestStepLogged = true;
	}
	if (w3cTestTime - w3cTestStepTime < 3.0)
		return false;
	if (W3CTestNextPoint())
		return false;
	LogChannel('W3C', "W3C-TEST PASS send_state");
	return true;
}

// ghost_leave: 0 = not started, 1 = waiting for the peer's puppet, 2 = puppet up
@addField(CR4Player)
var w3cGhostPhase : int;

@addField(CR4Player)
var w3cGhostId : int;

@addField(CR4Player)
var w3cGhostUpTime : float;

// Engine time and wall clock (ms) when the ghost scenario's 3 s clock window started (2 s after the move): the
// engine/wall ratio the orbiter runs at (T70, T78).
@addField(CR4Player)
var w3cClockFrom : float;

@addField(CR4Player)
var w3cClockMs : int;

// The clock line's ratio, and engine time and wall clock (ms) at the first sample: the pace check at the last one
@addField(CR4Player)
var w3cClockRatio : float;

@addField(CR4Player)
var w3cSampleFrom : float;

@addField(CR4Player)
var w3cSampleMs : int;

// Id of a live puppet, 0 if none. The tag lookup also catches a puppet the field lost track of.
@addMethod(CR4Player)
function W3CTestAnyPuppet() : int
{
	var id : int;

	for (id = 1; id <= 5; id += 1)
	{
		if (W3CPuppetUp(id) || theGame.GetEntityByTag(W3CPuppetTag(id)))
			return id;
	}
	return 0;
}

@addMethod(CR4Player)
function W3CTestGhostFail(reason : string) : bool
{
	var ratio : float;

	// a puppet failure while the engine left the orbiter's pace is the harness's (T78): say so first
	if (W3CTestOnEngineTime() && w3cGhostSamples >= 3 && w3cClockRatio > 0.0)
	{
		ratio = W3CTestClockRatio(w3cTestTime - w3cSampleFrom, theGame.GetLocalTimeAsMilliseconds() - w3cSampleMs);
		if (AbsF(ratio / w3cClockRatio - 1.0) > 0.1)
			reason = "harness: the engine ran " + FloatToStringPrec(ratio, 3) + " s a wall second while sampling, the orbiter "
				+ FloatToStringPrec(w3cClockRatio, 3) + ": its speed is off (" + reason + ")";
	}
	LogChannel('W3C', "W3C-TEST FAIL " + NameToString(theGame.W3CTestWorldScenario()) + ": " + reason);
	return true;
}

// The puppet is gone: it must have lived 5 s and vanished within 1 s of the peer's last new state, so the LEAVE
// removed it and not the 3 s silence timeout. True when it failed (the FAIL is logged).
// Not checked: the oneliner (CR4HudModuleOneliners.m_oneliners is private).
@addMethod(CR4Player)
function W3CTestGhostGone(now : float) : bool
{
	var up : float;
	var gap : float;

	up = now - w3cGhostUpTime;
	gap = now - W3CPuppetSeqTime(w3cGhostId);
	if (up < 5.0 || gap > 1.0)
		return W3CTestGhostFail("up " + FloatToStringPrec(up, 1) + " s, gone " + FloatToStringPrec(gap, 1) + " s after the last state");
	LogChannel('W3C', "W3C-TEST-INFO puppet gone in time");
	return false;
}

@addField(CR4Player)
var w3cVoicePhase : int;

@addField(CR4Player)
var w3cVoiceUpTime : float;

// M9 voice: Voice set to Open mic on the page (the harness keeps the user settings); the orbiter sends a 440 Hz tone from
// 3, then 20, then 60 m. The script waits 65 s with the peer; the harness judges the plugin log and the orbiter's recording.
@addMethod(CR4Player)
function W3CTestVoiceHear() : bool
{
	var w : CInGameConfigWrapper;
	var id : int;
	var now : float;

	w = theGame.GetInGameConfigWrapper();
	now = theGame.GetEngineTimeAsSeconds();
	id = W3CTestAnyPuppet();
	if (w3cVoicePhase == 0)
	{
		if (w.GetGroupIdx("W3Coop") < 0)
			return W3CTestGhostFail("the options page is not installed");
		w.SetVarValue('W3Coop', 'Voice', "2");
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cVoicePhase = 1;
	}
	else if (w3cVoicePhase == 1 && id != 0)
	{
		w3cVoicePhase = 2;
		w3cVoiceUpTime = now;
		LogChannel('W3C', "W3C-TEST-INFO voice peer " + IntToString(id));
	}
	else if (w3cVoicePhase == 1 && w3cTestTime > 120.0)
		return W3CTestGhostFail("no puppet within 120 s");
	else if (w3cVoicePhase == 2 && now - w3cVoiceUpTime > 65.0)
	{
		w.SetVarValue('W3Coop', 'Voice', "0");
		LogChannel('W3C', "W3C-TEST PASS voice_hear");
		return true;
	}
	if (w3cTestTime > 240.0)
		return W3CTestGhostFail("no result within 240 s");
	return false;
}

@addMethod(CR4Player)
function W3CTestGhostLeave() : bool
{
	var id : int;
	var now : float;

	now = theGame.GetEngineTimeAsSeconds();
	id = W3CTestAnyPuppet();
	if (w3cGhostPhase == 0)
	{
		if (id != 0)
			return W3CTestGhostFail("puppet " + IntToString(id) + " before any peer");
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cGhostPhase = 1;
	}
	else if (w3cGhostPhase == 1 && id != 0)
	{
		w3cGhostPhase = 2;
		w3cGhostId = id;
		w3cGhostUpTime = now;
		w3cGhostLeft = theGame.w3cPeerLeftNotices;  // the notice may come in the frame the puppet goes
		LogChannel('W3C', "W3C-TEST-INFO puppet up " + IntToString(id));
	}
	else if (w3cGhostPhase == 1 && w3cTestTime > 120.0)
		return W3CTestGhostFail("no puppet within 120 s");
	if (w3cGhostPhase == 2 && theGame.w3cPeerShown[w3cGhostId])
		w3cGhostAnnounced = true;  // T156: "Player n is in the session"
	if (w3cGhostPhase == 2 && id == 0)
	{
		if (W3CTestGhostGone(now))
			return true;
		if (!w3cGhostAnnounced)
			return W3CTestGhostFail("the peer was never announced in the session");
		w3cGhostPhase = 3;
		w3cGhostUpTime = now;
	}
	else if (w3cGhostPhase == 3 && W3C_Status() != 2)
		return W3CTestGhostFail("we left the session (status " + IntToString(W3C_Status()) + ")");
	else if (w3cGhostPhase == 3 && theGame.w3cPeerLeftNotices > w3cGhostLeft && !theGame.w3cPeerShown[w3cGhostId])
	{
		LogChannel('W3C', "W3C-TEST PASS ghost_leave");
		return true;
	}
	else if (w3cGhostPhase == 3 && now - w3cGhostUpTime > W3CPeerGoneTime() + 15.0)
		return W3CTestGhostFail("no 'left the session' in time after the puppet went");
	if (w3cTestTime > 180.0)
		return W3CTestGhostFail("no result within 180 s");
	return false;
}

@addField(CR4Player)
var w3cGhostAnnounced : bool;  // ghost_leave: the peer was announced while its puppet was up

@addField(CR4Player)
var w3cGhostLeft : int;  // ghost_leave: "left the session" notices when the puppet came up

// ghost_boat_land: the peer sails while orbiting the player on land. Its puppet comes up, the boat is refused, and for
// 20 s no puppet boat exists. (w3cGhostPhase, w3cGhostId, w3cGhostUpTime as in ghost_leave)
@addMethod(CR4Player)
function W3CTestBoatLand() : bool
{
	var id : int;
	var boats : array<CEntity>;

	id = W3CTestAnyPuppet();
	theGame.GetEntitiesByTag('w3c_boat', boats);
	if (boats.Size() > 0)
		return W3CTestGhostFail("a puppet boat on land");
	if (w3cGhostPhase == 0)
	{
		if (id != 0)
			return W3CTestGhostFail("puppet " + IntToString(id) + " before any peer");
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cGhostPhase = 1;
	}
	else if (w3cGhostPhase == 1 && id != 0)
	{
		w3cGhostPhase = 2;
		w3cGhostId = id;
		w3cGhostUpTime = w3cTestTime;
		LogChannel('W3C', "W3C-TEST-INFO puppet up " + IntToString(id));
	}
	else if (w3cGhostPhase == 1 && w3cTestTime > 120.0)
		return W3CTestGhostFail("no puppet within 120 s");
	else if (w3cGhostPhase == 2 && w3cTestTime - w3cGhostUpTime > 20.0)
	{
		if (!W3CPuppetBoatRefused(w3cGhostId))
			return W3CTestGhostFail("the sailing peer's boat was never refused");
		LogChannel('W3C', "W3C-TEST PASS ghost_boat_land");
		return true;
	}
	else if (w3cGhostPhase == 2 && id == 0)
		return W3CTestGhostFail("the puppet went away");
	return false;
}

// ghost_toggle: the peer flips its mounted flag every 0.2 s until it leaves. While its puppet is up, at most one horse a
// second is spawned (and some are: the toggling arrives); after the LEAVE no horse of it is left.
// (w3cGhostPhase, w3cGhostId, w3cGhostUpTime as in ghost_leave; w3cGhostSamples: horse spawns when the puppet came up)
@addMethod(CR4Player)
function W3CTestToggle() : bool
{
	var id : int;
	var up : float;
	var spawns : int;

	id = W3CTestAnyPuppet();
	if (w3cGhostPhase == 0)
	{
		if (id != 0)
			return W3CTestGhostFail("puppet " + IntToString(id) + " before any peer");
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cGhostPhase = 1;
	}
	else if (w3cGhostPhase == 1 && id != 0)
	{
		w3cGhostPhase = 2;
		w3cGhostId = id;
		w3cGhostUpTime = w3cTestTime;
		w3cGhostSamples = 0;  // the puppet's first horse may come in the same tick as the puppet: count it
		LogChannel('W3C', "W3C-TEST-INFO puppet up " + IntToString(id));
	}
	else if (w3cGhostPhase == 1 && w3cTestTime > 120.0)
		return W3CTestGhostFail("no puppet within 120 s");
	else if (w3cGhostPhase == 2)
	{
		up = w3cTestTime - w3cGhostUpTime;
		spawns = W3CPuppetHorseSpawns(w3cGhostId) - w3cGhostSamples;
		if (spawns > FloorF(up) + 2)  // one a second, the first at once, and one more for rounding
			return W3CTestGhostFail(IntToString(spawns) + " horses in " + FloatToStringPrec(up, 1) + " s");
		if (id == 0)
		{
			LogChannel('W3C', "W3C-TEST-INFO toggle horses " + IntToString(spawns) + " in " + FloatToStringPrec(up, 1) + " s");
			if (theGame.GetEngineTimeAsSeconds() - W3CPuppetSeqTime(w3cGhostId) > 1.0)  // the LEAVE, not the silence timeout
				return W3CTestGhostFail("the puppet went " + FloatToStringPrec(theGame.GetEngineTimeAsSeconds()
					- W3CPuppetSeqTime(w3cGhostId), 1) + " s after the last state");
			if (theGame.GetEntityByTag(W3CPuppetHorseTag(w3cGhostId)))
				return W3CTestGhostFail("a horse of player " + IntToString(w3cGhostId) + " is left after the LEAVE");
			if (up < 10.0 || spawns < 5)
				return W3CTestGhostFail(IntToString(spawns) + " horses in " + FloatToStringPrec(up, 1) + " s: the toggling did not arrive");
			LogChannel('W3C', "W3C-TEST PASS ghost_toggle");
			return true;
		}
	}
	if (w3cTestTime > 240.0)
		return W3CTestGhostFail("no result within 240 s");
	return false;
}

// ghost_transitions: the peer walks, rides, walks, swims and walks (STATE flags 0, 1, 0, 2, 0). Each time its flags
// change, the puppet's mode (1 on its horse, 2 swimming, 4 in a boat, summed) follows within 3 s and keeps it, before
// the next change; from 3 s after the dismount on no horse of the peer is left. PASS 5 s into the last walk. (w3cGhostPhase, w3cGhostId as in ghost_toggle)
@addField(CR4Player)
var w3cTransStep : int;  // index into the flag sequence of the flags last received

@addField(CR4Player)
var w3cTransSince : float;  // test time the flags last changed

@addField(CR4Player)
var w3cTransFollowed : bool;  // the puppet's mode matched the flags since

function W3CTestTransitionFlags(step : int) : int
{
	if (step == 1)
		return 1;
	if (step == 3)
		return 2;
	return 0;
}

@addMethod(CR4Player)
function W3CTestTransitions() : bool
{
	var id : int;
	var flags : int;
	var mode : int;
	var since : float;
	var swimSet : bool;
	var swimNpc : bool;

	id = W3CTestAnyPuppet();
	if (w3cGhostPhase == 0)
	{
		if (id != 0)
			return W3CTestGhostFail("puppet " + IntToString(id) + " before any peer");
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cGhostPhase = 1;
		return false;
	}
	if (w3cGhostPhase == 1)
	{
		if (id == 0)
		{
			if (w3cTestTime > 120.0)
				return W3CTestGhostFail("no puppet within 120 s");
			return false;
		}
		LogChannel('W3C', "W3C-TEST-INFO puppet up " + IntToString(id));
		w3cGhostPhase = 2;
		w3cGhostId = id;
		w3cTransStep = 0;
		w3cTransSince = w3cTestTime;
		w3cTransFollowed = false;
	}
	if (id != w3cGhostId || !W3CPuppetUp(id))  // a leftover tagged entity is no puppet
		return W3CTestGhostFail("the puppet went away in step " + IntToString(w3cTransStep));
	flags = 0;
	if (w3cPuppetMounted[id])
		flags += 1;
	if (w3cPuppetSwimming[id])
		flags += 2;
	if (w3cPuppetSailing[id])
		flags += 4;
	if (flags != W3CTestTransitionFlags(w3cTransStep))
	{
		if (w3cTransStep == 4 || flags != W3CTestTransitionFlags(w3cTransStep + 1))
			return W3CTestGhostFail("flags " + IntToString(flags) + " after step " + IntToString(w3cTransStep));
		if (!w3cTransFollowed)
			return W3CTestGhostFail("step " + IntToString(w3cTransStep) + " never followed before flags " + IntToString(flags));
		w3cTransStep += 1;
		w3cTransSince = w3cTestTime;
		w3cTransFollowed = false;
		LogChannel('W3C', "W3C-TEST-INFO transition " + IntToString(w3cTransStep) + " flags " + IntToString(flags));
	}
	mode = 0;  // the same bits as the flags: two modes at once never match one flag
	if (W3CPuppetRiding(id) == 1)
		mode += 1;
	swimSet = w3cPuppetSwimSet[id];
	swimNpc = w3cPuppets[id].IsSwimming();
	if (swimSet && swimNpc)
		mode += 2;
	else if (swimSet || swimNpc)  // the cached state and the NPC disagree: matches no flags
		mode += 8;
	if (W3CPuppetSails(id) == 1)
		mode += 4;
	since = w3cTestTime - w3cTransSince;
	if (mode != flags)
	{
		if (w3cTransFollowed)
			return W3CTestGhostFail("step " + IntToString(w3cTransStep) + ": mode " + IntToString(mode) + " after it followed");
		if (since > 3.0)
			return W3CTestGhostFail("step " + IntToString(w3cTransStep) + ": mode " + IntToString(mode) + " 3 s after flags "
				+ IntToString(flags));
		return false;
	}
	if (!w3cTransFollowed && since > 3.0)
		return W3CTestGhostFail("step " + IntToString(w3cTransStep) + " followed late, after " + FloatToStringPrec(since, 1) + " s");
	if (!w3cTransFollowed)
	{
		w3cTransFollowed = true;
		LogChannel('W3C', "W3C-TEST-INFO transition " + IntToString(w3cTransStep) + " followed in " + FloatToStringPrec(since, 1) + " s");
	}
	if ((w3cTransStep > 2 || (w3cTransStep == 2 && since > 3.0)) && theGame.GetEntityByTag(W3CPuppetHorseTag(id)))
		return W3CTestGhostFail("a horse of player " + IntToString(id) + " is left in step " + IntToString(w3cTransStep)
			+ " (the dismount is step 2)");
	if (w3cTransStep == 4 && since > 5.0)
	{
		LogChannel('W3C', "W3C-TEST PASS ghost_transitions");
		return true;
	}
	if (w3cTestTime > 240.0)
		return W3CTestGhostFail("no result within 240 s");
	return false;
}

// ghost: phases 0 = not started, 1 = moved to the open spot, 2 = waiting for the puppet, 3 = sampling
// (w3cGhostPhase, w3cGhostId, w3cGhostUpTime as above; w3cGhostUpTime is the test time of the last phase change)
@addField(CR4Player)
var w3cGhostSamples : int;

@addField(CR4Player)
var w3cGhostGood : int;

@addField(CR4Player)
var w3cGhostNext : float;

// Samples with the puppet's move type run or sprint, and the sum of its ground speeds
@addField(CR4Player)
var w3cGhostRunning : int;

@addField(CR4Player)
var w3cGhostSpeedSum : float;

// ghost_swim: samples with the puppet within 0.5 m of swimming depth
@addField(CR4Player)
var w3cGhostFloat : int;

// ghost_run, ghost_sprint: no spot round the player had a clear orbit
@addField(CR4Player)
var w3cGhostNoOrbit : bool;

// ghost_sprint: samples with move type sprint, the previous run or sprint sample's move type and how often it changed
@addField(CR4Player)
var w3cGhostSprints : int;

@addField(CR4Player)
var w3cGhostLastGait : int;

@addField(CR4Player)
var w3cGhostSwitches : int;

// ghost_horse: the puppet's teleport count when sampling started
@addField(CR4Player)
var w3cGhostTeleports : int;

// ghost_gallop: the wolves spawned on the orbit and the samples with one within 10 m of the puppet (T83)
@addField(CR4Player)
var w3cGhostWolves : array<CEntity>;

@addField(CR4Player)
var w3cGhostWolfNear : int;


// ghost_gallop: four wolves on the puppet's orbit (16 m round the player), 90 degrees apart. A riderless horse bolted
// from wild wolves 10 m away at ~12 m/s (T79); these make every run meet them.
@addMethod(CR4Player)
function W3CTestSpawnWolves() : void
{
	var tpl : CEntityTemplate;
	var p : Vector;
	var spot : Vector;
	var z : float;
	var k : int;
	var tags : array<name>;
	var wolf : CEntity;

	tpl = (CEntityTemplate)LoadResource("characters\npc_entities\monsters\wolf_lvl1.w2ent", true);
	tags.PushBack('w3c_test_wolf');
	p = w3cBumpStart;  // the orbit's centre
	for (k = 0; tpl && k < 4; k += 1)
	{
		spot = p + VecFromHeading(90.0 * k) * 16.0;
		if (theGame.GetWorld().NavigationComputeZ(spot, p.Z - 8.0, p.Z + 8.0, z))
			spot.Z = z;
		else
			spot.Z = p.Z;
		wolf = theGame.CreateEntity(tpl, spot, EulerAngles(0, 0, 0), true, false, false, PM_DontPersist, tags);
		if (wolf)
			w3cGhostWolves.PushBack(wolf);
	}
	LogChannel('W3C', "W3C-TEST-INFO wolves " + IntToString(w3cGhostWolves.Size()));
}

// Distance (2D) from the puppet to the nearest live spawned wolf, 1000 without one.
@addMethod(CR4Player)
function W3CTestNearestWolf() : float
{
	var k : int;
	var d : float;
	var best : float;

	best = 1000.0;
	for (k = 0; k < w3cGhostWolves.Size(); k += 1)
	{
		if (!w3cGhostWolves[k] || !((CActor)w3cGhostWolves[k]).IsAlive())
			continue;
		d = VecDistance2D(w3cGhostWolves[k].GetWorldPosition(), w3cPuppets[w3cGhostId].GetWorldPosition());
		best = MinF(best, d);
	}
	LogChannel('W3C', "W3C-TEST-INFO wolf " + FloatToStringPrec(best, 1));
	return best;
}

// Whether a body 0.4 m wide can run the whole orbit of this radius round centre on the navmesh (24 chords) within 1 m
// of the centre's height. The fakeclient orbits blind and flat: next to the fixture's start the 6 m circle crosses
// obstacles the navmesh also reports, and the puppet stopped against them every lap (T72).
function W3CTestOrbitClear(centre : Vector, radius : float) : bool
{
	var i : int;
	var a : Vector;
	var z : float;

	for (i = 0; i < 24; i += 1)
	{
		a = centre + VecFromHeading(15.0 * i) * radius;
		if (!theGame.GetWorld().NavigationComputeZ(a, centre.Z - 1.0, centre.Z + 1.0, z)
			|| !theGame.GetWorld().NavigationLineTest(a, centre + VecFromHeading(15.0 * (i + 1)) * radius, 0.2, false, true))
			return false;
	}
	return true;
}

// An open spot to the left of and a little ahead of the player, so the orbit and the puppet's path are not blocked.
// ghost_run (6 m orbit), ghost_sprint and ghost_horse (8 m) take the first spot from there and on rings 10-40 m round the player
// whose orbit is clear; ghost_gallop (16 m) on rings 20-200 m (T79: no clear 10-20 m orbit within 50 m of the fixture's start,
// the first 16 m one 120 m away).
@addMethod(CR4Player)
function W3CTestGhostMove() : void
{
	var p : Vector;
	var h : float;
	var spot : Vector;
	var radius : float;
	var k : int;
	var z : float;
	var ground : bool;
	var ring : float;
	var last : int;

	p = GetWorldPosition();
	h = GetHeading();
	spot = p + VecFromHeading(h - 90.0) * 6.0 + VecFromHeading(h) * 2.0;
	spot.Z = p.Z;
	if (W3CTestGhostKind() == 'ghost_run')
		radius = 6.0;
	if (W3CTestGhostKind() == 'ghost_sprint' || theGame.W3CTestWorldScenario() == 'ghost_horse')
		radius = 8.0;
	ring = 10.0;
	last = 48;
	if (theGame.W3CTestWorldScenario() == 'ghost_gallop')
	{
		// wolves roam round its spot (T79): a player killed or knocked away would leave the checked orbit
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		radius = 16.0;
		ring = 20.0;
		last = 120;
	}
	for (k = 0; radius > 0.0 && k <= last; k += 1)
	{
		if (k > 0)  // ring (k - 1) / 12, 30 degrees apart
			spot = p + VecFromHeading(h + 30.0 * ((k - 1) % 12)) * ring * (1 + (k - 1) / 12);
		ground = theGame.GetWorld().NavigationComputeZ(spot, p.Z - ring / 2.0, p.Z + ring / 2.0, z);
		spot.Z = z;
		if (ground && W3CTestOrbitClear(spot, radius))
		{
			LogChannel('W3C', "W3C-TEST-INFO open orbit " + IntToString(k));
			break;
		}
		if (k == last)
		{
			LogChannel('W3C', "W3C-TEST-INFO no open orbit");
			w3cGhostNoOrbit = true;
			spot = p + VecFromHeading(h - 90.0) * 6.0 + VecFromHeading(h) * 2.0;
			spot.Z = p.Z;
		}
	}
	// the white-orchard fixture's river, 3.2 m deep (T38)
	if (theGame.W3CTestWorldScenario() == 'ghost_swim' || theGame.W3CTestWorldScenario() == 'ghost_boat')
	{
		spot = Vector(4.82, 48.93, 0.0, 1.0);
		spot.Z = theGame.GetWorld().GetWaterLevel(spot, true) - 1.05;  // swimming depth: dropped in at the surface the
		// player sometimes dives to the bed (seen once, Z -3.07)
	}
	Teleport(spot);
}

// ghost: within 1.5 m in 90 % of 30 samples, move type run or sprint in at most 20 %. ghost_run: every sample within
// 4.5 m (a running puppet trails the latest state by ~0.8 s, ~3.2 m at 4 m/s, section 1.7), move type run or sprint in
// 80 % and a mean engine ground speed above 2.0 m/s (walking measures ~1.4, a teleport gives none; one sample of
// GetVelocity swings 1.7-5.4 m/s while running, so only the mean is checked).
// ghost_run also: no teleport and no sprint sample. ghost_sprint: as ghost_run, within 6 m (a sprinting puppet trails further), at most 2 teleports while sampling (a
// sprinting puppet that turns round past its lead point stops; the stuck teleport ends it, backlog), at least 5
// samples each with move type sprint and run and at least 3 switches between run and sprint: the peer switches between run and
// sprint speed every 3 s (T72).
// ghost_swim: the puppet swims in every sample, floats within 0.5 m of swimming depth (1.05 m below the surface, T38) in
// 90 % (on the river bed it would be ~3.2 m deep; the peer's own height is not used, a diving peer is deeper), every sample within 1.5 m (below the 2.5 m orbit radius) and at most 3 teleports while sampling.
// ghost_boat: in its boat in every sample, the player can never board it, the boat within 3 m in 90 % (it glides
// toward the lead point, T54), at most 3 teleports; then the orbiter leaves and no puppet boat may remain.
// ghost_gallop: as ghost_horse at a gallop on a 16 m orbit, within 5 m, no teleport and a mean horse speed above 5 m/s (T79),
// with four spawned wolves on the orbit, one within 10 m of the puppet in at least 3 samples after the first, and the
// horse never above 9 m/s (T83).
// ghost_horse: on its horse in every sample, every sample within 3 m, at most 1 teleport while sampling and a mean
// horse speed above 0.8 m/s: the horse turns toward its move direction and walks the clear 8 m orbit (T74 measured a
// maximum error of 1.64 m without a teleport; before the turn, 7.17 m and a teleport every 4-5 s).
@addMethod(CR4Player)
function W3CTestGhostSample() : bool
{
	var ratio : float;
	var err : float;
	var gait : int;
	var v : float;
	var limit : float;
	var run : bool;
	var gallop : bool;
	var horse : bool;
	var riding : int;
	var tp : int;
	var swim : bool;
	var swims : int;
	var depth : float;
	var boat : bool;
	var sails : int;
	var sprint : bool;

	sprint = W3CTestGhostKind() == 'ghost_sprint';
	run = W3CTestGhostKind() == 'ghost_run' || sprint;
	gallop = theGame.W3CTestWorldScenario() == 'ghost_gallop';
	horse = theGame.W3CTestWorldScenario() == 'ghost_horse' || gallop;
	swim = theGame.W3CTestWorldScenario() == 'ghost_swim';
	boat = theGame.W3CTestWorldScenario() == 'ghost_boat';
	limit = 1.5;
	if (boat)
		limit = 3.0;
	if (run)
		limit = 4.5;
	if (sprint)
		limit = 6.0;
	if (horse)
		limit = 3.0;
	if (gallop)
		limit = 5.0;
	if (swim)
		limit = 1.5;
	swims = W3CPuppetSwims(w3cGhostId);
	depth = W3CPuppetDepth(w3cGhostId);
	err = W3CPuppetError(w3cGhostId);
	gait = W3CPuppetGait(w3cGhostId);
	v = W3CPuppetGroundSpeed(w3cGhostId);
	riding = W3CPuppetRiding(w3cGhostId);
	sails = W3CPuppetSails(w3cGhostId);
	if (w3cGhostSamples == 0)
		w3cGhostTeleports = W3CPuppetTeleports(w3cGhostId);
	tp = W3CPuppetTeleports(w3cGhostId) - w3cGhostTeleports;
	if (err < 0.0)
		return W3CTestGhostFail("the puppet vanished after " + IntToString(w3cGhostSamples) + " samples");
	if (gallop && w3cGhostSamples == 0)
	{
		W3CTestSpawnWolves();
		if (w3cGhostWolves.Size() == 0)
			return W3CTestGhostFail("harness: no wolf spawned");
	}
	if (gallop && W3CTestNearestWolf() <= 10.0 && w3cGhostSamples > 0)  // not on the spawn tick: the ring alone is near
		w3cGhostWolfNear += 1;
	LogChannel('W3C', "W3C-TEST-INFO ghost err " + FloatToStringPrec(err, 2) + " gait " + IntToString(gait) + " v "
		+ FloatToStringPrec(v, 2) + " ride " + IntToString(riding) + " tp " + IntToString(tp) + " swim " + IntToString(swims)
		+ " depth " + FloatToStringPrec(depth, 2) + " boat " + IntToString(sails) + " peer "
		+ FloatToStringPrec(w3cPuppetSpeed[w3cGhostId], 2) + " clock " + FloatToStringPrec(w3cPuppetClock[w3cGhostId], 3));
	if (boat)
	{
		if (sails != 1)
			return W3CTestGhostFail("the puppet is not in its boat in sample " + IntToString(w3cGhostSamples + 1));
		if (!W3CPuppetBoatHasComponents(w3cGhostId))
			return W3CTestGhostFail("the puppet's boat lacks its trigger or a mount interaction");
		if (W3CPuppetBoatBoardable(w3cGhostId))
			return W3CTestGhostFail("the player could board the puppet's boat");
		if (IsOnBoat())  // the boat circles the swimming player: its trigger would say so (boat.ws OnAreaEnter)
			return W3CTestGhostFail("the puppet's boat put the player on board");
		if (tp > 3)
			return W3CTestGhostFail(IntToString(tp) + " teleports while sampling");
	}
	else if (sails != 0)
		return W3CTestGhostFail("the puppet of a peer not sailing is in a boat");
	if (horse)
	{
		if (riding != 1)
			return W3CTestGhostFail("the puppet is not on its horse in sample " + IntToString(w3cGhostSamples + 1));
		if (tp > 1 || (gallop && tp > 0))
			return W3CTestGhostFail(IntToString(tp) + " teleports while sampling");
		if (gallop && v > 9.0)  // gallop 6.1-6.8 m/s; a horse bolting from the wolves runs 11.5-12.1 (T83)
			return W3CTestGhostFail("the horse ran " + FloatToStringPrec(v, 2) + " m/s in sample " + IntToString(w3cGhostSamples + 1));
	}
	else if (riding != 0)
		return W3CTestGhostFail("the puppet of a peer on foot rides");
	if (swim)
	{
		if (swims != 1)
			return W3CTestGhostFail("the puppet does not swim in sample " + IntToString(w3cGhostSamples + 1));
		if (tp > 3)
			return W3CTestGhostFail(IntToString(tp) + " teleports while sampling");
		if (AbsF(depth - 1.05) <= 0.5)
			w3cGhostFloat += 1;
	}
	else if (swims != 0)
		return W3CTestGhostFail("the puppet of a peer on land swims");
	if (sprint && tp > 2)  // a sprinting puppet that turned round stands until the stuck teleport (1.5 s, T72)
		return W3CTestGhostFail(IntToString(tp) + " teleports while sampling");
	if (run && !sprint && tp > 0)
		return W3CTestGhostFail(IntToString(tp) + " teleports while sampling");
	if (run && !sprint && gait == 3)  // a running peer is not shown sprinting (T72)
		return W3CTestGhostFail("the puppet of a running peer sprints in sample " + IntToString(w3cGhostSamples + 1));
	if (gait == 3)
		w3cGhostSprints += 1;
	if (gait == 2 || gait == 3)  // run/sprint switches only, not a walk or the reset after a teleport
	{
		if (w3cGhostLastGait != 0 && gait != w3cGhostLastGait)
			w3cGhostSwitches += 1;
		w3cGhostLastGait = gait;
	}
	w3cGhostSamples += 1;
	if (w3cGhostSamples == 1)
	{
		w3cSampleFrom = w3cTestTime;
		w3cSampleMs = theGame.GetLocalTimeAsMilliseconds();
	}
	if (err <= limit)
		w3cGhostGood += 1;
	if (gait >= 2)
		w3cGhostRunning += 1;
	w3cGhostSpeedSum += MaxF(v, 0.0);
	w3cGhostNext += 1.0;
	if (w3cGhostSamples < 30)
		return false;
	ratio = W3CTestClockRatio(w3cTestTime - w3cSampleFrom, theGame.GetLocalTimeAsMilliseconds() - w3cSampleMs);
	if (W3CTestOnEngineTime() && AbsF(ratio / w3cClockRatio - 1.0) > 0.1)
		return W3CTestGhostFail("the samples passed");  // W3CTestGhostFail names the pace
	if ((!run && !horse && !swim && !boat && w3cGhostGood * 10 < w3cGhostSamples * 9) || (run && w3cGhostGood < w3cGhostSamples))
		return W3CTestGhostFail(IntToString(w3cGhostGood) + " of " + IntToString(w3cGhostSamples) + " samples within "
			+ FloatToStringPrec(limit, 1) + " m");
	if (boat && w3cGhostGood * 10 < w3cGhostSamples * 9)
		return W3CTestGhostFail(IntToString(w3cGhostGood) + " of " + IntToString(w3cGhostSamples) + " samples within "
			+ FloatToStringPrec(limit, 1) + " m");
	if (boat && w3cGhostSpeedSum < 0.4 * w3cGhostSamples)  // a boat left at the orbit's centre is within 3 m too
		return W3CTestGhostFail("mean boat speed " + FloatToStringPrec(w3cGhostSpeedSum / w3cGhostSamples, 2) + " m/s");
	if (boat)
	{
		LogChannel('W3C', "W3C-TEST-INFO boat samples done, waiting for the peer to leave");
		w3cGhostUpTime = w3cTestTime;
		w3cGhostPhase = 4;
		return false;
	}
	if (swim && (w3cGhostGood < w3cGhostSamples || w3cGhostFloat * 10 < w3cGhostSamples * 9))
		return W3CTestGhostFail(IntToString(w3cGhostGood) + " of " + IntToString(w3cGhostSamples) + " samples within "
			+ FloatToStringPrec(limit, 1) + " m, " + IntToString(w3cGhostFloat) + " within 0.5 m of swimming depth");
	if (horse && w3cGhostGood < w3cGhostSamples)
		return W3CTestGhostFail(IntToString(w3cGhostGood) + " of " + IntToString(w3cGhostSamples) + " samples within "
			+ FloatToStringPrec(limit, 1) + " m");
	if (horse && (w3cGhostSpeedSum < 0.8 * w3cGhostSamples || (gallop && w3cGhostSpeedSum < 5.0 * w3cGhostSamples)))
		return W3CTestGhostFail("mean horse speed " + FloatToStringPrec(w3cGhostSpeedSum / w3cGhostSamples, 2) + " m/s");
	if (gallop && w3cGhostWolfNear < 3)  // the wolves never came near: the check above proved nothing about them
		return W3CTestGhostFail("harness: a wolf within 10 m of the puppet in " + IntToString(w3cGhostWolfNear) + " samples");
	if (!horse && !swim && !boat && ((run && w3cGhostRunning * 10 < w3cGhostSamples * 8) || (!run && w3cGhostRunning * 10 > w3cGhostSamples * 2)))
		return W3CTestGhostFail(IntToString(w3cGhostRunning) + " of " + IntToString(w3cGhostSamples) + " samples running");
	if (run && w3cGhostSpeedSum < 2.0 * w3cGhostSamples)
		return W3CTestGhostFail("mean ground speed " + FloatToStringPrec(w3cGhostSpeedSum / w3cGhostSamples, 2) + " m/s");
	if (sprint && (w3cGhostSprints < 5 || w3cGhostRunning - w3cGhostSprints < 5 || w3cGhostSwitches < 3))
		return W3CTestGhostFail(IntToString(w3cGhostSprints) + " samples sprinting, "
			+ IntToString(w3cGhostRunning - w3cGhostSprints) + " running, " + IntToString(w3cGhostSwitches) + " switches");
	LogChannel('W3C', "W3C-TEST PASS " + NameToString(theGame.W3CTestWorldScenario()));
	return true;
}

// Engine seconds per wall second over a span. Below 15 fps the engine clamps a frame to 1/15 s and runs slower than the
// wall clock.
function W3CTestClockRatio(engine : float, wallMs : int) : float
{
	if (wallMs < 0)  // the local clock passed midnight, if it counts the time of day (UNKNOWN)
		wallMs += 86400000;
	if (wallMs <= 500)  // a bogus span: assume real time
		return 1.0;
	return ClampF(engine * 1000.0 / wallMs, 0.1, 1.0);
}

// The ghost scenario whose checks a scenario uses (a peer on another clock, T98): ghost_wall and ghost_skew_slow are
// judged as ghost_run, ghost_skew_fast as ghost_sprint.
function W3CTestGhostKind() : name
{
	var scenario : name;

	scenario = theGame.W3CTestWorldScenario();
	if (scenario == 'ghost_wall' || scenario == 'ghost_skew_slow')
		return 'ghost_run';
	if (scenario == 'ghost_skew_fast')
		return 'ghost_sprint';
	return scenario;
}

// The scenarios whose orbiter runs on engine time (CLOCK in tools/test/ingame.sh): the clock line sets its scale, and the
// sampling checks the engine kept that pace (T78: a scale taken while the world streamed in was 0.24 against 0.64).
function W3CTestOnEngineTime() : bool
{
	var scenario : name;

	scenario = theGame.W3CTestWorldScenario();
	return scenario == 'ghost' || scenario == 'ghost_run' || scenario == 'ghost_sprint' || scenario == 'ghost_horse'
		|| scenario == 'ghost_gallop' || scenario == 'ghost_skew_slow' || scenario == 'ghost_skew_fast';
}

@addMethod(CR4Player)
function W3CTestGhost() : bool
{
	var id : int;

	if (w3cGhostPhase == 0)
	{
		W3CTestGhostMove();
		w3cGhostUpTime = w3cTestTime;
		w3cClockFrom = 0.0;
		w3cGhostPhase = 1;
	}
	else if (w3cGhostPhase == 1 && w3cClockFrom == 0.0 && w3cTestTime - w3cGhostUpTime >= 2.0)
	{
		// the clock is measured after the move has settled: the world streams in round the new spot for a while and the
		// engine runs slower then (T78: 0.24 measured in the first 2 s, 0.64 over the sampling)
		w3cClockFrom = w3cTestTime;
		w3cClockMs = theGame.GetLocalTimeAsMilliseconds();
	}
	else if (w3cGhostPhase == 1 && w3cClockFrom > 0.0 && w3cTestTime - w3cClockFrom >= 3.0)
	{
		id = W3CTestAnyPuppet();
		if (id != 0)
			return W3CTestGhostFail("puppet " + IntToString(id) + " before any peer");
		if ((theGame.W3CTestWorldScenario() == 'ghost_swim' || theGame.W3CTestWorldScenario() == 'ghost_boat') && !IsSwimming())
			return W3CTestGhostFail("the player does not swim at the river spot");
		if (w3cGhostNoOrbit)
			return W3CTestGhostFail("no spot with a clear orbit");
		w3cClockRatio = W3CTestClockRatio(w3cTestTime - w3cClockFrom, theGame.GetLocalTimeAsMilliseconds() - w3cClockMs);
		LogChannel('W3C', "W3C-TEST-INFO clock " + FloatToStringPrec(w3cClockRatio, 3));
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cBumpStart = GetWorldPosition();
		w3cGhostUpTime = w3cTestTime;
		w3cGhostPhase = 2;
	}
	else if (w3cGhostPhase == 2)
	{
		id = W3CTestAnyPuppet();
		if (id != 0)
		{
			LogChannel('W3C', "W3C-TEST-INFO puppet up " + IntToString(id));
			w3cGhostId = id;
			w3cGhostNext = w3cTestTime + 5.0;
			if (theGame.W3CTestWorldScenario() == 'ghost_bump')  // the orbit shrinks at 8 s of the orbiter's time
				w3cGhostNext = w3cTestTime + 10.0;
			w3cGhostPhase = 3;
		}
		else if (w3cTestTime - w3cGhostUpTime > 120.0)
			return W3CTestGhostFail("no puppet within 120 s");
	}
	else if (w3cGhostPhase == 3 && w3cTestTime >= w3cGhostNext && theGame.W3CTestWorldScenario() == 'ghost_bump')
		return W3CTestBumpSample();
	else if (w3cGhostPhase == 3 && w3cTestTime >= w3cGhostNext)
		return W3CTestGhostSample();
	else if (w3cGhostPhase == 4)
		return W3CTestBoatGone();
	return false;
}

// ghost_bump: where the player stood before the peer came.
@addField(CR4Player)
var w3cBumpStart : Vector;

function W3CTestBool(b : bool) : string
{
	if (b)
		return "1";
	return "0";
}

// ghost_bump: samples with the peer's position inside the player's body (the orbit of 0.5 m) and after it.
@addField(CR4Player)
var w3cBumpInside : int;

@addField(CR4Player)
var w3cBumpAfter : int;

@addField(CR4Player)
var w3cBumpRun : int;

// ghost_bump, one sample a second from 10 s after the puppet appeared. In every sample the player stands within 0.5 m
// of where it stood before the peer came (a puppet walking into the player shoved it 0.9 m in a second, one starting
// to move beside it 0.75 m, T62; bodies switched on while they overlap 1.3 m, T61) and at most 3 teleports. While the
// peer's position is inside the player's body (the orbiter's 0.5 m orbit) the puppet waits 0.9-2.0 m from the player in
// 90 % of at least 10 samples, with character collisions on from the third such sample (without collisions it walked through, 0.16-0.34 m, T61); once the orbit
// widens again the puppet follows: within 1.5 m of the peer's latest position in 3 samples in a row within 15 samples.
// The script cannot walk the player into a standing puppet, so whether the engine then blocks the player is a manual
// check.
@addMethod(CR4Player)
function W3CTestBumpSample() : bool
{
	var me : Vector;
	var d : float;
	var moved : float;
	var err : float;
	var tp : int;
	var inside : bool;

	if (!W3CPuppetUp(w3cGhostId))
		return W3CTestGhostFail("the puppet vanished after " + IntToString(w3cGhostSamples) + " samples");
	me = GetWorldPosition();
	if (w3cGhostSamples == 0)
		w3cGhostTeleports = W3CPuppetTeleports(w3cGhostId);
	d = VecDistance2D(me, w3cPuppets[w3cGhostId].GetWorldPosition());
	moved = VecDistance2D(me, w3cBumpStart);
	err = W3CPuppetError(w3cGhostId);
	tp = W3CPuppetTeleports(w3cGhostId) - w3cGhostTeleports;
	inside = VecDistance2D(w3cPuppetTarget[w3cGhostId], me) < 1.2;
	LogChannel('W3C', "W3C-TEST-INFO bump d " + FloatToStringPrec(d, 2) + " moved " + FloatToStringPrec(moved, 2)
		+ " tp " + IntToString(tp) + " collide " + IntToString(W3CPuppetColliding(w3cGhostId)) + " inside "
		+ W3CTestBool(inside) + " err " + FloatToStringPrec(err, 2));
	if (inside && w3cBumpAfter == 0 && w3cBumpInside >= 3 && W3CPuppetColliding(w3cGhostId) != 1)
		return W3CTestGhostFail("the waiting puppet has no collisions in sample " + IntToString(w3cGhostSamples + 1));
	if (moved > 0.5)
		return W3CTestGhostFail("the player was pushed " + FloatToStringPrec(moved, 2) + " m");
	if (tp > 3)
		return W3CTestGhostFail(IntToString(tp) + " teleports while sampling");
	w3cGhostSamples += 1;
	w3cGhostNext += 1.0;
	if (inside && w3cBumpAfter == 0)
	{
		w3cBumpInside += 1;
		if (d >= 0.9 && d <= 2.0)
			w3cGhostGood += 1;
	}
	else if (w3cBumpInside >= 10)
	{
		w3cBumpAfter += 1;
		w3cBumpRun += 1;
		if (err > 1.5)
			w3cBumpRun = 0;
		if (w3cBumpRun >= 3)
		{
			if (w3cGhostGood * 10 < w3cBumpInside * 9)
				return W3CTestGhostFail(IntToString(w3cGhostGood) + " of " + IntToString(w3cBumpInside)
					+ " samples inside with the puppet 0.9-2.0 m from the player");
			LogChannel('W3C', "W3C-TEST PASS ghost_bump");
			return true;
		}
		if (w3cBumpAfter >= 15)
			return W3CTestGhostFail("the puppet did not follow within 15 s once the orbit widened");
	}
	if (w3cGhostSamples >= 80)
		return W3CTestGhostFail(IntToString(w3cBumpInside) + " samples inside in 80");
	return false;
}

// ghost_boat after sampling: the orbiter's LEAVE removes the puppet and its boat.
@addMethod(CR4Player)
function W3CTestBoatGone() : bool
{
	var boats : array<CEntity>;

	if (W3CPuppetUp(w3cGhostId))
	{
		if (w3cTestTime - w3cGhostUpTime > 60.0)
			return W3CTestGhostFail("the puppet is still up 60 s after sampling");
		return false;
	}
	theGame.GetEntitiesByTag('w3c_boat', boats);
	if (IsOnBoat())
		return W3CTestGhostFail("the player is still on board after the boat left");
	if (boats.Size() > 0)
		return W3CTestGhostFail(IntToString(boats.Size()) + " puppet boats left after the peer left");
	LogChannel('W3C', "W3C-TEST PASS ghost_boat");
	return true;
}

// relay_down, relay_unresolved: the plugin ends in a failed status and the player was told exactly once.
// A second notice within 5 s of the first would be a repeat.
@addField(CR4Player)
var w3cStatusSeenTime : float;

@addMethod(CR4Player)
function W3CTestFailedStatus(want : int) : bool
{
	var status : int;
	var notices : int;

	status = W3C_Status();
	notices = theGame.W3CNetNotices();
	if (w3cStatusSeenTime == 0.0 && status == want && notices > 0)
		w3cStatusSeenTime = w3cTestTime;
	if (w3cStatusSeenTime > 0.0 && w3cTestTime - w3cStatusSeenTime >= 5.0)
	{
		if (notices == 1 && status == want)
			LogChannel('W3C', "W3C-TEST PASS " + NameToString(theGame.W3CTestWorldScenario()));
		else
			W3CTestGhostFail("status " + IntToString(status) + ", " + IntToString(notices) + " notifications, want "
				+ IntToString(want) + " and 1");
		return true;
	}
	if (w3cTestTime > 30.0 && w3cStatusSeenTime == 0.0)
		return W3CTestGhostFail("status " + IntToString(status) + ", " + IntToString(notices) + " notifications");
	return false;
}

// version_mismatch: rejected for the version and told once (as W3CTestFailedStatus), then the harness replaces the relay
// with one at our version: the plugin's next JOIN (every 30 s of wall time) joins and the player is told, within 50 s
// (engine time).
@addMethod(CR4Player)
function W3CTestVersionRetry() : bool
{
	var status : int;
	var notices : int;

	status = W3C_Status();
	notices = theGame.W3CNetNotices();
	if (w3cRestartPhase == 0)
	{
		if (w3cStatusSeenTime == 0.0 && status == -1 && notices > 0)
			w3cStatusSeenTime = w3cTestTime;
		if (w3cStatusSeenTime > 0.0 && w3cTestTime - w3cStatusSeenTime >= 5.0)
		{
			if (notices != 1 || status != -1)
				return W3CTestGhostFail("status " + IntToString(status) + ", " + IntToString(notices)
					+ " notifications, want -1 and 1");
			LogChannel('W3C', "W3C-TEST-INFO waiting for relay update");
			w3cRestartPhase = 1;
			w3cRestartTime = w3cTestTime;
		}
		else if (w3cTestTime > 30.0 && w3cStatusSeenTime == 0.0)
			return W3CTestGhostFail("status " + IntToString(status) + ", " + IntToString(notices) + " notifications");
		return false;
	}
	if (status == 2 && notices == 2)
	{
		LogChannel('W3C', "W3C-TEST PASS version_mismatch");
		return true;
	}
	if (w3cTestTime - w3cRestartTime > 50.0)
		return W3CTestGhostFail("status " + IntToString(status) + ", " + IntToString(notices)
			+ " notifications 50 s after the relay update, want 2 and 2");
	return false;
}

// relay_restart: 0 = waiting for the join notice, 1 = asked for the restart. The re-join after the restart can take
// less than a frame (loopback), so the script only checks that the session is joined on every frame from 25 s to 40 s
// after the request (the plugin notices the loss after 5 s of wall time); the harness checks the plugin log for
// exactly one re-join.
@addField(CR4Player)
var w3cRestartPhase : int;

@addField(CR4Player)
var w3cRestartTime : float;

@addMethod(CR4Player)
function W3CTestRelayRestart() : bool
{
	var status : int;

	status = W3C_Status();
	if (w3cRestartPhase == 0)
	{
		if (status == 2 && theGame.W3CNetNotices() == 1)
		{
			LogChannel('W3C', "W3C-TEST-INFO waiting for relay restart");
			w3cRestartPhase = 1;
			w3cRestartTime = w3cTestTime;
		}
		else if (w3cTestTime > 30.0)
			return W3CTestGhostFail("not joined: status " + IntToString(status) + ", "
				+ IntToString(theGame.W3CNetNotices()) + " notifications");
		return false;
	}
	if (w3cTestTime - w3cRestartTime < 25.0)
		return false;
	if (status != 2)
		return W3CTestGhostFail("status " + IntToString(status) + " " + FloatToStringPrec(w3cTestTime - w3cRestartTime, 1)
			+ " s after the restart request");
	if (w3cTestTime - w3cRestartTime < 40.0)  // joined at 25 s and still at 40 s: PONGs keep the new membership
		return false;
	LogChannel('W3C', "W3C-TEST PASS relay_restart");
	return true;
}

@addMethod(CR4Player)
timer function W3CTestTick(dt : float, id : int) : void
{
	var scenario : name;
	var status : int;
	var playerId : int;

	if (w3cTestDone || !theGame.W3CTestWorldReady())
		return;

	if (!theGame.AreSavesLocked())  // the test session's no-save lock (T82): a scenario must never autosave
	{
		LogChannel('W3C', "W3C-TEST FAIL " + NameToString(theGame.W3CTestWorldScenario()) + ": saves are not locked");
		w3cTestDone = true;
		theGame.RequestExit();
		return;
	}
	w3cTestTime += dt;
	scenario = theGame.W3CTestWorldScenario();
	if (scenario == 'connect')
	{
		// joined within 10 s; alone in the session, the hint within W3CNetAloneTime + 10 s (T156)
		status = W3C_Status();
		playerId = W3C_PlayerId();
		if (status == 2 && playerId > 0 && theGame.w3cAloneShown)
			LogChannel('W3C', "W3C-TEST PASS connect");
		else if (w3cTestTime > 10.0 && (status != 2 || playerId == 0))
			LogChannel('W3C', "W3C-TEST FAIL connect: status " + IntToString(status) + " id " + IntToString(playerId));
		else if (w3cTestTime > W3CNetAloneTime() + 10.0)
			LogChannel('W3C', "W3C-TEST FAIL connect: no 'nobody else in this session' hint after "
				+ FloatToStringPrec(w3cTestTime, 0) + " s alone");
		else
			return;
	}
	else if (scenario == 'pw_input')
	{
		if (!W3CTestPwInput())
			return;
	}
	else if (scenario == 'send_state')
	{
		if (!W3CTestSendState())
			return;
	}
	else if (scenario == 'join_ingame')
	{
		if (!W3CTestJoinIngame())
			return;
	}
	else if (scenario == 'world_open' || scenario == 'world_browse')
	{
		if (!W3CTestOpenWorld(scenario))
			return;
	}
	else if (scenario == 'voice_hear')
	{
		if (!W3CTestVoiceHear())
			return;
	}
	else if (scenario == 'world_sync')
	{
		if (!W3CTestWorldSync())
			return;
	}
	else if (scenario == 'mob_client' || scenario == 'mob_fast' || scenario == 'mob_ghoul')
	{
		if (!W3CTestMobClient())
			return;
	}
	else if (scenario == 'mob_nonhost')
	{
		if (!W3CTestMobNonhost())
			return;
	}
	else if (scenario == 'dialog_host' || scenario == 'dialog_member')
	{
		if (!W3CTestDialog(scenario == 'dialog_host'))
			return;
	}
	else if (scenario == 'quest_host' || scenario == 'quest_member')
	{
		if (!W3CTestQuest(scenario == 'quest_host'))
			return;
	}
	else if (scenario == 'host_leave')
	{
		if (!W3CTestHostLeave())
			return;
	}
	else if (scenario == 'mob_host')
	{
		if (!W3CTestMobHost())
			return;
	}
	else if (scenario == 'mob_hit_client')
	{
		if (!W3CTestMobHitClient())
			return;
	}
	else if (scenario == 'mob_hit_host')
	{
		if (!W3CTestMobHitHost())
			return;
	}
	else if (scenario == 'nest_host' || scenario == 'nest_fanout' || scenario == 'nest_client')
	{
		if (!W3CTestNestShared())
			return;
	}
	else if (scenario == 'snapshot_rejoin' || scenario == 'snapshot_lead')
	{
		if (!W3CTestSnapshot(scenario == 'snapshot_lead'))
			return;
	}
	else if (scenario == 'lead_handover')
	{
		if (!W3CTestLeadHandover())
			return;
	}
	else if (scenario == 'mobhit_chase' || scenario == 'mobhit_chase_ghoul')
	{
		if (!W3CTestMobChase())
			return;
	}
	else if (scenario == 'mobhit_host')
	{
		if (!W3CTestMobHitHost2())
			return;
	}
	else if (scenario == 'mobhit_client' || scenario == 'mobhit_client_ghoul')
	{
		if (!W3CTestMobHitMe())
			return;
	}
	else if (scenario == 'mob_host_nest')
	{
		if (!W3CTestMobHostNest())
			return;
	}
	else if (scenario == 'player_death')
	{
		if (!W3CTestPlayerDeath())
			return;
	}
	else if (scenario == 'peer_health')
	{
		if (!W3CTestPeerHealth())
			return;
	}
	else if (scenario == 'puppet_attack')
	{
		if (!W3CTestPuppetAttack())
			return;
	}
	else if (scenario == 'mob_wall')
	{
		if (!W3CTestMobWall())
			return;
	}
	else if (scenario == 'duel_host')
	{
		if (!W3CTestDuelHost())
			return;
	}
	else if (scenario == 'duel_member')
	{
		if (!W3CTestDuelMember())
			return;
	}
	else if (scenario == 'duel_attack')
	{
		if (!W3CTestDuelAttack())
			return;
	}
	else if (scenario == 'duel_referee')
	{
		if (!W3CTestDuelReferee())
			return;
	}
	else if (scenario == 'duel_sign_host')
	{
		if (!W3CTestDuelSignHost(6, 3, "duel_sign_host"))
			return;
	}
	else if (scenario == 'duel_bomb_host')
	{
		if (!W3CTestDuelSignHost(6, 1, "duel_bomb_host"))
			return;
	}
	else if (scenario == 'duel_bolt_host')
	{
		if (!W3CTestDuelSignHost(8, 1, "duel_bolt_host"))
			return;
	}
	else if (scenario == 'duel_bolt_attack')
	{
		if (!W3CTestDuelBoltAttack())
			return;
	}
	else if (scenario == 'duel_sign_attack')
	{
		if (!W3CTestDuelSignAttack())
			return;
	}
	else if (scenario == 'duel_bomb_attack')
	{
		if (!W3CTestDuelBombAttack())
			return;
	}
	else if (scenario == 'gold_give')
	{
		if (!W3CTestGoldGive())
			return;
	}
	else if (scenario == 'gold_receive')
	{
		if (!W3CTestGoldReceive())
			return;
	}
	else if (scenario == 'item_give')
	{
		if (!W3CTestItemGive())
			return;
	}
	else if (scenario == 'item_receive')
	{
		if (!W3CTestItemReceive())
			return;
	}
	else if (scenario == 'xp_host')
	{
		if (!W3CTestXpHost())
			return;
	}
	else if (scenario == 'xp_member')
	{
		if (!W3CTestXpMember())
			return;
	}
	else if (scenario == 'horse_look')
	{
		if (!W3CTestHorseLook())
			return;
	}
	else if (scenario == 'horse_seat')
	{
		if (!W3CTestHorseSeat())
			return;
	}
	else if (scenario == 'nest_find')
	{
		if (!W3CTestNestFind())
			return;
	}
	else if (scenario == 'mob_save')
	{
		if (!W3CTestMobSave())
			return;
	}
	else if (scenario == 'ghost_boat_land')
	{
		if (!W3CTestBoatLand())
			return;
	}
	else if (scenario == 'ghost_toggle')
	{
		if (!W3CTestToggle())
			return;
	}
	else if (scenario == 'ghost_transitions')
	{
		if (!W3CTestTransitions())
			return;
	}
	else if (scenario == 'horse_rider' || scenario == 'horse_rider_bare')
	{
		if (!W3CTestHorseRider())
			return;
	}
	else if (scenario == 'ghost_leave')
	{
		if (!W3CTestGhostLeave())
			return;
	}
	else if (scenario == 'ghost' || scenario == 'ghost_run' || scenario == 'ghost_sprint' || scenario == 'ghost_horse'
		|| scenario == 'ghost_gallop' || scenario == 'ghost_swim' || scenario == 'ghost_boat' || scenario == 'ghost_bump'
		|| scenario == 'ghost_wall' || scenario == 'ghost_skew_slow' || scenario == 'ghost_skew_fast')
	{
		if (!W3CTestGhost())
			return;
	}
	else if (scenario == 'version_mismatch')
	{
		if (!W3CTestVersionRetry())
			return;
	}
	else if (scenario == 'relay_down')
	{
		if (!W3CTestFailedStatus(-3))
			return;
	}
	else if (scenario == 'relay_unresolved')
	{
		if (!W3CTestFailedStatus(-4))
			return;
	}
	else if (scenario == 'relay_restart')
	{
		if (!W3CTestRelayRestart())
			return;
	}
	else if (scenario == 'ghost_look')
	{
		if (!W3CTestGhostLook())
			return;
	}
	else if (scenario == 'puppet_sword')
	{
		if (!W3CTestPuppetSword())
			return;
	}
	else if (scenario == 'puppet_noai')
	{
		if (!W3CTestPuppetNoAI())
			return;
	}
	else if (scenario == 'area_change')
	{
		if (!W3CTestAreaChange())
			return;
	}
	else if (scenario == 'fast_travel')
	{
		if (!theGame.W3CTestFastTravel())
			return;
	}
	else if (scenario == 'map_pins' || scenario == 'map_arrows' || scenario == 'party_panel' || scenario == 'travel_peer' || scenario == 'travel_world')
	{
		if (!theGame.W3CTestFind(scenario))
			return;
	}
	else if (W3CIsPartyScenario(scenario))
	{
		if (!theGame.W3CTestParty(scenario))
			return;
	}
	else if (scenario == 'menu_nopause' || scenario == 'join_menu' || scenario == 'coop_menu' || scenario == 'panel_nopause')  // driven from CR4Game.OnTick, which also ends it
		return;
	w3cTestDone = true;
	theGame.RequestExit();
}

// join_ingame: the options page drives the session (T60). Joined from the control file, the page gets its code and the
// orbiter's puppet comes; Online off: the plugin leaves (status 0) and the puppet goes; Online on: it joins again as a
// fresh instance and the orbiter's puppet comes back (T80: the orbiter must echo the new instance); New session: a fresh
// code, joined, and the orbiter (still in the old session) is gone; one digit changed while online: that code is joined.
// Each step within 20 s (a puppet: 60 s).
@addField(CR4Player)
var w3cJoinPhase : int;

@addField(CR4Player)
var w3cJoinSince : float;

@addField(CR4Player)
var w3cJoinOld : string;

@addMethod(CR4Player)
function W3CTestJoinStep(phase : int, info : string) : void
{
	w3cJoinPhase = phase;
	w3cJoinSince = w3cTestTime;
	LogChannel('W3C', "W3C-TEST-INFO " + info);
}

@addMethod(CR4Player)
function W3CTestJoinIngame() : bool
{
	var w : CInGameConfigWrapper;
	var status : int;
	var limit : float;

	w = theGame.GetInGameConfigWrapper();
	status = W3C_Status();
	limit = 20.0;
	if (w3cJoinPhase == 1 || w3cJoinPhase == 4)
		limit = 60.0;
	if (w3cJoinPhase > 0 && w3cTestTime - w3cJoinSince > limit)
		return W3CTestGhostFail("phase " + IntToString(w3cJoinPhase) + " not done in " + FloatToStringPrec(limit, 0)
			+ " s: status " + IntToString(status) + ", puppet " + IntToString(W3CTestAnyPuppet()));
	if (w3cJoinPhase == 0)
	{
		if (w.GetGroupIdx("W3Coop") < 0)
			return W3CTestGhostFail("the options page is not installed");
		// the page gets the ini's code on its first tick, up to 1 s after the join, also over saved values (SESSION_PASSWORD)
		if (status == 2 && W3CMenuCode() != "" && W3CMenuCode() == W3CMenuPluginCode())
		{
			w3cJoinOld = W3CMenuCode();
			W3CTestJoinStep(1, "waiting for peer");
		}
		else if (w3cTestTime > 30.0)
			return W3CTestGhostFail("not joined with the ini's code on the page: status " + IntToString(status) + ", page '"
				+ W3CMenuCode() + "'");
	}
	else if (w3cJoinPhase == 1 && W3CTestAnyPuppet() != 0)
	{
		w.SetVarValue('W3Coop', 'Online', "0");
		W3CTestJoinStep(2, "join leaving");
	}
	else if (w3cJoinPhase == 2 && status == 0 && W3CTestAnyPuppet() == 0)
	{
		w.SetVarValue('W3Coop', 'Online', "1");
		W3CTestJoinStep(3, "join rejoining");
	}
	else if (w3cJoinPhase == 3 && status == 2)
		W3CTestJoinStep(4, "join waiting for the puppet");
	else if (w3cJoinPhase == 4 && W3CTestAnyPuppet() != 0)
		W3CTestJoinStep(5, "join puppet back");
	else if (w3cJoinPhase == 5 && w3cTestTime - w3cJoinSince >= 5.0)
	{
		// 5 s with the puppet back before the new session: the orbiter's check needs 20 STATEs of this instance echoing it
		w.SetVarValue('W3Coop', 'Online', "2");
		W3CTestJoinStep(6, "join new session");
	}
	else if (w3cJoinPhase == 6 && status == 2 && W3CTestAnyPuppet() == 0 && W3CMenuCode() != "" && W3CMenuCode() != w3cJoinOld
		&& W3CMenuCode() == W3CMenuPluginCode() && w.GetVarValue('W3Coop', 'Online') == "1")
	{
		w3cJoinOld = W3CMenuCode();  // now the new session's: a digit edit while online moves to another code
		w.SetVarValue('W3Coop', 'C15', IntToString((StringToInt(w.GetVarValue('W3Coop', 'C15'), 0) + 1) % 16));
		W3CTestJoinStep(7, "join digit changed");
	}
	else if (w3cJoinPhase == 7 && status == 2 && W3CMenuCode() != w3cJoinOld && W3CMenuCode() == W3CMenuPluginCode())
	{
		LogChannel('W3C', "W3C-TEST PASS join_ingame");
		return true;
	}
	return false;
}

// world_open and world_browse (M9, docs/tickets/m9-open-worlds.md; the harness reacts to the INFO lines, tools/test/ingame.sh).
// world_open: we are player 1 of a session alone, closed: INFO "world list closed" (the harness lists: nothing, and the
// relay has seen no OPEN); 12 s later OpenWorld on; once the menu opened it, INFO "world open on" (the harness starts a
// --join-open peer); its puppet comes; OpenWorld off; once the menu closed it, INFO "world closed" (the harness lists 5 s
// later: nothing); PASS 20 s after.
// world_browse: we are alone in our own session; the harness starts a peer that hosts an open world in another one (INFO
// "waiting for peer"); Refresh list until the list has the world, then Join world 1: the plugin's code is another, we are
// in the peer's session and its puppet comes. OpenWorld was preset on in the user settings: it must be off by now.
@addField(CR4Player)
var w3cOwPhase : int;

@addField(CR4Player)
var w3cOwSince : float;

@addField(CR4Player)
var w3cOwTries : int;

@addField(CR4Player)
var w3cOwOld : string;

@addMethod(CR4Player)
function W3CTestOwStep(phase : int, info : string) : void
{
	w3cOwPhase = phase;
	w3cOwSince = w3cTestTime;
	if (info != "")
		LogChannel('W3C', "W3C-TEST-INFO " + info);
}

@addMethod(CR4Player)
function W3CTestOpenWorld(scenario : name) : bool
{
	var w : CInGameConfigWrapper;
	var status : int;
	var waited, limit : float;

	w = theGame.GetInGameConfigWrapper();
	status = W3C_Status();
	waited = w3cTestTime - w3cOwSince;
	limit = 20.0;
	if (w3cOwPhase == 0)
		limit = 40.0;
	else if ((scenario == 'world_open' && w3cOwPhase == 3) || (scenario == 'world_browse' && w3cOwPhase == 4))
		limit = 60.0;  // a puppet
	else if (scenario == 'world_open' && w3cOwPhase == 6)
		limit = 30.0;  // the 20 s wait
	if (waited > limit)
		return W3CTestGhostFail("phase " + IntToString(w3cOwPhase) + " not done in " + FloatToStringPrec(limit, 0) + " s: status "
			+ IntToString(status) + ", worlds " + IntToString(W3C_Worlds()) + ", open " + w.GetVarValue('W3Coop', 'OpenWorld')
			+ ", puppet " + IntToString(W3CTestAnyPuppet()));
	if (w3cOwPhase == 0)
	{
		if (w.GetGroupIdx("W3Coop") < 0)
			return W3CTestGhostFail("the options page is not installed");
		if (status == 2 && W3C_PlayerId() == 1 && W3CMenuCode() != "")  // the page has the code once the menu timer ticked (the toggle is reset by then)
		{
			// unset reads "" and the reset writes "false" only over "true": "false" here means the preset on was read and reset
			LogChannel('W3C', "W3C-TEST-INFO world OpenWorld at start " + w.GetVarValue('W3Coop', 'OpenWorld'));
			if (w.GetVarValue('W3Coop', 'OpenWorld') == "true" || w3cMenuOpen)
				return W3CTestGhostFail("OpenWorld is still on after the first menu tick");
			w3cOwOld = W3CMenuPluginCode();
			if (scenario == 'world_open')
				W3CTestOwStep(1, "world list closed");
			else
				W3CTestOwStep(1, "waiting for peer");
		}
		else if (w3cTestTime > 30.0)
			return W3CTestGhostFail("not alone in a session: status " + IntToString(status) + ", page '" + W3CMenuCode() + "'");
	}
	else if (scenario == 'world_open')
	{
		if (w3cOwPhase == 1 && waited >= 12.0)  // the harness lists meanwhile
		{
			w.SetVarValue('W3Coop', 'OpenWorld', "true");
			W3CTestOwStep(2, "world open requested");
		}
		else if (w3cOwPhase == 2 && w3cMenuOpen)
			W3CTestOwStep(3, "world open on");
		else if (w3cOwPhase == 3 && W3CTestAnyPuppet() != 0)
			W3CTestOwStep(4, "world peer joined");
		else if (w3cOwPhase == 4 && waited >= 3.0)
		{
			w.SetVarValue('W3Coop', 'OpenWorld', "false");
			W3CTestOwStep(5, "world close requested");
		}
		else if (w3cOwPhase == 5 && !w3cMenuOpen)
			W3CTestOwStep(6, "world closed");
		else if (w3cOwPhase == 6 && waited >= 20.0)
		{
			LogChannel('W3C', "W3C-TEST PASS world_open");
			return true;
		}
	}
	else
	{
		if (w3cOwPhase == 1 && waited >= 6.0)  // the peer joins, then opens each second
		{
			w.SetVarValue('W3Coop', 'Worlds', "1");
			w3cOwTries += 1;
			W3CTestOwStep(2, "");
		}
		else if (w3cOwPhase == 2 && !w3cMenuBrowsing && w.GetVarValue('W3Coop', 'Worlds') == "0")
		{
			if (W3C_Worlds() >= 1)
				W3CTestOwStep(3, "world browsed");
			else if (w3cOwTries >= 5)
				return W3CTestGhostFail("Browse found no world after " + IntToString(w3cOwTries) + " tries");
			else
				W3CTestOwStep(1, "");
		}
		else if (w3cOwPhase == 3)
		{
			w.SetVarValue('W3Coop', 'Worlds', "2");  // Join world 1
			W3CTestOwStep(4, "world join requested");
		}
		else if (w3cOwPhase == 4 && status == 2 && W3CMenuPluginCode() != w3cOwOld && W3CMenuCode() == W3CMenuPluginCode()
			&& w.GetVarValue('W3Coop', 'Worlds') == "0" && W3CTestAnyPuppet() != 0)
		{
			LogChannel('W3C', "W3C-TEST PASS world_browse");
			return true;
		}
	}
	return false;
}

// world_sync: the fakeclient joined before us (player 1) and advertises a time of day and a storm. Once its state is
// here, one sample a second: within 10 samples our time of day is within the slack of its and our weather is its, with
// the clock set once, while the fixture's loading screen or the black screen after it hid the world (83g); then 10 more samples in step, with no set while the previous sample was 50 game seconds inside the
// slack (the fakeclient's clock runs on wall time, ours on engine time, slower below 15 fps: they drift apart, and past
// the slack a set is right).
@addField(CR4Player)
var w3cWorldSyncAt : int;

@addField(CR4Player)
var w3cWorldPrevDiff : int;

@addField(CR4Player)
var w3cWorldPrevSets : int;

@addMethod(CR4Player)
function W3CTestWorldSync() : bool
{
	var a : int;
	var diff : int;
	var weather : name;
	var synced : bool;

	if (w3cTestTime < w3cGhostNext)
		return false;
	a = W3CWorldAuthority();
	if (a == 0)
	{
		if (w3cTestTime > 60.0)
			return W3CTestGhostFail("no authority: player " + IntToString(W3C_PlayerId()) + ", status " + IntToString(W3C_Status()));
		return false;
	}
	w3cGhostNext = w3cTestTime + 1.0;
	w3cGhostSamples += 1;
	diff = W3CWorldTimeDiff((int)W3C_Peer(a, 7));
	weather = W3CWeatherName((int)W3C_Peer(a, 8));
	synced = diff <= W3CWorldTimeSlack() && diff >= -W3CWorldTimeSlack() && weather != '' && weather == GetWeatherConditionName();
	LogChannel('W3C', "W3C-TEST-INFO world player " + IntToString(W3C_PlayerId()) + " authority " + IntToString(a) + " diff "
		+ IntToString(diff) + " weather " + NameToString(GetWeatherConditionName()) + " want " + NameToString(weather) + " sets "
		+ IntToString(w3cWorldSets));
	if (w3cWorldSyncAt == 0)
	{
		if (w3cWorldSets > 1)
			return W3CTestGhostFail("the clock was set " + IntToString(w3cWorldSets) + " times before it was in step");
		if (synced && w3cWorldSets == 1)
		{
			if (w3cWorldLoadSets != 1)  // 83g: while hidden, not seen as a jump after the load
				return W3CTestGhostFail("the clock was set while the world showed, not under the load's black screen");
			w3cWorldSyncAt = w3cGhostSamples;
		}
		else if (w3cGhostSamples >= 10)
			return W3CTestGhostFail("not in step after 10 s");
		w3cWorldPrevDiff = diff;
		w3cWorldPrevSets = w3cWorldSets;
		return false;
	}
	if (w3cWorldSets != w3cWorldPrevSets && w3cWorldPrevDiff <= W3CWorldTimeSlack() - 50
		&& w3cWorldPrevDiff >= 50 - W3CWorldTimeSlack())
		return W3CTestGhostFail("the clock was set again " + IntToString(w3cWorldPrevDiff) + " s off");
	w3cWorldPrevDiff = diff;
	w3cWorldPrevSets = w3cWorldSets;
	// a sample can come between the drift past the slack and the tick that sets the clock again
	if (weather == '' || weather != GetWeatherConditionName() || diff > W3CWorldTimeSlack() + 50 || diff < -W3CWorldTimeSlack() - 50)
		return W3CTestGhostFail("out of step again in sample " + IntToString(w3cGhostSamples));
	if (w3cGhostSamples - w3cWorldSyncAt < 10)
		return false;
	LogChannel('W3C', "W3C-TEST PASS world_sync");
	return true;
}

// fast_travel: the world change replaces the player object, so the phases live on the game object and time is engine
// time. 0 = start, 1 = waiting for the orbiter's puppet, 2 = puppet up, 3 = moved 30 m (local travel), 4 = world change
// requested, 5 = in the new world, waiting for the orbiter (it follows our area) to show up again.
@addField(CR4Game)
var w3cTravelPhase : int;

@addField(CR4Game)
var w3cTravelSince : float;

@addField(CR4Game)
var w3cTravelPlayerId : int;

@addField(CR4Game)
var w3cTravelFrom : Vector;

@addMethod(CR4Game)
function W3CTestTravelPhase(phase : int, info : string) : void
{
	w3cTravelPhase = phase;
	w3cTravelSince = GetEngineTimeAsSeconds();
	LogChannel('W3C', "W3C-TEST-INFO " + info);
}

@addMethod(CR4Game)
function W3CTestFastTravel() : bool
{
	var id : int;
	var area : int;
	var pos : Vector;
	var z : float;
	var waited : float;

	id = thePlayer.W3CTestAnyPuppet();
	area = W3CAreaCode(GetCommonMapManager().GetCurrentArea());
	waited = GetEngineTimeAsSeconds() - w3cTravelSince;
	if (w3cTravelPhase == 0)
		W3CTestTravelPhase(1, "waiting for peer");
	else if (w3cTravelPhase == 1 && id != 0)
		W3CTestTravelPhase(2, "puppet up " + IntToString(id) + " area " + IntToString(area));
	else if (w3cTravelPhase == 1 && waited > 120.0)
		return thePlayer.W3CTestGhostFail("no puppet within 120 s");
	else if (w3cTravelPhase == 2 && waited >= 3.0)
	{
		pos = thePlayer.GetWorldPosition() + Vector(30.0, 0.0, 0.0);
		if (GetWorld().NavigationComputeZ(pos, pos.Z - 30.0, pos.Z + 30.0, z))
			pos.Z = z;
		w3cTravelFrom = thePlayer.GetWorldPosition();
		thePlayer.TeleportWithRotation(pos, thePlayer.GetWorldRotation());
		W3CTestTravelPhase(3, "local travel");
	}
	else if (w3cTravelPhase == 3 && id == 0)
		return thePlayer.W3CTestGhostFail("puppet gone " + FloatToStringPrec(waited, 1) + " s after the local travel");
	else if (w3cTravelPhase == 3 && waited >= 5.0)
	{
		if (W3C_Status() != 2 || VecDistance2D(thePlayer.GetWorldPosition(), w3cTravelFrom) < 20.0)
			return thePlayer.W3CTestGhostFail("after the local travel: puppet " + IntToString(id) + ", status " + IntToString(W3C_Status())
				+ ", moved " + FloatToStringPrec(VecDistance2D(thePlayer.GetWorldPosition(), w3cTravelFrom), 1) + " m");
		w3cTravelPlayerId = W3C_PlayerId();
		ScheduleWorldChangeToMapPin("levels\novigrad\novigrad.w2w", '');  // as exec gotoNovigrad, without its autosave
		W3CTestTravelPhase(4, "world change from area " + IntToString(area));
	}
	else if (w3cTravelPhase == 4 && area == 4)  // Velen and Novigrad
		W3CTestTravelPhase(5, "new world area " + IntToString(area) + " after " + FloatToStringPrec(waited, 1) + " s, puppet "
			+ IntToString(id) + ", status " + IntToString(W3C_Status()));
	else if (w3cTravelPhase == 4 && waited > 300.0)
		return thePlayer.W3CTestGhostFail("still in area " + IntToString(area) + " 300 s after the world change");
	else if (w3cTravelPhase == 5 && id != 0)
	{
		if (W3C_Status() != 2 || W3C_PlayerId() != w3cTravelPlayerId)
			return thePlayer.W3CTestGhostFail("status " + IntToString(W3C_Status()) + ", player id " + IntToString(W3C_PlayerId())
				+ " (was " + IntToString(w3cTravelPlayerId) + ")");
		LogChannel('W3C', "W3C-TEST PASS fast_travel: puppet " + IntToString(id) + " in area " + IntToString(area) + " after "
			+ FloatToStringPrec(waited, 1) + " s");
		return true;
	}
	else if (w3cTravelPhase == 5 && waited > 60.0)
		return thePlayer.W3CTestGhostFail("no puppet within 60 s in the new world");
	return false;
}

// area_change: the orbiter reports another area from 20 s to 40 s of its orbit. Phases (w3cGhostPhase): 0 = start,
// 1 = waiting for its puppet, 2 = puppet up, 3 = puppet gone while the peer is away, then up again when it is back.
// The harness checks the "W3C peer left" and "W3C peer arrived" lines.
@addMethod(CR4Player)
function W3CTestAreaChange() : bool
{
	var id : int;

	id = W3CTestAnyPuppet();
	if (w3cGhostPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cGhostPhase = 1;
	}
	else if (w3cGhostPhase == 1 && id != 0)
	{
		w3cGhostPhase = 2;
		w3cGhostUpTime = w3cTestTime;
		LogChannel('W3C', "W3C-TEST-INFO puppet up " + IntToString(id));
	}
	else if (w3cGhostPhase == 2 && id == 0)
	{
		w3cGhostPhase = 3;
		LogChannel('W3C', "W3C-TEST-INFO puppet gone after " + FloatToStringPrec(w3cTestTime - w3cGhostUpTime, 1) + " s");
	}
	else if (w3cGhostPhase == 3 && id != 0)
	{
		LogChannel('W3C', "W3C-TEST PASS area_change");
		return true;
	}
	if (w3cTestTime > 180.0)
		return W3CTestGhostFail("phase " + IntToString(w3cGhostPhase) + " after 180 s");
	return false;
}

// The puppet wears an item: one of that name in its inventory is mounted.
function W3CTestWears(npc : CNewNPC, item : name) : bool
{
	var inv : CInventoryComponent;
	var ids : array<SItemUniqueId>;
	var i : int;

	inv = npc.GetInventory();
	ids = inv.GetItemsByName(item);
	for (i = 0; i < ids.Size(); i += 1)
	{
		if (inv.IsItemMounted(ids[i]))
			return true;
	}
	return false;
}

// ghost_look: the orbiter advertises no armour, both swords and scabbards, then (at 40 s of its orbit) the starting
// armour. Phases (w3cGhostPhase): 0 = start, 1 = waiting for the puppet, 2 = waiting for the look, 3 = waiting for the
// armour on the same puppet.
@addField(CR4Player)
var w3cLookPuppet : CNewNPC;

@addMethod(CR4Player)
function W3CTestGhostLook() : bool
{
	var id : int;
	var npc : CNewNPC;

	id = W3CTestAnyPuppet();
	if (id != 0)
		npc = w3cPuppets[id];
	if (w3cGhostPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cGhostPhase = 1;
	}
	else if (w3cGhostPhase == 1 && npc)
	{
		w3cLookPuppet = npc;
		w3cGhostUpTime = w3cTestTime;
		w3cGhostPhase = 2;
		LogChannel('W3C', "W3C-TEST-INFO puppet up " + IntToString(id));
	}
	else if (w3cGhostPhase >= 2 && npc != w3cLookPuppet)
		return W3CTestGhostFail("the puppet was replaced or is gone");
	else if (w3cGhostPhase == 2 && W3CTestWears(npc, 'Long Steel Sword') && W3CTestWears(npc, 'scabbard_silver_1_01')
		&& !W3CTestWears(npc, 'Starting Armor'))
	{
		w3cGhostPhase = 3;
		LogChannel('W3C', "W3C-TEST-INFO look applied after " + FloatToStringPrec(w3cTestTime - w3cGhostUpTime, 1) + " s");
	}
	else if (w3cGhostPhase == 3 && W3CTestWears(npc, 'Starting Armor'))
	{
		LogChannel('W3C', "W3C-TEST PASS ghost_look");
		return true;
	}
	if (w3cTestTime > 240.0)
		return W3CTestGhostFail("phase " + IntToString(w3cGhostPhase) + " after 240 s");
	return false;
}

// mob_client (T93): the orbiter, player 1 and the world authority, sends the White Orchard wolf pack (encounter
// 2091581588, docs/re/witcherscript-api.md section 1.9) as 6 wolves around itself; record 0 dies at 100 s of its clock,
// the pack stops at 130 s. At the pack's spot: our pack goes (encounter switched off), 6 puppets follow the sent positions,
// the dead one is a corpse with no more items than before it died (its loot goes to remains of its own, T151: also when
// it comes back dead as for a member who arrives late, and then once only) and no XP for us (T111), and within 6 s of the last MOBS the puppets go and the
// encounter is on again. Whether our pack comes back is logged (W3C-TEST-INFO), not judged (UNKNOWN).
// mob_nonhost (T94): the orbiter is player 2, not the authority: its pack changes nothing here.
@addField(CR4Player)
var w3cMobTestPhase : int;

@addField(CR4Player)
var w3cMobTestNext : float;

@addField(CR4Player)
var w3cMobTestErr : float;

@addField(CR4Player)
var w3cMobTestSamples : int;

@addField(CR4Player)
var w3cMobTestEnc : CEncounter;

@addField(CR4Player)
var w3cMobTestItems : int;

@addField(CR4Player)
var w3cMobTestDead : float;

@addField(CR4Player)
var w3cMobTestStates : int;  // mob_client, the puppet of id 2 (T118): 1 knockdown, 2 burning, 4 all gone at the clear,
	// 8 health lost, 16 still burning 6 s on (renewed past the default ~3 s), 32 the clear seen, 64 bleeding, 128 poison

@addField(CR4Player)
var w3cMobTestStateAt : float;  // mob_client: when the burning was first seen

@addField(CR4Player)
var w3cMobTestStateHp : float;  // mob_client: that puppet's health before its state

// Mean error of the puppets to the authority's monsters over 5 samples, m. Measured next to the player: 2.49-2.73 at a
// trot (6 runs, +0.8 m margin), 2.21-3.13 at a run (2 runs; catching up by teleport: a puppet wolf sprints at only
// 2.7-4 m/s, docs/re section 1.9); the player puppet at a run trails 2.9-3.8 (T29).
function W3CTestMobLimit() : float
{
	return 3.5;
}

function W3CTestMobKindCode() : int
{
	if (theGame.W3CTestWorldScenario() == 'mob_ghoul')
		return 2;
	return 1;
}

function W3CTestMobEnc() : int
{
	return 2091581588;
}

// Live NPCs of our own (not puppets) whose parent encounter has the hash, within 150 m.
@addMethod(CR4Player)
function W3CTestMobLocal(hash : int) : int
{
	var ents : array<CGameplayEntity>;
	var npc : CNewNPC;
	var j : int;
	var n : int;

	FindGameplayEntitiesInRange(ents, this, 150.0, 1000, '', FLAG_ExcludePlayer);
	for (j = 0; j < ents.Size(); j += 1)
	{
		npc = (CNewNPC)ents[j];
		if (npc && !npc.HasTag(W3CMobTag()) && npc.IsAlive() && npc.GetParentEncounter()
			&& npc.GetParentEncounter().GetGuidHash() == hash)
			n += 1;
	}
	return n;
}

@addMethod(CR4Player)
function W3CTestMobLive() : int
{
	var k : int;
	var n : int;

	for (k = 0; k < w3cMobs.Size(); k += 1)
		if (w3cMobs[k] && w3cMobs[k].IsAlive())
			n += 1;
	return n;
}

@addMethod(CR4Player)
function W3CTestMobUp() : int
{
	var k : int;
	var n : int;

	for (k = 0; k < w3cMobs.Size(); k += 1)
		if (w3cMobs[k])
			n += 1;
	return n;
}

// Mean 2D distance of the live puppets to where the authority's monsters are now (last position moved on by velocity).
@addMethod(CR4Player)
function W3CTestMobError() : float
{
	var k : int;
	var n : int;
	var sum : float;
	var now : float;

	now = theGame.GetEngineTimeAsSeconds();
	for (k = 0; k < w3cMobs.Size(); k += 1)
	{
		if (!w3cMobs[k] || !w3cMobs[k].IsAlive())
			continue;
		sum += VecDistance2D(w3cMobs[k].GetWorldPosition(), w3cMobTarget[k] + w3cMobVel[k] * ClampF(now - w3cMobTime[k], 0.0, 1.0));
		n += 1;
	}
	if (n == 0)
		return 1000.0;
	return sum / (float)n;
}

// "puppet/sent" mean ground speeds of the live puppets, m/s.
@addMethod(CR4Player)
function W3CTestMobSpeeds() : string
{
	var k : int;
	var n : int;
	var got : float;
	var want : float;
	var rel : float;
	var toward : float;
	var off : float;
	var offAbs : float;
	var m : int;
	var v : Vector;
	var d : Vector;

	for (k = 0; k < w3cMobs.Size(); k += 1)
	{
		if (!w3cMobs[k] || !w3cMobs[k].IsAlive())
			continue;
		got += VecLength2D(w3cMobs[k].GetMovingAgentComponent().GetVelocity());
		want += VecLength2D(w3cMobVel[k]);
		rel += w3cMobRel[k];
		v = w3cMobs[k].GetMovingAgentComponent().GetVelocity();
		d = w3cMobTarget[k] - w3cMobs[k].GetWorldPosition();
		if (VecLength2D(v) > 0.1 && VecLength2D(d) > 0.1)  // 1: runs straight at the target, -1: away from it
			toward += (v.X * d.X + v.Y * d.Y) / (VecLength2D(v) * VecLength2D(d));
		if (VecLength2D(v) > 0.5)  // the actual heading minus the one set, and the facing minus the one set
		{
			off += AngleDistance(VecHeading(v), w3cMobDir[k]);
			offAbs += AbsF(AngleDistance(w3cMobs[k].GetHeading(), w3cMobDir[k]));
			m += 1;
		}
		n += 1;
	}
	if (n == 0)
		return "-";
	return FloatToStringPrec(got / (float)n, 2) + "/" + FloatToStringPrec(want / (float)n, 2) + " rel "
		+ FloatToStringPrec(rel / (float)n, 2) + " toward " + FloatToStringPrec(toward / (float)n, 2) + " off "
		+ FloatToStringPrec(off / MaxF(1.0, (float)m), 0) + " facing " + FloatToStringPrec(offAbs / MaxF(1.0, (float)m), 0);
}

@addMethod(CR4Player)
function W3CTestMobState() : string
{
	return "claimed " + IntToString(w3cMobEnc[0]) + ", switched off " + W3CTestBool(w3cMobOff.Size() > 0 && w3cMobOff[0]) + ", puppets "
		+ IntToString(W3CTestMobUp()) + ", local wolves of the pack " + IntToString(W3CTestMobLocal(W3CTestMobEnc()));
}

@addMethod(CR4Player)
function W3CTestMobClient() : bool
{
	var k : int;
	var mean : float;
	var spot : Vector;

	spot = Vector(-110.9, 16.7, 5.4, 1.0);  // the pack's spot (section 1.9)
	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);  // the local pack may attack before it goes
		Teleport(spot);
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // claimed, switched off, 6 puppets, none of our wolves left
	{
		if (w3cTestTime > 90.0)
			return W3CTestGhostFail("no takeover in 90 s: " + W3CTestMobState());
		if (w3cTestTime < 20.0)  // our pack spawns after the arrival (section 1.9): none of it may be left later
			return false;
		if (w3cMobOff.Size() == 0 || !w3cMobOff[0] || W3CTestMobUp() != 6 || W3CTestMobLocal(W3CTestMobEnc()) != 0)
			return false;
		w3cMobTestEnc = w3cMobOff[0];
		for (k = 0; k < w3cMobs.Size(); k += 1)  // the record's template: 2 (ghoul) in mob_ghoul, else 1 (wolf)
			if (w3cMobs[k] && W3CMobCode(w3cMobs[k]) != W3CTestMobKindCode())
				return W3CTestGhostFail("puppet " + IntToString(k) + " is " + w3cMobs[k].GetReadableName());
		LogChannel('W3C', "W3C-TEST-INFO mob takeover at " + FloatToStringPrec(w3cTestTime, 1) + " s");
		w3cMobTestPhase = 2;
		w3cMobTestNext = w3cTestTime + 2.0;
		return false;
	}
	if (w3cMobTestPhase == 2)  // 5 samples 2 s apart; record the items of the one that dies
	{
		if (w3cTestTime < w3cMobTestNext)
			return false;
		w3cMobTestNext += 2.0;
		if (W3CTestMobLive() != 6)
			return W3CTestGhostFail(IntToString(W3CTestMobLive()) + " live puppets while sampling: " + W3CTestMobState());
		mean = W3CTestMobError();
		LogChannel('W3C', "W3C-TEST-INFO mob error " + FloatToStringPrec(mean, 2) + " speed " + W3CTestMobSpeeds()
			+ " teleports " + IntToString(w3cMobTeleports));
		w3cMobTestErr += mean;
		w3cMobTestSamples += 1;
		if (w3cMobTestSamples < 5)
			return false;
		if (w3cMobTestErr / 5.0 > W3CTestMobLimit())
			return W3CTestGhostFail("the puppets were " + FloatToStringPrec(w3cMobTestErr / 5.0, 2)
				+ " m from the sent positions on average");
		if (theGame.W3CTestWorldScenario() == 'mob_fast')  // the takeover and the error at a run only
		{
			LogChannel('W3C', "W3C-TEST PASS mob_fast");
			return true;
		}
		if (!w3cMobs[0] || !w3cMobs[0].IsAlive())
			return W3CTestGhostFail("harness: record 0 is not alive before its death time");
		w3cMobTestItems = w3cMobs[0].GetInventory().GetItemCount();
		w3cMobTestXp = GetWitcherPlayer().GetPointsTotal(EExperiencePoint);
		w3cMobTestPhase = 3;
		return false;
	}
	if (w3cMobTestPhase >= 3)
		W3CTestMobStateSample();
	if (w3cMobTestPhase == 3)  // record 0 dies (100 s of the orbiter's clock): a corpse, its loot in remains of its own
	{
		if (w3cTestTime > 200.0)
			return W3CTestGhostFail("record 0 never died: " + W3CTestMobState());
		if (!w3cMobs[0] || w3cMobs[0].IsAlive())
			return false;
		if (w3cMobTestDead == 0.0)
			w3cMobTestDead = w3cTestTime;
		if (w3cTestTime < w3cMobTestDead + 2.0)  // the death task adds the loot (btTaskDeath.ws:572)
			return false;
		k = w3cMobs[0].GetInventory().GetItemCount();
		LogChannel('W3C', "W3C-TEST-INFO mob corpse items " + IntToString(k) + " (alive " + IntToString(w3cMobTestItems) + ")");
		if (k > w3cMobTestItems)
			return W3CTestGhostFail("the corpse kept loot on itself (it goes to its remains): " + IntToString(k)
				+ " items, " + IntToString(w3cMobTestItems) + " alive");
		if (GetWitcherPlayer().GetPointsTotal(EExperiencePoint) != w3cMobTestXp)  // not ours: we never hit it (T111)
			return W3CTestGhostFail("XP for a puppet we never hit: " + IntToString(w3cMobTestXp) + " -> "
				+ IntToString(GetWitcherPlayer().GetPointsTotal(EExperiencePoint)));
		k = W3CTestMobLoot(w3cMobs[0]);
		if (k <= 0)
			return W3CTestGhostFail("no loot from record 0's death (" + IntToString(w3cMobTestRemains) + " remains near)");
		LogChannel('W3C', "W3C-TEST-INFO mob loot " + IntToString(k) + " items");
		// as for a member who was not there: the record has not dropped loot here, its corpse comes back dead (one
		// update spawns and kills it) and must drop it; then once more, which must drop none
		w3cMobLooted.Remove(w3cMobAuth * 65536 + w3cMobId[0]);
		w3cMobs[0].Destroy();  // as the engine removes a corpse
		w3cMobs[0] = NULL;
		w3cMobTestNext = 0.0;
		w3cMobTestPhase = 6;
		return false;
	}
	if (w3cMobTestPhase == 6 || w3cMobTestPhase == 7)  // the corpse back and dead again
	{
		if (w3cTestTime > w3cMobTestDead + 40.0)
			return W3CTestGhostFail("record 0 never came back dead: " + W3CTestMobState());
		if (!w3cMobs[0] || w3cMobs[0].IsAlive())
			return false;
		if (w3cMobTestNext == 0.0)
			w3cMobTestNext = w3cTestTime + 3.0;  // the death task drops the loot within 2 s (phase 3)
		if (w3cTestTime < w3cMobTestNext)
			return false;
		k = W3CTestMobLoot(w3cMobs[0]);
		if (w3cMobTestPhase == 6)
		{
			if (k <= 0)
				return W3CTestGhostFail("no loot from a corpse that came back dead, never looted here");
			LogChannel('W3C', "W3C-TEST-INFO mob loot from a corpse spawned dead: " + IntToString(k) + " items");
			w3cMobTestRemainsAt = w3cMobTestRemains;  // phase 7: no more remains than now
			w3cMobs[0].Destroy();
			w3cMobs[0] = NULL;
			w3cMobTestNext = 0.0;
			w3cMobTestPhase = 7;
			return false;
		}
		if (k >= 0 || w3cMobTestRemains > w3cMobTestRemainsAt)
			return W3CTestGhostFail("a corpse dropped loot twice: " + IntToString(w3cMobTestRemains) + " remains (want "
				+ IntToString(w3cMobTestRemainsAt) + "), " + IntToString(k) + " items in its own");
		LogChannel('W3C', "W3C-TEST-INFO mob loot once: the corpse came back and died again without loot");
		w3cMobTestPhase = 4;
		return false;
	}
	if (w3cMobTestPhase == 4)  // the pack stops (130 s): released within 6 s of its last MOBS
	{
		if (w3cTestTime > 250.0)
			return W3CTestGhostFail("never released: " + W3CTestMobState());
		if (w3cMobEnc[0] != 0)
			return false;
		mean = theGame.GetEngineTimeAsSeconds() - w3cMobHeard[0];
		if (mean > W3CMobReleaseTime() + 1.0)
			return W3CTestGhostFail("released " + FloatToStringPrec(mean, 1) + " s after the last MOBS");
		if (W3CTestMobUp() != 0)
			return W3CTestGhostFail(IntToString(W3CTestMobUp()) + " puppets left after the release");
		if (!w3cMobTestEnc.IsEnabled())
			return W3CTestGhostFail("the encounter is still off after the release");
		w3cMobTestPhase = 5;
		w3cMobTestNext = w3cTestTime + 30.0;
		return false;
	}
	if (w3cTestTime < w3cMobTestNext)
		return false;
	LogChannel('W3C', "W3C-TEST-INFO mob local wolves 30 s after the release " + IntToString(W3CTestMobLocal(W3CTestMobEnc())));
	if (w3cMobTestStates != 247)
		return W3CTestGhostFail("the state of id 2 on its puppet: seen " + IntToString(w3cMobTestStates)
			+ " (want 247: 1 knockdown, 2 burning, 4 all gone at the clear, 16 burning renewed, 32 clear seen, 64 bleeding,"
			+ " 128 poison; 8 health lost)");
	LogChannel('W3C', "W3C-TEST PASS " + NameToString(theGame.W3CTestWorldScenario()));
	return true;
}

// The items in the remains of this puppet's death (-1: none of its own); w3cMobTestRemains: all remains near.
@addMethod(CR4Player)
function W3CTestMobLoot(npc : CNewNPC) : int
{
	var ents : array<CGameplayEntity>;
	var remains : W3ActorRemains;
	var n : int;
	var i : int;

	FindGameplayEntitiesInRange(ents, this, 80.0, 20, '', 0, NULL, 'W3ActorRemains');
	w3cMobTestRemains = ents.Size();
	n = -1;
	for (i = 0; i < ents.Size(); i += 1)
	{
		remains = (W3ActorRemains)ents[i];
		if (remains && remains.GetOwner() == (CActor)npc)
			n = remains.GetInventory().GetItemCount();
	}
	return n;
}

@addField(CR4Player)
var w3cMobTestRemains : int;

@addField(CR4Player)
var w3cMobTestRemainsAt : int;

// T118: the orbiter gives id 2 a knockdown and burning from 102 to 115 s: its puppet must show both, lose both, and keep
// its health (the wrap swallows the burning's damage on a puppet).
@addMethod(CR4Player)
function W3CTestMobStateSample() : void
{
	var k : int;
	var npc : CNewNPC;

	var bits : int;

	for (k = 0; k < W3CMobMax(); k += 1)
		if (w3cMobId[k] == 2)
		{
			npc = w3cMobs[k];
			bits = w3cMobState[k];
		}
	if (!npc)
		return;
	if (w3cMobTestStates == 0)
		w3cMobTestStateHp = npc.GetHealth();
	if (npc.HasBuff(EET_Knockdown))
		w3cMobTestStates = w3cMobTestStates | 1;
	if (npc.HasBuff(EET_Bleeding))
		w3cMobTestStates = w3cMobTestStates | 64;
	if (npc.HasBuff(EET_Poison))
		w3cMobTestStates = w3cMobTestStates | 128;
	if (npc.HasBuff(EET_Burning) && (w3cMobTestStates & 2) == 0)
	{
		w3cMobTestStates = w3cMobTestStates | 2;
		w3cMobTestStateAt = w3cTestTime;
	}
	if ((bits & 2) != 0 && (w3cMobTestStates & 2) != 0 && w3cTestTime >= w3cMobTestStateAt + 6.0 && npc.HasBuff(EET_Burning))
		w3cMobTestStates = w3cMobTestStates | 16;
	// bits are what W3CMobPlayState last played: at 0 it has already taken everything off. Judged once, at the clear
	if ((w3cMobTestStates & 3) == 3 && (w3cMobTestStates & 32) == 0 && bits == 0)
	{
		w3cMobTestStates = w3cMobTestStates | 32;
		if (!npc.HasBuff(EET_Burning) && !npc.HasBuff(EET_Knockdown) && !npc.HasBuff(EET_Bleeding) && !npc.HasBuff(EET_Poison))
			w3cMobTestStates = w3cMobTestStates | 4;
		LogChannel('W3C', "W3C-TEST-INFO mob state cleared, health " + FloatToStringPrec(w3cMobTestStateHp, 1) + " -> "
			+ FloatToStringPrec(npc.GetHealth(), 1));
		if (npc.GetHealth() < w3cMobTestStateHp)
			w3cMobTestStates = w3cMobTestStates | 8;  // the puppet took the burning's damage
	}
}

// mob_save (T99): while the pack is claimed (switched off), the game's save events are raised here (a scripted SaveGame
// ends the game in a test session, docs/re): the encounter must be on from OnSaveStarted to OnSaveCompleted and off
// again after it, and a save that never completes must not leave it on: off again after W3CMobSaveMax, none of our
// wolves back meanwhile.
@addMethod(CR4Player)
function W3CTestMobSave() : bool
{
	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		Teleport(Vector(-110.9, 16.7, 5.4, 1.0));
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // claimed and switched off, as in mob_client
	{
		if (w3cTestTime > 90.0)
			return W3CTestGhostFail("no takeover in 90 s: " + W3CTestMobState());
		if (w3cTestTime < 20.0 || w3cMobOff.Size() == 0)
			return false;
		if (!w3cMobOff[0] || W3CTestMobUp() != 6 || W3CTestMobLocal(W3CTestMobEnc()) != 0)
			return false;
		theGame.OnSaveStarted(SGT_Manual);
		if (!w3cMobOff[0].IsEnabled())
			return W3CTestGhostFail("the claimed encounter is off while the game saves");
		theGame.OnSaveCompleted(SGT_Manual, true);
		if (w3cMobOff[0].IsEnabled())
			return W3CTestGhostFail("the claimed encounter is still on after the save");
		LogChannel('W3C', "W3C-TEST-INFO mob save: on during the save, off after it");
		theGame.OnSaveStarted(SGT_Manual);  // a save that never completes
		w3cMobTestPhase = 2;
		w3cMobTestNext = w3cTestTime + W3CMobSaveMax() + 2.0;
		return false;
	}
	if (w3cTestTime < w3cMobTestNext)
		return false;
	if (!w3cMobOff[0] || w3cMobOff[0].IsEnabled())
		return W3CTestGhostFail("the encounter is still on " + FloatToString(W3CMobSaveMax() + 2.0) + " s after a save that never completed");
	if (W3CTestMobLocal(W3CTestMobEnc()) != 0)
		return W3CTestGhostFail(IntToString(W3CTestMobLocal(W3CTestMobEnc())) + " of our wolves came back while it was on");
	LogChannel('W3C', "W3C-TEST PASS mob_save");
	return true;
}

// The wolves bite and AIM_Invulnerable does not hold for the player against live ones (T104): health back to full
// every tick.
@addMethod(CR4Player)
function W3CTestHeal() : void
{
	ForceSetStat(BCS_Vitality, GetStatMax(BCS_Vitality));
}

@addField(CR4Player)
var w3cMobTestHp : array<float>;  // mob_hit_client: each puppet's health at its spawn

@addField(CR4Player)
var w3cMobTestXp : int;  // mob_hit_client, mob_client: our XP before a puppet's death

@addField(CR4Player)
var w3cMobTestTries : int;  // mob_hit_client: casts or shots of the current kind (T110, T114)

@addField(CR4Player)
var w3cMobTestBase : int;  // mob_hit_client: EFFECTs (Aard) or HITs sent before the current kind's first try

@addField(CR4Player)
var w3cMobTestReleased : bool;  // mob_hit_client: a crossbow press waits for its release

function W3CTestMobKind(phase : int) : string
{
	if (phase == 4)
		return "Aard EFFECT";
	if (phase == 5)
		return "Igni HIT";
	if (phase == 6)
		return "bolt HIT";
	return "bomb HIT";
}

// mob_hit_client (T105, T109, T111): as mob_client (the orbiter is the authority with 6 wolves), then every 1.5 s the
// player stands 1.6 m from the puppet of record 0 (id 1) facing it and swings; no live puppet may lose health (the
// authority alone decides). The orbiter kills record 0 after 2 HITs on it (--mob-dead-after): our kill, so our XP must
// rise. A puppet's own hit on us is swallowed (T115). Then Aard on a live puppet sends its knockdown as an EFFECT
// (T110), Igni, a crossbow bolt and a thrown bomb their damage as HITs (T114, T120). That the authority got the HITs, with what the hits deal, is
// checked by tools/test/ingame.sh (fakeclient log).
@addMethod(CR4Player)
function W3CTestMobHitClient() : bool
{
	var why : string;
	var ids : array<SItemUniqueId>;
	var dist : float;
	var petard : W3Petard;
	var k : int;
	var best : int;
	var dir : Vector;
	var pos : Vector;

	W3CTestHeal();
	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		Teleport(Vector(-110.9, 16.7, 5.4, 1.0));
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // claimed, switched off, 6 puppets, none of our wolves left
	{
		if (w3cTestTime > 90.0)
			return W3CTestGhostFail("no takeover in 90 s: " + W3CTestMobState());
		if (w3cTestTime < 20.0 || w3cMobOff.Size() == 0 || !w3cMobOff[0] || W3CTestMobUp() != 6
			|| W3CTestMobLocal(W3CTestMobEnc()) != 0)
			return false;
		w3cMobTestHp.Resize(w3cMobs.Size());
		for (k = 0; k < w3cMobs.Size(); k += 1)
			if (w3cMobs[k])
				w3cMobTestHp[k] = w3cMobs[k].GetHealth();
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		w3cMobTestNext = 0.0;
		w3cMobTestXp = GetWitcherPlayer().GetPointsTotal(EExperiencePoint);
		return false;
	}
	for (k = 0; k < w3cMobs.Size(); k += 1)
		if (w3cMobs[k] && !w3cMobKilled[k] && w3cMobs[k].GetHealth() != w3cMobTestHp[k])
			return W3CTestGhostFail("puppet " + IntToString(k) + " lost health: " + FloatToStringPrec(w3cMobTestHp[k], 1)
				+ " -> " + FloatToStringPrec(w3cMobs[k].GetHealth(), 1));
	best = -1;
	for (k = 0; k < w3cMobs.Size(); k += 1)
		if (w3cMobs[k] && w3cMobId[k] == 1)
			best = k;
	if (best >= 0 && w3cMobKilled[best] && w3cMobTestPhase == 2)
	{
		w3cMobTestPhase = 3;  // 3 s for the death's XP and the last HIT's delivery, the puppets watched meanwhile
		w3cMobTestNext = w3cTestTime + 3.0;
	}
	if (w3cMobTestPhase == 3)
	{
		if (w3cTestTime < w3cMobTestNext)
			return false;
		if (w3cMobHitSent < 2)
			return W3CTestGhostFail("only " + IntToString(w3cMobHitSent) + " hits sent before the puppet died");
		if (GetWitcherPlayer().GetPointsTotal(EExperiencePoint) <= w3cMobTestXp)
			return W3CTestGhostFail("no XP for the puppet we hit: " + IntToString(w3cMobTestXp) + " before and after its death");
		why = W3CTestMobPuppetHit();
		if (why != "")
			return W3CTestGhostFail(why);
		LogChannel('W3C', "W3C-TEST-INFO mob hit xp " + IntToString(w3cMobTestXp) + " -> "
			+ IntToString(GetWitcherPlayer().GetPointsTotal(EExperiencePoint)));
		w3cMobTestPhase = 4;
		w3cMobTestNext = w3cTestTime;
		SetForceCanAttackWhenNotInCombat(2);  // a sign on a monster not in combat would be the friendly cast
		return false;
	}
	// T110, T114: then, at most 6 tries 4 s apart each, at a live puppet: Aard until its knockdown went out as an EFFECT,
	// Igni until its damage went out as a HIT, a crossbow bolt until it did (docs/re section 1.9, T113 spike)
	if (w3cMobTestPhase >= 4 && w3cMobTestPhase <= 7)
	{
		// counted from this kind's first try: a late action of the previous kind (Igni hits twice) does not count
		if (w3cMobTestTries > 0 && ((w3cMobTestPhase == 4 && w3cMobEffectSent > w3cMobTestBase)
			|| (w3cMobTestPhase > 4 && w3cMobHitSent > w3cMobTestBase)))
		{
			LogChannel('W3C', "W3C-TEST-INFO mob " + W3CTestMobKind(w3cMobTestPhase) + " sent after " + IntToString(w3cMobTestTries)
				+ " tries");
			w3cMobTestPhase += 1;
			w3cMobTestTries = 0;
			w3cMobTestNext = w3cTestTime + 3.0;  // the last event's delivery, and the next kind
			if (w3cMobTestPhase == 7 && w3cMobTestReleased)  // a press still held goes before the bomb
			{
				SetupCombatAction(EBAT_ItemUse, BS_Released);
				w3cMobTestReleased = false;
			}
			if (w3cMobTestPhase == 7)
				SetIsAimingCrossbow(false);
			if (w3cMobTestPhase == 6)
			{
				ids = GetInventory().AddAnItem('Crossbow 1', 1);
				GetWitcherPlayer().EquipItem(ids[0]);  // a bolt comes with it (playerWitcher.ws EquipItem)
			}
			return false;
		}
		if (w3cTestTime < w3cMobTestNext)
			return false;
		if (w3cMobTestReleased)
		{
			SetupCombatAction(EBAT_ItemUse, BS_Released);
			w3cMobTestReleased = false;
			w3cMobTestNext = w3cTestTime + 3.5;
			return false;
		}
		if (w3cMobTestTries >= 6)
			return W3CTestGhostFail("no " + W3CTestMobKind(w3cMobTestPhase) + " sent after 6 tries");
		for (k = 0; k < w3cMobs.Size(); k += 1)
			if (w3cMobs[k] && !w3cMobKilled[k])
				break;
		if (k >= w3cMobs.Size())
			return W3CTestGhostFail("harness: no live puppet for " + W3CTestMobKind(w3cMobTestPhase));
		pos = w3cMobs[k].GetWorldPosition();
		if (w3cMobTestPhase >= 6)  // a bolt leaves 0.5 s after the press, a bomb flies ~1 s: aimed where the puppet will be
			pos += w3cMobVel[k] * 0.8;
		dir = VecNormalize2D(GetWorldPosition() - pos);
		if (w3cMobTestPhase >= 6)
			dist = 4.0;
		else
			dist = 2.5;  // Igni reached a puppet at 2.5 m, not at 4 m (T113)
		TeleportWithRotation(pos + dir * dist, VecToRotation(Vector(-dir.X, -dir.Y, 0.0, 0.0)));
		if (w3cMobTestTries == 0 && w3cMobTestPhase == 4)
			w3cMobTestBase = w3cMobEffectSent;
		else if (w3cMobTestTries == 0)
			w3cMobTestBase = w3cMobHitSent;
		w3cMobTestTries += 1;
		w3cMobTestNext = w3cTestTime + 4.0;
		if (w3cMobTestPhase == 6)
		{
			GetWitcherPlayer().SelectQuickslotItem(EES_RangedWeapon);
			SetIsAimingCrossbow(true);
			SetupCombatAction(EBAT_ItemUse, BS_Pressed);
			w3cMobTestReleased = true;  // released 0.5 s later
			w3cMobTestNext = w3cTestTime + 0.5;
			return false;
		}
		if (w3cMobTestPhase == 7)  // T119: spawned and thrown as the horseback throw does (useVehicle.ws), no input
		{
			ids = GetInventory().AddAnItem('Grapeshot 1', 1);
			petard = (W3Petard)GetInventory().GetDeploymentItemEntity(ids[0], GetWorldPosition() + Vector(0, 0, 1.8, 0), ,
				true);
			if (!petard)
				return W3CTestGhostFail("harness: no petard entity for Grapeshot 1");
			petard.Initialize(this, ids[0]);
			petard.ThrowProjectile(pos);
			return false;
		}
		ForceSetStat(BCS_Stamina, GetStatMax(BCS_Stamina));
		if (w3cMobTestPhase == 4)
			GetWitcherPlayer().SetEquippedSign(ST_Aard);
		else
			GetWitcherPlayer().SetEquippedSign(ST_Igni);
		SetupCombatAction(EBAT_CastSign, BS_Pressed);
		return false;
	}
	if (w3cMobTestPhase == 8)
	{
		if (w3cTestTime < w3cMobTestNext)
			return false;
		LogChannel('W3C', "W3C-TEST PASS mob_hit_client");
		return true;
	}
	if (w3cTestTime > 90.0)
		return W3CTestGhostFail("the puppet of record 0 did not die in 90 s, " + IntToString(w3cMobHitSent) + " hits sent: "
			+ W3CTestMobState());
	if (w3cTestTime < w3cMobTestNext || best < 0 || w3cMobKilled[best])
		return false;
	w3cMobTestNext = w3cTestTime + 1.5;
	pos = w3cMobs[best].GetWorldPosition();
	dir = VecNormalize2D(GetWorldPosition() - pos);
	TeleportWithRotation(pos + dir * 1.6, VecToRotation(Vector(-dir.X, -dir.Y, 0.0, 0.0)));
	SetupCombatAction(EBAT_LightAttack, BS_Pressed);
	return false;
}

// T115: a puppet's own damage action on us is swallowed (its weapon is in hand, T111): one is built with a live puppet
// as the attacker and run through the damage manager while we are not immortal; our health must not change. Returns
// why not, or "".
@addMethod(CR4Player)
function W3CTestMobPuppetHit() : string
{
	var action : W3DamageAction;
	var k : int;
	var before : float;
	var after : float;

	for (k = 0; k < w3cMobs.Size(); k += 1)
		if (w3cMobs[k] && !w3cMobKilled[k])
			break;
	if (k >= w3cMobs.Size())
		return "harness: no live puppet for the T115 check";
	SetImmortalityMode(AIM_None, AIC_Default);
	before = GetStat(BCS_Vitality);
	action = new W3DamageAction in theGame.damageMgr;
	action.Initialize(w3cMobs[k], this, theGame, "w3c_test", EHRT_Light, CPS_Undefined, true, false, false, false);
	action.AddDamage(theGame.params.DAMAGE_NAME_DIRECT, 50.0);
	theGame.damageMgr.ProcessAction(action);
	delete action;
	after = GetStat(BCS_Vitality);
	SetImmortalityMode(AIM_Invulnerable, AIC_Default);
	W3CTestHeal();
	if (after != before)
		return "a puppet's own hit took our health: " + FloatToStringPrec(before, 1) + " -> " + FloatToStringPrec(after, 1);
	LogChannel('W3C', "W3C-TEST-INFO mob puppet hit swallowed, health " + FloatToStringPrec(after, 1));
	return "";
}

@addField(CR4Player)
var w3cTestReachNpc : CNewNPC;  // mob_hit_host: the wolf moved out of the fakeclient's reach

@addMethod(CR4Player)
function W3CTestMobHitFar() : bool
{
	var area : int;
	var n : int;
	var k : int;
	var id : int;
	var dist : float;
	var before : float;

	if (w3cTestTime < 1.0)
		return false;
	for (k = 0; k < w3cMobHostNpc.Size(); k += 1)  // its record now (the list changes as monsters come and go)
		if (w3cMobHostNpc[k] == w3cTestReachNpc)
			id = w3cMobHostId[k];
	if (!w3cTestReachNpc || !w3cTestReachNpc.IsAlive())
		return W3CTestGhostFail("the wolf moved out of reach is gone");
	W3C_PeerSeq(2);
	area = (int)W3C_Peer(2, 5);
	dist = VecDistance2D(Vector(W3C_Peer(2, 0), W3C_Peer(2, 1), 0.0, 1.0), w3cTestReachNpc.GetWorldPosition());
	if (dist <= W3CMobHitReach())
	{
		if (w3cTestTime > 10.0)
			return W3CTestGhostFail("the wolf is " + FloatToStringPrec(dist, 1) + " m from the fakeclient after its teleport");
		return false;
	}
	n = w3cMobHitRefused;
	before = w3cTestReachNpc.GetHealth();
	if (id == 0)
		return W3CTestGhostFail("the wolf moved out of reach is no longer sent");
	W3CMobHostHit(true, area, 2, 1, id, W3CTestMobEnc(), 5);
	if (w3cMobHitRefused != n + 1 || w3cTestReachNpc.GetHealth() != before)
		return W3CTestGhostFail("a HIT from " + FloatToStringPrec(dist, 1) + " m: refused " + IntToString(w3cMobHitRefused - n)
			+ ", health " + FloatToStringPrec(before, 1) + " -> " + FloatToStringPrec(w3cTestReachNpc.GetHealth(), 1));
	LogChannel('W3C', "W3C-TEST-INFO a HIT from " + FloatToStringPrec(dist, 1) + " m refused");
	LogChannel('W3C', "W3C-TEST PASS mob_hit_host");
	return true;
}

// mob_hit_host (T106): we are the authority at the wolves' spot, the fakeclient (--hit 10 --effect 1) orbits us and sends two HITs
// that must be refused (unknown pack, unknown mob) and then valid ones every 500 ms: at least one is applied and a
// wolf of the pack dies.
@addMethod(CR4Player)
function W3CTestMobHitHost() : bool
{
	var slot : int;
	var i : int;
	var pos : Vector;
	var npc : CNewNPC;
	var area : int;
	var n : int;

	W3CTestHeal();
	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		Teleport(Vector(-110.9, 16.7, 5.4, 1.0));
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // the wolves roam up to ~70 m from the spot: stand 8 m from one, the follower 3 m from us
	{
		if (w3cTestTime > 90.0)
			return W3CTestGhostFail("the pack is not ours to send in 90 s");
		for (slot = 0; slot < w3cMobHostEnc.Size(); slot += 1)
			if (w3cMobHostEnc[slot] == W3CTestMobEnc() && w3cMobHostCount[slot] > 0)
				npc = w3cMobHostNpc[slot * W3CMobMax()];
		if (npc)
		{
			Teleport(npc.GetWorldPosition() + Vector(8.0, 0.0, 0.0, 0.0));
			w3cMobTestPhase = 2;
			w3cTestTime = 0.0;  // the 90 s below are the HITs' own
			LogChannel('W3C', "W3C-TEST-INFO waiting for peer");  // the harness starts the fakeclient here, next to us
		}
		return false;
	}
	if (w3cMobTestPhase == 3)  // the teleport has landed: a HIT from 35 m
		return W3CTestMobHitFar();
	if (w3cTestTime > 90.0)
		return W3CTestGhostFail("refused " + IntToString(w3cMobHitRefused) + ", applied " + IntToString(w3cMobHitApplied)
			+ " in 90 s");
	if (w3cMobHitRefused < 2 || w3cMobHitApplied < 1)
		return false;
	for (slot = 0; slot < w3cMobHostEnc.Size(); slot += 1)
	{
		if (w3cMobHostEnc[slot] != W3CTestMobEnc())
			continue;
		for (i = 0; i < w3cMobHostCount[slot]; i += 1)
		{
			npc = w3cMobHostNpc[slot * W3CMobMax() + i];
			if (npc && !npc.IsAlive())
			{
				// T142: the refusals the fakeclient does not cause, called as W3CMobEvents calls it for a received
				// event: not the authority, an absent sender (player 4), no damage, the sender in another world
				for (i = 0; i < w3cMobHostCount[slot]; i += 1)
				{
					npc = w3cMobHostNpc[slot * W3CMobMax() + i];
					if (npc && npc.IsAlive() && npc.GetHealth() > 0.0)
						break;
				}
				if (i >= w3cMobHostCount[slot])
					return W3CTestGhostFail("no live wolf left for the refusal checks");
				W3C_PeerSeq(2);
				area = (int)W3C_Peer(2, 5);
				n = w3cMobHitRefused;
				W3CMobHostHit(false, area, 2, 1, w3cMobHostId[slot * W3CMobMax() + i], w3cMobHostEnc[slot], 5);
				W3CMobHostHit(true, area, 4, 1, w3cMobHostId[slot * W3CMobMax() + i], w3cMobHostEnc[slot], 5);
				W3CMobHostHit(true, area, 2, 1, w3cMobHostId[slot * W3CMobMax() + i], w3cMobHostEnc[slot], 0);
				W3CMobHostHit(true, area + 1, 2, 1, w3cMobHostId[slot * W3CMobMax() + i], w3cMobHostEnc[slot], 5);
				if (w3cMobHitRefused != n + 4)
					return W3CTestGhostFail(IntToString(w3cMobHitRefused - n) + " of 4 bad HITs refused");
				// T159: `reach` by distance too (above: by world): that wolf 35 m from the fakeclient, then its HIT
				w3cTestReachNpc = npc;
				pos = npc.GetWorldPosition();  // a field of a call's result does not compile
				npc.Teleport(Vector(W3C_Peer(2, 0) + 35.0, W3C_Peer(2, 1), pos.Z, 1.0));  // still in our scan
				w3cMobTestPhase = 3;
				w3cTestTime = 0.0;
				return false;
			}
		}
	}
	return false;
}

// dialog_host (T168): the choices on screen, for the test to answer them by signal (T166: highlight, then accept)
@addField(CR4Player)
var w3cTestChoices : int;

@addField(CR4Player)
var w3cTestDialogNpc : CNewNPC;

@addField(CR4Player)
var w3cTestPrevTime : float;

@wrapMethod(CR4ScriptedHud)
function OnDialogChoicesSet(choices : array<SSceneChoice>, alternativeUI : bool)
{
	if (thePlayer)
		thePlayer.W3CTestSetChoices(choices.Size());
	wrappedMethod(choices, alternativeUI);
}

@addMethod(CR4Player)
function W3CTestSetChoices(n : int) : void
{
	w3cTestChoices = n;
}

// Willi, the blacksmith near the fixture spot (tag ShopkeeperEntity, an interaction scene; T166).
@addMethod(CR4Player)
function W3CTestWilli() : CNewNPC
{
	var ents : array<CGameplayEntity>;
	var npc : CNewNPC;
	var tags : array<name>;
	var i : int;

	FindGameplayEntitiesInRange(ents, this, 80.0, 60, '', 0, NULL, 'CNewNPC');
	for (i = 0; i < ents.Size(); i += 1)
	{
		npc = (CNewNPC)ents[i];
		if (!npc)
			continue;
		tags = npc.GetTags();
		if (tags.Size() > 0 && tags[0] == 'ShopkeeperEntity' && npc.HasInteractionScene() && npc.IsAlive())
			return npc;
	}
	return NULL;
}

// dialog_host (T168): we stand by Willi and the orbiter (player 2) next to us; we talk to him (the lines skipped, each
// choice answered with its last, the goodbye): our STATEs carry W3C_STATE_SCENE during the talk, not after (the harness
// reads them at the orbiter).
// dialog_member: the same spot; the orbiter's STATEs carry the bit from 20 to 25 s, 27 to 40 s and 45 to 55 s of its
// clock: we show "Player 2 is talking to Willi" for the first and the third talk (the second is within 10 s).
@addMethod(CR4Player)
function W3CTestDialog(host : bool) : bool
{
	var pos : Vector;

	if (w3cMobTestPhase == 0)  // joined: stand by Willi, then the harness starts the orbiter next to us
	{
		if (w3cTestTime > 60.0)
			return W3CTestGhostFail("not joined: status " + IntToString(W3C_Status()));
		if (W3C_Status() != 2 || w3cTestTime < 10.0)
			return false;
		w3cTestDialogNpc = W3CTestWilli();
		if (!w3cTestDialogNpc)
			return W3CTestGhostFail("no Willi within 80 m");
		pos = w3cTestDialogNpc.GetWorldPosition();
		Teleport(Vector(pos.X + 1.2, pos.Y, pos.Z, 1.0));
		LogChannel('W3C', "W3C-TEST-INFO by '" + w3cTestDialogNpc.GetDisplayName() + "'");
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cMobTestPhase = 1;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 1)
	{
		if (w3cTestTime > 90.0)
			return W3CTestGhostFail("harness: player 2 never came");
		if (W3C_PeerSeq(2) == 0 || w3cTestTime < 5.0)
			return false;
		if (host)
			LogChannel('W3C', "W3C-TEST-INFO PlayDialog " + W3CTestBool(w3cTestDialogNpc.PlayDialog()));
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (host)
	{
		if (w3cMobTestPhase == 3)  // the talk is over: a few more STATEs without the bit reach the orbiter
		{
			if (w3cTestTime - w3cTestPrevTime < 3.0)
				return false;
			LogChannel('W3C', "W3C-TEST PASS dialog_host");
			return true;
		}
		if (w3cTestChoices > 0)
		{
			theGame.GetStorySceneSystem().SendSignal(SSST_Highlight, w3cTestChoices - 1);
			theGame.GetStorySceneSystem().SendSignal(SSST_Accept, w3cTestChoices - 1);
			w3cTestChoices = 0;
		}
		else if (w3cTestTime - w3cTestPrevTime >= 2.0)
		{
			w3cTestPrevTime = w3cTestTime;
			theGame.GetStorySceneSystem().SendSignal(SSST_Skip, 0);
		}
		if (w3cTestTime > 90.0)
			return W3CTestGhostFail("the talk did not end in 90 s");
		if (w3cTestTime < 5.0 || theGame.IsDialogOrCutscenePlaying())
			return false;
		if (w3cTestTime < 15.0)
			return W3CTestGhostFail("no talk: it ended after " + FloatToStringPrec(w3cTestTime, 1) + " s");
		LogChannel('W3C', "W3C-TEST-INFO talk over at " + FloatToStringPrec(w3cTestTime, 1) + " s");
		w3cMobTestPhase = 3;
		w3cTestPrevTime = w3cTestTime;
		return false;
	}
	else
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("scene notices " + IntToString(w3cSceneNotices) + ", the bit now "
				+ W3CTestBool(w3cSceneOn.Size() == 6 && w3cSceneOn[2]));
		if (w3cSceneNotices > 2)
			return W3CTestGhostFail(IntToString(w3cSceneNotices) + " scene notices for three talks, expected 2");
		if (w3cSceneNotices == 1 && w3cMobTestPhase == 2)  // where Willi was when the notice came
		{
			LogChannel('W3C', "W3C-TEST-INFO Willi " + FloatToStringPrec(VecDistance(w3cTestDialogNpc.GetWorldPosition(),
				Vector(W3C_Peer(2, 0), W3C_Peer(2, 1), W3C_Peer(2, 2), 1.0)), 1) + " m from player 2, scene "
				+ W3CTestBool(w3cTestDialogNpc.HasInteractionScene()) + ", alive " + W3CTestBool(w3cTestDialogNpc.IsAlive()));
			w3cMobTestPhase = 3;
			w3cTestPrevTime = w3cTestTime;
		}
		if (w3cSceneNotices < 2 || w3cSceneOn[2])
			return false;
	}
	LogChannel('W3C', "W3C-TEST PASS " + NameToString(W3C_TestScenario()));
	return true;
}

@addField(CR4Player)
var w3cTestQuestObj : CJournalBase;  // the objective W3CTestQuestActivate activated

// Activates, in memory only (no save is written in a test), the first inactive objective of the tracked quest: the game
// fires OnQuestObjectiveEvent in the same call (T163).
@addMethod(CR4Player)
function W3CTestQuestActivate() : bool
{
	var jm : CWitcherJournalManager;
	var phases : array<CJournalBase>;
	var goals : array<CJournalBase>;
	var obj : CJournalBase;
	var q : CJournalQuest;
	var i : int;
	var j : int;

	jm = theGame.GetJournalManager();
	q = jm.GetTrackedQuest();
	if (!q)
		return false;
	jm.GetAllChildren(q, phases);  // quest -> phase -> objective
	for (i = 0; i < phases.Size() && !obj; i += 1)
	{
		goals.Clear();
		jm.GetAllChildren(phases[i], goals);
		for (j = 0; j < goals.Size() && !obj; j += 1)
			if ((CJournalQuestObjective)goals[j] && jm.GetEntryStatus(goals[j]) == JS_Inactive)
				obj = goals[j];
	}
	if (!obj)
		return false;
	LogChannel('W3C', "W3C-TEST-INFO activating objective '" + obj.baseName + "' of '" + q.baseName + "', title ids "
		+ IntToString(q.GetTitleStringId()) + " " + IntToString(((CJournalQuestObjective)obj).GetTitleStringId()));
	jm.ActivateEntry(obj, JS_Active, true, false);
	w3cTestQuestObj = obj;
	return true;
}

// Completes, in memory only, the first active quest that is not the tracked one (T167): the game fires OnQuestEvent.
@addMethod(CR4Player)
function W3CTestQuestComplete() : bool
{
	var jm : CWitcherJournalManager;
	var quests : array<CJournalBase>;
	var q : CJournalQuest;
	var i : int;

	jm = theGame.GetJournalManager();
	jm.GetActivatedOfType('CJournalQuest', quests);
	for (i = 0; i < quests.Size(); i += 1)
	{
		q = (CJournalQuest)quests[i];
		if (q && q != jm.GetTrackedQuest() && jm.GetEntryStatus(q) == JS_Active)
		{
			LogChannel('W3C', "W3C-TEST-INFO completing quest '" + q.baseName + "', title id " + IntToString(q.GetTitleStringId()));
			jm.ActivateEntry(q, JS_Success, true, false);
			return true;
		}
	}
	return false;
}

// quest_host (T164): we lead (player 1), the orbiter is player 2. Our tracked quest (T170, when it comes), an objective
// activated here, then done, and another quest completed go out as QUESTs to it (the harness checks they arrived); its
// own two QUESTs (--quest) are refused, as it does not lead.
// quest_member: the orbiter leads (EARLY, player 1) and sends two QUESTs (--quest): the first, for a title no game has,
// is refused, the second shown. An objective activated here goes nowhere, and no snapshot: a member does not lead.
@addMethod(CR4Player)
function W3CTestQuest(host : bool) : bool
{
	var peer : int;
	var lead : int;

	peer = 1;  // the orbiter, who leads
	lead = 1;
	if (host)
	{
		peer = 2;
		lead = 0;
	}
	if (w3cMobTestPhase == 0)  // joined: the harness starts the orbiter (quest_host; in quest_member it is here already)
	{
		if (w3cTestTime > 60.0)
			return W3CTestGhostFail("not joined: status " + IntToString(W3C_Status()));
		if (W3C_Status() != 2)
			return false;
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cMobTestPhase = 1;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 1)
	{
		if (w3cTestTime > 90.0)
			return W3CTestGhostFail("harness: player " + IntToString(peer) + " never came, or the lead is "
				+ IntToString(W3CWorldAuthority()));
		if (W3C_Status() != 2 || W3C_PeerSeq(peer) == 0 || W3CWorldAuthority() != lead)
			return false;
		if (host && theGame.W3CQuestSnapshots() == 0)  // T170: the orbiter gets our tracked quest first
		{
			if (w3cTestPrevTime == 0.0)
				w3cTestPrevTime = w3cTestTime;  // the peer and the lead are here: its own 30 s from now
			if (w3cTestTime - w3cTestPrevTime > 30.0)
				return W3CTestGhostFail("no quest snapshot sent to player 2 in 30 s");
			return false;
		}
		if (!W3CTestQuestActivate())
			return W3CTestGhostFail("no inactive objective in the tracked quest");
		if (host && w3cQuestSent != 1)
			return W3CTestGhostFail(IntToString(w3cQuestSent) + " QUEST sent for the objective, expected 1");
		if (host)  // and done: a second QUEST with status 2; then a whole quest completed (T167): objective 0, status 2
		{
			theGame.GetJournalManager().ActivateEntry(w3cTestQuestObj, JS_Success, true, false);
			if (w3cQuestSent != 2)
				return W3CTestGhostFail(IntToString(w3cQuestSent) + " QUEST sent after the objective was done, expected 2");
			if (!W3CTestQuestComplete())
				return W3CTestGhostFail("no other active quest to complete");
			if (w3cQuestSent < 4)  // its open objective closes first (one QUEST), then the quest itself (objective 0)
				return W3CTestGhostFail(IntToString(w3cQuestSent - 2) + " QUEST after a quest was completed, expected 2");
		}
		if (!host && w3cQuestSent != 0)
			return W3CTestGhostFail("a member sent its own journal change");
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime > 90.0)
		return W3CTestGhostFail("the orbiter's QUEST: refused " + IntToString(w3cQuestRefused) + ", shown "
			+ IntToString(w3cQuestShown) + " in 90 s");
	if (host && w3cQuestShown != 0)
		return W3CTestGhostFail("the authority showed a member's QUEST");
	if (!host && (w3cQuestRefused > 1 || w3cQuestShown > 1))  // its first, for an unknown title, is refused
		return W3CTestGhostFail("the leader's QUESTs: refused " + IntToString(w3cQuestRefused) + ", shown "
			+ IntToString(w3cQuestShown) + ", expected 1 and 1");
	if ((host && w3cQuestRefused < 2) || (!host && w3cQuestShown == 0))
		return false;
	LogChannel('W3C', "W3C-TEST PASS " + NameToString(W3C_TestScenario()));
	return true;
}

@addField(CR4Player)
var w3cTestLeadBase : int;  // host_leave: lead notices before the authority left

// T158: player 1 (the authority, the orbiter) sends the wolf pack, then quits (LEAVE) mid-fight: the pack goes back to
// our game, we lead the world and the player is told, still in the session.
@addMethod(CR4Player)
function W3CTestHostLeave() : bool
{
	var slot : int;

	W3CTestHeal();  // AIM_Invulnerable does not hold against live wolves (T104), ours are back in phase 4
	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		Teleport(Vector(-110.9, 16.7, 5.4, 1.0));  // the pack's spot (section 1.9)
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // the takeover, as in mob_client
	{
		if (w3cTestTime > 90.0 || (w3cTestTime > 5.0 && W3C_PeerSeq(1) == 0))
			return W3CTestGhostFail("harness: no takeover while player 1 was here: " + W3CTestMobState());
		if (w3cTestTime < 20.0 || W3CTestMobUp() != 6 || W3CWorldAuthority() != 1 || w3cMobOff.Size() == 0 || !w3cMobOff[0]
			|| W3CTestMobLocal(W3CTestMobEnc()) != 0)
			return false;
		w3cMobTestEnc = w3cMobOff[0];
		LogChannel('W3C', "W3C-TEST-INFO mob takeover at " + FloatToStringPrec(w3cTestTime, 1) + " s");
		if (theGame.w3cLeadNotices != 0)
			return W3CTestGhostFail("a lead notice while player 1 was here");
		w3cMobTestPhase = 2;
		w3cTestLeadBase = 0;
		return false;
	}
	if (w3cMobTestPhase == 2)  // player 1 quits
	{
		if (w3cTestTime > 180.0)
			return W3CTestGhostFail("harness: player 1 did not leave");
		if (W3C_PeerSeq(1) != 0)
			return false;
		LogChannel('W3C', "W3C-TEST-INFO authority left at " + FloatToStringPrec(w3cTestTime, 1) + " s");
		w3cMobTestPhase = 3;
		w3cTestTime = 0.0;
		return false;
	}
	if (W3C_Status() != 2)
		return W3CTestGhostFail("we left the session (status " + IntToString(W3C_Status()) + ")");
	if (theGame.w3cLeadNotices > w3cTestLeadBase && theGame.w3cPeerShown[1])
		return W3CTestGhostFail("the lead notice came before 'Player 1 left the session'");
	if (theGame.w3cLeadNotices > w3cTestLeadBase + 1)
		return W3CTestGhostFail(IntToString(theGame.w3cLeadNotices - w3cTestLeadBase) + " lead notices");
	if (w3cMobTestPhase == 4)  // the notice, once the peer is gone (W3CPeerGoneTime), and our own pack back
	{
		if (w3cTestTime > W3CPeerGoneTime() + 15.0)
			return W3CTestGhostFail("after the release: lead notices " + IntToString(theGame.w3cLeadNotices - w3cTestLeadBase)
				+ ", local wolves of the pack " + IntToString(W3CTestMobLocal(W3CTestMobEnc())));
		if (theGame.w3cLeadNotices <= w3cTestLeadBase || W3CTestMobLocal(W3CTestMobEnc()) == 0)
			return false;
		LogChannel('W3C', "W3C-TEST-INFO local wolves of the pack " + IntToString(W3CTestMobLocal(W3CTestMobEnc()))
			+ " at " + FloatToStringPrec(w3cTestTime, 1) + " s");
		LogChannel('W3C', "W3C-TEST PASS host_leave");
		return true;
	}
	if (w3cTestTime > 15.0)
		return W3CTestGhostFail("15 s after the authority left: " + W3CTestMobState() + ", lead " + IntToString(W3CWorldAuthority())
			+ ", encounter on " + W3CTestBool(w3cMobTestEnc.IsEnabled()));
	for (slot = 0; slot < w3cMobEnc.Size(); slot += 1)
		if (w3cMobEnc[slot] != 0)
			return false;
	if (W3CTestMobUp() != 0 || W3CWorldAuthority() != 0 || !w3cMobTestEnc.IsEnabled())
		return false;
	LogChannel('W3C', "W3C-TEST-INFO released after " + FloatToStringPrec(w3cTestTime, 1) + " s");
	w3cMobTestPhase = 4;
	return false;
}

@addMethod(CR4Player)
function W3CTestMobNonhost() : bool
{
	var slot : int;

	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		Teleport(Vector(-110.9, 16.7, 5.4, 1.0));
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");  // the harness starts player 2 now
		return false;
	}
	if (w3cMobTestPhase == 1)  // player 2's MOBS reach us
	{
		if (w3cTestTime > 90.0)
			return W3CTestGhostFail("harness: no MOBS from player 2 in 90 s");
		if (W3C_PeerSeq(2) == 0 || W3C_MobSeq(2, 0) == 0)
			return false;
		LogChannel('W3C', "W3C-TEST-INFO mob packs from player 2");
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 60.0)
	{
		for (slot = 0; slot < w3cMobEnc.Size(); slot += 1)
			if (w3cMobEnc[slot] != 0)
				return W3CTestGhostFail("a peer that is not the authority took the pack: " + W3CTestMobState());
		if (W3CTestMobUp() != 0)
			return W3CTestGhostFail("a peer that is not the authority got puppets: " + W3CTestMobState());
		return false;
	}
	if (W3CTestMobLocal(W3CTestMobEnc()) == 0)
		return W3CTestGhostFail("harness: none of our wolves at the spot after 60 s");
	LogChannel('W3C', "W3C-TEST PASS mob_nonhost");
	return true;
}

// mob_host (T95): we are the world authority (the recorder sends no STATE) at the wolves' spot S; the pack of
// encounter 2091581588 must be sent with at least 6 wolves within 90 s and stay so for 35 s. The recording itself
// (count, ids, positions) is checked by tools/test/ingame.sh. Then we stop sending it and the next scan sends it again:
// every wolf keeps its id (T151: a member would roll a monster's loot again under a new id).
@addMethod(CR4Player)
function W3CTestMobHost() : bool
{
	var slot : int;
	var n : int;
	var i : int;
	var k : int;
	var npc : CNewNPC;

	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		Teleport(Vector(-110.9, 16.7, 5.4, 1.0));
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	n = 0;
	for (slot = 0; slot < w3cMobHostEnc.Size(); slot += 1)
		if (w3cMobHostEnc[slot] == W3CTestMobEnc())
			n = w3cMobHostCount[slot];
	if (w3cMobTestPhase == 1)
	{
		if (n >= 6)
		{
			LogChannel('W3C', "W3C-TEST-INFO mob host " + IntToString(n) + " wolves at " + FloatToStringPrec(w3cTestTime, 1) + " s");
			w3cMobTestPhase = 2;
			w3cTestTime = 0.0;
		}
		else if (w3cTestTime > 90.0)
			return W3CTestGhostFail("the pack is not sent with 6 wolves in 90 s (" + IntToString(n) + ")");
		return false;
	}
	if (w3cMobTestPhase == 2)
	{
		if (n < 6)
			return W3CTestGhostFail(IntToString(n) + " wolves sent " + FloatToStringPrec(w3cTestTime, 1) + " s after 6");
		if (w3cTestTime < 35.0)
			return false;
		for (slot = 0; slot < w3cMobHostEnc.Size(); slot += 1)
			if (w3cMobHostEnc[slot] == W3CTestMobEnc())
				break;
		w3cTestMobIdNpc.Clear();
		w3cTestMobId.Clear();
		for (i = 0; i < w3cMobHostCount[slot]; i += 1)
		{
			w3cTestMobIdNpc.PushBack(w3cMobHostNpc[slot * W3CMobMax() + i]);
			w3cTestMobId.PushBack(w3cMobHostId[slot * W3CMobMax() + i]);
		}
		W3CMobHostFree(slot);
		w3cMobTestPhase = 3;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime > 10.0)
		return W3CTestGhostFail("the pack is not sent again within 10 s (" + IntToString(n) + ")");
	if (n < 6)
		return false;
	for (slot = 0; slot < w3cMobHostEnc.Size(); slot += 1)
		if (w3cMobHostEnc[slot] == W3CTestMobEnc())
			break;
	n = 0;
	for (i = 0; i < w3cMobHostCount[slot]; i += 1)
	{
		npc = w3cMobHostNpc[slot * W3CMobMax() + i];
		k = w3cTestMobIdNpc.FindFirst(npc);
		if (k >= 0 && w3cTestMobId[k] != w3cMobHostId[slot * W3CMobMax() + i])
			return W3CTestGhostFail("a wolf sent again has id " + IntToString(w3cMobHostId[slot * W3CMobMax() + i]) + ", was "
				+ IntToString(w3cTestMobId[k]));
		if (k >= 0)
			n += 1;
	}
	if (n < 6)
		return W3CTestGhostFail("only " + IntToString(n) + " of the wolves sent again were sent before");
	LogChannel('W3C', "W3C-TEST-INFO mob host: " + IntToString(n) + " wolves sent again with their ids");
	LogChannel('W3C', "W3C-TEST PASS mob_host");
	return true;
}

@addField(CR4Player)
var w3cTestMobIdNpc : array<CNewNPC>;  // mob_host: the wolves sent and their ids

@addField(CR4Player)
var w3cTestMobId : array<int>;

// The encounter of the ghoul nest nearest the fixture, lw_hengestone_ghoulnest_pin (docs/re, T125).
function W3CTestNestEnc() : int
{
	return -1439519343;
}

function W3CTestNestPos() : Vector
{
	return Vector(-29.6, 417.9, 14.2, 1.0);
}

// mob_host_nest (T127): we are the authority 12 m from the ghoul nest; its ghouls (template 2) must be sent as our pack
// and stay sent for 20 s (the recorder's MOBS are checked by the harness).
@addMethod(CR4Player)
function W3CTestMobHostNest() : bool
{
	var slot : int;
	var n : int;

	W3CTestHeal();
	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		Teleport(W3CTestNestPos() + Vector(12.0, 0.0, 1.0, 0.0));
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	n = 0;
	for (slot = 0; slot < w3cMobHostEnc.Size(); slot += 1)
		if (w3cMobHostEnc[slot] == W3CTestNestEnc())
			n = w3cMobHostCount[slot];
	if (w3cMobTestPhase == 1)
	{
		if (n >= 1)
		{
			LogChannel('W3C', "W3C-TEST-INFO mob host " + IntToString(n) + " ghouls at " + FloatToStringPrec(w3cTestTime, 1) + " s");
			w3cMobTestPhase = 2;
			w3cTestTime = 0.0;
		}
		else if (w3cTestTime > 90.0)
			return W3CTestGhostFail("no ghoul of the nest sent in 90 s");
		return false;
	}
	if (n < 1)
		return W3CTestGhostFail("the nest's pack was dropped " + FloatToStringPrec(w3cTestTime, 1) + " s after it was sent");
	if (w3cTestTime < 20.0)
		return false;
	LogChannel('W3C', "W3C-TEST PASS mob_host_nest");
	return true;
}

// mob_wall (T145): a monster's bite needs a clear line to the member. At the fixture's spot in the village (T144 spike:
// a building's wall 10.7 m away at 315 degrees, nothing within 20 m at 0 degrees) the line 12 m out is blocked at 315
// and clear at 0, and so are 2 m lines (a bite's reach is 2.5 m) across that wall, both ways, and along the open one.
@addMethod(CR4Player)
function W3CTestMobWall() : bool
{
	var p : Vector;
	var w : Vector;
	var near : Vector;
	var far : Vector;
	var blocked : bool;
	var clear : bool;

	if (w3cTestTime < 5.0)
		return false;
	p = Vector(4.8, -15.1, 1.36, 1.0);  // the fixture's spot, on the ground (the player's feet)
	w = Vector(CosF(Deg2Rad(315.0)), SinF(Deg2Rad(315.0)), 0.0, 0.0);
	near = p + w * 9.7;
	far = p + w * 11.7;
	blocked = !W3CMobLineClear(p, p + w * 12.0) && !W3CMobLineClear(near, far) && !W3CMobLineClear(far, near);
	clear = W3CMobLineClear(p, p + Vector(12.0, 0.0, 0.0, 0.0))
		&& W3CMobLineClear(p + Vector(9.7, 0.0, 0.0, 0.0), p + Vector(11.7, 0.0, 0.0, 0.0));
	if (!blocked || !clear)
		return W3CTestGhostFail("the line through the wall is " + W3CTestBool(!blocked) + " clear, the open one "
			+ W3CTestBool(clear));
	LogChannel('W3C', "W3C-TEST PASS mob_wall");
	return true;
}

// T125 spike, nest_find: the monster nests round the fixture, the monsters at the nearest one, and a destruction by
// script (the fields OnInteraction sets, then state Explosion) without the player's animation. The nest's own fields are
// read and set from its own methods.
@addMethod(CMonsterNestEntity)
function W3CTestNestInfo() : string
{
	var enc : string;

	GetEncounter();
	if (!encounter)
		enc = "none";
	else
		enc = IntToString(encounter.GetGuidHash()) + " enabled " + W3CTestBool(encounter.IsEnabled());
	return NameToString(entityName) + " interactionOnly " + W3CTestBool(interactionOnly) + ", exploded "
		+ W3CTestBool(wasExploded) + ", encounter " + enc + ", state " + NameToString(GetCurrentStateName())
		+ ", destroyed tag " + W3CTestBool(HasTag('WasDestroyed'));
}

@addMethod(CMonsterNestEntity)
function W3CTestNestIntact() : bool
{
	return !wasExploded;
}

@addMethod(CMonsterNestEntity)
function W3CTestNestBlow() : void
{
	GetEncounter();
	wasExploded = true;  // what OnInteraction sets before SettingExplosives
	if (interactionComponent)
		interactionComponent.SetEnabled(false);
	GotoState('Explosion');
}

@addField(CR4Player)
var w3cNestTest : CMonsterNestEntity;

@addMethod(CR4Player)
function W3CTestNestFind() : bool
{
	var ents : array<CGameplayEntity>;
	var nest : CMonsterNestEntity;
	var npc : CNewNPC;
	var enc : CEncounter;
	var i : int;
	var best : float;
	var d : float;
	var pos : Vector;
	var hash : int;

	W3CTestHeal();
	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		FindGameplayEntitiesInRange(ents, this, 4000.0, 100, '', 0, NULL, 'CMonsterNestEntity');
		best = 100000.0;
		for (i = 0; i < ents.Size(); i += 1)
		{
			nest = (CMonsterNestEntity)ents[i];
			if (!nest)
				continue;
			pos = nest.GetWorldPosition();
			d = VecDistance(pos, GetWorldPosition());
			LogChannel('W3C', "W3C-TEST-INFO nest at " + VecToString(pos) + " " + FloatToStringPrec(d, 0) + " m: "
				+ nest.W3CTestNestInfo());
			if (d < best && nest.W3CTestNestIntact())
			{
				best = d;
				w3cNestTest = nest;
			}
		}
		LogChannel('W3C', "W3C-TEST-INFO nests " + IntToString(ents.Size()));
		if (!w3cNestTest)
			return W3CTestGhostFail("no intact nest found");
		pos = w3cNestTest.GetWorldPosition();
		Teleport(pos + Vector(12.0, 0.0, 1.0, 0.0));
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)
	{
		if (w3cTestTime < 25.0)
			return false;
		FindGameplayEntitiesInRange(ents, this, 60.0, 50, '', FLAG_OnlyAliveActors);
		for (i = 0; i < ents.Size(); i += 1)
		{
			npc = (CNewNPC)ents[i];
			if (!npc)
				continue;
			enc = npc.GetParentEncounter();
			hash = 0;
			if (enc)
				hash = enc.GetGuidHash();
			LogChannel('W3C', "W3C-TEST-INFO nest npc " + npc.GetReadableName() + " monster " + W3CTestBool(npc.IsMonster())
				+ " encounter " + IntToString(hash) + " at " + FloatToStringPrec(VecDistance(npc.GetWorldPosition(),
				w3cNestTest.GetWorldPosition()), 1) + " m from the nest");
		}
		w3cNestTest.W3CTestNestBlow();
		w3cTestTime = 0.0;
		w3cMobTestPhase = 2;
		return false;
	}
	if (w3cTestTime < 15.0)
		return false;
	LogChannel('W3C', "W3C-TEST-INFO nest after: " + w3cNestTest.W3CTestNestInfo());
	if (w3cNestTest.W3CTestNestIntact() || !w3cNestTest.HasTag('WasDestroyed'))
		return W3CTestGhostFail("the nest was not destroyed by script");
	LogChannel('W3C', "W3C-TEST PASS nest_find");
	return true;
}

// nest_host / nest_client (T130): we stand 12 m from the ghoul nest; the fakeclient (player 2, a member, in nest_host;
// player 1, the authority, in nest_client) sends a NEST for an unknown nest, then one for this nest. It must be blown
// here by that NEST, without our XP changing (only the player who set the bomb gets it). We then blow a second nest
// ourselves, which must reach the fakeclient. The harness checks the log.
@addField(CR4Player)
var w3cNestTestXp : int;

@addMethod(CR4Player)
function W3CTestNestShared() : bool
{
	var ents : array<CGameplayEntity>;
	var nest : CMonsterNestEntity;
	var i : int;

	W3CTestHeal();
	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		Teleport(W3CTestNestPos() + Vector(12.0, 0.0, 1.0, 0.0));
		w3cNestTestXp = GetWitcherPlayer().GetPointsTotal(EExperiencePoint);
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");  // nest_host: the harness starts the fakeclient here
		if (theGame.W3CTestWorldScenario() == 'nest_fanout')
			LogChannel('W3C', "W3C-TEST-INFO start second peer");  // player 3, once the orbiter is 2
		return false;
	}
	FindGameplayEntitiesInRange(ents, this, 100.0, 10, '', 0, NULL, 'CMonsterNestEntity');
	for (i = 0; i < ents.Size() && !nest; i += 1)
	{
		nest = (CMonsterNestEntity)ents[i];
		if (nest && nest.W3CNestHash() != W3CTestNestEnc())
			nest = NULL;
	}
	if (!nest)
		return W3CTestGhostFail("the nest is not loaded 12 m from it");
	if (w3cMobTestPhase == 1)
	{
		if (nest.W3CNestBlown())
		{
			w3cMobTestPhase = 2;
			w3cTestTime = 0.0;  // the explosion's XP comes ~1 s after it starts: wait past it
		}
		else if (w3cTestTime > 150.0)
			return W3CTestGhostFail("the nest was not blown in 150 s");
		return false;
	}
	if (w3cTestTime < 10.0)
		return false;
	if (w3cMobTestPhase == 2 && !nest.HasTag('WasDestroyed'))
		return W3CTestGhostFail("the nest's explosion did not finish (no WasDestroyed tag)");
	if (w3cMobTestPhase == 2 && GetWitcherPlayer().GetPointsTotal(EExperiencePoint) != w3cNestTestXp)
		return W3CTestGhostFail("our XP changed " + IntToString(w3cNestTestXp) + " -> "
			+ IntToString(GetWitcherPlayer().GetPointsTotal(EExperiencePoint)));
	if (w3cMobTestPhase == 2)
	{
		// we blow a second nest ourselves (no animation, as the player's own blow): the authority's goes to the member,
		// a member's to the authority
		ents.Clear();
		FindGameplayEntitiesInRange(ents, this, 4000.0, 100, '', 0, NULL, 'CMonsterNestEntity');
		nest = NULL;
		for (i = 0; i < ents.Size() && !nest; i += 1)
		{
			nest = (CMonsterNestEntity)ents[i];
			if (nest && nest.W3CNestHash() != -681126541)  // lw_monster_nest_ghoul5 (docs/re, T125)
				nest = NULL;
		}
		if (!nest)
			return W3CTestGhostFail("no second nest -681126541 found");
		nest.W3CTestNestBlow();
		w3cMobTestPhase = 3;
		w3cTestTime = 0.0;
		return false;
	}
	LogChannel('W3C', "W3C-TEST PASS " + NameToString(theGame.W3CTestWorldScenario()));
	return true;
}

// snapshot_rejoin (T172b): we lead; the orbiter (player 2) gets our snapshot, leaves (LEAVE at 30 s of its clock), and
// the second fakeclient joins at once, within W3CPeerGoneTime (the relay gives it the free id): it gets its own.
// snapshot_lead: the orbiter (player 1) leads, the second fakeclient is player 3; then the orbiter stops without a LEAVE.
// While it is only quiet we send nothing; once it is gone we lead and player 3 gets our snapshot (the harness checks
// whom, and the lead notice).
@addMethod(CR4Player)
function W3CTestSnapshot(lead : bool) : bool
{
	var snaps : int;

	snaps = theGame.W3CQuestSnapshots();
	if (w3cMobTestPhase == 0)
	{
		if (w3cTestTime > 60.0)
			return W3CTestGhostFail("not joined: status " + IntToString(W3C_Status()));
		if (W3C_Status() != 2 || w3cTestTime < 5.0)
			return false;
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		if (lead)
			LogChannel('W3C', "W3C-TEST-INFO start second peer");
		w3cMobTestPhase = 1;
		w3cTestTime = 0.0;
		return false;
	}
	if (!lead)
	{
		if (w3cMobTestPhase == 1)  // the orbiter's snapshot, then its LEAVE
		{
			if (w3cTestTime > 90.0)
				return W3CTestGhostFail("snapshots " + IntToString(snaps) + ", player 2 present "
					+ W3CTestBool(W3C_PeerSeq(2) != 0) + " after 90 s");
			if (snaps != 1 || W3C_PeerSeq(2) != 0)
				return false;
			LogChannel('W3C', "W3C-TEST-INFO start second peer");
			w3cMobTestPhase = 2;
			w3cTestTime = 0.0;
			return false;
		}
		if (w3cMobTestPhase == 2)
		{
			if (W3C_PeerSeq(2) == 0 && !theGame.W3CPeerKnown(2))
				return W3CTestGhostFail("harness: player 2 was forgotten before the second peer came (not the re-join case)");
			if (w3cTestTime > 60.0)
				return W3CTestGhostFail(IntToString(snaps) + " snapshots 60 s after the second peer was started, expected 2");
			if (snaps < 2)
				return false;
			w3cMobTestPhase = 3;
			w3cTestTime = 0.0;
			return false;
		}
	}
	else
	{
		if (w3cMobTestPhase == 1)  // both fakeclients here, player 1 leading: then it stops
		{
			if (w3cTestTime > 90.0)
				return W3CTestGhostFail("players 1 and 3 not both announced, or the lead is " + IntToString(W3CWorldAuthority()));
			if (!theGame.W3CPeerKnown(1) || !theGame.W3CPeerKnown(3) || W3CWorldAuthority() != 1)
				return false;
			if (w3cTestPrevTime == 0.0)
				w3cTestPrevTime = w3cTestTime;
			if (w3cTestTime - w3cTestPrevTime < 5.0)
				return false;
			LogChannel('W3C', "W3C-TEST-INFO stop orbiter");
			w3cMobTestPhase = 2;
			w3cTestTime = 0.0;
			return false;
		}
		if (w3cMobTestPhase == 2)  // player 1 quiet, then gone (W3CPeerGoneTime): no snapshot meanwhile
		{
			if (snaps != 0)
				return W3CTestGhostFail("a snapshot while player 1 was " + W3CTestBool(theGame.W3CPeerQuiet(1)) + " quiet, "
					+ FloatToStringPrec(w3cTestTime, 1) + " s after it stopped");
			if (w3cTestTime > 60.0)
				return W3CTestGhostFail("player 1 still announced 60 s after it stopped");
			if (theGame.W3CPeerKnown(1))
				return false;
			LogChannel('W3C', "W3C-TEST-INFO player 1 gone at " + FloatToStringPrec(w3cTestTime, 1) + " s");
			w3cMobTestPhase = 3;
			w3cTestTime = 0.0;
			return false;
		}
		if (w3cMobTestPhase == 3)  // we lead now: player 3's snapshot after our 12 s
		{
			if (w3cTestTime > 40.0)
				return W3CTestGhostFail(IntToString(snaps) + " snapshots 40 s after player 1 was gone, the lead "
					+ IntToString(W3CWorldAuthority()));
			if (snaps < 1)
				return false;
			if (w3cTestTime < 11.0)  // W3CQuestSnapshot: 12 s after we lead, so members have timed out player 1
				return W3CTestGhostFail("the snapshot came " + FloatToStringPrec(w3cTestTime, 1) + " s after we lead, expected 12");
			LogChannel('W3C', "W3C-TEST-INFO snapshot " + FloatToStringPrec(w3cTestTime, 1) + " s after we lead");
			w3cMobTestPhase = 4;
			w3cTestTime = 0.0;
			return false;
		}
	}
	if (w3cTestTime < 3.0)  // a late duplicate would show in the log the harness reads
		return false;
	LogChannel('W3C', "W3C-TEST PASS " + NameToString(theGame.W3CTestWorldScenario()));
	return true;
}

// lead_handover (Group 53 backlog): we are player 3; the early orbiter (player 1) leads, the second fakeclient is 2, both
// started before the game joins. (a) Player 1 quits with a LEAVE: one "lead from 1 to 2" once it is gone, never "to 0".
// (b) Player 2 is killed (the harness, no LEAVE); while it is only quiet a third fakeclient joins as the free id 1: no
// lead notice meanwhile, then one "lead from 2 to 1" once player 2 is gone. The harness checks the log lines and notices.
@addMethod(CR4Player)
function W3CTestLeadHandover() : bool
{
	var notices : int;

	notices = theGame.w3cLeadNotices;
	if (w3cMobTestPhase == 0)
	{
		if (w3cTestTime > 60.0)
			return W3CTestGhostFail("not joined: status " + IntToString(W3C_Status()));
		if (W3C_Status() != 2 || w3cTestTime < 5.0)
			return false;
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cMobTestPhase = 1;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 1)  // players 1 and 2 here and player 1 leads; it quits at 40 s of its clock (--leave-at)
	{
		if (w3cTestTime > 30.0)
			return W3CTestGhostFail("players 1 and 2 not both announced, or the lead is " + IntToString(W3CWorldAuthority()));
		if (!theGame.W3CPeerKnown(1) || !theGame.W3CPeerKnown(2) || W3CWorldAuthority() != 1)
			return false;
		if (notices != 0)
			return W3CTestGhostFail("a lead notice before anyone left");
		LogChannel('W3C', "W3C-TEST-INFO both peers here at " + FloatToStringPrec(w3cTestTime, 1) + " s");
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 2)  // (a) player 1 quits: its notice first, then the lead notice, one
	{
		if (w3cTestTime > 120.0 && theGame.W3CPeerKnown(1))
			return W3CTestGhostFail("harness: player 1 did not leave");
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("player 1 left, " + IntToString(notices) + " lead notices, lead " + IntToString(W3CWorldAuthority()));
		if (notices > 0 && theGame.W3CPeerKnown(1))
			return W3CTestGhostFail("the lead notice came before 'Player 1 left the session'");
		if (notices > 1)
			return W3CTestGhostFail(IntToString(notices) + " lead notices after player 1 left");
		if (notices < 1)
			return false;
		if (W3CWorldAuthority() != 2)
			return W3CTestGhostFail("the lead notice but the lead is " + IntToString(W3CWorldAuthority()));
		LogChannel('W3C', "W3C-TEST-INFO handover to 2");
		LogChannel('W3C', "W3C-TEST-INFO stop orbiter");  // the harness kills the second fakeclient (player 2)
		w3cMobTestPhase = 3;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 3)  // (b) player 2 killed, then quiet while still announced: the third fakeclient joins
	{
		if (notices != 1)
			return W3CTestGhostFail(IntToString(notices) + " lead notices while player 2 was killed or quiet");
		if (w3cTestTime > 30.0)
			return W3CTestGhostFail("player 2 not quiet 30 s after it was killed");
		if (W3C_PeerSeq(2) != 0)
			return false;
		if (!theGame.W3CPeerKnown(2))
			return W3CTestGhostFail("player 2 already gone when the third peer was to start");
		LogChannel('W3C', "W3C-TEST-INFO player 2 quiet at " + FloatToStringPrec(w3cTestTime, 1) + " s");
		LogChannel('W3C', "W3C-TEST-INFO start third peer");
		w3cMobTestPhase = 4;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 4)  // player 2 quiet, then gone (W3CPeerGoneTime): the third peer (player 1) is here by then
	{
		if (w3cTestTime > 60.0)
			return W3CTestGhostFail("player 2 still announced 60 s after it was quiet");
		if (theGame.W3CPeerKnown(2))
		{
			if (notices != 1)
				return W3CTestGhostFail(IntToString(notices) + " lead notices while player 2 was quiet");
			return false;
		}
		if (!theGame.W3CPeerKnown(1))
			return W3CTestGhostFail("harness: the third peer was not announced before player 2 was gone");
		LogChannel('W3C', "W3C-TEST-INFO player 2 gone at " + FloatToStringPrec(w3cTestTime, 1) + " s");
		w3cMobTestPhase = 5;
		w3cTestTime = 0.0;
		return false;
	}
	if (notices > 2)
		return W3CTestGhostFail(IntToString(notices) + " lead notices after player 2 was gone");
	if (w3cTestTime > 5.0 && notices < 2)
		return W3CTestGhostFail("no lead notice 5 s after player 2 was gone");
	if (notices < 2 || w3cTestTime < 5.0)  // a late duplicate would show in the log the harness reads
		return false;
	if (W3CWorldAuthority() != 1)
		return W3CTestGhostFail("the lead is " + IntToString(W3CWorldAuthority()) + ", expected 1");
	LogChannel('W3C', "W3C-TEST PASS lead_handover");
	return true;
}

// mobhit_host (T134): we are the authority at the wolf pack, invulnerable; every 20 s we stand 3 m from a wolf of our
// pack (it roams 40-70 m from its spot, T132) and the orbiter's puppet keeps within 1 m of us: a wolf that faces us
// faces it and hits it as MOBHITs.
@addMethod(CR4Player)
function W3CTestMobHitHost2() : bool
{
	var wolf : CNewNPC;

	W3CTestHeal();
	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		Teleport(Vector(-110.9, 16.7, 5.4, 1.0));
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		return false;
	}
	if (w3cMobTestPhase == 2)  // 3 s for the plugin to send the last MOBHIT before we exit
	{
		if (w3cTestTime < 3.0)
			return false;
		LogChannel('W3C', "W3C-TEST PASS mobhit_host");
		return true;
	}
	wolf = W3CTestLiveHostMob();
	if (wolf && w3cTestTime > w3cMobTestNext + 20.0)
	{
		w3cMobTestNext = w3cTestTime;
		w3cMobHitTestDmg = W3CMobSwingDamage(wolf);
		Teleport(wolf.GetWorldPosition() + Vector(3.0, 0.0, 0.5, 0.0));
	}
	if (w3cMobHitMeSent >= 3)
	{
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime > 180.0)
		return W3CTestGhostFail(IntToString(w3cMobHitMeSent) + " MOBHITs sent in 180 s, a wolf's swing "
			+ FloatToStringPrec(w3cMobHitTestDmg, 1));
	return false;
}

@addField(CR4Player)
var w3cMobHitTestDmg : float;

@addField(CR4Player)
var w3cTestActFirstN : int;  // puppet_attack: puppet 2's action count and start time at its first action

@addField(CR4Player)
var w3cTestActFirstAt : float;

@addField(CR4Player)
var w3cTestActLastN : int;  // puppet_attack: the count and start time seen last tick, and the closest two starts

@addField(CR4Player)
var w3cTestActLastAt : float;

@addField(CR4Player)
var w3cTestActMinGap : float;

// mobhit_client (T134): the orbiter is the authority with the wolf pack; once its puppets are ours we can be hurt, and
// its MOBHIT of 300 must hurt us through our armour (the harness reads the health in the log). mobhit_client_ghoul: the
// same from a ghoul (T140: the puppet's own attack power must not scale it).
@addMethod(CR4Player)
function W3CTestMobHitMe() : bool
{
	W3CTestHeal();
	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);  // our own wolves may attack before the takeover
		Teleport(Vector(-110.9, 16.7, 5.4, 1.0));
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("no takeover in 120 s: " + W3CTestMobState());
		if (w3cMobOff.Size() == 0 || !w3cMobOff[0] || W3CTestMobUp() != 6 || W3CTestMobLocal(W3CTestMobEnc()) != 0)
			return false;
		SetImmortalityMode(AIM_None, AIC_Default);
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobHitMeTaken >= 1)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		LogChannel('W3C', "W3C-TEST PASS " + NameToString(theGame.W3CTestWorldScenario()));
		return true;
	}
	if (w3cTestTime > 150.0)
		return W3CTestGhostFail("no MOBHIT taken in 150 s (" + IntToString(w3cMobHitMeRefused) + " refused)");
	return false;
}

// mobhit_chase (T134b): we are the authority; we stand by a live wolf of our pack, the orbiter's puppet (player 2)
// circles that spot, then we step 25 m away: a wolf nearer the puppet than us is driven at it and hits it (MOBHITs).
@addMethod(CR4Player)
function W3CTestMobChase() : bool
{
	var wolf : CNewNPC;
	var d : float;

	W3CTestHeal();
	if (w3cMobTestPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		if (theGame.W3CTestWorldScenario() == 'mobhit_chase_ghoul')  // the nest's ghouls (template 2), the M4 exit
			Teleport(W3CTestNestPos() + Vector(12.0, 0.0, 1.0, 0.0));
		else
			Teleport(Vector(-110.9, 16.7, 5.4, 1.0));
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // by a live monster of our pack (a wolf roams 40-70 m from its spot, T132)
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("no wolf of our pack within 6 m in 120 s");
		if (w3cTestTime < w3cMobTestNext)
			return false;
		w3cMobTestNext = w3cTestTime + 5.0;
		if (theGame.W3CTestWorldScenario() == 'mobhit_chase_ghoul')
			wolf = W3CTestLiveHostMob(2);  // a ghoul of the nest, not a wolf
		else
			wolf = W3CTestLiveHostMob(1);
		if (!wolf)
			return false;
		d = VecDistance(wolf.GetWorldPosition(), GetWorldPosition());
		if (d > 6.0)
		{
			Teleport(wolf.GetWorldPosition() + Vector(3.0, 0.0, 0.5, 0.0));
			return false;
		}
		LogChannel('W3C', "W3C-TEST-INFO chase test by template " + IntToString(W3CMobCode(wolf)));
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");  // the orbiter circles where we stand now
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 2)  // the puppet is up: we step away
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("no puppet of the orbiter in 120 s");
		if (!theGame.GetEntityByTag(W3CPuppetTag(2)) || w3cTestTime < 5.0)
			return false;
		Teleport(GetWorldPosition() + Vector(25.0, 0.0, 1.0, 0.0));
		w3cMobTestPhase = 3;
		w3cTestTime = 0.0;
		w3cMobTestNext = (float)w3cMobHitMeSent;  // only MOBHITs after the step away count
		return false;
	}
	if (w3cMobTestPhase == 4)  // 3 s for the plugin to send the last MOBHIT before we exit
	{
		if (w3cTestTime < 3.0)
			return false;
		LogChannel('W3C', "W3C-TEST PASS " + NameToString(theGame.W3CTestWorldScenario()));
		return true;
	}
	if (w3cMobHitMeSent - (int)w3cMobTestNext >= 2 && w3cChaseNpc.Size() > 0)
	{
		w3cMobTestPhase = 4;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime > 120.0)
		return W3CTestGhostFail(IntToString(w3cMobHitMeSent) + " MOBHITs in 120 s after we stepped away, "
			+ IntToString(w3cChaseNpc.Size()) + " chasing");
	return false;
}

// The first live monster of the packs we host (live records only: past a slot's count are stale handles), of template
// `code` (0: any).
@addMethod(CR4Player)
function W3CTestLiveHostMob(optional code : int) : CNewNPC
{
	var slot : int;
	var k : int;

	for (slot = 0; slot < W3CMobSlots(); slot += 1)
		for (k = slot * W3CMobMax(); k < slot * W3CMobMax() + w3cMobHostCount[slot]; k += 1)
			if (w3cMobHostNpc[k] && w3cMobHostNpc[k].IsAlive() && w3cMobHostNpc[k].GetHealth() > 0.0
				&& (code == 0 || W3CMobCode(w3cMobHostNpc[k]) == code))
				return w3cMobHostNpc[k];
	return NULL;
}

// peer_health (T138): we stand at half health; the orbiter (player 2) sends 40 %: its puppet must show 40 %, and our
// STATEs carry our half (the harness reads them in fakeclient.log).
@addMethod(CR4Player)
function W3CTestPeerHealth() : bool
{
	if (w3cMobTestPhase == 0)
	{
		ForceSetStat(BCS_Vitality, GetStatMax(BCS_Vitality) * 0.5);
		LogChannel('W3C', "W3C-TEST-INFO health " + FloatToStringPrec(GetStat(BCS_Vitality), 1) + " of "
			+ FloatToStringPrec(GetStatMax(BCS_Vitality), 1));
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("the orbiter's puppet does not show 40 % in 120 s");
		if (w3cPuppetHealth.Size() < 3 || w3cPuppetHealth[2] != 40)
			return false;
		w3cMobTestPhase = 2;  // 5 s more of our STATEs for the harness
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 5.0)
		return false;
	LogChannel('W3C', "W3C-TEST PASS peer_health");
	return true;
}

// player_death (T139): in a session (the orbiter is player 2) we are killed: we must go down (no death screen), get up
// within 20 s at 30 % health with no menu open, and our STATEs must carry W3C_STATE_DOWN meanwhile (the harness).
@addMethod(CR4Player)
function W3CTestPlayerDeath() : bool
{
	var menu : bool;
	var alive : bool;
	var channels : array<EActorImmortalityChannel>;
	var pct : float;

	if (w3cMobTestPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // in the session, the mode on, 3 s more
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("no session or no down mode in 120 s");
		if (!theGame.GetEntityByTag(W3CPuppetTag(2)) || !w3cDownMode)
		{
			w3cMobTestNext = w3cTestTime;
			return false;
		}
		if (w3cTestTime - w3cMobTestNext < 3.0)
			return false;
		Kill('W3C test', false);
		LogChannel('W3C', "W3C-TEST-INFO killed");
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 2)  // down within 2 s
	{
		if (w3cDown)
		{
			w3cMobTestPhase = 3;
			w3cTestTime = 0.0;
		}
		else if (w3cTestTime > 2.0)
			return W3CTestGhostFail("not down 2 s after the kill, state " + NameToString(GetCurrentStateName()));
		return false;
	}
	if (w3cMobTestPhase == 3)  // up within 20 s
	{
		if (w3cDown)
		{
			if (w3cTestTime > 20.0)
				return W3CTestGhostFail("still down 20 s after the kill");
			return false;
		}
		pct = 100.0 * GetStat(BCS_Vitality) / GetStatMax(BCS_Vitality);
		menu = theGame.GetGuiManager().IsAnyMenu();
		alive = IsAlive();
		if (!alive || menu || pct < 28.0 || pct > 32.0)
			return W3CTestGhostFail("up but alive " + W3CTestBool(alive) + ", menu " + W3CTestBool(menu) + ", health "
				+ FloatToStringPrec(pct, 1) + " %");
		LogChannel('W3C', "W3C-TEST-INFO up after " + FloatToStringPrec(w3cTestTime, 1) + " s at "
			+ FloatToStringPrec(pct, 1) + " %");
		w3cMobTestPhase = 4;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 3.0)  // our STATEs after the getting up reach the orbiter
		return false;
	channels = GetImmortalityModeChannels(AIM_Unconscious);
	if (channels.Contains(AIC_Fistfight))
		return W3CTestGhostFail("the knock-out mode is on 3 s after getting up (a second death then must be vanilla's)");
	LogChannel('W3C', "W3C-TEST PASS player_death");
	return true;
}

// puppet_attack (T124, T141): the orbiter (player 2) sends an action every 0.1 s, the kind 1, 2, 3 in turn once a second:
// its puppet must start the latest at most once per 0.4 s and play 6 (the harness checks all three kinds played). Then our own: a sign cast as vanilla records it must go out
// in our STATEs (kind 2, the harness).
@addMethod(CR4Player)
function W3CTestPuppetAttack() : bool
{
	var seq : int;
	var n : int;
	var span : float;

	if (w3cMobTestPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("the orbiter's puppet did not play 6 actions in 120 s");
		if (w3cPuppetActionCount.Size() < 3 || w3cPuppetActionCount[2] < 1)
			return false;
		if (w3cTestActFirstN == 0 || w3cPuppetActionCount[2] < w3cTestActLastN)  // the first action, or a respawned puppet
		{
			w3cTestActFirstN = w3cPuppetActionCount[2];
			w3cTestActFirstAt = w3cPuppetActionAt[2];
			w3cTestActLastN = w3cTestActFirstN;
			w3cTestActLastAt = w3cTestActFirstAt;
			w3cTestActMinGap = 1000.0;
		}
		// T141: the orbiter acts every 0.1 s; its puppet starts the latest action once per gap, not each one. This tick
		// runs every frame: starts 0.4 s apart are seen one by one; several since the last tick share its interval.
		if (w3cPuppetActionCount[2] > w3cTestActLastN)
			w3cTestActMinGap = MinF(w3cTestActMinGap, (w3cPuppetActionAt[2] - w3cTestActLastAt)
				/ (float)(w3cPuppetActionCount[2] - w3cTestActLastN));
		w3cTestActLastN = w3cPuppetActionCount[2];
		w3cTestActLastAt = w3cPuppetActionAt[2];
		n = w3cPuppetActionCount[2] - w3cTestActFirstN;
		if (w3cPuppetActionPlayed[2] < 6 || n < 5)
			return false;
		span = w3cPuppetActionAt[2] - w3cTestActFirstAt;
		if (w3cTestActMinGap < W3CPuppetActionGap() - 0.01 || span < n * (W3CPuppetActionGap() - 0.01)
			|| span > n * W3CPuppetActionGap() * 2.0)
			return W3CTestGhostFail(IntToString(n) + " actions started in " + FloatToStringPrec(span, 2) + " s, the closest "
				+ FloatToStringPrec(w3cTestActMinGap, 2) + " s apart: not one per " + FloatToStringPrec(W3CPuppetActionGap(), 1) + " s");
		LogChannel('W3C', "W3C-TEST-INFO " + IntToString(n) + " actions started in " + FloatToStringPrec(span, 2) + " s, the closest "
			+ FloatToStringPrec(w3cTestActMinGap, 2) + " s apart");
		// vanilla's records as PerformCombatAction makes them (no real input in a scenario): a swing, a special attack's
		// press and release (one swing), an item use (counts where the bomb or bolt leaves, not here), then a sign
		seq = w3cActionSeq;
		SetCombatAction(EBAT_LightAttack);
		SetCombatAction(EBAT_SpecialAttack_Light);
		SetCombatAction(EBAT_SpecialAttack_Light);
		SetCombatAction(EBAT_ItemUse);
		if (w3cActionKind != 1 || w3cActionSeq != (seq + 2) % 256)
			return W3CTestGhostFail("a swing and a special attack are not 2 sword actions (counter +"
				+ IntToString((w3cActionSeq - seq + 256) % 256) + ")");
		SetCombatAction(EBAT_CastSign);
		SetCombatAction(EBAT_EMPTY);  // what vanilla sets when the action ends (r4Player.ws:13364)
		if (w3cActionKind != 2 || w3cActionSeq != (seq + 3) % 256)
			return W3CTestGhostFail("a sign cast is not our last action (kind " + IntToString(w3cActionKind) + ")");
		w3cMobTestPhase = 2;  // 5 s more of our STATEs for the harness
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 5.0)
		return false;
	LogChannel('W3C', "W3C-TEST PASS puppet_attack");
	return true;
}

// ---- M7 duels (T176b, docs/m7-design.md section 7; the harness checks the log, tools/test/ingame.sh check_duel) ----

@addField(CR4Player)
var w3cDuelTestAtt : EAIAttitude;  // the opponent's puppet's attitude before the duel (neutral)

@addField(CR4Player)
var w3cDuelTestEdges : int;  // duel_host: challenges from player 2 seen (a challenge is pending, then it is not)

@addField(CR4Player)
var w3cDuelTestSeen : bool;  // duel_host: a challenge from player 2 was pending at the last tick

@addField(CR4Player)
var w3cDuelTestDown : bool;  // we were knocked out after the duel's end

@addField(CR4Player)
var w3cDuelTestStep : int;  // duel_member: hits applied to us so far (0..4)

@addField(CR4Player)
var w3cDuelTestMissed : int;  // duel_sign_attack: simulated casts that missed and were cast again

@addField(CR4Player)
var w3cDuelTestAct : int;  // duel_sign_attack: our action counter before the real Igni

@addField(CR4Player)
var w3cDuelTestSeq : int;  // duel_attack: our action counter before the last swing; duel_sign_attack: refusals before the last cast

@addField(CR4Player)
var w3cDuelTestSwung : int;  // duel_attack: tries that swung (our action counter moved)

@addField(CR4Player)
var w3cDuelTestAimed : bool;  // duel_attack: placed in front of the puppet, the swing next

@addField(CR4Player)
var w3cDuelTestBlocked : int;  // duel_attack: placements skipped, a wall or fence between us and the puppet

@addField(CR4Player)
var w3cDuelTestSlow : int;  // duel_sign_attack: 0 no slowdown HIT yet, 1 it landed (slowdown seen), 2 it ended after 3 s

@addField(CR4Player)
var w3cDuelTestSlowAt : float;  // duel_sign_attack: w3cTestTime when the slowdown HIT was seen

// Our health in percent after `step` hits of duel_member's 9, 7, 5, 3 points left: 100, 90, 70, 50, 30.
function W3CTestDuelPct(step : int) : float
{
	if (step == 0)
		return 100.0;
	return 110.0 - 20.0 * (float)step;
}

// What a duel leaves behind once we are up and the settings are back: the start health, no no-save lock, the opponent's
// puppet as before the duel. "" when all of it holds, else what does not.
@addMethod(CR4Player)
function W3CTestDuelLeft(opp : int) : string
{
	var puppet : CNewNPC;

	if (theGame.W3CDuelLocked())
		return "the duel's no-save lock is still held";
	if (AbsF(GetStat(BCS_Vitality) - theGame.W3CDuelHealthAtStart()) > GetStatMax(BCS_Vitality) * 0.03)
		return "health " + FloatToStringPrec(GetStat(BCS_Vitality), 1) + " is not the start health "
			+ FloatToStringPrec(theGame.W3CDuelHealthAtStart(), 1);
	puppet = W3CDuelPuppet(opp);
	if (!puppet)
		return "the opponent's puppet is gone";
	if (GetAttitudeBetween(puppet, this) != w3cDuelTestAtt)
		return "the opponent's puppet is not neutral again";
	if (puppet.IsAttackableByPlayer())
		return "the opponent's puppet is still attackable after the duel";
	if (puppet.IsTargetableByPlayer())
		return "the opponent's puppet is still a target after the duel";
	return "";
}

// The opponent's puppet must be hostile while the duel runs: asked once, a second after the start.
@addMethod(CR4Player)
function W3CTestDuelHostile(opp : int) : string
{
	var puppet : CNewNPC;

	puppet = W3CDuelPuppet(opp);
	if (!puppet)
		return "the opponent's puppet is gone";
	if (GetAttitudeBetween(puppet, this) != AIA_Hostile)
		return "the opponent's puppet is not hostile in the duel";
	if (!puppet.IsAttackableByPlayer())
		return "the opponent's puppet is not attackable in the duel";
	if (!puppet.IsTargetableByPlayer())
		return "the opponent's puppet is not a target in the duel";
	return "";
}

// After a duel's knock-out: 0 waiting, 1 down and up again with everything back, 2 failed (the FAIL is logged).
// w3cTestTime counts from the duel's end.
@addMethod(CR4Player)
function W3CTestDuelUp(opp : int) : int
{
	var left : string;

	if (w3cDown)
		w3cDuelTestDown = true;
	if (!w3cDuelTestDown)
	{
		if (w3cTestTime > 10.0)
		{
			W3CTestGhostFail("not knocked out 10 s after the duel's end");
			return 2;
		}
		return 0;
	}
	if (w3cDown || !IsAlive())
	{
		if (w3cTestTime > 70.0)
		{
			W3CTestGhostFail("still down 70 s after the duel's end");
			return 2;
		}
		return 0;
	}
	left = W3CTestDuelLeft(opp);
	if (left != "")
	{
		W3CTestGhostFail("up again, but " + left);
		return 2;
	}
	LogChannel('W3C', "W3C-TEST-INFO duel up after " + FloatToStringPrec(w3cTestTime, 1) + " s at "
		+ FloatToStringPrec(100.0 * GetStat(BCS_Vitality) / GetStatMax(BCS_Vitality), 1) + " %");
	return 1;
}

// duel_host (T176b): we are player 1, the host and the referee; the orbiter (player 2) challenges us in four ways, the
// script accepts the third challenge, and the orbiter's hit claims (timed against its own swings, E = 0.25 s) take us
// from ten duel points to a knock-out. Everything it sends is judged by us (the harness reads the log). The orbiter's
// clock (--duel-at S, wall seconds from its first STATE; ~0.6 engine seconds per wall second here):
//    6 self-challenge (refused self)   10 challenge, 14 cancel   18 challenge, left unanswered (lapses after 30 s)
//   98 challenge: the script accepts at once (the duel starts at ~98 s)
//  102.1 .. 118.1 claims on the swings at 102, 104, 106 (sent 0.1 s BEFORE its STATE: held), 108, 110: accepted;
//  110.6 the counter of 110 again (no-swing); 112.6 a counter never seen (no-swing, after the hold's 0.5 s);
//  114.1, 116.1, 118.1 accepted; 129.1 a swing from 9 m away (--orbit-to 9 at 128 s, back to 2 at 131 s: reach);
//  142.1 accepted, 142.35 the next swing 0.25 s later (rate), 144.1 the tenth accepted hit: the duel ends, we are knocked out;
//  156.1 a claim after the end (no-duel). Refusals are logged for the first three, then 5 s of engine time apart: the
//  refused claims are 12 s or more apart.
@addMethod(CR4Player)
function W3CTestDuelHost() : bool
{
	var challenger : bool;
	var msg : string;
	var up : int;

	if (w3cMobTestPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // the first to join, and the orbiter's puppet is up
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("not player 1 with player 2's puppet in 120 s, id " + IntToString(W3C_PlayerId()));
		if (W3C_PlayerId() != 1 || !W3CPuppetUp(2))
			return false;
		w3cDuelTestAtt = GetAttitudeBetween(W3CDuelPuppet(2), this);
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 2)  // challenges from player 2: the first is cancelled, the second lapses, the third we accept
	{
		if (w3cTestTime > 300.0)
			return W3CTestGhostFail("only " + IntToString(w3cDuelTestEdges) + " challenges from player 2 in 300 s");
		challenger = theGame.W3CDuelChallenger() == 2;
		if (challenger && !w3cDuelTestSeen)
		{
			w3cDuelTestEdges += 1;
			LogChannel('W3C', "W3C-TEST-INFO duel challenge " + IntToString(w3cDuelTestEdges) + " from 2 at "
				+ FloatToStringPrec(w3cTestTime, 1) + " s");
		}
		w3cDuelTestSeen = challenger;
		if (!challenger || w3cDuelTestEdges < 3)
			return false;
		theGame.W3CDuelToggle();  // accepts it
		if (theGame.W3CDuelOpponent() != 2 || !theGame.W3CDuelLocked())
			return W3CTestGhostFail("the accept did not start the duel: opponent " + IntToString(theGame.W3CDuelOpponent())
				+ ", locked " + W3CTestBool(theGame.W3CDuelLocked()));
		if (theGame.W3CDuelPointsOf(1) != 10 || theGame.W3CDuelPointsOf(2) != 10)
			return W3CTestGhostFail("the host's table has " + IntToString(theGame.W3CDuelPointsOf(1)) + " and "
				+ IntToString(theGame.W3CDuelPointsOf(2)) + " points at the start, expected 10 each");
		w3cMobTestPhase = 3;
		w3cTestTime = 0.0;
		w3cMobTestTries = 0;
		return false;
	}
	if (w3cMobTestPhase == 3)  // the duel runs until the tenth hit
	{
		if (w3cMobTestTries == 0 && w3cTestTime >= 1.0)
		{
			msg = W3CTestDuelHostile(2);
			if (msg != "")
				return W3CTestGhostFail(msg);
			w3cMobTestTries = 1;
		}
		if (theGame.W3CDuelOpponent() == 2)
		{
			if (w3cTestTime > 300.0)
				return W3CTestGhostFail("the duel is still on 300 s after its start, points left " + IntToString(theGame.W3CDuelPointsOf(1)));
			return false;
		}
		LogChannel('W3C', "W3C-TEST-INFO duel over after " + FloatToStringPrec(w3cTestTime, 1) + " s");
		w3cMobTestPhase = 4;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 4)  // knocked out, up again with the start health
	{
		up = W3CTestDuelUp(2);
		if (up == 2)
			return true;
		if (up == 1)
		{
			w3cMobTestPhase = 5;
			w3cTestTime = 0.0;
		}
		return false;
	}
	// the orbiter's last claim, after the end, is the sixth refusal: self, two no-swing, reach, rate, no-duel
	if (theGame.w3cDuelRefused < 6)
	{
		if (w3cTestTime > 250.0)
			return W3CTestGhostFail(IntToString(theGame.w3cDuelRefused) + " refusals 250 s after getting up, expected 6");
		return false;
	}
	LogChannel('W3C', "W3C-TEST PASS duel_host");
	return true;
}

// duel_member (T176b): the orbiter is the host (player 1, EARLY); we are player 2. We challenge it with the toggle once
// its puppet is up, then it sends (its clock): 80 start, 86 / 92 / 98 / 104 a hit leaving 9 / 7 / 5 / 3 points, 112 the end
// (it wins, knockout). Our health must follow the points (10 % of the maximum each) and nothing else: the second
// fakeclient (player 3, started after our challenge) sends an op 7 naming player 1 every 6 s of its clock from 20 s on,
// which we must drop (the harness reads the refusals and the hits in the log). After the end we are knocked out, get up
// with the start health, and nothing is left (lock, puppet).
@addMethod(CR4Player)
function W3CTestDuelMember() : bool
{
	var pct : float;
	var msg : string;
	var up : int;

	if (w3cMobTestPhase == 0)  // joined under player 1 and its puppet is up: challenge it
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("not player 2 under authority 1 with its puppet in 120 s: id " + IntToString(W3C_PlayerId())
				+ ", authority " + IntToString(W3CWorldAuthority()));
		if (W3C_Status() != 2 || W3C_PlayerId() != 2 || W3CWorldAuthority() != 1 || !W3CPuppetUp(1))
			return false;
		if (theGame.W3CDuelOpponent() != 0 || theGame.w3cDuelRefused > 0)
			return W3CTestGhostFail("harness: the host's start came before our challenge (its clock is ahead), refusals "
				+ IntToString(theGame.w3cDuelRefused));
		w3cDuelTestAtt = GetAttitudeBetween(W3CDuelPuppet(1), this);
		theGame.W3CDuelToggle();
		if (theGame.W3CDuelTarget() != 1)
			return W3CTestGhostFail("the toggle did not challenge player 1, target " + IntToString(theGame.W3CDuelTarget()));
		LogChannel('W3C', "W3C-TEST-INFO start second peer");  // player 3, only now: the toggle picks the nearest player
		w3cMobTestPhase = 1;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 1)  // the host's start: full health, the no-save lock
	{
		if (w3cTestTime > 200.0)
			return W3CTestGhostFail("no start from the host in 200 s, our challenge target "
				+ IntToString(theGame.W3CDuelTarget()));
		if (theGame.W3CDuelOpponent() == 0 && theGame.W3CDuelTarget() == 0)
		{
			LogChannel('W3C', "W3C-TEST-INFO duel challenge again");  // ours lapsed locally
			theGame.W3CDuelToggle();
			return false;
		}
		if (theGame.W3CDuelOpponent() != 1)
			return false;
		if (!theGame.W3CDuelLocked())
			return W3CTestGhostFail("the duel started without the no-save lock");
		LogChannel('W3C', "W3C-TEST-INFO duel started at " + FloatToStringPrec(100.0 * GetStat(BCS_Vitality) / GetStatMax(BCS_Vitality), 1) + " %");
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		w3cMobTestTries = 0;
		return false;
	}
	if (w3cMobTestPhase == 2)  // the hits: our health on the steps, never anywhere else
	{
		if (w3cMobTestTries == 0 && w3cTestTime >= 1.0)
		{
			msg = W3CTestDuelHostile(1);
			if (msg != "")
				return W3CTestGhostFail(msg);
			w3cMobTestTries = 1;
		}
		if (theGame.W3CDuelOpponent() == 0)
		{
			if (w3cDuelTestStep != 4)
				return W3CTestGhostFail("the duel ended after " + IntToString(w3cDuelTestStep) + " of 4 hits");
			w3cMobTestPhase = 3;
			w3cTestTime = 0.0;
			return false;
		}
		if (w3cTestTime > 250.0)
			return W3CTestGhostFail("the duel is still on 250 s after its start, " + IntToString(w3cDuelTestStep) + " hits");
		pct = 100.0 * GetStat(BCS_Vitality) / GetStatMax(BCS_Vitality);
		if (AbsF(pct - W3CTestDuelPct(w3cDuelTestStep)) <= 4.0)
			return false;
		if (w3cDuelTestStep < 4 && AbsF(pct - W3CTestDuelPct(w3cDuelTestStep + 1)) <= 4.0)
		{
			w3cDuelTestStep += 1;
			LogChannel('W3C', "W3C-TEST-INFO duel hit " + IntToString(w3cDuelTestStep) + ": health " + FloatToStringPrec(pct, 1) + " %");
			return false;
		}
		return W3CTestGhostFail("health " + FloatToStringPrec(pct, 1) + " % after " + IntToString(w3cDuelTestStep)
			+ " hits is not " + FloatToStringPrec(W3CTestDuelPct(w3cDuelTestStep), 0) + " or the next step");
	}
	if (w3cMobTestPhase == 3)  // knocked out, up again with the start health
	{
		up = W3CTestDuelUp(1);
		if (up == 2)
			return true;
		if (up == 1)
		{
			w3cMobTestPhase = 4;
			w3cTestTime = 0.0;
		}
		return false;
	}
	// player 3's op 7 (8 of them over 60 s of its clock) were refused: at least three by now
	if (theGame.w3cDuelRefused < 3)
	{
		if (w3cTestTime > 150.0)
			return W3CTestGhostFail(IntToString(theGame.w3cDuelRefused) + " refusals 150 s after getting up (the second fakeclient's op 7), expected 3 or more");
		return false;
	}
	LogChannel('W3C', "W3C-TEST PASS duel_member");
	return true;
}

// duel_attack and duel_sign_attack: we are player 2 under the early orbiter (player 1). Phases 0 and 1: challenge it, wait
// for its start (the health at 60 % before it: the end must give it back). 0 waiting, 1 the duel started (phase 2, w3cTestTime
// from 0), 2 failed (the FAIL is logged).
@addMethod(CR4Player)
function W3CTestDuelGuest() : int
{
	if (w3cMobTestPhase == 0)  // joined under player 1 and its puppet is up
	{
		if (w3cTestTime > 120.0)
		{
			W3CTestGhostFail("not player 2 under authority 1 with its puppet in 120 s: id " + IntToString(W3C_PlayerId())
				+ ", authority " + IntToString(W3CWorldAuthority()));
			return 2;
		}
		if (W3C_Status() != 2 || W3C_PlayerId() != 2 || W3CWorldAuthority() != 1 || !W3CPuppetUp(1))
			return 0;
		if (theGame.W3CDuelOpponent() != 0 || theGame.w3cDuelRefused > 0)
		{
			W3CTestGhostFail("harness: the host's start came before our challenge (its clock is ahead), refusals "
				+ IntToString(theGame.w3cDuelRefused));
			return 2;
		}
		w3cDuelTestAtt = GetAttitudeBetween(W3CDuelPuppet(1), this);
		theGame.W3CDuelToggle();  // we challenge it: a start is taken only from a player we asked or who asked us
		if (theGame.W3CDuelTarget() != 1)
		{
			W3CTestGhostFail("the toggle did not challenge player 1, target " + IntToString(theGame.W3CDuelTarget()));
			return 2;
		}
		w3cMobTestPhase = 1;
		w3cTestTime = 0.0;
		return 0;
	}
	if (w3cTestTime > 250.0)
	{
		W3CTestGhostFail("no start from the host in 250 s");
		return 2;
	}
	if (theGame.W3CDuelOpponent() == 0 && theGame.W3CDuelTarget() == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO duel challenge again");  // ours lapsed locally
		theGame.W3CDuelToggle();
		return 0;
	}
	if (theGame.W3CDuelOpponent() != 1)
	{
		ForceSetStat(BCS_Vitality, GetStatMax(BCS_Vitality) * 0.6);
		return 0;
	}
	w3cMobTestPhase = 2;
	w3cTestTime = 0.0;
	return 1;
}

// duel_attack (T176b): the orbiter is the host (player 1, EARLY). Its clock: 80 start, 140 the end (no winner, `distance`).
// From the start we try up to ten swings, 2 s apart, at its puppet: teleported 1.4 m from it along our own heading,
// so that we face it, SetupCombatAction(EBAT_LightAttack, BS_Pressed); at least three must swing
// (the puppet is attackable in a duel, else vanilla AllowAttack refuses them all). Each swing that reaches is a
// claim to the orbiter (op 6 with our action counter; the harness compares the counters it got with ours). The end
// without a winner is no knock-out: health, lock and puppet back at once.
@addMethod(CR4Player)
function W3CTestDuelAttack() : bool
{
	var started : int;
	var puppet : CNewNPC;
	var pp : Vector;
	var mp : Vector;
	var msg : string;

	if (w3cMobTestPhase < 2)
	{
		started = W3CTestDuelGuest();
		if (started == 2)
			return true;
		if (started == 1)
		{
			w3cMobTestNext = 2.0;
			w3cMobTestTries = 0;
			w3cDuelTestSwung = 0;
			w3cDuelTestBlocked = 0;
			w3cDuelTestAimed = false;
		}
		return false;
	}
	if (w3cMobTestPhase == 2)  // up to ten tries 2 s apart, each judged at the next; five that swung are enough
	{
		if (theGame.W3CDuelOpponent() != 1)
			return W3CTestGhostFail("the duel ended after " + IntToString(w3cMobTestTries) + " tries");
		if (w3cTestTime < w3cMobTestNext)
			return false;
		if (w3cDuelTestAimed)  // placed: the swing, the frame after the teleport took
		{
			puppet = W3CDuelPuppet(1);
			if (!puppet)
				return W3CTestGhostFail("the host's puppet is gone");
			pp = puppet.GetWorldPosition();
			mp = GetWorldPosition();
			LogChannel('W3C', "W3C-TEST-INFO duel try " + IntToString(w3cMobTestTries) + " in state "
				+ NameToString(GetCurrentStateName()) + ", dist " + FloatToStringPrec(VecDistance2D(GetWorldPosition(),
				puppet.GetWorldPosition()), 2) + ", angle " + FloatToStringPrec(AbsF(AngleDistance(GetHeading(),
				VecHeading(puppet.GetWorldPosition() - GetWorldPosition()))), 1) + ", dz "
				+ FloatToStringPrec(pp.Z - mp.Z, 2) + ", line "
				+ W3CTestBool(W3CMobLineClear(GetWorldPosition(), puppet.GetWorldPosition())));
			w3cDuelTestAimed = false;
			w3cDuelTestSeq = w3cActionSeq;
			w3cMobTestNext = w3cTestTime + 1.5;
			SetupCombatAction(EBAT_LightAttack, BS_Pressed);
			return false;
		}
		// a try swings only when vanilla lets it (after a few swings the hostile puppet no longer holds the player in a
		// combat state, and a try from Exploration may only draw the fists): counted by our action counter
		if (w3cMobTestTries > 0 && w3cActionSeq != w3cDuelTestSeq)
		{
			w3cDuelTestSwung += 1;
			w3cDuelTestSeq = w3cActionSeq;  // counted once: a skipped placement comes back here
			LogChannel('W3C', "W3C-TEST-INFO duel swing " + IntToString(w3cDuelTestSwung) + " counter " + IntToString(w3cActionSeq));
		}
		if (w3cMobTestTries >= 10 || w3cDuelTestSwung >= 5)
		{
			if (w3cDuelTestSwung < 3)
				return W3CTestGhostFail("only " + IntToString(w3cDuelTestSwung) + " of " + IntToString(w3cMobTestTries)
					+ " tries swung");
			w3cMobTestPhase = 3;
			w3cTestTime = 0.0;
			return false;
		}
		puppet = W3CDuelPuppet(1);
		if (!puppet)
			return W3CTestGhostFail("the host's puppet is gone");
		// 1.4 m behind it along our own heading, so we face it: in a combat state the player keeps its heading through a
		// teleport (the rotation given is not taken), and the teleport takes a frame (T176b runs)
		pp = puppet.GetWorldPosition();
		mp = pp - VecFromHeading(GetHeading()) * 1.4;
		if (!W3CMobLineClear(mp, pp))  // a fence or a wall between (the fixture's spot is by a house): the swing would
		{                              // rightly claim nothing; wait for the orbiting puppet to come clear
			w3cDuelTestBlocked += 1;
			if (w3cDuelTestBlocked > 20)
				return W3CTestGhostFail("no clear line to the puppet in 20 s");
			w3cMobTestNext = w3cTestTime + 1.0;
			return false;
		}
		TeleportWithRotation(mp, GetWorldRotation());
		w3cDuelTestAimed = true;
		w3cMobTestTries += 1;
		w3cMobTestNext = w3cTestTime + 0.5;
		return false;
	}
	if (w3cMobTestPhase == 3)  // the host's end
	{
		if (theGame.W3CDuelOpponent() == 1)
		{
			if (w3cTestTime > 200.0)
				return W3CTestGhostFail("the host's end did not come in 200 s");
			return false;
		}
		w3cMobTestPhase = 4;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 1.0)  // the puppet's attitude changes a frame later
		return false;
	if (w3cDown || !IsAlive())
		return W3CTestGhostFail("knocked out by an end without a winner");
	msg = W3CTestDuelLeft(1);
	if (msg != "")
		return W3CTestGhostFail(msg);
	if (AbsF(GetStat(BCS_Vitality) - GetStatMax(BCS_Vitality) * 0.6) > GetStatMax(BCS_Vitality) * 0.03)
		return W3CTestGhostFail("health " + FloatToStringPrec(GetStat(BCS_Vitality), 1) + " is not the 60 % of the start");
	LogChannel('W3C', "W3C-TEST PASS duel_attack");
	return true;
}

// duel_referee (T176b): we are player 1, the host; two orbiters (players 2 and 3) duel. Player 2 challenges 3 (30 s of its
// clock), player 3 accepts (36 s of its clock), player 2 claims three hits on 3 (swings at 52, 54, 56 s), player 3 forfeits
// (70 s). We are not in it: no duel, no lock, no health change of ours; the host's table has them (points 7 for player 3
// after the claims, the duel gone after the forfeit). The harness reads the log and what each orbiter received.
@addMethod(CR4Player)
function W3CTestDuelReferee() : bool
{
	if (w3cMobTestPhase >= 2 && (theGame.W3CDuelOpponent() != 0 || theGame.W3CDuelLocked()))
		return W3CTestGhostFail("the referee is in the duel: opponent " + IntToString(theGame.W3CDuelOpponent()));
	if (w3cMobTestPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		LogChannel('W3C', "W3C-TEST-INFO start second peer");  // player 3, once the orbiter (player 2) orbits
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("players 2 and 3 are not both here in 120 s, id " + IntToString(W3C_PlayerId()));
		if (W3C_PlayerId() != 1 || W3C_PeerSeq(2) == 0 || W3C_PeerSeq(3) == 0)
			return false;
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 2)  // the duel of 2 and 3 starts
	{
		if (w3cTestTime > 200.0)
			return W3CTestGhostFail("no duel of players 2 and 3 in 200 s, the challenge of 2 is to "
				+ IntToString(theGame.W3CDuelHostChallenge(2)));
		if (theGame.W3CDuelHostWith(2) != 3)
			return false;
		LogChannel('W3C', "W3C-TEST-INFO duel of 2 and 3 started at " + FloatToStringPrec(w3cTestTime, 1) + " s");
		w3cMobTestPhase = 3;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 3)  // three hits on player 3
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("player 3 has " + IntToString(theGame.W3CDuelPointsOf(3)) + " points 120 s after the start, expected 7");
		if (theGame.W3CDuelPointsOf(3) != 7)
			return false;
		w3cMobTestPhase = 4;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 4)  // the forfeit
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("the duel of 2 and 3 is still on 120 s after the hits");
		if (theGame.W3CDuelHostWith(2) != 0)
			return false;
		w3cMobTestPhase = 5;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 3.0)  // a late duplicate would show in the log the harness reads
		return false;
	LogChannel('W3C', "W3C-TEST PASS duel_referee");
	return true;
}

// duel_sign_host: we are player 1, the host and the victim; the orbiter (player 2, --attack 2: a sign action every 0.25 s,
// action n at 0.25 n s with the counter n & 255) challenges us at 12 s, the script accepts, and its claims (0.1 s after the
// action they name, arg 3 = counter | sign * 256; ~0.6 engine seconds per wall second here) are:
//   40.1 a sword claim for a sign action (refused no-swing, after the hold)
//   44.1 Aard: accepted, 9 left, effect 5 (stagger) on us;   44.6 Igni, 0.5 s later: refused rate
//   50.1 Igni: accepted, 8 left, effect 2 (fire; stopped by the code after 2 s)
//   56.1 Igni from 9 m (--orbit-to 9 at 55 s, 2 at 58 s): refused reach
//   68.1 Yrden: accepted, 7 left, effect 6 (slowdown);   74.1 Axii: accepted, 6 left, effect 5 (stagger)
//   80 the orbiter forfeits: we win, no knock-out, the health back, no lock.
// duel_bomb_host runs the same function (points 6, one refusal): a kind 3 action every 0.25 s per --attack 0, claims in
// tools/test/ingame.sh. The harness reads the exact lines (tools/test/ingame.sh check_duel).
@addMethod(CR4Player)
function W3CTestDuelSignHost(points : int, refused : int, scenario : string) : bool
{
	var challenger : bool;
	var left : string;

	if (w3cMobTestPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // the first to join, and the orbiter's puppet is up
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("not player 1 with player 2's puppet in 120 s, id " + IntToString(W3C_PlayerId()));
		if (W3C_PlayerId() != 1 || !W3CPuppetUp(2))
			return false;
		w3cDuelTestAtt = GetAttitudeBetween(W3CDuelPuppet(2), this);
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 2)  // its challenge: accepted
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("no challenge from player 2 in 120 s");
		challenger = theGame.W3CDuelChallenger() == 2;
		if (!challenger)
			return false;
		theGame.W3CDuelToggle();
		if (theGame.W3CDuelOpponent() != 2 || !theGame.W3CDuelLocked())
			return W3CTestGhostFail("the accept did not start the duel: opponent " + IntToString(theGame.W3CDuelOpponent())
				+ ", locked " + W3CTestBool(theGame.W3CDuelLocked()));
		w3cMobTestPhase = 3;
		w3cTestTime = 0.0;
		w3cDuelTestStep = 0;
		return false;
	}
	if (w3cMobTestPhase == 3)  // the duel runs until the forfeit; 6 points left were seen (the fourth sign hit)
	{
		if (theGame.W3CDuelPointsOf(1) == points)
			w3cDuelTestStep = points;
		if (theGame.W3CDuelOpponent() == 2)
		{
			if (w3cTestTime > 200.0)
				return W3CTestGhostFail("the duel is still on 200 s after its start, points left " + IntToString(theGame.W3CDuelPointsOf(1)));
			return false;
		}
		if (w3cDuelTestStep != points)
			return W3CTestGhostFail("the duel ended without our having " + IntToString(points) + " points left");
		w3cMobTestPhase = 4;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 1.0)  // the puppet's attitude changes a frame later
		return false;
	if (w3cDown || !IsAlive())
		return W3CTestGhostFail("knocked out by a forfeit");
	left = W3CTestDuelLeft(2);
	if (left != "")
		return W3CTestGhostFail(left);
	if (theGame.w3cDuelRefused != refused)
		return W3CTestGhostFail(IntToString(theGame.w3cDuelRefused) + " refusals, expected " + IntToString(refused));
	LogChannel('W3C', "W3C-TEST PASS " + scenario);
	return true;
}

// The sign casts of duel_sign_attack: steps 0 the real Igni, then simulated: 1 Aard, 2 Aard alternate (sphere, the puppet
// behind us), 3 Igni, 4 Igni from 8 m (misses), 5 Yrden from 2 m (no cone: the puppet beside or behind us), 6 Yrden from
// 4 m (beyond the trap's range: misses), 7 Axii from 4 m facing, 8 Quen (claims nothing). The distance to the puppet we are placed at.
function W3CTestDuelSignDist(step : int) : float
{
	if (step == 1 || step == 6 || step == 7)
		return 4.0;
	if (step == 4)
		return 8.0;
	if (step == 5)
		return 2.0;
	return 3.0;
}

// Step 0 is cast as the input does (docs/re 4.3c: only the first cast of a run reaches OnSignCastPerformed); the others
// note the sign action as SetCombatAction does and call the hook itself.
@addMethod(CR4Player)
function W3CTestDuelCastSign(step : int) : void
{
	ForceSetStat(BCS_Stamina, GetStatMax(BCS_Stamina));
	if (step == 0)
	{
		GetWitcherPlayer().SetEquippedSign(ST_Igni);
		SetupCombatAction(EBAT_CastSign, BS_Pressed);
		return;
	}
	W3CActionNote(2);
	if (step == 1)
		GetWitcherPlayer().OnSignCastPerformed(ST_Aard, false);
	else if (step == 2)
		GetWitcherPlayer().OnSignCastPerformed(ST_Aard, true);
	else if (step == 5 || step == 6)
		GetWitcherPlayer().OnSignCastPerformed(ST_Yrden, false);
	else if (step == 7)
		GetWitcherPlayer().OnSignCastPerformed(ST_Axii, false);
	else if (step == 8)
		GetWitcherPlayer().OnSignCastPerformed(ST_Quen, false);
	else
		GetWitcherPlayer().OnSignCastPerformed(ST_Igni, false);
	if (step == 3)  // the fallback throw's second call of the same cast (docs/re 4.3c): no second claim
		GetWitcherPlayer().OnSignCastPerformed(ST_Igni, false);
}

// duel_sign_attack: the orbiter is the host (player 1, EARLY), as in duel_attack: 80 s its start, 120, 126 and 160 a HIT of
// 9, 8 and 7 points left with the effects 5, 2 and 6 (stagger, fire, slowdown), 190 the end (no winner, `distance`). From
// the start we cast, each 0.5 s after a teleport along our own heading to a distance from its puppet: 0 one real Igni at
// 3 m (it may not reach OnSignCastPerformed; INFO real igni: claimed, missed or none), then simulated 1 Aard at 4 m,
// 2 Aard alternate at 3 m beside or behind us, 3 Igni at 3 m, 4 Igni at 8 m (missed reach), 5 Yrden at 2 m beside or
// behind us (claim sign 3), 6 Yrden at 4 m (beyond the 2.70 m range: no claim), 7 Axii at 4 m (claim sign 4), 8 Quen (no
// claim). The harness compares the claims we sent with what the orbiter received, and reads the miss and the three
// effects in the log. W3CTestDuelSlowCheck, from any step, sees the slowdown HIT (the vitality falls to 70 %): the
// slowdown buff is on at once, off 3 s later (it lasts 2 s), the vitality is the HIT's 70 % in both.
// duel_sign_attack: the engine seconds since a duel effect of the stagger group (W3CMobEffectGroup 1) landed on us.
@addMethod(CR4Game)
function W3CTestDuelStaggerAge() : float
{
	var now : float;

	if (w3cDuelEffectAt[1] <= 0.0)
		return 1000.0;
	now = GetEngineTimeAsSeconds();
	return now - w3cDuelEffectAt[1];
}

// The HIT with effect 6 is the third of the run (70 % left). Returns a failure text, "" while all is as expected.
@addMethod(CR4Player)
function W3CTestDuelSlowCheck() : string
{
	var health : float;

	health = GetStat(BCS_Vitality) / GetStatMax(BCS_Vitality);
	if (w3cDuelTestSlow == 0 && health < 0.75)
	{
		if (AbsF(health - 0.7) > 0.03)
			return "health " + FloatToStringPrec(health * 100.0, 1) + " % after the slowdown HIT, expected 70";
		if (!HasBuff(EET_SlowdownFrost))
			return "no slowdown buff right after the HIT with effect 6";
		LogChannel('W3C', "W3C-TEST-INFO slowdown on, health " + FloatToStringPrec(health * 100.0, 1));
		w3cDuelTestSlow = 1;
		w3cDuelTestSlowAt = w3cTestTime;
	}
	else if (w3cDuelTestSlow == 1 && w3cTestTime - w3cDuelTestSlowAt >= 3.0)
	{
		if (HasBuff(EET_SlowdownFrost))
			return "the slowdown buff is still on 3 s after the HIT";
		if (AbsF(health - 0.7) > 0.03)
			return "health " + FloatToStringPrec(health * 100.0, 1) + " % 3 s after the slowdown HIT, expected 70";
		LogChannel('W3C', "W3C-TEST-INFO slowdown off, health " + FloatToStringPrec(health * 100.0, 1));
		w3cDuelTestSlow = 2;
	}
	return "";
}

@addMethod(CR4Player)
function W3CTestDuelSignAttack() : bool
{
	var started : int;
	var step : int;
	var puppet : CNewNPC;
	var pp : Vector;
	var mp : Vector;
	var dir : Vector;
	var side : Vector;
	var turn : int;
	var verdict : string;
	var msg : string;

	if (w3cMobTestPhase < 2)
	{
		started = W3CTestDuelGuest();
		if (started == 2)
			return true;
		if (started == 1)
		{
			w3cMobTestNext = 2.0;
			w3cMobTestTries = 0;
			w3cDuelTestBlocked = 0;
			w3cDuelTestAimed = false;
			w3cDuelTestMissed = 0;
			w3cDuelTestSlow = 0;
		}
		return false;
	}
	if (w3cMobTestPhase >= 2 && w3cMobTestPhase <= 5)
	{
		msg = W3CTestDuelSlowCheck();
		if (msg != "")
			return W3CTestGhostFail(msg);
	}
	if (w3cMobTestPhase == 2 || w3cMobTestPhase == 4)  // a step: placed, then cast 0.5 s later
	{
		if (theGame.W3CDuelOpponent() != 1)
			return W3CTestGhostFail("the duel ended after " + IntToString(w3cMobTestTries) + " casts");
		if (w3cTestTime < w3cMobTestNext)
			return false;
		if (theGame.W3CTestDuelStaggerAge() < 3.0)  // the host's Aard hit staggers us: it moves and turns us, place again
		{
			w3cDuelTestAimed = false;
			w3cMobTestNext = w3cTestTime + 0.5;
			return false;
		}
		step = w3cMobTestTries;
		if (w3cDuelTestAimed)
		{
			w3cDuelTestAimed = false;
			w3cDuelTestSeq = theGame.w3cDuelRefused;  // for the verdict on the real cast
			w3cDuelTestAct = w3cActionSeq;
			W3CTestDuelCastSign(step);
			w3cMobTestNext = w3cTestTime + 1.5;
			if (((step >= 1 && step <= 3) || step == 5 || step == 7) && theGame.w3cDuelRefused != w3cDuelTestSeq)  // the orbiting puppet moved out: again
			{
				w3cDuelTestMissed += 1;
				if (w3cDuelTestMissed > 5)
					return W3CTestGhostFail("step " + IntToString(step) + " missed 6 times");
				return false;
			}
			w3cMobTestTries += 1;
			if (step == 0)
			{
				w3cMobTestPhase = 3;
				w3cMobTestNext = w3cTestTime + 2.5;
			}
			else if (step == 8)
				w3cMobTestPhase = 5;
			return false;
		}
		puppet = W3CDuelPuppet(1);
		if (!puppet)
			return W3CTestGhostFail("the host's puppet is gone");
		pp = puppet.GetWorldPosition();
		// The player keeps its heading (a teleport with a new rotation missed by 32-38 degrees of facing). Steps 0, 1 and 3
		// stand on the heading line in front of the puppet (so do 7 and 8); the Aard sphere (2) and the Yrden (5) stand beside
		// or before it (facing is not checked), the misses (4, 6) anywhere around it (reach is checked first). A wall: the next
		// side on the next try.
		dir = VecFromHeading(GetHeading());
		side = Vector(0.0 - dir.Y, dir.X, 0.0);
		turn = w3cDuelTestBlocked % 4;
		if (step == 2 || step == 5)
		{
			if (turn == 0 || turn == 3)
				dir = side;
			else if (turn == 1)
				dir = side * -1.0;
			else
				dir = dir * -1.0;
		}
		else if (step == 4 || step == 6)
		{
			if (turn == 1)
				dir = dir * -1.0;
			else if (turn == 2)
				dir = side;
			else if (turn == 3)
				dir = side * -1.0;
		}
		mp = pp - dir * W3CTestDuelSignDist(step);
		if (!W3CMobLineClear(mp, pp))  // a wall or fence between: wait for the orbiting puppet to come clear
		{
			w3cDuelTestBlocked += 1;
			if (w3cDuelTestBlocked > 20)
				return W3CTestGhostFail("no clear line to the puppet in 20 s");
			w3cMobTestNext = w3cTestTime + 1.0;
			return false;
		}
		TeleportWithRotation(mp, GetWorldRotation());
		w3cDuelTestBlocked = 0;
		w3cDuelTestAimed = true;
		w3cMobTestNext = w3cTestTime + 0.5;
		return false;
	}
	if (w3cMobTestPhase == 3)  // the real cast: did its hook run (the pending counter is taken) and claim?
	{
		if (w3cTestTime < w3cMobTestNext)
			return false;
		if (w3cSignPending != 0 || w3cActionSeq == w3cDuelTestAct)  // not cast, or never pressed
			verdict = "none";
		else if (theGame.w3cDuelRefused != w3cDuelTestSeq)
			verdict = "missed";
		else
			verdict = "claimed";
		LogChannel('W3C', "W3C-TEST-INFO real igni: " + verdict);
		w3cMobTestPhase = 4;
		return false;
	}
	if (w3cMobTestPhase == 5)  // the host's end
	{
		if (theGame.W3CDuelOpponent() == 1)
		{
			if (w3cTestTime > 200.0)
				return W3CTestGhostFail("the host's end did not come in 200 s");
			return false;
		}
		w3cMobTestPhase = 6;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 1.0)  // the puppet's attitude changes a frame later
		return false;
	if (w3cDown || !IsAlive())
		return W3CTestGhostFail("knocked out by an end without a winner");
	msg = W3CTestDuelLeft(1);
	if (msg != "")
		return W3CTestGhostFail(msg);
	if (AbsF(GetStat(BCS_Vitality) - GetStatMax(BCS_Vitality) * 0.6) > GetStatMax(BCS_Vitality) * 0.03)
		return W3CTestGhostFail("health " + FloatToStringPrec(GetStat(BCS_Vitality), 1) + " is not the 60 % of the start");
	if (w3cDuelTestSlow != 2)
		return W3CTestGhostFail("the slowdown HIT was not seen and ended (state " + IntToString(w3cDuelTestSlow) + ")");
	if (IsEffectActive('critical_burning'))  // the Igni hit's fire stops after 2 s and with the duel
		return W3CTestGhostFail("the fire of the Igni hit still shows");
	LogChannel('W3C', "W3C-TEST PASS duel_sign_attack");
	return true;
}

// duel_bomb_attack: the orbiter is the host (player 1, EARLY): 80 s its start, 140 the end (no winner). From the start we
// throw, the spike's way (docs/re 4.3e): 6 m from its puppet along our own heading, 0.5 s to settle, equip and select the
// bomb, press, release 0.7 s later, the verdict 4.5 s after the release. Step 0 a Grapeshot, thrown again until its blast
// claimed (pending taken; a miss is a refusal; at most 6 throws), step 1 a Dancing Star, once (the puppet orbits: it may
// miss). INFO bomb <step> <claimed|missed|none>. The harness reads the claims and the orbiter's EVENTs.
@addMethod(CR4Player)
function W3CTestDuelBombAttack() : bool
{
	var started : int;
	var step : int;
	var ids : array<SItemUniqueId>;
	var puppet : CNewNPC;
	var pp : Vector;
	var mp : Vector;
	var verdict : string;
	var msg : string;
	var bomb : name;

	if (w3cMobTestPhase < 2)
	{
		started = W3CTestDuelGuest();
		if (started == 2)
			return true;
		if (started == 1)
		{
			w3cMobTestNext = 2.0;
			w3cMobTestTries = 0;
			w3cDuelTestBlocked = 0;
			w3cDuelTestMissed = 0;
		}
		return false;
	}
	step = w3cMobTestTries;
	if (w3cMobTestPhase >= 2 && w3cMobTestPhase <= 5)
	{
		if (theGame.W3CDuelOpponent() != 1)
			return W3CTestGhostFail("the duel ended in step " + IntToString(step));
		if (w3cTestTime < w3cMobTestNext)
			return false;
	}
	if (w3cMobTestPhase == 2)  // placed
	{
		puppet = W3CDuelPuppet(1);
		if (!puppet)
			return W3CTestGhostFail("the host's puppet is gone");
		pp = puppet.GetWorldPosition();
		mp = pp - VecFromHeading(GetHeading()) * 6.0;
		if (!W3CMobLineClear(mp, pp))  // a wall or fence between: wait for the orbiting puppet to come clear
		{
			w3cDuelTestBlocked += 1;
			if (w3cDuelTestBlocked > 20)
				return W3CTestGhostFail("no clear line to the puppet in 20 s");
			w3cMobTestNext = w3cTestTime + 1.0;
			return false;
		}
		TeleportWithRotation(mp, GetWorldRotation());
		w3cDuelTestBlocked = 0;
		w3cMobTestNext = w3cTestTime + 0.5;
		w3cMobTestPhase = 3;
		return false;
	}
	if (w3cMobTestPhase == 3)  // equip, select, press
	{
		ForceSetStat(BCS_Stamina, GetStatMax(BCS_Stamina));
		if (step == 0)
			bomb = 'Grapeshot 1';
		else
			bomb = 'Dancing Star 1';
		ids = GetInventory().GetItemsByName(bomb);  // a retry throws the one added before, refilled
		if (ids.Size() == 0)
			ids = GetInventory().AddAnItem(bomb, 1);
		if (ids.Size() == 0)
			return W3CTestGhostFail("harness: no " + NameToString(bomb));
		GetInventory().SingletonItemSetAmmo(ids[0], GetInventory().SingletonItemGetMaxAmmo(ids[0]));  // inventoryComponent.ws:3612, 3784
		GetWitcherPlayer().EquipItem(ids[0], EES_Petard1);
		GetWitcherPlayer().SelectQuickslotItem(EES_Petard1);
		w3cDuelTestSeq = theGame.w3cDuelRefused;
		w3cDuelTestAct = w3cActionSeq;
		SetupCombatAction(EBAT_ItemUse, BS_Pressed);
		w3cMobTestNext = w3cTestTime + 0.7;
		w3cMobTestPhase = 4;
		return false;
	}
	if (w3cMobTestPhase == 4)  // release
	{
		SetupCombatAction(EBAT_ItemUse, BS_Released);
		w3cMobTestNext = w3cTestTime + 4.5;
		w3cMobTestPhase = 5;
		return false;
	}
	if (w3cMobTestPhase == 5)  // the verdict
	{
		if (w3cActionSeq == w3cDuelTestAct)  // never thrown
			verdict = "none";
		else if (w3cActionSeq != (w3cDuelTestAct + 1) % 256)  // one throw is one action (BombThrowRelease, w3c_action.ws)
			return W3CTestGhostFail("a throw noted " + IntToString((w3cActionSeq - w3cDuelTestAct + 256) % 256) + " actions");
		else if (w3cBombPending != 0 || theGame.w3cDuelRefused != w3cDuelTestSeq)  // no blast, or one that missed
			verdict = "missed";
		else
			verdict = "claimed";
		LogChannel('W3C', "W3C-TEST-INFO bomb " + IntToString(step) + " " + verdict);
		w3cMobTestNext = w3cTestTime + 0.5;
		w3cMobTestPhase = 2;
		if (step == 0 && verdict != "claimed")
		{
			w3cDuelTestMissed += 1;
			if (w3cDuelTestMissed > 5)
				return W3CTestGhostFail("the Grapeshot did not claim in 6 throws");
			return false;
		}
		w3cMobTestTries += 1;
		if (step == 1)
			w3cMobTestPhase = 6;
		return false;
	}
	if (w3cMobTestPhase == 6)  // the host's end
	{
		if (theGame.W3CDuelOpponent() == 1)
		{
			if (w3cTestTime > 200.0)
				return W3CTestGhostFail("the host's end did not come in 200 s");
			return false;
		}
		w3cMobTestPhase = 7;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 1.0)  // the puppet's attitude changes a frame later
		return false;
	if (w3cDown || !IsAlive())
		return W3CTestGhostFail("knocked out by an end without a winner");
	msg = W3CTestDuelLeft(1);
	if (msg != "")
		return W3CTestGhostFail(msg);
	LogChannel('W3C', "W3C-TEST PASS duel_bomb_attack");
	return true;
}

// duel_bolt_attack: the orbiter is the host (player 1, EARLY): 80 s its start, 200 the end (no winner). From the start we
// shoot its puppet (docs/re 4.3f: a scripted shot hit 1 of 10): placed 4 m from where the puppet will be in 1 s (its
// velocity, w3cPuppetVel), on the line from there to us and facing it, 0.5 s to settle, equip the crossbow, select it,
// aim, press, release 0.5 s later, the verdict 3.5 s after the release. Again until a bolt claimed (pending taken; a
// miss calls nothing, so the pending stays; at most 10 shots). INFO bolt <step> <claimed|missed|none>. One shot is one
// action. The harness reads the claims and the orbiter's EVENTs.
@addMethod(CR4Player)
function W3CTestDuelBoltAttack() : bool
{
	var started : int;
	var step : int;
	var ids : array<SItemUniqueId>;
	var puppet : CNewNPC;
	var pp : Vector;
	var dir : Vector;
	var verdict : string;
	var msg : string;

	if (w3cMobTestPhase < 2)
	{
		started = W3CTestDuelGuest();
		if (started == 2)
			return true;
		if (started == 1)
		{
			w3cMobTestNext = 2.0;
			w3cMobTestTries = 0;
			w3cDuelTestBlocked = 0;
		}
		return false;
	}
	step = w3cMobTestTries;
	if (w3cMobTestPhase >= 2 && w3cMobTestPhase <= 5)
	{
		if (theGame.W3CDuelOpponent() != 1)
			return W3CTestGhostFail("the duel ended in step " + IntToString(step));
		if (w3cTestTime < w3cMobTestNext)
			return false;
	}
	if (w3cMobTestPhase == 2)  // placed
	{
		puppet = W3CDuelPuppet(1);
		if (!puppet)
			return W3CTestGhostFail("the host's puppet is gone");
		pp = puppet.GetWorldPosition() + w3cPuppetVel[1] * 1.0;  // where it is when the bolt leaves
		dir = VecNormalize2D(GetWorldPosition() - pp);
		if (!W3CMobLineClear(pp + dir * 4.0, pp))  // a wall or fence between: wait for the orbiting puppet to come clear
		{
			w3cDuelTestBlocked += 1;
			if (w3cDuelTestBlocked > 20)
				return W3CTestGhostFail("no clear line to the puppet in 20 s");
			w3cMobTestNext = w3cTestTime + 1.0;
			return false;
		}
		TeleportWithRotation(pp + dir * 4.0, VecToRotation(Vector(-dir.X, -dir.Y, 0.0, 0.0)));
		w3cDuelTestBlocked = 0;
		w3cMobTestNext = w3cTestTime + 0.5;
		w3cMobTestPhase = 3;
		return false;
	}
	if (w3cMobTestPhase == 3)  // equip, select, aim, press
	{
		ids = GetInventory().GetItemsByName('Crossbow 1');
		if (ids.Size() == 0)
		{
			ids = GetInventory().AddAnItem('Crossbow 1', 1);
			if (ids.Size() == 0)
				return W3CTestGhostFail("harness: no Crossbow 1");
		}
		GetWitcherPlayer().EquipItem(ids[0]);  // a bolt comes with it (playerWitcher.ws EquipItem)
		GetWitcherPlayer().SelectQuickslotItem(EES_RangedWeapon);
		SetIsAimingCrossbow(true);
		w3cDuelTestAct = w3cActionSeq;
		SetupCombatAction(EBAT_ItemUse, BS_Pressed);
		w3cMobTestNext = w3cTestTime + 0.5;
		w3cMobTestPhase = 4;
		return false;
	}
	if (w3cMobTestPhase == 4)  // release
	{
		SetupCombatAction(EBAT_ItemUse, BS_Released);
		w3cMobTestNext = w3cTestTime + 3.5;
		w3cMobTestPhase = 5;
		return false;
	}
	if (w3cMobTestPhase == 5)  // the verdict
	{
		SetIsAimingCrossbow(false);
		if (w3cActionSeq == w3cDuelTestAct)  // never shot
			verdict = "none";
		else if (w3cActionSeq != (w3cDuelTestAct + 1) % 256)  // one shot is one action (OnWeaponShootStart, w3c_action.ws)
			return W3CTestGhostFail("a shot noted " + IntToString((w3cActionSeq - w3cDuelTestAct + 256) % 256) + " actions");
		else if (w3cBoltPending != 0)  // no hit on the puppet
			verdict = "missed";
		else
			verdict = "claimed";
		LogChannel('W3C', "W3C-TEST-INFO bolt " + IntToString(step) + " " + verdict);
		w3cMobTestTries += 1;
		w3cMobTestNext = w3cTestTime + 0.5;
		w3cMobTestPhase = 2;
		if (verdict == "claimed")
			w3cMobTestPhase = 6;
		else if (w3cMobTestTries >= 10)
			return W3CTestGhostFail("no bolt claimed in 10 shots");
		return false;
	}
	if (w3cMobTestPhase == 6)  // the host's end
	{
		if (theGame.W3CDuelOpponent() == 1)
		{
			if (w3cTestTime > 250.0)
				return W3CTestGhostFail("the host's end did not come in 250 s");
			return false;
		}
		w3cMobTestPhase = 7;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 1.0)  // the puppet's attitude changes a frame later
		return false;
	if (w3cDown || !IsAlive())
		return W3CTestGhostFail("knocked out by an end without a winner");
	msg = W3CTestDuelLeft(1);
	if (msg != "")
		return W3CTestGhostFail(msg);
	LogChannel('W3C', "W3C-TEST PASS duel_bolt_attack");
	return true;
}

// A known purse for the gold scenarios (CPlayer GetMoney, AddMoney, RemoveMoney: game/player/player.ws:2141-2154).
@addMethod(CR4Player)
function W3CTestGoldPurse(crowns : int) : void
{
	if (GetMoney() > 0)
		RemoveMoney(GetMoney());
	AddMoney(crowns);
}

// gold_give (T197): we are player 1, the orbiter (player 2, 2 m away, --event-loss 30) is within the 10 m. Its clock
// (--gold-at, --leave-at: wall seconds from its first STATE, which is a second or so before its puppet is up here):
//   20 GOT for id 1 (100)    45 LEAVE
// Ours: once its puppet is up the purse is 1000 and we give 100 (id 1: 900 left, the lock held). GOT at 20 s ends it
// (900 still). We give 200 (id 2: 700), a third give while it is pending is refused (nothing taken, no new id). The
// orbiter never answers and leaves at 45 s: 30 s after its LEAVE (a full 30 s of engine time, so at least 30 s after the
// give) the 200 come back (900, "refunded gone"). The harness reads the gold lines and what the orbiter received.
@addMethod(CR4Player)
function W3CTestGoldGive() : bool
{
	var g : W3CGift;

	g = theGame.W3CGoldGift();
	if (w3cMobTestPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // the first to join, and the orbiter's puppet is up
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("not player 1 with player 2's puppet in 120 s, id " + IntToString(W3C_PlayerId()));
		if (W3C_PlayerId() != 1 || !W3CPuppetUp(2))
			return false;
		W3CTestGoldPurse(1000);
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 2)  // give 100 (again each tick until the plugin queues it)
	{
		theGame.W3CGoldGive(100);
		if (g.to == 0)
		{
			if (w3cTestTime > 30.0)
				return W3CTestGhostFail("no give of 100 to player 2 in 30 s, money " + IntToString(GetMoney()));
			return false;
		}
		if (g.to != 2 || g.id != 1 || theGame.w3cGoldSum != 100 || GetMoney() != 900)
			return W3CTestGhostFail("the give: to " + IntToString(g.to) + " id " + IntToString(g.id)
				+ " sum " + IntToString(theGame.w3cGoldSum) + " money " + IntToString(GetMoney()) + ", expected 2 1 100 900");
		w3cMobTestPhase = 3;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 3)  // the orbiter's GOT ends it
	{
		if (g.to != 0)
		{
			if (w3cTestTime > 90.0)
				return W3CTestGhostFail("no GOT in 90 s, money " + IntToString(GetMoney()));
			return false;
		}
		if (GetMoney() != 900)
			return W3CTestGhostFail("money " + IntToString(GetMoney()) + " after the GOT, expected 900");
		theGame.W3CGoldGive(200);
		if (g.to != 2 || g.id != 2 || theGame.w3cGoldSum != 200 || GetMoney() != 700)
			return W3CTestGhostFail("the second give: to " + IntToString(g.to) + " id " + IntToString(g.id)
				+ " sum " + IntToString(theGame.w3cGoldSum) + " money " + IntToString(GetMoney()) + ", expected 2 2 200 700");
		theGame.W3CGoldGive(50);  // refused: one pending give
		if (g.to != 2 || g.id != 2 || theGame.w3cGoldSum != 200 || g.nextId != 2
			|| GetMoney() != 700)
			return W3CTestGhostFail("the third give was not refused: id " + IntToString(g.id) + " next "
				+ IntToString(g.nextId) + " money " + IntToString(GetMoney()) + ", expected 2 2 700");
		w3cMobTestPhase = 4;
		w3cTestTime = 0.0;
		return false;
	}
	// the orbiter leaves at 45 s of its clock; the refund is 30 s of engine time after the LEAVE
	if (g.to != 0)
	{
		if (w3cTestTime > 200.0)
			return W3CTestGhostFail("no refund in 200 s, money " + IntToString(GetMoney()));
		if (GetMoney() != 700)
			return W3CTestGhostFail("money " + IntToString(GetMoney()) + " while the give is pending, expected 700");
		return false;
	}
	if (w3cTestTime < 30.0)
		return W3CTestGhostFail("the give ended after " + FloatToStringPrec(w3cTestTime, 1) + " s, before the 30 s of absence");
	if (GetMoney() != 900)
		return W3CTestGhostFail("money " + IntToString(GetMoney()) + " after the refund, expected 900");
	LogChannel('W3C', "W3C-TEST PASS gold_give");
	return true;
}

// gold_receive (T198): we are player 1, the orbiter (player 2, --event-loss 30) sends (its clock): 15 GIVE id 7 (250),
// 20 a GOT for id 99 (10, stray: we gave nothing), 30 GIVE id 8 (50). Once its puppet is up (about 2 s) the purse is
// 1000; the 250 and the 50 each arrive once, the purse is 1300 and stays so for 10 more seconds. The harness reads the
// gold lines (each gift taken once, the stray ignored) and the GOTs the orbiter received (one for 7, one for 8).
@addMethod(CR4Player)
function W3CTestGoldReceive() : bool
{
	var money : int;

	money = GetMoney();
	if (w3cMobTestPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // the first to join, and the orbiter's puppet is up
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("not player 1 with player 2's puppet in 120 s, id " + IntToString(W3C_PlayerId()));
		if (W3C_PlayerId() != 1 || !W3CPuppetUp(2))
			return false;
		W3CTestGoldPurse(1000);
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (money != 1000 && money != 1250 && money != 1300)
		return W3CTestGhostFail("money " + IntToString(money) + ", expected 1000, 1250 or 1300");
	if (w3cMobTestPhase == 2)  // both gifts
	{
		if (money == 1300)
		{
			w3cMobTestPhase = 3;
			w3cTestTime = 0.0;
		}
		else if (w3cTestTime > 150.0)
			return W3CTestGhostFail("money " + IntToString(money) + " 150 s after the purse, expected 1300");
		return false;
	}
	if (money != 1300)
		return W3CTestGhostFail("money " + IntToString(money) + " after both gifts, expected 1300");
	if (w3cTestTime < 10.0)
		return false;
	LogChannel('W3C', "W3C-TEST PASS gold_receive");
	return true;
}

// ---- M12 trade (T267) ----
// The drop driven through the inventory menu (item_give): armed by the scenario, done in the menu's OnConfigUI (menus
// pause the timers, so the scenario cannot act while one is open), which then closes the menu.
@addField(CR4Game)
var w3cTestDropId : SItemUniqueId;

@addField(CR4Game)
var w3cTestDropStep : int;  // 0 off, 1 armed, 2 DropItem returned true, 3 it returned false

@addMethod(CR4Game)
function W3CTestDropArm(item : SItemUniqueId) : void
{
	w3cTestDropId = item;
	w3cTestDropStep = 1;
}

@addMethod(CR4Game)
function W3CTestDropItem() : SItemUniqueId
{
	return w3cTestDropId;
}

@addMethod(CR4Game)
function W3CTestDropState() : int
{
	return w3cTestDropStep;
}

@addMethod(CR4Game)
function W3CTestDropDone(given : bool) : void
{
	w3cTestDropStep = 3;
	if (given)
		w3cTestDropStep = 2;
}

@wrapMethod(CR4InventoryMenu)
function OnConfigUI()
{
	var given : bool;

	wrappedMethod();
	if (theGame.W3CTestDropState() == 1)
	{
		LogChannel('W3C', "W3C-TEST-INFO inventory open, dropping");
		given = DropItem(theGame.W3CTestDropItem(), 1);
		theGame.W3CTestDropDone(given);
		GetRootMenu().CloseMenu();
	}
}

// The item's crafted abilities as "name:count," (w3c_item.ws W3CItemCrafted), for comparing two items.
function W3CTestCrafted(id : SItemUniqueId) : string
{
	var names : array<name>;
	var counts : array<int>;
	var i : int;
	var s : string;

	W3CItemCrafted(thePlayer.inv, id, names, counts);
	for (i = 0; i < names.Size(); i += 1)
		s += NameToString(names[i]) + ":" + IntToString(counts[i]) + ",";
	return s;
}

// An item named n with these crafted abilities, level (0 = any) and durability (percent + 1 as the wire, 0 = any).
function W3CTestFindItem(n : name, crafted : string, level : int, dur : int) : bool
{
	var ids : array<SItemUniqueId>;
	var i : int;

	ids = thePlayer.inv.GetItemsByName(n);
	for (i = 0; i < ids.Size(); i += 1)
	{
		if (W3CTestCrafted(ids[i]) == crafted && (level == 0 || thePlayer.inv.GetItemLevel(ids[i]) == level)
			&& (dur == 0 || W3CItemDurability(thePlayer.inv, ids[i]) == dur))
			return true;
	}
	return false;
}

// item_receive: no GOT or BACK to `id` before a time far ahead, as after a send into its full window (w3c_item.ws).
@addMethod(CR4Game)
function W3CTestItemHold(id : int) : void
{
	W3CItemGift();
	w3cItemRetryAt[id] = GetEngineTimeAsSeconds() + 100000.0;
	LogChannel('W3C', "W3C-TEST-INFO item answers to " + IntToString(id) + " held");
}

@addField(CR4Player)
var w3cTestItemS : SItemUniqueId;

@addField(CR4Player)
var w3cTestItemT : SItemUniqueId;

@addField(CR4Player)
var w3cTestItemSpirit : SItemUniqueId;

@addField(CR4Player)
var w3cTestItemCrafted : string;

@addField(CR4Player)
var w3cTestItemLevel : int;

@addField(CR4Player)
var w3cTestItemCount : int;

@addField(CR4Player)
var w3cTestItemSwords : int;

// item_give: we are player 1, the orbiter (player 2, 2 m away, --event-loss 30) answers (its clock): 25 GOT id 1, 35 BACK
// id 2 (3), 50 LEAVE. Ours, once its puppet is up: the equipped steel sword and a potion are refused; with Drop gives on,
// the inventory menu's own drop gives a new 'Short sword 1' S (id 1, its crafted abilities as PARTs); GOT ends it. Then
// 3 of 5 'Dwarven spirit' (id 2): BACK gives them back (5 again). Then sword T at 70 % (id 3): the orbiter leaves, 30 s
// later T comes back rebuilt (same crafted abilities, level, 70 %). The harness reads the item lines and the GIVEs the
// orbiter received.
@addMethod(CR4Player)
function W3CTestItemGive() : bool
{
	var g : W3CGift;
	var ids : array<SItemUniqueId>;
	var sword : SItemUniqueId;
	var w : CInGameConfigWrapper;

	g = theGame.W3CItemGift();
	w = theGame.GetInGameConfigWrapper();
	if (w3cMobTestPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)  // the first to join, the orbiter's puppet up (a giver needs no backup)
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("not player 1 with player 2's puppet in 120 s, id " + IntToString(W3C_PlayerId()));
		if (W3C_PlayerId() != 1 || !W3CPuppetUp(2))
			return false;
		GetWitcherPlayer().GetItemEquippedOnSlot(EES_SteelSword, sword);
		if (theGame.W3CItemGive(sword, 1))
			return W3CTestGhostFail("the equipped steel sword was given");
		ids = inv.AddAnItem('Swallow 1', 1);
		if (theGame.W3CItemGive(ids[0], 1))
			return W3CTestGhostFail("a potion was given");
		ids = inv.AddAnItem('Short sword 1', 1);
		w3cTestItemS = ids[0];
		LogChannel('W3C', "W3C-TEST-INFO parts 1 " + W3CTestCrafted(w3cTestItemS));  // the PARTs the orbiter must get
		ids = inv.AddAnItem('Dwarven spirit', 5);
		w3cTestItemSpirit = ids[0];
		w3cTestItemCount = inv.GetItemQuantityByName('Dwarven spirit');
		w.SetVarValue('W3Coop', 'DropGives', "true");
		theGame.W3CTestDropArm(w3cTestItemS);
		theGame.RequestMenuWithBackground('InventoryMenu', 'CommonMenu');
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 2)  // the menu's drop gave S (id 1)
	{
		if (theGame.W3CTestDropState() == 1)
		{
			if (w3cTestTime > 60.0)
				return W3CTestGhostFail("the inventory menu did not drop in 60 s");
			return false;
		}
		w.SetVarValue('W3Coop', 'DropGives', "false");
		if (theGame.W3CTestDropState() != 2 || g.to != 2 || g.id != 1 || inv.IsIdValid(w3cTestItemS))
			return W3CTestGhostFail("the drop: state " + IntToString(theGame.W3CTestDropState()) + " to " + IntToString(g.to)
				+ " id " + IntToString(g.id) + " sword still here " + W3CTestBool(inv.IsIdValid(w3cTestItemS)) + ", expected 2 2 1 0");
		w3cMobTestPhase = 3;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 3)  // the orbiter's GOT ends it; then 3 spirits (id 2)
	{
		if (g.to != 0)
		{
			if (w3cTestTime > 90.0)
				return W3CTestGhostFail("no GOT for the sword in 90 s");
			return false;
		}
		if (!theGame.W3CItemGive(w3cTestItemSpirit, 3) || g.id != 2
			|| inv.GetItemQuantityByName('Dwarven spirit') != w3cTestItemCount - 3)
			return W3CTestGhostFail("the spirits: id " + IntToString(g.id) + " left "
				+ IntToString(inv.GetItemQuantityByName('Dwarven spirit')) + ", expected 2 and " + IntToString(w3cTestItemCount - 3));
		w3cMobTestPhase = 4;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cMobTestPhase == 4)  // the orbiter's BACK returns them; then sword T at 70 % (id 3)
	{
		if (g.to != 0)
		{
			if (w3cTestTime > 90.0)
				return W3CTestGhostFail("no BACK for the spirits in 90 s");
			return false;
		}
		if (inv.GetItemQuantityByName('Dwarven spirit') != w3cTestItemCount)
			return W3CTestGhostFail("spirits " + IntToString(inv.GetItemQuantityByName('Dwarven spirit')) + " after the BACK, expected "
				+ IntToString(w3cTestItemCount));
		ids = inv.AddAnItem('Short sword 1', 1);
		w3cTestItemT = ids[0];
		inv.SetItemDurabilityScript(w3cTestItemT, inv.GetItemMaxDurability(w3cTestItemT) * 0.7);
		w3cTestItemCrafted = W3CTestCrafted(w3cTestItemT);
		LogChannel('W3C', "W3C-TEST-INFO parts 3 " + w3cTestItemCrafted);
		w3cTestItemLevel = inv.GetItemLevel(w3cTestItemT);
		if (!theGame.W3CItemGive(w3cTestItemT, 1) || g.id != 3 || inv.IsIdValid(w3cTestItemT))
			return W3CTestGhostFail("sword T was not given as id 3: id " + IntToString(g.id));
		w3cMobTestPhase = 5;
		w3cTestTime = 0.0;
		return false;
	}
	// the orbiter leaves at 50 s of its clock; the refund is 30 s of engine time after the LEAVE
	if (g.to != 0)
	{
		if (w3cTestTime > 200.0)
			return W3CTestGhostFail("no refund of sword T in 200 s");
		return false;
	}
	if (w3cTestTime < 30.0)
		return W3CTestGhostFail("the give ended after " + FloatToStringPrec(w3cTestTime, 1) + " s, before the 30 s of absence");
	if (!W3CTestFindItem('Short sword 1', w3cTestItemCrafted, w3cTestItemLevel, 71))
		return W3CTestGhostFail("no 'Short sword 1' with " + w3cTestItemCrafted + " level " + IntToString(w3cTestItemLevel)
			+ " at 70 % after the refund");
	LogChannel('W3C', "W3C-TEST-INFO refunded sword: " + w3cTestItemCrafted + " level " + IntToString(w3cTestItemLevel));
	LogChannel('W3C', "W3C-TEST PASS item_give");
	return true;
}

// item_receive: we are player 1, the orbiter (player 2, --event-loss 30) sends (its clock): 15 two PARTs and GIVE id 7
// ('Short sword 1', autogen_steel_base 1 and autogen_steel_dmg 5, 50 %), 20 a GOT id 99 (stray), 25 GIVE id 8 of an
// unknown name (BACK unknown), 30 GIVE id 9 that announces 2 PARTs it never sent (BACK parts), 35 GIVE id 10 of 5
// 'Dwarven spirit', 40 a PART and GIVE id 11 of one more spirit (it joins the stack: BACK merged). We get one new sword,
// rebuilt to those abilities at 50 %, and 5 spirits, nothing else, for 20 s more.
// The harness reads the item lines and the GOTs and BACKs the orbiter received.
@addMethod(CR4Player)
function W3CTestItemReceive() : bool
{
	var swords, spirits : int;

	if (w3cMobTestPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		w3cTestItemSwords = inv.GetItemQuantityByName('Short sword 1');
		w3cTestItemCount = inv.GetItemQuantityByName('Dwarven spirit');
		theGame.W3CTestItemHold(5);  // answers to player 5 held for good (its window full): player 2's must still go
		return false;
	}
	swords = inv.GetItemQuantityByName('Short sword 1') - w3cTestItemSwords;
	spirits = inv.GetItemQuantityByName('Dwarven spirit') - w3cTestItemCount;
	if (swords > 1 || (spirits != 0 && spirits != 5) || inv.GetItemQuantityByName('w3c_no_such_item') != 0)
		return W3CTestGhostFail("new swords " + IntToString(swords) + " spirits " + IntToString(spirits) + ", expected at most 1 and 0 or 5");
	if (w3cMobTestPhase == 1)
	{
		if (w3cTestTime > 200.0)
			return W3CTestGhostFail("new swords " + IntToString(swords) + " spirits " + IntToString(spirits) + " after 200 s");
		if (swords != 1 || spirits != 5)
			return false;
		if (!W3CTestFindItem('Short sword 1', "autogen_steel_base:1,autogen_steel_dmg:5,", 0, 51)
			&& !W3CTestFindItem('Short sword 1', "autogen_steel_dmg:5,autogen_steel_base:1,", 0, 51))
			return W3CTestGhostFail("no 'Short sword 1' with autogen_steel_base 1, autogen_steel_dmg 5 at 50 %");
		// the same sword at the giver's level, not ours: 4 or 5 for dmg 5 (rolled damage, api §8.4); a fresh copy at our
		// level 1 is 1
		if (!W3CTestFindItem('Short sword 1', "autogen_steel_base:1,autogen_steel_dmg:5,", 4, 51)
			&& !W3CTestFindItem('Short sword 1', "autogen_steel_dmg:5,autogen_steel_base:1,", 4, 51)
			&& !W3CTestFindItem('Short sword 1', "autogen_steel_base:1,autogen_steel_dmg:5,", 5, 51)
			&& !W3CTestFindItem('Short sword 1', "autogen_steel_dmg:5,autogen_steel_base:1,", 5, 51))
			return W3CTestGhostFail("the received 'Short sword 1' is not level 4..5");
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 20.0)
		return false;
	LogChannel('W3C', "W3C-TEST PASS item_receive");
	return true;
}

// ---- M11 progress together (T255, T256) ----
// The reward both scenarios use: 350 experience at the fixture's level 1 (docs/re/witcherscript-api.md §8.3).
function W3CTestXpReward() : name
{
	return 'q002_1_helped_herbalist';
}

// xp_host: we are player 1 (the world authority), the orbiter player 2 records. Once its puppet is up and our save
// backup is done, a vanilla reward of ours (GiveReward, as a quest block) gives us its experience, goes to the orbiter
// once by name and is recorded as our own. The harness reads the orbiter's REWARD.
@addMethod(CR4Player)
function W3CTestXpHost() : bool
{
	var xp : int;

	xp = GetWitcherPlayer().GetPointsTotal(EExperiencePoint);
	if (w3cMobTestPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cTestTime = 0.0;
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cMobTestPhase == 1)
	{
		if (w3cTestTime > 120.0)
			return W3CTestGhostFail("not player 1 with player 2's puppet and the backup in 120 s, id " + IntToString(W3C_PlayerId())
				+ ", backup " + IntToString(W3C_BackupDone()));
		if (W3C_PlayerId() != 1 || !W3CPuppetUp(2) || W3C_BackupDone() != 1)
			return false;
		w3cTestXp = xp;
		theGame.GiveReward(W3CTestXpReward(), thePlayer);  // raises OnGiveReward synchronously (§8.3)
		if (theGame.w3cXpSent != 1)
			return W3CTestGhostFail("the reward went to " + IntToString(theGame.w3cXpSent) + " members, expected 1");
		if (xp + 350 != GetWitcherPlayer().GetPointsTotal(EExperiencePoint))
			return W3CTestGhostFail("our own reward gave " + IntToString(GetWitcherPlayer().GetPointsTotal(EExperiencePoint) - xp)
				+ " experience, expected 350");
		if (theGame.GameplayFactsQuerySum("w3c_xpo_" + NameToString(W3CTestXpReward())) != 1)
			return W3CTestGhostFail("our own reward was not recorded");
		w3cMobTestPhase = 2;
		w3cTestTime = 0.0;
		return false;
	}
	if (w3cTestTime < 10.0)  // the reliable stream delivers it
		return false;
	LogChannel('W3C', "W3C-TEST PASS xp_host");
	return true;
}

// xp_member: the orbiter (player 1, the world authority, 3 m away) sends REWARDs at its clock: 10 s ours (too soon:
// presence), 15 s an unknown name, 140 s ours (granted: +350, recorded as co-op's, not as our own), 145 s ours again
// (granted before). Then we switch SharedXP off; at 165 s ours is refused "off". The harness reads the log lines. Its
// clock is wall time and ours stops while the game pauses (loading, the tutorial popup): 140 s leaves room for the 60.
@addMethod(CR4Player)
function W3CTestXpMember() : bool
{
	var w : CInGameConfigWrapper;
	var key, want : string;
	var n : int;

	w = theGame.GetInGameConfigWrapper();
	key = NameToString(W3CTestXpReward());
	n = theGame.w3cXpEvents;
	if (w3cMobTestPhase == 0)
	{
		LogChannel('W3C', "W3C-TEST-INFO waiting for the authority");
		w.SetVarValue('W3Coop', 'SharedXP', "true");  // whatever the player chose (the harness restores the settings)
		w3cTestTime = 0.0;
		w3cTestXp = GetWitcherPlayer().GetPointsTotal(EExperiencePoint);
		w3cMobTestPhase = 1;
		return false;
	}
	if (w3cTestTime > 240.0)
		return W3CTestGhostFail(IntToString(n) + " REWARDs in 240 s, the last " + theGame.w3cXpLast);
	if (n <= w3cTestXpSeen)
		return false;
	w3cTestXpSeen = n;
	if (n == 1)
		want = "presence";
	else if (n == 2)
		want = "unknown";
	else if (n == 3 || n == 4)
		want = "granted";
	else
		want = "off";
	if (theGame.w3cXpLast != want)
		return W3CTestGhostFail("REWARD " + IntToString(n) + ": " + theGame.w3cXpLast + ", expected " + want + " (near the authority "
			+ IntToString(theGame.W3CXpPresent()) + " s)");
	if (n == 3)
	{
		if (w3cTestXp + 350 != GetWitcherPlayer().GetPointsTotal(EExperiencePoint))
			return W3CTestGhostFail("the grant gave " + IntToString(GetWitcherPlayer().GetPointsTotal(EExperiencePoint) - w3cTestXp)
				+ " experience, expected 350");
		if (theGame.GameplayFactsQuerySum("w3c_xpg_" + key) != 1 || theGame.GameplayFactsQuerySum("w3c_xpo_" + key) != 0)
			return W3CTestGhostFail("the grant was not recorded as co-op's only");
	}
	if (n == 4)
	{
		if (w3cTestXp + 350 != GetWitcherPlayer().GetPointsTotal(EExperiencePoint))
			return W3CTestGhostFail("the second REWARD changed the experience");
		w.SetVarValue('W3Coop', 'SharedXP', "false");
		LogChannel('W3C', "W3C-TEST-INFO SharedXP off");
	}
	if (n < 5)
		return false;
	w.SetVarValue('W3Coop', 'SharedXP', "true");
	LogChannel('W3C', "W3C-TEST PASS xp_member");
	return true;
}

@addField(CR4Player)
var w3cTestXp : int;

@addField(CR4Player)
var w3cTestXpSeen : int;

// ---- M10 find each other (T244, T246, T247, T248) ----
// Phases in w3cTravelPhase / w3cTravelSince (CR4Game: travel_world replaces the player). The options page drives the
// panel and the travel (W3CMenuTimer runs for these scenarios), as a player would.

@addField(CR4Game)
var w3cFindTestId : int;

@addField(CR4Game)
var w3cFindTestMark : float;

// party_panel: seconds after the queued notice before which the panel must not come back
@addField(CR4Game)
var w3cFindTestDue : float;

// Called by the world map for each partner pin it adds (w3c_find.ws).
@addMethod(CR4Game)
function W3CTestMapPin(id : int, pos : Vector) : void
{
	if ((W3C_TestScenario() != 'map_pins' && W3C_TestScenario() != 'map_arrows') || w3cTravelPhase != 3)
		return;
	if (id != w3cFindTestId)
	{
		LogChannel('W3C', "W3C-TEST FAIL map_pins: pin for player " + IntToString(id) + ", the peer is " + IntToString(w3cFindTestId));
		return;
	}
	LogChannel('W3C', "W3C-TEST PASS " + NameToString(W3C_TestScenario()) + ": pin for player " + IntToString(id) + " at " + FloatToStringPrec(VecDistance2D(pos,
		thePlayer.GetWorldPosition()), 1) + " m from us");
	w3cTravelPhase = 4;
}

@addMethod(CR4Game)
function W3CTestFindPeerPos(id : int) : Vector
{
	if (W3C_PeerSeq(id) == 0)
		return Vector(0, 0, -10000, 1);
	return Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
}

@addMethod(CR4Game)
function W3CTestFind(scenario : name) : bool
{
	var w : CInGameConfigWrapper;
	var id : int;
	var waited, d : float;
	var text : string;

	w = GetInGameConfigWrapper();
	id = thePlayer.W3CTestAnyPuppet();
	waited = GetEngineTimeAsSeconds() - w3cTravelSince;
	if (w3cTravelPhase == 0)
	{
		if (w.GetGroupIdx("W3Coop") < 0)
			return thePlayer.W3CTestGhostFail("the options page is not installed");
		W3CTestTravelPhase(1, "waiting for peer");
	}
	else if (w3cTravelPhase == 1 && id != 0)
	{
		w3cFindTestId = id;
		w3cTravelPlayerId = W3C_PlayerId();
		W3CTestTravelPhase(2, "puppet up " + IntToString(id));
	}
	else if (w3cTravelPhase == 1 && waited > 120.0)
		return thePlayer.W3CTestGhostFail("no puppet within 120 s");
	else if (scenario == 'map_arrows')
	{
		// 83h: the partner's minimap arrow is on and follows it (drawn again as it moves), then the world map shows its
		// pin (the player's arrow in our own area); both looked at by eye in the run's screenshots
		if (w3cTravelPhase == 2 && waited >= 15.0)
		{
			if (!thePlayer.W3CFindArrowShown(w3cFindTestId) || thePlayer.W3CFindArrowDraws() < 20)
				return thePlayer.W3CTestGhostFail("minimap arrow on " + W3CTestBool(thePlayer.W3CFindArrowShown(w3cFindTestId))
					+ ", drawn " + IntToString(thePlayer.W3CFindArrowDraws()) + " times in 15 s");
			LogChannel('W3C', "W3C-TEST-INFO minimap arrow drawn " + IntToString(thePlayer.W3CFindArrowDraws()) + " times");
			W3CTestTravelPhase(3, "map open");
			RequestMenuWithBackground('MapMenu', 'CommonMenu');  // W3CTestMapPin passes while the map is open
		}
		else if (w3cTravelPhase == 3 && waited > 30.0)
			return thePlayer.W3CTestGhostFail("no partner pin within 30 s of opening the map");
	}
	else if (scenario == 'map_pins')
	{
		if (w3cTravelPhase == 2 && waited >= 5.0)
		{
			W3CTestTravelPhase(3, "map open");
			RequestMenuWithBackground('MapMenu', 'CommonMenu');  // W3CTestMapPin passes while the map is open
		}
		else if (w3cTravelPhase == 3 && waited > 30.0)
			return thePlayer.W3CTestGhostFail("no partner pin within 30 s of opening the map");
	}
	else if (scenario == 'party_panel')
	{
		if (w3cTravelPhase == 2)
		{
			w.SetVarValue('W3Coop', 'PartyPanel', "true");
			W3CTestTravelPhase(3, "panel on");
		}
		else if (w3cTravelPhase == 3 && w3cFindPanelAt > 0)
		{
			text = W3CFindPanelText();
			LogChannel('W3C', "W3C-TEST-INFO panel " + text);
			if (StrFindFirst(text, "Player " + IntToString(w3cFindTestId) + "  80%  ") < 0 || StrFindFirst(text, " m  ") < 0
				|| StrFindFirst(text, "relay ") < 0)
				return thePlayer.W3CTestGhostFail("panel text without the peer's health and distance");
			w3cFindTestMark = w3cFindPanelAt;
			W3CTestTravelPhase(4, "panel shown");
		}
		else if (w3cTravelPhase == 3 && waited > 20.0)
			return thePlayer.W3CTestGhostFail("no panel within 20 s");
		else if (w3cTravelPhase == 4 && w3cFindPanelAt > w3cFindTestMark && GetEngineTimeAsSeconds() - w3cFindPanelAt >= 3.0)
		{
			// 3 s into a refresh: a broken wait shows up as the panel's own next refresh, 2 s after the notice
			GetGuiManager().ShowNotification("Co-op: test notice", 0, true);  // queued: shown after the panel
			w3cFindTestMark = GetEngineTimeAsSeconds();
			w3cFindTestDue = w3cFindPanelAt + W3CFindPanelPeriod() + 1.5 + W3CFindPanelPause() - w3cFindTestMark;
			W3CTestTravelPhase(5, "queued notice 3 s after a refresh, panel due in " + FloatToStringPrec(w3cFindTestDue, 1) + " s");
		}
		else if (w3cTravelPhase == 5 && w3cFindPanelAt > w3cFindTestMark)
		{
			d = w3cFindPanelAt - w3cFindTestMark;
			if (d < w3cFindTestDue - 0.01)
				return thePlayer.W3CTestGhostFail("the panel came back " + FloatToStringPrec(d, 1) + " s after a queued notice, due "
					+ FloatToStringPrec(w3cFindTestDue, 1) + " s");
			w.SetVarValue('W3Coop', 'PartyPanel', "false");
			W3CTestTravelPhase(6, "panel back " + FloatToStringPrec(d, 1) + " s after the queued notice, panel off");
		}
		else if (w3cTravelPhase == 6 && waited >= 2.0)
		{
			if (w3cFindPanelAt != 0)
				return thePlayer.W3CTestGhostFail("the panel is still on");
			LogChannel('W3C', "W3C-TEST PASS party_panel");
			return true;
		}
		else if (w3cTravelPhase >= 4 && waited > 30.0)
			return thePlayer.W3CTestGhostFail("stuck in phase " + IntToString(w3cTravelPhase));
	}
	else if (scenario == 'travel_peer')
	{
		if (w3cTravelPhase == 2 && waited >= 3.0)
		{
			w3cTravelFrom = thePlayer.GetWorldPosition();
			w.SetVarValue('W3Coop', 'Travel', IntToString(W3C_PlayerId()));  // ourselves: refused
			W3CTestTravelPhase(3, "travel to ourselves");
		}
		else if (w3cTravelPhase == 3 && waited >= 3.0 && (w3cFindTravel != 0 || VecDistance(thePlayer.GetWorldPosition(), w3cTravelFrom) > 1.0))
			return thePlayer.W3CTestGhostFail("travel to ourselves was not refused");
		else if (w3cTravelPhase == 3 && waited >= 3.0 && VecDistance(w3cTravelFrom, W3CTestFindPeerPos(w3cFindTestId)) > 100.0)
		{  // the orbiter moved to its far spot (--away-at): a travel with a loading screen
			w.SetVarValue('W3Coop', 'Travel', IntToString(w3cFindTestId));
			W3CTestTravelPhase(4, "travel to player " + IntToString(w3cFindTestId) + " at "
				+ FloatToStringPrec(VecDistance(w3cTravelFrom, W3CTestFindPeerPos(w3cFindTestId)), 1) + " m");
		}
		else if (w3cTravelPhase == 4 && waited >= 2.0 && w3cFindTravelResult != 0)
		{
			d = VecDistance(thePlayer.GetWorldPosition(), W3CTestFindPeerPos(w3cFindTestId));
			if (d > 4.0 || VecDistance(thePlayer.GetWorldPosition(), w3cTravelFrom) < 10.0)
				return thePlayer.W3CTestGhostFail("after the travel " + FloatToStringPrec(d, 1) + " m from the peer, moved "
					+ FloatToStringPrec(VecDistance(thePlayer.GetWorldPosition(), w3cTravelFrom), 1) + " m");
			LogChannel('W3C', "W3C-TEST PASS travel_peer: " + FloatToStringPrec(d, 1) + " m from the peer");
			return true;
		}
		else if (w3cTravelPhase == 3 && waited > 60.0)
			return thePlayer.W3CTestGhostFail("the peer never went over 100 m away");
		else if (w3cTravelPhase == 4 && waited > 40.0)
			return thePlayer.W3CTestGhostFail("travel not finished within 40 s");
	}
	else if (scenario == 'travel_world')
	{
		if (w3cTravelPhase == 2 && W3C_PeerSeq(w3cFindTestId) != 0 && (int)W3C_Peer(w3cFindTestId, 5) == 4)
		{
			w.SetVarValue('W3Coop', 'Travel', IntToString(w3cFindTestId));
			W3CTestTravelPhase(3, "travel to player " + IntToString(w3cFindTestId) + " in area 4");
		}
		else if (w3cTravelPhase == 2 && waited > 120.0)
			return thePlayer.W3CTestGhostFail("the peer never went to area 4");
		else if (w3cTravelPhase == 3 && w3cFindTravelResult == -1)
			return thePlayer.W3CTestGhostFail("travel ended short of the peer (no safe spot) after " + FloatToStringPrec(waited, 1) + " s");
		else if (w3cTravelPhase == 3 && w3cFindTravelResult == 1 && W3CAreaCode(GetCommonMapManager().GetCurrentArea()) == 4)
			W3CTestTravelPhase(4, "in area 4 after " + FloatToStringPrec(waited, 1) + " s");
		else if (w3cTravelPhase == 3 && waited > 300.0)
			return thePlayer.W3CTestGhostFail("no travel within 300 s");
		else if (w3cTravelPhase == 4 && waited >= 5.0)
		{
			d = VecDistance(thePlayer.GetWorldPosition(), W3CTestFindPeerPos(w3cFindTestId));
			if (d > 8.0 || W3C_Status() != 2 || W3C_PlayerId() != w3cTravelPlayerId)
				return thePlayer.W3CTestGhostFail(FloatToStringPrec(d, 1) + " m from the peer, status " + IntToString(W3C_Status())
					+ ", player id " + IntToString(W3C_PlayerId()) + " (was " + IntToString(w3cTravelPlayerId) + ")");
			LogChannel('W3C', "W3C-TEST PASS travel_world: " + FloatToStringPrec(d, 1) + " m from the peer in area 4");
			return true;
		}
	}
	return false;
}

// ---- M13 party (T275): pings and following a fast travel ----
// Phases in w3cTravelPhase / w3cTravelSince (CR4Game: follow_world replaces the player); the options page drives
// Follow (W3CMenuTimer runs for these scenarios). The world map's OnConfigUI test wrap below does the map steps.

@addField(CR4Game)
var w3cPartyTestPings : int;  // ping pins the map pushed since the last reset (W3CTestMapPing)

@addField(CR4Game)
var w3cPartyTestPingPos : Vector;

@addField(CR4Game)
var w3cPartyTestUserPins : int;

@addField(CR4Game)
var w3cPartyTestTo : Vector;

function W3CIsPartyScenario(scenario : name) : bool
{
	return scenario == 'ping_send' || scenario == 'ping_receive' || scenario == 'follow_peer' || scenario == 'follow_world';
}

// Called by the world map for each ping pin it adds (w3c_find.ws).
@addMethod(CR4Game)
function W3CTestMapPing(id : int, pos : Vector) : void
{
	if (!W3CIsPartyScenario(W3C_TestScenario()))
		return;
	w3cPartyTestPings += 1;
	w3cPartyTestPingPos = pos;
}

@addMethod(CR4Game)
function W3CTestPartyPhase() : int
{
	if (!W3CIsPartyScenario(W3C_TestScenario()))
		return 0;
	return w3cTravelPhase;
}

// ping_send phase 3: our wrap sets two pins, both sent. A second type 0 pin moves the first (witcherscript-api.md
// §8.5), so one user pin stays (the fixture profile, never saved).
@addMethod(CR4Game)
function W3CTestPartyPins(out u : Vector, out v : Vector) : void
{
	u = thePlayer.GetWorldPosition() + Vector(60, 30, 0);
	v = thePlayer.GetWorldPosition() + Vector(-60, -20, 0);
	w3cPartyTestUserPins = GetCommonMapManager().GetUserMapPinCount();
	LogChannel('W3C', "W3C-TEST-INFO ping at " + IntToString(RoundF(u.X)) + " " + IntToString(RoundF(u.Y)) + " then "
		+ IntToString(RoundF(v.X)) + " " + IntToString(RoundF(v.Y)));
}

// After the map's own OnConfigUI (its entity pins pushed): checks for the phase, then the phase to go on with.
@addMethod(CR4Game)
function W3CTestPartyMapDone(phase : int) : void
{
	var pins : int;

	pins = GetCommonMapManager().GetUserMapPinCount();
	if (W3C_TestScenario() == 'ping_send')
		w3cPartyTestUserPins += 1;  // our own pin, vanilla's: exactly one more
	if (pins != w3cPartyTestUserPins)
	{
		thePlayer.W3CTestGhostFail("the user pins went from " + IntToString(w3cPartyTestUserPins) + " to " + IntToString(pins));
		return;
	}
	if (phase == 3 && W3C_TestScenario() == 'ping_receive'
		&& (w3cPartyTestPings == 0 || VecDistance2D(w3cPartyTestPingPos, Vector(-55, -35, 0)) > 1.0))
	{
		thePlayer.W3CTestGhostFail("the map drew " + IntToString(w3cPartyTestPings) + " ping pins, the last at "
			+ VecToString(w3cPartyTestPingPos) + ", want the second ping at -55 -35");
		return;
	}
	if (phase == 5 && w3cPartyTestPings != 0)
	{
		thePlayer.W3CTestGhostFail("the map drew a ping from another world");
		return;
	}
	W3CTestTravelPhase(phase + 1, "map closed, " + IntToString(w3cPartyTestPings) + " ping pins, user pins " + IntToString(pins));
}

@wrapMethod(CR4MapMenu)
function OnConfigUI()
{
	var phase : int;
	var u, v : Vector;

	wrappedMethod();
	phase = theGame.W3CTestPartyPhase();
	if (phase == 3 || phase == 5)  // no bare `return` in a wrap of an event (witcherscript-api.md §8.5)
	{
		if (W3C_TestScenario() == 'ping_send')
		{
			theGame.W3CTestPartyPins(u, v);
			OnUserMapPinSet(u.X, u.Y, 0, false, true);
			OnUserMapPinSet(v.X, v.Y, 0, false, true);
		}
		theGame.W3CTestPartyMapDone(phase);
		GetRootMenu().CloseMenu();
	}
}

// A RoadSign of the world we are in, by its pin tag: its fast travel waypoint.
function W3CTestRoadSign(tag : name, out pos : Vector) : bool
{
	var pins : array<SEntityMapPinInfo>;
	var j : int;

	pins = theGame.GetCommonMapManager().GetEntityMapPins(theGame.GetWorld().GetDepotPath());
	for (j = 0; j < pins.Size(); j += 1)
	{
		if (pins[j].entityType == 'RoadSign' && pins[j].entityName == tag)
		{
			pos = pins[j].fastTravelTeleportWayPointPosition;
			return true;
		}
	}
	return false;
}

@addMethod(CR4Game)
function W3CTestOpenMap(phase : int, info : string) : void
{
	w3cPartyTestPings = 0;
	w3cPartyTestUserPins = GetCommonMapManager().GetUserMapPinCount();
	W3CTestTravelPhase(phase, info);
	RequestMenuWithBackground('MapMenu', 'CommonMenu');
}

@addMethod(CR4Game)
function W3CTestParty(scenario : name) : bool
{
	var w : CInGameConfigWrapper;
	var id : int;
	var waited, d : float;
	var pos : Vector;

	w = GetInGameConfigWrapper();
	id = thePlayer.W3CTestAnyPuppet();
	waited = GetEngineTimeAsSeconds() - w3cTravelSince;
	W3CPartyArrays();
	if (w3cTravelPhase == 0)
	{
		if (w.GetGroupIdx("W3Coop") < 0)
			return thePlayer.W3CTestGhostFail("the options page is not installed");
		W3CTestTravelPhase(1, "waiting for peer");
	}
	else if (w3cTravelPhase == 1 && id != 0)
	{
		w3cFindTestId = id;
		w3cTravelPlayerId = W3C_PlayerId();
		W3CTestTravelPhase(2, "puppet up " + IntToString(id));
	}
	else if (w3cTravelPhase == 1 && waited > 120.0)
		return thePlayer.W3CTestGhostFail("no puppet within 120 s");
	else if (scenario == 'ping_send')
	{
		if (w3cTravelPhase == 2 && waited >= 5.0)
			W3CTestOpenMap(3, "map open: two pins");
		else if (w3cTravelPhase == 3 && waited > 30.0)
			return thePlayer.W3CTestGhostFail("the map did not open within 30 s");
		else if (w3cTravelPhase == 4 && waited >= 5.0)
		{
			LogChannel('W3C', "W3C-TEST PASS ping_send");
			return true;
		}
	}
	else if (scenario == 'ping_receive')
	{
		if (w3cTravelPhase == 2 && w3cPartyPingAt[id] > 0 && VecDistance2D(w3cPartyPingPos[id], Vector(-55, -35, 0)) < 1.0)
		{
			LogChannel('W3C', "W3C-TEST-INFO ping " + W3CPartyWhere(w3cPartyPingCode[id], w3cPartyPingPos[id], "in"));
			W3CTestOpenMap(3, "second ping in, map open");
		}
		else if ((w3cTravelPhase == 2 || w3cTravelPhase == 3) && waited > 60.0)
			return thePlayer.W3CTestGhostFail("no second ping or no map within 60 s, phase " + IntToString(w3cTravelPhase));
		else if (w3cTravelPhase == 4 && w3cPartyPingCode[id] == 4)
			W3CTestOpenMap(5, "ping in world 4, map open");
		else if ((w3cTravelPhase == 4 || w3cTravelPhase == 5) && waited > 60.0)
			return thePlayer.W3CTestGhostFail("no world 4 ping or no map within 60 s, phase " + IntToString(w3cTravelPhase));
		else if (w3cTravelPhase == 6 && waited >= 2.0)
		{
			LogChannel('W3C', "W3C-TEST PASS ping_receive");
			return true;
		}
	}
	else if (scenario == 'follow_peer')
	{
		if (w3cTravelPhase == 2 && waited >= 5.0)
		{
			if (!W3CTestRoadSign('woodcutters_lodge', pos))
				return thePlayer.W3CTestGhostFail("no woodcutters_lodge signpost");
			w3cPartyTestTo = pos;
			W3CTestTravelPhase(3, "fast travel to woodcutters_lodge, " + FloatToStringPrec(VecDistance2D(pos,
				thePlayer.GetWorldPosition()), 0) + " m");
			GetCommonMapManager().PerformLocalFastTravelTeleport('woodcutters_lodge');
		}
		else if (w3cTravelPhase == 3 && waited >= 10.0)
		{
			d = VecDistance(thePlayer.GetWorldPosition(), w3cPartyTestTo);
			if (d > 5.0)
				return thePlayer.W3CTestGhostFail("the fast travel landed " + FloatToStringPrec(d, 1) + " m from the signpost");
			w.SetVarValue('W3Coop', 'Follow', "true");  // before any offer: nobody to follow
			W3CTestTravelPhase(4, "landed, Follow without an offer");
		}
		else if (w3cTravelPhase == 4 && waited >= 3.0 && w3cPartyOfferAt[id] > 0)
			W3CTestTravelPhase(5, "offer before the orbiter's valid one");
		else if (w3cTravelPhase == 4 && waited >= 3.0)
			W3CTestTravelPhase(5, "no offer yet");
		else if (w3cTravelPhase == 5 && w3cPartyOfferAt[id] > 0 && !thePlayer.IsInCombat() && !thePlayer.IsThreatened())  // wildlife
		{
			w3cPartyTestTo = w3cPartyOfferPos[id];
			w.SetVarValue('W3Coop', 'Follow', "true");
			W3CTestTravelPhase(6, "offer in, Follow");
		}
		else if (w3cTravelPhase == 5 && waited > 90.0)
			return thePlayer.W3CTestGhostFail("no offer within 90 s");
		else if (w3cTravelPhase == 6 && w3cFindTravelResult != 0 && w3cFindTravel == 0)
		{
			d = VecDistance(thePlayer.GetWorldPosition(), w3cPartyTestTo);
			if (w3cFindTravelResult != 1 || d > 5.0)
				return thePlayer.W3CTestGhostFail("the follow ended with " + IntToString(w3cFindTravelResult) + ", "
					+ FloatToStringPrec(d, 1) + " m from the waypoint");
			LogChannel('W3C', "W3C-TEST PASS follow_peer: " + FloatToStringPrec(d, 1) + " m from the waypoint");
			return true;
		}
		else if (w3cTravelPhase == 6 && waited > 60.0)
			return thePlayer.W3CTestGhostFail("the follow did not end within 60 s");
	}
	else if (scenario == 'follow_world')
	{
		if (w3cTravelPhase == 2 && w3cPartyOfferAt[id] > 0)
		{
			w3cPartyTestTo = w3cPartyOfferPos[id];
			w.SetVarValue('W3Coop', 'Follow', "true");
			W3CTestTravelPhase(3, "offer to area " + IntToString(w3cPartyOfferCode[id]) + " in, Follow");
		}
		else if (w3cTravelPhase == 2 && waited > 90.0)
			return thePlayer.W3CTestGhostFail("no offer within 90 s");
		else if (w3cTravelPhase == 3 && w3cFindTravelResult != 0 && w3cFindTravel == 0
			&& W3CAreaCode(GetCommonMapManager().GetCurrentArea()) == 4)
		{
			d = VecDistance(thePlayer.GetWorldPosition(), w3cPartyTestTo);
			if (w3cFindTravelResult != 1 || d > 5.0 || W3C_Status() != 2 || W3C_PlayerId() != w3cTravelPlayerId)
				return thePlayer.W3CTestGhostFail("the follow ended with " + IntToString(w3cFindTravelResult) + ", "
					+ FloatToStringPrec(d, 1) + " m from the waypoint, status " + IntToString(W3C_Status()));
			LogChannel('W3C', "W3C-TEST PASS follow_world: " + FloatToStringPrec(d, 1) + " m from the waypoint in area 4");
			return true;
		}
		else if (w3cTravelPhase == 3 && waited > 300.0)
			return thePlayer.W3CTestGhostFail("no follow to area 4 within 300 s");
	}
	return false;
}


// menu_nopause (T321): with the orbiter in the session, menus opened by the scripts no longer pause the world. Driven
// from CR4Game.OnTick, which runs while paused, so a pause still there fails instead of stopping the test. Phases: 1
// waiting for the peer, 2 inventory open, 3 map open, 4 Esc menu open.
@addField(CR4Game)
var w3cNpPhase : int;

@addField(CR4Game)
var w3cNpSince : float;

@addField(CR4Game)
var w3cNpGameTime : int;

@addField(CR4Game)
var w3cNpTestTime : float;

@addMethod(CR4Game)
function W3CTestNoPauseMark(phase : int, info : string) : void
{
	w3cNpPhase = phase;
	w3cNpSince = (float)GetLocalTimeAsMilliseconds() / 1000.0;  // wall time: engine time stops while paused
	w3cNpGameTime = GameTimeToSeconds(GetGameTime());
	w3cNpTestTime = thePlayer.w3cTestTime;
	LogChannel('W3C', "W3C-TEST-INFO menu_nopause " + info);
}

// The open menu ran 5 s of wall time without a pause: game time and the player's timers (the test clock, STATE sending) went on.
@addMethod(CR4Game)
function W3CTestNoPauseCheck(what : string) : bool
{
	var game : int;
	var clock : float;

	game = GameTimeToSeconds(GetGameTime()) - w3cNpGameTime;
	clock = thePlayer.w3cTestTime - w3cNpTestTime;
	LogChannel('W3C', "W3C-TEST-INFO menu_nopause " + what + ": paused " + W3CTestBool(IsPaused()) + ", menus "
		+ W3CTestBool(IsPausedForReason("menus")) + ", game time +" + IntToString(game) + " s, timers +" + FloatToStringPrec(clock, 1) + " s");
	if (!GetGuiManager().GetRootMenu())
	{
		LogChannel('W3C', "W3C-TEST FAIL menu_nopause: the " + what + " is not open");
		return false;
	}
	if (IsPaused() || game <= 0 || clock < 1.0)  // paused: 0; opening a menu stalls a few frames (about 2.4 s of 5 seen)
	{
		LogChannel('W3C', "W3C-TEST FAIL menu_nopause: " + what + " paused the world");
		return false;
	}
	return true;
}

@addMethod(CR4Game)
function W3CTestNoPause() : void
{
	var now : float;
	var pass : bool;

	if (!w3cTestWorldUp)  // OnTick runs on the main menu too, without a player
		return;
	if (thePlayer.w3cTestDone)
		return;
	now = (float)GetLocalTimeAsMilliseconds() / 1000.0;
	if (w3cNpPhase == 0)
	{
		W3CTestNoPauseMark(1, "waiting");
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");  // the harness starts the orbiter on it
	}
	// not while fading: CommonMenu closes itself then (commonMenu.ws:120; fading after the peer came, seen 2026-12-20)
	else if (w3cNpPhase == 1 && W3CMenuOthers() && thePlayer.W3CTestAnyPuppet() != 0 && now - w3cNpSince >= 5.0 && !IsFading())
	{
		W3CTestNoPauseMark(2, "inventory open");
		RequestMenuWithBackground('InventoryMenu', 'CommonMenu');
	}
	else if (w3cNpPhase == 1 && now - w3cNpSince > 120.0)
		W3CTestNoPauseEnd(false, "no peer within 120 s");
	else if (w3cNpPhase == 2 && now - w3cNpSince >= 5.0)
	{
		// the inventory stays paused under its class name (lifting it froze the game, docs/re)
		if (!GetGuiManager().GetRootMenu() || !IsPausedForReason("CR4InventoryMenu"))
			W3CTestNoPauseEnd(false, "the inventory is not open and paused");
		else
		{
			GetGuiManager().GetRootMenu().CloseMenu();
			W3CTestNoPauseMark(5, "inventory closed");  // a menu requested while one closes does not open
		}
	}
	else if (w3cNpPhase == 5 && now - w3cNpSince >= 2.0)
	{
		W3CTestNoPauseMark(3, "map open");
		RequestMenuWithBackground('MapMenu', 'CommonMenu');
	}
	else if (w3cNpPhase == 3 && now - w3cNpSince >= 5.0)
	{
		if (!W3CTestNoPauseCheck("map"))
			W3CTestNoPauseEnd(false, "");
		else
		{
			GetGuiManager().GetRootMenu().CloseMenu();
			W3CTestNoPauseMark(4, "Esc menu open");
			RequestMenu('CommonIngameMenu');
		}
	}
	else if (w3cNpPhase == 4 && now - w3cNpSince >= 5.0)
	{
		pass = W3CTestNoPauseCheck("Esc menu");
		if (GetGuiManager().GetRootMenu())
			GetGuiManager().GetRootMenu().CloseMenu();
		W3CTestNoPauseEnd(pass, "");
	}
}

// join_menu (T380): the Esc menu is open, paused for want of a partner, when the orbiter joins. Within 30 s of wall
// time the world goes on with the menu still open (the peer the plugin hears counts, W3CMenuOthers), and the orbiter's
// puppet comes up while it stays open. Driven from CR4Game.OnTick. Phases: 1 settling, 2 menu open, 3 waiting for the
// peer, 4 unpaused, waiting for the puppet. Reuses menu_nopause's fields.
@addMethod(CR4Game)
function W3CTestJoinMenu() : void
{
	var now : float;

	if (!w3cTestWorldUp || thePlayer.w3cTestDone)
		return;
	now = (float)GetLocalTimeAsMilliseconds() / 1000.0;
	if (w3cNpPhase == 0)
		W3CTestNoPauseMark(1, "settling");
	else if (w3cNpPhase == 1 && now - w3cNpSince >= 8.0 && !IsFading())
	{
		W3CTestNoPauseMark(2, "Esc menu open");
		RequestMenu('CommonIngameMenu');
	}
	else if (w3cNpPhase == 2 && now - w3cNpSince >= 3.0)
	{
		if (!GetGuiManager().GetRootMenu() || !IsPaused())
			W3CTestJoinMenuEnd(false, "the Esc menu is not open and paused before the peer");
		else
		{
			W3CTestNoPauseMark(3, "the Esc menu pauses, no peer yet");
			LogChannel('W3C', "W3C-TEST-INFO waiting for peer");  // the harness starts the orbiter on it
		}
	}
	else if (w3cNpPhase == 3 && !IsPaused())
	{
		if (!GetGuiManager().GetRootMenu())
			W3CTestJoinMenuEnd(false, "the Esc menu closed");
		else
			W3CTestNoPauseMark(4, "unpaused " + FloatToStringPrec(now - w3cNpSince, 1) + " s after the wait began");
	}
	else if (w3cNpPhase == 3 && now - w3cNpSince > 30.0)
		W3CTestJoinMenuEnd(false, "still paused 30 s after the wait began (others " + W3CTestBool(W3CMenuOthers()) + ")");
	else if (w3cNpPhase == 4 && thePlayer.W3CTestAnyPuppet() != 0)
	{
		if (!GetGuiManager().GetRootMenu())
			W3CTestJoinMenuEnd(false, "the Esc menu closed before the puppet came");
		else
		{
			LogChannel('W3C', "W3C-TEST-INFO join_menu puppet up " + FloatToStringPrec(now - w3cNpSince, 1) + " s after the unpause, the menu open");
			GetGuiManager().GetRootMenu().CloseMenu();
			W3CTestJoinMenuEnd(true, "");
		}
	}
	else if (w3cNpPhase == 4 && now - w3cNpSince > 20.0)
		W3CTestJoinMenuEnd(false, "no puppet 20 s after the unpause");
}

@addMethod(CR4Game)
function W3CTestJoinMenuEnd(pass : bool, reason : string) : void
{
	if (pass)
		LogChannel('W3C', "W3C-TEST PASS join_menu");
	else
		LogChannel('W3C', "W3C-TEST FAIL join_menu: " + reason);
	thePlayer.W3CTestSetDone();
	RequestExit();
}

@addMethod(CR4Player)
function W3CTestSetDone() : void
{
	w3cTestDone = true;
}

@addMethod(CR4Game)
function W3CTestNoPauseEnd(pass : bool, reason : string) : void
{
	if (pass)
		LogChannel('W3C', "W3C-TEST PASS menu_nopause");
	else if (reason != "")
		LogChannel('W3C', "W3C-TEST FAIL menu_nopause: " + reason);
	thePlayer.W3CTestSetDone();  // a field of another object cannot be assigned (compile error, 2026-12-19)
	RequestExit();
}

// puppet_sword (83e): the orbiter wears both swords and draws the steel one, then the silver one, then none, swinging
// all the while. The puppet holds the drawn one in hand and the other on its back, held for 6 s each (its AI must not
// sheathe it), and its swings with a sword in hand do us no harm (rule 6: our health stays).
@addField(CR4Player)
var w3cSwordPhase : int;

@addField(CR4Player)
var w3cSwordSince : float;

@addField(CR4Player)
var w3cSwordHealth : float;

// Whether the puppet holds an item of that name in hand.
function W3CTestHolds(npc : CNewNPC, item : name) : bool
{
	var ids : array<SItemUniqueId>;

	ids = npc.GetInventory().GetItemsByName(item);
	return ids.Size() > 0 && npc.GetInventory().IsItemHeld(ids[0]);
}

@addMethod(CR4Player)
function W3CTestSwordHold(npc : CNewNPC, want : int) : bool
{
	var steel, silver : bool;

	steel = W3CTestHolds(npc, 'Long Steel Sword');
	silver = W3CTestHolds(npc, 'Witcher Silver Sword');
	return steel == (want == 1) && silver == (want == 2);
}

@addMethod(CR4Player)
function W3CTestPuppetSword() : bool
{
	var id, want : int;
	var npc : CNewNPC;

	id = W3CTestAnyPuppet();
	if (id != 0)
		npc = w3cPuppets[id];
	if (w3cSwordPhase == 0)
	{
		SetImmortalityMode(AIM_Immortal, AIC_Default);  // a hit still costs health (the check below), we never die
		w3cSwordHealth = GetStat(BCS_Vitality);
		w3cSwordPhase = 1;
		LogChannel('W3C', "W3C-TEST-INFO puppet_sword own sword flags " + IntToString(W3CNetSwordFlags()));
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");  // the harness starts the orbiter on it
		return false;
	}
	if (w3cTestTime > 200.0)  // before the phases' early returns
		return W3CTestGhostFail("phase " + IntToString(w3cSwordPhase) + " after 200 s");
	if (w3cSwordPhase >= 2 && !npc)
		return W3CTestGhostFail("the puppet is gone");
	if (w3cSwordPhase >= 2 && GetStat(BCS_Vitality) < w3cSwordHealth - 0.5)
		return W3CTestGhostFail("the puppet's swing with a sword in hand hurt us");
	if (w3cSwordPhase == 1 && npc && W3CTestWears(npc, 'Long Steel Sword') && W3CTestWears(npc, 'Witcher Silver Sword'))
	{
		w3cSwordPhase = 2;
		LogChannel('W3C', "W3C-TEST-INFO puppet_sword look applied, player " + IntToString(id));
	}
	else if (w3cSwordPhase >= 2 && w3cSwordPhase <= 4)
	{
		want = w3cSwordPhase - 1;  // 1 steel, 2 silver, 3 none
		if (want == 3)
			want = 0;
		if (w3cPuppetSword[id] != want)
		{
			w3cSwordSince = 0.0;
			return false;
		}
		if (w3cSwordSince == 0.0)
			w3cSwordSince = w3cTestTime;
		if (w3cTestTime - w3cSwordSince < 6.0)
		{
			if (w3cTestTime - w3cSwordSince >= 2.0 && !W3CTestSwordHold(npc, want))
				return W3CTestGhostFail("drawn " + IntToString(want) + ": steel in hand " + W3CTestBool(W3CTestHolds(npc,
					'Long Steel Sword')) + ", silver " + W3CTestBool(W3CTestHolds(npc, 'Witcher Silver Sword')));
			return false;
		}
		LogChannel('W3C', "W3C-TEST-INFO puppet_sword drawn " + IntToString(want) + " in hand from 2 s to 6 s");
		w3cSwordPhase += 1;
		w3cSwordSince = 0.0;
		if (w3cSwordPhase == 5)
		{
			LogChannel('W3C', "W3C-TEST PASS puppet_sword");
			return true;
		}
	}
	return false;
}

// horse_seat (spike S2, group 83c): can an NPC look seated on a riderless horse we drive? Vanilla seats a rider with
// ActivateBehaviors(['VehicleHorse']), the variables below, RaiseForceEvent('InstantMount') and CreateAttachment(horse,
// '') with no offset (btBaseRidingManager.ws:51-104). A is the puppet's template (geralt_npc), B a vanilla 'rider' as
// control; each on its own still horse, 4 m to the left and right. The pelvis height above the horse tells the pose: a
// standing NPC fixed to the horse's root has it near 1 m, one in the saddle higher. Logs only; PASS when all is logged.
@addField(CR4Player)
var w3cHsPhase : int;

@addField(CR4Player)
var w3cHsSince : float;

@addField(CR4Player)
var w3cHlReady : bool;

@addField(CR4Player)
var w3cHsNpc : array<CNewNPC>;

@addField(CR4Player)
var w3cHsHorse : array<CNewNPC>;

@addField(CR4Player)
var w3cHsMounted : array<bool>;

function W3CTestHsName(k : int) : string
{
	if (k == 0)
		return "A geralt_npc";
	return "B rider";
}

function W3CTestHsUp(e : CEntity) : bool
{
	if (e)
		return true;
	return false;
}

function W3CTestHsGraphs(e : CEntity) : string
{
	return NameToString(e.GetBehaviorGraphInstanceName(0)) + "/" + NameToString(e.GetBehaviorGraphInstanceName(1)) + "/"
		+ NameToString(e.GetBehaviorGraphInstanceName(2));
}

function W3CTestHsPelvis(npc : CNewNPC, horse : CNewNPC) : string
{
	var bone : int;
	var pos, root : Vector;

	bone = npc.GetBoneIndex('pelvis');
	if (bone < 0)
		return "no pelvis bone";
	pos = MatrixGetTranslation(npc.GetBoneWorldMatrixByIndex(bone));
	root = horse.GetWorldPosition();  // no member access on a call's result (compile error, 2026-12-19)
	return "pelvis " + FloatToStringPrec(pos.Z - root.Z, 2) + " m above the horse, "
		+ FloatToStringPrec(VecDistance2D(pos, root), 2) + " m off its root";
}

@addMethod(CR4Player)
function W3CTestHsSpawn(k : int) : void
{
	var npcT, horseT : CEntityTemplate;
	var tree : CAIHorseDoNothingAction;
	var pos : Vector;
	var side : float;

	side = -90.0;
	if (k == 1)
		side = 90.0;
	pos = GetWorldPosition() + VecFromHeading(GetHeading() + side) * 4.0 + VecFromHeading(GetHeading()) * 3.0;
	if (k == 0)
		npcT = (CEntityTemplate)LoadResource("characters\npc_entities\main_npc\geralt_npc.w2ent", true);
	else
		npcT = (CEntityTemplate)LoadResource('rider');
	horseT = (CEntityTemplate)LoadResource('horse');
	w3cHsHorse[k] = (CNewNPC)theGame.CreateEntity(horseT, pos, EulerAngles(0, GetHeading(), 0), true, false, false,
		PM_DontPersist);
	w3cHsNpc[k] = (CNewNPC)theGame.CreateEntity(npcT, pos + VecFromHeading(GetHeading() + side) * 1.5,
		EulerAngles(0, GetHeading(), 0), true, false, false, PM_DontPersist);
	if (w3cHsHorse[k])
	{
		w3cHsHorse[k].SetImmortalityMode(AIM_Invulnerable, AIC_Default, true);
		w3cHsHorse[k].GetHorseComponent().SetMountableByPlayer(false);
		tree = new CAIHorseDoNothingAction in w3cHsHorse[k];
		tree.OnCreated();
		w3cHsHorse[k].ForceAIBehavior(tree, BTAP_AboveEmergency2);
	}
	if (w3cHsNpc[k])
		w3cHsNpc[k].SetImmortalityMode(AIM_Invulnerable, AIC_Default, true);
	LogChannel('W3C', "W3C-TEST-INFO horse_seat " + W3CTestHsName(k) + " spawned: npc " + W3CTestBool(W3CTestHsUp(w3cHsNpc[k]))
		+ ", horse " + W3CTestBool(W3CTestHsUp(w3cHsHorse[k])));
}

// Vanilla's seating sequence without the riding manager; the horse stays riderless for our drive.
@addMethod(CR4Player)
function W3CTestHsSeat(k : int) : void
{
	var npc : CNewNPC;
	var graphs : array<name>;
	var act, attach : bool;

	npc = w3cHsNpc[k];
	LogChannel('W3C', "W3C-TEST-INFO horse_seat " + W3CTestHsName(k) + " graphs before " + W3CTestHsGraphs(npc)
		+ ", " + W3CTestHsPelvis(npc, w3cHsHorse[k]));
	graphs.PushBack('VehicleHorse');
	act = npc.ActivateBehaviorsSync(graphs);
	npc.EnableCollisions(false);
	attach = npc.CreateAttachment(w3cHsHorse[k], '', Vector(0, 0, 0), EulerAngles(0, 0, 0));
	LogChannel('W3C', "W3C-TEST-INFO horse_seat " + W3CTestHsName(k) + " VehicleHorse " + W3CTestBool(act) + ", graphs "
		+ W3CTestHsGraphs(npc) + ", MountType " + W3CTestBool(npc.SetBehaviorVariable('MountType', 0))
		+ ", isPassenger " + W3CTestBool(npc.SetBehaviorVariable('isPassenger', 0))
		+ ", rider " + W3CTestBool(npc.SetBehaviorVariable('rider', 1)) + ", isCart " + W3CTestBool(npc.SetBehaviorVariable('isCart', 0))
		+ ", attached " + W3CTestBool(attach));
}

@addMethod(CR4Player)
function W3CTestHorseSeat() : bool
{
	var k : int;
	var waited : float;

	waited = w3cTestTime - w3cHsSince;
	if (w3cHsPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		w3cHsNpc.Resize(2);
		w3cHsHorse.Resize(2);
		w3cHsMounted.Resize(2);
		LogChannel('W3C', "W3C-TEST-INFO horse_seat player graphs " + W3CTestHsGraphs(this));
		W3CTestHsSpawn(0);
		W3CTestHsSpawn(1);
		w3cHsPhase = 1;
		w3cHsSince = w3cTestTime;
	}
	else if (w3cHsPhase == 1 && waited >= 3.0)
	{
		for (k = 0; k < 2; k += 1)
		{
			if (!w3cHsNpc[k] || !w3cHsHorse[k])
				return W3CTestGhostFail(W3CTestHsName(k) + " did not spawn");
			W3CTestHsSeat(k);
		}
		w3cHsPhase = 2;
		w3cHsSince = w3cTestTime;
	}
	else if (w3cHsPhase == 2)
	{
		for (k = 0; k < 2; k += 1)  // vanilla raises it after the latent ActivateBehaviors: retried every tick for 3 s
		{
			if (!w3cHsMounted[k] && w3cHsNpc[k].RaiseForceEvent('InstantMount'))
			{
				w3cHsMounted[k] = true;
				LogChannel('W3C', "W3C-TEST-INFO horse_seat " + W3CTestHsName(k) + " InstantMount true after "
					+ FloatToStringPrec(waited, 2) + " s");
			}
		}
		if (waited >= 3.0)
		{
			for (k = 0; k < 2; k += 1)
			{
				if (!w3cHsMounted[k])
					LogChannel('W3C', "W3C-TEST-INFO horse_seat " + W3CTestHsName(k) + " InstantMount false for 3 s, without test check "
						+ W3CTestBool(w3cHsNpc[k].RaiseForceEventWithoutTestCheck('InstantMount')));
			}
			w3cHsPhase = 3;
			w3cHsSince = w3cTestTime;
		}
	}
	else if (w3cHsPhase == 3 && waited >= 3.0)
	{
		for (k = 0; k < 2; k += 1)
			LogChannel('W3C', "W3C-TEST-INFO horse_seat " + W3CTestHsName(k) + " after: graphs " + W3CTestHsGraphs(w3cHsNpc[k])
				+ ", rider var " + FloatToStringPrec(w3cHsNpc[k].GetBehaviorVariable('rider'), 1) + ", "
				+ W3CTestHsPelvis(w3cHsNpc[k], w3cHsHorse[k]));
		LogChannel('W3C', "W3C-TEST PASS horse_seat (spike: judge the pelvis heights above)");
		return true;
	}
	return false;
}

// horse_look (spike S3, group 83c): does a `rider` take the peer's look? Two riders 5 m ahead facing us, with our own
// equipped items (A), and with our head too and the template's own meshes hidden (B); shots on foot, then seated on their horses (the
// harness's screenshot watcher takes them on the "shot" lines). Judged by eye.
@addMethod(CR4Player)
function W3CTestHlSpawn(k : int) : void
{
	var npcT, horseT : CEntityTemplate;
	var tree : CAIHorseDoNothingAction;
	var pos : Vector;
	var side : float;

	side = 6.0;  // on the fixture's road, right ahead of the camera (straight ahead is the notice board's house)
	if (k == 1)
		side = 8.0;
	pos = GetWorldPosition() + VecFromHeading(GetHeading() - 55.0) * side;
	npcT = (CEntityTemplate)LoadResource('rider');
	horseT = (CEntityTemplate)LoadResource('horse');
	w3cHsNpc[k] = (CNewNPC)theGame.CreateEntity(npcT, pos, EulerAngles(0, GetHeading() + 125.0, 0), true, false, false,
		PM_DontPersist);
	w3cHsHorse[k] = (CNewNPC)theGame.CreateEntity(horseT, pos + VecFromHeading(GetHeading() - 55.0) * 5.0,
		EulerAngles(0, GetHeading() + 180.0, 0), true, false, false, PM_DontPersist);
	if (w3cHsHorse[k])
	{
		w3cHsHorse[k].SetImmortalityMode(AIM_Invulnerable, AIC_Default, true);
		w3cHsHorse[k].GetHorseComponent().SetMountableByPlayer(false);
		tree = new CAIHorseDoNothingAction in w3cHsHorse[k];
		tree.OnCreated();
		w3cHsHorse[k].ForceAIBehavior(tree, BTAP_AboveEmergency2);
	}
	if (w3cHsNpc[k])
		W3CPuppetNeutralise(w3cHsNpc[k]);  // the rider template is a hostile guard
}

@addMethod(CR4Player)
function W3CTestHlDress(k : int) : void
{
	var own, ids : array<SItemUniqueId>;
	var inv : CInventoryComponent;
	var i : int;
	var item : name;
	var worn : string;
	var own_meshes : array<CComponent>;

	inv = w3cHsNpc[k].GetInventory();
	GetInventory().GetAllItems(own);
	for (i = 0; i < own.Size(); i += 1)
	{
		item = GetInventory().GetItemName(own[i]);
		if (!GetInventory().IsItemMounted(own[i]) || (k == 0 && GetInventory().GetItemCategory(own[i]) == 'head'))
			continue;  // B also takes our head
		ids = inv.AddAnItem(item, 1);
		if (ids.Size() > 0)
		{
			inv.MountItem(ids[0]);
			worn += " " + NameToString(item) + "(" + NameToString(GetInventory().GetItemCategory(own[i])) + ")";
		}
	}
	if (k == 1)  // B: the template's own meshes (the guard's outfit and head) hidden, only the mounted items show
	{
		own_meshes = w3cHsNpc[k].GetComponentsByClassName('CDrawableComponent');
		for (i = 0; i < own_meshes.Size(); i += 1)
			((CDrawableComponent)own_meshes[i]).SetVisible(false);
		worn += ", own drawables hidden " + IntToString(own_meshes.Size());
	}
	LogChannel('W3C', "W3C-TEST-INFO horse_look rider " + IntToString(k) + " wears" + worn);
}

// Every mounted item of rider k has its entity (the item meshes load after AddAnItem and MountItem).
@addMethod(CR4Player)
function W3CTestHlLoaded(k : int) : bool
{
	var inv : CInventoryComponent;
	var ids : array<SItemUniqueId>;
	var i : int;

	inv = w3cHsNpc[k].GetInventory();
	inv.GetAllItems(ids);
	for (i = 0; i < ids.Size(); i += 1)
		if (inv.IsItemMounted(ids[i]) && !inv.GetItemEntityUnsafe(ids[i]))
			return false;
	return true;
}

@addMethod(CR4Player)
function W3CTestHorseLook() : bool
{
	var k : int;
	var waited : float;

	waited = w3cTestTime - w3cHsSince;
	if (w3cHsPhase == 0)
	{
		SetImmortalityMode(AIM_Invulnerable, AIC_Default);
		w3cHsNpc.Resize(2);
		w3cHsHorse.Resize(2);
		for (k = 0; k < 2; k += 1)
			W3CTestHlSpawn(k);
		w3cHsPhase = 1;
		w3cHsSince = w3cTestTime;
	}
	else if (w3cHsPhase == 1 && waited >= 2.0)
	{
		for (k = 0; k < 2; k += 1)
		{
			if (!w3cHsNpc[k] || !w3cHsHorse[k])
				return W3CTestGhostFail("rider " + IntToString(k) + " did not spawn");
			W3CTestHlDress(k);
		}
		w3cHsPhase = 2;
		w3cHsSince = w3cTestTime;
	}
	else if (w3cHsPhase == 2 && !w3cHlReady && W3CTestHlLoaded(1))
	{
		w3cHlReady = true;
		LogChannel('W3C', "W3C-TEST-INFO horse_look rider 1 items loaded " + FloatToStringPrec(waited, 2) + " s after dressing");
	}
	else if (w3cHsPhase == 2 && waited >= 4.0)
	{
		LogChannel('W3C', "W3C-TEST-INFO shot foot");
		w3cHsPhase = 3;
		w3cHsSince = w3cTestTime;
	}
	else if (w3cHsPhase == 3 && waited >= 2.0)
	{
		for (k = 0; k < 2; k += 1)
		{
			W3CTestHsSeat(k);
			LogChannel('W3C', "W3C-TEST-INFO horse_look rider " + IntToString(k) + " InstantMount "
				+ W3CTestBool(w3cHsNpc[k].RaiseForceEventWithoutTestCheck('InstantMount')));
		}
		w3cHsPhase = 4;
		w3cHsSince = w3cTestTime;
	}
	else if (w3cHsPhase == 4 && waited >= 4.0)
	{
		for (k = 0; k < 2; k += 1)
			LogChannel('W3C', "W3C-TEST-INFO horse_look rider " + IntToString(k) + " " + W3CTestHsPelvis(w3cHsNpc[k], w3cHsHorse[k]));
		LogChannel('W3C', "W3C-TEST-INFO shot mounted");
		w3cHsPhase = 5;
		w3cHsSince = w3cTestTime;
	}
	else if (w3cHsPhase == 5 && waited >= 2.0)
	{
		w3cHsNpc[0].SetHideInGame(true);  // a hide/show swap: do the rider's items hide with it?
		w3cHsHorse[0].SetHideInGame(true);
		w3cHsPhase = 6;
		w3cHsSince = w3cTestTime;
	}
	else if (w3cHsPhase == 6 && waited >= 2.0)
	{
		LogChannel('W3C', "W3C-TEST-INFO shot hidden");
		w3cHsPhase = 7;
		w3cHsSince = w3cTestTime;
	}
	else if (w3cHsPhase == 7 && waited >= 2.0)
	{
		w3cHsNpc[0].SetHideInGame(false);
		w3cHsHorse[0].SetHideInGame(false);
		w3cHsPhase = 8;
		w3cHsSince = w3cTestTime;
	}
	else if (w3cHsPhase == 8 && waited >= 0.5)
	{
		LogChannel('W3C', "W3C-TEST-INFO shot shown");
		w3cHsPhase = 9;
		w3cHsSince = w3cTestTime;
	}
	else if (w3cHsPhase == 9 && waited >= 3.0)
	{
		LogChannel('W3C', "W3C-TEST PASS horse_look (spike: judge the shots)");
		return true;
	}
	return false;
}

// puppet_noai (83f): the orbiter walks round us at 2.5 m. With its AI stopped the puppet must still face where it walks
// (W3CPuppetFace) and must not react to us: from 30 s on we hold the steel sword drawn (an NPC's AI cowers or backs
// away), and the puppet stays on its peer's track as well as in the 30 s before (at most 1 m farther off, and 3 m is always fine) until 60 s. Facing: the mean of
// |puppet heading - its move direction| over the samples where it moves above 0.5 m/s, under 45 degrees.
@addField(CR4Player)
var w3cNoAiFacing : float;

@addField(CR4Player)
var w3cNoAiWaiting : bool;

@addField(CR4Player)
var w3cNoAiOffBefore : float;

@addField(CR4Player)
var w3cNoAiOffAfter : float;

@addField(CR4Player)
var w3cNoAiSamples : int;

@addField(CR4Player)
var w3cNoAiDrawn : bool;

@addField(CR4Player)
var w3cNoAiHeld : bool;

@addMethod(CR4Player)
function W3CTestPuppetNoAI() : bool
{
	var id : int;
	var npc : CNewNPC;
	var v : Vector;
	var off : float;
	var item : SItemUniqueId;

	if (!w3cNoAiWaiting)
	{
		w3cNoAiWaiting = true;
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");  // the harness starts the orbiter on it
	}
	id = W3CTestAnyPuppet();
	if (id == 0)
	{
		if (w3cTestTime > 60.0)
			return W3CTestGhostFail("no puppet after 60 s");
		return false;
	}
	npc = w3cPuppets[id];
	v = npc.GetMovingAgentComponent().GetVelocity();
	if (VecLength2D(v) > 0.5)
	{
		w3cNoAiFacing += AbsF(AngleDistance(npc.GetHeading(), VecHeading(v)));
		w3cNoAiSamples += 1;
	}
	if (w3cTestTime >= 30.0 && !w3cNoAiDrawn)
	{
		w3cNoAiDrawn = true;
		OnEquipMeleeWeapon(PW_Steel, true);
		LogChannel('W3C', "W3C-TEST-INFO puppet_noai steel sword drawn, facing so far "
			+ FloatToStringPrec(w3cNoAiFacing / MaxF(1.0, (float)w3cNoAiSamples), 0) + " over " + IntToString(w3cNoAiSamples));
	}
	if (w3cTestTime >= 32.0 && !w3cNoAiHeld)
	{
		w3cNoAiHeld = GetInventory().GetItemEquippedOnSlot(EES_SteelSword, item) && GetInventory().IsItemHeld(item);
		if (!w3cNoAiHeld && w3cTestTime >= 35.0)
			return W3CTestGhostFail("our steel sword is not drawn 5 s after OnEquipMeleeWeapon");
	}
	// The orbit catches on the scenery twice a lap (the puppet stands, then catches up: up to 3.4 m off, seen before
	// any sword, 2026-12-20): the sword must not make it worse than the 30 s before it.
	off = VecDistance2D(npc.GetWorldPosition(), w3cPuppetTarget[id]);
	if (w3cTestTime < 30.0)
		w3cNoAiOffBefore = MaxF(w3cNoAiOffBefore, off);
	else if (w3cTestTime >= 32.0)
		w3cNoAiOffAfter = MaxF(w3cNoAiOffAfter, off);
	if (w3cTestTime < 60.0)
		return false;
	LogChannel('W3C', "W3C-TEST-INFO puppet_noai off the track at most " + FloatToStringPrec(w3cNoAiOffBefore, 1) + " m before the sword, "
		+ FloatToStringPrec(w3cNoAiOffAfter, 1) + " m with it");
	if (w3cNoAiOffAfter > MaxF(3.0, w3cNoAiOffBefore + 1.0))
		return W3CTestGhostFail("sword drawn: the puppet went " + FloatToStringPrec(w3cNoAiOffAfter, 1) + " m off its peer's track");
	off = w3cNoAiFacing / MaxF(1.0, (float)w3cNoAiSamples);
	LogChannel('W3C', "W3C-TEST-INFO puppet_noai facing " + FloatToStringPrec(off, 0) + " over " + IntToString(w3cNoAiSamples)
		+ " samples");
	if (w3cNoAiSamples < 100 || off > 45.0)
		return W3CTestGhostFail("facing " + FloatToStringPrec(off, 0) + " degrees off its move direction over "
			+ IntToString(w3cNoAiSamples) + " samples");
	LogChannel('W3C', "W3C-TEST PASS puppet_noai");
	return true;
}

// horse_rider (T332): the orbiter walks, rides from 10 s, walks from 50 s, rides again from 85 s with its steel sword
// drawn and walks with it drawn from 115 s (--flags-at); at 25 s it changes its armour (a new item on the hidden puppet
// must not show over the horse). The drawn sword is in the rider's hand, then the puppet's. From 3 s
// after each change on: while it rides its rider sits in sight and the puppet is hidden, on foot the reverse. The
// screenshot watcher takes `riding`, `foot` and `riding2` (judged by eye: a seated rider in the peer's look, no second
// figure; the harness's watcher takes a series over half an orbit). PASS 8 s after the fourth with no wrong sample. (w3cGhostPhase, w3cGhostId as in ghost_toggle)
@addField(CR4Player)
var w3cRiderMounted : bool;  // the peer's mounted flag last seen

@addField(CR4Player)
var w3cRiderSince : float;  // test time it last changed

@addField(CR4Player)
var w3cRiderShots : int;  // screenshots asked for

@addMethod(CR4Player)
function W3CTestHorseRider() : bool
{
	var id : int;
	var mounted : bool;
	var t : float;

	id = W3CTestAnyPuppet();
	if (w3cGhostPhase == 0)
	{
		if (id != 0)
			return W3CTestGhostFail("puppet " + IntToString(id) + " before any peer");
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");
		w3cGhostPhase = 1;
		return false;
	}
	if (w3cGhostPhase == 1)
	{
		if (id == 0)
		{
			if (w3cTestTime > 120.0)
				return W3CTestGhostFail("no puppet within 120 s");
			return false;
		}
		LogChannel('W3C', "W3C-TEST-INFO puppet up " + IntToString(id));
		w3cGhostPhase = 2;
		w3cGhostId = id;
		w3cRiderMounted = false;
		w3cRiderSince = w3cTestTime;
		return false;
	}
	id = w3cGhostId;
	if (!W3CPuppetUp(id))
		return W3CTestGhostFail("puppet " + IntToString(id) + " gone");
	if (!w3cPuppetRider[id])
		return W3CTestGhostFail("no rider for puppet " + IntToString(id));
	mounted = w3cPuppetMounted[id];
	if (mounted != w3cRiderMounted)
	{
		w3cRiderMounted = mounted;
		w3cRiderSince = w3cTestTime;
		LogChannel('W3C', "W3C-TEST-INFO horse_rider peer mounted " + W3CTestBool(mounted));
	}
	t = w3cTestTime - w3cRiderSince;
	if (t < 3.0)
		return false;
	if (W3CPuppetRiderShown(id) != mounted)
		return W3CTestGhostFail("rider in sight " + W3CTestBool(W3CPuppetRiderShown(id)) + " " + FloatToStringPrec(t, 1)
			+ " s after the peer's mounted flag became " + W3CTestBool(mounted));
	if (t < 5.0)
		return false;
	if (mounted && w3cRiderShots == 0 && t >= 17.0)  // after the armour change
		LogChannel('W3C', "W3C-TEST-INFO shot riding");
	else if (!mounted && w3cRiderShots == 1)
		LogChannel('W3C', "W3C-TEST-INFO shot foot");
	else if (mounted && w3cRiderShots == 2)
		LogChannel('W3C', "W3C-TEST-INFO shot riding2");
	else if (w3cRiderShots == 3 && mounted && t >= 8.0)  // steel drawn on the horse: in the rider's hand
	{
		if (!W3CTestHolds(w3cPuppetRider[id], 'Long Steel Sword'))
			return W3CTestGhostFail("the rider does not hold the drawn steel sword " + FloatToStringPrec(t, 1) + " s on");
		LogChannel('W3C', "W3C-TEST-INFO horse_rider rider holds the steel sword");
	}
	else if (w3cRiderShots == 4 && !mounted && t >= 8.0)  // off the horse, still drawn: in the puppet's hand
	{
		if (!W3CTestHolds(w3cPuppets[id], 'Long Steel Sword'))
			return W3CTestGhostFail("the puppet does not hold the drawn steel sword after the ride");
		LogChannel('W3C', "W3C-TEST PASS " + NameToString(theGame.W3CTestWorldScenario()));  // horse_rider or horse_rider_bare
		return true;
	}
	else
		return false;
	w3cRiderShots += 1;
	return false;
}

@addField(CR4Player)
var w3cPwPhase : int;

@addField(CR4Player)
var w3cPwAt : float;

@addField(CR4Player)
var w3cPwDiffer : int;

// The first character where two strings differ, -1 when equal (no text logged).
function W3CTestPwDiffer(a, b : string) : int
{
	var i : int;

	for (i = 0; i < StrLen(a) && i < StrLen(b); i += 1)
	{
		if (StrMid(a, i, 1) != StrMid(b, i, 1))
			return i;
	}
	if (StrLen(a) != StrLen(b))
		return i;
	return -1;
}

// pw_input (spike M15): the plugin reads the typed session password from the game window. Phase 0 starts typing and
// sends game keys (map, inventory, journal), a Backspace and Esc: cancelled within 15 s, the game still unpaused (no
// menu took the keys). Phase 1 types the test password (Polish letters as Unicode) and Enter: joined within 30 s with
// the code the launcher derives from it. True when the scenario ended (PASS or FAIL logged).
@addMethod(CR4Player)
function W3CTestPwInput() : bool
{
	var pw : int;

	if (W3C_NetReady() == 0)
	{
		if (w3cTestTime > 20.0)
		{
			LogChannel('W3C', "W3C-TEST FAIL pw_input: no relay");
			return true;
		}
		return false;
	}
	pw = W3C_PwState();
	if (w3cPwPhase == 0)
	{
		if (W3C_PwBegin() != 1)
		{
			LogChannel('W3C', "W3C-TEST FAIL pw_input: W3C_PwBegin refused");
			return true;
		}
		W3C_PwTest(0);
		w3cPwPhase = 1;
		w3cPwAt = w3cTestTime;
		return false;
	}
	if (theGame.IsPaused() || theGame.GetGuiManager().IsAnyMenu())
	{
		LogChannel('W3C', "W3C-TEST FAIL pw_input: a menu opened while typing (phase " + IntToString(w3cPwPhase) + ")");
		return true;
	}
	if (w3cPwPhase == 1)
	{
		if (pw == 4)
		{
			LogChannel('W3C', "W3C-TEST-INFO pw cancelled, game keys did not reach the game");
			if (W3C_PwBegin() != 1)
			{
				LogChannel('W3C', "W3C-TEST FAIL pw_input: second W3C_PwBegin refused");
				return true;
			}
			W3C_PwTest(1);
			AddTimer('W3CPwTimer', 0.1, true);  // the menu's display of the typed text
			w3cPwPhase = 2;
			w3cPwAt = w3cTestTime;
		}
		else if (w3cTestTime - w3cPwAt > 15.0)
		{
			LogChannel('W3C', "W3C-TEST FAIL pw_input: not cancelled, state " + IntToString(pw) + " typed " + IntToString(W3C_PwLen()));
			return true;
		}
		return false;
	}
	if (w3cPwPhase == 2 && pw == 1 && W3C_PwLen() == 20)
	{
		w3cPwPhase = 3;  // all typed, Enter comes 8 s later: the screen shows the text now
		LogChannel('W3C', "W3C-TEST-INFO shot pw_typed");  // the harness's screenshot watcher: the text on the screen
		w3cPwDiffer = W3CTestPwDiffer(W3CPwText(), "Za&#380;&#243;&#322;&#263; g&#281;&#347;l&#261; ja&#378;&#324; 42");  // judged at the join: the shot comes first
	}
	if (pw == 0 && w3cPwPhase == 3)  // W3CPwTimer showed the outcome first and acknowledged it
		pw = 3;
	if (pw == 3 && w3cPwDiffer >= 0)
	{
		LogChannel('W3C', "W3C-TEST FAIL pw_input: the text on the screen differs from the typed one at character "
			+ IntToString(w3cPwDiffer));
		return true;
	}
	if (pw == 3)
	{
		if (W3CMenuPluginCode() == "64bc4af6fb327702")
			LogChannel('W3C', "W3C-TEST PASS pw_input");
		else
			LogChannel('W3C', "W3C-TEST FAIL pw_input: the plugin's code is not the test password's");
		return true;
	}
	if (w3cTestTime - w3cPwAt > 30.0 || (pw != 1 && pw != 2))
	{
		LogChannel('W3C', "W3C-TEST FAIL pw_input: state " + IntToString(pw) + " typed " + IntToString(W3C_PwLen()));
		return true;
	}
	return false;
}

// coop_menu (T304): the pause menu has a Co-op entry after Options, and it opens the options panel with the W3Coop
// group. Driven from CR4Game.OnTick: the menu pauses the world. Phases 1 waiting, 2 menu open, 3 entry checked (shot),
// 4 entry activated, 5 panel checked (shot), then the menu closes.
@addMethod(CR4Game)
function W3CTestCoopMenu() : void
{
	var now : float;
	var root : CR4Menu;
	var menu : CR4IngameMenu;

	if (!w3cTestWorldUp || thePlayer.w3cTestDone)
		return;
	now = (float)GetLocalTimeAsMilliseconds() / 1000.0;  // wall time: engine time stops while paused
	if (w3cNpPhase == 0)
	{
		w3cNpPhase = 1;
		w3cNpSince = now;
		return;
	}
	if (w3cNpPhase == 1 && now - w3cNpSince >= 5.0 && !IsFading())
	{
		RequestMenu('CommonIngameMenu');
		w3cNpPhase = 2;
		w3cNpSince = now;
		return;
	}
	if (w3cNpPhase < 2 || now - w3cNpSince < 3.0)
		return;
	root = GetGuiManager().GetRootMenu();
	if (root)
		menu = (CR4IngameMenu)root.GetSubMenu();
	if (!menu)
	{
		W3CTestCoopMenuEnd("the pause menu is not open");
		return;
	}
	w3cNpSince = now;
	if (w3cNpPhase == 2)
	{
		if (thePlayer.W3CMenuCoopGet(false) <= 0)
		{
			W3CTestCoopMenuEnd("no Co-op entry in the pause menu");
			return;
		}
		LogChannel('W3C', "W3C-TEST-INFO coop_menu entry at " + IntToString(thePlayer.W3CMenuCoopGet(false)));
		LogChannel('W3C', "W3C-TEST-INFO shot coop_entry");
		w3cNpPhase = 3;
	}
	else if (w3cNpPhase == 3)
	{
		menu.W3CMenuCoopActivate();  // as a click on the entry
		w3cNpPhase = 4;
	}
	else if (w3cNpPhase == 4)
	{
		if (thePlayer.W3CMenuCoopGet(true) <= 0)
		{
			W3CTestCoopMenuEnd("the Co-op entry opened no W3Coop panel");
			return;
		}
		LogChannel('W3C', "W3C-TEST-INFO coop_menu panel entries " + IntToString(thePlayer.W3CMenuCoopGet(true)));
		LogChannel('W3C', "W3C-TEST-INFO shot coop_panel");
		w3cNpPhase = 5;
	}
	else
	{
		GetGuiManager().GetRootMenu().CloseMenu();
		W3CTestCoopMenuEnd("");
	}
}

@addMethod(CR4Game)
function W3CTestCoopMenuEnd(reason : string) : void
{
	if (reason == "")
		LogChannel('W3C', "W3C-TEST PASS coop_menu");
	else
		LogChannel('W3C', "W3C-TEST FAIL coop_menu: " + reason);
	thePlayer.W3CTestSetDone();
	RequestExit();
}

@addField(CR4Game)
var w3cPlIdx : int;

// The tab open in the root menu (CommonMenu's submenu), '' for none.
@addMethod(CR4Game)
function W3CTestOpenTab() : name
{
	var sub : CMenu;

	if (!GetGuiManager().GetRootMenu())
		return '';
	sub = GetGuiManager().GetRootMenu().GetSubMenu();
	if (!sub)
		return '';
	return sub.GetMenuName();
}

// The panels panel_nopause opens (T382), in order; '' past the last.
function W3CPlName(i : int) : name
{
	switch (i)
	{
		case 0: return 'CharacterMenuDupe';
		case 1: return 'AlchemyMenu';
		case 2: return 'JournalQuestMenu';
	}
	return '';
}

// panel_nopause (T382): with the orbiter's puppet up, opens each panel W3CPlName names with the CommonMenu around it, as
// the hotkeys do; 3 s on the world must run with the panel still open, then it closes and the next one opens.
@addMethod(CR4Game)
function W3CTestPanelNoPause() : void
{
	var now : float;
	var panel : string;

	if (!w3cTestWorldUp || thePlayer.w3cTestDone)
		return;
	now = (float)GetLocalTimeAsMilliseconds() / 1000.0;
	panel = NameToString(W3CPlName(w3cPlIdx));
	if (w3cNpPhase == 0)
	{
		w3cPlIdx = 0;
		W3CTestNoPauseMark(1, "panels");
		LogChannel('W3C', "W3C-TEST-INFO waiting for peer");  // starts the orbiter
	}
	else if (w3cNpPhase == 1 && thePlayer.W3CTestAnyPuppet() != 0 && W3CMenuOthers() && !IsFading())
	{
		W3CTestNoPauseMark(2, "open " + panel);
		RequestMenuWithBackground(W3CPlName(w3cPlIdx), 'CommonMenu');
	}
	else if (w3cNpPhase == 1 && now - w3cNpSince >= 120.0)
		W3CTestPanelNoPauseEnd(false, "no peer within 120 s");
	else if (w3cNpPhase == 2 && now - w3cNpSince >= 3.0)
	{
		if (!GetGuiManager().GetRootMenu())
			W3CTestPanelNoPauseEnd(false, panel + " did not open");
		else if (W3CTestOpenTab() != W3CPlName(w3cPlIdx))  // CommonMenu may open on another tab
			W3CTestPanelNoPauseEnd(false, panel + " is not the open tab (" + NameToString(W3CTestOpenTab()) + ")");
		else if (IsPaused() || GameTimeToSeconds(GetGameTime()) <= w3cNpGameTime || thePlayer.w3cTestTime <= w3cNpTestTime)
			W3CTestPanelNoPauseEnd(false, panel + " pauses the world 3 s on (game +"
				+ IntToString(GameTimeToSeconds(GetGameTime()) - w3cNpGameTime) + " s, timers +"
				+ FloatToStringPrec(thePlayer.w3cTestTime - w3cNpTestTime, 1) + " s)");
		else
		{
			W3CTestNoPauseMark(3, panel + " open and the world on");
			GetGuiManager().GetRootMenu().CloseMenu();
		}
	}
	else if (w3cNpPhase == 3 && now - w3cNpSince >= 3.0 && !IsFading())
	{
		w3cPlIdx += 1;
		if (W3CPlName(w3cPlIdx) == '')
			W3CTestPanelNoPauseEnd(true, "");
		else
		{
			W3CTestNoPauseMark(2, "open " + NameToString(W3CPlName(w3cPlIdx)));
			RequestMenuWithBackground(W3CPlName(w3cPlIdx), 'CommonMenu');
		}
	}
}

@addMethod(CR4Game)
function W3CTestPanelNoPauseEnd(pass : bool, reason : string) : void
{
	if (GetGuiManager().GetRootMenu())
		GetGuiManager().GetRootMenu().CloseMenu();
	if (pass)
		LogChannel('W3C', "W3C-TEST PASS panel_nopause");
	else
		LogChannel('W3C', "W3C-TEST FAIL panel_nopause: " + reason);
	thePlayer.W3CTestSetDone();
	RequestExit();
}
