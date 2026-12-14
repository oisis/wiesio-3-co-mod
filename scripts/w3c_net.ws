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

// Last status the player was told about; on the game object so a load does not repeat it. 0 = none yet.
@addField(CR4Game)
var w3cNetShownStatus : int;

// Player id of the last "joined" notification: a re-join between two frames can change the id without a status change.
@addField(CR4Game)
var w3cNetShownId : int;

// Number of notifications shown (read by the version_mismatch and relay_down scenarios).
@addField(CR4Game)
var w3cNetNotices : int;

function W3CNetStatusText(status : int) : string
{
	switch (status)
	{
		case 2:
			return "Co-op: joined as Player " + IntToString(W3C_PlayerId());
		case 1:
			return "Co-op: connection lost, reconnecting";
		case -1:
			return "Co-op: the relay runs another mod version";
		case -2:
			return "Co-op: no free slot, retrying";
		case -3:
			return "Co-op: relay unreachable, still trying";
		case -4:
			return "Co-op: relay address not found, still trying";
		default:
			return "";
	}
}

// One notification per status change once the HUD can show it. The first connect attempt (1) is not announced, nor is
// the one after the relay name finally resolved (-4): nothing was connected that could have been lost.
@addMethod(CR4Game)
function W3CNetNotify(status : int) : void
{
	var text : string;
	var id : int;

	id = W3C_PlayerId();
	if (status == 2 && id == 0)  // read between a re-join and its ACK: wait for the id
		return;
	if ((status == w3cNetShownStatus && (status != 2 || id == w3cNetShownId)) || IsLoadingScreenVideoPlaying() || !GetHud())
		return;
	if (status == 1 && (w3cNetShownStatus == 0 || w3cNetShownStatus == -4))
	{
		w3cNetShownStatus = 1;
		return;
	}
	w3cNetShownStatus = status;
	w3cNetShownId = id;
	text = W3CNetStatusText(status);
	if (text == "")
		return;
	LogChannel('W3C', "W3C status " + IntToString(status));
	GetGuiManager().ShowNotification(text);
	w3cNetNotices += 1;
}

@addMethod(CR4Game)
function W3CNetNotices() : int
{
	return w3cNetNotices;
}

// Horse position and engine time at the start of the speed window while mounted: a horse's GetVelocity mostly reads 0
// (T30) and its position moves in steps a few frames apart (T31), so its speed is the distance covered over >= 0.5 s.
@addField(CR4Player)
var w3cNetHorsePos : Vector;

@addField(CR4Player)
var w3cNetHorseTime : float;

@addField(CR4Player)
var w3cNetHorseSpeed : float;

@addMethod(CR4Player)
timer function W3CNetTick(dt : float, id : int) : void
{
	var horse : CNewNPC;
	var pos : Vector;
	var heading : float;
	var speed : float;
	var now : float;
	var area : int;
	var flags : int;

	theGame.W3CNetNotify(W3C_Status());
	area = W3CAreaCode(theGame.GetCommonMapManager().GetCurrentArea());
	horse = (CNewNPC)GetUsedVehicle();
	if (horse && IsUsingHorse(true))  // mounted (actor.ws: IsUsingHorse, GetUsedVehicle): send the horse
	{
		pos = horse.GetWorldPosition();
		heading = horse.GetHeading();
		now = theGame.GetEngineTimeAsSeconds();
		if (w3cNetHorseTime == 0.0 || now - w3cNetHorseTime >= 0.5)
		{
			if (w3cNetHorseTime > 0.0)
				w3cNetHorseSpeed = VecDistance2D(pos, w3cNetHorsePos) / (now - w3cNetHorseTime);
			w3cNetHorsePos = pos;
			w3cNetHorseTime = now;
		}
		speed = w3cNetHorseSpeed;
		flags = 1;  // W3C_STATE_MOUNTED, shared/protocol.h
	}
	else
	{
		w3cNetHorseTime = 0.0;
		w3cNetHorseSpeed = 0.0;
		pos = GetWorldPosition();
		heading = GetHeading();
		speed = VecLength2D(GetMovingAgentComponent().GetVelocity());
		flags = 0;
		if (IsSwimming())  // actor.ws:6764, true in the Swimming state (docs/re/witcherscript-api.md section 1.7)
			flags = 2;  // W3C_STATE_SWIMMING, shared/protocol.h
	}
	W3C_SetState(pos.X, pos.Y, pos.Z, heading, speed, area, flags);
	W3CPuppetTick(area);
}

// The only CR4Player.OnSpawned wrap of the mod: every timer of ours is added here.
@wrapMethod(CR4Player)
function OnSpawned(spawnData : SEntitySpawnData) : void
{
	wrappedMethod(spawnData);
	if (W3C_Status() != 0)  // also when rejected or unreachable: the tick tells the player
		AddTimer('W3CNetTick', 0.f, true);
	if (theGame.W3CTestWorldScenario() != '')
		AddTimer('W3CTestTick', 0.f, true);
}
