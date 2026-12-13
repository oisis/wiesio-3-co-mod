// Remote-player puppets (T18): one geralt_npc per peer id 1..5, spawned and removed from the peer's STATEs.
// Facts: docs/re/witcherscript-api.md, section 1.7 (remote-player puppet).

// Seconds of our engine time without a new STATE before the puppet is removed.
function W3CPuppetTimeout() : float
{
	return 3.0;
}

// Oneliner ids are 90000 + peer id.
function W3CPuppetOnelinerId(id : int) : int
{
	return 90000 + id;
}

// No hyphens in name literals (REFUTED in game, T17); no string-to-name function exists in the vanilla scripts.
function W3CPuppetTag(id : int) : name
{
	switch (id)
	{
		case 1:
			return 'w3c_peer_1';
		case 2:
			return 'w3c_peer_2';
		case 3:
			return 'w3c_peer_3';
		case 4:
			return 'w3c_peer_4';
		default:
			return 'w3c_peer_5';
	}
}

function W3CPuppetOneliners() : CR4HudModuleOneliners
{
	var hud : CR4ScriptedHud;

	hud = (CR4ScriptedHud)theGame.GetHud();
	if (!hud)
		return NULL;
	return (CR4HudModuleOneliners)hud.GetHudModule("OnelinersModule");
}

// Index = peer id (0 unused). Empty after a load: the puppets are PM_DontPersist and the player spawns anew.
@addField(CR4Player)
var w3cPuppets : array<CNewNPC>;

@addField(CR4Player)
var w3cPuppetSeq : array<int>;

// Engine time of the last new seq of the peer; kept after the puppet is gone (read by ghost_leave).
@addField(CR4Player)
var w3cPuppetSeqTime : array<float>;

@addMethod(CR4Player)
function W3CPuppetUp(id : int) : bool
{
	if (w3cPuppets.Size() != 6)
		return false;
	if (w3cPuppets[id])
		return true;
	return false;
}

@addMethod(CR4Player)
function W3CPuppetSeqTime(id : int) : float
{
	return w3cPuppetSeqTime[id];
}

@addMethod(CR4Player)
function W3CPuppetNeutralise(puppet : CNewNPC) : void
{
	puppet.SetImmortalityMode(AIM_Invulnerable, AIC_Default, true);
	puppet.SetAttackableByPlayerPersistent(false);
	puppet.SetTemporaryAttitudeGroup('friendly_to_player', AGP_Default);
	puppet.DisableTalking(true);
	puppet.GetComponent("talk").SetEnabled(false);
	puppet.EnableCharacterCollisions(false);
}

// Moves to the peer's latest snapshot (read after W3C_PeerSeq(id)).
@addMethod(CR4Player)
function W3CPuppetPlace(id : int) : void
{
	var pos : Vector;

	pos = Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
	w3cPuppets[id].TeleportWithRotation(pos, EulerAngles(0, W3C_Peer(id, 3), 0));
}

@addMethod(CR4Player)
function W3CPuppetSpawn(id : int) : void
{
	var template : CEntityTemplate;
	var tags : array<name>;
	var pos : Vector;
	var module : CR4HudModuleOneliners;

	template = (CEntityTemplate)LoadResource("characters\npc_entities\main_npc\geralt_npc.w2ent", true);
	if (!template)
		return;
	tags.PushBack(W3CPuppetTag(id));
	pos = Vector(W3C_Peer(id, 0), W3C_Peer(id, 1), W3C_Peer(id, 2), 1.0);
	w3cPuppets[id] = (CNewNPC)theGame.CreateEntity(template, pos, EulerAngles(0, W3C_Peer(id, 3), 0), true, false, false, PM_DontPersist, tags);
	if (!w3cPuppets[id])
		return;
	W3CPuppetNeutralise(w3cPuppets[id]);
	module = W3CPuppetOneliners();
	if (module)
		module.OnCreateOneliner(w3cPuppets[id], "Player " + IntToString(id), W3CPuppetOnelinerId(id));
	LogChannel('W3C', "W3C puppet up " + IntToString(id));
}

@addMethod(CR4Player)
function W3CPuppetDespawn(id : int) : void
{
	var module : CR4HudModuleOneliners;

	module = W3CPuppetOneliners();
	if (module)
		module.OnRemoveOneliner(W3CPuppetOnelinerId(id));
	if (w3cPuppets[id])
		w3cPuppets[id].Destroy();
	w3cPuppets[id] = NULL;
	LogChannel('W3C', "W3C puppet gone " + IntToString(id));
}

// One peer per call; W3C_PeerSeq first, the W3C_Peer fields read its snapshot.
@addMethod(CR4Player)
function W3CPuppetUpdate(id : int, area : int, now : float) : void
{
	var seq : int;
	var peerArea : int;
	var inOurArea : bool;

	seq = W3C_PeerSeq(id);
	peerArea = (int)W3C_Peer(id, 5);
	inOurArea = seq != 0 && peerArea != 0 && peerArea == area;
	if (seq != w3cPuppetSeq[id])
	{
		w3cPuppetSeq[id] = seq;
		if (seq != 0)
			w3cPuppetSeqTime[id] = now;
		if (inOurArea && !w3cPuppets[id])
			W3CPuppetSpawn(id);
		else if (inOurArea)
			W3CPuppetPlace(id);
	}
	if (w3cPuppets[id] && (!inOurArea || now - w3cPuppetSeqTime[id] > W3CPuppetTimeout()))
		W3CPuppetDespawn(id);
}

// Called every frame from W3CNetTick.
@addMethod(CR4Player)
function W3CPuppetTick(area : int) : void
{
	var id : int;
	var now : float;

	if (w3cPuppets.Size() != 6)
	{
		w3cPuppets.Resize(6);
		w3cPuppetSeq.Resize(6);
		w3cPuppetSeqTime.Resize(6);
	}
	now = theGame.GetEngineTimeAsSeconds();
	for (id = 1; id <= 5; id += 1)
	{
		if (id != W3C_PlayerId())
			W3CPuppetUpdate(id, area, now);
	}
}
