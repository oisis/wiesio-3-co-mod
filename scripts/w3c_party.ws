// M13 party: fast travel together (an offer to follow) and map pings (docs/re/witcherscript-api.md §8.5).
// FASTTRAVEL (EVENT kind 11): arg 0 = destination world + the world left * 256 + z * 65536, arg 1 and 2 = x, y in whole
// metres.
// PING (EVENT kind 10): arg 0 = the shown map's world code, arg 1 and 2 = x, y in whole metres.

// ---- fast travel: the one who travels ----

@wrapMethod(CCommonMapManager)
function PerformLocalFastTravelTeleport(destinationPinTag : name)
{
	var pos : Vector;
	var rot : EulerAngles;

	// the arrival vanilla computes next (GetLocalFastTravelPointPosition reads the same pins), lands within 0.1 m (§8.5)
	if (!thePlayer.IsSailing() && GetFastTravelPointPosition(theGame.GetWorld().GetDepotPath(), destinationPinTag, true, pos, rot))
		theGame.W3CPartyFastTravelSend(W3CAreaCode(GetCurrentArea()), W3CAreaCode(GetCurrentArea()), pos);
	wrappedMethod(destinationPinTag);
}

@wrapMethod(CCommonMapManager)
function PerformGlobalFastTravelTeleport(destinationArea : name, destinationPinTag : name)
{
	var pos : Vector;
	var rot : EulerAngles;
	var path : string;

	path = GetWorldPathFromAreaType(destinationArea);
	if (!thePlayer.IsSailing() && path != "" && GetFastTravelPointPosition(path, destinationPinTag, true, pos, rot))
		theGame.W3CPartyFastTravelSend(W3CAreaCode(destinationArea), W3CAreaCode(GetCurrentArea()), pos);
	wrappedMethod(destinationArea, destinationPinTag);
}

// Each partner in the session gets the offer, with the world we leave (the receivers compare it with theirs: our STATE may
// already be in the destination when a paused receiver reads it); a world travel cannot reach (W3CFindWorldPath) sends none.
@addMethod(CR4Game)
function W3CPartyFastTravelSend(code : int, left : int, pos : Vector) : void
{
	var id, n : int;

	pos = Vector((float)RoundF(pos.X), (float)RoundF(pos.Y), (float)RoundF(pos.Z), 1.0);  // whole metres as sent (RoundF truncates): the receiver checks it so
	if (W3CFindWorldPath(code) == "" || left < 1 || left > 255 || !W3CFindPosOk(pos))
		return;
	for (id = 1; id <= 5; id += 1)  // W3C_MAX_PLAYERS
	{
		if (id != W3C_PlayerId() && W3C_PeerSeq(id) != 0
			&& W3C_SendEvent(id, 11, code + left * 256 + RoundF(pos.Z) * 65536, RoundF(pos.X), RoundF(pos.Y)) != 0)
			n += 1;
	}
	if (n > 0)
		LogChannel('W3C', "W3C party fast travel sent to " + IntToString(n) + ", area " + IntToString(code) + " from "
			+ IntToString(left) + " at " + W3CPartyPosText(pos));
}

function W3CPartyPosText(pos : Vector) : string
{
	return IntToString(RoundF(pos.X)) + " " + IntToString(RoundF(pos.Y)) + " " + IntToString(RoundF(pos.Z));
}

// ---- fast travel: the others (an offer per sender, Follow on the options page) ----

@addField(CR4Game)
var w3cPartyOfferAt : array<float>;  // engine time per sender 1..5, 0 = none

@addField(CR4Game)
var w3cPartyOfferCode : array<int>;

@addField(CR4Game)
var w3cPartyOfferPos : array<Vector>;

@addField(CR4Game)
var w3cPartyOfferKey : array<int>;  // the stream key it came on: another membership in the slot voids it

@addField(CR4Game)
var w3cPartyNoticeAt : array<float>;  // per sender 1..5 its last offer notice, 7..11 its last ping notice (W3CPartyNoticeDue)

function W3CPartyOfferTime() : float
{
	return 60.0;
}

@addMethod(CR4Game)
function W3CPartyArrays() : void
{
	if (w3cPartyOfferAt.Size() == 6)
		return;
	w3cPartyOfferAt.Resize(6);
	w3cPartyOfferCode.Resize(6);
	w3cPartyOfferPos.Resize(6);
	w3cPartyOfferKey.Resize(6);
	w3cPartyNoticeAt.Resize(12);
	w3cPartyPingKey.Resize(6);
	w3cPartyPingAt.Resize(6);
	w3cPartyPingCode.Resize(6);
	w3cPartyPingPos.Resize(6);
}

// The low byte of a: the world code in arg 0 of PING or FASTTRAVEL (a may be negative: FASTTRAVEL's z is in its top bits).
function W3CPartyCode(a : int) : int
{
	return ((a % 256) + 256) % 256;
}

// The sender's offer to follow it, kept when the world it left is ours (a filter: the sender's word) and the destination
// is a world travel can reach. Nothing moves until Follow (W3CPartyFollow).
@addMethod(CR4Game)
function W3CPartyFastTravelEvent(from : int, a : int, x : int, y : int, key : int) : void
{
	var code, left, rest, own : int;
	var pos : Vector;

	if (from < 1 || from > 5 || from == W3C_PlayerId() || key == 0)
		return;
	code = W3CPartyCode(a);
	rest = (a - code) / 256;  // exact: the world left + z * 256
	left = W3CPartyCode(rest);
	pos = Vector((float)x, (float)y, (float)((rest - left) / 256), 1.0);
	own = W3CAreaCode(GetCommonMapManager().GetCurrentArea());
	if (W3CFindWorldPath(code) == "" || !W3CFindPosOk(pos) || W3C_PeerSeq(from) == 0 || !W3CFindSameWorld(left, own))
	{
		LogChannel('W3C', "W3C party offer from " + IntToString(from) + " ignored: from another world or not a travel world");
		return;
	}
	W3CPartyArrays();
	w3cPartyOfferAt[from] = GetEngineTimeAsSeconds();
	w3cPartyOfferCode[from] = code;
	w3cPartyOfferPos[from] = pos;
	w3cPartyOfferKey[from] = key;
	LogChannel('W3C', "W3C party offer from " + IntToString(from) + ", area " + IntToString(code) + " at " + W3CPartyPosText(pos));
	if (W3CPartyNoticeDue(from))
		GetGuiManager().ShowNotification("Co-op: player " + IntToString(from) + " fast travelled " + W3CPartyWhere(code, pos, "to")
			+ ". Co-op: Follow (Options, Gameplay) within " + IntToString(RoundF(W3CPartyOfferTime())) + " s to go there");
}

// One notice per sender and kind (slot: from for offers, from + 6 for pings) every W3CPartyNoticeGap, so a flood cannot
// push other notices away, and a mark does not hide the offer that follows it.
@addMethod(CR4Game)
function W3CPartyNoticeDue(slot : int) : bool
{
	var now : float;

	now = GetEngineTimeAsSeconds();
	if (w3cPartyNoticeAt[slot] > 0 && now - w3cPartyNoticeAt[slot] < W3CPartyNoticeGap())
		return false;
	w3cPartyNoticeAt[slot] = now;
	return true;
}

function W3CPartyNoticeGap() : float
{
	return 3.0;
}

// An entry from sender `id` that came on stream `key` is still that membership's.
function W3CPartyKeyOk(id : int, key : int) : bool
{
	return W3C_PeerSeq(id) != 0 && W3C_EventKey(id) == key;
}

// "<into> <area>" in another world ("to" for a fast travel, "in" for a mark), else "<distance> m <direction>" from us.
@addMethod(CR4Game)
function W3CPartyWhere(code : int, pos : Vector, into : string) : string
{
	var region : string;

	if (W3CFindSameWorld(code, W3CAreaCode(GetCommonMapManager().GetCurrentArea())))
		return IntToString(RoundF(VecDistance2D(thePlayer.GetWorldPosition(), pos))) + " m "
			+ W3CPartyDirection(pos - thePlayer.GetWorldPosition());
	region = W3CAreaDisplayName(code);
	if (region == "")
		return into + " another region";
	return into + " " + region;
}

// Eight compass points; the world's X is east and Y north (the world map draws them so, §8.5).
function W3CPartyDirection(d : Vector) : string
{
	var ns, ew : string;

	if (d.Y >= 0)
		ns = "north";
	else
		ns = "south";
	if (d.X >= 0)
		ew = "east";
	else
		ew = "west";
	if (AbsF(d.X) < 0.414 * AbsF(d.Y))  // tan 22.5°
		return ns;
	if (AbsF(d.Y) < 0.414 * AbsF(d.X))
		return ew;
	return ns + "-" + ew;
}

// The Follow option: M10 travel to the newest offer still live from a partner still in the session.
@addMethod(CR4Game)
function W3CPartyFollow() : void
{
	var id, best, was : int;
	var now : float;

	W3CPartyArrays();
	now = GetEngineTimeAsSeconds();
	for (id = 1; id <= 5; id += 1)
	{
		if (w3cPartyOfferAt[id] > 0 && now - w3cPartyOfferAt[id] <= W3CPartyOfferTime() && W3CPartyKeyOk(id, w3cPartyOfferKey[id])
			&& (best == 0 || w3cPartyOfferAt[id] > w3cPartyOfferAt[best]))
			best = id;
	}
	if (best == 0)
	{
		LogChannel('W3C', "W3C party follow: no offer");
		GetGuiManager().ShowNotification("Co-op: nobody to follow (an offer lasts " + IntToString(RoundF(W3CPartyOfferTime())) + " s)");
		return;
	}
	LogChannel('W3C', "W3C party follow " + IntToString(best));
	was = w3cFindTravel;
	W3CFindTravelGo(best, w3cPartyOfferCode[best], w3cPartyOfferPos[best]);
	if (was == 0 && w3cFindTravel != 0)
		w3cPartyOfferAt[best] = 0;  // used once it starts; a refusal (a horse, combat) keeps it for another Follow
}

// ---- map pings ----

@addField(CR4Game)
var w3cPartyPingAt : array<float>;  // engine time per sender 1..5, 0 = none

@addField(CR4Game)
var w3cPartyPingCode : array<int>;

@addField(CR4Game)
var w3cPartyPingPos : array<Vector>;

@addField(CR4Game)
var w3cPartyPingKey : array<int>;

function W3CPartyPingTime() : float
{
	return 120.0;
}

// After vanilla set or removed the player's own pin: a pin now at (posX, posY) goes to the partners.
@wrapMethod(CR4MapMenu)
function OnUserMapPinSet(posX : float, posY : float, type : int, fromSelectionPanel : bool, insideBounds : bool)
{
	// no `return` in this wrap of an event: a bare one disables the mod (witcherscript-api.md §8.5)
	wrappedMethod(posX, posY, type, fromSelectionPanel, insideBounds);
	theGame.W3CPartyPingSend(m_shownArea, posX, posY);
}

@addMethod(CR4Game)
function W3CPartyPingSend(area : name, x : float, y : float) : void
{
	var m : CCommonMapManager;
	var id, n, i, pinId, pinType, code : int;
	var pinArea : name;
	var px, py : float;
	var found : bool;

	if (!W3CPartyShareOn())
		return;
	code = W3CAreaCode(area);
	if (code < 1 || code > 255 || !W3CFindPosOk(Vector((float)RoundF(x), (float)RoundF(y), 0)))
		return;
	m = GetCommonMapManager();
	for (i = m.GetUserMapPinCount() - 1; i >= 0 && !found; i -= 1)
		found = m.GetUserMapPinByIndex(i, pinId, pinArea, px, py, pinType) && AbsF(px - x) < 0.5 && AbsF(py - y) < 0.5
			&& W3CFindSameWorld(W3CAreaCode(pinArea), code);  // vanilla stores the world's area (GetAreaFromWorldPath)
	if (!found)  // the click removed a pin
		return;
	for (id = 1; id <= 5; id += 1)  // W3C_MAX_PLAYERS
	{
		if (id != W3C_PlayerId() && W3C_PeerSeq(id) != 0 && W3C_SendEvent(id, 10, code, RoundF(x), RoundF(y)) != 0)
			n += 1;
	}
	if (n > 0)  // no sender cooldown: the receiver limits notices and the relay the rate (a full event window drops one)
		LogChannel('W3C', "W3C party ping sent to " + IntToString(n) + ", area " + IntToString(code) + " at "
			+ IntToString(RoundF(x)) + " " + IntToString(RoundF(y)));
}

// Share map marks: unset reads "" (on); off neither sends nor shows marks.
@addMethod(CR4Game)
function W3CPartyShareOn() : bool
{
	return GetInGameConfigWrapper().GetVarValue('W3Coop', 'ShareMapMarks') != "false";
}

// A partner's mark replaces its previous one; drawn on that world's map only (the UpdateEntityPins wrap), never added
// as a user pin.
@addMethod(CR4Game)
function W3CPartyPingEvent(from : int, a : int, x : int, y : int, key : int) : void
{
	var code : int;
	var pos : Vector;

	if (from < 1 || from > 5 || from == W3C_PlayerId() || W3C_PeerSeq(from) == 0 || key == 0 || !W3CPartyShareOn())
		return;
	code = W3CPartyCode(a);
	pos = Vector((float)x, (float)y, 0, 1.0);
	if (!W3CFindPosOk(pos))
		return;
	W3CPartyArrays();
	w3cPartyPingAt[from] = GetEngineTimeAsSeconds();
	w3cPartyPingCode[from] = code;
	w3cPartyPingPos[from] = pos;
	w3cPartyPingKey[from] = key;
	LogChannel('W3C', "W3C party ping from " + IntToString(from) + ", area " + IntToString(code) + " at " + IntToString(x) + " "
		+ IntToString(y));
	if (W3CPartyNoticeDue(from + 6))
		GetGuiManager().ShowNotification("Co-op: player " + IntToString(from) + " marked a place " + W3CPartyWhere(code, pos, "in"));
}

// The live ping of sender `id` on the map of world `code`, if any.
@addMethod(CR4Game)
function W3CPartyPingOn(id : int, code : int, out pos : Vector) : bool
{
	W3CPartyArrays();
	if (w3cPartyPingAt[id] <= 0 || !W3CPartyShareOn())
		return false;
	if (!W3CPartyKeyOk(id, w3cPartyPingKey[id]) || GetEngineTimeAsSeconds() - w3cPartyPingAt[id] > W3CPartyPingTime())
	{
		w3cPartyPingAt[id] = 0;  // gone with its sender's membership, or old
		return false;
	}
	pos = w3cPartyPingPos[id];
	return W3CFindSameWorld(w3cPartyPingCode[id], code);
}

function W3CPartyPingTag(id : int) : name
{
	switch (id)
	{
		case 1:
			return 'w3c_ping_1';
		case 2:
			return 'w3c_ping_2';
		case 3:
			return 'w3c_ping_3';
		case 4:
			return 'w3c_ping_4';
		default:
			return 'w3c_ping_5';
	}
}
