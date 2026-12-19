#undef NDEBUG
#include <assert.h>
#include <stdio.h>

#include "reliable.h"

#define A_PREFIX 0x0A0A0A0Au
#define B_PREFIX 0x0B0B0B0Bu

/* Two ends of one stream: A sends to B (as player 1 of B's table), B's rel is B's view, only peer[1] is used. */
static struct w3c_rel ra, rb;

static void pair(uint32_t first_seq)
{
    memset(&ra, 0, sizeof ra);
    memset(&rb, 0, sizeof rb);
    w3c_rel_key(&ra.peer[1], A_PREFIX, B_PREFIX);
    w3c_rel_key(&rb.peer[1], B_PREFIX, A_PREFIX);
    ra.peer[1].base = ra.peer[1].next = rb.peer[1].expect = first_seq;
}

static void send_hit(uint32_t n) /* the event number is the first arg */
{
    const uint32_t arg[3] = {n, 1, 2};
    assert(w3c_rel_send(&ra.peer[1], W3C_EVENT_HIT, arg, NULL) == 1);
}

static struct w3c_event poll_a(uint32_t now)
{
    struct w3c_event e;
    memset(&e, 0xAA, sizeof e);
    assert(w3c_rel_poll(&ra.peer[1], now, &e) == 1);
    return e;
}

static int poll_none(struct w3c_rel_peer *r, uint32_t now)
{
    struct w3c_event e;
    return w3c_rel_poll(r, now, &e) == 0;
}

static struct w3c_event ack_of(const struct w3c_rel_peer *r)
{
    struct w3c_event e = {.kind = W3C_EVENT_ACK, .ack = r->expect};
    return e;
}

static uint32_t take(struct w3c_rel *rel) /* the first arg of the next released event, 0 if none */
{
    struct w3c_rel_item it;
    if (!w3c_rel_next(rel, &it))
        return 0;
    assert(it.from == 1 && it.ev.kind == W3C_EVENT_HIT);
    return it.ev.arg[0];
}

/* A lossy, reordering, duplicating link: up to 16 packets in flight, one random one delivered per step. */
struct link {
    struct w3c_event q[16];
    int n;
};

static uint32_t lcg_state = 12345;

static uint32_t lcg(void)
{
    lcg_state = lcg_state * 1664525u + 1013904223u;
    return lcg_state >> 8;
}

static void put_on_link(struct link *l, const struct w3c_event *e)
{
    if (lcg() % 100 < 30)
        return; /* lost */
    if (l->n < 16)
        l->q[l->n++] = *e;
    if (lcg() % 100 < 10 && l->n < 16)
        l->q[l->n++] = *e; /* duplicated */
}

static int take_from_link(struct link *l, struct w3c_event *e)
{
    if (l->n == 0 || lcg() % 100 >= 70)
        return 0;
    int i = (int)(lcg() % (uint32_t)l->n);
    *e = l->q[i];
    l->q[i] = l->q[--l->n];
    return 1;
}

static void soak(uint32_t first_seq)
{
    enum { TOTAL = 1000 };
    struct link ab = {0}, ba = {0};
    uint32_t sent = 0, got = 0, now = 0;
    pair(first_seq);
    for (int step = 0; step < 200000 && got < TOTAL; step++, now += 20) {
        const uint32_t arg[3] = {sent + 1, 1, 2};
        if (sent < TOTAL && w3c_rel_send(&ra.peer[1], W3C_EVENT_HIT, arg, NULL))
            sent++;
        struct w3c_event e;
        if (w3c_rel_poll(&ra.peer[1], now, &e))
            put_on_link(&ab, &e);
        if (w3c_rel_poll(&rb.peer[1], now, &e))
            put_on_link(&ba, &e);
        if (take_from_link(&ab, &e))
            w3c_rel_on_event(&rb, 1, &e);
        if (take_from_link(&ba, &e))
            w3c_rel_on_event(&ra, 1, &e);
        for (uint32_t n; (n = take(&rb)) != 0;)
            assert(n == ++got); /* in order, exactly once */
    }
    assert(got == TOTAL);
}

int main(void)
{
    struct w3c_event e;
    uint32_t arg[3];

    /* a sender id out of range is ignored */
    pair(1);
    send_hit(1);
    e = poll_a(0);
    w3c_rel_on_event(&rb, 0, &e);
    w3c_rel_on_event(&rb, W3C_MAX_PLAYERS + 1, &e);
    assert(rb.count == 0);

    /* a full ring: nothing is acknowledged; freeing a slot advances expect and makes an ACK due without more input */
    pair(1);
    for (uint32_t i = 1; i <= W3C_REL_RING + 1; i++) {
        struct w3c_event x = {.kind = W3C_EVENT_HIT, .seq = i, .ack = 1, .arg = {i, 1, 2}};
        w3c_rel_on_event(&rb, 1, &x);
    }
    assert(rb.count == W3C_REL_RING && rb.peer[1].expect == 1 + W3C_REL_RING);
    assert(w3c_rel_poll(&rb.peer[1], 0, &e) == 1 && e.ack == 1 + W3C_REL_RING && poll_none(&rb.peer[1], 0)); /* the 33rd waits */
    {
        struct w3c_rel_item it;
        assert(w3c_rel_next(&rb, &it) && rb.peer[1].expect == 2 + W3C_REL_RING);
    }
    assert(w3c_rel_poll(&rb.peer[1], 0, &e) == 1 && e.kind == W3C_EVENT_ACK && e.ack == 2 + W3C_REL_RING);

    /* in order; one more is refused while a window is in flight */
    pair(1);
    for (uint32_t i = 1; i <= W3C_REL_WINDOW; i++)
        send_hit(i);
    assert(w3c_rel_send(&ra.peer[1], W3C_EVENT_HIT, (uint32_t[3]){W3C_REL_WINDOW + 1, 1, 2}, NULL) == 0);
    for (uint32_t i = 1; i <= W3C_REL_WINDOW; i++) {
        e = poll_a(0);
        assert(e.seq == i && e.arg[0] == i && e.ack == 1 && e.kind == W3C_EVENT_HIT);
        w3c_rel_on_event(&rb, 1, &e);
    }
    assert(poll_none(&ra.peer[1], 0));
    for (uint32_t i = 1; i <= W3C_REL_WINDOW; i++)
        assert(take(&rb) == i);
    assert(take(&rb) == 0 && rb.peer[1].expect == 1 + W3C_REL_WINDOW);
    e = ack_of(&rb.peer[1]);
    w3c_rel_on_event(&ra, 1, &e); /* the ack frees the window */
    assert(ra.peer[1].base == ra.peer[1].next);
    send_hit(W3C_REL_WINDOW + 1);

    /* loss, then the RTO fills the gap */
    pair(1);
    for (uint32_t i = 1; i <= 3; i++)
        send_hit(i);
    struct w3c_event p1 = poll_a(0), p2 = poll_a(0), p3 = poll_a(0);
    (void)p2; /* lost */
    w3c_rel_on_event(&rb, 1, &p1);
    w3c_rel_on_event(&rb, 1, &p3);
    assert(take(&rb) == 1 && take(&rb) == 0 && rb.peer[1].expect == 2);
    assert(w3c_rel_poll(&rb.peer[1], 0, &e) == 1 && e.kind == W3C_EVENT_ACK && e.ack == 2);
    w3c_rel_on_event(&ra, 1, &e);
    assert(ra.peer[1].base == 2 && poll_none(&ra.peer[1], W3C_REL_RTO_MS - 1)); /* seq 2 and 3 sent at 0 */
    e = poll_a(W3C_REL_RTO_MS);
    assert(e.seq == 2);
    w3c_rel_on_event(&rb, 1, &e);
    assert(take(&rb) == 2 && take(&rb) == 3 && rb.peer[1].expect == 4);

    /* reorder 3, 1, 2 */
    pair(1);
    for (uint32_t i = 1; i <= 3; i++)
        send_hit(i);
    p1 = poll_a(0);
    p2 = poll_a(0);
    p3 = poll_a(0);
    w3c_rel_on_event(&rb, 1, &p3);
    assert(take(&rb) == 0);
    w3c_rel_on_event(&rb, 1, &p1);
    assert(take(&rb) == 1 && take(&rb) == 0);
    w3c_rel_on_event(&rb, 1, &p2);
    assert(take(&rb) == 2 && take(&rb) == 3 && take(&rb) == 0);

    /* a duplicate is delivered once, and re-acknowledged */
    pair(1);
    send_hit(1);
    p1 = poll_a(0);
    w3c_rel_on_event(&rb, 1, &p1);
    assert(take(&rb) == 1);
    assert(w3c_rel_poll(&rb.peer[1], 0, &e) == 1 && e.kind == W3C_EVENT_ACK && e.ack == 2);
    assert(poll_none(&rb.peer[1], 0));
    w3c_rel_on_event(&rb, 1, &p1); /* again, after delivery */
    assert(take(&rb) == 0 && rb.peer[1].ack_due == 1);
    w3c_rel_on_event(&rb, 1, &p1); /* and before delivery of a later seq */
    assert(take(&rb) == 0);

    /* a seq at expect + window is dropped, expect + window - 1 is held */
    pair(1);
    e = (struct w3c_event){.to = 1, .kind = W3C_EVENT_HIT, .seq = 1 + W3C_REL_WINDOW, .arg = {1, 1, 1}};
    w3c_rel_on_event(&rb, 1, &e);
    assert(!rb.peer[1].in[(1 + W3C_REL_WINDOW) % W3C_REL_WINDOW].have && take(&rb) == 0);
    e.seq = W3C_REL_WINDOW;
    w3c_rel_on_event(&rb, 1, &e);
    assert(rb.peer[1].in[W3C_REL_WINDOW % W3C_REL_WINDOW].have && take(&rb) == 0);

    /* no resend before 300 ms, the oldest first */
    pair(1);
    send_hit(1);
    send_hit(2);
    assert(poll_a(10).seq == 1 && poll_a(10).seq == 2 && poll_none(&ra.peer[1], 10 + W3C_REL_RTO_MS - 1));
    assert(poll_a(10 + W3C_REL_RTO_MS).seq == 1 && poll_a(10 + W3C_REL_RTO_MS).seq == 2);
    assert(poll_none(&ra.peer[1], 10 + W3C_REL_RTO_MS));
    pair(1); /* the clock wraps too */
    send_hit(1);
    assert(poll_a(0xFFFFFFF0u).seq == 1 && poll_none(&ra.peer[1], 0xFFFFFFF0u + W3C_REL_RTO_MS - 1));
    assert(poll_a(0xFFFFFFF0u + W3C_REL_RTO_MS).seq == 1);

    /* acks out of range are ignored: at or below base, past next */
    pair(1);
    send_hit(1);
    send_hit(2);
    for (uint32_t ack = 0; ack < 5; ack++) {
        if (ack == 1 || ack == 2 || ack == 3)
            continue;
        e = (struct w3c_event){.kind = W3C_EVENT_ACK, .ack = ack};
        w3c_rel_on_event(&ra, 1, &e);
        assert(ra.peer[1].base == 1);
    }
    e = (struct w3c_event){.kind = W3C_EVENT_ACK, .ack = 0xFFFFFFFFu};
    w3c_rel_on_event(&ra, 1, &e);
    assert(ra.peer[1].base == 1);
    e.ack = 1; /* the base itself changes nothing */
    w3c_rel_on_event(&ra, 1, &e);
    assert(ra.peer[1].base == 1);
    e.ack = 3; /* next: everything acknowledged */
    w3c_rel_on_event(&ra, 1, &e);
    assert(ra.peer[1].base == 3 && ra.peer[1].next == 3);

    /* a full ring stops the release: nothing past it is acknowledged, taking one lets the held ones in */
    pair(1);
    uint32_t sent = 0, now = 0;
    for (int step = 0; step < 200; step++, now += 20) {
        arg[0] = sent + 1;
        arg[1] = arg[2] = 1;
        if (w3c_rel_send(&ra.peer[1], W3C_EVENT_HIT, arg, NULL))
            sent++;
        if (w3c_rel_poll(&ra.peer[1], now, &e))
            w3c_rel_on_event(&rb, 1, &e);
        if (w3c_rel_poll(&rb.peer[1], now, &e))
            w3c_rel_on_event(&ra, 1, &e);
    }
    assert(rb.peer[1].expect == 1 + W3C_REL_RING && rb.ring[0].ev.arg[0] == 1);
    assert(rb.count == W3C_REL_RING && ra.peer[1].base == 1 + W3C_REL_RING); /* held: sent, never acknowledged */
    assert(take(&rb) == 1 && rb.count == W3C_REL_RING && rb.peer[1].expect == 2 + W3C_REL_RING);
    for (uint32_t i = 2; i <= W3C_REL_RING + 1; i++)
        assert(take(&rb) == i);

    /* the u32 wrap: seq 0 is an event like any other */
    pair(0xFFFFFFFCu);
    for (uint32_t i = 1; i <= W3C_REL_WINDOW; i++)
        send_hit(i);
    for (uint32_t i = 1; i <= W3C_REL_WINDOW; i++) {
        e = poll_a(0);
        assert(e.seq == 0xFFFFFFFCu + i - 1);
        w3c_rel_on_event(&rb, 1, &e);
    }
    for (uint32_t i = 1; i <= W3C_REL_WINDOW; i++)
        assert(take(&rb) == i);
    const uint32_t after = 0xFFFFFFFCu + W3C_REL_WINDOW; /* past the wrap */
    assert(rb.peer[1].expect == after);
    assert(w3c_rel_poll(&rb.peer[1], 0, &e) == 1 && e.ack == after);
    w3c_rel_on_event(&ra, 1, &e);
    assert(ra.peer[1].base == after && ra.peer[1].next == after);

    /* re-key: the same pair changes nothing, another drops what is in flight and restarts both streams at 1 */
    pair(1);
    send_hit(1);
    send_hit(2);
    send_hit(3);
    assert(w3c_rel_key(&ra.peer[1], A_PREFIX, B_PREFIX) == 0 && ra.peer[1].next - ra.peer[1].base == 3);
    assert(w3c_rel_key(&ra.peer[1], A_PREFIX, B_PREFIX + 1) == 3);
    assert(ra.peer[1].base == 1 && ra.peer[1].next == 1 && ra.peer[1].expect == 1 && ra.peer[1].peer == B_PREFIX + 1);
    assert(poll_none(&ra.peer[1], 0) && w3c_rel_key(&ra.peer[1], A_PREFIX + 1, B_PREFIX + 1) == 0);
    assert(w3c_rel_key(&ra.peer[2], A_PREFIX, B_PREFIX) == 0 && ra.peer[2].base == 1); /* a first key drops nothing */

    /* an ACK is never acknowledged */
    pair(1);
    e = (struct w3c_event){.kind = W3C_EVENT_ACK, .ack = 1};
    w3c_rel_on_event(&rb, 1, &e);
    assert(rb.peer[1].ack_due == 0 && poll_none(&rb.peer[1], 0));

    /* 1000 events over a link that loses 30% each way, reorders and duplicates */
    soak(1);
    soak(0xFFFFFF00u);

    puts("reliable_test: ok");
    return 0;
}
