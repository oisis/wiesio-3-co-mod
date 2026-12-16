/* Reliable, ordered delivery of EVENTs between one pair of instances (docs/protocol-security.md, "EVENT trust and streams").
 * Header-only and pure: no I/O, no clock of its own (the caller passes now_ms, wrap-safe), only shared/protocol.h.
 *
 * Per peer: a send window of W3C_REL_WINDOW events (cumulative ack, fixed retransmit timeout, oldest unacked first) and a
 * receive window that releases events in order, exactly once. Events released go to one ring shared by all peers; a full
 * ring stops releasing, nothing is acknowledged, the sender retransmits (backpressure). Sequence numbers wrap at 2^32. */
#ifndef W3C_RELIABLE_H
#define W3C_RELIABLE_H

#include <stdint.h>
#include <string.h>

#include "protocol.h"

#define W3C_REL_WINDOW 8 /* a power of two: seq % window stays continuous across the u32 wrap */
#define W3C_REL_RING 32  /* events released to the script and not yet taken, all peers */
#define W3C_REL_RTO_MS 300

_Static_assert((W3C_REL_WINDOW & (W3C_REL_WINDOW - 1)) == 0, "the window must be a power of two");

struct w3c_rel_peer {
    uint32_t own, peer; /* instance prefixes of this pair; a change of either restarts both streams */
    uint32_t base, next; /* to the peer: oldest unacked seq, next new seq (base == next: nothing in flight) */
    struct {
        struct w3c_event ev;
        uint32_t sent_ms;
        int sent;
    } out[W3C_REL_WINDOW]; /* by seq % window */
    uint32_t expect; /* from the peer: the next seq in order, also the ack we send */
    int ack_due;
    struct {
        struct w3c_event ev;
        int have;
    } in[W3C_REL_WINDOW];
};

struct w3c_rel_item {
    uint8_t from;
    struct w3c_event ev;
};

struct w3c_rel {
    struct w3c_rel_peer peer[W3C_MAX_PLAYERS + 1]; /* by player id, [0] unused */
    struct w3c_rel_item ring[W3C_REL_RING];
    unsigned head, count;
};

/* Binds the stream to the pair (own, peer prefixes). The same pair: nothing. Another: both streams restart at seq 1;
 * returns the events that were in flight to the peer (dropped), else 0. */
static inline int w3c_rel_key(struct w3c_rel_peer *r, uint32_t own, uint32_t peer)
{
    if (r->own == own && r->peer == peer)
        return 0;
    int dropped = (int)(r->next - r->base);
    memset(r, 0, sizeof *r);
    r->own = own;
    r->peer = peer;
    r->base = r->next = r->expect = 1;
    return dropped;
}

/* Queues an event to the peer (kind and arg only; seq is assigned): 1, or 0 if the window is full. */
static inline int w3c_rel_send(struct w3c_rel_peer *r, uint8_t kind, const uint32_t arg[3])
{
    if (r->next - r->base >= W3C_REL_WINDOW)
        return 0;
    struct w3c_event *e = &r->out[r->next % W3C_REL_WINDOW].ev;
    memset(e, 0, sizeof *e);
    e->kind = kind;
    e->seq = r->next;
    memcpy(e->arg, arg, sizeof e->arg);
    r->out[r->next % W3C_REL_WINDOW].sent = 0;
    r->next++;
    return 1;
}

/* The next packet due to the peer, at most one per call: the oldest event never sent or unacked for W3C_REL_RTO_MS,
 * else a bare ACK if one is due. The caller fills `to` and `echo`. 1 = out is filled, 0 = nothing due. */
static inline int w3c_rel_poll(struct w3c_rel_peer *r, uint32_t now_ms, struct w3c_event *out)
{
    for (uint32_t seq = r->base; seq != r->next; seq++) {
        unsigned i = seq % W3C_REL_WINDOW;
        if (r->out[i].sent && now_ms - r->out[i].sent_ms < W3C_REL_RTO_MS)
            continue;
        r->out[i].sent = 1;
        r->out[i].sent_ms = now_ms;
        *out = r->out[i].ev;
        out->ack = r->expect;
        r->ack_due = 0;
        return 1;
    }
    if (!r->ack_due)
        return 0;
    memset(out, 0, sizeof *out);
    out->kind = W3C_EVENT_ACK;
    out->ack = r->expect;
    r->ack_due = 0;
    return 1;
}

/* Moves in-order events of every peer into the ring while it has room. */
static inline void w3c_rel_drain(struct w3c_rel *rel)
{
    for (int id = 1; id <= W3C_MAX_PLAYERS; id++) {
        struct w3c_rel_peer *r = &rel->peer[id];
        while (r->in[r->expect % W3C_REL_WINDOW].have && rel->count < W3C_REL_RING) {
            struct w3c_rel_item *item = &rel->ring[(rel->head + rel->count++) % W3C_REL_RING];
            item->from = (uint8_t)id;
            item->ev = r->in[r->expect % W3C_REL_WINDOW].ev;
            r->in[r->expect % W3C_REL_WINDOW].have = 0;
            r->expect++;
        }
    }
}

/* An EVENT from player `from`, already authenticated and addressed to us (stream keyed with w3c_rel_key). */
static inline void w3c_rel_on_event(struct w3c_rel *rel, int from, const struct w3c_event *ev)
{
    if (from < 1 || from > W3C_MAX_PLAYERS)
        return;
    struct w3c_rel_peer *r = &rel->peer[from];
    if ((int32_t)(ev->ack - r->base) > 0 && (int32_t)(ev->ack - r->next) <= 0)
        r->base = ev->ack; /* an ack outside base..next is stale or bogus */
    if (ev->kind != W3C_EVENT_ACK) {
        r->ack_due = 1; /* a duplicate is re-acknowledged: our ack may have been lost */
        int32_t d = (int32_t)(ev->seq - r->expect);
        if (d >= 0 && d < W3C_REL_WINDOW && !r->in[ev->seq % W3C_REL_WINDOW].have) {
            r->in[ev->seq % W3C_REL_WINDOW].ev = *ev;
            r->in[ev->seq % W3C_REL_WINDOW].have = 1;
        }
    }
    w3c_rel_drain(rel);
}

/* Pops the oldest released event: 1, or 0 if there is none. */
/* Drops the delivered events of player `from` still waiting in the ring: its stream was re-keyed (another membership
 * holds the id now, or we joined anew), so a reader must not take them for the new member's. */
static inline void w3c_rel_forget(struct w3c_rel *rel, int from)
{
    unsigned kept = 0;
    for (unsigned i = 0; i < rel->count; i++) {
        struct w3c_rel_item it = rel->ring[(rel->head + i) % W3C_REL_RING];
        if (it.from != from)
            rel->ring[(rel->head + kept++) % W3C_REL_RING] = it;
    }
    rel->count = kept;
}

static inline int w3c_rel_next(struct w3c_rel *rel, struct w3c_rel_item *out)
{
    if (rel->count == 0)
        return 0;
    *out = rel->ring[rel->head];
    rel->head = (rel->head + 1) % W3C_REL_RING;
    rel->count--;
    w3c_rel_drain(rel); /* room again: events held back by a full ring */
    return 1;
}

#endif
