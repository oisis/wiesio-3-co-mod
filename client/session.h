#ifndef W3C_SESSION_H
#define W3C_SESSION_H

#include <stdint.h>

#include "protocol.h"

enum w3c_status { W3C_OFF, W3C_JOINING, W3C_JOINED, W3C_REJECTED_VERSION, W3C_REJECTED_FULL };

/* After this much silence from a peer its seq tracking restarts (a restarted peer begins at a low seq). */
#define W3C_PEER_SILENCE_MS 2000

struct w3c_peer {
    int present;            /* a STATE was accepted and no LEAVE since */
    uint32_t last_seq;
    uint32_t last_heard_ms;
    struct w3c_packet last_state; /* the accepted STATE packet */
};

struct w3c_session {
    enum w3c_status status;
    uint32_t session;
    uint8_t own_id;                           /* from JOIN_ACK, 0 until joined */
    struct w3c_peer peers[W3C_MAX_PLAYERS + 1]; /* indexed by player id, [0] unused */
};

/* A peer not heard from for this long counts as gone: the relay's single LEAVE may have been lost.
 * Matches the relay's member timeout. */
#define W3C_PEER_TIMEOUT_MS 10000

/* 1 if id is a remote peer (not us) that is present and was heard from within W3C_PEER_TIMEOUT_MS. */
int session_peer_alive(const struct w3c_session *s, int id, uint32_t now_ms);

/* Status JOINING for the given session id; clears everything else. */
void session_start(struct w3c_session *s, uint32_t session);

/* Feeds one decoded packet; now_ms is a monotonic clock (wrap-safe). Packets of another session, with a
 * player id outside 1..W3C_MAX_PLAYERS, or not applicable to the status are ignored. A STATE whose seq is
 * not newer than the last one (equal counts as a duplicate and is dropped) is ignored. */
void session_on_packet(struct w3c_session *s, const struct w3c_packet *p, uint32_t now_ms);

#endif
