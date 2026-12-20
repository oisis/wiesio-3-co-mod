// Time of day and weather follow one player (T57): the authority is the lowest player id among us and the peers whose
// latest state carries a time of day. Everybody else moves its clock to the authority's when the two differ by more
// than W3CWorldTimeSlack, the shorter way round the clock, and asks for the authority's weather while both are in one
// area. Facts: docs/re/witcherscript-api.md, Open question 14.

// Weather codes on the wire (shared/protocol.h, STATE): 1 + the index into this table; 0 = unknown. Append only.
function W3CWeatherName(code : int) : name
{
	switch (code)
	{
		case 1: return 'WT_Clear';
		case 2: return 'WT_Rain_Storm';
		case 3: return 'WT_Heavy_Clouds_Dark';
		case 4: return 'WT_Mid_Clouds_Dark';
		case 5: return 'WT_Heavy_Clouds';
		case 6: return 'WT_Snow';
		case 7: return 'WT_Mid_Clouds';
		case 8: return 'WT_Light_Clouds';
		case 9: return 'WT_Wild_Hunt';
		case 10: return 'WT_Sun_Shower';
		case 11: return 'WT_Mid_Clouds_Fog';
		case 12: return 'WT_Light_Rain';
		case 13: return 'WT_lessun_forest';
		case 14: return 'WT_Heavy_Distant';
		case 15: return 'WT_Grey_Sky';
		case 16: return 'WT_Fog';
		case 17: return 'WT_Blizzard';
		case 18: return 'WT_Battle_Forest';
		case 19: return 'WT_Battle';
	}
	return '';
}

function W3CWeatherCode(weather : name) : int
{
	var code : int;

	if (weather == '')
		return 0;
	for (code = 1; W3CWeatherName(code) != ''; code += 1)
		if (W3CWeatherName(code) == weather)
			return code;
	return 0;
}

// Game seconds since midnight + 1, as on the wire.
function W3CTimeOfDay() : int
{
	var t : GameTime;

	t = theGame.GetGameTime();
	return GameTimeHours(t) * 3600 + GameTimeMinutes(t) * 60 + GameTimeSeconds(t) + 1;
}

// 300 game seconds, 20 s at the default 15 game seconds a second: two clocks drift apart only while one game pauses
// (menus, loading), and a set clock jumps the sky.
function W3CWorldTimeSlack() : int
{
	return 300;
}

// Seconds the difference stays past the slack, from one authority, in ticks without a gap, before the clock is set: the
// value it is set to is then from a fresh state, not one from a backlog of states the plugin drains after a stall (T75: a
// single set 300 game seconds short).
function W3CWorldTimeSettle() : float
{
	return 1.0;
}

// The authority's time of day minus ours in game seconds, the shorter way round the clock.
function W3CWorldTimeDiff(time : int) : int
{
	var diff : int;

	diff = time - W3CTimeOfDay();
	if (diff > 43200)
		diff -= 86400;
	else if (diff <= -43200)
		diff += 86400;
	return diff;
}

// The lowest peer id below ours whose state carries a time of day; 0 when we are the authority.
function W3CWorldAuthority() : int
{
	var own : int;
	var id : int;

	own = W3C_PlayerId();
	for (id = 1; id < own; id += 1)
		if (W3C_PeerSeq(id) != 0 && (int)W3C_Peer(id, 7) > 0)
			return id;
	return 0;
}

@addField(CR4Player)
var w3cWorldSets : int;

// Of those, the sets made while the world was hidden (read by world_sync)
@addField(CR4Player)
var w3cWorldLoadSets : int;

// The clock was set (time) and the weather asked for (weather) in the present hidden window: once each per window, a
// hostile authority cannot step our clock every frame of a fade (each step forward across midnight adds a day).
@addField(CR4Player)
var w3cWorldHidTime : bool;

@addField(CR4Player)
var w3cWorldHidWeather : bool;

@addField(CR4Player)
var w3cWorldWeatherAt : float;

@addField(CR4Player)
var w3cWorldSetAt : float;

// Engine time when the difference went past the slack, 0 while it is inside or the wait restarts; from which authority
@addField(CR4Player)
var w3cWorldOutAt : float;

@addField(CR4Player)
var w3cWorldOutFrom : int;

// Engine time of the previous tick: a gap (a stall, a loading screen) restarts the wait
@addField(CR4Player)
var w3cWorldTickAt : float;

// While the world is hidden, the authority's time and weather apply at once, without the settle and the 10 s limits, so
// the world shows them from its first frame: no jump after a load (83g). After a load (after death too) our timer ticks
// once under the loading screen, engine time standing still, and the authority's state binds only once our first STATE
// is echoed: the black screen and the fade-in that follow are the window (VERIFIED in world_sync, 2026-12-19). Only from
// a state at most 1 s old (W3C_Peer field 12), the guard the settle stands for.
@addMethod(CR4Player)
function W3CWorldTick(area : int) : void
{
	var a : int;
	var diff : int;
	var t : int;
	var weather : name;
	var playerState : name;
	var now : float;
	var hidden : bool;

	now = theGame.GetEngineTimeAsSeconds();
	// fully black, not fading: a fade out of a visible world is partly seen (the tick after a loading screen is black, VERIFIED)
	hidden = theGame.IsLoadingScreenVideoPlaying() || theGame.IsBlackscreen();
	if (!hidden)
	{
		w3cWorldHidTime = false;
		w3cWorldHidWeather = false;
	}
	if (now - w3cWorldTickAt > 0.5)
		w3cWorldOutAt = 0.0;
	w3cWorldTickAt = now;
	a = W3CWorldAuthority();
	if (a == 0)
	{
		w3cWorldOutAt = 0.0;  // a new authority's first state waits too
		return;
	}
	diff = W3CWorldTimeDiff((int)W3C_Peer(a, 7));
	playerState = GetCurrentStateName();
	// Not while we meditate (the clock runs fast to the chosen hour: set back, it would never get there), and at most
	// every 10 s (while the authority meditates its clock runs past the slack every frame; a hostile authority cannot
	// jump our sky every frame). The day never runs back: a peer cannot rewind the save's game time.
	// Back across midnight would run the day counter back: up to an hour (4 min) we wait for the authority to pass
	// midnight too; farther, we go forward to its time of day on our day.
	if (diff < 0 && W3CTimeOfDay() - 1 + diff < 0)
	{
		if (diff >= -3600)
			diff = 0;
		else
			diff += 86400;
	}
	if ((diff <= W3CWorldTimeSlack() && diff >= -W3CWorldTimeSlack()) || a != w3cWorldOutFrom
		|| playerState == 'Meditation' || playerState == 'MeditationWaiting')
		w3cWorldOutAt = 0.0;
	if (w3cWorldOutAt == 0.0 && (diff > W3CWorldTimeSlack() || diff < -W3CWorldTimeSlack())
		&& playerState != 'Meditation' && playerState != 'MeditationWaiting')
	{
		w3cWorldOutAt = now;
		w3cWorldOutFrom = a;
	}
	if ((w3cWorldOutAt > 0.0 && now - w3cWorldOutAt >= W3CWorldTimeSettle()
		&& (w3cWorldSetAt == 0.0 || now - w3cWorldSetAt >= 10.0))
		|| (hidden && !w3cWorldHidTime && w3cWorldOutAt > 0.0 && W3C_Peer(a, 12) <= 1000.0))
	{
		w3cWorldHidTime = hidden;
		w3cWorldSetAt = now;
		w3cWorldOutAt = 0.0;
		t = GameTimeToSeconds(theGame.GetGameTime());
		// callEvents false: the quest system's time events stay as they were (Open question 14)
		theGame.SetGameTime(GameTimeCreateFromGameSeconds(t + diff), false);
		w3cWorldSets += 1;
		if (hidden)
		{
			w3cWorldLoadSets += 1;
			LogChannel('W3C', "W3C world: time moved " + IntToString(diff) + " s to player " + IntToString(a) + "'s, hidden");
		}
		else
			LogChannel('W3C', "W3C world: time moved " + IntToString(diff) + " s to player " + IntToString(a) + "'s");
	}
	weather = W3CWeatherName((int)W3C_Peer(a, 8));
	// The game changes its weather on its own as well: ask again, at most every 10 s (a blend takes 5 s). Not while a
	// quest, a scene or meditation has paused the weather (IsWeatherPauseRequested, environment.ws:57; quests ask with
	// questPause true, quest_function.ws:1622).
	if (weather != '' && weather != GetWeatherConditionName() && !IsWeatherPauseRequested() && area != 0
		&& (int)W3C_Peer(a, 5) == area
		&& ((hidden && !w3cWorldHidWeather && W3C_Peer(a, 12) <= 1000.0) || w3cWorldWeatherAt == 0.0 || now - w3cWorldWeatherAt >= 10.0))
	{
		w3cWorldHidWeather = hidden;
		w3cWorldWeatherAt = now;
		if (hidden)
		{
			if (RequestWeatherChangeTo(weather, 0.0, false))  // no blend: nobody sees it yet
				LogChannel('W3C', "W3C world: weather " + NameToString(weather) + " from player " + IntToString(a) + ", hidden");
		}
		else if (RequestWeatherChangeTo(weather, 5.0, false))
			LogChannel('W3C', "W3C world: weather " + NameToString(weather) + " from player " + IntToString(a));
	}
}
