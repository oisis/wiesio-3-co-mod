#undef NDEBUG
#include <assert.h>
#include <stdio.h>

#include "session.c"

#define SESSION 42u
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

static void feed(struct w3c_session *s, struct w3c_packet p, uint32_t now)
{
    session_on_packet(s, &p, now);
}

/* session_start and one JOIN with seq 0 sent, so ACK/REJECT with seq 0 answer it */
static void start(struct w3c_session *s, uint32_t now)
{
    session_start(s, SESSION, now);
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

    /* seq: wrap-safe, equal and older dropped */
    struct w3c_packet st = pkt(W3C_STATE, 3, 0xFFFFFFF0u);
    st.state.x = 1.0f;
    feed(&s, st, 100);
    assert(s.peers[3].present && s.peers[3].last_seq == 0xFFFFFFF0u && s.peers[3].last_state.state.x == 1.0f);
    st.seq = 5;
    st.state.x = 2.0f;
    feed(&s, st, 200);
    assert(s.peers[3].last_seq == 5 && s.peers[3].last_state.state.x == 2.0f);
    st.seq = 0xFFFFFFF1u;
    st.state.x = 3.0f;
    feed(&s, st, 300);
    assert(s.peers[3].last_seq == 5 && s.peers[3].last_state.state.x == 2.0f);
    st.seq = 5;
    feed(&s, st, 300);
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
    session_tick(&s, 10 * W3C_JOIN_DEADLINE_MS); /* rejected is terminal */
    assert(s.status == W3C_REJECTED_VERSION);

    /* JOINED: PONGs for our id keep it; without them for longer than the timeout it re-joins with peers cleared */
    joined(&s);
    feed(&s, pkt(W3C_STATE, 3, 1), 1000);
    session_ping_sent(&s, 0, 3999);
    feed(&s, pkt(W3C_PONG, 2, 0), 4000);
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
     * a slot until it times out); REJECT version is final, an ACK after it is ignored */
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
    session_join_sent(&s, 1); /* a JOIN whose CHALLENGE is still open when REJECT version arrives */
    rej.reason = W3C_REJECT_VERSION;
    feed(&s, rej, 2);
    assert(s.status == W3C_REJECTED_VERSION);
    feed(&s, pkt(W3C_CHALLENGE, 0, 0xC0C3u), 3);
    uint32_t ck2;
    assert(!session_take_cookie(&s, &ck2)); /* final: no JOIN_COOKIE */
    feed(&s, pkt(W3C_JOIN_ACK, 2, 0), 3);
    assert(s.status == W3C_REJECTED_VERSION);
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
    session_start(&s, SESSION, 0);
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
    session_start(&s, SESSION, 0); /* JOIN seqs wrap */
    session_join_sent(&s, UINT32_MAX);
    session_join_sent(&s, 1);
    feed(&s, pkt(W3C_JOIN_ACK, 2, 0), 0);
    assert(s.status == W3C_JOINED);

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
    feed(&s, gen_pkt(W3C_STATE, 3, 4, 5), 201 + W3C_LEAVE_MARK_MS); /* the mark expires: generations may go back */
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
            feed(&s, lk, 2);
            assert(session_peer_look(&s, 3, 2) == 0); /* incomplete */
        }
        lk.look.slot = W3C_LOOK_SLOTS - 1;
        lk.look.name[0] = '\0'; /* an empty slot counts as arrived */
        feed(&s, lk, 2);
        int v = session_peer_look(&s, 3, 2);
        assert(v != 0);
        feed(&s, lk, 3); /* the same again: no change */
        assert(session_peer_look(&s, 3, 3) == v);
        strcpy(lk.look.name, "scabbard_silver_1_01");
        feed(&s, lk, 3);
        assert(session_peer_look(&s, 3, 3) != v && strcmp(s.peers[3].look[W3C_LOOK_SLOTS - 1], "scabbard_silver_1_01") == 0);
        v = session_peer_look(&s, 3, 3);
        strcpy(lk.look.name, "scabbard_silver_2_01"); /* every change, not every second one */
        feed(&s, lk, 3);
        assert(session_peer_look(&s, 3, 3) != v);
        v = session_peer_look(&s, 3, 3);
        lk.token = TOKEN + 1;
        strcpy(lk.look.name, "x");
        feed(&s, lk, 3);
        assert(session_peer_look(&s, 3, 3) == v); /* another token */
        lk.token = TOKEN;
        lk.gen = 6;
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

    puts("session_test ok");
    return 0;
}
