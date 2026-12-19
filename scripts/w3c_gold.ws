// M5 giving gold (docs/m5-design.md): the GOLD event (kind 7, shared/protocol.h): op 1 GIVE and op 2 GOT, then the transfer
// id and the amount. The giver queues GIVE, and only when the plugin queued it takes the gold and holds a no-save lock;
// the receiver queues GOT until the plugin takes it, then adds the gold. GOT releases the giver. Never resent. The
// giver gets its gold back when the stream key of the pair changes (W3C_EventKey) or the receiver has not been a member
// of our session (W3C_PeerMember: seen and not left, whatever the age of its STATEs, which stop in a menu) for 30 s.
// The receiver drops an entry only when the giver's stream key changed; one entry per sender. Our own leave ends our
// view of the membership (W3C_PeerMember 0), so the 30 s rule applies to our own leave as well.
// Vanilla gold: CPlayer GetMoney / AddMoney / RemoveMoney game/player/player.ws:2141-2154 (the inventory's
// inventoryComponent.ws:149-191), the reward popup thePlayer.DisplayItemRewardNotification('Crowns', n) as
// game/r4Game.ws:1125-1132 (game/player/r4Player.ws:11480).

function W3CGoldLapseTime() : float
{
	return 30.0;
}

function W3CGoldMax() : int
{
	return 5000;  // W3C_GOLD_MAX, shared/protocol.h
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
// Engine time of the last "waits for the backup" line (once per 5 s).
@addField(CR4Game)
var w3cGoldWaitLogAt : float;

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

// Gifts to us not yet taken, one per sender.
@addField(CR4Game)
var w3cGoldInFrom : array<int>;

@addField(CR4Game)
var w3cGoldInId : array<int>;

@addField(CR4Game)
var w3cGoldInAmount : array<int>;

@addField(CR4Game)
var w3cGoldInKey : array<int>;

// When we last logged an ignored GIVE of each sender (1..5), to log one line per 5 s.
@addField(CR4Game)
var w3cGoldIgnoredAt : array<float>;

// The pair's stream key changed (a new membership pair: what was in flight is gone).
@addMethod(CR4Game)
function W3CGoldKeyChanged(peer : int, key : int) : bool
{
	var cur : int;

	cur = W3C_EventKey(peer);
	return cur != 0 && cur != key;
}

// The index of the gift of this sender, -1 = none.
@addMethod(CR4Game)
function W3CGoldInIndex(from : int) : int
{
	var i : int;

	for (i = 0; i < w3cGoldInFrom.Size(); i += 1)
	{
		if (w3cGoldInFrom[i] == from)
			return i;
	}
	return -1;
}

// The Give gold toggle (w3c_menu.ws): the nearest player in reach, the amount of the options page.
@addMethod(CR4Game)
function W3CGoldGive(amount : int) : void
{
	var target : int;
	var key : int;
	var next : int;

	if (W3C_Status() != 2 || W3C_PlayerId() == 0)
	{
		W3CDuelNotice("Gold: not in a session");
		LogChannel('W3C', "W3C gold give refused, not in a session");
		return;
	}
	if (w3cGoldTo != 0)
	{
		W3CDuelNotice("Gold: waiting for player " + IntToString(w3cGoldTo) + " (leave the session to take it back)");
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
	next = w3cGoldNextId + 1;
	key = W3C_SendEvent(target, 7, 1, next, amount);
	if (key == 0)
	{
		W3CDuelNotice("Gold: not now, try again");
		return;
	}
	w3cGoldNextId = next;  // a failed queue burns no id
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

// The GOLD event (w3c_mob.ws W3CMobEvents); key = the stream key the event came on (W3C_EventField 4).
@addMethod(CR4Game)
function W3CGoldEvent(from : int, op : int, id : int, amount : int, key : int) : void
{
	var i : int;
	var now : float;

	if (key == 0 || id < 1 || amount < 1 || amount > W3CGoldMax())
		return;
	if (op == 2)
	{
		if (w3cGoldTo != 0 && from == w3cGoldTo && id == w3cGoldId && amount == w3cGoldSum && key == w3cGoldKey)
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
		i = W3CGoldInIndex(from);
		if (i >= 0)
		{
			if (w3cGoldInKey[i] == key)
			{
				now = GetEngineTimeAsSeconds();
				if (w3cGoldIgnoredAt.Size() != 6)
					w3cGoldIgnoredAt.Resize(6);
				if (now - w3cGoldIgnoredAt[from] > 5.0)
				{
					w3cGoldIgnoredAt[from] = now;
					LogChannel('W3C', "W3C gold give " + IntToString(id) + " from " + IntToString(from)
						+ " ignored, one pending");
				}
				return;
			}
			W3CGoldInRemove(i);  // the entry is of a dead stream
		}
		w3cGoldInFrom.PushBack(from);
		w3cGoldInId.PushBack(id);
		w3cGoldInAmount.PushBack(amount);
		w3cGoldInKey.PushBack(key);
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
}

// Every frame (W3CPuppetTick): the giver's lapse, then each incoming gift: take it (GOT queued) or drop it.
@addMethod(CR4Game)
function W3CGoldTick(now : float) : void
{
	var i : int;
	var why : string;
	var from : int;
	var id : int;
	var amount : int;
	var k : int;

	if (w3cGoldTo != 0)
	{
		if (W3C_PeerMember(w3cGoldTo) != 0)
			w3cGoldSeenAt = now;
		why = "";
		if (W3CGoldKeyChanged(w3cGoldTo, w3cGoldKey))
			why = "changed";
		else if (now - w3cGoldSeenAt > W3CGoldLapseTime())
			why = "gone";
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
		if (W3CGoldKeyChanged(from, w3cGoldInKey[i]))
		{
			LogChannel('W3C', "W3C gold give " + IntToString(id) + " from " + IntToString(from) + " dropped changed");
			W3CGoldInRemove(i);
		}
		else if (amount > 2147483647 - thePlayer.GetMoney())
		{
			LogChannel('W3C', "W3C gold give " + IntToString(id) + " from " + IntToString(from) + " dropped overflow");
			W3CGoldInRemove(i);
		}
		else if (W3C_BackupDone() != 1)
		{
			// hard rule 7: no gold into a save that is not backed up (client/backup.c). Held, not dropped: without its
			// GOT the giver keeps its no-save lock until we leave; the backup ends seconds after the join (failed: until
			// we restart the game, and the giver's 30 s lapse returns its gold)
			if (now - w3cGoldWaitLogAt > W3CMobHitLogGap())
			{
				w3cGoldWaitLogAt = now;
				LogChannel('W3C', "W3C gold give " + IntToString(id) + " from " + IntToString(from) + " waits for the backup "
					+ IntToString(W3C_BackupDone()));
			}
		}
		else
		{
			k = W3C_SendEventOn(from, w3cGoldInKey[i], 7, 2, id, amount);  // only on the gift's own stream
			if (k == 0)
			{
				if (W3CGoldKeyChanged(from, w3cGoldInKey[i]))
				{
					LogChannel('W3C', "W3C gold give " + IntToString(id) + " from " + IntToString(from) + " dropped changed");
					W3CGoldInRemove(i);
				}
			}
			else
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
}
