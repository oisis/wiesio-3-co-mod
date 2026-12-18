// M5 giving gold (docs/m5-design.md): the GOLD event (kind 7, shared/protocol.h): op 1 GIVE and op 2 GOT, then the transfer
// id and the amount. The giver queues GIVE, and only when the plugin queued it takes the gold and holds a no-save lock;
// the receiver queues GOT until the plugin takes it, then adds the gold. GOT releases the giver. Never resent: if the
// stream key of the pair changes (W3C_EventKey) or the peer is gone 30 s, the giver gets its gold back and the receiver
// drops the entry. A peer that is present (even in a menu) never times out. Leaving the session ends presence
// (W3C_Status != 2), so the 30 s rule applies to our own leave as well.
// Vanilla gold: CPlayer GetMoney / AddMoney / RemoveMoney game/player/player.ws:2141-2154 (the inventory's
// inventoryComponent.ws:149-191), the reward popup thePlayer.DisplayItemRewardNotification('Crowns', n) as
// game/r4Game.ws:1125-1132 (game/player/r4Player.ws:11480).

function W3CGoldLapseTime() : float
{
	return 30.0;
}

function W3CGoldMax() : int
{
	return 1000000;  // W3C_GOLD_MAX, shared/protocol.h
}

// The options page's GoldAmount index (w3coop.xml) as crowns.
function W3CGoldAmount(index : int) : int
{
	if (index == 1)
		return 50;
	if (index == 2)
		return 100;
	if (index == 3)
		return 500;
	if (index == 4)
		return 1000;
	if (index == 5)
		return 5000;
	return 10;
}

// Our pending gift as the giver (to 0 = none).
@addField(CR4Game)
var w3cGoldTo : int;

@addField(CR4Game)
var w3cGoldId : int;

@addField(CR4Game)
var w3cGoldSum : int;

@addField(CR4Game)
var w3cGoldKey : int;

@addField(CR4Game)
var w3cGoldSeenAt : float;

@addField(CR4Game)
var w3cGoldLock : int;

@addField(CR4Game)
var w3cGoldNextId : int;

// Gifts to us not yet taken (cap 16).
@addField(CR4Game)
var w3cGoldInFrom : array<int>;

@addField(CR4Game)
var w3cGoldInId : array<int>;

@addField(CR4Game)
var w3cGoldInAmount : array<int>;

@addField(CR4Game)
var w3cGoldInKey : array<int>;

@addField(CR4Game)
var w3cGoldInSeenAt : array<float>;

// "" = not lapsed, else why: the pair's stream key changed, or the peer was absent W3CGoldLapseTime(). The caller sets
// lastSeen to now for a present peer first (W3CGoldPresent).
@addMethod(CR4Game)
function W3CGoldLapsed(peer : int, key : int, lastSeen : float, now : float) : string
{
	var cur : int;

	cur = W3C_EventKey(peer);
	if (cur != 0 && cur != key)
		return "changed";
	if (now - lastSeen > W3CGoldLapseTime())
		return "absent";
	return "";
}

@addMethod(CR4Game)
function W3CGoldPresent(peer : int) : bool
{
	return W3C_Status() == 2 && W3CDuelPresent(peer);
}

// The Give gold toggle (w3c_menu.ws): the nearest player in reach, the amount of the options page.
@addMethod(CR4Game)
function W3CGoldGive(amount : int) : void
{
	var target : int;
	var key : int;

	if (W3C_Status() != 2 || W3C_PlayerId() == 0)
	{
		W3CDuelNotice("Gold: not in a session");
		LogChannel('W3C', "W3C gold give refused, not in a session");
		return;
	}
	if (w3cGoldTo != 0)
	{
		W3CDuelNotice("Gold: waiting for player " + IntToString(w3cGoldTo));
		return;
	}
	W3CDuelSize();
	target = W3CDuelNearest();
	if (target == 0)
	{
		W3CDuelNotice("Gold: no player within " + IntToString((int)W3CDuelRange()) + " m");
		return;
	}
	if (amount < 1 || amount > W3CGoldMax() || amount > thePlayer.GetMoney())
	{
		W3CDuelNotice("Gold: not enough crowns");
		return;
	}
	w3cGoldNextId += 1;
	key = W3C_SendEvent(target, 7, 1, w3cGoldNextId, amount);
	if (key == 0)
	{
		W3CDuelNotice("Gold: not now, try again");
		return;
	}
	thePlayer.RemoveMoney(amount);
	CreateNoSaveLock("w3c_gold", w3cGoldLock, true, false);
	w3cGoldTo = target;
	w3cGoldId = w3cGoldNextId;
	w3cGoldSum = amount;
	w3cGoldKey = key;
	w3cGoldSeenAt = GetEngineTimeAsSeconds();
	LogChannel('W3C', "W3C gold give " + IntToString(w3cGoldId) + " to " + IntToString(target) + " amount "
		+ IntToString(amount) + " sent");
}

// The GOLD event (w3c_mob.ws W3CMobEvents).
@addMethod(CR4Game)
function W3CGoldEvent(from : int, op : int, id : int, amount : int) : void
{
	var n : int;

	if (id < 1 || amount < 1 || amount > W3CGoldMax())
		return;
	if (op == 2)
	{
		if (w3cGoldTo != 0 && from == w3cGoldTo && id == w3cGoldId && amount == w3cGoldSum)
		{
			LogChannel('W3C', "W3C gold give " + IntToString(id) + " to " + IntToString(from) + " got");
			W3CDuelNotice("Player " + IntToString(from) + " received " + IntToString(amount) + " crowns");
			W3CGoldGiverEnd();
		}
		else
			LogChannel('W3C', "W3C gold stray got " + IntToString(id) + " from " + IntToString(from));
	}
	else if (op == 1)
	{
		n = w3cGoldInFrom.Size();
		if (n >= 16)
		{
			LogChannel('W3C', "W3C gold give " + IntToString(id) + " from " + IntToString(from) + " dropped full");
			return;
		}
		w3cGoldInFrom.PushBack(from);
		w3cGoldInId.PushBack(id);
		w3cGoldInAmount.PushBack(amount);
		w3cGoldInKey.PushBack(W3C_EventKey(from));
		w3cGoldInSeenAt.PushBack(GetEngineTimeAsSeconds());
	}
}

@addMethod(CR4Game)
function W3CGoldGiverEnd() : void
{
	ReleaseNoSaveLock(w3cGoldLock);
	w3cGoldTo = 0;
}

@addMethod(CR4Game)
function W3CGoldInRemove(i : int) : void
{
	w3cGoldInFrom.Erase(i);
	w3cGoldInId.Erase(i);
	w3cGoldInAmount.Erase(i);
	w3cGoldInKey.Erase(i);
	w3cGoldInSeenAt.Erase(i);
}

// Every frame (W3CPuppetTick): the giver's lapse, then each incoming gift: take it (GOT queued) or let it lapse.
@addMethod(CR4Game)
function W3CGoldTick(now : float) : void
{
	var i : int;
	var why : string;
	var from : int;
	var id : int;
	var amount : int;

	if (w3cGoldTo != 0)
	{
		if (W3CGoldPresent(w3cGoldTo))
			w3cGoldSeenAt = now;
		why = W3CGoldLapsed(w3cGoldTo, w3cGoldKey, w3cGoldSeenAt, now);
		if (why != "")
		{
			thePlayer.AddMoney(w3cGoldSum);  // no reward popup: it is our own gold back
			W3CDuelNotice("Gold for player " + IntToString(w3cGoldTo) + " came back");
			LogChannel('W3C', "W3C gold give " + IntToString(w3cGoldId) + " to " + IntToString(w3cGoldTo)
				+ " refunded " + why);
			W3CGoldGiverEnd();
		}
	}
	for (i = w3cGoldInFrom.Size() - 1; i >= 0; i -= 1)
	{
		from = w3cGoldInFrom[i];
		id = w3cGoldInId[i];
		amount = w3cGoldInAmount[i];
		if (W3CGoldPresent(from))
			w3cGoldInSeenAt[i] = now;
		why = W3CGoldLapsed(from, w3cGoldInKey[i], w3cGoldInSeenAt[i], now);
		if (why != "")
		{
			LogChannel('W3C', "W3C gold give " + IntToString(id) + " from " + IntToString(from) + " dropped " + why);
			W3CGoldInRemove(i);
		}
		else if (W3C_SendEvent(from, 7, 2, id, amount) != 0)
		{
			thePlayer.AddMoney(amount);
			thePlayer.DisplayItemRewardNotification('Crowns', amount);
			W3CDuelNotice("Player " + IntToString(from) + " gave you " + IntToString(amount) + " crowns");
			LogChannel('W3C', "W3C gold got " + IntToString(id) + " from " + IntToString(from) + " amount "
				+ IntToString(amount));
			W3CGoldInRemove(i);
		}
	}
}
