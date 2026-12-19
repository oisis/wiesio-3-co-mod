#undef NDEBUG
#include <assert.h>
#include <stdio.h>

#include "session.c"

static struct w3c_keys keys, other_keys; /* the session's code and another one */
#define SESSION ((uint32_t)keys.routing)
#define TOKEN 0xC0FFEE0012345678ull /* the relay's: in our JOIN_ACK and in every STATE, LEAVE, PONG to us */

static struct w3c_packet pkt(uint8_t type, uint8_t player, uint32_t seq)
{
    struct w3c_packet p;
    memset(&p, 0, sizeof p);
    p.type = type;
    p.player = player;
    p.session = SESSION;
    p.seq = seq;
    p.token = TOKEN;
    return p;
}

static struct w3c_packet gen_pkt(uint8_t type, uint8_t player, uint32_t seq, uint32_t gen)
{
    struct w3c_packet p = pkt(type, player, seq);
    p.gen = gen;
    return p;
}

/* Our own instance prefix as the session knows it, and the echo every sealed STATE carries unless a test changes it. */
#define OWN_ECHO 0x0BADF00Du
static uint32_t own_echo = OWN_ECHO, sent_echo = OWN_ECHO;
static int echo_only; /* 1..5: sent_echo goes into that player's slot only, 0 elsewhere; 0 = every slot */

/* The members of these tests: one instance per (player, generation, salt). A new salt is a new member in the slot. */
static uint8_t salt;

static void seal_as(struct w3c_packet *p, const struct w3c_keys *k, uint64_t counter)
{
    uint8_t instance[W3C_INSTANCE_SIZE] = {p->player, 0, 0, 0, 0, salt};
    w3c_put_u32(instance + 1, p->gen);
    for (int i = 0; i < W3C_MAX_PLAYERS && p->type == W3C_STATE; i++)
        p->state.echo[i] = !echo_only || echo_only == i + 1 ? sent_echo : 0;
    w3c_seal(p, k, instance, counter);
}

/* A sealed packet is sealed as the member of its player and generation, with the given counter. */
static void feed_counter(struct w3c_session *s, struct w3c_packet p, uint64_t counter, uint32_t now)
{
    if (w3c_is_sealed(p.type))
        seal_as(&p, &keys, counter);
    s->own_echo = own_echo;
    session_on_packet(s, &p, now);
}

static void feed(struct w3c_session *s, struct w3c_packet p, uint32_t now)
{
    feed_counter(s, p, p.seq, now);
}

/* Feeds an already sealed packet that must change no receiver state; returns session_on_packet's result. */
static int feed_dropped(struct w3c_session *s, struct w3c_packet p, uint32_t now)
{
    struct w3c_session before;
    memcpy(&before, s, sizeof before);
    int r = session_on_packet(s, &p, now);
    assert(memcmp(before.peers, s->peers, sizeof s->peers) == 0);
    assert(memcmp(before.retired, s->retired, sizeof s->retired) == 0 && before.retired_count == s->retired_count);
    return r;
}

/* A STATE of player id (a session of its own, own_id = id) sealed with the instance inst, carrying that session's echo. */
static struct w3c_packet state_of(const struct w3c_session *sender, const uint8_t inst[W3C_INSTANCE_SIZE], uint64_t counter)
{
    struct w3c_packet p = gen_pkt(W3C_STATE, sender->own_id, 0, 1);
    session_echo(sender, p.state.echo);
    w3c_seal(&p, &keys, inst, counter);
    return p;
}

/* session_start and one JOIN with seq 0 sent, so ACK/REJECT with seq 0 answer it */
static void start(struct w3c_session *s, uint32_t now)
{
    session_start(s, &keys, now);
    session_join_sent(s, 0);
}

static void joined(struct w3c_session *s)
{
    start(s, 0);
    struct w3c_packet ack = pkt(W3C_JOIN_ACK, 2, 0);
    feed(s, ack, 0);
    assert(s->status == W3C_JOINED && s->own_id == 2 && s->token == ack.token);
}

int main(void)
{
    struct w3c_session s;
    w3c_derive_keys(&keys, 42);
    w3c_derive_keys(&other_keys, 43);

    /* ids outside 1..5 are ignored, incl. an ACK */
    start(&s, 0);
    feed(&s, pkt(W3C_JOIN_ACK, 0, 0), 0);
    feed(&s, pkt(W3C_JOIN_ACK, 6, 0), 0);
    assert(s.status == W3C_JOINING);
    feed(&s, pkt(W3C_JOIN_ACK, 2, 0), 0);
    assert(s.status == W3C_JOINED && s.own_id == 2);
    feed(&s, pkt(W3C_STATE, 0, 1), 0);
    feed(&s, pkt(W3C_STATE, 6, 1), 0);
    feed(&s, pkt(W3C_STATE, 255, 1), 0);
    for (int i = 0; i <= W3C_MAX_PLAYERS; i++)
        assert(!s.peers[i].present);

    /* own STATE ignored; another session ignored */
    feed(&s, pkt(W3C_STATE, 2, 1), 0);
    assert(!s.peers[2].present);
    struct w3c_packet other = pkt(W3C_STATE, 3, 1);
    other.session = SESSION + 1;
    feed(&s, other, 0);
    assert(!s.peers[3].present);

    /* counter: 64 bits, only its low 32 are the seq; lower and equal dropped */
    struct w3c_packet st = pkt(W3C_STATE, 3, 0);
    st.state.x = 1.0f;
    feed_counter(&s, st, 0xFFFFFFF0u, 100);
    assert(s.peers[3].present && s.peers[3].last_seq == 0xFFFFFFF0u && s.peers[3].last_state.state.x == 1.0f);
    st.state.x = 2.0f;
    feed_counter(&s, st, 0x100000005ull, 200); /* the seq wraps: still newer */
    assert(s.peers[3].last_seq == 5 && s.peers[3].last_state.state.x == 2.0f);
    st.state.x = 3.0f;
    feed_counter(&s, st, 0xFFFFFFF1u, 300);
    assert(s.peers[3].last_seq == 5 && s.peers[3].last_state.state.x == 2.0f);
    feed_counter(&s, st, 0x100000005ull, 300);
    assert(s.peers[3].last_state.state.x == 2.0f);
    assert(s.peers[3].last_heard_ms == 200); /* dropped packets do not refresh the alive timer */

    /* a newer membership generation restarts seq tracking at once; an older generation is dropped */
    st.seq = 1;
    st.gen = 1;
    feed(&s, st, 300);
    assert(s.peers[3].last_seq == 1 && s.peers[3].gen == 1);
    st.seq = 9;
    st.gen = 0;
    feed(&s, st, 300);
    assert(s.peers[3].last_seq == 1);

    /* LEAVE clears the peer; a STATE of that generation reordered behind it does not bring it back; a new generation
     * (the next occupant of the id) is accepted at once */
    feed(&s, gen_pkt(W3C_LEAVE, 3, 9, 1), 5000);
    assert(!s.peers[3].present && s.peers[3].last_seq == 0);
    feed(&s, gen_pkt(W3C_STATE, 3, 99, 1), 5001);
    assert(!s.peers[3].present);
    feed(&s, gen_pkt(W3C_STATE, 3, 1, 2), 5001);
    assert(s.peers[3].present && s.peers[3].gen == 2);

    /* a late LEAVE of the previous occupant does not remove the new one; a LEAVE of the current one does */
    feed(&s, gen_pkt(W3C_LEAVE, 3, 10, 1), 5002);
    assert(s.peers[3].present);
    feed(&s, gen_pkt(W3C_LEAVE, 3, 10, 2), 5003);
    assert(!s.peers[3].present);

    /* a LEAVE that overtakes the first STATE of its generation still blocks that generation */
    feed(&s, gen_pkt(W3C_LEAVE, 4, 1, 7), 5004);
    feed(&s, gen_pkt(W3C_STATE, 4, 1, 7), 5005);
    assert(!s.peers[4].present);
    feed(&s, gen_pkt(W3C_LEAVE, 4, 1, 6), 5005); /* an older LEAVE does not lower the mark */
    feed(&s, gen_pkt(W3C_STATE, 4, 2, 7), 5006);
    assert(!s.peers[4].present && s.peers[4].left_gen == 7);

    /* generations compare wrap-safe */
    feed(&s, gen_pkt(W3C_STATE, 5, 1, UINT32_MAX), 5007);
    feed(&s, gen_pkt(W3C_STATE, 5, 1, 0), 5008);
    assert(s.peers[5].gen == 0);
    feed(&s, gen_pkt(W3C_STATE, 5, 2, UINT32_MAX), 5009);
    assert(s.peers[5].gen == 0 && s.peers[5].last_seq == 1);

    /* REJECT sets the status */
    start(&s, 0);
    struct w3c_packet rej = pkt(W3C_JOIN_REJECT, 0, 0);
    rej.reason = W3C_REJECT_VERSION;
    feed(&s, rej, 0);
    assert(s.status == W3C_REJECTED_VERSION);
    start(&s, 0);
    rej.reason = W3C_REJECT_FULL;
    feed(&s, rej, 0);
    assert(s.status == W3C_REJECTED_FULL);

    /* STATE before the ACK is ignored; a REJECT after joining is ignored */
    start(&s, 0);
    feed(&s, pkt(W3C_STATE, 3, 1), 0);
    assert(!s.peers[3].present);
    joined(&s);
    feed(&s, rej, 0);
    assert(s.status == W3C_JOINED);

    /* a peer whose LEAVE was lost expires after the timeout; our own id is never a peer */
    joined(&s);
    feed(&s, pkt(W3C_STATE, 3, 1), 1000);
    assert(session_peer_alive(&s, 3, 1000));
    assert(session_peer_alive(&s, 3, 1000 + W3C_PEER_TIMEOUT_MS));
    assert(!session_peer_alive(&s, 3, 1001 + W3C_PEER_TIMEOUT_MS));
    assert(!session_peer_alive(&s, 2, 1000) && !session_peer_alive(&s, 0, 1000) && !session_peer_alive(&s, 6, 1000));
    feed(&s, pkt(W3C_STATE, 3, 2), 1001 + W3C_PEER_TIMEOUT_MS);
    assert(session_peer_alive(&s, 3, 1001 + W3C_PEER_TIMEOUT_MS));

    /* membership outlasts STATE silence (a menu) and ends with the LEAVE only; our own id and a bad id are no members */
    joined(&s);
    feed(&s, pkt(W3C_STATE, 3, 1), 1000);
    assert(session_peer_member(&s, 3));
    assert(!session_peer_alive(&s, 3, 1001 + W3C_PEER_TIMEOUT_MS) && session_peer_member(&s, 3));
    assert(!session_peer_member(&s, 2) && !session_peer_member(&s, 0) && !session_peer_member(&s, 6));
    feed(&s, gen_pkt(W3C_LEAVE, 3, 1, 1), 40000);
    assert(!session_peer_member(&s, 3));
    feed(&s, gen_pkt(W3C_STATE, 3, 1, 2), 41000);
    assert(session_peer_member(&s, 3));
    s.status = W3C_JOINING; /* not joined (after our own leave or a re-join) */
    assert(!session_peer_member(&s, 3));

    /* both timeouts are wrap-safe across the 32-bit millisecond clock */
    joined(&s);
    feed(&s, pkt(W3C_STATE, 3, 1), UINT32_MAX - 100);
    assert(session_peer_alive(&s, 3, 100));
    assert(!session_peer_alive(&s, 3, W3C_PEER_TIMEOUT_MS));

    /* JOINING past the deadline is UNREACHABLE (exactly the deadline is not); an ACK or REJECT still applies */
    start(&s, 1000);
    session_tick(&s, 1000 + W3C_JOIN_DEADLINE_MS);
    assert(s.status == W3C_JOINING);
    session_tick(&s, 1001 + W3C_JOIN_DEADLINE_MS);
    assert(s.status == W3C_UNREACHABLE);
    session_tick(&s, 100000);
    assert(s.status == W3C_UNREACHABLE);
    feed(&s, pkt(W3C_JOIN_ACK, 4, 0), 100000);
    assert(s.status == W3C_JOINED && s.own_id == 4);
    start(&s, 0);
    session_tick(&s, W3C_JOIN_DEADLINE_MS + 1);
    rej.reason = W3C_REJECT_VERSION;
    feed(&s, rej, W3C_JOIN_DEADLINE_MS + 1);
    assert(s.status == W3C_REJECTED_VERSION);
    session_tick(&s, W3C_JOIN_DEADLINE_MS + 1 + W3C_VERSION_DEADLINE_MS); /* JOINs go on every 30 s; each REJECT */
    assert(s.status == W3C_REJECTED_VERSION);                                /* restarts the deadline */
    feed(&s, rej, W3C_JOIN_DEADLINE_MS + 1 + W3C_VERSION_DEADLINE_MS);
    session_tick(&s, W3C_JOIN_DEADLINE_MS + 1 + 2 * W3C_VERSION_DEADLINE_MS);
    assert(s.status == W3C_REJECTED_VERSION);
    session_tick(&s, W3C_JOIN_DEADLINE_MS + 2 + 2 * W3C_VERSION_DEADLINE_MS); /* then silence: the relay is gone */
    assert(s.status == W3C_UNREACHABLE);

    /* JOINED: PONGs for our id keep it; without them for longer than the timeout it re-joins with peers cleared */
    joined(&s);
    feed(&s, gen_pkt(W3C_STATE, 3, 1, 5), 1000);
    session_ping_sent(&s, 0, 3999);
    struct w3c_packet keep = pkt(W3C_PONG, 2, 0);
    keep.member_gen[2] = 5; /* peer 3 is listed with its generation */
    feed(&s, keep, 4000);
    assert(s.rtt_ms == 1); /* T245: the answered PING's round trip */
    session_ping_sent(&s, 1, 7999);
    feed(&s, pkt(W3C_PONG, 3, 1), 8000); /* another player's id does not count, though the PING is open */
    assert(s.since_ms == 4000);
    session_tick(&s, 4000 + W3C_PONG_TIMEOUT_MS);
    assert(s.status == W3C_JOINED);
    session_tick(&s, 4001 + W3C_PONG_TIMEOUT_MS);
    assert(s.status == W3C_JOINING && s.own_id == 0 && !s.peers[3].present);
    session_join_sent(&s, 0);
    session_tick(&s, 4001 + W3C_PONG_TIMEOUT_MS + W3C_JOIN_DEADLINE_MS); /* the new deadline starts at the re-join */
    assert(s.status == W3C_JOINING);
    feed(&s, pkt(W3C_JOIN_ACK, 1, 0), 20000);
    assert(s.status == W3C_JOINED && s.own_id == 1);
    session_tick(&s, 20000 + W3C_PONG_TIMEOUT_MS); /* the ACK starts the PONG timer */
    assert(s.status == W3C_JOINED);

    /* REJECT full is not final: JOINs go on and a later ACK joins (also on a re-join, where our old address may hold
     * a slot until it times out); after REJECT version the JOINs go on too (every 30 s) and a later JOIN's ACK joins */
    joined(&s);
    session_tick(&s, W3C_PONG_TIMEOUT_MS + 1);
    session_join_sent(&s, 0);
    rej.reason = W3C_REJECT_FULL;
    feed(&s, rej, W3C_PONG_TIMEOUT_MS + 2);
    assert(s.status == W3C_REJECTED_FULL);
    {
        const uint32_t t0 = W3C_PONG_TIMEOUT_MS + 2; /* the first REJECT full */
        session_tick(&s, t0 + W3C_FULL_DEADLINE_MS); /* three lost attempts at 5 s still read as full */
        assert(s.status == W3C_REJECTED_FULL);
        session_join_sent(&s, 1);
        feed(&s, rej, t0 + W3C_FULL_DEADLINE_MS); /* each REJECT full restarts the deadline */
        session_tick(&s, t0 + 2 * W3C_FULL_DEADLINE_MS);
        assert(s.status == W3C_REJECTED_FULL);
        session_tick(&s, t0 + 2 * W3C_FULL_DEADLINE_MS + 1); /* then silence: the relay is gone */
        assert(s.status == W3C_UNREACHABLE);
        feed(&s, rej, t0 + 3 * W3C_FULL_DEADLINE_MS);
        assert(s.status == W3C_REJECTED_FULL);
        /* a slot frees: the next JOIN's handshake runs while full and the ACK echoing its JOIN_COOKIE joins; a REJECT
         * full (maybe a late one) does not close the open handshake */
        uint32_t ck;
        feed(&s, pkt(W3C_CHALLENGE, 0, 0xC0C0u), t0 + 3 * W3C_FULL_DEADLINE_MS);
        assert(session_take_cookie(&s, &ck) && ck == 0xC0C0u);
        session_join_sent(&s, 2);
        feed(&s, pkt(W3C_CHALLENGE, 0, 0xC0C1u), t0 + 3 * W3C_FULL_DEADLINE_MS);
        assert(session_take_cookie(&s, &ck) && ck == 0xC0C1u);
        session_cookie_sent(&s, 3);
        struct w3c_packet reack = pkt(W3C_JOIN_ACK, 3, 3);
        reack.token = 0x5EC0DD0000000001ull; /* a new membership: its token replaces the old one */
        feed(&s, reack, t0 + 3 * W3C_FULL_DEADLINE_MS + 1);
        assert(s.status == W3C_JOINED && s.own_id == 3 && s.token == reack.token);
        feed(&s, pkt(W3C_CHALLENGE, 0, 0xC0C2u), t0 + 3 * W3C_FULL_DEADLINE_MS + 2);
        assert(!session_take_cookie(&s, &ck));
    }
    start(&s, 0); /* a first join: full, then version */
    rej.seq = 0;
    rej.reason = W3C_REJECT_FULL;
    feed(&s, rej, 1);
    assert(s.status == W3C_REJECTED_FULL);
    session_join_sent(&s, 1); /* a JOIN whose CHALLENGE is still open when its REJECT version arrives */
    rej.seq = 1;
    rej.reason = W3C_REJECT_VERSION;
    feed(&s, rej, 2);
    assert(s.status == W3C_REJECTED_VERSION);
    feed(&s, pkt(W3C_CHALLENGE, 0, 0xC0C3u), 3);
    uint32_t ck2;
    assert(!session_take_cookie(&s, &ck2)); /* no JOIN_COOKIE for the rejected JOIN */
    feed(&s, pkt(W3C_JOIN_ACK, 2, 2), 3); /* seq 2: no JOIN of ours had it */
    assert(s.status == W3C_REJECTED_VERSION);
    session_join_sent(&s, 2); /* the next JOIN (the relay was updated): its handshake runs and its ACK joins */
    rej.seq = 1;
    feed(&s, rej, 30002); /* a late REJECT version of the older JOIN leaves the new handshake open */
    feed(&s, pkt(W3C_CHALLENGE, 0, 0xC0C5u), 30003);
    assert(session_take_cookie(&s, &ck2) && ck2 == 0xC0C5u);
    session_cookie_sent(&s, 3);
    feed(&s, pkt(W3C_JOIN_ACK, 2, 3), 30004);
    assert(s.status == W3C_JOINED && s.own_id == 2);
    /* an ACK with a player id out of range is dropped and leaves the handshake open */
    start(&s, 0);
    feed(&s, pkt(W3C_JOIN_ACK, 9, 0), 1);
    feed(&s, pkt(W3C_CHALLENGE, 0, 0xC0C4u), 1);
    assert(s.status == W3C_JOINING && session_take_cookie(&s, &ck2) && ck2 == 0xC0C4u);

    /* PONG timer is wrap-safe */
    start(&s, UINT32_MAX - 10);
    feed(&s, pkt(W3C_JOIN_ACK, 2, 0), UINT32_MAX - 10);
    session_tick(&s, W3C_PONG_TIMEOUT_MS - 11);
    assert(s.status == W3C_JOINED);
    session_tick(&s, W3C_PONG_TIMEOUT_MS - 10);
    assert(s.status == W3C_JOINING);

    /* replies must answer a JOIN of the current attempt: a reply to the attempt before a re-join, to a JOIN not sent
     * yet, or before any JOIN, is ignored */
    session_start(&s, &keys, 0);
    feed(&s, pkt(W3C_JOIN_ACK, 2, 0), 0);
    assert(s.status == W3C_JOINING);
    session_join_sent(&s, 100);
    session_join_sent(&s, 101);
    feed(&s, pkt(W3C_JOIN_ACK, 2, 99), 1);
    feed(&s, pkt(W3C_JOIN_ACK, 2, 102), 1);
    rej = pkt(W3C_JOIN_REJECT, 0, 99);
    rej.reason = W3C_REJECT_VERSION;
    feed(&s, rej, 1);
    assert(s.status == W3C_JOINING);
    feed(&s, pkt(W3C_JOIN_ACK, 2, 100), 1); /* an earlier JOIN of this attempt counts */
    assert(s.status == W3C_JOINED);
    session_tick(&s, 2 + W3C_PONG_TIMEOUT_MS); /* re-join: JOINs 100-101 belong to the old attempt */
    session_join_sent(&s, 200);
    feed(&s, pkt(W3C_JOIN_ACK, 4, 101), 3 + W3C_PONG_TIMEOUT_MS);
    assert(s.status == W3C_JOINING);
    feed(&s, pkt(W3C_JOIN_ACK, 4, 200), 3 + W3C_PONG_TIMEOUT_MS);
    assert(s.status == W3C_JOINED && s.own_id == 4);
    session_start(&s, &keys, 0); /* JOIN seqs wrap */
    session_join_sent(&s, UINT32_MAX);
    session_join_sent(&s, 1);
    feed(&s, pkt(W3C_JOIN_ACK, 2, 0), 0);
    assert(s.status == W3C_JOINED);

    /* a PONG listing another generation (0 = none, or a new occupant) for a peer that was last heard before the PING it
     * answers ends the membership (its LEAVE was lost) with the left mark of a LEAVE: a delayed STATE of that generation
     * does not bind, a newer one does. A peer heard at or after the PING stays (the PONG may predate its STATE), and so does one listed with its own generation, however quiet. */
    {
        struct w3c_packet pong = pkt(W3C_PONG, 2, 10);
        joined(&s);
        feed(&s, gen_pkt(W3C_STATE, 3, 1, 5), 1000);
        session_ping_sent(&s, 9, 2000);
        pong.seq = 12; /* no such PING */
        feed(&s, pong, 2100);
        assert(session_peer_member(&s, 3));
        pong.seq = 9;
        feed(&s, gen_pkt(W3C_STATE, 3, 2, 5), 2000); /* heard in the PING's own ms: the STATE may be newer than the PONG */
        feed(&s, pong, 2001);
        assert(session_peer_member(&s, 3) && s.since_ms == 2001);
        session_ping_sent(&s, 9, 2000);
        /* (b) gen 0, but heard after the PING was sent: the PONG is older than its news */
        feed(&s, gen_pkt(W3C_STATE, 3, 3, 5), 2050);
        feed(&s, pong, 2100);
        assert(session_peer_member(&s, 3) && s.since_ms == 2100);
        session_ping_sent(&s, 10, 61000); /* (c) its own generation, quiet for 60 s, a fresh PING */
        pong.seq = 10;
        pong.member_gen[2] = 5;
        feed(&s, pong, 61001);
        assert(s.since_ms == 61001 && session_peer_member(&s, 3));
        session_ping_sent(&s, 11, 62000); /* (d) a new occupant's generation */
        pong.seq = 11;
        pong.member_gen[2] = 6;
        feed(&s, pong, 62001);
        assert(!session_peer_member(&s, 3) && s.peers[3].left && s.peers[3].left_gen == 5);
        feed(&s, gen_pkt(W3C_STATE, 3, 4, 5), 62002); /* a delayed STATE of the departed generation */
        assert(!session_peer_member(&s, 3));
        feed(&s, gen_pkt(W3C_STATE, 3, 1, 6), 62003); /* (f) the new occupant binds */
        assert(session_peer_member(&s, 3));
        session_ping_sent(&s, 13, 70000); /* (a) gen 0, heard before the PING */
        pong.seq = 13;
        pong.member_gen[2] = 0;
        feed(&s, pong, 70001);
        assert(s.since_ms == 70001 && !session_peer_member(&s, 3) && s.peers[3].left);
        feed(&s, gen_pkt(W3C_STATE, 3, 2, 7), 70002);
        assert(session_peer_member(&s, 3));
    }

    /* a PONG counts only for a PING sent within the PONG timeout, and only once */
    joined(&s);
    session_ping_sent(&s, 10, 1000);
    feed(&s, pkt(W3C_PONG, 2, 11), 1500); /* no such PING */
    assert(s.since_ms == 0);
    feed(&s, pkt(W3C_PONG, 2, 10), 1500);
    assert(s.since_ms == 1500);
    feed(&s, pkt(W3C_PONG, 2, 10), 1600); /* duplicate */
    assert(s.since_ms == 1500);
    session_ping_sent(&s, 20, 2000);
    feed(&s, pkt(W3C_PONG, 2, 20), 2001 + W3C_PONG_TIMEOUT_MS); /* delayed past the timeout */
    assert(s.since_ms == 1500);
    for (uint32_t i = 0; i <= W3C_PINGS_TRACKED; i++) /* the ring forgets the oldest */
        session_ping_sent(&s, 30 + i, 3000 + i);
    feed(&s, pkt(W3C_PONG, 2, 30), 3100);
    assert(s.since_ms == 1500);
    feed(&s, pkt(W3C_PONG, 2, 31), 3100);
    assert(s.since_ms == 3100);

    /* a late PONG of an older PING after a newer one was answered does not refresh the timer */
    joined(&s);
    session_ping_sent(&s, 40, 1000);
    session_ping_sent(&s, 41, 2000);
    feed(&s, pkt(W3C_PONG, 2, 41), 2100);
    feed(&s, pkt(W3C_PONG, 2, 40), 2200);
    assert(s.since_ms == 2100);

    /* a re-join keeps the LEAVE marks: a STATE delayed past it does not revive a peer that left */
    joined(&s);
    feed(&s, gen_pkt(W3C_STATE, 3, 1, 5), 100);
    feed(&s, gen_pkt(W3C_LEAVE, 3, 2, 5), 200);
    session_tick(&s, 201 + W3C_PONG_TIMEOUT_MS);
    session_join_sent(&s, 0);
    feed(&s, pkt(W3C_JOIN_ACK, 2, 0), 300 + W3C_PONG_TIMEOUT_MS);
    feed(&s, gen_pkt(W3C_STATE, 3, 3, 5), 301 + W3C_PONG_TIMEOUT_MS);
    assert(s.status == W3C_JOINED && !s.peers[3].present);
    salt++; /* a new member of the slot, whose generation is the old one's again */
    feed(&s, gen_pkt(W3C_STATE, 3, 4, 5), 302 + W3C_PONG_TIMEOUT_MS + W3C_PEER_TIMEOUT_MS); /* the mark expired and
        * the old instance is silent past the peer timeout (its delayed STATE above counts): generations may go back */
    assert(s.peers[3].present);

    /* a peer silent past the peer timeout (its LEAVE lost) does not block a successor with an older-looking gen */
    joined(&s);
    feed(&s, gen_pkt(W3C_STATE, 4, 9, 5), 100);
    feed(&s, gen_pkt(W3C_STATE, 4, 1, 0x90000005u), 100 + W3C_PEER_TIMEOUT_MS); /* 2^31 + 2^28 ahead: compares older */
    assert(s.peers[4].gen == 5);
    feed(&s, gen_pkt(W3C_STATE, 4, 1, 0x90000005u), 101 + W3C_PEER_TIMEOUT_MS);
    assert(s.peers[4].gen == 0x90000005u && s.peers[4].last_seq == 1);
    feed(&s, gen_pkt(W3C_STATE, 4, 1, 0x90000005u), 102 + 2 * W3C_PEER_TIMEOUT_MS); /* a timed-out peer's duplicate */
    assert(s.peers[4].last_heard_ms == 101 + W3C_PEER_TIMEOUT_MS);
    feed(&s, gen_pkt(W3C_LEAVE, 4, 2, 5), 102 + 2 * W3C_PEER_TIMEOUT_MS); /* a LEAVE no longer looks late */
    assert(!s.peers[4].present && s.peers[4].left_gen == 5);

    /* join handshake: one cookie per JOIN; none while joined or for another session; the ACK echoing a JOIN_COOKIE
     * joins; REJECT version echoing the JOIN applies */
    {
        uint32_t cookie = 0;
        start(&s, 0);
        assert(!session_take_cookie(&s, &cookie));
        struct w3c_packet ch = pkt(W3C_CHALLENGE, 0, 0xC0C0u);
        feed(&s, ch, 1);
        feed(&s, pkt(W3C_CHALLENGE, 0, 0xBAD), 1); /* a second CHALLENGE for the same JOIN */
        assert(session_take_cookie(&s, &cookie) && cookie == 0xC0C0u);
        assert(!session_take_cookie(&s, &cookie));
        feed(&s, pkt(W3C_CHALLENGE, 0, 0xBAD), 1); /* after the take, before the next JOIN */
        assert(!session_take_cookie(&s, &cookie));
        session_cookie_sent(&s, 1);
        feed(&s, pkt(W3C_JOIN_ACK, 2, 1), 2);
        assert(s.status == W3C_JOINED && s.own_id == 2);
        feed(&s, ch, 3); /* while joined */
        assert(!session_take_cookie(&s, &cookie));

        start(&s, 0);
        ch.session = SESSION + 1; /* another session */
        feed(&s, ch, 1);
        assert(!session_take_cookie(&s, &cookie));
        session_join_sent(&s, 5);
        ch.session = SESSION;
        feed(&s, ch, 3);
        assert(session_take_cookie(&s, &cookie));

        start(&s, 0);
        struct w3c_packet rej = pkt(W3C_JOIN_REJECT, 0, 0);
        rej.reason = W3C_REJECT_VERSION;
        feed(&s, rej, 1);
        assert(s.status == W3C_REJECTED_VERSION);
    }

    /* a STATE, LEAVE or PONG with another token than ours is dropped; while joining (our token still 0) a token-0
     * STATE, LEAVE or PONG changes nothing either */
    {
        start(&s, 5);
        struct w3c_packet z = gen_pkt(W3C_STATE, 3, 1, 7);
        z.token = 0;
        feed(&s, z, 6);
        z.type = W3C_LEAVE;
        feed(&s, z, 6);
        session_ping_sent(&s, 9, 6);
        z = pkt(W3C_PONG, 2, 9);
        z.token = 0;
        feed(&s, z, 7);
        assert(s.status == W3C_JOINING && !s.peers[3].present && !s.peers[3].left && s.since_ms == 5);

        joined(&s);
        struct w3c_packet st = gen_pkt(W3C_STATE, 3, 1, 7);
        st.token = TOKEN ^ 1;
        feed(&s, st, 10);
        assert(!s.peers[3].present);
        st.token = TOKEN;
        feed(&s, st, 10);
        assert(s.peers[3].present);
        struct w3c_packet lv = gen_pkt(W3C_LEAVE, 3, 2, 7);
        lv.token = 0;
        feed(&s, lv, 11);
        assert(s.peers[3].present);
        session_ping_sent(&s, 50, 1000);
        struct w3c_packet pong = pkt(W3C_PONG, 2, 50);
        pong.member_gen[2] = 7; /* peer 3 stays listed */
        pong.token = TOKEN + 1;
        feed(&s, pong, 1001);
        assert(s.since_ms == 0);
        pong.token = TOKEN;
        feed(&s, pong, 1001);
        assert(s.since_ms == 1001);
    }

    /* LOOK: only for the membership whose STATEs were accepted, complete once every slot arrived, changes counted,
     * cleared for a new membership and by its LEAVE; a wrong token is dropped */
    {
        joined(&s);
        struct w3c_packet lk = gen_pkt(W3C_LOOK, 3, 1, 7);
        strcpy(lk.look.name, "Starting Armor");
        feed(&s, lk, 1);
        assert(s.peers[3].look_seen == 0); /* no STATE yet */
        feed(&s, gen_pkt(W3C_STATE, 3, 1, 7), 1);
        for (int slot = 0; slot < W3C_LOOK_SLOTS - 1; slot++) {
            lk.look.slot = (uint8_t)slot;
            lk.seq++;
            feed(&s, lk, 2);
            assert(session_peer_look(&s, 3, 2) == 0); /* incomplete */
        }
        lk.look.slot = W3C_LOOK_SLOTS - 1;
        lk.look.name[0] = '\0'; /* an empty slot counts as arrived */
        lk.seq++;
        feed(&s, lk, 2);
        int v = session_peer_look(&s, 3, 2);
        assert(v != 0);
        lk.seq++;
        feed(&s, lk, 3); /* the same again: no change */
        assert(session_peer_look(&s, 3, 3) == v);
        strcpy(lk.look.name, "scabbard_silver_1_01");
        lk.seq++;
        feed(&s, lk, 3);
        assert(session_peer_look(&s, 3, 3) != v && strcmp(s.peers[3].look[W3C_LOOK_SLOTS - 1], "scabbard_silver_1_01") == 0);
        v = session_peer_look(&s, 3, 3);
        strcpy(lk.look.name, "scabbard_silver_2_01"); /* every change, not every second one */
        lk.seq++;
        feed(&s, lk, 3);
        assert(session_peer_look(&s, 3, 3) != v);
        v = session_peer_look(&s, 3, 3);
        lk.token = TOKEN + 1;
        strcpy(lk.look.name, "x");
        lk.seq++;
        feed(&s, lk, 3);
        assert(session_peer_look(&s, 3, 3) == v); /* another token */
        lk.token = TOKEN;
        lk.gen = 6;
        lk.seq++;
        feed(&s, lk, 3);
        assert(session_peer_look(&s, 3, 3) == v); /* an older membership */
        assert(session_peer_look(&s, 3, 3 + W3C_PEER_TIMEOUT_MS + 1) == 0); /* timed out */
        feed(&s, gen_pkt(W3C_STATE, 3, 2, 8), 4); /* a new membership in the slot */
        assert(s.peers[3].look_seen == 0 && s.peers[3].look[0][0] == '\0' && session_peer_look(&s, 3, 4) == 0);
        uint32_t changes = s.peers[3].look_changes;
        feed(&s, gen_pkt(W3C_LEAVE, 3, 3, 8), 5);
        assert(s.peers[3].look_changes == changes); /* the next occupant counts on, so its versions are new */
        assert(session_peer_look(&s, 2, 5) == 0 && session_peer_look(&s, 9, 5) == 0); /* ourselves, out of range */
        session_tick(&s, s.since_ms + W3C_PONG_TIMEOUT_MS + 1); /* the re-join after a lost relay keeps the count too */
        assert(s.status == W3C_JOINING && s.peers[3].look_changes == changes);
    }

    /* MOBS: never binds an instance, latest wins per slot, only for the accepted membership, cleared by a LEAVE */
    {
        joined(&s);
        struct w3c_mobs seen;
        struct w3c_packet mb = gen_pkt(W3C_MOBS, 3, 1, 7);
        mb.mobs.encounter = 0xF0000001u;
        mb.mobs.slot = 2;
        mb.mobs.count = 1;
        mb.mobs.rec[0].id = 5;
        mb.mobs.rec[0].template = 1;
        mb.mobs.rec[0].hp = 255;
        mb.mobs.rec[0].x = 1.0f;
        struct w3c_packet sealed = mb;
        seal_as(&sealed, &keys, 1);
        assert(feed_dropped(&s, sealed, 1) == 0); /* no STATE yet, so no bound instance: a MOBS never binds */
        assert(!s.peers[3].chan.bound && !s.peers[3].present && session_peer_mobs(&s, 3, 2, 1, &seen) == 0);
        feed(&s, gen_pkt(W3C_STATE, 3, 1, 7), 1); /* binds (it echoes us) */
        assert(s.peers[3].present && session_peer_mobs(&s, 3, 2, 1, &seen) == 0);
        mb.seq = 2;
        feed(&s, mb, 2);
        int v = session_peer_mobs(&s, 3, 2, 2, &seen);
        assert(v != 0 && seen.encounter == 0xF0000001u && seen.count == 1 && seen.rec[0].id == 5 && seen.rec[0].x == 1.0f);
        assert(session_peer_mobs(&s, 3, 1, 2, &seen) == 0 && session_peer_mobs(&s, 3, W3C_MOB_SLOTS, 2, &seen) == 0);
        mb.seq = 3; /* latest wins: another position, the same slot */
        mb.mobs.rec[0].x = 9.0f;
        feed(&s, mb, 3);
        int v2 = session_peer_mobs(&s, 3, 2, 3, &seen);
        assert(v2 != v && seen.rec[0].x == 9.0f);
        feed(&s, mb, 3); /* a replay of the same counter is dropped */
        assert(session_peer_mobs(&s, 3, 2, 3, &seen) == v2);
        mb.seq = 4; /* another slot does not touch it */
        mb.mobs.slot = 0;
        mb.mobs.encounter = 0xF0000002u;
        feed(&s, mb, 4);
        assert(session_peer_mobs(&s, 3, 0, 4, &seen) != 0 && seen.encounter == 0xF0000002u);
        assert(session_peer_mobs(&s, 3, 2, 4, &seen) == v2 && seen.encounter == 0xF0000001u);
        feed(&s, gen_pkt(W3C_STATE, 3, 20, 7), 5); /* the MOBS counter is its own: below the STATE counter, above its last */
        mb.seq = 5;
        mb.mobs.rec[0].x = 2.0f;
        feed(&s, mb, 5);
        assert(session_peer_mobs(&s, 3, 0, 5, &seen) != 0 && seen.rec[0].x == 2.0f);
        /* a replayed MOBS counter is not */
        struct w3c_packet replay = mb;
        seal_as(&replay, &keys, 5);
        assert(feed_dropped(&s, replay, 5) == 0);
        mb.seq = 6;
        mb.mobs.rec[0].x = -5.0f;
        struct w3c_packet bad = mb; /* a bad MAC is reported as an auth failure, as for a STATE */
        seal_as(&bad, &keys, 6);
        bad.sealed[w3c_sealed_size(W3C_MOBS) - 1] ^= 1;
        assert(feed_dropped(&s, bad, 5) == 3);
        assert(session_peer_mobs(&s, 3, 0, 5, &seen) != 0 && seen.rec[0].x == 2.0f);
        struct w3c_packet old = mb; /* the member of generation 7 sending a MOBS that says generation 6 */
        uint8_t inst[W3C_INSTANCE_SIZE] = {3, 0, 0, 0, 0, salt};
        w3c_put_u32(inst + 1, 7);
        old.gen = 6;
        w3c_seal(&old, &keys, inst, 6);
        session_on_packet(&s, &old, 5); /* authentic, so its counter is spent; on_mobs must still refuse it */
        assert(session_peer_mobs(&s, 3, 0, 5, &seen) != 0 && seen.rec[0].x == 2.0f);
        mb.token = TOKEN + 1; /* another token on a fresh counter: only the token check can refuse it */
        mb.seq = 7;
        mb.mobs.rec[0].x = 4.0f;
        feed(&s, mb, 5);
        assert(session_peer_mobs(&s, 3, 0, 5, &seen) != 0 && seen.rec[0].x == 2.0f);
        mb.token = TOKEN; /* the same counter with our token: it was not spent */
        feed(&s, mb, 5);
        assert(session_peer_mobs(&s, 3, 0, 5, &seen) != 0 && seen.rec[0].x == 4.0f);
        assert(session_peer_mobs(&s, 2, 2, 5, &seen) == 0); /* ourselves */
        feed(&s, gen_pkt(W3C_LEAVE, 3, 6, 7), 6);
        assert(session_peer_mobs(&s, 3, 2, 6, &seen) == 0 && session_peer_mobs(&s, 3, 0, 6, &seen) == 0);
        mb.seq = 8; /* a fresh counter: after the LEAVE the left generation is dropped */
        feed(&s, mb, 7);
        assert(session_peer_mobs(&s, 3, 2, 7, &seen) == 0 && session_peer_mobs(&s, 3, 0, 7, &seen) == 0);
        feed(&s, gen_pkt(W3C_STATE, 3, 7, 8), 8); /* a new membership starts without the old mobs */
        assert(session_peer_mobs(&s, 3, 2, 8, &seen) == 0);
    }

    /* VOICE: never binds an instance, older counters dropped, a ring of W3C_VOICE_RING frames (the oldest goes), cleared on a member change */
    {
        joined(&s);
        struct w3c_voice_frame f;
        struct w3c_packet v = gen_pkt(W3C_VOICE, 3, 1, 7);
        v.voice.seq = 100;
        v.voice.len = 3;
        memcpy(v.voice.data, "abc", 3);
        struct w3c_packet sealed = v;
        seal_as(&sealed, &keys, 1);
        assert(feed_dropped(&s, sealed, 1) == 0); /* no STATE yet, so no bound instance: a VOICE never binds */
        assert(!s.peers[3].chan.bound && session_voice_take(&s, 3, &f) == 0);
        feed(&s, gen_pkt(W3C_STATE, 3, 1, 7), 1); /* binds (it echoes us) */
        assert(session_voice_take(&s, 3, &f) == 0);
        uint32_t changes = session_voice_member_changes(&s, 3);
        v.seq = 5;
        feed(&s, v, 2);
        feed(&s, v, 2); /* the same counter again: dropped */
        v.seq = 4; /* reordered: dropped */
        v.voice.seq = 99;
        feed(&s, v, 2);
        assert(session_voice_take(&s, 3, &f) == 1 && f.seq == 100 && f.len == 3 && memcmp(f.data, "abc", 3) == 0);
        assert(session_voice_take(&s, 3, &f) == 0 && session_voice_take(&s, 2, &f) == 0 && session_voice_take(&s, 0, &f) == 0);
        for (int i = 0; i < W3C_VOICE_RING + 3; i++) { /* 3 more than fit: the 3 oldest go */
            v.seq = 10 + (uint32_t)i;
            v.voice.seq = (uint16_t)(200 + i);
            feed(&s, v, 3);
        }
        for (int i = 3; i < W3C_VOICE_RING + 3; i++)
            assert(session_voice_take(&s, 3, &f) == 1 && f.seq == 200 + i);
        assert(session_voice_take(&s, 3, &f) == 0);
        v.seq = 30;
        feed(&s, v, 4);
        assert(session_voice_member_changes(&s, 3) == changes);
        feed(&s, gen_pkt(W3C_STATE, 3, 2, 8), 5); /* a new membership in the slot: its ring starts empty */
        assert(session_voice_take(&s, 3, &f) == 0 && session_voice_member_changes(&s, 3) != changes);
        changes = session_voice_member_changes(&s, 3);
        v.gen = 8;
        v.seq = 31;
        feed(&s, v, 6);
        feed(&s, gen_pkt(W3C_LEAVE, 3, 9, 8), 7); /* a LEAVE ends it too */
        assert(session_voice_take(&s, 3, &f) == 0 && session_voice_member_changes(&s, 3) != changes);
    }

    /* a slot not refreshed for W3C_MOBS_MAX_AGE_MS is gone while the STATEs keep coming */
    {
        joined(&s);
        struct w3c_mobs seen;
        struct w3c_packet mb = gen_pkt(W3C_MOBS, 3, 1, 7);
        mb.mobs.encounter = 0xF0000001u;
        mb.mobs.slot = 1;
        mb.mobs.count = 1;
        mb.mobs.rec[0].id = 5;
        mb.mobs.rec[0].template = 1;
        feed(&s, gen_pkt(W3C_STATE, 3, 1, 7), 1);
        feed(&s, mb, 100);
        assert(session_peer_mobs(&s, 3, 1, 100 + W3C_MOBS_MAX_AGE_MS, &seen) != 0);
        feed(&s, gen_pkt(W3C_STATE, 3, 2, 7), 600);
        feed(&s, gen_pkt(W3C_STATE, 3, 3, 7), 1101);
        assert(session_peer_mobs(&s, 3, 1, 1101, &seen) == 0);
    }

    /* sealed STATE and LOOK (docs/protocol-security.md, section 4): nothing changes before a good MAC */
    {
        joined(&s);
        struct w3c_packet a = gen_pkt(W3C_STATE, 3, 0, 7), sa;
        a.state.x = 1.0f;
        sa = a;
        seal_as(&sa, &keys, 10);
        session_on_packet(&s, &sa, 100);
        assert(s.peers[3].present && s.peers[3].last_seq == 10 && s.peers[3].chan.bound && s.peers[3].chan.counter[0] == 10);
        assert(feed_dropped(&s, sa, 101) == 0); /* a replay */
        struct w3c_packet next = a; /* counter 11, genuine */
        seal_as(&next, &keys, 11);
        int reported = 0;
        for (size_t i = 0; i < w3c_sealed_size(W3C_STATE); i++) { /* a bit flipped anywhere in the sealed part */
            struct w3c_packet t = next;
            t.sealed[i] ^= 1u << (i % 8);
            reported += feed_dropped(&s, t, 101);
        }
        assert(reported == 3); /* a bad MAC is reported, once for the player */
        struct w3c_packet forged = next; /* a forged counter of 2^64 - 1 */
        memset(forged.sealed + W3C_INSTANCE_SIZE, 0xFF, 8);
        feed_dropped(&s, forged, 101);
        session_on_packet(&s, &next, 102); /* the sender's next real packet still counts */
        assert(s.peers[3].last_seq == 11 && s.peers[3].chan.counter[0] == 11);

        struct w3c_packet wrong = a; /* sealed with another code's key: reported once per player, once a second */
        seal_as(&wrong, &other_keys, 12);
        assert(feed_dropped(&s, wrong, 200) == 0); /* player 3 was reported above */
        wrong.player = 4;
        seal_as(&wrong, &other_keys, 12);
        assert(feed_dropped(&s, wrong, 201) == 0); /* another player, but within a second */
        assert(feed_dropped(&s, wrong, 1300) == 4);
        assert(feed_dropped(&s, wrong, 1301) == 0);

        struct w3c_packet relabelled = gen_pkt(W3C_STATE, 1, 0, 7); /* sealed as player 1, the header says 5 */
        seal_as(&relabelled, &keys, 1);
        relabelled.player = 5;
        assert(feed_dropped(&s, relabelled, 2400) == 5 && !s.peers[5].chan.bound); /* the MAC fails: reported */

        struct w3c_packet other_slot = gen_pkt(W3C_STATE, 4, 0, 7); /* player 3's instance, sealed for player 4 */
        {
            uint8_t instance[W3C_INSTANCE_SIZE] = {3, 0, 0, 0, 0, salt};
            w3c_put_u32(instance + 1, 7);
            w3c_seal(&other_slot, &keys, instance, 50);
        }
        assert(feed_dropped(&s, other_slot, 301) == 0 && !s.peers[4].chan.bound);

        /* a counter is kept per type: a LOOK overtaken by a later STATE still counts, a lower one of its own type does not */
        struct w3c_packet lk = gen_pkt(W3C_LOOK, 3, 0, 7), slk;
        strcpy(lk.look.name, "x");
        slk = lk;
        seal_as(&slk, &keys, 5);
        session_on_packet(&s, &slk, 302);
        assert(s.peers[3].look_seen == 1 && s.peers[3].chan.counter[1] == 5);
        feed_dropped(&s, slk, 303);
        slk = lk;
        seal_as(&slk, &keys, 4);
        feed_dropped(&s, slk, 303);
        struct w3c_packet later = a;
        seal_as(&later, &keys, 30);
        session_on_packet(&s, &later, 304);
        slk = lk;
        lk.look.slot = 1;
        slk = lk;
        seal_as(&slk, &keys, 6);
        session_on_packet(&s, &slk, 305);
        assert(s.peers[3].look_seen == 3 && s.peers[3].chan.counter[0] == 30 && s.peers[3].chan.counter[1] == 6);
        struct w3c_packet lower = a; /* a STATE below the highest STATE counter, above the LOOK's */
        seal_as(&lower, &keys, 20);
        feed_dropped(&s, lower, 306);

        /* a LEAVE is not authenticated: it keeps the instance and its counters, so a spoofed one hides the member only
         * while its mark lasts (as in v8); a replay stays dropped */
        feed(&s, gen_pkt(W3C_LEAVE, 3, 1, 7), 400);
        assert(!s.peers[3].present && s.peers[3].chan.bound && s.peers[3].chan.counter[0] == 30);
        salt++; /* a delayed packet of an earlier occupant, never bound here: the heard instance keeps the slot */
        struct w3c_packet stale = gen_pkt(W3C_STATE, 3, 0, 6);
        seal_as(&stale, &keys, 5);
        salt--;
        assert(feed_dropped(&s, stale, 401) == 0);
        struct w3c_packet late = a;
        seal_as(&late, &keys, 30);
        assert(feed_dropped(&s, late, 401) == 0);
        seal_as(&late, &keys, 99);
        session_on_packet(&s, &late, 402);
        assert(!s.peers[3].present); /* the generation seen leaving, within the mark */
        seal_as(&late, &keys, 100);
        session_on_packet(&s, &late, 402 + W3C_LEAVE_MARK_MS + 1);
        assert(s.peers[3].present && s.peers[3].last_seq == 100);

        /* a late LEAVE of the previous occupant, after the next one's STATE took the slot, keeps the new instance */
        feed(&s, gen_pkt(W3C_STATE, 1, 1, 20), 20000);
        assert(s.peers[1].present && s.peers[1].gen == 20);
        feed(&s, gen_pkt(W3C_STATE, 1, 1, 21), 20001);
        uint8_t next_instance[W3C_INSTANCE_SIZE] = {1, 0, 0, 0, 0, salt};
        w3c_put_u32(next_instance + 1, 21);
        assert(memcmp(s.peers[1].chan.instance, next_instance, W3C_INSTANCE_SIZE) == 0);
        feed(&s, gen_pkt(W3C_LEAVE, 1, 2, 20), 20002);
        assert(s.peers[1].present && s.peers[1].gen == 21 && !is_retired(&s, next_instance));
        feed(&s, gen_pkt(W3C_STATE, 1, 2, 21), 20003);
        assert(s.peers[1].present && s.peers[1].gen == 21);

        /* a LOOK never binds: that of an instance the slot has not bound is dropped, an invalid STATE too */
        feed(&s, gen_pkt(W3C_STATE, 5, 1, 30), 21000);
        struct w3c_packet old_look = gen_pkt(W3C_LOOK, 5, 2, 30);
        strcpy(old_look.look.name, "old");
        feed(&s, old_look, 21000);
        assert(s.peers[5].look_seen == 1 && strcmp(s.peers[5].look[0], "old") == 0);
        struct w3c_packet bad_body = gen_pkt(W3C_STATE, 5, 0, 32); /* authentic, but its body is invalid */
        bad_body.state.speed = -1.0f;
        seal_as(&bad_body, &keys, 1);
        assert(feed_dropped(&s, bad_body, 21001) == 0);
        struct w3c_packet newest_look = gen_pkt(W3C_LOOK, 5, 1, 32);
        strcpy(newest_look.look.name, "z");
        seal_as(&newest_look, &keys, 1);
        assert(feed_dropped(&s, newest_look, 21001) == 0);
        assert(s.peers[5].present && s.peers[5].gen == 30 && s.peers[5].look_seen == 1);
        feed(&s, gen_pkt(W3C_STATE, 5, 2, 32), 21003);
        assert(s.peers[5].present && s.peers[5].gen == 32);

        /* a member who replaces another in a slot (its LEAVE lost) retires it; the list keeps the last W3C_RETIRED_INSTANCES */
        for (uint32_t g = 1; g <= W3C_RETIRED_INSTANCES + 2; g++)
            feed(&s, gen_pkt(W3C_STATE, 4, 1, 100 + g), 500);
        uint8_t first[W3C_INSTANCE_SIZE] = {4, 0, 0, 0, 0, salt}, second[W3C_INSTANCE_SIZE] = {4, 0, 0, 0, 0, salt};
        w3c_put_u32(first + 1, 101);
        w3c_put_u32(second + 1, 102);
        assert(!is_retired(&s, first) && is_retired(&s, second)); /* W3C_RETIRED_INSTANCES + 1 retired, the oldest forgotten */
    }

    /* a new instance binds only with our echo; the candidate is recorded either way and goes into our echo */
    {
        joined(&s);
        sent_echo = 0;
        struct w3c_packet st = gen_pkt(W3C_STATE, 3, 1, 5);
        feed(&s, st, 100);
        assert(!s.peers[3].present && !s.peers[3].chan.bound && s.peers[3].last_heard_ms == 0);
        assert(s.cand[3].prefix != 0 && s.cand[3].since_ms == 100);
        uint32_t echo[W3C_MAX_PLAYERS];
        session_echo(&s, echo);
        assert(echo[2] == s.cand[3].prefix && echo[1] == 0 && echo[0] == 0 && echo[3] == 0 && echo[4] == 0);
        sent_echo = 0x0BADF00Eu; /* an echo of someone else's instance */
        feed(&s, st, 101);
        assert(!s.peers[3].present);
        sent_echo = OWN_ECHO;
        echo_only = 4; /* our prefix in another player's slot (we are 2) */
        feed(&s, st, 101);
        assert(!s.peers[3].present);
        echo_only = 0;
        s.cand[2].prefix = 0x12345678u; /* our own slot is never echoed, whatever was recorded for it */
        session_echo(&s, echo);
        assert(echo[1] == 0);
        sent_echo = OWN_ECHO;
        st.seq = 6;
        feed(&s, st, 102);
        assert(s.peers[3].present && s.peers[3].chan.bound && s.peers[3].last_seq == 6);
        own_echo = 0; /* no instance of ours yet: not even a zero echo binds */
        sent_echo = 0;
        feed(&s, gen_pkt(W3C_STATE, 4, 1, 5), 103);
        assert(!s.peers[4].present && s.cand[4].prefix != 0);
        own_echo = sent_echo = OWN_ECHO;
    }

    /* a recording from before our instance (an older own echo) never binds, never displaces a heard member nor a silent
     * one; a LOOK of an instance that is not bound changes nothing; a bad MAC leaves the candidate alone */
    {
        joined(&s);
        feed(&s, gen_pkt(W3C_STATE, 3, 1, 5), 1000);
        assert(s.peers[3].present && s.peers[3].chan.bound);
        uint8_t member[W3C_INSTANCE_SIZE];
        memcpy(member, s.peers[3].chan.instance, sizeof member);
        sent_echo = 0x01D01D01u;
        salt++;
        struct w3c_packet replay = gen_pkt(W3C_STATE, 3, 1, 6);
        feed(&s, replay, 1100);
        assert(memcmp(s.peers[3].chan.instance, member, sizeof member) == 0);
        assert(s.peers[3].gen == 5 && s.peers[3].last_heard_ms == 1000 && s.peers[3].chan.counter[0] == 1);
        struct w3c_packet replay_look = gen_pkt(W3C_LOOK, 3, 1, 6);
        seal_as(&replay_look, &keys, 1);
        struct w3c_candidate cand[W3C_MAX_PLAYERS + 1];
        memcpy(cand, s.cand, sizeof cand);
        assert(feed_dropped(&s, replay_look, 1101) == 0 && memcmp(cand, s.cand, sizeof cand) == 0);
        struct w3c_packet forged = gen_pkt(W3C_STATE, 3, 1, 7);
        seal_as(&forged, &keys, 1);
        forged.sealed[W3C_NONCE_SIZE] ^= 1;
        assert(session_on_packet(&s, &forged, 1102) == 3 && memcmp(cand, s.cand, sizeof cand) == 0);
        replay = gen_pkt(W3C_STATE, 3, 1, 8); /* the member silent for more than 10 s: its slot is not free either */
        feed(&s, replay, 1000 + W3C_PEER_TIMEOUT_MS + 5000);
        salt--;
        assert(memcmp(s.peers[3].chan.instance, member, sizeof member) == 0 && s.peers[3].gen == 5);
        sent_echo = OWN_ECHO;
        feed(&s, gen_pkt(W3C_STATE, 3, 9, 5), 1000 + W3C_PEER_TIMEOUT_MS + 5001); /* the member itself returns */
        assert(s.peers[3].present && s.peers[3].last_seq == 9 && s.peers[3].last_heard_ms == 1000 + W3C_PEER_TIMEOUT_MS + 5001);
    }

    /* mutual start: both candidates are recorded without an echo, so each binds the other after one more STATE */
    {
        struct w3c_session a, b;
        start(&a, 0);
        feed(&a, pkt(W3C_JOIN_ACK, 2, 0), 0);
        start(&b, 0);
        feed(&b, pkt(W3C_JOIN_ACK, 3, 0), 0);
        uint8_t inst_a[W3C_INSTANCE_SIZE] = {0xA0, 1}, inst_b[W3C_INSTANCE_SIZE] = {0xB0, 2};
        a.own_echo = w3c_get_u32(inst_a);
        b.own_echo = w3c_get_u32(inst_b);
        struct w3c_packet p = state_of(&a, inst_a, 1); /* A's first: B has not heard of A, nothing binds yet */
        session_on_packet(&b, &p, 10);
        assert(!b.peers[2].present && b.cand[2].prefix == a.own_echo);
        p = state_of(&b, inst_b, 1); /* B's first already echoes A */
        session_on_packet(&a, &p, 20);
        assert(a.peers[3].present);
        p = state_of(&a, inst_a, 2); /* A's second echoes B */
        session_on_packet(&b, &p, 30);
        assert(b.peers[2].present && b.peers[2].last_seq == 2);
    }

    /* no echo for W3C_PEER_TIMEOUT_MS since the instance was first seen: reported once per player, not before */
    {
        joined(&s);
        sent_echo = 0;
        feed(&s, gen_pkt(W3C_STATE, 3, 1, 5), 1000);
        feed(&s, gen_pkt(W3C_STATE, 3, 2, 5), 1000 + W3C_PEER_TIMEOUT_MS);
        assert(session_take_echo_report(&s) == 0);
        feed(&s, gen_pkt(W3C_STATE, 3, 3, 5), 1001 + W3C_PEER_TIMEOUT_MS);
        assert(session_take_echo_report(&s) == 3 && session_take_echo_report(&s) == 0);
        feed(&s, gen_pkt(W3C_STATE, 3, 4, 5), 2000 + W3C_PEER_TIMEOUT_MS);
        assert(session_take_echo_report(&s) == 0 && !s.peers[3].present);
        sent_echo = OWN_ECHO;
    }

    /* a re-join (lost PONGs) keeps what the receiver knows: the same members go on, replays stay dropped; a repeated
     * ACK has the same token */
    {
        joined(&s);
        struct w3c_packet st = gen_pkt(W3C_STATE, 3, 5, 7), sealed = st;
        seal_as(&sealed, &keys, 5);
        session_on_packet(&s, &sealed, 100);
        assert(s.peers[3].present);
        session_tick(&s, 101 + W3C_PONG_TIMEOUT_MS);
        assert(s.status == W3C_JOINING && !s.peers[3].present);
        session_join_sent(&s, 0);
        feed(&s, pkt(W3C_JOIN_ACK, 2, 0), 200 + W3C_PONG_TIMEOUT_MS);
        assert(s.status == W3C_JOINED && s.token == TOKEN);
        assert(feed_dropped(&s, sealed, 201 + W3C_PONG_TIMEOUT_MS) == 0 && !s.peers[3].present);
        assert(s.cand[3].prefix == w3c_get_u32(sealed.sealed)); /* the echo goes on too */
        feed(&s, gen_pkt(W3C_STATE, 3, 6, 7), 201 + W3C_PONG_TIMEOUT_MS);
        assert(s.peers[3].present && s.peers[3].last_seq == 6);
    }

    /* EVENT: needs the accepted membership and a bound instance, never binds; only for us, with our echo; exactly once,
     * in order; a new instance or a new own echo restarts the stream and counts what was in flight */
    {
        joined(&s); /* we are player 2 */
        s.own_echo = OWN_ECHO;
        struct w3c_rel_item item;
        struct w3c_event out;
        int last = 0;
        const uint32_t arg[3] = {5, 6, 7};
        struct w3c_packet ep = gen_pkt(W3C_EVENT, 3, 1, 7);
        ep.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_HIT, .echo = OWN_ECHO, .seq = 1, .ack = 1, .arg = {5, 6, 7}};
        struct w3c_packet sealed = ep;
        seal_as(&sealed, &keys, 1);
        assert(feed_dropped(&s, sealed, 1) == 0 && !session_event_next(&s, &item)); /* no bound instance: never binds */
        assert(!s.peers[3].chan.bound && session_event_send(&s, 3, W3C_EVENT_HIT, arg, NULL, 1) == 0);
        feed(&s, gen_pkt(W3C_STATE, 3, 1, 7), 1); /* binds */
        uint32_t peer_prefix = w3c_get_u32(s.peers[3].chan.instance);
        feed(&s, ep, 1);
        assert(session_event_next(&s, &item) && item.from == 3 && item.ev.seq == 1 && item.ev.arg[2] == 7);
        assert((item.own ^ item.peer) == session_event_key(&s, 3)); /* the key net_next_event captures (W3C_EventField 4) */
        assert(!session_event_next(&s, &item));
        assert(feed_dropped(&s, sealed, 1) == 0 && !session_event_next(&s, &item)); /* a replay is not delivered twice */
        assert(session_event_poll(&s, &last, 1, &out) == 3 && last == 3); /* the ACK for it */
        assert(out.kind == W3C_EVENT_ACK && out.to == 3 && out.echo == peer_prefix && out.ack == 2 && out.seq == 0);
        assert(session_event_poll(&s, &last, 1, &out) == 0);

        ep.event.seq = 2; /* not for us, our echo, the membership, a present peer; each with a fresh counter */
        ep.event.to = 4;
        ep.seq = 20;
        feed(&s, ep, 1);
        assert(s.peers[3].chan.counter[3] == 20 && s.rel.count == 0); /* on_event did the rejecting */
        ep.event.to = 2;
        ep.event.echo = OWN_ECHO + 1;
        ep.seq = 21;
        feed(&s, ep, 1);
        assert(s.peers[3].chan.counter[3] == 21 && s.rel.count == 0);
        ep.event.echo = OWN_ECHO;
        ep.gen = 6; /* the member of generation 7 saying generation 6 */
        {
            struct w3c_packet old = ep;
            uint8_t inst[W3C_INSTANCE_SIZE] = {3, 0, 0, 0, 0, salt};
            w3c_put_u32(inst + 1, 7);
            w3c_seal(&old, &keys, inst, 20);
            session_on_packet(&s, &old, 1);
        }
        ep.gen = 7;
        ep.player = 4; /* never present */
        feed(&s, ep, 1);
        ep.player = 3;
        assert(!session_event_next(&s, &item));
        assert(session_event_poll(&s, &last, 1, &out) == 0); /* none of them made an ACK due */
        ep.seq = 30; /* the right one, in order */
        feed(&s, ep, 1);
        assert(session_event_next(&s, &item) && item.ev.seq == 2);

        /* send refusals */
        const uint32_t zero_mob_first[3] = {0, 6, 7};
        const uint32_t ack_args[3] = {0, 0, 0}; /* a valid ACK body */
        assert(session_event_send(&s, 3, W3C_EVENT_ACK, ack_args, NULL, 1) == 0); /* an ACK is the channel's own */
        assert(session_event_send(&s, 3, W3C_EVENT_FASTTRAVEL + 1, arg, NULL, 1) == 0); /* unknown kind */
        const uint32_t duel_bad[3] = {W3C_DUEL_HIT, 2, W3C_DUEL_POINTS};
        assert(session_event_send(&s, 3, W3C_EVENT_DUEL, duel_bad, NULL, 1) == 0);
        const uint32_t quest_inactive[3] = {5, 6, 0};
        assert(session_event_send(&s, 3, W3C_EVENT_QUEST, quest_inactive, NULL, 1) == 0);
        assert(session_event_send(&s, 3, W3C_EVENT_MOBHIT, zero_mob_first, NULL, 1) == 0); /* as HIT: mob 0 is invalid */
        assert(session_event_send(&s, 3, W3C_EVENT_NEST, arg, NULL, 1) == 0); /* a NEST carries its encounter only */
        const uint32_t bad_effect[3] = {5, 6, W3C_EFFECT_SLOWDOWN}, no_effect[3] = {5, 6, 0}, effect[3] = {5, 6, W3C_EFFECT_BURNING};
        assert(session_event_send(&s, 3, W3C_EVENT_EFFECT, bad_effect, NULL, 1) == 0);
        assert(session_event_send(&s, 3, W3C_EVENT_EFFECT, no_effect, NULL, 1) == 0);
        const uint32_t zero_mob[3] = {0, 6, 7};
        assert(session_event_send(&s, 3, W3C_EVENT_HIT, zero_mob, NULL, 1) == 0); /* invalid */
        assert(session_event_send(&s, 2, W3C_EVENT_HIT, arg, NULL, 1) == 0);      /* ourselves */
        assert(session_event_send(&s, 4, W3C_EVENT_HIT, arg, NULL, 1) == 0);      /* not present */
        assert(session_event_send(&s, 9, W3C_EVENT_HIT, arg, NULL, 1) == 0);
        assert(session_event_send(&s, 3, W3C_EVENT_HIT, arg, NULL, 1 + W3C_PEER_TIMEOUT_MS + 1) == 0); /* not alive */
        assert(session_event_send(&s, 3, W3C_EVENT_EFFECT, effect, NULL, 1) != 0);
        const uint32_t nest[3] = {0xA9330891u, 0, 0};
        assert(session_event_send(&s, 3, W3C_EVENT_NEST, nest, NULL, 1) != 0);
        assert(session_event_send(&s, 3, W3C_EVENT_MOBHIT, arg, NULL, 1) != 0);
        const uint32_t quest[3] = {1077, 0, 2};
        assert(session_event_send(&s, 3, W3C_EVENT_QUEST, quest, NULL, 1) != 0);
        const uint32_t duel[3] = {W3C_DUEL_CLAIM, 3, 255};
        assert(session_event_send(&s, 3, W3C_EVENT_DUEL, duel, NULL, 1) != 0);
        const uint32_t gold[3] = {1, 1, 100}, gold_big[3] = {1, 1, W3C_GOLD_MAX + 1};
        assert(session_event_send(&s, 3, W3C_EVENT_GOLD, gold_big, NULL, 1) == 0);
        assert(session_event_send(&s, 3, W3C_EVENT_GOLD, gold, NULL, 1) != 0);
        const uint32_t none[3] = {0, 0, 0};
        assert(session_event_send(&s, 3, W3C_EVENT_REWARD, none, NULL, 1) == 0);      /* REWARD needs a name */
        assert(session_event_send(&s, 3, W3C_EVENT_REWARD, none, "q-1", 1) == 0);     /* not [A-Za-z0-9_] */
        assert(session_event_send(&s, 3, W3C_EVENT_HIT, arg, "q002_x", 1) == 0);      /* a name on another kind */
        assert(session_event_send(&s, 3, W3C_EVENT_REWARD, none, "q002_x", 1) != 0);
        const uint32_t give[3] = {W3C_ITEM_GIVE | 51u << 8 | 1u << 16, 1, 1}, got[3] = {W3C_ITEM_GOT, 1, 1};
        assert(session_event_send(&s, 3, W3C_EVENT_ITEM, give, NULL, 1) == 0);           /* GIVE needs a name */
        assert(session_event_send(&s, 3, W3C_EVENT_ITEM, got, "Short sword 1", 1) == 0); /* GOT has none */
        assert(session_event_send(&s, 3, W3C_EVENT_ITEM, give, "Short sword 1", 1) != 0);
        for (int i = 8; i < W3C_REL_WINDOW; i++)
            assert(session_event_send(&s, 3, W3C_EVENT_HIT, arg, NULL, 1) != 0);
        assert(session_event_send(&s, 3, W3C_EVENT_HIT, arg, NULL, 1) == 0); /* the window is full */
        assert(session_event_poll(&s, &last, 1, &out) == 3 && out.kind == W3C_EVENT_EFFECT && out.seq == 1 && out.ack == 3);
        assert(out.arg[2] == W3C_EFFECT_BURNING);
        assert(out.to == 3 && out.echo == peer_prefix);
        assert(session_event_poll(&s, &last, 1, &out) == 3 && out.seq == 2 && out.kind == W3C_EVENT_NEST); /* one packet per call, oldest unsent first */
        assert(session_event_poll(&s, &last, 1, &out) == 3 && out.seq == 3 && out.kind == W3C_EVENT_MOBHIT);
        assert(session_event_poll(&s, &last, 1, &out) == 3 && out.seq == 4 && out.kind == W3C_EVENT_QUEST && out.arg[2] == 2);
        assert(session_event_poll(&s, &last, 1, &out) == 3 && out.seq == 5 && out.kind == W3C_EVENT_DUEL && out.arg[2] == 255);
        assert(session_event_poll(&s, &last, 1, &out) == 3 && out.seq == 6 && out.kind == W3C_EVENT_GOLD && out.arg[2] == 100);
        assert(session_event_poll(&s, &last, 1, &out) == 3 && out.seq == 7 && out.kind == W3C_EVENT_REWARD && !strcmp(out.name, "q002_x"));
        assert(session_event_poll(&s, &last, 1, &out) == 3 && out.seq == 8 && out.kind == W3C_EVENT_ITEM && !strcmp(out.name, "Short sword 1"));

        /* a re-join keeps the streams, as it keeps the chans; the own echo is set again by net.c. Not JOINED, nothing is
         * read and nothing is lost */
        session_tick(&s, 2 + W3C_PONG_TIMEOUT_MS);
        assert(s.status != W3C_JOINED);
        ep.event.seq = 3;
        ep.seq = 31;
        assert(s.rel.peer[3].next - s.rel.peer[3].base == W3C_REL_WINDOW && s.rel.peer[3].expect == 3);
        w3c_rel_on_event(&s.rel, 3, &ep.event); /* a ring item waits */
        assert(!session_event_next(&s, &item) && s.rel.count == 1);
        session_join_sent(&s, 0);
        feed(&s, pkt(W3C_JOIN_ACK, 2, 0), 3 + W3C_PONG_TIMEOUT_MS);
        s.own_echo = OWN_ECHO;
        feed(&s, gen_pkt(W3C_STATE, 3, 40, 7), 3 + W3C_PONG_TIMEOUT_MS);
        assert(event_peer(&s, 3) != NULL && session_take_event_drops(&s) == 0);
        assert(s.rel.peer[3].next - s.rel.peer[3].base == W3C_REL_WINDOW);
        assert(session_event_next(&s, &item) && item.ev.seq == 3 && session_take_event_drops(&s) == 0);

        /* a delivered event is stale once its stream key changed: the peer's new instance, or our new echo */
        w3c_rel_on_event(&s.rel, 3, &(struct w3c_event){.to = 2, .kind = W3C_EVENT_HIT, .echo = OWN_ECHO, .seq = 4, .ack = 1,
                                                       .arg = {5, 6, 7}});
        assert(s.rel.count == 1);
        s.own_echo = OWN_ECHO + 1;
        assert(!session_event_next(&s, &item) && session_take_event_drops(&s) == 1);
        s.own_echo = OWN_ECHO;
        assert(event_peer(&s, 3) != NULL);
        session_take_event_drops(&s);
        w3c_rel_on_event(&s.rel, 3, &(struct w3c_event){.to = 2, .kind = W3C_EVENT_HIT, .echo = OWN_ECHO, .seq = 5, .ack = 1,
                                                       .arg = {5, 6, 7}});
        assert(s.rel.count == 1);
        s.peers[3].chan.instance[1] ^= 1; /* the id now holds another instance */
        assert(!session_event_next(&s, &item) && session_take_event_drops(&s) == 1);
        s.peers[3].chan.instance[1] ^= 1;
        assert(event_peer(&s, 3) != NULL);
        session_take_event_drops(&s);

        /* an instance prefix of 0 is no stream */
        {
            uint8_t saved[4];
            memcpy(saved, s.peers[3].chan.instance, 4);
            memset(s.peers[3].chan.instance, 0, 4);
            assert(event_peer(&s, 3) == NULL);
            memcpy(s.peers[3].chan.instance, saved, 4);
        }

        /* a new instance of the peer, then a new own echo: the stream restarts, the events in flight are counted */
        s.own_echo = OWN_ECHO + 1;
        assert(event_peer(&s, 3) != NULL && session_take_event_drops(&s) == W3C_REL_WINDOW && session_take_event_drops(&s) == 0);
        assert(s.rel.peer[3].base == 1 && s.rel.peer[3].next == 1 && s.rel.peer[3].expect == 1);
        s.own_echo = OWN_ECHO;
        assert(event_peer(&s, 3) != NULL && session_take_event_drops(&s) == 0); /* nothing in flight to drop */

        /* the stream key: 0 without a stream, changes with either half, kept across a LEAVE mark */
        {
            uint32_t key = session_event_key(&s, 3), saved_instance = w3c_get_u32(s.peers[3].chan.instance);
            assert(key != 0 && key == (OWN_ECHO ^ saved_instance));
            s.own_echo = OWN_ECHO + 1;
            assert(session_event_key(&s, 3) != key);
            s.own_echo = 0;
            assert(session_event_key(&s, 3) == 0);
            s.own_echo = OWN_ECHO;
            s.peers[3].chan.instance[0] ^= 1;
            assert(session_event_key(&s, 3) != key && session_event_key(&s, 3) != 0);
            s.peers[3].chan.instance[0] ^= 1;
            s.peers[3].left = 1;
            assert(session_event_key(&s, 3) == key);
            s.peers[3].left = 0;
            s.peers[3].chan.bound = 0;
            assert(session_event_key(&s, 3) == 0);
            s.peers[3].chan.bound = 1;
            s.status = W3C_JOINING;
            assert(session_event_key(&s, 3) == 0);
            s.status = W3C_JOINED;
            assert(session_event_key(&s, 0) == 0 && session_event_key(&s, W3C_MAX_PLAYERS + 1) == 0 && session_event_key(&s, s.own_id) == 0);
        }
        feed(&s, gen_pkt(W3C_STATE, 3, 40, 7), 4 + W3C_PONG_TIMEOUT_MS);
        assert(session_peer_alive(&s, 3, 4 + W3C_PONG_TIMEOUT_MS));
        assert(session_event_send(&s, 3, W3C_EVENT_HIT, arg, NULL, 4 + W3C_PONG_TIMEOUT_MS) == session_event_key(&s, 3) && session_event_key(&s, 3) != 0);
        feed(&s, gen_pkt(W3C_STATE, 3, 1, 8), 5 + W3C_PONG_TIMEOUT_MS); /* a new member: another prefix */
        assert(s.peers[3].chan.bound && w3c_get_u32(s.peers[3].chan.instance) != peer_prefix);
        assert(session_event_send(&s, 3, W3C_EVENT_HIT, arg, NULL, 5 + W3C_PONG_TIMEOUT_MS) != 0);
        assert(session_take_event_drops(&s) == 1 && s.rel.peer[3].base == 1 && s.rel.peer[3].next == 2);
        assert(session_event_poll(&s, &last, 5 + W3C_PONG_TIMEOUT_MS, &out) == 3 && out.seq == 1 &&
               out.echo == w3c_get_u32(s.peers[3].chan.instance));

        /* an event already released waits through a same-token re-join: valid by the stream key alone, the peer need not
         * be present again, and it is read once our own echo is back */
        w3c_rel_on_event(&s.rel, 3, &(struct w3c_event){.to = 2, .kind = W3C_EVENT_HIT, .echo = OWN_ECHO, .seq = 1, .ack = 1,
                                                       .arg = {5, 6, 7}});
        assert(s.rel.count == 1);
        session_tick(&s, s.since_ms + W3C_PONG_TIMEOUT_MS + 1);
        assert(s.status == W3C_JOINING && !s.peers[3].present);
        session_join_sent(&s, 0);
        feed(&s, pkt(W3C_JOIN_ACK, 2, 0), s.since_ms + 2);
        assert(s.status == W3C_JOINED);
        s.own_echo = 0; /* net.c restores it after JOIN_ACK */
        assert(!session_event_next(&s, &item) && s.rel.count == 1 && session_take_event_drops(&s) == 0);
        s.own_echo = OWN_ECHO;
        assert(!s.peers[3].present && session_event_next(&s, &item) && item.ev.seq == 1 && session_take_event_drops(&s) == 0);
    }

    puts("session_test ok");
    return 0;
}
