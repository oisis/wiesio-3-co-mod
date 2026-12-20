// The co-op options (T60, on the Gameplay page): config/w3coop.xml, installed into bin/config/r4game/user_config_matrix/pc/. The player
// turns Online on or off, picks the 16 hex digits of a session code, or turns New session on for a fresh code. The page
// keeps its values in the user settings, so the next start joins the same way. Facts: docs/re/witcherscript-api.md §9.
// The code admits anyone to the session: it is shown on the page and in one notification, never logged.

function W3CMenuDigitVar(k : int) : name
{
	switch (k)
	{
		case 0: return 'C0';
		case 1: return 'C1';
		case 2: return 'C2';
		case 3: return 'C3';
		case 4: return 'C4';
		case 5: return 'C5';
		case 6: return 'C6';
		case 7: return 'C7';
		case 8: return 'C8';
		case 9: return 'C9';
		case 10: return 'C10';
		case 11: return 'C11';
		case 12: return 'C12';
		case 13: return 'C13';
		case 14: return 'C14';
		case 15: return 'C15';
	}
	return '';
}

// The page's code as 16 hex digits, "" while a digit is unset (-1) or out of range, or all are 0 (no session).
function W3CMenuCode() : string
{
	var w : CInGameConfigWrapper;
	var code : string;
	var k : int;
	var d : int;

	w = theGame.GetInGameConfigWrapper();
	code = "";
	for (k = 0; k < 16; k += 1)
	{
		d = StringToInt(w.GetVarValue('W3Coop', W3CMenuDigitVar(k)), -1);
		if (d < 0 || d > 15)
			return "";
		code += StrMid("0123456789abcdef", d, 1);
	}
	if (code == "0000000000000000")
		return "";
	return code;
}

// Digit k (0 = highest) of the plugin's current code (W3C_CodeQuarter).
function W3CMenuPluginDigit(k : int) : int
{
	var q : int;
	var i : int;

	q = W3C_CodeQuarter(k / 4);
	for (i = k % 4; i < 3; i += 1)
		q = q / 16;
	return q % 16;
}

// The plugin's current code as 16 hex digits, "" when it has none.
function W3CMenuPluginCode() : string
{
	var code : string;
	var k : int;

	if (W3C_CodeQuarter(0) == 0 && W3C_CodeQuarter(1) == 0 && W3C_CodeQuarter(2) == 0 && W3C_CodeQuarter(3) == 0)
		return "";
	for (k = 0; k < 16; k += 1)
		code += StrMid("0123456789abcdef", W3CMenuPluginDigit(k), 1);
	return code;
}

// The plugin's current code onto the page; false when it has none.
function W3CMenuFill() : bool
{
	var w : CInGameConfigWrapper;
	var k : int;

	if (W3CMenuPluginCode() == "")
		return false;
	w = theGame.GetInGameConfigWrapper();
	for (k = 0; k < 16; k += 1)
		w.SetVarValue('W3Coop', W3CMenuDigitVar(k), IntToString(W3CMenuPluginDigit(k)));
	return true;
}

// Joins the page's code (16 hex digits) through W3C_Join, four 16-bit quarters.
function W3CMenuJoin(code : string) : void
{
	var q : array<int>;
	var k : int;

	q.Resize(4);
	for (k = 0; k < 16; k += 1)
		q[k / 4] = q[k / 4] * 16 + StrFindFirst("0123456789abcdef", StrMid(code, k, 1));
	W3C_Join(q[0], q[1], q[2], q[3]);
}

@addField(CR4Player)
var w3cMenuOnline : string;

@addField(CR4Player)
var w3cMenuSeenCode : string;

// The page was set to the plugin's code once this launch (CR4Game: it outlives the player across loads).
@addField(CR4Game)
var w3cMenuSynced : bool;

@addMethod(CR4Game)
function W3CMenuSynced() : bool
{
	var was : bool;

	was = w3cMenuSynced;
	w3cMenuSynced = true;
	return was;
}

// Open worlds (docs/tickets/m9-open-worlds.md): what the plugin was told (W3C_SetOpen), when we were first seen joined
// in this session (0 = not joined), and a Browse still waiting for its answer.
@addField(CR4Player)
var w3cMenuOpen : bool;

@addField(CR4Player)
var w3cMenuJoinedAt : float;

@addField(CR4Player)
var w3cMenuBrowsing : bool;

// OpenWorld was set to false once since this player was made (each launch and each loaded save): a toggle saved earlier
// never opens this session, and the plugin's latch never outlives what the page shows.
@addField(CR4Player)
var w3cMenuOpenInit : bool;

// Voice: what the plugin was told, as 1 + mode + 4 key + 32 volume + 128 mute (0 = nothing yet), and the mode it had.
@addField(CR4Player)
var w3cMenuVoiceSent : int;

@addField(CR4Player)
var w3cMenuVoiceMode : int;

// The 16-bit tag of a world (the first quarter of its code) as 4 hex digits, as New session shows it.
function W3CMenuTag(tag : int) : string
{
	var k : int;
	var text : string;

	for (k = 0; k < 4; k += 1)
	{
		text = StrMid("0123456789ABCDEF", tag % 16, 1) + text;
		tag = tag / 16;
	}
	return text;
}

// Why the page cannot go online: the plugin has networking off (a bad key in the ini, see the plugin log).
function W3CMenuNetOff() : void
{
	theGame.GetGuiManager().ShowNotification("Co-op: networking is off, see witcher3-coop.log");
}

// The session code changed under the player (digit, Online, New session, Join world), or a launch, a loaded save or a
// travel made a new player: the world is no longer open to the list. The plugin clears its latch on every session change
// too; this resets the toggle and the plugin, and tells the player when the toggle was on.
@addMethod(CR4Player)
function W3CMenuOpenOff(w : CInGameConfigWrapper) : void
{
	var was : bool;

	was = w3cMenuOpen;
	if (w.GetVarValue('W3Coop', 'OpenWorld') == "true")
	{
		w.SetVarValue('W3Coop', 'OpenWorld', "false");
		theGame.SaveUserSettings();
		was = true;
	}
	if (w3cMenuOpen)
		LogChannel('W3C', "W3C open world off");
	if (was)
		theGame.GetGuiManager().ShowNotification("Co-op: Open world is off again (session change, load or travel)");
	w3cMenuOpen = false;
	w3cMenuJoinedAt = 0;
	W3C_SetOpen(0);
	W3CMenuMutesOff(w);
	w3cMenuVoiceSent = 0;  // the next W3CMenuVoiceTick sends the settings and shows the mode notice again
	w3cMenuVoiceMode = 0;
}

// The page's Mute player toggle of player id (1..5): a name literal does not take a string.
function W3CMenuMuteVar(id : int) : name
{
	switch (id)
	{
		case 1: return 'MuteP1';
		case 2: return 'MuteP2';
		case 3: return 'MuteP3';
		case 4: return 'MuteP4';
		default: return 'MuteP5';
	}
}

// Mutes are for one session: the page's Mute player toggles go back to false with every session change and each new player.
@addMethod(CR4Player)
function W3CMenuMutesOff(w : CInGameConfigWrapper) : void
{
	var id : int;
	var was : bool;

	for (id = 1; id <= 5; id += 1)
	{
		if (w.GetVarValue('W3Coop', W3CMenuMuteVar(id)) == "true")
		{
			w.SetVarValue('W3Coop', W3CMenuMuteVar(id), "false");
			was = true;
		}
	}
	if (was)
		theGame.SaveUserSettings();
}

// The plugin's code (a new or a listed session) onto the page and Online on; false when the plugin has no code.
@addMethod(CR4Player)
function W3CMenuJoined(w : CInGameConfigWrapper) : bool
{
	if (!W3CMenuFill())
		return false;
	theGame.W3CNetNoticeReset();
	w.SetVarValue('W3Coop', 'Online', "true");
	w3cMenuOnline = "true";
	w3cMenuSeenCode = W3CMenuCode();
	W3CMenuOpenOff(w);
	return true;
}

// OpenWorld is on and we are the host (player 1, or nobody below us was heard in the 10 s since we joined) of the session
// the page shows: the world is open to the list. A player below whom someone is heard is not the host: the toggle goes back
// to false (refused, or closed if it was open). Within the 10 s, or with a page code that differs from the joined one
// (Online never used), it waits. With a New session or Join world pending it does nothing: W3CMenuJoined closes it.
@addMethod(CR4Player)
function W3CMenuOpenTick(w : CInGameConfigWrapper) : void
{
	var status, own : int;
	var now : float;
	var host, other, want : bool;

	status = W3C_Status();
	own = 0;
	host = false;
	other = false;
	now = theGame.GetEngineTimeAsSeconds();
	if (status != 2)
		w3cMenuJoinedAt = 0;
	else
	{
		if (w3cMenuJoinedAt == 0)
			w3cMenuJoinedAt = now;
		own = W3C_PlayerId();
		host = own == 1 || (own > 1 && W3CWorldAuthority() == 0 && now - w3cMenuJoinedAt >= 10.0);
		other = own > 1 && W3CWorldAuthority() != 0;
	}
	if (w.GetVarValue('W3Coop', 'NewSession') == "true" || w.GetVarValue('W3Coop', 'JoinWorld') == "true")
		return;
	if (other && w.GetVarValue('W3Coop', 'OpenWorld') == "true")
	{
		w.SetVarValue('W3Coop', 'OpenWorld', "false");
		theGame.SaveUserSettings();
		if (!w3cMenuOpen)
		{
			W3C_SetOpen(0);
			LogChannel('W3C', "W3C open world refused");
			theGame.GetGuiManager().ShowNotification("Co-op: only the host can open the world");
			return;
		}
	}
	want = host && w.GetVarValue('W3Coop', 'OpenWorld') == "true" && W3CMenuCode() == W3CMenuPluginCode();
	if (want && w3cMenuOpen)
	{
		W3C_SetOpen(1);  // again each tick: the plugin drops the latch when a membership ends (a pong timeout)
		return;
	}
	if (want == w3cMenuOpen)
		return;
	if (want)
	{
		if (W3C_SetOpen(1) != 1)  // the session changed under us: try again on the next tick
			return;
		w3cMenuOpen = true;
		LogChannel('W3C', "W3C open world on");
		theGame.GetGuiManager().ShowNotification("Co-op: your world " + StrUpper(StrMid(W3CMenuPluginCode(), 0, 4))
			+ " is open to the list");
	}
	else
	{
		W3C_SetOpen(0);
		w3cMenuOpen = false;
		LogChannel('W3C', "W3C open world off");
		theGame.GetGuiManager().ShowNotification("Co-op: world closed to the list; anyone who saw it can still join with its code until New session");
	}
}

// Windows VK code and display name of the Voice key option (unset '-1' reads as Mouse 4): XBUTTON1, XBUTTON2, CAPITAL, INSERT, PAUSE.
function W3CMenuVoiceKey(index : int) : int
{
	switch (index)
	{
		case 1: return 6;
		case 2: return 20;
		case 3: return 45;
		case 4: return 19;
		default: return 5;
	}
}

function W3CMenuVoiceKeyName(index : int) : string
{
	switch (index)
	{
		case 1: return "Mouse 5";
		case 2: return "Caps Lock";
		case 3: return "Insert";
		case 4: return "Pause";
		default: return "Mouse 4";
	}
}

// Voice options to the plugin once and whenever the mode, key, volume or a mute changes; a notice when the mode changes.
@addMethod(CR4Player)
function W3CMenuVoiceTick(w : CInGameConfigWrapper) : void
{
	var mode, key, volume, mute, bit, id, pack, cleared : int;

	mode = StringToInt(w.GetVarValue('W3Coop', 'Voice'), 0);  // unset reads -1: Off
	if (mode < 0 || mode > 3)
		mode = 0;
	key = StringToInt(w.GetVarValue('W3Coop', 'VoiceKey'), 0);
	if (key < 0 || key > 4)
		key = 0;
	volume = StringToInt(w.GetVarValue('W3Coop', 'VoiceVolume'), 3);  // unset reads -1: 100 %
	if (volume < 0 || volume > 3)
		volume = 3;
	cleared = W3C_VoiceCleared() / 2;  // bit 0 is player 1 from here on
	mute = 0;
	bit = 2;
	for (id = 1; id <= 5; id += 1)
	{
		if (w.GetVarValue('W3Coop', W3CMenuMuteVar(id)) == "true")
		{
			if (cleared % 2 == 1)  // another player took the slot: the plugin dropped this mute
			{
				w.SetVarValue('W3Coop', W3CMenuMuteVar(id), "false");
				theGame.GetGuiManager().ShowNotification("Co-op: player " + IntToString(id) + " changed, mute cleared");
			}
			else
				mute += bit;
		}
		cleared = cleared / 2;
		bit *= 2;
	}
	pack = 1 + mode + 4 * key + 32 * volume + 128 * mute;
	if (pack == w3cMenuVoiceSent)
		return;
	W3C_Voice(mode, W3CMenuVoiceKey(key), 25 * (volume + 1), mute);
	w3cMenuVoiceSent = pack;
	if (mode == w3cMenuVoiceMode)
		return;
	w3cMenuVoiceMode = mode;
	if (mode == 2)
		theGame.GetGuiManager().ShowNotification("Co-op: microphone is open, everyone in the session hears you");
	else if (mode == 1)
		theGame.GetGuiManager().ShowNotification("Co-op: push-to-talk on (" + W3CMenuVoiceKeyName(key) + ")");
	else if (mode == 0)
		theGame.GetGuiManager().ShowNotification("Co-op: voice off");
	else
		theGame.GetGuiManager().ShowNotification("Co-op: voice loopback test on");
}

// The answer to a Browse as queued notices: a header, then one per world (at most W3C_WORLDS_MAX = 4).
@addMethod(CR4Player)
function W3CMenuBrowseTick() : void
{
	var n, i, players : int;
	var text, area : string;

	if (!w3cMenuBrowsing)
		return;
	n = W3C_Worlds();
	if (n == -1)
		return;
	w3cMenuBrowsing = false;
	LogChannel('W3C', "W3C worlds " + IntToString(n));
	if (n < 0)
		theGame.GetGuiManager().ShowNotification("Co-op: no answer from the relay (down, or another mod version)");
	else if (n == 0)
		theGame.GetGuiManager().ShowNotification("Co-op: no open worlds");
	else
	{
		theGame.GetGuiManager().ShowNotification("Co-op: open worlds: " + IntToString(n) + " (pick one under World, then Join world)");
		for (i = 0; i < n; i += 1)
		{
			area = W3CAreaDisplayName(W3C_World(i, 0));
			if (area == "")
				area = "unknown area";
			players = W3C_World(i, 1);
			text = "World " + IntToString(i + 1) + ": " + W3CMenuTag(W3C_World(i, 2)) + ", " + area + ", " + IntToString(players);
			if (players == 1)
				text += " player";
			else
				text += " players";
			theGame.GetGuiManager().ShowNotification(text, 0, true);
		}
	}
}

// Every second while playing, not while a menu is open or the game paused: changes apply once it closes. New session
// draws a code, puts it on the page and goes online; Online true joins the page's code (again when a digit changes),
// false leaves. The ini's session (the launcher's session password) wins once per launch, whatever the page saved:
// the page gets its code and Online on. Not saved here; a later save of the settings keeps them, as after any join.
@addMethod(CR4Player)
timer function W3CMenuTimer(dt : float, id : int) : void
{
	var w : CInGameConfigWrapper;
	var online : string;
	var code : string;
	var world : int;

	if (theGame.IsLoadingScreenVideoPlaying() || !theGame.GetHud() || theGame.IsPaused()
		|| theGame.GetGuiManager().IsAnyMenu())  // the HUD, out of menus (they no longer pause in a session, T320)
		return;
	w = theGame.GetInGameConfigWrapper();
	online = w.GetVarValue('W3Coop', 'Online');
	if (!theGame.W3CMenuSynced() && W3CMenuJoined(w))  // at the first tick the plugin's code is the ini's
		online = "true";
	code = W3CMenuCode();
	if (!w3cMenuOpenInit || online != w3cMenuOnline || (w3cMenuSeenCode != "" && code != w3cMenuSeenCode))
	{
		w3cMenuOpenInit = true;
		W3CMenuOpenOff(w);
	}
	W3CMenuOpenTick(w);
	W3CMenuBrowseTick();
	W3CMenuVoiceTick(w);
	theGame.W3CFindPanelTick(w);
	theGame.W3CFindTravelTick();
	if (w.GetVarValue('W3Coop', 'SharedXP') == "")  // on by default (M11): an unset toggle reads "" and shows off
	{
		w.SetVarValue('W3Coop', 'SharedXP', "true");
		theGame.SaveUserSettings();
	}
	if (w.GetVarValue('W3Coop', 'ShareMapMarks') == "")  // on by default (M13), shown on: the sender reads "" as on anyway
	{
		w.SetVarValue('W3Coop', 'ShareMapMarks', "true");
		theGame.SaveUserSettings();
	}
	if (w.GetVarValue('W3Coop', 'NewSession') == "true")
	{
		w.SetVarValue('W3Coop', 'NewSession', "false");
		if (W3C_NewSession() == 0)
			W3CMenuNetOff();
		else if (W3CMenuJoined(w))
		{
			theGame.GetGuiManager().ShowNotification("Co-op: new session " + StrUpper(StrMid(w3cMenuSeenCode, 0, 4)) + " "
				+ StrUpper(StrMid(w3cMenuSeenCode, 4, 4)) + " " + StrUpper(StrMid(w3cMenuSeenCode, 8, 4)) + " "
				+ StrUpper(StrMid(w3cMenuSeenCode, 12, 4)));
		}
		theGame.SaveUserSettings();
		return;
	}
	if (w.GetVarValue('W3Coop', 'Duel') == "true")  // one-shot like New session: what it does depends on the duel state (w3c_duel.ws)
	{
		w.SetVarValue('W3Coop', 'Duel', "false");
		theGame.SaveUserSettings();
		theGame.W3CDuelToggle();
		return;
	}
	if (w.GetVarValue('W3Coop', 'GiveGold') == "true")  // one-shot like Duel; GoldAmount '-1' (unset) or '' reads as index 0
	{
		w.SetVarValue('W3Coop', 'GiveGold', "false");
		theGame.SaveUserSettings();
		theGame.W3CGoldGive(W3CGoldAmount(StringToInt(w.GetVarValue('W3Coop', 'GoldAmount'), 0)));
		return;
	}
	if (w.GetVarValue('W3Coop', 'Travel') == "true")  // one-shot like Duel: to the player picked under Travel to
	{
		w.SetVarValue('W3Coop', 'Travel', "false");
		theGame.SaveUserSettings();
		theGame.W3CFindTravelStart(Max(StringToInt(w.GetVarValue('W3Coop', 'TravelTo'), 0), 0) + 1);  // unset reads -1: player 1
		return;
	}
	if (w.GetVarValue('W3Coop', 'Follow') == "true")  // one-shot like Travel: the newest fast travel offer (w3c_party.ws)
	{
		w.SetVarValue('W3Coop', 'Follow', "false");
		theGame.SaveUserSettings();
		theGame.W3CPartyFollow();
		return;
	}
	if (w.GetVarValue('W3Coop', 'Browse') == "true")  // one-shot: the answer comes to W3CMenuBrowseTick
	{
		w.SetVarValue('W3Coop', 'Browse', "false");
		w.SetVarValue('W3Coop', 'JoinWorld', "false");  // a Join world picks from a list the player has seen
		theGame.SaveUserSettings();
		if (W3C_NetReady() == 0)
			W3CMenuNetOff();
		else
		{
			W3C_ListWorlds();
			w3cMenuBrowsing = true;
		}
		return;
	}
	if (w.GetVarValue('W3Coop', 'JoinWorld') == "true")  // one-shot: joins the World listed by the last Browse, as New session joins its code
	{
		w.SetVarValue('W3Coop', 'JoinWorld', "false");
		world = Max(StringToInt(w.GetVarValue('W3Coop', 'World'), 0), 0);  // unset reads -1: the first world
		if (W3C_NetReady() == 0)
			W3CMenuNetOff();
		else if (W3C_JoinWorld(world) == 1 && W3CMenuJoined(w))
		{
			LogChannel('W3C', "W3C join world " + IntToString(world));
			theGame.GetGuiManager().ShowNotification("Co-op: joining world " + StrUpper(StrMid(w3cMenuSeenCode, 0, 4)));
		}
		else
			theGame.GetGuiManager().ShowNotification("Co-op: no world " + IntToString(world + 1) + " in the last Browse worlds");
		theGame.SaveUserSettings();
		return;
	}
	// turned on without a relay or a full code, or the code cleared or set to all 0 while online (the old session stays)
	if (online == "true" && (online != w3cMenuOnline || (code == "" && w3cMenuSeenCode != "")) && (W3C_NetReady() == 0 || code == ""))
	{
		if (W3C_NetReady() == 0)
			W3CMenuNetOff();
		else
			theGame.GetGuiManager().ShowNotification("Co-op: set all 16 code digits (not all 0) or turn on New session");
	}
	if (online == "true" && code != "" && (online != w3cMenuOnline || code != w3cMenuSeenCode))
	{
		if (code != W3CMenuPluginCode())
			theGame.W3CNetNoticeReset();  // a new session, not a lost connection: announce only the join
		W3CMenuJoin(code);
	}
	else if (online == "false" && w3cMenuOnline != "false")
		W3C_Leave();
	w3cMenuOnline = online;
	w3cMenuSeenCode = code;
}

// In a session with another player (joined, and a peer announced that has not left): menus do not pause the world.
@addMethod(CR4Game)
function W3CMenuOthers() : bool
{
	var id, own : int;

	if (W3C_Status() != 2)
		return false;
	own = W3C_PlayerId();
	for (id = 1; id <= 5; id += 1)
	{
		if (id != own && W3CPeerKnown(id))
			return true;
	}
	return false;
}

// Every frame (CR4Game.OnTick): while paused in a session with another player, the pauses that menus add from the
// scripts go (T320): every CommonMenu tab, the world map, book and painting popups, quick item selection and the
// meditation tab; and the one the engine adds for the Esc menu, named after its class (VERIFIED 2026-12-20). The save
// panel, tutorials and the death screen stay paused, and so does everything in a dialogue or cutscene: it is ours alone,
// and vanilla expects Esc to stop it (commonIngameMenu.ws:66). Unpause of a reason that is not set does
// nothing (docs/re/witcherscript-api.md).
@addMethod(CR4Game)
function W3CMenuNoPause() : void
{
	if (!IsPaused() || IsDialogOrCutscenePlaying() || !W3CMenuOthers())
		return;
	Unpause("menus");
	Unpause("MapMenuNotTraveling");
	Unpause("Popup");
	Unpause("ItemSelectionPopup");
	Unpause("MeditationLock");
	Unpause("CR4CommonIngameMenu");
}
