// The gift handshake shared by gold (w3c_gold.ws) and items (w3c_item.ws), docs/m5-design.md section 3a: the giver queues
// its GIVE, and only when the plugin queued it takes what it gives and holds a no-save lock; the receiver answers once it
// has it (gold GOT; items GOT or BACK), which releases the giver. Never resent. The giver gets its gift back when the
// stream key of the pair changes (W3C_EventKey) or the receiver has not been a member of our session (W3C_PeerMember:
// seen and not left, whatever the age of its STATEs, which stop in a menu) for 30 s. The receiver drops an entry only
// when the giver's stream key changed; one entry per sender, and it waits for the save backup (hard rule 7,
// client/backup.c). Our own leave ends our view of the membership (W3C_PeerMember 0), so the 30 s rule applies to our own
// leave as well. What is given (an amount, an item) is the caller's: an entry carries two ints and a name for it.

class W3CGift
{
	var tag : string;  // "gold", "item": the log lines are "W3C <tag> ..."
	var lockName : string;

	// Our pending gift as the giver (to 0 = none).
	var to : int;
	var id : int;
	var key : int;
	var seenAt : float;
	var lock : int;
	var nextId : int;

	// Gifts to us not yet taken, one per sender.
	var inFrom : array<int>;
	var inId : array<int>;
	var inKey : array<int>;
	var inA : array<int>;
	var inB : array<int>;
	var inName : array<name>;

	// When we last logged an ignored GIVE of each sender (1..5), and the last "waits for the backup" line: one per 5 s.
	var ignoredAt : array<float>;
	var waitLogAt : float;

	function LapseTime() : float
	{
		return 30.0;
	}

	// The pair's stream key changed (a new membership pair: what was in flight is gone).
	function KeyChanged(peer : int, k : int) : bool
	{
		var cur : int;

		cur = W3C_EventKey(peer);
		return cur != 0 && cur != k;
	}

	// The giver: the gift went out on stream `k` with the id NextId(); take it now (the caller does) and hold the lock.
	function NextId() : int
	{
		return nextId + 1;
	}

	function Start(target : int, k : int) : void
	{
		nextId += 1;  // a failed queue burns no id
		theGame.CreateNoSaveLock(lockName, lock, true, false);
		to = target;
		id = nextId;
		key = k;
		seenAt = theGame.GetEngineTimeAsSeconds();
	}

	function End() : void
	{
		theGame.ReleaseNoSaveLock(lock);
		to = 0;
	}

	// The answer to our pending gift (GOT, BACK).
	function IsAnswer(from : int, aid : int, k : int) : bool
	{
		return to != 0 && from == to && aid == id && k == key;
	}

	// Every frame while giving: "changed" or "gone" when the gift comes back, else "".
	function Lapse(now : float) : string
	{
		if (W3C_PeerMember(to) != 0)
			seenAt = now;
		if (KeyChanged(to, key))
			return "changed";
		if (now - seenAt > LapseTime())
			return "gone";
		return "";
	}

	// The index of the gift of this sender, -1 = none.
	function InIndex(from : int) : int
	{
		var i : int;

		for (i = 0; i < inFrom.Size(); i += 1)
		{
			if (inFrom[i] == from)
				return i;
		}
		return -1;
	}

	// A GIVE: false (and a line once per 5 s) while the sender's earlier gift on the same stream is pending.
	function Offer(from : int, gid : int, k : int, a : int, b : int, n : name) : bool
	{
		var i : int;
		var now : float;

		i = InIndex(from);
		if (i >= 0)
		{
			if (inKey[i] == k)
			{
				now = theGame.GetEngineTimeAsSeconds();
				if (ignoredAt.Size() != 6)
					ignoredAt.Resize(6);
				if (now - ignoredAt[from] > 5.0)
				{
					ignoredAt[from] = now;
					LogChannel('W3C', "W3C " + tag + " give " + IntToString(gid) + " from " + IntToString(from)
						+ " ignored, one pending");
				}
				return false;
			}
			Remove(i);  // the entry is of a dead stream
		}
		inFrom.PushBack(from);
		inId.PushBack(gid);
		inKey.PushBack(k);
		inA.PushBack(a);
		inB.PushBack(b);
		inName.PushBack(n);
		return true;
	}

	function Remove(i : int) : void
	{
		inFrom.Erase(i);
		inId.Erase(i);
		inKey.Erase(i);
		inA.Erase(i);
		inB.Erase(i);
		inName.Erase(i);
	}

	// Entry i's stream changed: dropped, with its line.
	function DropChanged(i : int) : bool
	{
		if (!KeyChanged(inFrom[i], inKey[i]))
			return false;
		LogChannel('W3C', "W3C " + tag + " give " + IntToString(inId[i]) + " from " + IntToString(inFrom[i]) + " dropped changed");
		Remove(i);
		return true;
	}

	// Hard rule 7: nothing into a save that is not backed up (client/backup.c). True (and a line once per 5 s) while the
	// backup is not done: the entry is held, not dropped; without its answer the giver keeps its no-save lock until we
	// leave; the backup ends seconds after the join (failed: until we restart the game, and the giver's 30 s lapse returns
	// its gift).
	function WaitBackup(i : int, now : float) : bool
	{
		if (W3C_BackupDone() == 1)
			return false;
		if (now - waitLogAt > W3CMobHitLogGap())
		{
			waitLogAt = now;
			LogChannel('W3C', "W3C " + tag + " give " + IntToString(inId[i]) + " from " + IntToString(inFrom[i])
				+ " waits for the backup " + IntToString(W3C_BackupDone()));
		}
		return true;
	}
}
