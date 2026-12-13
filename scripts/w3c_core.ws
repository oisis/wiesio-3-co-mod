// Co-op core: build marker and native bridge smoke check on the main menu, w3cping console command.

import function W3C_Ping(v : int) : int;

@wrapMethod(CR4GuiManager)
function OnEnteredMainMenu() : void
{
	wrappedMethod();
	LogChannel('W3C', "W3C-BUILD @W3C_VERSION@");
	// Bridge smoke check without the console (the console key does not work over remote desktop).
	LogChannel('W3C', "W3C-PING 41 -> " + IntToString(W3C_Ping(41)));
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
