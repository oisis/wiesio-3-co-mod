// M5 giving gold (docs/m5-design.md): the GOLD event (kind 7, shared/protocol.h): op 1 GIVE and op 2 GOT, then the transfer
// id and the amount, on the gift handshake of w3c_gift.ws (take on a queued GIVE, release on GOT, refund on a changed key
// or 30 s without the receiver, the receiver waits for the save backup). The receiver queues GOT until the plugin takes
// it, then adds the gold.
// Vanilla gold: CPlayer GetMoney / AddMoney / RemoveMoney game/player/player.ws:2141-2154 (the inventory's
// inventoryComponent.ws:149-191), the reward popup thePlayer.DisplayItemRewardNotification('Crowns', n) as
// game/r4Game.ws:1125-1132 (game/player/r4Player.ws:11480).

function W3CGoldMax() : int
{
	return 5000;  // W3C_GOLD_MAX, shared/protocol.h
}

// An amount of the page's Give gold list (w3coop.xml, its entry minus 1) as crowns.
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

// The handshake (w3c_gift.ws), made at first use.
@addField(CR4Game)
var w3cGold : W3CGift;

// The amount of our pending gift.
@addField(CR4Game)
var w3cGoldSum : int;

@addMethod(CR4Game)
function W3CGoldGift() : W3CGift
{
	if (!w3cGold)
	{
		w3cGold = new W3CGift in this;
		w3cGold.tag = "gold";
		w3cGold.lockName = "w3c_gold";
	}
	return w3cGold;
}

// The Give gold toggle (w3c_menu.ws): the nearest player in reach, the amount of the options page.
@addMethod(CR4Game)
function W3CGoldGive(amount : int) : void
{
	var g : W3CGift;
	var target : int;
	var key : int;

	g = W3CGoldGift();
	if (W3C_Status() != 2 || W3C_PlayerId() == 0)
	{
		W3CDuelNotice("Gold: not in a session");
		LogChannel('W3C', "W3C gold give refused, not in a session");
		return;
	}
	if (g.to != 0)
	{
		W3CDuelNotice("Gold: waiting for player " + IntToString(g.to) + " (leave the session to take it back)");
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
	key = W3C_SendEvent(target, 7, 1, g.NextId(), amount);
	if (key == 0)
	{
		W3CDuelNotice("Gold: not now, try again");
		return;
	}
	thePlayer.RemoveMoney(amount);
	g.Start(target, key);
	w3cGoldSum = amount;
	LogChannel('W3C', "W3C gold give " + IntToString(g.id) + " to " + IntToString(target) + " amount "
		+ IntToString(amount) + " sent");
}

// The GOLD event (w3c_mob.ws W3CMobEvents); key = the stream key the event came on (W3C_EventField 4).
@addMethod(CR4Game)
function W3CGoldEvent(from : int, op : int, id : int, amount : int, key : int) : void
{
	var g : W3CGift;

	if (key == 0 || id < 1 || amount < 1 || amount > W3CGoldMax())
		return;
	g = W3CGoldGift();
	if (op == 2)
	{
		if (g.IsAnswer(from, id, key) && amount == w3cGoldSum)
		{
			LogChannel('W3C', "W3C gold give " + IntToString(id) + " to " + IntToString(from) + " got");
			W3CDuelNotice("Player " + IntToString(from) + " received " + IntToString(amount) + " crowns");
			g.End();
		}
		else
			LogChannel('W3C', "W3C gold stray got " + IntToString(id) + " from " + IntToString(from));
	}
	else if (op == 1)
		g.Offer(from, id, key, amount, 0, '');
}

// Every frame (W3CPuppetTick): the giver's lapse, then each incoming gift: take it (GOT queued) or drop it.
@addMethod(CR4Game)
function W3CGoldTick(now : float) : void
{
	var g : W3CGift;
	var i : int;
	var why : string;
	var from : int;
	var id : int;
	var amount : int;
	var k : int;

	g = W3CGoldGift();
	if (g.to != 0)
	{
		why = g.Lapse(now);
		if (why != "")
		{
			thePlayer.AddMoney(w3cGoldSum);  // no reward popup: it is our own gold back
			W3CDuelNotice("Gold for player " + IntToString(g.to) + " came back");
			LogChannel('W3C', "W3C gold give " + IntToString(g.id) + " to " + IntToString(g.to) + " refunded " + why);
			g.End();
		}
	}
	for (i = g.inFrom.Size() - 1; i >= 0; i -= 1)
	{
		from = g.inFrom[i];
		id = g.inId[i];
		amount = g.inA[i];
		if (g.DropChanged(i))
			continue;
		if (amount > 2147483647 - thePlayer.GetMoney())
		{
			LogChannel('W3C', "W3C gold give " + IntToString(id) + " from " + IntToString(from) + " dropped overflow");
			g.Remove(i);
		}
		else if (!g.WaitBackup(i, now))
		{
			k = W3C_SendEventOn(from, g.inKey[i], 7, 2, id, amount);  // only on the gift's own stream
			if (k == 0)
				g.DropChanged(i);
			else
			{
				thePlayer.AddMoney(amount);
				thePlayer.DisplayItemRewardNotification('Crowns', amount);
				W3CDuelNotice("Player " + IntToString(from) + " gave you " + IntToString(amount) + " crowns");
				LogChannel('W3C', "W3C gold got " + IntToString(id) + " from " + IntToString(from) + " amount "
					+ IntToString(amount));
				g.Remove(i);
			}
		}
	}
}
