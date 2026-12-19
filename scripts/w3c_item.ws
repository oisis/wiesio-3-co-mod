// M12 giving items (docs/tickets M12, decision 3): the ITEM event (kind 9, shared/protocol.h) on the gift handshake of
// w3c_gift.ws. With "Drop gives" on (Co-op options, off by default), dropping an item in the inventory gives it to the
// nearest player instead. The giver sends one PART per crafted ability (name and count), then GIVE (the item's name,
// quantity, durability, the PART count), all on one stream; only when all of them are queued does it take the item. The
// receiver adds the item by name and rebuilds it to the giver's crafted abilities, so its level and abilities are the
// giver's; the values inside each ability's range roll again, as for any copy the game makes (docs/re/witcherscript-api.md
// section 8.4: there is no setter for them). It answers GOT, or BACK when it cannot (unknown name, e.g. a DLC it lacks;
// the rebuild did not match): BACK and a lapse give the item back to the giver by the same rebuild, so it re-rolls too.
// Refused at the giver: quest and NoDrop items, alchemy items, singletons, Gwent cards, hidden items, what is equipped,
// upgraded, enchanted or dyed (not carried), names the wire cannot carry, a rolled item in a stack.
// Vanilla: CInventoryComponent AddAnItem, RemoveItem, GetItemAbilities, AddItemCraftedAbility, RemoveItemCraftedAbility,
// durability (game/components/inventoryComponent.ws:937, 984, 691, 1376, 1379, 1218-1229), the definitions' abilities
// CDefinitionsManagerAccessor.GetItemAbilitiesWithWeights (game/definitionsManager.ws:27), the drop
// CR4InventoryMenu.FinalDropItem (game/gui/menus/inventoryMenu.ws:3299).

function W3CItemMax() : int
{
	return 1000;  // W3C_ITEM_MAX, shared/protocol.h
}

function W3CItemParts() : int
{
	return 16;  // W3C_ITEM_PARTS
}

// At most this many crafted abilities in all: it bounds the receiver's rebuild (an Autogen item's level comes from its
// autogen_*_dmg count, api section 8.4).
function W3CItemPartsSum() : int
{
	return 255;
}

// 1..40 of [A-Za-z0-9_ ], not starting with a space: what an ITEM name may be on the wire.
function W3CItemNameFits(text : string) : bool
{
	var k : int;
	var c : string;

	if (StrLen(text) < 1 || StrLen(text) > 40)
		return false;
	for (k = 0; k < StrLen(text); k += 1)
	{
		c = StrMid(text, k, 1);
		if (StrFindFirst("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_", c) < 0 && (k == 0 || c != " "))
			return false;
	}
	return true;
}

// The item's crafted abilities as names and counts: its abilities less one of each ability its definition gives.
function W3CItemCrafted(inv : CInventoryComponent, id : SItemUniqueId, out names : array<name>, out counts : array<int>) : void
{
	var all, base : array<name>;
	var w : array<float>;
	var lo, hi, i, k : int;

	names.Clear();
	counts.Clear();
	inv.GetItemAbilities(id, all);
	theGame.GetDefinitionsManager().GetItemAbilitiesWithWeights(inv.GetItemName(id), true, base, w, lo, hi);
	for (i = 0; i < base.Size(); i += 1)
		all.Remove(base[i]);  // one of it
	for (i = 0; i < all.Size(); i += 1)
	{
		k = names.FindFirst(all[i]);
		if (k < 0)
		{
			names.PushBack(all[i]);
			counts.PushBack(1);
		}
		else
			counts[k] += 1;
	}
}

// Whether a crafted-ability multiset can travel with qty of an item, both ends: "" or "parts" (more than W3CItemParts
// names, a count outside 1..255, a sum over W3CItemPartsSum, a name the wire cannot carry) or "stack" (rolled items one
// at a time). The sum bounds the receiver's work (one AddItemCraftedAbility each).
function W3CItemPartsFit(qty : int, names : array<name>, counts : array<int>) : string
{
	var i, sum : int;

	if (names.Size() > W3CItemParts())
		return "parts";
	for (i = 0; i < names.Size(); i += 1)
	{
		sum += counts[i];
		if (counts[i] < 1 || counts[i] > 255 || !W3CItemNameFits(NameToString(names[i])))
			return "parts";
	}
	if (sum > W3CItemPartsSum())
		return "parts";
	if (names.Size() > 0 && qty > 1)
		return "stack";
	return "";
}

// Makes the item's crafted abilities exactly names/counts (strip what is over, add what is missing; each step counted
// once, so the work is linear in the counts): true when they match.
function W3CItemRebuild(inv : CInventoryComponent, id : SItemUniqueId, names : array<name>, counts : array<int>) : bool
{
	var own, after : array<name>;
	var ownCounts, afterCounts : array<int>;
	var i, j, k, want : int;

	W3CItemCrafted(inv, id, own, ownCounts);
	for (i = 0; i < own.Size(); i += 1)
	{
		k = names.FindFirst(own[i]);
		want = 0;
		if (k >= 0)
			want = counts[k];
		for (j = want; j < ownCounts[i]; j += 1)
			inv.RemoveItemCraftedAbility(id, own[i]);
	}
	for (i = 0; i < names.Size(); i += 1)
	{
		k = own.FindFirst(names[i]);
		j = 0;
		if (k >= 0)
			j = Min(ownCounts[k], counts[i]);
		for (; j < counts[i]; j += 1)
			inv.AddItemCraftedAbility(id, names[i], true);
	}
	W3CItemCrafted(inv, id, after, afterCounts);
	if (after.Size() != names.Size())
		return false;
	for (i = 0; i < names.Size(); i += 1)
	{
		k = after.FindFirst(names[i]);
		if (k < 0 || afterCounts[k] != counts[i])
			return false;
	}
	return true;
}

// Durability as the wire carries it: percent + 1, 0 for an item without durability.
function W3CItemDurability(inv : CInventoryComponent, id : SItemUniqueId) : int
{
	if (!inv.HasItemDurability(id) || inv.GetItemMaxDurability(id) <= 0)
		return 0;
	return Clamp(RoundF(inv.GetItemDurability(id) * 100.0 / inv.GetItemMaxDurability(id)), 0, 100) + 1;
}

// Adds an item to the player and rebuilds it (the receiver's add and the giver's refund, one path): "" when it is in,
// else why not: "parts"/"stack" (W3CItemPartsFit), "singleton" (AddAnItem gives the copy the player has), "unknown" (the
// game does not know the name), "merged" (crafted abilities for an item that joined one the player had), "rebuild" (the
// crafted abilities did not match). Then nothing stays added, unless keep (the refund of our own item: it stays as it
// came out). An id the player had before (a stack it joined) is never rebuilt. ids: what was added.
function W3CItemAdd(n : name, qty : int, dur : int, names : array<name>, counts : array<int>, keep : bool,
	out ids : array<SItemUniqueId>) : string
{
	var inv : CInventoryComponent;
	var had : array<SItemUniqueId>;
	var i, j : int;
	var old : bool;
	var why : string;

	inv = thePlayer.inv;
	ids.Clear();
	why = W3CItemPartsFit(qty, names, counts);
	if (why == "" && theGame.GetDefinitionsManager().IsItemSingletonItem(n))
		why = "singleton";
	if (why != "")
		return why;
	had = inv.GetItemsIds(n);
	ids = inv.AddAnItem(n, qty);
	if (ids.Size() == 0 || !inv.IsIdValid(ids[0]) || inv.GetItemName(ids[0]) != n)
		why = "unknown";  // AddAnItem of an unknown name gives one id that is not valid (api section 8.4)
	for (i = 0; why == "" && i < ids.Size(); i += 1)
	{
		old = false;
		for (j = 0; j < had.Size(); j += 1)
			old = old || had[j] == ids[i];
		if (!inv.IsIdValid(ids[i]))
			why = "rebuild";
		else if (old)
		{
			if (names.Size() > 0)
				why = "merged";
		}
		else
		{
			if (!W3CItemRebuild(inv, ids[i], names, counts))
				why = "rebuild";
			if (dur > 0 && inv.HasItemDurability(ids[i]))
				inv.SetItemDurabilityScript(ids[i], inv.GetItemMaxDurability(ids[i]) * (float)(dur - 1) / 100.0);
		}
	}
	if (why != "" && !keep)
		W3CItemTakeBack(ids, qty);
	return why;
}

// Removes qty of what W3CItemAdd added: from each id at most what it holds, so separate items, one stack, a stack the
// add joined and several stacks all lose exactly qty.
function W3CItemTakeBack(ids : array<SItemUniqueId>, qty : int) : void
{
	var i, q : int;

	for (i = 0; qty > 0 && i < ids.Size(); i += 1)
	{
		if (!thePlayer.inv.IsIdValid(ids[i]))
			continue;
		q = Min(thePlayer.inv.GetItemQuantity(ids[i]), qty);
		thePlayer.inv.RemoveItem(ids[i], q);
		qty -= q;
	}
}

// W3C_SendItem with a name ('' for none): the key, 0 when not queued.
function W3CItemSend(to : int, key : int, a : int, id : int, c : int, n : name) : int
{
	var v : array<int>;

	v.Resize(10);  // no name (GOT, BACK) packs as zeros: NameToString('') is not ""
	if (IsNameValid(n))
		W3CPackName(NameToString(n), 10, v);  // checked with W3CItemNameFits
	return W3C_SendItem(to, key, a, id, c, v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9]);
}

// The handshake (w3c_gift.ws), made at first use.
@addField(CR4Game)
var w3cItem : W3CGift;

// Our pending gift, to rebuild it on a refund.
@addField(CR4Game)
var w3cItemName : name;

@addField(CR4Game)
var w3cItemQty : int;

@addField(CR4Game)
var w3cItemDur : int;

@addField(CR4Game)
var w3cItemPartNames : array<name>;

@addField(CR4Game)
var w3cItemPartCounts : array<int>;

// Per sender (1..5): the PARTs received since its PART index 1 (transfer id, how many, names and counts at sender * W3CItemParts() +
// index - 1), and the parts of its pending entry, copied there by its GIVE.
@addField(CR4Game)
var w3cItemBufId : array<int>;

@addField(CR4Game)
var w3cItemBufN : array<int>;

@addField(CR4Game)
var w3cItemBufNames : array<name>;

@addField(CR4Game)
var w3cItemBufCounts : array<int>;

@addField(CR4Game)
var w3cItemInNames : array<name>;

@addField(CR4Game)
var w3cItemInCounts : array<int>;

@addField(CR4Game)
var w3cItemInN : array<int>;

// Per giver 1..5: after a GOT or BACK that could not be queued on its live stream (a full window), no add for that giver
// before this engine time. Per giver, so a window that stays full (a giver that never acknowledges) holds only its own.
@addField(CR4Game)
var w3cItemRetryAt : array<float>;

@addMethod(CR4Game)
function W3CItemGift() : W3CGift
{
	if (!w3cItem)
	{
		w3cItem = new W3CGift in this;
		w3cItem.tag = "item";
		w3cItem.lockName = "w3c_item";
		w3cItemBufId.Resize(6);
		w3cItemBufN.Resize(6);
		w3cItemBufNames.Resize(6 * W3CItemParts());
		w3cItemBufCounts.Resize(6 * W3CItemParts());
		w3cItemInNames.Resize(6 * W3CItemParts());
		w3cItemInCounts.Resize(6 * W3CItemParts());
		w3cItemInN.Resize(6);
		w3cItemRetryAt.Resize(6);
	}
	return w3cItem;
}

// Why the item cannot be given, "" when it can (the checks that need no partner).
@addMethod(CR4Game)
function W3CItemRefusal(item : SItemUniqueId, quantity : int, names : array<name>, counts : array<int>) : string
{
	var inv : CInventoryComponent;

	inv = thePlayer.inv;
	if (!inv.IsIdValid(item) || quantity < 1 || quantity > W3CItemMax() || quantity > inv.GetItemQuantity(item))
		return "quantity";
	if (inv.ItemHasTag(item, 'NoDrop') || inv.IsItemQuest(item))
		return "quest";
	if (inv.IsItemAlchemyItem(item))
		return "alchemy";
	if (inv.IsItemSingletonItem(item))
		return "singleton";
	if (inv.ItemHasTag(item, 'GwintCard'))
		return "gwent";
	if (inv.ItemHasTag(item, theGame.params.TAG_DONT_SHOW))
		return "hidden";
	if (GetWitcherPlayer().IsItemEquipped(item) || inv.IsItemMounted(item) || inv.IsItemHeld(item))
		return "equipped";
	if (inv.GetItemEnhancementCount(item) > 0)
		return "upgraded";
	if (inv.IsItemEnchanted(item))
		return "enchanted";
	if (inv.IsItemColored(item))
		return "dyed";
	if (!W3CItemNameFits(NameToString(inv.GetItemName(item))))
		return "name";
	return W3CItemPartsFit(quantity, names, counts);
}

// The text of a refusal for the notice.
function W3CItemRefusalText(why : string) : string
{
	if (why == "session")
		return "not in a session";
	if (why == "pending")
		return "waiting for the last one (leave the session to take it back)";
	if (why == "nobody")
		return "no player within " + IntToString((int)W3CDuelRange()) + " m";
	if (why == "busy")
		return "not now, try again";
	if (why == "quest")
		return "quest items stay with you";
	if (why == "equipped")
		return "unequip it first";
	if (why == "upgraded" || why == "enchanted" || why == "dyed")
		return "upgraded, enchanted or dyed items stay with you";
	return "this item cannot be given (" + why + ")";
}

// The drop of `quantity` of `item` with Drop gives on: given to the nearest player (true) or refused with a notice (false,
// the item stays).
@addMethod(CR4Game)
function W3CItemGive(item : SItemUniqueId, quantity : int) : bool
{
	var g : W3CGift;
	var inv : CInventoryComponent;
	var names : array<name>;
	var counts : array<int>;
	var why : string;
	var target, key, i, dur : int;
	var n : name;

	g = W3CItemGift();
	inv = thePlayer.inv;
	why = "";
	if (W3C_Status() != 2 || W3C_PlayerId() == 0)
		why = "session";
	else if (g.to != 0)
		why = "pending";
	if (why == "")
	{
		W3CItemCrafted(inv, item, names, counts);
		why = W3CItemRefusal(item, quantity, names, counts);
	}
	if (why == "")
	{
		W3CDuelSize();
		target = W3CDuelNearest();
		if (target == 0)
			why = "nobody";
	}
	if (why == "")
	{
		// the PARTs first, then the GIVE on their stream: a full window stops it before anything is taken
		key = 0;
		for (i = 0; why == "" && i < names.Size(); i += 1)
		{
			key = W3CItemSend(target, key, 4 + counts[i] * 256, g.NextId(), i + 1, names[i]);
			if (key == 0)
				why = "busy";
		}
		n = inv.GetItemName(item);
		dur = W3CItemDurability(inv, item);
		if (why == "")
		{
			key = W3CItemSend(target, key, 1 + dur * 256 + names.Size() * 65536, g.NextId(), quantity, n);
			if (key == 0)
				why = "busy";
		}
	}
	if (why != "")
	{
		W3CDuelNotice("Item: " + W3CItemRefusalText(why));
		LogChannel('W3C', "W3C item give refused " + why);
		return false;
	}
	inv.RemoveItem(item, quantity);
	g.Start(target, key);
	w3cItemName = n;
	w3cItemQty = quantity;
	w3cItemDur = dur;
	w3cItemPartNames = names;
	w3cItemPartCounts = counts;
	W3CDuelNotice("Item: given to player " + IntToString(target));
	LogChannel('W3C', "W3C item give " + IntToString(g.id) + " to " + IntToString(target) + " '" + NameToString(n) + "' x"
		+ IntToString(quantity) + " parts " + IntToString(names.Size()) + " sent");
	return true;
}

// Our pending gift comes back (BACK, a changed stream, the receiver gone): rebuilt into our inventory.
@addMethod(CR4Game)
function W3CItemRefund(why : string) : void
{
	var g : W3CGift;
	var ids : array<SItemUniqueId>;
	var failed : string;

	g = W3CItemGift();
	failed = W3CItemAdd(w3cItemName, w3cItemQty, w3cItemDur, w3cItemPartNames, w3cItemPartCounts, true, ids);
	W3CDuelNotice("Item for player " + IntToString(g.to) + " came back");
	LogChannel('W3C', "W3C item give " + IntToString(g.id) + " to " + IntToString(g.to) + " refunded " + why);
	if (failed != "")
		LogChannel('W3C', "W3C item give " + IntToString(g.id) + " refund incomplete " + failed);  // kept as it came out
	g.End();
}

// The ITEM event (w3c_mob.ws W3CMobEvents): a = op | x << 8 | y << 16 (shared/protocol.h); key = the stream it came on.
@addMethod(CR4Game)
function W3CItemEvent(from : int, a : int, id : int, c : int, key : int, n : name) : void
{
	var g : W3CGift;
	var op, x, y, i, k, bad : int;

	if (key == 0 || from < 1 || from > 5 || id < 1)
		return;
	g = W3CItemGift();
	op = a % 256;
	x = (a / 256) % 256;
	y = a / 65536;
	if (op == 4)  // PART: index c, in order after index 1
	{
		if (c == 1)
		{
			w3cItemBufId[from] = id;
			w3cItemBufN[from] = 0;
		}
		k = w3cItemBufN[from];
		if (w3cItemBufId[from] == id && k == c - 1 && k < W3CItemParts())
		{
			w3cItemBufNames[from * W3CItemParts() + k] = n;
			w3cItemBufCounts[from * W3CItemParts() + k] = x;
			w3cItemBufN[from] = k + 1;
		}
	}
	else if (op == 1)  // GIVE: the item, durability x, y PARTs before it
	{
		bad = 0;
		if (y > 0 && (w3cItemBufId[from] != id || w3cItemBufN[from] != y))
			bad = 1;  // its parts did not all come: answered BACK
		if (g.Offer(from, id, key, c, x + bad * 256, n))
		{
			w3cItemInN[from] = 0;
			if (bad == 0)
				w3cItemInN[from] = y;
			for (i = 0; i < w3cItemInN[from]; i += 1)
			{
				w3cItemInNames[from * W3CItemParts() + i] = w3cItemBufNames[from * W3CItemParts() + i];
				w3cItemInCounts[from * W3CItemParts() + i] = w3cItemBufCounts[from * W3CItemParts() + i];
			}
		}
	}
	else if (op == 2 || op == 3)  // GOT, BACK: the answer to our gift
	{
		if (g.IsAnswer(from, id, key) && c == w3cItemQty)
		{
			if (op == 2)
			{
				LogChannel('W3C', "W3C item give " + IntToString(id) + " to " + IntToString(from) + " got");
				W3CDuelNotice("Player " + IntToString(from) + " received " + NameToString(w3cItemName));
				g.End();
			}
			else
				W3CItemRefund("back");
		}
		else if (op == 2)
			LogChannel('W3C', "W3C item stray got " + IntToString(id) + " from " + IntToString(from));
		else
			LogChannel('W3C', "W3C item stray back " + IntToString(id) + " from " + IntToString(from));
	}
}

// Every frame (W3CPuppetTick): the giver's lapse, then each incoming gift: add it and answer GOT, or answer BACK.
@addMethod(CR4Game)
function W3CItemTick(now : float) : void
{
	var g : W3CGift;
	var names : array<name>;
	var counts : array<int>;
	var ids : array<SItemUniqueId>;
	var i, j, from, id, qty, k : int;
	var why : string;
	var n : name;

	g = W3CItemGift();
	if (g.to != 0)
	{
		why = g.Lapse(now);
		if (why != "")
			W3CItemRefund(why);
	}
	for (i = g.inFrom.Size() - 1; i >= 0; i -= 1)
	{
		from = g.inFrom[i];
		id = g.inId[i];
		qty = g.inA[i];
		n = g.inName[i];
		if (g.DropChanged(i) || g.WaitBackup(i, now))
			continue;
		if (W3C_EventKey(from) != g.inKey[i] || now < w3cItemRetryAt[from])
			continue;  // the giver left (no stream: held until its slot has a new one) or a full window: nothing added
		why = "";
		if (g.inB[i] >= 256)
			why = "parts";
		else
		{
			names.Clear();
			counts.Clear();
			for (j = 0; j < w3cItemInN[from]; j += 1)
			{
				names.PushBack(w3cItemInNames[from * W3CItemParts() + j]);
				counts.PushBack(w3cItemInCounts[from * W3CItemParts() + j]);
			}
			why = W3CItemAdd(n, qty, g.inB[i] % 256, names, counts, false, ids);
		}
		if (why != "")
		{
			k = W3CItemSend(from, g.inKey[i], 3, id, qty, '');  // BACK, only on the gift's own stream
			if (k == 0)
				w3cItemRetryAt[from] = now + 1.0;
			else
			{
				LogChannel('W3C', "W3C item back " + IntToString(id) + " from " + IntToString(from) + " '" + NameToString(n)
					+ "' " + why);
				g.Remove(i);
			}
		}
		else
		{
			k = W3CItemSend(from, g.inKey[i], 2, id, qty, '');  // GOT
			if (k == 0)
			{
				W3CItemTakeBack(ids, qty);  // no GOT, no item: again in 1 s, or dropped with its stream
				w3cItemRetryAt[from] = now + 1.0;
			}
			else
			{
				thePlayer.DisplayItemRewardNotification(n, qty);
				W3CDuelNotice("Player " + IntToString(from) + " gave you " + NameToString(n));
				LogChannel('W3C', "W3C item got " + IntToString(id) + " from " + IntToString(from) + " '" + NameToString(n)
					+ "' x" + IntToString(qty) + " parts " + IntToString(names.Size()));
				g.Remove(i);
			}
		}
	}
}

// "Drop gives" (Co-op options, off unless the player turns it on): a drop in the inventory gives the item instead; a refusal
// keeps it (false: the menu leaves it where it is). Off, or equipment changes blocked: the vanilla drop.
@wrapMethod(CR4InventoryMenu)
function FinalDropItem(item : SItemUniqueId, quantity : int) : bool
{
	if (theGame.GetInGameConfigWrapper().GetVarValue('W3Coop', 'DropGives') != "true" || AreManualEquipmentChangesBlocked()
		|| _inv != thePlayer.inv)
		return wrappedMethod(item, quantity);
	return theGame.W3CItemGive(item, quantity);
}
