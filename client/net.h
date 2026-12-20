#ifndef W3C_NET_H
#define W3C_NET_H

#include "config.h"
#include "protocol.h"
#include "session.h"

/* Starts the UDP thread if a relay is configured (port and session optional; without a session it waits, status 0, for
 * net_join), otherwise logs why not. Call after bridge_init. */
void net_start(const struct w3c_config *c);

/* Thread-safe access for the script natives (bridge.c). */

/* Stores the local player state; the net thread sends it while it is fresh. Non-finite values are ignored. */
void net_set_state(float x, float y, float z, float yaw, float speed, int area, int flags, int time, int weather);
/* the last state stays fresh, standing (a menu pauses the world and the scripts that set it, T380) */
void net_keep_state(void);

/* Session changes from the scripts (T60), done by the network thread: net_join leaves the current session (LEAVE when
 * joined) and joins code (no-op for the session it is already in or joining; code 0 is ignored); net_leave sends LEAVE
 * and turns off; net_new_session joins a fresh random code and returns 1, or 0 without a random source or a relay.
 * Nothing happens without a relay in the config. net_code_quarter(i): 16-bit quarter i (0 = highest) of the current code
 * (the configured one, then the last asked for; 0 for none). */
void net_join(uint64_t code);
void net_leave(void);
int net_new_session(void);
int net_code_quarter(int i);
/* Open worlds (docs/tickets/m9-open-worlds.md). net_set_open(1) opens the session the player is joined to to the list (0 when not
 * joined); the net thread sends an OPEN after each PING only while that session is still the current one. net_set_open(0) and any
 * session change, and the end of a membership (a pong timeout) close it; it returns 1 when the session is open to the list. net_list_worlds asks the relay for the open worlds (works while off); net_worlds is -1 pending, -2 no
 * answer (3 s) or else the number of entries (at most W3C_WORLDS_MAX, our own session left out). net_world(i, field): 0 area,
 * 1 players, 2 tag (code >> 48), else 0. net_join_world(i) joins entry i like net_join: 1 if a join was requested. */
int net_set_open(int on);
void net_list_worlds(void);
int net_worlds(void);
int net_world(int i, int field);
int net_join_world(int i);
/* Voice (client/voice.c, docs/tickets/m9-voice.md). net_voice_take pops the oldest received VOICE of player id into frame
 * (1, or 0 for none) and always fills peer: alive, the counter that changes whenever the slot's membership changes
 * (session_voice_member_changes) and, when alive, the position and area of its last STATE. net_voice_self: our own last
 * state from the scripts (age_ms: since it was written, UINT32_MAX when never). net_voice_send queues an Opus frame (1..W3C_VOICE_OPUS_MAX bytes)
 * for the network thread, which seals and sends it as a VOICE: 1 queued, 0 when not joined (nothing is kept). Any thread. */
struct net_voice_peer {
    int alive;
    uint32_t changes, area;
    float x, y, z;
};
struct net_voice_self {
    uint32_t age_ms;
    uint32_t area;
    float x, y, z, yaw;
    int joined; /* 1 while JOINED in a session */
};
int net_voice_take(int id, struct w3c_voice_frame *frame, struct net_voice_peer *peer);
void net_voice_self(struct net_voice_self *self);
int net_voice_send(const uint8_t *data, int len);
/* 1 while the network thread runs and serves the calls above, else 0. */
int net_ready(void);

/* 0 off, 1 joining, 2 joined, -1 rejected (version), -2 rejected (full), -3 relay unreachable (still trying). */
int net_status(void);
/* Round trip of our last answered PING to the relay, ms; 0 while not joined or before the first PONG. */
int net_rtt(void);

/* Own player id, 0 until joined. */
int net_player_id(void);

/* Counter (low 32 bits) of the last accepted state of a peer as an int; 0 means no such peer (a counter of 0 is reported as 1).
 * Also captures the peer's state for net_peer_field. Script thread only. */
int net_peer_seq(int id);

/* Field of the state captured by the last net_peer_seq(id): 0 x, 1 y, 2 z, 3 yaw (degrees), 4 speed, 5 area, 6 flags (known bits),
 * 7 time of day (game seconds since midnight + 1, 0 = unknown), 8 weather code (0 = unknown).
 * 0.0 for no peer, no net_peer_seq(id) call yet, or bad field. */
float net_peer_field(int id, int field);

/* Stores the item name the local player wears in a LOOK slot ("" = nothing); the net thread sends the slots in turn
 * while joined. A bad slot, a name over W3C_LOOK_NAME characters or one that is not printable ASCII is ignored. */
void net_set_look(int slot, const char *name);

/* Look version of a peer (session_peer_look): 0 until every slot arrived, then changes with every change. Also captures
 * the peer's look for net_peer_item. Script thread only. */
int net_peer_look(int id);

/* Item name of a slot of the look captured by the last net_peer_look(id); "" for an empty slot, no look captured, no
 * such peer or a bad slot. Script thread only. */
void net_peer_item(int id, int slot, char out[W3C_LOOK_NAME + 1]);


/* Local mobs of the world authority (T90), up to W3C_MOB_SLOTS encounters. net_set_mob stages record i < W3C_MOB_MAX of
 * a frame (not sent); then net_set_mobs(slot, encounter, count) publishes records 0..count-1 at once (count 1..W3C_MOB_MAX,
 * encounter != 0; nothing if one is incomplete) or closes the slot (count 0). The net thread sends one
 * MOBS every 50 ms, round robin over the slots set within the last 500 ms. A record with a bad id, template or a
 * non-finite value is cleared (its pack is not published); hp is clamped to 0..255 and a negative speed to 0. */
void net_set_mobs(int slot, int encounter, int count);
void net_set_mob(int slot, int i, int id, int template, int hp, float x, float y, float z, float yaw, float speed,
                 int state);

/* Sequence number of the latest MOBS of a peer's slot (changes with each new one; 0 = none, no such peer or bad slot).
 * Also captures that slot for net_mob_int and net_mob_f. Script thread only. */
int net_peer_mobs(int id, int slot);

/* Field of the slot captured by the last net_peer_mobs(_, slot): net_mob_int 0 encounter (raw int32), 1 count, 2 id,
 * 3 template, 4 hp, 5 state (W3C_MOB_* bits); net_mob_f 0 x, 1 y, 2 z, 3 yaw, 4 speed. Fields 2..5 and net_mob_f take
 * record i < count.
 * 0 for nothing captured or bad arguments. Script thread only. */
int net_mob_int(int slot, int i, int field);
float net_mob_f(int slot, int i, int field);

/* Reliable events (T103, shared/reliable.h). net_send_event queues a HIT (kind 1; a = mob id, b = encounter, c = damage in
 * whole points) or an EFFECT (kind 2; c = effect code, enum w3c_effect, T110) for player `to`: the stream key (not 0) when queued, 0 not (not joined, bad arguments, no such peer, not heard yet, window full).
 * net_event_key(id) is the current key of the stream with player id, 0 when there is none; it changes when the stream restarts.
 * Delivery is once and in order while both memberships last. net_next_event pops the next received event and captures it:
 * its kind, or 0 for none; net_event_field(field) reads the captured one: 0 sender id, 1..3 the arguments as int32,
 * 4 the key of the stream the event came on (taken when it was popped), else 0. Script thread only. */
int net_send_event(int to, int kind, int a, int b, int c);
/* Like net_send_event, but queued only while the stream with `to` still has `key` (checked atomically with the queue). */
int net_send_event_on(int to, int key, int kind, int a, int b, int c);
/* Queues a REWARD event (kind 8) with a name of 1..W3C_EVENT_NAME [A-Za-z0-9_] characters; the key or 0 as net_send_event. */
int net_send_reward(int to, const char *name);
/* Queues an ITEM event (kind 9; a, b, c and the name as shared/protocol.h, name "" for GOT and BACK): on any stream when
 * key is 0, else only while the stream with `to` still has `key`; the key or 0 as net_send_event. */
int net_send_item(int to, int key, int a, int b, int c, const char *name);
int net_event_key(int id);
/* 1 while player id is a member of our session as we know it (session_peer_member), however old its last STATE. */
int net_peer_member(int id);
int net_next_event(void);
int net_event_field(int field);
/* The captured event's name into name[W3C_EVENT_NAME + 1]: its REWARD or ITEM name, else "". */
void net_event_name(char *name);

#endif
