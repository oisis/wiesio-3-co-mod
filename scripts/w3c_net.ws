// Sends the player's own state to the plugin every frame; the plugin rate-limits to 20 Hz (docs/re/native-bridge.md).

// Wire values of STATE.area: never renumber, append only; the list ends at the first code without a name. 0 = none or
// unknown (AN_Undefined, AN_CombatTestLevel). Names: vanilla scripts, engine/sound.ws InitializeAreaMusic and the
// other users of AN_*.
function W3CAreaName(code : int) : name
{
	switch (code)
	{
		case 1:
			return 'AN_Prologue_Village';
		case 2:
			return 'AN_Prologue_Village_Winter';
		case 3:
			return 'AN_Velen';
		case 4:
			return 'AN_NMLandNovigrad';
		case 5:
			return 'AN_Skellige_ArdSkellig';
		case 6:
			return 'AN_Kaer_Morhen';
		case 7:
			return 'AN_Wyzima';
		case 8:
			return 'AN_Island_of_Myst';
		case 9:
			return 'AN_Spiral';
		case 10:
			return 'AN_Dlc_Bob';
		case 11:
			return 'AN_Bob';
		default:
			return '';
	}
}

function W3CAreaCode(area : name) : int
{
	var code : int;

	if (area == '')
		return 0;
	for (code = 1; W3CAreaName(code) != ''; code += 1)
	{
		if (W3CAreaName(code) == area)
			return code;
	}
	return 0;
}

// The area's name as the world map shows it, "" for none or an unknown code.
function W3CAreaDisplayName(code : int) : string
{
	var key : name;

	if (W3CAreaName(code) == '')
		return "";
	key = theGame.GetCommonMapManager().GetLocalisationNameFromAreaType(W3CAreaName(code));
	if (key == '')
		return "";
	return GetLocStringByKeyExt(NameToString(key));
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
		case 0:
			return "Co-op: offline";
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

// The next status is announced as if nothing was shown before: a session switch is not a lost connection.
@addMethod(CR4Game)
function W3CNetNoticeReset() : void
{
	w3cNetShownStatus = 0;
	w3cNetShownId = 0;
	W3CPeerNoticeReset(0);
}

@addMethod(CR4Game)
function W3CNetNotices() : int
{
	return w3cNetNotices;
}

// Horse or boat position and engine time at the start of the speed window: a horse's GetVelocity mostly reads 0 (T30)
// and its position moves in steps a few frames apart (T31), a boat's velocity reads 0 too (T54), so the speed is the
// distance covered over >= 0.5 s.
@addField(CR4Player)
var w3cNetVehiclePos : Vector;

@addField(CR4Player)
var w3cNetVehicleTime : float;

@addField(CR4Player)
var w3cNetVehicleSpeed : float;

// Own look (T48, docs/re/witcherscript-api.md "Puppet appearance"). Slots in the order of enum w3c_look_slot
// (shared/protocol.h): armour, trousers, boots, gloves, steel sword, silver sword, hair, steel and silver scabbard.
@addMethod(CR4Player)
function W3CLookItem(slot : int) : name
{
	var witcher : W3PlayerWitcher;
	var item : SItemUniqueId;
	var ids : array<SItemUniqueId>;
	var category : name;
	var i : int;

	witcher = GetWitcherPlayer();
	switch (slot)
	{
		case 0:
			if (witcher.GetItemEquippedOnSlot(EES_Armor, item))
				return GetInventory().GetItemName(item);
			return '';
		case 1:
			if (witcher.GetItemEquippedOnSlot(EES_Pants, item))
				return GetInventory().GetItemName(item);
			return '';
		case 2:
			if (witcher.GetItemEquippedOnSlot(EES_Boots, item))
				return GetInventory().GetItemName(item);
			return '';
		case 3:
			if (witcher.GetItemEquippedOnSlot(EES_Gloves, item))
				return GetInventory().GetItemName(item);
			return '';
		case 4:
			if (witcher.GetItemEquippedOnSlot(EES_SteelSword, item))
				return GetInventory().GetItemName(item);
			return '';
		case 5:
			if (witcher.GetItemEquippedOnSlot(EES_SilverSword, item))
				return GetInventory().GetItemName(item);
			return '';
		case 6:
			category = 'hair';
			break;
		case 7:
			category = 'steel_scabbards';
			break;
		default:
			category = 'silver_scabbards';
	}
	ids = GetInventory().GetItemsByCategory(category);
	for (i = 0; i < ids.Size(); i += 1)
	{
		if (GetInventory().IsItemMounted(ids[i]) && GetInventory().GetItemName(ids[i]) != 'Preview Hair')
			return GetInventory().GetItemName(ids[i]);
	}
	return '';
}

// Code of a printable ASCII character (32..126), 0 for anything else: scripts have no other way to read one (T48).
function W3CLookCharCode(c : string) : int
{
	var code : int;

	for (code = 32; code < 127; code += 1)
	{
		if (StrCmp(StrChar(code), c) == 0)
			return code;
	}
	return 0;
}

// Packs text for the plugin into `ints` ints, 4 character codes per int, low byte first (the natives unpack it, client/bridge.c).
// False, and all zeros, when it does not fit or has a character that is not printable ASCII.
function W3CPackName(text : string, ints : int, out v : array<int>) : bool
{
	var k, i, code, mul : int;

	v.Clear();
	v.Resize(ints);
	if (StrLen(text) > ints * 4)
		return false;
	for (k = 0; k < StrLen(text); k += 1)
	{
		code = W3CLookCharCode(StrMid(text, k, 1));
		if (code == 0)
		{
			v.Clear();
			v.Resize(ints);
			return false;
		}
		mul = 1;
		for (i = 0; i < k % 4; i += 1)
			mul *= 256;
		v[k / 4] += code * mul;
	}
	return true;
}

// Hands an item name to the plugin. A name the wire cannot carry (over 48 characters, not printable ASCII) goes as nothing.
function W3CLookSet(slot : int, item : name) : void
{
	var v : array<int>;

	if (item != '')
		W3CPackName(NameToString(item), 12, v);
	else
		v.Resize(12);
	W3C_SetLook(slot, v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9], v[10], v[11]);
}

// Last item handed to the plugin per look slot, and the engine time of the next check (once a second).
@addField(CR4Player)
var w3cLookSent : array<name>;

@addField(CR4Player)
var w3cLookNext : float;

@addMethod(CR4Player)
function W3CLookTick() : void
{
	var slot : int;
	var item : name;
	var now : float;

	now = theGame.GetEngineTimeAsSeconds();
	if (now < w3cLookNext || !GetWitcherPlayer())  // Ciri has none of Geralt's slots: the last look stays
		return;
	w3cLookNext = now + 1.0;
	if (w3cLookSent.Size() != 9)
	{
		w3cLookSent.Resize(9);
		for (slot = 0; slot < 9; slot += 1)  // a new player object: every slot once, the plugin may hold an older look
		{
			w3cLookSent[slot] = W3CLookItem(slot);
			W3CLookSet(slot, w3cLookSent[slot]);
		}
		return;
	}
	for (slot = 0; slot < 9; slot += 1)
	{
		item = W3CLookItem(slot);
		if (item != w3cLookSent[slot])
		{
			W3CLookSet(slot, item);
			w3cLookSent[slot] = item;
		}
	}
}

@addMethod(CR4Player)
timer function W3CNetTick(dt : float, id : int) : void
{
	var horse : CNewNPC;
	var vehicle : CGameplayEntity;
	var pos : Vector;
	var heading : float;
	var speed : float;
	var now : float;
	var area : int;
	var flags : int;
	var saving : bool;

	theGame.W3CNetNotify(W3C_Status());
	area = W3CAreaCode(theGame.GetCommonMapManager().GetCurrentArea());
	flags = 0;
	horse = (CNewNPC)GetUsedVehicle();
	if (horse && IsUsingHorse(true))  // mounted (actor.ws: IsUsingHorse, GetUsedVehicle): send the horse
	{
		vehicle = horse;
		flags = 1;  // W3C_STATE_MOUNTED, shared/protocol.h
	}
	else if ((W3Boat)GetUsedVehicle() && IsUsingBoat())  // at the helm or a passenger: GetUsedVehicle is the W3Boat (T54)
	{
		vehicle = GetUsedVehicle();
		flags = 4;  // W3C_STATE_SAILING
	}
	if (vehicle)
	{
		pos = vehicle.GetWorldPosition();
		heading = vehicle.GetHeading();
		now = theGame.GetEngineTimeAsSeconds();
		if (w3cNetVehicleTime == 0.0 || now - w3cNetVehicleTime >= 0.5)
		{
			if (w3cNetVehicleTime > 0.0)
				w3cNetVehicleSpeed = VecDistance2D(pos, w3cNetVehiclePos) / (now - w3cNetVehicleTime);
			w3cNetVehiclePos = pos;
			w3cNetVehicleTime = now;
		}
		speed = w3cNetVehicleSpeed;
	}
	else
	{
		flags = 0;
		w3cNetVehicleTime = 0.0;
		w3cNetVehicleSpeed = 0.0;
		pos = GetWorldPosition();
		heading = GetHeading();
		speed = VecLength2D(GetMovingAgentComponent().GetVelocity());
		if (IsSwimming())  // actor.ws:6764, true in the Swimming state (docs/re/witcherscript-api.md section 1.7)
			flags = 2;  // W3C_STATE_SWIMMING, shared/protocol.h
	}
	saving = w3cMobSaveAt > 0.0;
	flags += W3CHealthTick(saving);  // T139: before the STATE, which carries W3C_STATE_DOWN
	if (theGame.IsDialogOrCutscenePlaying())
		flags += 16;  // W3C_STATE_SCENE (T168): the others are told we talk
	flags += W3CNetSwordFlags();
	W3C_SetState(pos.X, pos.Y, pos.Z, heading, speed, area, flags + W3CHealthFlags() + W3CActionFlags(), W3CTimeOfDay(),
		W3CWeatherCode(GetWeatherConditionName()));
	if (theCamera)
		W3C_Listener(theCamera.GetCameraHeading());
	W3CLookTick();
	W3CPuppetTick(area);
	W3CWorldTick(area);
	W3CMobTick(area);
	theGame.W3CXpTick(area, pos);
}

// While the Esc menu pauses the world (T380) the player's timers stand still and W3CNetTick sets no state: until a partner
// is known, the plugin sends the last one on, so a partner who joins meanwhile hears us (and echoes us), and
// W3CMenuNoPause lifts the pause. Only where it will lift it: the Esc menu's own pause, not with the save panel's
// (IngameMenu) nor in a dialogue or cutscene; any other paused menu stays quiet, else the partner would see us come and
// go once known. Once a partner is known it stays quiet as before: a duel ends `quiet` (w3c_duel.ws). Only in a loaded
// world (IsActive, as sound.ws:581 checks before thePlayer), so the main menu after a quit stays quiet, and not under a
// loading screen.
@addMethod(CR4Game)
function W3CNetKeepState() : void
{
	if (IsPausedForReason("CR4CommonIngameMenu") && !IsPausedForReason("IngameMenu") && !IsDialogOrCutscenePlaying()
		&& IsActive() && thePlayer && !IsLoadingScreenVideoPlaying() && !W3CMenuOthers())
		W3C_KeepState();
}

// The only CR4Player.OnSpawned wrap of the mod: every timer of ours is added here.
@wrapMethod(CR4Player)
function OnSpawned(spawnData : SEntitySpawnData) : void
{
	wrappedMethod(spawnData);
	W3CDownModeOff();  // T139: a save that kept our knock-out mode dies as vanilla's again, co-op on or off
	// also when rejected or unreachable (the tick tells the player), and off with a relay (the options page can join)
	if (W3C_Status() != 0 || W3C_NetReady() == 1)
		AddTimer('W3CNetTick', 0.f, true);
	// the options page (scripts/w3c_menu.ws); tests set their session in the control file, except join_ingame
	if (theGame.GetInGameConfigWrapper().GetGroupIdx("W3Coop") >= 0
		&& (W3C_TestScenario() == '' || W3C_TestScenario() == 'join_ingame'
			|| W3C_TestScenario() == 'world_open' || W3C_TestScenario() == 'world_browse'
			|| W3C_TestScenario() == 'voice_hear' || W3C_TestScenario() == 'party_panel'
			|| W3C_TestScenario() == 'travel_peer' || W3C_TestScenario() == 'travel_world'
			|| W3C_TestScenario() == 'follow_peer' || W3C_TestScenario() == 'follow_world'))
		AddTimer('W3CMenuTimer', 1.0, true);
	if (W3C_PwState() != 0)  // the session password over a load: the text shows again and Esc works, or its outcome shows
		AddTimer('W3CPwTimer', 0.1, true);
	if (theGame.W3CTestWorldScenario() != '')
		AddTimer('W3CTestTick', 0.f, true);
}

// The drawn sword for the STATE (83e): W3C_STATE_STEEL 32 or W3C_STATE_SILVER 64 (shared/protocol.h), the equipped one
// that is held, as vanilla checks it (r4Player.ws:3068, inventoryComponent.ws:3238).
@addMethod(CR4Player)
function W3CNetSwordFlags() : int
{
	var inv : CInventoryComponent;
	var item : SItemUniqueId;

	inv = GetInventory();
	if (inv.GetItemEquippedOnSlot(EES_SteelSword, item) && inv.IsItemHeld(item))
		return 32;
	if (inv.GetItemEquippedOnSlot(EES_SilverSword, item) && inv.IsItemHeld(item))
		return 64;
	return 0;
}
