// World test mode (docs/test-automation.md): load the fixture save, then run the scenario from a player timer.
// Active only when the control file names a world scenario; normal play adds no timer and loads nothing.

function W3CIsWorldScenario(scenario : name) : bool
{
	return scenario == 'connect' || scenario == 'send_state' || scenario == 'ghost_leave';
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
		if (StrContains(saves[i].filename, "w3cfixture"))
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
	if (w3cTestPhase == 1 && GetEngineTimeAsSeconds() - w3cTestMenuTime >= 12.0)
		W3CTestLoadFixture();

	// The tutorial popup after the load pauses the world; nobody can close it here.
	if (w3cTestWorldUp && IsPausedForReason("tutorial"))
	{
		Unpause("tutorial");
		if (!w3cTestTutorialLogged)
		{
			w3cTestTutorialLogged = true;
			LogChannel('W3C', "W3C-TEST-INFO tutorial unpaused");
		}
	}
}

@wrapMethod(CR4Game)
function OnTick() : void
{
	wrappedMethod();
	W3CTestOnTick();
}

@addMethod(CR4Game)
function W3CTestOnWorldUp() : void
{
	if (w3cTestPhase == 2)
		w3cTestWorldUp = true;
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
	LogChannel('W3C', "W3C-TEST FAIL ghost_leave: " + reason);
	return true;
}

// The puppet is gone: it must have lived 5 s and vanished within 12 s of the peer's last new state.
// Not checked: the oneliner (CR4HudModuleOneliners.m_oneliners is private).
@addMethod(CR4Player)
function W3CTestGhostGone(now : float) : bool
{
	var up : float;
	var gap : float;

	up = now - w3cGhostUpTime;
	gap = now - W3CPuppetSeqTime(w3cGhostId);
	if (up < 5.0 || gap > 12.0)
		return W3CTestGhostFail("up " + FloatToStringPrec(up, 1) + " s, gone " + FloatToStringPrec(gap, 1) + " s after the last state");
	LogChannel('W3C', "W3C-TEST PASS ghost_leave");
	return true;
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
		LogChannel('W3C', "W3C-TEST-INFO puppet up " + IntToString(id));
	}
	else if (w3cGhostPhase == 1 && w3cTestTime > 120.0)
		return W3CTestGhostFail("no puppet within 120 s");
	else if (w3cGhostPhase == 2 && id == 0)
		return W3CTestGhostGone(now);
	if (w3cTestTime > 180.0)
		return W3CTestGhostFail("no result within 180 s");
	return false;
}

@addMethod(CR4Player)
timer function W3CTestTick(dt : float, id : int) : void
{
	var scenario : name;
	var status : int;
	var playerId : int;

	if (w3cTestDone || !theGame.W3CTestWorldReady())
		return;

	w3cTestTime += dt;
	scenario = theGame.W3CTestWorldScenario();
	if (scenario == 'connect')
	{
		status = W3C_Status();
		playerId = W3C_PlayerId();
		if (status == 2 && playerId > 0)
			LogChannel('W3C', "W3C-TEST PASS connect");
		else if (w3cTestTime > 10.0)
			LogChannel('W3C', "W3C-TEST FAIL connect: status " + IntToString(status) + " id " + IntToString(playerId));
		else
			return;
	}
	else if (scenario == 'send_state')
	{
		if (!W3CTestSendState())
			return;
	}
	else if (scenario == 'ghost_leave')
	{
		if (!W3CTestGhostLeave())
			return;
	}
	w3cTestDone = true;
	theGame.RequestExit();
}
