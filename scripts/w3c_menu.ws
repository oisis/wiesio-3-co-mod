// The co-op options (T60, on the Gameplay page): config/w3coop.xml, installed into bin/config/r4game/user_config_matrix/pc/. The player
// sets Online to Off or On, picks the 16 hex digits of a session code, picks New session for a fresh code, or Type password to type the session password. The page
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

// Muted players for this session (bit id, as W3C_Voice takes them), flipped from the page's Mute or unmute list.
@addField(CR4Player)
var w3cMenuMute : int;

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
	w3cMenuMute = 0;  // mutes are for one session
	w3cMenuVoiceSent = 0;  // the next W3CMenuVoiceTick sends the settings and shows the mode notice again
	w3cMenuVoiceMode = 0;
}

// 2 to the power id: player id's bit in a mute mask.
function W3CMenuBit(id : int) : int
{
	var b, i : int;

	b = 1;
	for (i = 0; i < id; i += 1)
		b *= 2;
	return b;
}

// A one-shot list of the page (T310): entry 0 "-" does nothing; any other entry is returned once and the list goes back
// to "-". Unset reads -1, a value saved by an old toggle reads 0.
@addMethod(CR4Player)
function W3CMenuTake(w : CInGameConfigWrapper, id : name) : int
{
	var v : int;

	v = StringToInt(w.GetVarValue('W3Coop', id), 0);
	if (v <= 0)
		return 0;
	w.SetVarValue('W3Coop', id, "0");
	theGame.SaveUserSettings();
	return v;
}

// The plugin's code (a new or a listed session) onto the page and Online on; false when the plugin has no code.
@addMethod(CR4Player)
function W3CMenuJoined(w : CInGameConfigWrapper) : bool
{
	if (!W3CMenuFill())
		return false;
	theGame.W3CNetNoticeReset();
	w.SetVarValue('W3Coop', 'Online', "1");
	w3cMenuOnline = "true";
	w3cMenuSeenCode = W3CMenuCode();
	W3CMenuOpenOff(w);
	return true;
}

// OpenWorld is on and we are the host (player 1, or nobody below us was heard in the 10 s since we joined) of the session
// the page shows: the world is open to the list. A player below whom someone is heard is not the host: the toggle goes back
// to false (refused, or closed if it was open). Within the 10 s, or with a page code that differs from the joined one
// (Online never used), it waits. With a New session or a world join pending it does nothing: W3CMenuJoined closes it.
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
	if (StringToInt(w.GetVarValue('W3Coop', 'Online'), 0) >= 2 || StringToInt(w.GetVarValue('W3Coop', 'Worlds'), 0) >= 2)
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

// Windows VK code and display name of a push-to-talk key (Voice list entries 1, 4..7 are keys 0..4): XBUTTON1,
// XBUTTON2, CAPITAL, INSERT, PAUSE.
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
// The Voice list: 0 Off, 1 push-to-talk on Mouse 4, 2 Open mic, 3 Loopback (the values of the list before T310), 4..7
// push-to-talk on the other keys. A pick in Mute or unmute flips that player's mute.
@addMethod(CR4Player)
function W3CMenuVoiceTick(w : CInGameConfigWrapper) : void
{
	var mode, key, volume, bit, id, pack, cleared : int;

	mode = StringToInt(w.GetVarValue('W3Coop', 'Voice'), 0);  // unset reads -1: Off
	if (mode < 0 || mode > 7)
		mode = 0;
	key = 0;
	if (mode > 3)
	{
		key = mode - 3;
		mode = 1;
	}
	volume = StringToInt(w.GetVarValue('W3Coop', 'VoiceVolume'), 3);  // unset reads -1: 100 %
	if (volume < 0 || volume > 3)
		volume = 3;
	id = W3CMenuTake(w, 'Mute');
	if (id >= 1 && id <= 5)
	{
		bit = W3CMenuBit(id);
		if ((w3cMenuMute / bit) % 2 == 1)
		{
			w3cMenuMute -= bit;
			theGame.GetGuiManager().ShowNotification("Co-op: player " + IntToString(id) + " unmuted");
		}
		else
		{
			w3cMenuMute += bit;
			theGame.GetGuiManager().ShowNotification("Co-op: player " + IntToString(id) + " muted");
		}
	}
	cleared = W3C_VoiceCleared();
	for (id = 1; id <= 5; id += 1)
	{
		bit = W3CMenuBit(id);
		if ((w3cMenuMute / bit) % 2 == 1 && (cleared / bit) % 2 == 1)  // another player took the slot: the plugin dropped this mute
		{
			w3cMenuMute -= bit;
			theGame.GetGuiManager().ShowNotification("Co-op: player " + IntToString(id) + " changed, mute cleared");
		}
	}
	pack = 1 + mode + 4 * key + 32 * volume + 128 * w3cMenuMute;
	if (pack == w3cMenuVoiceSent)
		return;
	W3C_Voice(mode, W3CMenuVoiceKey(key), 25 * (volume + 1), w3cMenuMute);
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

// Every second while playing, not while a menu is open or the game paused: changes apply once it closes. Online's New session
// draws a code, puts it on the page and goes online; Type password reads the keyboard (W3CPwTimer); On joins the page's code (again when a digit changes), Off leaves.
// The ini's session (the launcher's session password) wins once per launch, whatever the page saved:
// the page gets its code and Online on. Not saved here; a later save of the settings keeps them, as after any join.
@addMethod(CR4Player)
timer function W3CMenuTimer(dt : float, id : int) : void
{
	var w : CInGameConfigWrapper;
	var online : string;
	var code : string;
	var world, pick : int;

	if (theGame.IsLoadingScreenVideoPlaying() || !theGame.GetHud() || theGame.IsPaused()
		|| theGame.GetGuiManager().IsAnyMenu())  // the HUD, out of menus (they no longer pause in a session, T320)
		return;
	w = theGame.GetInGameConfigWrapper();
	online = w.GetVarValue('W3Coop', 'Online');  // the list: 0 Off, 1 On, 2 New session, 3 Type password
	if (online == "true" || online == "false")  // saved by the toggle before T310: the list's On or Off
	{
		if (online == "true")
			w.SetVarValue('W3Coop', 'Online', "1");
		else
			w.SetVarValue('W3Coop', 'Online', "0");
		theGame.SaveUserSettings();
	}
	if (online == "1" || online == "true")  // from here on "true" or "false" as with the toggle; unset stays as read
		online = "true";
	else if (online == "0")
		online = "false";
	if (!theGame.W3CMenuSynced() && W3CMenuJoined(w))  // at the first tick the plugin's code is the ini's
		online = "true";
	code = W3CMenuCode();
	// Type password changes nothing until a join (W3CMenuJoined closes the open world then); Esc keeps it
	if (!w3cMenuOpenInit || (online != w3cMenuOnline && online != "3") || (w3cMenuSeenCode != "" && code != w3cMenuSeenCode))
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
	if (online == "2")
	{
		if (w3cMenuOnline == "true")  // On again unless the new session is joined
			w.SetVarValue('W3Coop', 'Online', "1");
		else
			w.SetVarValue('W3Coop', 'Online', "0");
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
	if (online == "3")  // like New session: the plugin reads the keyboard, W3CPwTimer shows the text and joins
	{
		// the first tick after a load has no w3cMenuOnline yet: the plugin's status says whether we are online
		if (w3cMenuOnline == "true" || (w3cMenuOnline == "" && W3C_Status() != 0))
			w.SetVarValue('W3Coop', 'Online', "1");
		else
			w.SetVarValue('W3Coop', 'Online', "0");
		theGame.SaveUserSettings();
		if (W3C_PwBegin() == 1)
		{
			w3cPwShown = "";
			AddTimer('W3CPwTimer', 0.1, true);
		}
		else if (W3C_PwState() == 2)
			theGame.GetGuiManager().ShowNotification("Co-op: still checking the last password");
		else if (W3C_NetReady() == 1)  // the game window was not found (the log says why)
			theGame.GetGuiManager().ShowNotification("Co-op: the password cannot be typed here, see witcher3-coop.log");
		else
			W3CMenuNetOff();
		return;
	}
	if (w.GetVarValue('W3Coop', 'Duel') == "true")  // one-shot: what it does depends on the duel state (w3c_duel.ws)
	{
		w.SetVarValue('W3Coop', 'Duel', "false");
		theGame.SaveUserSettings();
		theGame.W3CDuelToggle();
		return;
	}
	pick = W3CMenuTake(w, 'GiveGold');  // one-shot list: -, then the amounts
	if (pick > 0)
	{
		theGame.W3CGoldGive(W3CGoldAmount(pick - 1));
		return;
	}
	pick = W3CMenuTake(w, 'Travel');  // one-shot list: -, then players 1..5 (a new id: TravelTo's saved index would act)
	if (pick > 0)
	{
		theGame.W3CFindTravelStart(pick);
		return;
	}
	if (w.GetVarValue('W3Coop', 'Follow') == "true")  // one-shot like Travel: the newest fast travel offer (w3c_party.ws)
	{
		w.SetVarValue('W3Coop', 'Follow', "false");
		theGame.SaveUserSettings();
		theGame.W3CPartyFollow();
		return;
	}
	pick = W3CMenuTake(w, 'Worlds');  // one-shot list: -, Refresh list (the answer comes to W3CMenuBrowseTick), Join world 1..4
	if (pick == 1)
	{
		if (W3C_NetReady() == 0)
			W3CMenuNetOff();
		else
		{
			W3C_ListWorlds();
			w3cMenuBrowsing = true;
		}
		return;
	}
	if (pick >= 2)  // joins a world of the last Refresh list, as New session joins its code
	{
		world = pick - 2;
		if (W3C_NetReady() == 0)
			W3CMenuNetOff();
		else if (W3C_JoinWorld(world) == 1 && W3CMenuJoined(w))
		{
			LogChannel('W3C', "W3C join world " + IntToString(world));
			theGame.GetGuiManager().ShowNotification("Co-op: joining world " + StrUpper(StrMid(w3cMenuSeenCode, 0, 4)));
		}
		else
			theGame.GetGuiManager().ShowNotification("Co-op: no world " + IntToString(world + 1) + " in the last Refresh list");
		theGame.SaveUserSettings();
		return;
	}
	// turned on without a relay or a full code, or the code cleared or set to all 0 while online (the old session stays)
	if (online == "true" && (online != w3cMenuOnline || (code == "" && w3cMenuSeenCode != "")) && (W3C_NetReady() == 0 || code == ""))
	{
		if (W3C_NetReady() == 0)
			W3CMenuNetOff();
		else
			theGame.GetGuiManager().ShowNotification("Co-op: set all 16 code digits (not all 0) or pick New session");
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

// In a session with another player (joined, and a peer announced that has not left, or one the plugin hears: a peer
// who joins while a menu pauses us is never shown, the player's timers stand still): menus do not pause the world.
@addMethod(CR4Game)
function W3CMenuOthers() : bool
{
	var id, own : int;

	if (W3C_Status() != 2)
		return false;
	own = W3C_PlayerId();
	for (id = 1; id <= 5; id += 1)
	{
		if (id != own && (W3CPeerKnown(id) || W3C_PeerSeq(id) != 0))
			return true;
	}
	return false;
}

// Every frame (CR4Game.OnTick): while paused in a session with another player, the pauses that menus add from the
// scripts go (T320): every CommonMenu tab, the world map, book and painting popups, quick item selection and the
// meditation tab; and the ones the engine adds for the Esc menu, the character (skill tree), alchemy and journal panels,
// named after their class (VERIFIED 2026-12-20, T382). The inventory's stays: lifting it froze the game; crafting, the
// glossary panels and the books hold a pause of another, unknown name. The save panel, tutorials and the death screen
// stay paused, and so does everything in a dialogue or cutscene: it is ours alone,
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
	Unpause("CR4CharacterDupeMenu");
	Unpause("CR4AlchemyMenu");
	Unpause("CR4JournalQuestMenu");
}

@addField(CR4Player)
var w3cPwShown : string;

@addField(CR4Player)
var w3cPwShownAt : float;

// The typed session password as the plugin holds it, shown on the screen as typed. StrChar keeps only the low byte of a
// code and a non-ASCII literal does not survive the script compiler (VERIFIED 2026-12-20): every character outside
// printable ASCII, and & < > of the notification's HTML, goes as a numeric character reference.
function W3CPwText() : string
{
	var i, n, cp : int;
	var text : string;

	n = W3C_PwLen();
	for (i = 0; i < n; i += 1)
	{
		cp = W3C_PwChar(i);
		if (cp >= 32 && cp < 127 && cp != 38 && cp != 60 && cp != 62)
			text += StrChar(cp);
		else
			text += "&#" + IntToString(cp) + ";";
	}
	return text;
}

// While the session password is typed: the text as typed, then the outcome. Never logged.
@addMethod(CR4Player)
timer function W3CPwTimer(dt : float, id : int) : void
{
	var pw : int;
	var text : string;
	var w : CInGameConfigWrapper;

	pw = W3C_PwState();
	if (pw == 1)
	{
		text = "Co-op session password: " + W3CPwText() + "_  (Enter: join, Esc: cancel)";
		// 15 s, again every 10 s: it stays up while typing, and the party panel waits only that long after it
		if (text != w3cPwShown || theGame.GetEngineTimeAsSeconds() - w3cPwShownAt > 10.0)
		{
			w3cPwShown = text;
			w3cPwShownAt = theGame.GetEngineTimeAsSeconds();
			theGame.GetGuiManager().ShowNotification(text, 15000.0);
		}
		return;
	}
	if (pw == 2)
	{
		if (w3cPwShown != "")
			theGame.GetGuiManager().ShowNotification("Co-op: checking the password...");
		w3cPwShown = "";
		return;
	}
	w3cPwShown = "";
	RemoveTimer('W3CPwTimer');
	if (pw == 0)  // the outcome was already shown
		return;
	W3C_PwAck();  // shown once, also when it came during a load (OnSpawned starts this timer again)
	w = theGame.GetInGameConfigWrapper();
	if (pw == 3 && W3CMenuJoined(w))
	{
		theGame.SaveUserSettings();
		theGame.GetGuiManager().ShowNotification("Co-op: joining the password's session " + StrUpper(StrMid(w3cMenuSeenCode, 0, 4)));
	}
	else if (pw == 4)
		theGame.GetGuiManager().ShowNotification("Co-op: password cancelled");
	else if (pw == 5)
		theGame.GetGuiManager().ShowNotification("Co-op: the password is empty");
	else
		theGame.GetGuiManager().ShowNotification("Co-op: the password could not be used, see witcher3-coop.log");
}

// A "Co-op" entry in the main menu and the pause menu, right after Options (T304): the menu is built by this script
// (docs/re/witcherscript-api.md §9). It opens the options panel with only the W3Coop group (W3CMenuCoopPanel).
@wrapMethod(IngameMenuStructureCreator)
function PopulateMenuData() : CScriptedFlashArray
{
	var entries : CScriptedFlashArray;
	var item : CScriptedFlashObject;
	var i, at : int;

	entries = wrappedMethod();
	if (theGame.GetInGameConfigWrapper().GetGroupIdx("W3Coop") < 0)  // our options are not installed: no entry
		return entries;
	item = CreateMenuItem("w3coop", "w3coop", NameToFlashUInt('W3Coop'), IGMActionType_Options, true);
	item.SetMemberFlashString("label", "Co-op");  // no .w3strings: the label as written
	item.SetMemberFlashString("listTitle", "Co-op");
	at = entries.GetLength();
	for (i = 0; i < entries.GetLength(); i += 1)
	{
		if (entries.GetElementFlashObject(i).GetMemberFlashString("id") == "mainmenu_options")
			at = i + 1;
	}
	entries.PushBackFlashObject(item);
	for (i = entries.GetLength() - 1; i > at; i -= 1)
		entries.SetElementFlashObject(i, entries.GetElementFlashObject(i - 1));
	entries.SetElementFlashObject(at, item);
	LogChannel('W3C', "W3C menu coop entry " + IntToString(at));
	if (thePlayer)  // none in the main menu
		thePlayer.W3CMenuCoopSeen(at, -1);
	return entries;
}

// The Co-op entry is an Options entry with our tag: the vanilla panel opens, then gets only the W3Coop group.
@wrapMethod(CR4IngameMenu)
function OnItemActivated(actionType : int, menuTag : int) : void
{
	wrappedMethod(actionType, menuTag);
	if (actionType == IGMActionType_Options && menuTag == NameToFlashUInt('W3Coop'))
		W3CMenuCoopPanel();
}

// coop_menu: the Co-op entry activated as by a click.
@addMethod(CR4IngameMenu)
function W3CMenuCoopActivate() : void
{
	OnItemActivated(IGMActionType_Options, NameToFlashUInt('W3Coop'));
}

@addMethod(CR4IngameMenu)
function W3CMenuCoopPanel() : void
{
	var entries : CScriptedFlashArray;

	entries = m_flashValueStorage.CreateTempFlashArray();
	IngameMenu_FillArrayFromConfigGroup(m_flashValueStorage, mInGameConfigWrapper.GetGroupIdx("W3Coop"), entries, isMainMenu);
	if (entries.GetLength() > 0)  // the group's folder: named after its displayName "gameplay" (the Gameplay page)
	{
		entries.GetElementFlashObject(0).SetMemberFlashString("label", "Co-op");
		entries.GetElementFlashObject(0).SetMemberFlashString("listTitle", "Co-op");
	}
	m_flashValueStorage.SetFlashArray("ingamemenu.options.entries", entries);
	LogChannel('W3C', "W3C menu coop panel " + IntToString(entries.GetLength()));
	if (thePlayer)
		thePlayer.W3CMenuCoopSeen(-1, entries.GetLength());
}

// What the Co-op entry last did, for coop_menu: where it went in the menu, and the panel's entries.
@addField(CR4Player)
var w3cMenuCoopEntry : int;

@addField(CR4Player)
var w3cMenuCoopPanel : int;

@addMethod(CR4Player)
function W3CMenuCoopSeen(at, count : int) : void  // not "entry": a keyword (entry function), like "state"
{
	if (at >= 0)
		w3cMenuCoopEntry = at;
	if (count >= 0)
		w3cMenuCoopPanel = count;
}

// Read from other classes through this (a field of another class read directly may not compile, witcherscript-api.md).
@addMethod(CR4Player)
function W3CMenuCoopGet(panel : bool) : int
{
	if (panel)
		return w3cMenuCoopPanel;
	return w3cMenuCoopEntry;
}
