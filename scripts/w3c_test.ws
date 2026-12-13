// World test mode (docs/test-automation.md): load the fixture save, then run the scenario from a player timer.
// Active only when the control file names a world scenario; normal play adds no timer and loads nothing.

function W3CIsWorldScenario(scenario : name) : bool
{
	return scenario == 'connect';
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
	w3cTestDone = true;
	theGame.RequestExit();
}

@wrapMethod(CR4Player)
function OnSpawned(spawnData : SEntitySpawnData) : void
{
	wrappedMethod(spawnData);
	if (theGame.W3CTestWorldScenario() != '')
		AddTimer('W3CTestTick', 0.f, true);
}
