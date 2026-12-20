// Co-op core: build marker and native bridge smoke check on the main menu, w3cping console command.

import function W3C_Ping(v : int) : int;
import function W3C_TestScenario() : name;
// The save backup of this game process (T253): 0 not done yet or running, 1 done (or nothing to copy), -1 failed.
import function W3C_BackupDone() : int;

// Network state (T15, T20). Status: 0 off, 1 joining, 2 joined, -1 version rejected (JOIN again every 30 s), -2 no free slot (still retrying),
// -3 relay unreachable (the plugin keeps trying; a later ACK joins), -4 the relay name does not resolve (retried every 5 s).
// W3C_PeerSeq: 0 = no such peer, otherwise changes whenever a new state arrives.
// W3C_Peer reads the state captured by the last W3C_PeerSeq(id) call (0.0 before any, or for no peer).
// W3C_Peer field: 0 x, 1 y, 2 z, 3 yaw (degrees), 4 speed, 5 area, 6 flags (bit 0 mounted, 1 swimming, 2 sailing,
// 3 down, 4 scene, 5 steel sword drawn, 6 silver sword drawn), 7 time of day (W3CTimeOfDay), 8 weather code
// (W3CWeatherName); 0.0 for no peer or bad field. W3C_SetState takes time and weather the same way (0 = unknown).
import function W3C_SetState(x, y, z, yaw, speed : float, area : int, flags : int, time : int, weather : int);
// The last state is sent on, standing, while a menu pauses the world (the player's timers that set it stand still).
import function W3C_KeepState();
import function W3C_Status() : int;
import function W3C_Rtt() : int;
import function W3C_PlayerId() : int;
import function W3C_PeerSeq(id : int) : int;
import function W3C_Peer(id : int, field : int) : float;
// Own item in a look slot (W3CLookItem): the name packed 4 characters per int (W3CLookSet).
import function W3C_SetLook(slot, a, b, c, d, e, f, g, h, i, j, k, l : int);
// A peer's look version: 0 until its whole look arrived, then it changes with every change.
import function W3C_PeerLook(id : int) : int;
// A peer's item in a look slot, '' for nothing.
import function W3C_PeerItem(id : int, slot : int) : name;
// Session changes (T60, scripts/w3c_menu.ws): join the code given as four 16-bit quarters (q0 highest; leaves the
// current session first), leave, join a fresh random code (1, or 0 without a relay or a random source), and quarter i of
// the current code (0 for none). Without a relay in the ini they do nothing.
import function W3C_Join(q0 : int, q1 : int, q2 : int, q3 : int);
import function W3C_Leave();
import function W3C_NewSession() : int;
import function W3C_CodeQuarter(i : int) : int;
// Open worlds (T232, scripts/w3c_menu.ws): W3C_SetOpen(1) opens the joined session to the list (1 if it did), 0 closes it; W3C_ListWorlds asks the
// relay; W3C_Worlds is -1 pending, -2 no answer, else the count (at most 4); W3C_World(i, field): 0 area, 1 players, 2 tag
// (the first 16 bits of the code); W3C_JoinWorld(i) joins listed world i: 1 if a join was requested.
import function W3C_SetOpen(on : int) : int;
import function W3C_ListWorlds();
import function W3C_Worlds() : int;
import function W3C_World(i : int, field : int) : int;
import function W3C_JoinWorld(i : int) : int;
// Voice (M9, scripts/w3c_menu.ws): W3C_Voice(mode, key, volume, mute) sets 0 off, 1 push-to-talk, 2 open mic, 3 loopback; the push-to-talk
// Windows VK code; the volume in percent (25 to 100); a mute mask with bit (1 << id) per muted player id; 1 if accepted.
// W3C_Listener tells the plugin which way the camera looks.
import function W3C_Voice(mode : int, key : int, volume : int, mute : int) : int;
// W3C_VoiceCleared() is the mask of players whose mute the plugin dropped because another player took the slot.
import function W3C_VoiceCleared() : int;
import function W3C_Listener(heading : float);
// 1 while the network thread runs (a relay is configured), else 0.
import function W3C_NetReady() : int;
// Session password typed in the game (M15, scripts/w3c_menu.ws): W3C_PwBegin() 1 when the plugin reads the keyboard
// (until Enter or Esc); W3C_PwState() 0 idle, 1 typing, 2 hashing, 3 joined, 4 cancelled, 5 empty, 6 failed; W3C_PwLen() the
// characters typed and W3C_PwChar(i) code point i of them (the screen shows the password as typed); W3C_PwAck() back to 0
// once an outcome (3 to 6) was shown; W3C_PwTest(which) types test keys (scenario pw_input only).
import function W3C_PwBegin() : int;
import function W3C_PwState() : int;
import function W3C_PwLen() : int;
import function W3C_PwChar(i : int) : int;
import function W3C_PwAck();
import function W3C_PwTest(which : int);

// Test mode (docs/test-automation.md): run the scenario named in witcher3-coop.test, report, quit the game.
function W3CRunTestScenario(scenario : name) : void
{
	var ping : int;

	if (scenario == 'compile')
	{
		LogChannel('W3C', "W3C-TEST PASS compile");
	}
	else if (scenario == 'smoke')
	{
		ping = W3C_Ping(41);
		if (ping == 42)
			LogChannel('W3C', "W3C-TEST PASS smoke");
		else
			LogChannel('W3C', "W3C-TEST FAIL smoke: ping " + IntToString(ping));
	}
	else
	{
		LogChannel('W3C', "W3C-TEST FAIL " + NameToString(scenario) + ": unknown scenario");
	}
	theGame.RequestExit();
}

@wrapMethod(CR4GuiManager)
function OnEnteredMainMenu() : void
{
	wrappedMethod();
	LogChannel('W3C', "W3C-BUILD @W3C_VERSION@");
	// Bridge smoke check without the console (the console key does not work over remote desktop).
	LogChannel('W3C', "W3C-PING 41 -> " + IntToString(W3C_Ping(41)));
	if (W3CIsWorldScenario(W3C_TestScenario()))
		theGame.W3CTestOnMenu(W3C_TestScenario());
	else if (W3C_TestScenario() != '')
		W3CRunTestScenario(W3C_TestScenario());
}

exec function w3cping(v : int)
{
	var r : int;
	var text : string;

	r = W3C_Ping(v);
	text = "w3cping " + IntToString(v) + " -> " + IntToString(r);
	LogChannel('W3C', text);
	theGame.GetGuiManager().ShowNotification(text);
}

// The one wrap of CR4Game.OnTick, which runs every frame, also while the game is paused (docs/re/witcherscript-api.md).
@wrapMethod(CR4Game)
function OnTick() : void
{
	wrappedMethod();
	W3CTestOnTick();
	W3CNetKeepState();
	W3CMenuNoPause();
}
