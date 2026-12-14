#include "session.h"

#include <string.h>

void session_start(struct w3c_session *s, uint32_t session, uint32_t now_ms)
{
    memset(s, 0, sizeof *s);
    s->status = W3C_JOINING;
    s->session = session;
    s->since_ms = now_ms;
}

void session_tick(struct w3c_session *s, uint32_t now_ms)
{
    if ((s->status == W3C_JOINING && now_ms - s->since_ms > W3C_JOIN_DEADLINE_MS) ||
        (s->status == W3C_REJECTED_FULL && now_ms - s->since_ms > W3C_FULL_DEADLINE_MS)) {
        s->status = W3C_UNREACHABLE;
    } else if (s->status == W3C_JOINED && now_ms - s->since_ms > W3C_PONG_TIMEOUT_MS) {
        struct w3c_peer kept[W3C_MAX_PLAYERS + 1];
        memcpy(kept, s->peers, sizeof kept);
        session_start(s, s->session, now_ms);
        for (int id = 1; id <= W3C_MAX_PLAYERS; id++) { /* a STATE delayed past the re-join must not revive a peer */
            s->peers[id].left = kept[id].left;
            s->peers[id].left_gen = kept[id].left_gen;
            s->peers[id].left_ms = kept[id].left_ms;
            s->peers[id].look_changes = kept[id].look_changes; /* look versions stay new, as across a LEAVE */
        }
    }
}

void session_join_sent(struct w3c_session *s, uint32_t seq)
{
    if (!s->join_sent)
        s->join_first = seq;
    s->join_sent = 1;
    s->join_last = seq;
    s->challenge_open = 1;
}

int session_take_cookie(struct w3c_session *s, uint32_t *cookie)
{
    if (!s->cookie_ready)
        return 0;
    s->cookie_ready = 0;
    *cookie = s->cookie;
    return 1;
}

void session_cookie_sent(struct w3c_session *s, uint32_t seq)
{
    if (s->join_sent) /* JOIN_COOKIE ids follow the JOIN's: the attempt's range grows to it */
        s->join_last = seq;
}

/* A LEAVE of this peer's id up to gen within W3C_LEAVE_MARK_MS. */
static int left_since(const struct w3c_peer *peer, uint32_t gen, uint32_t now_ms)
{
    return peer->left && now_ms - peer->left_ms <= W3C_LEAVE_MARK_MS && (int32_t)(gen - peer->left_gen) <= 0;
}

void session_ping_sent(struct w3c_session *s, uint32_t seq, uint32_t now_ms)
{
    int i = s->ping_next++ % W3C_PINGS_TRACKED; /* a ring: one PING a second outlives the PONG timeout */
    s->pings[i].seq = seq;
    s->pings[i].sent_ms = now_ms;
    s->pings[i].open = 1;
}

static int answers_join(const struct w3c_session *s, uint32_t seq)
{
    return s->join_sent && (int32_t)(seq - s->join_first) >= 0 && (int32_t)(s->join_last - seq) >= 0;
}

/* 1 for the first PONG of a PING sent within the PONG timeout. */
static int answers_ping(struct w3c_session *s, uint32_t seq, uint32_t now_ms)
{
    for (int i = 0; i < W3C_PINGS_TRACKED; i++) {
        if (s->pings[i].open && s->pings[i].seq == seq) {
            for (int j = 0; j < W3C_PINGS_TRACKED; j++) /* older PINGs: their late PONGs prove nothing newer */
                if ((int32_t)(s->pings[j].sent_ms - s->pings[i].sent_ms) <= 0)
                    s->pings[j].open = 0;
            return now_ms - s->pings[i].sent_ms <= W3C_PONG_TIMEOUT_MS;
        }
    }
    return 0;
}

/* Heard within the peer timeout: a timed-out peer's generation (its LEAVE lost) no longer orders a successor's. */
static int peer_current(const struct w3c_peer *peer, uint32_t now_ms)
{
    return now_ms - peer->last_heard_ms <= W3C_PEER_TIMEOUT_MS;
}

static void on_state(struct w3c_session *s, const struct w3c_packet *p, uint32_t now_ms)
{
    struct w3c_peer *peer = &s->peers[p->player];
    if (left_since(peer, p->gen, now_ms))
        return; /* reordered behind its LEAVE */
    if (peer->present) {
        int32_t newer_gen = (int32_t)(p->gen - peer->gen);
        if ((newer_gen < 0 && peer_current(peer, now_ms)) || (newer_gen == 0 && (int32_t)(p->seq - peer->last_seq) <= 0))
            return;
    }
    if (!peer->present || p->gen != peer->gen) { /* another membership: its look is not this one's */
        memset(peer->look, 0, sizeof peer->look);
        peer->look_seen = 0;
    }
    peer->present = 1;
    peer->gen = p->gen;
    peer->last_seq = p->seq;
    peer->last_heard_ms = now_ms;
    peer->last_state = *p;
}

/* A LOOK counts only for the membership whose STATEs we accepted: none before the first STATE. */
static void on_look(struct w3c_session *s, const struct w3c_packet *p)
{
    struct w3c_peer *peer = &s->peers[p->player];
    if (p->look.slot >= W3C_LOOK_SLOTS)
        return; /* w3c_decode rejects it; a slot indexes the arrays below */
    uint32_t bit = 1u << p->look.slot;
    if (!peer->present || p->gen != peer->gen)
        return;
    if (!(peer->look_seen & bit) || strcmp(peer->look[p->look.slot], p->look.name) != 0) {
        strcpy(peer->look[p->look.slot], p->look.name);
        peer->look_seen |= bit;
        peer->look_changes++;
    }
}

int session_peer_look(const struct w3c_session *s, int id, uint32_t now_ms)
{
    if (!session_peer_alive(s, id, now_ms) || s->peers[id].look_seen != (1u << W3C_LOOK_SLOTS) - 1)
        return 0;
    int v = (int)(s->peers[id].look_changes & 0x7fffffffu);
    return v != 0 ? v : 1; /* never 0 once complete */
}

int session_peer_alive(const struct w3c_session *s, int id, uint32_t now_ms)
{
    if (id < 1 || id > W3C_MAX_PLAYERS || id == s->own_id || !s->peers[id].present)
        return 0;
    return now_ms - s->peers[id].last_heard_ms <= W3C_PEER_TIMEOUT_MS;
}

void session_on_packet(struct w3c_session *s, const struct w3c_packet *p, uint32_t now_ms)
{
    if (s->status == W3C_OFF || p->session != s->session)
        return;
    int joining = s->status == W3C_JOINING || s->status == W3C_UNREACHABLE || s->status == W3C_REJECTED_FULL;
    if (p->type == W3C_CHALLENGE) {
        if (joining && s->challenge_open) { /* one JOIN_COOKIE per JOIN: duplicates and strays are dropped */
            s->challenge_open = 0;
            s->cookie_ready = 1;
            s->cookie = p->seq;
        }
        return;
    }
    if ((p->type == W3C_JOIN_REJECT || p->type == W3C_JOIN_ACK) && (!joining || !answers_join(s, p->seq)))
        return; /* a reply to an earlier attempt, or after we joined */
    if (p->type == W3C_JOIN_REJECT) {
        s->status = p->reason == W3C_REJECT_FULL ? W3C_REJECTED_FULL : W3C_REJECTED_VERSION;
        if (s->status == W3C_REJECTED_VERSION) /* final: no JOIN_COOKIE after it; full keeps the newest handshake */
            s->challenge_open = s->cookie_ready = 0;
        s->since_ms = now_ms; /* full: the relay answers; no answer for the deadline makes it UNREACHABLE */
        return;
    }
    if (p->player < 1 || p->player > W3C_MAX_PLAYERS)
        return;
    if ((p->type == W3C_STATE || p->type == W3C_LOOK || p->type == W3C_LEAVE || p->type == W3C_PONG) && p->token != s->token)
        return; /* the relay stamps our token: a spoofed relay source alone cannot feed us */
    if (p->type == W3C_JOIN_ACK) {
        s->status = W3C_JOINED;
        s->challenge_open = s->cookie_ready = 0; /* joined: no JOIN_COOKIE after it */
        s->own_id = p->player;
        s->token = p->token;
        s->since_ms = now_ms;
    } else if (p->type == W3C_PONG && s->status == W3C_JOINED && p->player == s->own_id) {
        if (answers_ping(s, p->seq, now_ms))
            s->since_ms = now_ms;
    } else if (s->status != W3C_JOINED || p->player == s->own_id) {
        return;
    } else if (p->type == W3C_STATE) {
        on_state(s, p, now_ms);
    } else if (p->type == W3C_LOOK) {
        on_look(s, p);
    } else if (p->type == W3C_LEAVE) {
        struct w3c_peer *peer = &s->peers[p->player];
        if (peer->present && peer_current(peer, now_ms) && (int32_t)(p->gen - peer->gen) < 0)
            return; /* a late LEAVE of the previous occupant */
        if (p->gen != peer->left_gen && left_since(peer, p->gen, now_ms))
            return; /* older than the newest LEAVE */
        uint32_t look_changes = peer->look_changes;
        memset(peer, 0, sizeof *peer);
        peer->look_changes = look_changes; /* the next occupant's look must not repeat a version the scripts applied */
        peer->left = 1;
        peer->left_gen = p->gen;
        peer->left_ms = now_ms;
    }
}
