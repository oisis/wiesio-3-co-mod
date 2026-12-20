// M10 find each other: partners on the world map, the party panel and travel to a partner
// (docs/re/witcherscript-api.md §1.6a). Everything here reads the partners' STATE (W3C_PeerSeq / W3C_Peer).

// ---- world map ----

// The world map does not draw the puppet's dynamic pin: one pin per partner whose STATE is in the area the map shows,
// built like vanilla UpdatePlayerPin (mapMenu.ws); and each partner's live ping (M13, w3c_party.ws) on its world's map.
@wrapMethod(CR4MapMenu)
function UpdateEntityPins(out flashArray : CScriptedFlashArray) : void
{
	var id : int;
	var pos : Vector;

	wrappedMethod(flashArray);
	if (m_shownArea == '')
		return;
	for (id = 1; id <= 5; id += 1)  // W3C_MAX_PLAYERS
	{
		if (id != W3C_PlayerId() && W3C_PeerSeq(id) != 0 && W3CFindSameWorld((int)W3C_Peer(id, 5), W3CAreaCode(m_shownArea))
			&& W3CFindPosOk(W3CFindPeerPos(id)))
		{
			// The player's arrow, turned to the partner's heading (83h, §1.6b): only where the map shows our own area,
			// where vanilla's own player pin comes after ours and stays the one the map centres on; elsewhere the "?".
			if (IsCurrentAreaShown())
				W3CFindMapPin(flashArray, W3CPuppetTag(id), W3CFindPeerPos(id), "Player", "Player " + IntToString(id),
					"Co-op partner", true, W3CFindMapRotation(W3C_Peer(id, 3)));
			else
				W3CFindMapPin(flashArray, W3CPuppetTag(id), W3CFindPeerPos(id), "QuestReturn", "Player " + IntToString(id),
					"Co-op partner", false, 0.0);
			LogChannel('W3C', "W3C map pin " + IntToString(id) + " " + NameToString(m_shownArea));
			theGame.W3CTestMapPin(id, W3CFindPeerPos(id));
		}
		if (id != W3C_PlayerId() && theGame.W3CPartyPingOn(id, W3CAreaCode(m_shownArea), pos))
		{
			W3CFindMapPin(flashArray, W3CPartyPingTag(id), pos, "NoticeBoard", "Marked by player " + IntToString(id),
				"Co-op map mark", false, 0.0);  // distinct from the partner's QuestReturn (§8.5)
			LogChannel('W3C', "W3C map ping " + IntToString(id) + " " + NameToString(m_shownArea));
			theGame.W3CTestMapPing(id, pos);
		}
	}
}

@addMethod(CR4MapMenu)
function W3CFindMapPin(out flashArray : CScriptedFlashArray, tag : name, pos : Vector, type : string, label : string,
	description : string, isPlayer : bool, rotation : float) : void
{
	var o : CScriptedFlashObject;

	o = GetMenuFlashValueStorage().CreateTempFlashObject("red.game.witcher3.data.StaticMapPinData");
	o.SetMemberFlashUInt("id", NameToFlashUInt(tag));
	o.SetMemberFlashUInt("areaId", NameToFlashUInt(m_shownArea));
	o.SetMemberFlashUInt("journalAreaId", NameToFlashUInt(theGame.GetCommonMapManager().GetJournalAreaByPosition(m_shownArea, pos)));
	o.SetMemberFlashNumber("posX", pos.X);
	o.SetMemberFlashNumber("posY", pos.Y);
	o.SetMemberFlashString("description", description);
	o.SetMemberFlashString("label", label);
	o.SetMemberFlashString("type", type);
	o.SetMemberFlashString("filteredType", type);
	o.SetMemberFlashNumber("radius", 0);
	o.SetMemberFlashBool("isFastTravel", false);
	o.SetMemberFlashBool("isQuest", false);
	o.SetMemberFlashBool("isPlayer", isPlayer);  // shown whatever the legend filters (§1.6b)
	o.SetMemberFlashBool("isUserPin", false);
	o.SetMemberFlashNumber("distance", 0);
	o.SetMemberFlashNumber("rotation", rotation);
	flashArray.PushBackFlashObject(o);
}

function W3CFindPeerPos(id : int) : Vector
{
	return Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
}

// A peer's position inside any world (finite but huge floats pass the protocol check). Also false for NaN.
function W3CFindPosOk(pos : Vector) : bool
{
	return AbsF(pos.X) < 20000.0 && AbsF(pos.Y) < 20000.0 && AbsF(pos.Z) < 5000.0;
}

// ---- party panel ----

// Engine time of the last notice that was not the panel's (PartyPanel off hides the panel only if none came after it).
@addField(CR4Game)
var w3cFindOtherNoticeAt : float;

// Engine time until which the other notices, queued ones in turn, may still be on screen: the panel waits for it, so
// it never replaces a duel, voice, quest or world notice. Each counts at least W3CFindPanelPause().
@addField(CR4Game)
var w3cFindNoticeBusyUntil : float;

@addField(CR4Game)
var w3cFindPanelCalling : bool;

// Engine time of the panel's last notice; 0 = not shown since it was turned on.
@addField(CR4Game)
var w3cFindPanelAt : float;

// Fields added to CR4Game read as theGame.<field> in this wrap fail the script compile (witcherscript-api.md §1.6a).
@wrapMethod(CR4GuiManager)
function ShowNotification(messageText : string, optional duration : float, optional queue : bool) : void
{
	theGame.W3CFindNoticeShown(duration, queue);
	wrappedMethod(messageText, duration, queue);
}

@addMethod(CR4Game)
function W3CFindNoticeShown(duration : float, queue : bool) : void
{
	var start : float;

	if (w3cFindPanelCalling)
		return;
	w3cFindOtherNoticeAt = GetEngineTimeAsSeconds();
	start = w3cFindOtherNoticeAt;
	if (queue)  // shown after the notices before it, the panel's included
		start = MaxF(start, MaxF(w3cFindNoticeBusyUntil, w3cFindPanelAt + W3CFindPanelPeriod() + 1.5));
	w3cFindNoticeBusyUntil = MaxF(w3cFindNoticeBusyUntil, start + MaxF(W3CFindPanelPause(), duration / 1000.0));
}

function W3CFindPanelPeriod() : float
{
	return 5.0;
}

function W3CFindPanelPause() : float
{
	return 5.0;
}

// One line per partner: health, area, distance in our area, and how long ago its last STATE came (latency).
@addMethod(CR4Game)
function W3CFindPanelText() : string
{
	var id, n, area, hp : int;
	var text, line : string;
	var pos : Vector;

	area = W3CAreaCode(GetCommonMapManager().GetCurrentArea());
	text = "Co-op party, relay " + IntToString(W3C_Rtt()) + " ms";  // 0 on loopback; a PONG comes every second
	for (id = 1; id <= 5; id += 1)  // W3C_MAX_PLAYERS
	{
		if (id == W3C_PlayerId() || W3C_PeerSeq(id) == 0)
			continue;
		n += 1;
		line = "Player " + IntToString(id);
		hp = (int)W3C_Peer(id, 9);
		if (hp >= 0)
			line += "  " + IntToString(hp) + "%";
		pos = W3CFindPeerPos(id);
		if (area != 0 && W3CFindSameWorld((int)W3C_Peer(id, 5), area) && W3CFindPosOk(pos))
		{
			line += "  " + IntToString(RoundF(VecDistance(thePlayer.GetWorldPosition(), pos))) + " m";
		}
		else if (W3CAreaDisplayName((int)W3C_Peer(id, 5)) != "")
			line += "  " + W3CAreaDisplayName((int)W3C_Peer(id, 5));
		line += "  " + FloatToStringPrec(W3C_Peer(id, 12) / 1000.0, 1) + " s";
		text += "<br>" + line;
	}
	if (n == 0)
		text += "<br>no partners";
	return text;
}

// From W3CMenuTimer (every second, out of menus): PartyPanel on the options page shows the panel as a notice, refreshed
// every W3CFindPanelPeriod() while joined; off hides it unless another notice came after it.
@addMethod(CR4Game)
function W3CFindPanelTick(w : CInGameConfigWrapper) : void
{
	var now : float;
	var popup : CR4OverlayPopup;

	now = GetEngineTimeAsSeconds();
	if (w.GetVarValue('W3Coop', 'PartyPanel') != "true" || W3C_Status() != 2)
	{
		if (w3cFindPanelAt > 0 && w3cFindOtherNoticeAt < w3cFindPanelAt)
		{
			popup = (CR4OverlayPopup)GetGuiManager().GetPopup('OverlayPopup');
			if (popup)
				popup.HideNotification();
		}
		w3cFindPanelAt = 0;
		return;
	}
	if (now < w3cFindNoticeBusyUntil || (w3cFindPanelAt > 0 && now - w3cFindPanelAt < W3CFindPanelPeriod()))
		return;
	w3cFindPanelCalling = true;
	GetGuiManager().ShowNotification(W3CFindPanelText(), (W3CFindPanelPeriod() + 1.5) * 1000.0);
	w3cFindPanelCalling = false;
	if (w3cFindPanelAt == 0)
		LogChannel('W3C', "W3C panel on");
	w3cFindPanelAt = now;
}

// ---- travel to a partner ----

// The world path of an area a player may travel to by our menu: the worlds vanilla fast travel reaches; quest-only
// worlds (winter White Orchard, Vizima, Isle of Mists, the Spiral) never. The path comes from the game's own table for
// a name of our fixed list (W3CAreaName), never from a peer's data. "" = not allowed.
function W3CFindWorldPath(code : int) : string
{
	switch (code)
	{
		case 1:
		case 3:
		case 4:
		case 5:
		case 6:
		case 10:
		case 11:
			return theGame.GetCommonMapManager().GetWorldPathFromAreaType(W3CAreaName(code));
		default:
			return "";
	}
}

// 1 if two STATE area codes are one world (Velen and Novigrad are codes 3 and 4, Toussaint 10 and 11).
function W3CFindSameWorld(a : int, b : int) : bool
{
	return a == b || (W3CFindWorldPath(a) != "" && W3CFindWorldPath(a) == W3CFindWorldPath(b));
}

// Travel state (CR4Game: it outlives the player replaced by a world change). 0 = none, 1 = teleported in our world and
// waiting to check the spot, 2 = world change scheduled.
@addField(CR4Game)
var w3cFindTravel : int;

@addField(CR4Game)
var w3cFindTravelId : int;

@addField(CR4Game)
var w3cFindTravelCode : int;

@addField(CR4Game)
var w3cFindTravelAt : float;

@addField(CR4Game)
var w3cFindTravelTo : Vector;

@addField(CR4Game)
var w3cFindTravelFrom : Vector;

// The player the travel's teleport moves (states 1 and 3): a save loaded meanwhile spawns another one and voids the travel.
@addField(CR4Game)
var w3cFindTravelPlayer : CR4Player;

// Where the world change put the player: the fallback in the new world (no second load back).
@addField(CR4Game)
var w3cFindTravelArrived : Vector;

// How the last travel ended: 1 landed next to the partner, -1 undone or given up, 0 none or under way.
@addField(CR4Game)
var w3cFindTravelResult : int;

// Why the player cannot travel now, "" if they can (vanilla's fast-travel and meditation checks).
@addMethod(CR4Game)
function W3CFindTravelBlocked(sameWorld : bool, code : int, pos : Vector) : string
{
	if (w3cFindTravel != 0)
		return "already travelling";
	if (!W3CFindPosOk(pos))
		return "no valid position";
	if (!sameWorld && (W3CFindWorldPath(code) == "" || !GetCommonMapManager().IsWorldAvailable(W3CAreaName(code))))
		return "their area is not open to travel";
	if (!thePlayer.IsActionAllowed(EIAB_FastTravel) || (!sameWorld && !thePlayer.IsActionAllowed(EIAB_FastTravelGlobal)))
		return "travel is blocked here";
	if (thePlayer.IsInCombat() || thePlayer.IsThreatened())
		return "in combat";
	if (thePlayer.IsUsingVehicle())
		return "on a horse or a boat";
	if (thePlayer.IsSwimming())
		return "swimming";
	if (IsDialogOrCutscenePlaying() || IsBlackscreenOrFading())
		return "in a scene";
	if (w3cDuelOpp != 0 || w3cDuelFrom != 0 || w3cDuelTo != 0)
		return "in a duel or a duel challenge";
	return "";
}

// Travel to partner id from the options page (W3CMenuTimer): the target is the partner's last STATE, untrusted; the
// player lands on a safe spot next to it or, failing that, is put back in their own world or left where a world change
// put them (W3CFindTravelTick). No autosave, unlike vanilla fast travel.
@addMethod(CR4Game)
function W3CFindTravelStart(id : int) : void
{
	if (id == W3C_PlayerId() || W3C_PeerSeq(id) == 0)
	{
		LogChannel('W3C', "W3C travel " + IntToString(id) + " refused: not in the session");
		GetGuiManager().ShowNotification("Co-op: player " + IntToString(id) + " is not in the session");
		return;
	}
	W3CFindTravelGo(id, (int)W3C_Peer(id, 5), W3CFindPeerPos(id));
}

// Travel to `pos` in world `code` for partner id (its STATE, or its fast travel offer, M13): the target is untrusted.
@addMethod(CR4Game)
function W3CFindTravelGo(id : int, code : int, pos : Vector) : void
{
	var own : int;
	var reason, path : string;
	var rot : EulerAngles;

	own = W3CAreaCode(GetCommonMapManager().GetCurrentArea());
	path = W3CFindWorldPath(code);
	reason = W3CFindTravelBlocked(W3CFindSameWorld(code, own), code, pos);
	if (reason != "")
	{
		LogChannel('W3C', "W3C travel " + IntToString(id) + " refused: " + reason);
		GetGuiManager().ShowNotification("Co-op: cannot travel to player " + IntToString(id) + ": " + reason);
		return;
	}
	w3cFindTravelId = id;
	w3cFindTravelResult = 0;
	w3cFindTravelCode = code;
	w3cFindTravelTo = pos;
	w3cFindTravelFrom = thePlayer.GetWorldPosition();
	w3cFindTravelAt = GetEngineTimeAsSeconds();
	rot = thePlayer.GetWorldRotation();
	rot.Pitch = 0;
	rot.Roll = 0;
	GetGuiManager().ShowNotification("Co-op: travelling to player " + IntToString(id));
	w3cFindTravelPlayer = thePlayer;
	if (W3CFindSameWorld(code, own))
	{
		w3cFindTravel = 1;
		thePlayer.SetImmortalityMode(AIM_Invulnerable, AIC_SyncedAnim);  // the raw target may be in the air: no fall damage until the tick ends the travel
		FadeOutAsync(0.0);
		if (VecDistance2D(thePlayer.GetWorldPosition(), pos) > 100.0)  // as vanilla local fast travel: a loading screen while the target streams in
			SetSingleShotLoadingScreen(GetCommonMapManager().GetLocalisationNameFromAreaType(GetCommonMapManager().GetCurrentJournalAreaByPosition(pos)));
		thePlayer.TeleportWithRotation(pos, rot);
		LogChannel('W3C', "W3C travel " + IntToString(id) + " teleport");
	}
	else
	{
		w3cFindTravel = 2;
		ScheduleWorldChangeToPosition(path, pos, rot);
		LogChannel('W3C', "W3C travel " + IntToString(id) + " world change to area " + IntToString(code));
	}
}

// How long to look for a safe spot before travel is undone: after a teleport, after the new world's first tick.
function W3CFindTravelRetry(phase : int) : float
{
	if (phase == 1)
		return 5.0;
	return 15.0;
}

// From W3CMenuTimer: from 1 s after a teleport (2 s after the new world's player runs the timer) on, move to a safe spot
// next to the target once the game finds one, or back where the player came from after W3CFindTravelRetry.
@addMethod(CR4Game)
function W3CFindTravelTick() : void
{
	var spot : Vector;
	var rot : EulerAngles;
	var waited : float;

	waited = GetEngineTimeAsSeconds() - w3cFindTravelAt;
	if (w3cFindTravel == 2 && !W3CFindSameWorld(W3CAreaCode(GetCommonMapManager().GetCurrentArea()), w3cFindTravelCode))
	{
		if (thePlayer != w3cFindTravelPlayer)  // a save was loaded before the world change: the travel is void
		{
			LogChannel('W3C', "W3C travel " + IntToString(w3cFindTravelId) + " dropped: a save was loaded");
			w3cFindTravel = 0;
			w3cFindTravelResult = -1;
			return;
		}
		if (waited > 300.0)  // the world change never happened
		{
			LogChannel('W3C', "W3C travel " + IntToString(w3cFindTravelId) + " gave up: still in the old world");
			w3cFindTravel = 0;
			w3cFindTravelResult = -1;
		}
		return;
	}
	if (w3cFindTravel == 2)  // arrived, but the world change does not put the player at the position (T248: 186 m off)
	{
		LogChannel('W3C', "W3C travel " + IntToString(w3cFindTravelId) + " arrived " + FloatToStringPrec(VecDistance(
			thePlayer.GetWorldPosition(), w3cFindTravelTo), 1) + " m from the target");
		w3cFindTravel = 3;
		w3cFindTravelAt = GetEngineTimeAsSeconds();
		w3cFindTravelPlayer = thePlayer;
		thePlayer.SetImmortalityMode(AIM_Invulnerable, AIC_SyncedAnim);  // the new world's player
		w3cFindTravelArrived = thePlayer.GetWorldPosition();
		FadeOutAsync(0.0);
		thePlayer.TeleportWithRotation(w3cFindTravelTo, thePlayer.GetWorldRotation());
		return;
	}
	if (w3cFindTravel == 0)
		return;
	if (thePlayer != w3cFindTravelPlayer)  // a save was loaded meanwhile: the travel is void
	{
		LogChannel('W3C', "W3C travel " + IntToString(w3cFindTravelId) + " dropped: a save was loaded");
		w3cFindTravel = 0;
		w3cFindTravelResult = -1;
		FadeInAsync(1.0);
		return;
	}
	if ((w3cFindTravel == 1 && waited < 1.0) || (w3cFindTravel == 3 && waited < 2.0))
		return;
	rot = thePlayer.GetWorldRotation();
	if (!GetWorld().NavigationFindSafeSpot(w3cFindTravelTo, 0.5, 5.0, spot) && waited < W3CFindTravelRetry(w3cFindTravel))
		return;  // the navigation data may not have streamed in yet: try again next second
	if (GetWorld().NavigationFindSafeSpot(w3cFindTravelTo, 0.5, 5.0, spot))
	{
		thePlayer.TeleportWithRotation(spot, rot);
		w3cFindTravelResult = 1;
		LogChannel('W3C', "W3C travel " + IntToString(w3cFindTravelId) + " done at " + FloatToStringPrec(VecDistance(spot, w3cFindTravelTo), 1)
			+ " m from the target");
	}
	else if (w3cFindTravel == 1)
	{
		w3cFindTravelResult = -1;
		thePlayer.TeleportWithRotation(w3cFindTravelFrom, rot);
		LogChannel('W3C', "W3C travel " + IntToString(w3cFindTravelId) + " undone: no safe spot");
		GetGuiManager().ShowNotification("Co-op: no safe spot next to player " + IntToString(w3cFindTravelId) + ", travel undone");
	}
	else  // in their world already: a second load back helps nobody, stay where the load put us
	{
		w3cFindTravelResult = -1;
		thePlayer.TeleportWithRotation(w3cFindTravelArrived, rot);
		LogChannel('W3C', "W3C travel " + IntToString(w3cFindTravelId) + " no safe spot: left where the world change put us, "
			+ FloatToStringPrec(VecDistance(w3cFindTravelArrived, w3cFindTravelTo), 1) + " m from the target");
		GetGuiManager().ShowNotification("Co-op: in player " + IntToString(w3cFindTravelId) + "'s world, but could not get closer");
	}
	FadeInAsync(1.0);
	thePlayer.SetImmortalityMode(AIM_None, AIC_SyncedAnim);
	w3cFindTravel = 0;
}

// A heading in degrees as the map's "rotation", as vanilla UpdatePlayerPin turns its arrow (mapMenu.ws:821). A peer's
// heading is only checked to be finite: a huge one would never leave the loops below (Codex review), so it points north.
function W3CFindMapRotation(heading : float) : float
{
	var r : float;

	if (heading < -720.0 || heading > 720.0)
		return 0.0;
	r = -heading;
	while (r < 0.0)
		r += 360.0;
	while (r >= 360.0)
		r -= 360.0;
	return r;
}

// ---- minimap ----

// Each partner's arrow on the minimap (83h, §1.6b), in its own colour: the minimap draws the player's arrow itself and
// no pin type is an arrow, but it draws the map paths a script adds (CR4HudModuleMinimap2.AddMapPath, a polyline at
// world positions in an ARGB colour). An outlined chevron at the puppet, pointing where the partner faces; drawn again
// when it moved or turned, at most 10 times a second, and every 2 s (a rebuilt HUD drops it); gone with the puppet.
@addField(CR4Player)
var w3cFindArrowPos : array<Vector>;

@addField(CR4Player)
var w3cFindArrowYaw : array<float>;

@addField(CR4Player)
var w3cFindArrowOn : array<bool>;

@addField(CR4Player)
var w3cFindArrowDrawn : array<float>;  // engine time each arrow was last drawn

@addField(CR4Player)
var w3cFindArrowAt : float;

@addField(CR4Player)
var w3cFindArrowCount : int;  // arrows drawn since the game started (scenario map_arrows)

// Path ids of the arrows, 83000 + player id (vanilla quest paths number from 0).
function W3CFindArrowId(id : int) : int
{
	return 83000 + id;
}

// Length of an arrow in metres (UNKNOWN until seen: how large it looks at the minimap's zoom).
function W3CFindArrowSize() : float
{
	return 6.0;
}

// Farther than this (m), a partner's arrow stands this far from us toward it, pointing at it: the minimap shows about
// 38 m round the player on foot (measured on a screenshot, 83h) and gives no cue at its rim (HorseRacingNPC pin at 200 m:
// none). ponytail: a fixed reach, inside the rim when the minimap zooms out (horse); the minimap's zoom is UNKNOWN to us.
function W3CFindArrowReach() : float
{
	return 34.0;
}

// ARGB colour per player id: 1 green, 2 blue, 3 yellow, 4 red, 5 violet.
function W3CFindArrowColor(id : int) : int
{
	switch (id)
	{
		case 1:
			return -12135866;  // 0xFF46D246
		case 2:
			return -12151041;  // 0xFF4696FF
		case 3:
			return -10446;  // 0xFFFFD732
		case 4:
			return -42426;  // 0xFFFF5A46
		default:
			return -3640321;  // 0xFFC873FF
	}
}

@addMethod(CR4Player)
function W3CFindArrows(now : float) : void
{
	var id : int;
	var pos, dir : Vector;
	var yaw : float;

	if (w3cFindArrowOn.Size() != 6)
	{
		w3cFindArrowPos.Resize(6);
		w3cFindArrowYaw.Resize(6);
		w3cFindArrowOn.Resize(6);
		w3cFindArrowDrawn.Resize(6);
	}
	if (w3cFindArrowAt > 0.0 && now - w3cFindArrowAt < 0.1 && now >= w3cFindArrowAt)
		return;
	w3cFindArrowAt = now;
	for (id = 1; id <= 5; id += 1)
	{
		if (w3cPuppets.Size() > id && w3cPuppets[id])
		{
			pos = w3cPuppets[id].GetWorldPosition();
			yaw = w3cPuppetYaw[id];
			if (VecDistance2D(pos, GetWorldPosition()) > W3CFindArrowReach())  // at the rim, pointing the way
			{
				dir = VecNormalize2D(pos - GetWorldPosition());
				pos = GetWorldPosition() + dir * W3CFindArrowReach();
				yaw = VecHeading(dir);
			}
			if (!w3cFindArrowOn[id] || VecDistance2D(pos, w3cFindArrowPos[id]) > 0.3
				|| AbsF(AngleDistance(yaw, w3cFindArrowYaw[id])) > 5.0 || now - w3cFindArrowDrawn[id] > 2.0
				|| now < w3cFindArrowDrawn[id])
			{
				W3CFindArrowDraw(id, pos, yaw);
				w3cFindArrowDrawn[id] = now;
			}
		}
		else if (w3cFindArrowOn[id])
			W3CFindArrowClear(id);
	}
}

@addMethod(CR4Player)
function W3CFindArrowDraw(id : int, pos : Vector, yaw : float) : void
{
	var path : SMapPathInstance;
	var fwd, side : Vector;
	var len, k : float;
	var was : bool;

	was = w3cFindArrowOn[id];
	if (was)
		W3CFindArrowClear(id);
	len = W3CFindArrowSize();
	fwd = VecFromHeading(yaw) * len;
	side = VecFromHeading(yaw - 90.0) * (len * 0.5);
	path.id = W3CFindArrowId(id);
	path.position = pos;
	path.color = W3CFindArrowColor(id);
	path.lineWidth = 3.0;  // 5 looked the same (2026-12-20 screenshot): the outlines nested below make it bold
	// points relative to the position (MapPath.DrawCurve adds them): back left, tip, back right, notch, back left, for
	// the arrow and two smaller ones inside it (one path: an outline alone is thin, above all on the Deck's 1280x800)
	for (k = 1.0; k > 0.3; k -= 0.3)
	{
		path.splinePoints.PushBack((fwd * (-0.5) - side) * k);
		path.splinePoints.PushBack(fwd * (0.5 * k));
		path.splinePoints.PushBack((fwd * (-0.5) + side) * k);
		path.splinePoints.PushBack(fwd * (-0.25 * k));
		path.splinePoints.PushBack((fwd * (-0.5) - side) * k);
	}
	theGame.GetCommonMapManager().AddMapPathToMinimap(path);
	if (!was)
		LogChannel('W3C', "W3C minimap arrow " + IntToString(id) + " on");
	w3cFindArrowOn[id] = true;
	w3cFindArrowCount += 1;
	w3cFindArrowPos[id] = pos;
	w3cFindArrowYaw[id] = yaw;
}

@addMethod(CR4Player)
function W3CFindArrowClear(id : int) : void
{
	var ids : array<int>;

	ids.PushBack(W3CFindArrowId(id));
	theGame.GetCommonMapManager().DeleteMapPathsFromMinimap(ids);
	w3cFindArrowOn[id] = false;
}

@addMethod(CR4Player)
function W3CFindArrowShown(id : int) : bool
{
	return w3cFindArrowOn.Size() > id && w3cFindArrowOn[id];
}

@addMethod(CR4Player)
function W3CFindArrowDraws() : int
{
	return w3cFindArrowCount;
}
