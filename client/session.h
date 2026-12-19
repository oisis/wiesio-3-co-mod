#ifndef W3C_SESSION_H
#define W3C_SESSION_H

#include <stdint.h>

#include "protocol.h"
#include "reliable.h"
#include "seal.h"

/* UNREACHABLE: no reply to JOINs within W3C_JOIN_DEADLINE_MS. REJECTED_FULL: the party or the address quota was full
 * (another player may leave, our old membership may expire). REJECTED_VERSION: the relay runs another version (it may
 * be updated). In all three, JOINs continue and an ACK still joins. */
/* UNRESOLVED: net.c cannot resolve the relay name yet; session.c never sets it. */
enum w3c_status { W3C_OFF, W3C_JOINING, W3C_JOINED, W3C_REJECTED_VERSION, W3C_REJECTED_FULL, W3C_UNREACHABLE, W3C_UNRESOLVED };

/* JOINING for this long without an ACK or REJECT: UNREACHABLE. */
#define W3C_JOIN_DEADLINE_MS 10000

/* REJECTED_FULL this long after the last REJECT full: UNREACHABLE. JOINs go out every 5 s while full (net.c), so three
 * attempts can be lost before the status says the relay is gone. */
#define W3C_FULL_DEADLINE_MS 20000

/* REJECTED_VERSION this long after the last REJECT version: UNREACHABLE (the relay is gone, or moved: net.c looks its
 * name up again). JOINs go out every 30 s while rejected (net.c), so three attempts can be lost. */
#define W3C_VERSION_DEADLINE_MS 100000

/* JOINED without a PONG for this long (pings go out every second): the relay lost us (restart, path), re-join. */
#define W3C_PONG_TIMEOUT_MS 5000

/* PINGs remembered for matching PONGs; at one a second this outlasts the PONG timeout. */
#define W3C_PINGS_TRACKED 8

/* Receiver state of one peer: the instance its first authenticated packet carried, and the highest accepted counter
 * per type (docs/protocol-security.md, section 4). */
struct w3c_chan {
    int bound;
    uint8_t instance[W3C_INSTANCE_SIZE];
    uint64_t counter[5]; /* [0] STATE, [1] LOOK, [2] MOBS, [3] EVENT, [4] VOICE */
    uint32_t gen;        /* membership generation of the packet that bound it */
    uint32_t heard_ms;   /* when a packet of it was last accepted */
};

/* The newest authenticated STATE of a slot, bound or not: its instance prefix (the first 4 bytes as a u32, 0 = none) goes
 * into our STATE echo, and since_ms is when that prefix was first seen. */
struct w3c_candidate {
    uint32_t prefix;
    uint32_t since_ms;
};

/* Received VOICE frames kept per peer (320 ms); when full the oldest goes. */
#define W3C_VOICE_RING 8

struct w3c_voice_frame {
    uint16_t seq, len; /* len 1..W3C_VOICE_OPUS_MAX */
    uint8_t data[W3C_VOICE_OPUS_MAX];
};

/* Instances of members that left, remembered per session: their packets are dropped. */
#define W3C_RETIRED_INSTANCES 256 /* 4 KB: forced re-joins must not push out an instance a recording could bring back */

struct w3c_peer {
    struct w3c_chan chan;
    int present;            /* a STATE was accepted and no LEAVE (or PONG ending it) since */
    uint32_t gen;           /* membership generation of the accepted STATEs */
    int left;               /* a LEAVE was seen for this player id at left_ms: STATEs up to left_gen are stale */
    uint32_t left_gen, left_ms;
    uint32_t last_seq; /* low 32 bits of the counter of the accepted STATE */
    uint32_t last_heard_ms;
    struct w3c_packet last_state; /* the accepted STATE packet */
    char look[W3C_LOOK_SLOTS][W3C_LOOK_NAME + 1]; /* LOOK names of this membership ("" = empty slot) */
    uint32_t look_seen;           /* bit per slot: a LOOK of this membership arrived for it */
    uint32_t look_changes;        /* counts every new or changed slot, across memberships and LEAVEs */
    struct w3c_mobs mobs[W3C_MOB_SLOTS]; /* the latest MOBS per slot of this membership */
    uint32_t mobs_heard_ms[W3C_MOB_SLOTS]; /* when it arrived */
    uint32_t mobs_seq[W3C_MOB_SLOTS];    /* its counter (low 32 bits, 0 -> 1); 0 = none arrived */
    struct w3c_voice_frame voice[W3C_VOICE_RING]; /* a ring: the oldest frame is at voice_head */
    unsigned voice_head, voice_count;
    uint32_t member_changes; /* counts every end or replacement of this slot's membership, across LEAVEs and re-joins */
};

struct w3c_session {
    enum w3c_status status;
    const struct w3c_keys *keys;              /* the code's key and routing id; owned by the caller */
    uint32_t session;                         /* routing id, low half: the header field */
    uint8_t own_id;                           /* from JOIN_ACK, 0 while not joined */
    uint64_t token;                           /* from JOIN_ACK: goes into our PING, STATE and LEAVE */
    uint32_t since_ms;                        /* JOINING: when it started; REJECTED_*: the last REJECT;
                                               * JOINED: last PONG (or the ACK) */
    int join_sent;                            /* JOINs of this attempt carry seq join_first..join_last */
    uint32_t join_first, join_last;
    int challenge_open;                       /* a JOIN went out since the last CHALLENGE was taken */
    int cookie_ready;                         /* a CHALLENGE's cookie waits for session_take_cookie */
    uint32_t cookie;
    struct {
        uint32_t seq, sent_ms;
        int open;                             /* sent and not answered yet */
    } pings[W3C_PINGS_TRACKED];
    unsigned ping_next;
    uint32_t rtt_ms;                          /* round trip of the last answered PING; 0 = none yet */
    struct w3c_peer peers[W3C_MAX_PLAYERS + 1]; /* indexed by player id, [0] unused */
    uint8_t retired[W3C_RETIRED_INSTANCES][W3C_INSTANCE_SIZE]; /* a ring: the last ones retired */
    unsigned retired_count;
    uint32_t own_echo;                        /* prefix of our own sender instance, set by net.c; 0 = none yet */
    struct w3c_candidate cand[W3C_MAX_PLAYERS + 1]; /* indexed by player id, [0] unused */
    uint32_t echo_logged;                     /* bit per player id: a missing echo was reported for it */
    int echo_report;                          /* player id of a missing echo to log, 0 = none */
    uint32_t auth_logged;                     /* bit per player id: a failed authentication was reported for it */
    uint32_t auth_report_ms;                  /* when the last one was reported */
    struct w3c_rel rel;                       /* EVENT streams, by player id; kept across the PONG-timeout re-join like the chans */
    int event_drops;                          /* events in flight dropped by a restarted stream, until session_take_event_drops */
};

/* Fills echo[i] with the candidate prefix of player i + 1 (0 = none; our own slot is always 0), for our STATE. */
void session_echo(const struct w3c_session *s, uint32_t echo[W3C_MAX_PLAYERS]);

/* The player id whose STATEs authenticate but never carried our echo for W3C_PEER_TIMEOUT_MS, once per player (0 = none):
 * it does not hear us, or what we see is a replay. Call after session_on_packet. */
int session_take_echo_report(struct w3c_session *s);

/* A peer not heard from for this long counts as gone: the relay's single LEAVE may have been lost.
 * Matches the relay's member timeout. */
#define W3C_PEER_TIMEOUT_MS 10000
/* A MOBS slot not refreshed for this long is gone (the sender refreshes each of up to 4 slots every 200 ms). */
#define W3C_MOBS_MAX_AGE_MS 1000

/* A LEAVE blocks STATEs of its generation for this long: enough for any reordering, and a relay whose generations
 * went back (clock step, wrap) cannot silence a slot for good. */
#define W3C_LEAVE_MARK_MS 10000

/* 1 if id is a remote peer (not us) that is present and was heard from within W3C_PEER_TIMEOUT_MS. */
int session_peer_alive(const struct w3c_session *s, int id, uint32_t now_ms);

/* 1 if id is a remote peer that is a member of our session as we know it: seen (a STATE) and not left (a LEAVE, which
 * the relay sends on a member's leave and on its timeout, or a fresh PONG that lists no or another generation for it
 * while it was last heard strictly before that PING was sent), however old its last STATE (STATEs stop in a game menu).
 * session_start clears it (our own leave, or a re-join after losing the relay): a peer is a member again with its next
 * STATE. 0 for an invalid id, ourselves, or when we are not joined. */
int session_peer_member(const struct w3c_session *s, int id);

/* Look version of an alive peer once a LOOK of every slot arrived: changes with every new or changed slot, never 0.
 * 0 while incomplete or for no such peer. */
int session_peer_look(const struct w3c_session *s, int id, uint32_t now_ms);

/* The latest MOBS of a slot of an alive peer into out: its sequence number (the low 32 bits of its counter as an int, never 0),
 * which changes with every new MOBS of that slot. 0 (out untouched) for no such peer, a bad slot or no MOBS yet. */
int session_peer_mobs(const struct w3c_session *s, int id, int slot, uint32_t now_ms, struct w3c_mobs *out);

/* EVENTs (shared/reliable.h): a reliable, ordered stream per peer, bound to the pair (our own_echo, the peer's bound
 * instance prefix); a change of either restarts it. session_event_send queues an event to an alive peer whose instance is
 * bound: the stream's key (session_event_key, not 0), or 0 (not joined, bad kind or args, no such peer, no instance yet,
 * window full). session_event_key is our echo XOR the peer's instance prefix, 0 while there is no stream: it changes when the
 * stream restarts, so a caller that kept the key of a queued event learns that it was dropped. session_event_poll
 * gives the next packet due to some peer, round robin after *last, with `to` and `echo` filled (seal and send it as an
 * EVENT): the peer id, or 0 if none is due. session_event_next pops a received event in order: 1, or 0. A restarted
 * stream drops its events in flight; session_take_event_drops returns that count and zeroes it. */
uint32_t session_event_key(const struct w3c_session *s, int id);
uint32_t session_event_send(struct w3c_session *s, int to, uint8_t kind, const uint32_t arg[3], const char *name, uint32_t now_ms);
int session_event_poll(struct w3c_session *s, int *last, uint32_t now_ms, struct w3c_event *out);
int session_event_next(struct w3c_session *s, struct w3c_rel_item *out);
int session_take_event_drops(struct w3c_session *s);

/* VOICEs of an alive peer (like MOBS, only for the membership whose STATEs we accepted) wait in a ring of W3C_VOICE_RING
 * frames. session_voice_take pops the oldest frame of peer id into out: 1, or 0 if none or no such peer.
 * session_voice_member_changes is a counter that changes whenever the slot's membership ends or is replaced (the ring is
 * then dropped too): the voice code compares it to know that a per-slot setting (a mute) belongs to another player. */
int session_voice_take(struct w3c_session *s, int id, struct w3c_voice_frame *out);
uint32_t session_voice_member_changes(const struct w3c_session *s, int id);

/* Status JOINING for the session of keys (kept by pointer) at now_ms; clears everything else. */
void session_start(struct w3c_session *s, const struct w3c_keys *keys, uint32_t now_ms);

/* The net thread reports each JOIN and PING it sends: a JOIN_ACK or JOIN_REJECT counts only if it answers a JOIN of
 * the current attempt, a PONG only if it answers a PING sent within W3C_PONG_TIMEOUT_MS, once. */
void session_join_sent(struct w3c_session *s, uint32_t seq);
void session_ping_sent(struct w3c_session *s, uint32_t seq, uint32_t now_ms);

/* Join handshake (shared/protocol.h): a CHALLENGE of our session while joining stores its cookie, at most one per JOIN
 * reported. session_take_cookie returns 1 once with it; the net thread then sends a JOIN_COOKIE and reports its seq
 * with session_cookie_sent, so the ACK or REJECT echoing it counts. */
int session_take_cookie(struct w3c_session *s, uint32_t *cookie);
void session_cookie_sent(struct w3c_session *s, uint32_t seq);

/* Time-driven changes: JOINING past W3C_JOIN_DEADLINE_MS, REJECTED_FULL past W3C_FULL_DEADLINE_MS or REJECTED_VERSION
 * past W3C_VERSION_DEADLINE_MS -> UNREACHABLE;
 * JOINED without a PONG for W3C_PONG_TIMEOUT_MS ->
 * JOINING (own id and peers cleared, the LEAVE marks kept). Call regularly with a monotonic clock (wrap-safe). */
void session_tick(struct w3c_session *s, uint32_t now_ms);

/* Feeds one decoded packet; now_ms is a monotonic clock (wrap-safe). Packets of another session, with a
 * player id outside 1..W3C_MAX_PLAYERS, not applicable to the status, or (STATE, LOOK, MOBS, EVENT, VOICE, LEAVE, PONG) without our token are
 * ignored. CHALLENGE, JOIN_ACK and JOIN_REJECT apply while JOINING, UNREACHABLE or REJECTED_*; a PONG for our id keeps a JOINED session alive.
 * A STATE, LOOK, MOBS, EVENT or VOICE is dropped unless it is authentic and fresh (docs/protocol-security.md, section 4): its instance not
 * retired and not bound to another player, its counter higher than the last of its type, its MAC good, and a new
 * instance in a slot whose instance was heard within W3C_PEER_TIMEOUT_MS needs a newer generation, and a LOOK, MOBS or VOICE of an
 * instance that is not the slot's bound one is dropped (an EVENT also unless it is for us, with our echo, of the peer's current
 * membership); only then does any state change, except that an authenticated
 * STATE records its instance as the slot's candidate (the echo of our next STATEs). A STATE of an instance that is not
 * the slot's bound one binds it only if its echo for our slot is own_echo (it heard our instance: not a replay); and p->seq becomes the low 32 bits of the counter. A new instance retires the slot's old one and ends
 * its presence and look. A STATE of a newer membership
 * generation replaces the peer; of the same generation it needs a newer seq (equal is a duplicate); of an older one, or
 * of a generation seen leaving, it is dropped. A PONG answering a PING of ours ends the membership of every present peer whose id it lists with another generation
 * (0 = none) if the peer was last heard strictly before that PING was sent (as a LEAVE, with the left mark). A LEAVE applies to the current generation or a newer one; it keeps the
 * peer's instance and counters (a LEAVE is not authenticated): the next occupant's instance retires it.
 * Returns the player id of a STATE, LOOK, MOBS or EVENT that failed its MAC when that is to be logged (once per player,
 * at most once a second), else 0. */
int session_on_packet(struct w3c_session *s, struct w3c_packet *p, uint32_t now_ms);

#endif
