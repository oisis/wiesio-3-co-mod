#include "session.h"

#include <string.h>

/* member_changes values come from one counter, so a value is never reused across sessions (the voice thread remembers them). */
static uint32_t epoch;

void session_start(struct w3c_session *s, const struct w3c_keys *keys, uint32_t now_ms)
{
    memset(s, 0, sizeof *s);
    for (int id = 1; id <= W3C_MAX_PLAYERS; id++)
        s->peers[id].member_changes = ++epoch;
    s->status = W3C_JOINING;
    s->keys = keys;
    s->session = (uint32_t)keys->routing;
    s->since_ms = now_ms;
}

void session_tick(struct w3c_session *s, uint32_t now_ms)
{
    if ((s->status == W3C_JOINING && now_ms - s->since_ms > W3C_JOIN_DEADLINE_MS) ||
        (s->status == W3C_REJECTED_FULL && now_ms - s->since_ms > W3C_FULL_DEADLINE_MS) ||
        (s->status == W3C_REJECTED_VERSION && now_ms - s->since_ms > W3C_VERSION_DEADLINE_MS)) {
        s->status = W3C_UNREACHABLE;
    } else if (s->status == W3C_JOINED && now_ms - s->since_ms > W3C_PONG_TIMEOUT_MS) {
        struct w3c_peer kept[W3C_MAX_PLAYERS + 1];
        memcpy(kept, s->peers, sizeof kept);
        uint8_t retired[W3C_RETIRED_INSTANCES][W3C_INSTANCE_SIZE];
        memcpy(retired, s->retired, sizeof retired);
        unsigned retired_count = s->retired_count;
        struct w3c_rel rel = s->rel; /* the streams outlive a re-join with the same instances */
        int event_drops = s->event_drops;
        struct w3c_candidate cand[W3C_MAX_PLAYERS + 1];
        memcpy(cand, s->cand, sizeof cand);
        session_start(s, s->keys, now_ms);
        memcpy(s->retired, retired, sizeof retired); /* what was retired or counted stays so across the re-join */
        s->retired_count = retired_count;
        s->rel = rel;
        s->event_drops = event_drops;
        memcpy(s->cand, cand, sizeof cand); /* the echo of the next STATEs, as the kept channels */
        for (int id = 1; id <= W3C_MAX_PLAYERS; id++)
            s->cand[id].since_ms = now_ms; /* a new token means a new instance of ours: peers need time to echo it */
        for (int id = 1; id <= W3C_MAX_PLAYERS; id++) { /* a STATE delayed past the re-join must not revive a peer */
            s->peers[id].chan = kept[id].chan;
            s->peers[id].left = kept[id].left;
            s->peers[id].left_gen = kept[id].left_gen;
            s->peers[id].left_ms = kept[id].left_ms;
            s->peers[id].look_changes = kept[id].look_changes; /* look versions stay new, as across a LEAVE */
            s->peers[id].member_changes = ++epoch; /* the slot may have another player after the re-join */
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

/* Ends a peer's membership; the left mark is the caller's. */
static void clear_peer(struct w3c_peer *peer)
{
    uint32_t look_changes = peer->look_changes;
    uint32_t member_changes = ++epoch;
    struct w3c_chan chan = peer->chan; /* a LEAVE is not authenticated: it must not lock the instance out, and it
                                        * may be a late one of the previous occupant; the next instance retires it */
    memset(peer, 0, sizeof *peer);
    peer->member_changes = member_changes;
    peer->look_changes = look_changes; /* the next occupant's look must not repeat a version the scripts applied */
    peer->chan = chan;
}

/* The membership of peer (generation gen) ended: a LEAVE, or a PONG that no longer lists it. STATEs of gen or older
 * are stale for W3C_LEAVE_MARK_MS; a new occupant has a newer generation and still binds. */
static void end_peer(struct w3c_peer *peer, uint32_t gen, uint32_t now_ms)
{
    clear_peer(peer);
    peer->left = 1;
    peer->left_gen = gen;
    peer->left_ms = now_ms;
}

/* 1 for the first PONG of a PING sent within the PONG timeout; *sent_ms is then when that PING was sent. */
static int answers_ping(struct w3c_session *s, uint32_t seq, uint32_t now_ms, uint32_t *sent_ms)
{
    for (int i = 0; i < W3C_PINGS_TRACKED; i++) {
        if (s->pings[i].open && s->pings[i].seq == seq) {
            for (int j = 0; j < W3C_PINGS_TRACKED; j++) /* older PINGs: their late PONGs prove nothing newer */
                if ((int32_t)(s->pings[j].sent_ms - s->pings[i].sent_ms) <= 0)
                    s->pings[j].open = 0;
            *sent_ms = s->pings[i].sent_ms;
            return now_ms - *sent_ms <= W3C_PONG_TIMEOUT_MS;
        }
    }
    return 0;
}

/* Heard within the peer timeout: a timed-out peer's generation (its LEAVE lost) no longer orders a successor's. */
static int peer_current(const struct w3c_peer *peer, uint32_t now_ms)
{
    return now_ms - peer->last_heard_ms <= W3C_PEER_TIMEOUT_MS;
}

static void clear_extras(struct w3c_peer *peer)
{
    memset(peer->look, 0, sizeof peer->look);
    peer->look_seen = 0;
    memset(peer->mobs, 0, sizeof peer->mobs);
    memset(peer->mobs_seq, 0, sizeof peer->mobs_seq);
    memset(peer->mobs_heard_ms, 0, sizeof peer->mobs_heard_ms);
    peer->voice_head = peer->voice_count = 0;
    peer->member_changes = ++epoch;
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
    if (!peer->present || p->gen != peer->gen) /* another membership: its look and mobs are not this one's */
        clear_extras(peer);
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
        return; /* w3c_body_get rejects it; a slot indexes the arrays below */
    uint32_t bit = 1u << p->look.slot;
    if (!peer->present || p->gen != peer->gen)
        return;
    if (!(peer->look_seen & bit) || strcmp(peer->look[p->look.slot], p->look.name) != 0) {
        strcpy(peer->look[p->look.slot], p->look.name);
        peer->look_seen |= bit;
        peer->look_changes++;
    }
}

/* A MOBS counts only for the membership whose STATEs we accepted, as a LOOK; the latest of a slot wins. */
static void on_mobs(struct w3c_session *s, const struct w3c_packet *p, uint32_t now_ms)
{
    struct w3c_peer *peer = &s->peers[p->player];
    if (!session_peer_alive(s, p->player, now_ms) || p->gen != peer->gen || p->mobs.slot >= W3C_MOB_SLOTS)
        return; /* w3c_body_get rejects a bad slot; it indexes the arrays below */
    peer->mobs[p->mobs.slot] = p->mobs;
    peer->mobs_seq[p->mobs.slot] = p->seq != 0 ? p->seq : 1;
    peer->mobs_heard_ms[p->mobs.slot] = now_ms;
}

int session_peer_mobs(const struct w3c_session *s, int id, int slot, uint32_t now_ms, struct w3c_mobs *out)
{
    if (slot < 0 || slot >= W3C_MOB_SLOTS || !session_peer_alive(s, id, now_ms) || s->peers[id].mobs_seq[slot] == 0 ||
        now_ms - s->peers[id].mobs_heard_ms[slot] > W3C_MOBS_MAX_AGE_MS)
        return 0;
    *out = s->peers[id].mobs[slot];
    return (int)s->peers[id].mobs_seq[slot]; /* wraps above INT_MAX; scripts only compare for change */
}

/* A VOICE counts only for the membership whose STATEs we accepted, as a MOBS; a full ring drops its oldest frame. */
static void on_voice(struct w3c_session *s, const struct w3c_packet *p, uint32_t now_ms)
{
    struct w3c_peer *peer = &s->peers[p->player];
    if (!session_peer_alive(s, p->player, now_ms) || p->gen != peer->gen)
        return;
    if (peer->voice_count == W3C_VOICE_RING) {
        peer->voice_head = (peer->voice_head + 1) % W3C_VOICE_RING;
        peer->voice_count--;
    }
    struct w3c_voice_frame *f = &peer->voice[(peer->voice_head + peer->voice_count++) % W3C_VOICE_RING];
    f->seq = p->voice.seq;
    f->len = p->voice.len;
    memcpy(f->data, p->voice.data, sizeof f->data);
}

int session_voice_take(struct w3c_session *s, int id, struct w3c_voice_frame *out)
{
    if (id < 1 || id > W3C_MAX_PLAYERS || s->peers[id].voice_count == 0)
        return 0;
    struct w3c_peer *peer = &s->peers[id];
    *out = peer->voice[peer->voice_head];
    peer->voice_head = (peer->voice_head + 1) % W3C_VOICE_RING;
    peer->voice_count--;
    return 1;
}

uint32_t session_voice_member_changes(const struct w3c_session *s, int id)
{
    return id >= 1 && id <= W3C_MAX_PLAYERS ? s->peers[id].member_changes : 0;
}

/* The EVENT stream with peer id, keyed to (our echo, its bound instance prefix): NULL while either is unknown. A changed
 * key drops the events in flight (counted). */
static struct w3c_rel_peer *event_peer(struct w3c_session *s, int id)
{
    if (s->own_echo == 0 || !s->peers[id].chan.bound)
        return NULL;
    struct w3c_rel_peer *r = &s->rel.peer[id];
    uint32_t peer = w3c_get_u32(s->peers[id].chan.instance);
    if (peer == 0) /* an EVENT with echo 0 is invalid on the wire */
        return NULL;
    s->event_drops += w3c_rel_key(r, s->own_echo, peer);
    return r;
}

/* One value for the stream with peer id: our echo XOR the peer's instance prefix, never 0 while the stream exists, 0
 * while it does not (not joined, no echo, peer not bound). Each end compares only its own key over time (it is not the
 * same number on both ends: our echo ^ your prefix differs from your echo ^ our prefix); a change means the stream was
 * reset and the events in flight are gone. It is a hash of the pair: two pairs can share it, a 1 in 2^32 chance. */
uint32_t session_event_key(const struct w3c_session *s, int id)
{
    if (id < 1 || id > W3C_MAX_PLAYERS || id == s->own_id || s->status != W3C_JOINED || s->own_echo == 0 ||
        !s->peers[id].chan.bound)
        return 0;
    uint32_t peer = w3c_get_u32(s->peers[id].chan.instance);
    uint32_t key = s->own_echo ^ peer;
    return peer == 0 ? 0 : key ? key : 1;
}

/* An EVENT counts only for the membership whose STATEs we accepted, and only if it is for us and carries our echo. */
static void on_event(struct w3c_session *s, const struct w3c_packet *p, uint32_t now_ms)
{
    const struct w3c_peer *peer = &s->peers[p->player];
    if (!session_peer_alive(s, p->player, now_ms) || p->gen != peer->gen || p->event.to != s->own_id || p->event.echo != s->own_echo)
        return;
    if (event_peer(s, p->player))
        w3c_rel_on_event(&s->rel, p->player, &p->event);
}

uint32_t session_event_send(struct w3c_session *s, int to, uint8_t kind, const uint32_t arg[3], const char *name, uint32_t now_ms)
{
    struct w3c_event e = {.kind = kind, .arg = {arg[0], arg[1], arg[2]}};
    if (name)
        strncpy(e.name, name, W3C_EVENT_NAME);
    if (s->status != W3C_JOINED || kind == W3C_EVENT_ACK || !w3c_event_valid(&e) || !session_peer_alive(s, to, now_ms))
        return 0;
    struct w3c_rel_peer *r = event_peer(s, to);
    return r && w3c_rel_send(r, kind, arg, name) ? session_event_key(s, to) : 0;
}

int session_event_poll(struct w3c_session *s, int *last, uint32_t now_ms, struct w3c_event *out)
{
    for (int i = 1; i <= W3C_MAX_PLAYERS; i++) {
        int id = (*last + i - 1) % W3C_MAX_PLAYERS + 1;
        struct w3c_rel_peer *r;
        if (s->status != W3C_JOINED || !session_peer_alive(s, id, now_ms) || !(r = event_peer(s, id)) ||
            !w3c_rel_poll(r, now_ms, out))
            continue;
        out->to = (uint8_t)id;
        out->echo = r->peer;
        *last = id;
        return id;
    }
    return 0;
}

int session_event_next(struct w3c_session *s, struct w3c_rel_item *out)
{
    if (s->status != W3C_JOINED || s->own_echo == 0) /* a re-join: the items wait for the echo, they are not lost */
        return 0;
    while (w3c_rel_next(&s->rel, out)) {
        const struct w3c_peer *peer = &s->peers[out->from];
        if (out->from != s->own_id && out->own == s->own_echo && peer->chan.bound && w3c_get_u32(peer->chan.instance) == out->peer)
            return 1;
        s->event_drops++; /* released under a membership that is gone */
    }
    return 0;
}

int session_take_event_drops(struct w3c_session *s)
{
    int drops = s->event_drops;
    s->event_drops = 0;
    return drops;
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

int session_peer_member(const struct w3c_session *s, int id)
{
    return s->status == W3C_JOINED && id >= 1 && id <= W3C_MAX_PLAYERS && id != s->own_id && s->peers[id].present;
}

static int is_retired(const struct w3c_session *s, const uint8_t *instance)
{
    unsigned n = s->retired_count < W3C_RETIRED_INSTANCES ? s->retired_count : W3C_RETIRED_INSTANCES;
    for (unsigned i = 0; i < n; i++)
        if (memcmp(s->retired[i], instance, W3C_INSTANCE_SIZE) == 0)
            return 1;
    return 0;
}

static void retire(struct w3c_session *s, const uint8_t *instance)
{
    memcpy(s->retired[s->retired_count++ % W3C_RETIRED_INSTANCES], instance, W3C_INSTANCE_SIZE);
}

static void record_candidate(struct w3c_session *s, uint8_t player, uint32_t prefix, uint32_t now_ms)
{
    struct w3c_candidate *c = &s->cand[player];
    if (c->prefix != prefix) {
        c->prefix = prefix;
        c->since_ms = now_ms;
    }
}

/* 1 if the STATE p carries the echo of our own instance. If not for W3C_PEER_TIMEOUT_MS since its instance was first
 * seen, a report for the log is queued (once per player). */
static int echoes_us(struct w3c_session *s, const struct w3c_packet *p, uint32_t now_ms)
{
    if (s->own_echo != 0 && s->own_id >= 1 && s->own_id <= W3C_MAX_PLAYERS && p->state.echo[s->own_id - 1] == s->own_echo)
        return 1;
    if (now_ms - s->cand[p->player].since_ms > W3C_PEER_TIMEOUT_MS && !(s->echo_logged & (1u << p->player))) {
        s->echo_logged |= 1u << p->player;
        s->echo_report = p->player;
    }
    return 0;
}

void session_echo(const struct w3c_session *s, uint32_t echo[W3C_MAX_PLAYERS])
{
    for (int id = 1; id <= W3C_MAX_PLAYERS; id++)
        echo[id - 1] = id == s->own_id ? 0 : s->cand[id].prefix;
}

int session_take_echo_report(struct w3c_session *s)
{
    int player = s->echo_report;
    s->echo_report = 0;
    return player;
}

/* 1 if the STATE, LOOK, MOBS, EVENT or VOICE p is authentic, fresh and valid: then its body is in p, its instance and counter are recorded
 * and p->seq is the counter's low half. Cheap checks first, state changes only after a good MAC and a valid body;
 * *auth_failed is set for a bad MAC. A new instance (a STATE only) binds only with our echo. */
static int accept_sealed(struct w3c_session *s, struct w3c_packet *p, uint32_t now_ms, int *auth_failed)
{
    struct w3c_chan *chan = &s->peers[p->player].chan;
    const uint8_t *instance = p->sealed;
    uint64_t counter = w3c_get_u64(p->sealed + W3C_INSTANCE_SIZE);
    int type = p->type == W3C_LOOK ? 1 : p->type == W3C_MOBS ? 2 : p->type == W3C_EVENT ? 3 : p->type == W3C_VOICE ? 4 : 0; /* the index into chan->counter */
    int mine = chan->bound && memcmp(chan->instance, instance, W3C_INSTANCE_SIZE) == 0;
    if (is_retired(s, instance))
        return 0;
    for (int id = 1; id <= W3C_MAX_PLAYERS; id++) /* bound to another slot */
        if (id != p->player && s->peers[id].chan.bound &&
            memcmp(s->peers[id].chan.instance, instance, W3C_INSTANCE_SIZE) == 0)
            return 0;
    if (type && !mine)
        return 0; /* a LOOK, MOBS, EVENT or VOICE never binds: only a STATE that echoes us does */
    if (counter <= (mine ? chan->counter[type] : 0))
        return 0;
    if (!mine && chan->bound && now_ms - chan->heard_ms <= W3C_PEER_TIMEOUT_MS && (int32_t)(p->gen - chan->gen) <= 0)
        return 0; /* the slot's instance is heard: only a newer membership replaces it, not a delayed earlier one */
    uint8_t body[W3C_BODY_MAX];
    if (w3c_unseal(p, s->keys, body) != 0) {
        *auth_failed = 1;
        return 0;
    }
    if (w3c_body_get(p, body) != 0)
        return 0; /* authentic but invalid: it changes nothing either */
    if (!type) /* the only state a STATE that is not (yet) fresh may change */
        record_candidate(s, p->player, w3c_get_u32(instance), now_ms);
    if (!mine && !echoes_us(s, p, now_ms))
        return 0; /* it would bind: only an instance that heard ours does, a replay never has */
    if (!mine)
        s->echo_logged &= ~(1u << p->player); /* the next member of the slot that does not hear us is reported again */
    if (!mine) { /* a new member in the slot: the old instance (its LEAVE lost) must not come back */
        if (chan->bound) {
            struct w3c_peer *peer = &s->peers[p->player];
            retire(s, chan->instance);
            peer->present = 0; /* the old member is gone: its order, generation, look and mobs do not bind the new one */
            clear_extras(peer);
        }
        memset(chan, 0, sizeof *chan);
        chan->bound = 1;
        chan->gen = p->gen;
        memcpy(chan->instance, instance, W3C_INSTANCE_SIZE);
    }
    chan->counter[type] = counter;
    chan->heard_ms = now_ms;
    p->seq = (uint32_t)counter;
    return 1;
}

/* The player id to log for a failed MAC: once per player, and not twice within a second. */
static int report_auth_failure(struct w3c_session *s, uint8_t player, uint32_t now_ms)
{
    if ((s->auth_logged & (1u << player)) || (s->auth_logged && now_ms - s->auth_report_ms < 1000))
        return 0;
    s->auth_logged |= 1u << player;
    s->auth_report_ms = now_ms;
    return player;
}

int session_on_packet(struct w3c_session *s, struct w3c_packet *p, uint32_t now_ms)
{
    int auth_failed = 0;
    if (s->status == W3C_OFF || p->session != s->session)
        return 0;
    int joining = s->status == W3C_JOINING || s->status == W3C_UNREACHABLE || s->status == W3C_REJECTED_FULL ||
                  s->status == W3C_REJECTED_VERSION; /* JOINs go on after a rejection: the relay may be updated */
    if (p->type == W3C_CHALLENGE) {
        if (joining && s->challenge_open) { /* one JOIN_COOKIE per JOIN: duplicates and strays are dropped */
            s->challenge_open = 0;
            s->cookie_ready = 1;
            s->cookie = p->seq;
        }
        return 0;
    }
    if ((p->type == W3C_JOIN_REJECT || p->type == W3C_JOIN_ACK) && (!joining || !answers_join(s, p->seq)))
        return 0; /* a reply to an earlier attempt, or after we joined */
    if (p->type == W3C_JOIN_REJECT) {
        s->status = p->reason == W3C_REJECT_FULL ? W3C_REJECTED_FULL : W3C_REJECTED_VERSION;
        /* no JOIN_COOKIE for the rejected JOIN; a late REJECT of an older one leaves the newest handshake open, as full does */
        if (s->status == W3C_REJECTED_VERSION && p->seq == s->join_last)
            s->challenge_open = s->cookie_ready = 0;
        s->since_ms = now_ms; /* the relay answers; no answer for the deadline makes it UNREACHABLE */
        return 0;
    }
    if (p->player < 1 || p->player > W3C_MAX_PLAYERS)
        return 0;
    if ((w3c_is_sealed(p->type) || p->type == W3C_LEAVE || p->type == W3C_PONG) &&
        p->token != s->token)
        return 0; /* the relay stamps our token: a spoofed relay source alone cannot feed us */
    if (p->type == W3C_JOIN_ACK) {
        s->status = W3C_JOINED;
        s->challenge_open = s->cookie_ready = 0; /* joined: no JOIN_COOKIE after it */
        s->own_id = p->player;
        s->token = p->token;
        s->since_ms = now_ms;
    } else if (p->type == W3C_PONG && s->status == W3C_JOINED && p->player == s->own_id) {
        uint32_t sent_ms;
        if (answers_ping(s, p->seq, now_ms, &sent_ms)) {
            s->since_ms = now_ms;
            s->rtt_ms = now_ms - sent_ms;
            for (int id = 1; id <= W3C_MAX_PLAYERS; id++) { /* a LEAVE lost on the way: the relay lists no such member */
                struct w3c_peer *peer = &s->peers[id];
                if (id != s->own_id && peer->present && p->member_gen[id - 1] != peer->gen &&
                    (int32_t)(sent_ms - peer->last_heard_ms) > 0) /* heard since the PING: the PONG may predate it */
                    end_peer(peer, peer->gen, now_ms);
            }
        }
    } else if (s->status != W3C_JOINED || p->player == s->own_id) {
        return 0;
    } else if (w3c_is_sealed(p->type)) {
        if (!accept_sealed(s, p, now_ms, &auth_failed))
            return auth_failed ? report_auth_failure(s, p->player, now_ms) : 0;
        if (p->type == W3C_STATE)
            on_state(s, p, now_ms);
        else if (p->type == W3C_LOOK)
            on_look(s, p);
        else if (p->type == W3C_EVENT)
            on_event(s, p, now_ms);
        else if (p->type == W3C_VOICE)
            on_voice(s, p, now_ms);
        else
            on_mobs(s, p, now_ms);
    } else if (p->type == W3C_LEAVE) {
        struct w3c_peer *peer = &s->peers[p->player];
        if (peer->present && peer_current(peer, now_ms) && (int32_t)(p->gen - peer->gen) < 0)
            return 0; /* a late LEAVE of the previous occupant */
        if (p->gen != peer->left_gen && left_since(peer, p->gen, now_ms))
            return 0; /* older than the newest LEAVE */
        end_peer(peer, p->gen, now_ms);
    }
    return 0;
}
