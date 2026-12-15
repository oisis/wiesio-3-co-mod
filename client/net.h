#ifndef W3C_NET_H
#define W3C_NET_H

#include "config.h"
#include "protocol.h"

/* Starts the UDP thread if a relay is configured (port and session optional; without a session it waits, status 0, for
 * net_join), otherwise logs why not. Call after bridge_init. */
void net_start(const struct w3c_config *c);

/* Thread-safe access for the script natives (bridge.c). */

/* Stores the local player state; the net thread sends it while it is fresh. Non-finite values are ignored. */
void net_set_state(float x, float y, float z, float yaw, float speed, int area, int flags, int time, int weather);

/* Session changes from the scripts (T60), done by the network thread: net_join leaves the current session (LEAVE when
 * joined) and joins code (no-op for the session it is already in or joining; code 0 is ignored); net_leave sends LEAVE
 * and turns off; net_new_session joins a fresh random code and returns 1, or 0 without a random source or a relay.
 * Nothing happens without a relay in the config. net_code_quarter(i): 16-bit quarter i (0 = highest) of the current code
 * (the configured one, then the last asked for; 0 for none). */
void net_join(uint64_t code);
void net_leave(void);
int net_new_session(void);
int net_code_quarter(int i);
/* 1 while the network thread runs and serves the calls above, else 0. */
int net_ready(void);

/* 0 off, 1 joining, 2 joined, -1 rejected (version), -2 rejected (full), -3 relay unreachable (still trying). */
int net_status(void);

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

#endif
