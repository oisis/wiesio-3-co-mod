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
    if (s->status == W3C_JOINING && now_ms - s->since_ms > W3C_JOIN_DEADLINE_MS) {
        s->status = W3C_UNREACHABLE;
    } else if (s->status == W3C_JOINED && now_ms - s->since_ms > W3C_PONG_TIMEOUT_MS) {
        session_start(s, s->session, now_ms);
        s->rejoin = 1;
    }
}

static void on_state(struct w3c_session *s, const struct w3c_packet *p, uint32_t now_ms)
{
    struct w3c_peer *peer = &s->peers[p->player];
    if (peer->left && (int32_t)(p->gen - peer->left_gen) <= 0)
        return; /* reordered behind its LEAVE */
    if (peer->present) {
        int32_t newer_gen = (int32_t)(p->gen - peer->gen);
        if (newer_gen < 0 || (newer_gen == 0 && (int32_t)(p->seq - peer->last_seq) <= 0))
            return;
    }
    peer->present = 1;
    peer->gen = p->gen;
    peer->last_seq = p->seq;
    peer->last_heard_ms = now_ms;
    peer->last_state = *p;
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
    int joining = s->status == W3C_JOINING || s->status == W3C_UNREACHABLE;
    if (p->type == W3C_JOIN_REJECT && joining) {
        if (s->rejoin && p->reason == W3C_REJECT_FULL && now_ms - s->since_ms <= W3C_REJOIN_FULL_GRACE_MS)
            return; /* our old membership (another address after a NAT change) expires within 10 s */
        s->status = p->reason == W3C_REJECT_FULL ? W3C_REJECTED_FULL : W3C_REJECTED_VERSION;
        return;
    }
    if (p->player < 1 || p->player > W3C_MAX_PLAYERS)
        return;
    if (p->type == W3C_JOIN_ACK && joining) {
        s->status = W3C_JOINED;
        s->own_id = p->player;
        s->since_ms = now_ms;
        s->rejoin = 0;
    } else if (p->type == W3C_PONG && s->status == W3C_JOINED && p->player == s->own_id) {
        s->since_ms = now_ms;
    } else if (s->status != W3C_JOINED || p->player == s->own_id) {
        return;
    } else if (p->type == W3C_STATE) {
        on_state(s, p, now_ms);
    } else if (p->type == W3C_LEAVE) {
        struct w3c_peer *peer = &s->peers[p->player];
        if (peer->present && (int32_t)(p->gen - peer->gen) < 0)
            return; /* a late LEAVE of the previous occupant */
        if (peer->left && (int32_t)(p->gen - peer->left_gen) < 0)
            return;
        memset(peer, 0, sizeof *peer);
        peer->left = 1;
        peer->left_gen = p->gen;
    }
}
