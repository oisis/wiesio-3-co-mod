// The co-op options page (T60): config/w3coop.xml, installed into bin/config/r4game/user_config_matrix/pc/. The player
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

// Why the page cannot go online: the plugin has networking off (a bad key in the ini, see the plugin log).
function W3CMenuNetOff() : void
{
	theGame.GetGuiManager().ShowNotification("Co-op: networking is off, see witcher3-coop.log");
}

// Every second while playing, not while a menu pauses the game: changes apply once it closes. New session
// draws a code, puts it on the page and goes online; Online true joins the page's code (again when a digit changes),
// false leaves. While Online was never set the plugin keeps the ini's session, and the page gets that code once per
// launch.
@addMethod(CR4Player)
timer function W3CMenuTimer(dt : float, id : int) : void
{
	var w : CInGameConfigWrapper;
	var online : string;
	var code : string;

	if (theGame.IsLoadingScreenVideoPlaying() || !theGame.GetHud() || theGame.IsPaused())  // the HUD, out of menus
		return;
	w = theGame.GetInGameConfigWrapper();
	online = w.GetVarValue('W3Coop', 'Online');
	if (online == "" && !theGame.W3CMenuSynced() && W3CMenuCode() != W3CMenuPluginCode() && W3CMenuFill())
		theGame.SaveUserSettings();
	if (w.GetVarValue('W3Coop', 'NewSession') == "true")
	{
		w.SetVarValue('W3Coop', 'NewSession', "false");
		if (W3C_NewSession() == 0)
			W3CMenuNetOff();
		else if (W3CMenuFill())
		{
			theGame.W3CNetNoticeReset();
			w.SetVarValue('W3Coop', 'Online', "true");
			w3cMenuOnline = "true";
			w3cMenuSeenCode = W3CMenuCode();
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
	code = W3CMenuCode();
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
