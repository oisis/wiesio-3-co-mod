// Sends the player's own state to the plugin every frame; the plugin rate-limits to 20 Hz (docs/re/native-bridge.md).

// Wire values of STATE.area: never renumber, append only. 0 = none or unknown (AN_Undefined, AN_CombatTestLevel).
// Names: vanilla scripts, engine/sound.ws InitializeAreaMusic and the other users of AN_*.
function W3CAreaCode(area : name) : int
{
	switch (area)
	{
		case 'AN_Prologue_Village':
			return 1;
		case 'AN_Prologue_Village_Winter':
			return 2;
		case 'AN_Velen':
			return 3;
		case 'AN_NMLandNovigrad':
			return 4;
		case 'AN_Skellige_ArdSkellig':
			return 5;
		case 'AN_Kaer_Morhen':
			return 6;
		case 'AN_Wyzima':
			return 7;
		case 'AN_Island_of_Myst':
			return 8;
		case 'AN_Spiral':
			return 9;
		case 'AN_Dlc_Bob':
			return 10;
		case 'AN_Bob':
			return 11;
		default:
			return 0;
	}
}

@addMethod(CR4Player)
timer function W3CNetTick(dt : float, id : int) : void
{
	var pos : Vector;
	var speed : float;
	var area : int;

	pos = GetWorldPosition();
	speed = VecLength2D(GetMovingAgentComponent().GetVelocity());
	area = W3CAreaCode(theGame.GetCommonMapManager().GetCurrentArea());
	W3C_SetState(pos.X, pos.Y, pos.Z, GetHeading(), speed, area);
	W3CPuppetTick(area);
}

// The only CR4Player.OnSpawned wrap of the mod: every timer of ours is added here.
@wrapMethod(CR4Player)
function OnSpawned(spawnData : SEntitySpawnData) : void
{
	wrappedMethod(spawnData);
	if (W3C_Status() != 0)
		AddTimer('W3CNetTick', 0.f, true);
	if (theGame.W3CTestWorldScenario() != '')
		AddTimer('W3CTestTick', 0.f, true);
}
