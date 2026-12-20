/* Test client for the relay (127.0.0.1, or --host A.B.C.D). Exit: 0 ok, 2 usage, 3 rejected, 4 no reply. */
#define _POSIX_C_SOURCE 200809L
#include <arpa/inet.h>
#include <ctype.h>
#include <errno.h>
#include <math.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#include "opus.h"
#include "reliable.h"
#include "seal.h"

static int sock;
static uint32_t mod_version = W3C_MOD_VERSION;
static uint64_t code = 1;    /* --session: the session code, never sent */
static struct w3c_keys keys; /* derived from the code */
static uint32_t session;     /* routing id, low half: the header field */
static uint32_t session_hi;  /* routing id, high half, sent in JOIN_COOKIE */
static uint8_t own_id;       /* from JOIN_ACK: the sender id in the associated data of STATE, LOOK and MOBS */
static struct w3c_sender tx; /* the instance (random per run: one membership) and the counter of STATE, LOOK and MOBS */
static FILE *dump;           /* --dump: every datagram sent and received, raw */
static uint32_t bad_cookie;  /* --bad-cookie: answer CHALLENGE with a wrong cookie */
static int drop_leave;       /* --drop-leave: ignore received LEAVEs, as if they were lost */
static uint32_t join_seq;
static uint16_t protocol; /* --protocol: JOIN as another protocol version (0 = ours) */
static uint64_t token;    /* from JOIN_ACK: every STATE, LEAVE and PONG from the relay must carry it */
static uint8_t wire_reason; /* reason byte of the last JOIN_REJECT as sent */
static uint32_t heard[W3C_MAX_PLAYERS]; /* slot i + 1: instance prefix of its last STATE that opened; sent as the echo */

static struct w3c_rel rel;  /* EVENT streams by player id (shared/reliable.h) */
static long event_loss;     /* --event-loss PCT: share of own EVENTs (data and acks) not sent */

#define PI 3.14159265358979323846
#define EVENT_MAX_COUNT 100000

static int64_t now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static void send_packet(struct w3c_packet *p)
{
    uint8_t buf[W3C_MAX_PACKET];
    p->mod_version = mod_version;
    p->session = session;
    size_t len = w3c_encode(p, buf, sizeof buf);
    if (len) {
        send(sock, buf, len, 0);
        if (dump) {
            fwrite(buf, 1, len, dump);
            fflush(dump);
        }
    }
}

static int random_bytes(uint8_t *buf, size_t n)
{
    return getrandom(buf, n, 0) == (ssize_t)n;
}

static void send_sealed(struct w3c_packet *p)
{
    p->player = own_id;
    w3c_seal_next(p, &keys, &tx);
    send_packet(p);
}

static long hits_on_first; /* HITs received for mob id 1 (record 0 of the first pack): --mob-dead-after */

/* An EVENT for us (our id, our instance as the sender bound it) from a peer: feeds its stream, keyed by both instances,
 * and prints the events it releases in order. */
static void handle_event(const struct w3c_packet *p)
{
    if (p->player < 1 || p->player > W3C_MAX_PLAYERS || p->player == own_id || p->event.to != own_id ||
        p->event.echo != w3c_get_u32(tx.instance))
        return;
    if (rel.peer[p->player].peer && rel.peer[p->player].peer != w3c_get_u32(p->sealed)) {
        fprintf(stderr, "fakeclient: an EVENT from a replacement of player %d: the stream would restart\n", p->player);
        exit(1);
    }
    w3c_rel_key(&rel.peer[p->player], w3c_get_u32(tx.instance), w3c_get_u32(p->sealed));
    w3c_rel_on_event(&rel, p->player, &p->event);
    struct w3c_rel_item it;
    while (w3c_rel_next(&rel, &it)) {
        printf("EVENT %u %u %u %u %u", it.from, it.ev.kind, (unsigned)it.ev.arg[0], (unsigned)it.ev.arg[1],
               (unsigned)it.ev.arg[2]);
        if (it.ev.name[0] != '\0') /* REWARD, ITEM GIVE and PART */
            printf(" %s", it.ev.name);
        printf("\n");
        if (it.ev.kind == W3C_EVENT_HIT && it.ev.arg[0] == 1)
            hits_on_first++;
    }
}

/* At most one EVENT packet due to some peer, round robin after *last; it may be lost on the way (--event-loss). */
static void send_event_due(int *last, uint64_t sent_token)
{
    for (int i = 1; i <= W3C_MAX_PLAYERS; i++) {
        int id = (*last + i - 1) % W3C_MAX_PLAYERS + 1;
        struct w3c_packet e = {.type = W3C_EVENT, .token = sent_token};
        if (!rel.peer[id].peer || !w3c_rel_poll(&rel.peer[id], (uint32_t)now_ms(), &e.event))
            continue;
        e.event.to = (uint8_t)id;
        e.event.echo = rel.peer[id].peer;
        *last = id;
        uint32_t dice = 0;
        if (getrandom(&dice, sizeof dice, 0) != (ssize_t)sizeof dice) {
            fprintf(stderr, "fakeclient: no random bytes for --event-loss\n");
            exit(2);
        }
        if (dice % 100 >= (uint32_t)event_loss)
            send_sealed(&e);
        return;
    }
}

/* Waits up to timeout_ms; 1 if a decodable packet arrived. A STATE, LOOK, MOBS or EVENT counts only if it opens and validates. */
static int receive(struct w3c_packet *p, int64_t timeout_ms)
{
    struct pollfd pfd = {.fd = sock, .events = POLLIN};
    uint8_t buf[W3C_MAX_PACKET + 1];
    if (timeout_ms < 0)
        timeout_ms = 0;
    if (poll(&pfd, 1, (int)timeout_ms) <= 0)
        return 0;
    ssize_t n = recv(sock, buf, sizeof buf, 0);
    if (n > 0 && dump) {
        fwrite(buf, 1, (size_t)n, dump);
        fflush(dump);
    }
    if (n < 0 || w3c_decode(buf, (size_t)n, p) != 0)
        return 0;
    if (drop_leave && p->type == W3C_LEAVE)
        return 0;
    if (w3c_is_sealed(p->type)) {
        uint8_t body[W3C_BODY_MAX];
        if (w3c_unseal(p, &keys, body) != 0 || w3c_body_get(p, body) != 0) {
            printf("UNOPENED %u %u\n", (unsigned)p->type, (unsigned)p->player); /* tests: forwarded across sessions? */
            return 0;
        }
        if (p->type == W3C_STATE && p->player >= 1 && p->player <= W3C_MAX_PLAYERS)
            heard[p->player - 1] = w3c_get_u32(p->sealed);
    }
    if (p->type == W3C_JOIN_REJECT)
        wire_reason = buf[20]; /* decode reads any foreign reason as version; tests check the byte sent */
    return 1;
}

static void print_worlds(const struct w3c_packet *w)
{
    printf("WORLDS %u\n", w->worlds.count);
    for (int i = 0; i < w->worlds.count; i++) /* the tag only, as the relay's log: a test joins through --join-open */
        printf("WORLD %04x %u %u\n", (unsigned)(w->worlds.entry[i].code >> 48), w->worlds.entry[i].area, w->worlds.entry[i].players);
}

/* LIST, again after 1 s, until an answer or 3 s; 1 and the WORLDS in w, or 0. */
static int list_worlds(struct w3c_packet *w)
{
    for (int attempt = 0; attempt < 3; attempt++) {
        struct w3c_packet list = {.type = W3C_LIST, .seq = (uint32_t)attempt};
        if (attempt < 2)
            send_packet(&list);
        int64_t end = now_ms() + 1000;
        while (now_ms() < end)
            if (receive(w, end - now_ms()) && w->type == W3C_WORLDS)
                return 1;
    }
    return 0;
}

/* n LISTs at once, then the number of WORLDS that came back within 1 s. */
static void list_flood(long n)
{
    struct w3c_packet list = {.type = W3C_LIST}, r;
    for (long i = 0; i < n; i++)
        send_packet(&list);
    long answers = 0;
    for (int64_t end = now_ms() + 1000; now_ms() < end;)
        answers += receive(&r, end - now_ms()) && r.type == W3C_WORLDS;
    printf("ANSWERS %ld\n", answers);
}

/* JOIN every 500 ms for 3 s; each CHALLENGE is answered by one JOIN_COOKIE. Returns the player id, or exits. */
static int join(void)
{
    for (int attempt = 0; attempt < 6; attempt++) {
        struct w3c_packet join = {.protocol = protocol, .type = W3C_JOIN, .seq = join_seq}, r;
        send_packet(&join);
        int64_t end = now_ms() + 500;
        while (now_ms() < end) {
            if (!receive(&r, end - now_ms()))
                continue;
            if (r.type == W3C_CHALLENGE && r.session == session) {
                printf("CHALLENGE\n");
                struct w3c_packet jc = {.type = W3C_JOIN_COOKIE, .seq = join_seq + 1, .cookie = r.seq ^ bad_cookie,
                                        .session_hi = session_hi};
                send_packet(&jc);
                continue;
            }
            /* the relay echoes the seq of what it answers: REJECT version a JOIN (join_seq), ACK and REJECT full only a
             * JOIN_COOKIE (join_seq + 1) */
            if (r.type == W3C_JOIN_ACK && r.seq != join_seq + 1)
                continue;
            if (r.type == W3C_JOIN_REJECT && r.seq != join_seq + 1 && !(r.seq == join_seq && r.reason == W3C_REJECT_VERSION))
                continue;
            if (r.type == W3C_JOIN_REJECT && r.protocol != W3C_PROTOCOL_VERSION) {
                printf("REJECT version protocol %u reason %u\n", r.protocol, wire_reason);
                exit(3);
            }
            if (r.type == W3C_JOIN_REJECT) {
                if (r.reason == W3C_REJECT_VERSION) /* the relay's own version, in every packet it sends */
                    printf("RELAY-VERSION %u.%u.%u\n", (unsigned)(r.mod_version >> 16), (unsigned)((r.mod_version >> 8) & 255),
                           (unsigned)(r.mod_version & 255));
                printf("REJECT %s\n", r.reason == W3C_REJECT_VERSION ? "version" : "full");
                exit(3);
            }
            if (r.type == W3C_JOIN_ACK && r.player >= 1 && r.player <= W3C_MAX_PLAYERS) {
                token = r.token;
                return r.player;
            }
        }
    }
    printf("NOREPLY\n");
    exit(4);
}

static void print_packet(const struct w3c_packet *p)
{
    if ((w3c_is_sealed(p->type) || p->type == W3C_LEAVE || p->type == W3C_PONG) && p->token != token)
        printf("TOKEN-MISMATCH %u\n", p->type); /* the relay stamps the recipient's token, never the sender's */
    if (p->type == W3C_STATE)
        printf("STATE %u %u %.3f %.3f %.3f %.3f %.3f %u %u %u %u %u %08x %08x\n", p->player, p->seq, p->state.x, p->state.y,
               p->state.z, p->state.yaw, p->state.speed, p->state.area, p->gen, p->state.flags, p->state.time, p->state.weather,
               (unsigned)w3c_get_u32(p->sealed), (unsigned)p->state.echo[own_id - 1]); /* its instance, its echo of ours */
    else if (p->type == W3C_LEAVE)
        printf("LEAVE %u %u\n", p->player, p->gen);
    else if (p->type == W3C_VOICE)
        printf("VOICE %u %u %u\n", p->player, p->voice.seq, p->voice.len);
    else if (p->type == W3C_LOOK)
        printf("LOOK %u %u %u %s\n", p->player, p->look.slot, p->gen, p->look.name);
    else if (p->type == W3C_MOBS) {
        printf("MOBS %u %d %u %u", p->player, (int)p->mobs.encounter, p->mobs.slot, p->mobs.count);
        for (int i = 0; i < p->mobs.count; i++)
            printf(" %u:%u:%u:%.3f:%.3f:%.3f:%u", p->mobs.rec[i].id, p->mobs.rec[i].template, p->mobs.rec[i].hp,
                   p->mobs.rec[i].x, p->mobs.rec[i].y, p->mobs.rec[i].z, p->mobs.rec[i].state);
        printf("\n");
    } else if (p->type == W3C_EVENT)
        handle_event(p);
    else if (p->type == W3C_PONG) {
        unsigned mask = 0;
        for (int i = 0; i < W3C_MAX_PLAYERS; i++)
            mask |= (p->member_gen[i] != 0) << (i + 1);
        printf("PONG %u members 0x%x gens", p->seq, mask);
        for (int i = 0; i < W3C_MAX_PLAYERS; i++)
            printf(" %u", (unsigned)p->member_gen[i]);
        printf("\n");
    }
}

#define VOICE_RATE 48000
#define VOICE_SAMPLES (VOICE_RATE / 1000 * W3C_VOICE_FRAME_MS) /* one 40 ms frame */

/* --voice HZ: one frame of a sine of that frequency, Opus-encoded as the plugin does (VOIP, 24 kbps, wideband, complexity 5);
 * the sine's phase and the encoder's state carry over from frame to frame. Returns the length of the packet. */
static int encode_tone(double hz, uint8_t *out)
{
    static char mem[65536]; /* opus_encoder_get_size(1) fits, as in voice_test */
    static OpusEncoder *enc;
    static long sample;
    short pcm[VOICE_SAMPLES];
    if (!enc) {
        enc = (OpusEncoder *)mem;
        if (opus_encoder_init(enc, VOICE_RATE, 1, OPUS_APPLICATION_VOIP) != OPUS_OK ||
            opus_encoder_ctl(enc, OPUS_SET_BITRATE(24000)) != OPUS_OK ||
            opus_encoder_ctl(enc, OPUS_SET_MAX_BANDWIDTH(OPUS_BANDWIDTH_WIDEBAND)) != OPUS_OK ||
            opus_encoder_ctl(enc, OPUS_SET_COMPLEXITY(5)) != OPUS_OK)
            return 0;
    }
    for (int i = 0; i < VOICE_SAMPLES; i++, sample++)
        pcm[i] = (short)(8000.0 * sin(2 * PI * hz * (double)sample / VOICE_RATE));
    int n = opus_encode(enc, pcm, VOICE_SAMPLES, out, W3C_VOICE_OPUS_MAX);
    return n > 0 ? n : 0;
}

#define MOBS_INTERVAL_MS 50 /* as the plugin: one MOBS, the next pack each time */
static double mob_radius = 4; /* --mob-radius R: the first wolf's circle, the next ones 1 m further out each */
static int mob_kind = 1;       /* --mob-kind CODE: the template code of every record (1 wolf, 2 ghoul) */
static double mob_turn = 0.2;  /* --mob-turn W: rad/s round the circles; 0.2 on 4-11 m is a trot (0.8-2.2 m/s) */
static long mob_state_bits;              /* --mob-state BITS FROM TO: record 1 of pack 0 has these bits in [FROM, TO) seconds */
static double mob_state_from = -1, mob_state_to = -1;

/* One MOBS of pack k: N wolves (template 1, hp 255, ids k * W3C_MOB_MAX + 1 ...) on circles of mob_radius + i m round (x, y, z), at
 * time t seconds; from dead_at seconds on, record 0 of pack 0 is dead. */
static void send_pack(int k, long encounter, const int *n, double dead_at, double t, float x, float y, float z, uint64_t sent_token)
{
    struct w3c_packet m = {.type = W3C_MOBS, .token = sent_token};
    m.mobs.encounter = (uint32_t)encounter;
    m.mobs.slot = (uint8_t)k;
    m.mobs.count = (uint8_t)n[k];
    for (int i = 0; i < n[k]; i++) {
        double radius = mob_radius + i, angle = t * mob_turn + 2 * PI * i / n[k] + k;
        m.mobs.rec[i].id = (uint16_t)(k * W3C_MOB_MAX + i + 1);
        m.mobs.rec[i].template = (uint8_t)mob_kind;
        m.mobs.rec[i].hp = k == 0 && i == 0 && dead_at >= 0 && t >= dead_at ? 0 : 255;
        m.mobs.rec[i].x = x + (float)(radius * cos(angle));
        m.mobs.rec[i].y = y + (float)(radius * sin(angle));
        m.mobs.rec[i].z = z;
        m.mobs.rec[i].yaw = (float)(angle * 180 / PI);
        m.mobs.rec[i].speed = (float)(radius * mob_turn);
        if (k == 0 && i == 1 && t >= mob_state_from && t < mob_state_to)
            m.mobs.rec[i].state = (uint8_t)mob_state_bits;
    }
    send_sealed(&m);
}

static int usage(void)
{
    fprintf(stderr, "usage: fakeclient [--host A.B.C.D] [--port N] [--local-port N] [--session N] [--dump FILE] [--join-seq N] [--protocol N] [--version X.Y.Z] [--seconds N] [--leave-at S] [--silent] [--orbit R] [--orbit-to R S]... [--orbit-speed V] [--orbit-speed-alt V S] [--area-away FROM_S TO_S AREA [--away-at X Y Z]] [--look SLOT NAME]... [--look-at S SLOT NAME] [--mounted | --swimming | --sailing] [--health PCT] [--attack KIND [--attack-every S]] [--world SECONDS CODE] [--rate N] [--flag-toggle S] [--flags-at S FLAGS]... [--time-scale F] [--mobs ENC N]... [--mobs-until S] [--mob-dead-at S | --mob-dead-after N] [--mob-state BITS FROM_S TO_S] [--mob-radius R] [--mob-turn W] [--mob-kind CODE] [--event-send N KIND TO] [--event-loss PCT] [--hit DMG [--effect CODE]] [--nest ENC AT_S] [--mobhit DMG AT_S] [--quest QUEST OBJ STATUS AT_S] [--duel-at S OP ARG2 ARG3]... [--gold-at S OP ID AMOUNT]... [--reward-at S NAME]... [--item-at S A ID C NAME]... [--ping-at S AREA X Y]... [--fasttravel-at S AREA FROM Z X Y]... [--orbit-peer ID] [--follow] [--early-state] [--bad-cookie] [--bad-token] [--open AREA [--open-until S]] [--list | --list-flood N | --join-open] [--drop-leave] [--voice HZ | --voice-flood N] [--record]\n\n--voice HZ: from the ACK on, a VOICE every 40 ms (25 a second) with an Opus-encoded tone of HZ (20..20000), seq +1 per frame. --voice-flood N: N VOICEs a second of dummy data (the relay's limit-voice). --record prints each VOICE as: VOICE <from> <seq> <len>\n--open AREA: once joined, an OPEN (session code in the clear, AREA 0..255) every second, until S seconds with --open-until S.\n--list: LIST (no session), prints WORLDS <n> and WORLD <code tag> <area> <players> per entry, exits 0 on an answer, 4 on none. --list-flood N: N LISTs at once, prints ANSWERS <n>. --join-open: LIST, then joins the first world listed.\n--mobs ENC N (up to 4): a pack of N (1..8) wolves, template 1 (--mob-kind CODE: that template, 2 = ghoul), hp 255, ids unique across packs, on circles of R (default 4) + i m round its own position at W rad/s (default 0.2);\none MOBS every 50 ms, the packs in turn. --mobs-until S stops them after S seconds, --mob-dead-at S gives record 0 of the first pack hp 0 from S seconds on, --mob-dead-after N once N HITs for it (id 1) came in. --mob-state BITS FROM_S TO_S gives record 1 of the first pack (id 2) the state BITS (W3C_MOB_*) from FROM_S to TO_S seconds.\n--record prints each MOBS as: MOBS <from> <encounter as signed int> <slot> <count> <id>:<template>:<hp>:<x>:<y>:<z>:<state> ...\n--event-send N KIND TO (KIND 1 = HIT): once it has heard TO, sends N reliable HITs (mob (i-1) %% 65535 + 1, encounter i, damage i %% 1000) and ends with EVENTS-ACKED N when all are acknowledged.\n--hit DMG: once it has recorded a MOBS pack, every 500 ms a reliable HIT to its sender for the first record with hp > 0 (its mob id, the pack's encounter, DMG); the first two are refused ones (encounter 1, then mob id 65535); with --effect the valid ones go EFFECT, EFFECT, HIT in turn, an EFFECT (kind 2) with CODE (1..5, enum w3c_effect); the second, 500 ms after the first, falls in the host's cooldown.\n--nest ENC AT_S (needs --orbit): from AT_S seconds of its orbit on, a reliable NEST (kind 3) to the orbited peer for encounter 1 (no such nest: refused), then one for ENC (signed int).\n--mobhit DMG AT_S (needs --orbit and --mobs): from AT_S seconds of its orbit on, a reliable MOBHIT (kind 4) to the orbited peer for mob 65535 (no such mob: refused), then one for mob 1 of the first pack with DMG.\n--quest QUEST OBJ STATUS AT_S (needs --orbit): from AT_S seconds of its orbit on, a reliable QUEST (kind 5) to the orbited peer for title id 2147483647 (no such title: refused), then one with the quest's title string id (1..), the objective's (0: none), the status (1 active, 2 success, 3 failed).\n--early-state (needs --orbit): STATEs from the start, as a host already playing (5 m circle round the origin, area 0), until the orbit centre is heard; its clock (orbit, --world, --flags-at) runs from the start, not from the centre.\n--orbit-peer ID (needs --orbit): the orbit centre is the first STATE of player ID, not of whoever comes first (several fakeclients in one session).\n--duel-at S OP ARG2 ARG3 (up to 32 with --gold-at together, rising S; needs --orbit): at S seconds of its orbit, a reliable DUEL (kind 6) to the orbited peer with those fields (enum w3c_duel_op and the bounds of w3c_duel_valid, shared/protocol.h).\n--gold-at S OP ID AMOUNT: the same for a GOLD (kind 7; enum w3c_gold_op, id 1..INT32_MAX, amount 1..W3C_GOLD_MAX).\n--reward-at S NAME: the same for a REWARD (kind 8; NAME 1..W3C_EVENT_NAME of [A-Za-z0-9_]), counted in the same 32.\n--item-at S A ID C NAME: the same for an ITEM (kind 9; A = op | x << 8 | y << 16, ID the transfer id, C quantity or part index, NAME the item or ability, '-' for none; the bounds of w3c_item_valid, shared/protocol.h).\n--ping-at S AREA X Y: the same for a PING (kind 10; AREA 1..255, X and Y whole metres, signed, |v| <= W3C_MAP_MAX), counted in the same 32.\n--fasttravel-at S AREA FROM Z X Y: the same for a FASTTRAVEL (kind 11; arg 0 = AREA | FROM << 8 | Z << 16, FROM the world left 1..255, Z signed, |Z| <= W3C_MAP_Z), counted in the same 32. Both print as EVENT with the raw unsigned fields.\n--leave-at S: LEAVE at S seconds of its clock (from its first STATE) and stop, as a player who quits.\n--health PCT (0..100): its STATEs carry that health (flags bits 8..15, shared/protocol.h).\n--attack KIND (1..3, W3C_ACTION_*; 0 = 1, 2, 3 in turn; under 1 s apart, a kind a second): one action every 2 s (flags bits 16..27); --attack-every S: every S s (0.05..60).\n--event-loss PCT drops that share of its own EVENT packets, data and acks. EVENTs received in order are printed as: EVENT <from> <kind> <a0> <a1> <a2> (a REWARD, ITEM GIVE or PART appends <name>)\n");
    return 2;
}

int main(int argc, char **argv)
{
    long port = W3C_DEFAULT_PORT, local_port = 0, seconds = 0;
    struct in_addr host = {.s_addr = htonl(INADDR_LOOPBACK)}; /* --host A.B.C.D: the relay's address */
    int host_given = 0;
    double toggle = 0; /* --flag-toggle S: MOUNTED on for S seconds, off for S seconds, ... */
    double time_scale = 1; /* --time-scale F: its clock (orbit, toggle, world) runs F seconds a wall second, the game's
                            * engine time: the orbit speed then is the speed it advertises, in the game's seconds */
    long rate = 20; /* STATEs a second, as the game; --rate N (1..1000) */
    int silent = 0, record = 0; /* record: only PINGs, prints everything, never leaves */
    int follow = 0;             /* --follow: recentre when the peer is 50 m from the centre (it was moved) */
    int early_state = 0;        /* --early-state: STATEs from the start, round the origin in area 0, until a centre is heard */
    long orbit_peer = 0;        /* --orbit-peer ID: orbit the first STATE of that player, not of whoever comes first (0 = any) */
    uint32_t flags = 0;         /* --mounted / --swimming / --sailing: STATE flag W3C_STATE_MOUNTED / SWIMMING / SAILING */
    uint32_t health = 0;        /* --health PCT: PCT + 1 in the STATE flags' health bits; 0 = unknown */
    long attack = -1;           /* --attack KIND: an action of KIND (0: 1..3 in turn) every attack_every s; -1 = none */
    double attack_every = 0;    /* --attack-every S; 0 = not given (2 s) */
    long open_area = -1;        /* --open AREA: an OPEN with each second; -1 = never */
    double open_until = -1;     /* --open-until S: no OPEN from S seconds after the ACK on; -1 = for ever */
    int list = 0, join_open = 0; /* --list, --join-open */
    long flood = 0;             /* --list-flood N */
    double voice_hz = 0;        /* --voice HZ: a VOICE every 40 ms with an Opus-encoded tone of that frequency */
    long voice_flood = 0;       /* --voice-flood N: N VOICEs a second of dummy data (the relay's limit) */
    int bad_token = 0;          /* --bad-token: every packet after the ACK carries a wrong token */
    double orbit_radius = 0, orbit_speed = 0; /* m/s, default 1.6 (walking) */
    double orbit_to[4];
    long orbit_to_at[4]; /* --orbit-to, up to 4 in rising seconds: from that second of the orbit on, that radius */
    double alt_speed = 0, alt_period = 0; /* --orbit-speed-alt V S: every S seconds it switches between both speeds */
    int orbit_tos = 0;
    long flags_at[6];      /* --flags-at, up to 6 in rising seconds: from that second of its clock on, those flags */
    uint32_t flags_to[6];
    int flags_ats = 0;
    long world_time = -1, world_weather = 0; /* --world: time of day in game seconds at the first STATE, weather code */
    long away_from = 0, away_to = 0, away_area = 0; /* --area-away: orbit seconds [from, to) in another area */
    int away_at = 0;                                 /* --away-at: the orbit's centre while away */
    float away_x = 0, away_y = 0, away_z = 0;
    char look[W3C_LOOK_SLOTS][W3C_LOOK_NAME + 1] = {{0}}; /* --look: sent one slot per 200 ms while sending STATEs */
    int have_look = 0;
    long look_at = -1, look_at_slot = 0; /* --look-at: from that second of sending on, the slot holds look_at_name */
    const char *look_at_name = "";
    long mob_enc[W3C_MOB_SLOTS]; /* --mobs: encounter and wolves of each pack, up to W3C_MOB_SLOTS */
    int mob_n[W3C_MOB_SLOTS], mob_packs = 0;
    double mobs_until = -1, mob_dead_at = -1, leave_at = -1; /* seconds of its clock; -1 = never */
    long mob_dead_after = 0;                  /* --mob-dead-after: HITs on record 0 before it dies; 0 = never */
    long event_n = 0, event_to = 0; /* --event-send: HITs to send, and to whom */
    long hit_dmg = 0;               /* --hit: damage of the HITs sent to the sender of the last MOBS */
    long hit_effect = 0;            /* --effect: two of every three valid events of --hit are EFFECTs with this code */
    long nest_enc = 0;              /* --nest ENC AT_S: a NEST for encounter 1 (refused), then one for ENC, to the orbited peer */
    double nest_at = 0;
    int nests_sent = 0;
    long mobhit_dmg = 0;            /* --mobhit DMG AT_S: a MOBHIT for mob 65535 (refused), then mob 1 of the first pack */
    double mobhit_at = 0;
    int mobhits_sent = 0;
    long quest_arg[3] = {0, 0, 0}; /* --quest QUEST OBJ STATUS AT_S: two QUESTs to the orbited peer */
    double quest_at = 0;
    int quest_sent = 0;
    struct {
        double at;
        uint8_t kind;
        uint32_t arg[3];
        char name[W3C_EVENT_NAME + 1];
    } sched[32] = {{0}}; /* --duel-at, --gold-at S OP ARG2 ARG3, --reward-at S NAME, --item-at S A ID C NAME, --ping-at, --fasttravel-at: DUEL, GOLD, REWARD, ITEM, PING and FASTTRAVEL events to the orbited peer, in rising S */
    int scheds = 0, scheds_sent = 0;
    for (int i = 1; i < argc; i++) {
        int has_arg = i + 1 < argc;
        if (!strcmp(argv[i], "--silent")) {
            silent = 1;
        } else if (!strcmp(argv[i], "--voice") && has_arg) {
            char *end;
            voice_hz = strtod(argv[++i], &end);
            if (*argv[i] == '\0' || *end != '\0' || !(voice_hz >= 20 && voice_hz <= 20000))
                return usage();
        } else if (!strcmp(argv[i], "--voice-flood") && has_arg) {
            char *end;
            voice_flood = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end != '\0' || voice_flood < 1 || voice_flood > 1000)
                return usage();
        } else if (!strcmp(argv[i], "--record")) {
            record = 1;
        } else if (!strcmp(argv[i], "--early-state")) {
            early_state = 1;
        } else if (!strcmp(argv[i], "--follow")) {
            follow = 1;
        } else if (!strcmp(argv[i], "--list")) {
            list = 1;
        } else if (!strcmp(argv[i], "--join-open")) {
            join_open = 1;
        } else if (!strcmp(argv[i], "--list-flood") && has_arg) {
            char *end;
            flood = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end != '\0' || flood < 1 || flood > 100000)
                return usage();
        } else if (!strcmp(argv[i], "--open") && has_arg) {
            char *end;
            open_area = strtol(argv[++i], &end, 10);
            if (!isdigit((unsigned char)*argv[i]) || *end != '\0' || open_area > 255)
                return usage();
        } else if (!strcmp(argv[i], "--open-until") && has_arg) {
            char *end;
            open_until = strtod(argv[++i], &end);
            if (*argv[i] == '\0' || *end != '\0' || !(open_until >= 0) || open_until > 86400)
                return usage();
        } else if (!strcmp(argv[i], "--bad-cookie")) {
            bad_cookie = 1;
        } else if (!strcmp(argv[i], "--drop-leave")) {
            drop_leave = 1;
        } else if (!strcmp(argv[i], "--bad-token")) {
            bad_token = 1;
        } else if (!strcmp(argv[i], "--mounted") || !strcmp(argv[i], "--swimming") || !strcmp(argv[i], "--sailing")) {
            if (flags)
                return usage(); /* one of them at a time (shared/protocol.h) */
            flags = argv[i][2] == 'm' ? W3C_STATE_MOUNTED : argv[i][3] == 'w' ? W3C_STATE_SWIMMING : W3C_STATE_SAILING;
        } else if (!strcmp(argv[i], "--health") && i + 1 < argc) {
            char *end;
            long pct = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end || pct < 0 || pct > 100)
                return usage();
            health = (uint32_t)pct + 1;
        } else if (!strcmp(argv[i], "--attack") && i + 1 < argc) {
            char *end;
            attack = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end || attack < 0 || attack > (long)W3C_ACTION_THROW)
                return usage();
        } else if (!strcmp(argv[i], "--attack-every") && i + 1 < argc) {
            char *end;
            attack_every = strtod(argv[++i], &end);
            if (*argv[i] == '\0' || *end || !(attack_every >= 0.05 && attack_every <= 60))
                return usage();
        } else if (!strcmp(argv[i], "--event-send") && i + 3 < argc) {
            char *end1, *end2, *end3;
            event_n = strtol(argv[++i], &end1, 10);
            long kind = strtol(argv[++i], &end2, 10);
            event_to = strtol(argv[++i], &end3, 10);
            if (end1 == argv[i - 2] || end2 == argv[i - 1] || end3 == argv[i] || *end1 || *end2 || *end3 || event_n < 1 ||
                event_n > EVENT_MAX_COUNT || kind != W3C_EVENT_HIT || event_to < 1 || event_to > W3C_MAX_PLAYERS)
                return usage();
        } else if (!strcmp(argv[i], "--hit") && has_arg) {
            char *end;
            hit_dmg = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end != '\0' || hit_dmg < 1 || hit_dmg > INT32_MAX)
                return usage();
        } else if (!strcmp(argv[i], "--nest") && i + 2 < argc) {
            char *end, *end2;
            nest_enc = strtol(argv[++i], &end, 10);
            nest_at = strtod(argv[++i], &end2);
            if (*argv[i - 1] == '\0' || *end != '\0' || nest_enc == 0 || nest_enc < INT32_MIN || nest_enc > INT32_MAX ||
                *argv[i] == '\0' || *end2 != '\0' || !(nest_at >= 0) || !isfinite(nest_at))
                return usage();
        } else if (!strcmp(argv[i], "--quest") && i + 4 < argc) {
            char *end[4];
            for (int k = 0; k < 3; k++)
                quest_arg[k] = strtol(argv[i + 1 + k], &end[k], 10);
            quest_at = strtod(argv[i + 4], &end[3]);
            for (int k = 0; k < 4; k++)
                if (*argv[i + 1 + k] == '\0' || *end[k] != '\0')
                    return usage();
            i += 4;
            if (quest_arg[0] < 1 || quest_arg[0] > INT32_MAX || quest_arg[1] < 0 || quest_arg[1] > INT32_MAX ||
                quest_arg[2] < 1 || quest_arg[2] > 3 || !(quest_at >= 0) || !isfinite(quest_at))
                return usage();
        } else if ((!strcmp(argv[i], "--duel-at") || !strcmp(argv[i], "--gold-at")) && i + 4 < argc && scheds < 32) {
            char *end[4];
            unsigned long v[3];
            sched[scheds].kind = argv[i][2] == 'd' ? W3C_EVENT_DUEL : W3C_EVENT_GOLD;
            sched[scheds].at = strtod(argv[i + 1], &end[0]);
            for (int k = 0; k < 3; k++)
                v[k] = strtoul(argv[i + 2 + k], &end[k + 1], 10);
            for (int k = 0; k < 4; k++)
                if (!isdigit((unsigned char)*argv[i + 1 + k]) || *end[k] != '\0' || (k && v[k - 1] > UINT32_MAX)) /* no sign, no space */
                    return usage();
            for (int k = 0; k < 3; k++)
                sched[scheds].arg[k] = (uint32_t)v[k];
            i += 4;
            struct w3c_event e = {.kind = sched[scheds].kind, .arg = {sched[scheds].arg[0], sched[scheds].arg[1], sched[scheds].arg[2]}};
            if (!(sched[scheds].at >= 0) || !isfinite(sched[scheds].at) || (scheds && sched[scheds].at < sched[scheds - 1].at) ||
                !w3c_event_valid(&e))
                return usage();
            scheds++;
        } else if (!strcmp(argv[i], "--item-at") && i + 5 < argc && scheds < 32) {
            char *end[4];
            unsigned long v[3];
            sched[scheds].kind = W3C_EVENT_ITEM;
            sched[scheds].at = strtod(argv[i + 1], &end[0]);
            for (int k = 0; k < 3; k++)
                v[k] = strtoul(argv[i + 2 + k], &end[k + 1], 10);
            for (int k = 0; k < 4; k++)
                if (!isdigit((unsigned char)*argv[i + 1 + k]) || *end[k] != '\0' || (k && v[k - 1] > UINT32_MAX))
                    return usage();
            const char *name = strcmp(argv[i + 5], "-") ? argv[i + 5] : "";
            if (strlen(name) > W3C_EVENT_NAME)
                return usage();
            struct w3c_event e = {.kind = W3C_EVENT_ITEM, .arg = {(uint32_t)v[0], (uint32_t)v[1], (uint32_t)v[2]}};
            strcpy(e.name, name);
            for (int k = 0; k < 3; k++)
                sched[scheds].arg[k] = (uint32_t)v[k];
            strcpy(sched[scheds].name, name);
            i += 5;
            if (!isfinite(sched[scheds].at) || (scheds && sched[scheds].at < sched[scheds - 1].at) || !w3c_event_valid(&e))
                return usage();
            scheds++;
        } else if (!strcmp(argv[i], "--reward-at") && i + 2 < argc && scheds < 32) {
            char *end;
            struct w3c_event e = {.kind = W3C_EVENT_REWARD};
            sched[scheds].kind = W3C_EVENT_REWARD;
            sched[scheds].at = strtod(argv[i + 1], &end);
            if (!isdigit((unsigned char)*argv[i + 1]) || *end != '\0' || strlen(argv[i + 2]) > W3C_EVENT_NAME)
                return usage();
            strcpy(e.name, argv[i + 2]);
            strcpy(sched[scheds].name, argv[i + 2]);
            i += 2;
            if (!isfinite(sched[scheds].at) || (scheds && sched[scheds].at < sched[scheds - 1].at) || !w3c_event_valid(&e))
                return usage();
            scheds++;
        } else if ((!strcmp(argv[i], "--ping-at") || !strcmp(argv[i], "--fasttravel-at")) && scheds < 32 &&
                   i + (argv[i][2] == 'p' ? 4 : 6) < argc) {
            int n = argv[i][2] == 'p' ? 4 : 6; /* S AREA X Y, or S AREA FROM Z X Y */
            char *end[6];
            long v[5];
            sched[scheds].kind = n == 4 ? W3C_EVENT_PING : W3C_EVENT_FASTTRAVEL;
            sched[scheds].at = strtod(argv[i + 1], &end[0]);
            for (int k = 0; k < n - 1; k++)
                v[k] = strtol(argv[i + 2 + k], &end[k + 1], 10);
            for (int k = 0; k < n; k++)
                if (*argv[i + 1 + k] == '\0' || isspace((unsigned char)*argv[i + 1 + k]) || *end[k] != '\0')
                    return usage();
            if (!isdigit((unsigned char)*argv[i + 1]) || v[0] < 1 || v[0] > 255)
                return usage();
            for (int k = 1; k < n - 1; k++)
                if (v[k] < INT32_MIN || v[k] > INT32_MAX)
                    return usage();
            if (n == 4) {
                sched[scheds].arg[0] = (uint32_t)v[0];
                sched[scheds].arg[1] = (uint32_t)(int32_t)v[1];
                sched[scheds].arg[2] = (uint32_t)(int32_t)v[2];
            } else {
                if (v[1] < 1 || v[1] > 255 || v[2] < INT16_MIN || v[2] > INT16_MAX)
                    return usage();
                sched[scheds].arg[0] = (uint32_t)v[0] | (uint32_t)v[1] << 8 | (uint32_t)(uint16_t)(int16_t)v[2] << 16;
                sched[scheds].arg[1] = (uint32_t)(int32_t)v[3];
                sched[scheds].arg[2] = (uint32_t)(int32_t)v[4];
            }
            i += n;
            struct w3c_event e = {.kind = sched[scheds].kind, .arg = {sched[scheds].arg[0], sched[scheds].arg[1], sched[scheds].arg[2]}};
            if (!isfinite(sched[scheds].at) || (scheds && sched[scheds].at < sched[scheds - 1].at) || !w3c_event_valid(&e))
                return usage();
            scheds++;
        } else if (!strcmp(argv[i], "--mobhit") && i + 2 < argc) {
            char *end, *end2;
            mobhit_dmg = strtol(argv[++i], &end, 10);
            mobhit_at = strtod(argv[++i], &end2);
            if (*argv[i - 1] == '\0' || *end != '\0' || mobhit_dmg < 1 || mobhit_dmg > INT32_MAX ||
                *argv[i] == '\0' || *end2 != '\0' || !(mobhit_at >= 0) || !isfinite(mobhit_at))
                return usage();
        } else if (!strcmp(argv[i], "--effect") && has_arg) {
            char *end;
            hit_effect = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end != '\0' || hit_effect < 1 || hit_effect > W3C_EFFECT_STAGGER)
                return usage();
        } else if (!strcmp(argv[i], "--event-loss") && has_arg) {
            char *end;
            event_loss = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end != '\0' || event_loss < 0 || event_loss > 100)
                return usage();
        } else if (!strcmp(argv[i], "--mobs") && i + 2 < argc && mob_packs < W3C_MOB_SLOTS) {
            char *end1, *end2;
            long enc = strtol(argv[++i], &end1, 0);
            long n = strtol(argv[++i], &end2, 10);
            if (end1 == argv[i - 1] || end2 == argv[i] || *end1 || *end2 || enc == 0 || enc < INT32_MIN || enc > UINT32_MAX ||
                n < 1 || n > W3C_MOB_MAX)
                return usage();
            mob_enc[mob_packs] = enc;
            mob_n[mob_packs++] = (int)n;
        } else if ((!strcmp(argv[i], "--mob-radius") || !strcmp(argv[i], "--mob-turn")) && has_arg) {
            char *end;
            double v = strtod(argv[i + 1], &end);
            int radius = argv[i][6] == 'r';
            if (*argv[i + 1] == '\0' || *end != '\0' || !(v > 0) || v > (radius ? 100 : 2))
                return usage();
            if (radius)
                mob_radius = v;
            else
                mob_turn = v;
            i++;
        } else if (!strcmp(argv[i], "--mob-kind") && has_arg) {
            char *end;
            long v = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end != '\0' || v < 1 || v > 255)
                return usage();
            mob_kind = (int)v;
        } else if (!strcmp(argv[i], "--mob-dead-after") && has_arg) {
            char *end;
            mob_dead_after = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end != '\0' || mob_dead_after < 1 || mob_dead_after > 1000)
                return usage();
        } else if ((!strcmp(argv[i], "--mobs-until") || !strcmp(argv[i], "--mob-dead-at") || !strcmp(argv[i], "--leave-at")) && has_arg) {
            char *end;
            double sec = strtod(argv[i + 1], &end);
            if (*argv[i + 1] == '\0' || *end != '\0' || !(sec >= 0) || !isfinite(sec))
                return usage();
            if (argv[i][2] == 'l')
                leave_at = sec;
            else if (argv[i][5] == 's')
                mobs_until = sec;
            else
                mob_dead_at = sec;
            i++;
        } else if (!strcmp(argv[i], "--mob-state") && i + 3 < argc) {
            char *end, *end2, *end3;
            mob_state_bits = strtol(argv[i + 1], &end, 10);
            mob_state_from = strtod(argv[i + 2], &end2);
            mob_state_to = strtod(argv[i + 3], &end3);
            if (*argv[i + 1] == '\0' || *end != '\0' || mob_state_bits < 1 || (mob_state_bits & ~(long)W3C_MOB_STATES) ||
                *argv[i + 2] == '\0' || *end2 != '\0' || *argv[i + 3] == '\0' || *end3 != '\0' || !(mob_state_from >= 0) ||
                !(mob_state_to > mob_state_from) || !isfinite(mob_state_to))
                return usage();
            i += 3;
        } else if (!strcmp(argv[i], "--orbit") && has_arg) {
            char *end;
            orbit_radius = strtod(argv[++i], &end);
            if (*argv[i] == '\0' || *end != '\0' || !(orbit_radius > 0) || !isfinite(orbit_radius))
                return usage();
        } else if (!strcmp(argv[i], "--orbit-peer") && has_arg) {
            char *end;
            orbit_peer = strtol(argv[++i], &end, 10);
            if (!isdigit((unsigned char)*argv[i]) || *end != '\0' || orbit_peer < 1 || orbit_peer > W3C_MAX_PLAYERS)  /* no sign, no space */
                return usage();
        } else if (!strcmp(argv[i], "--world") && i + 2 < argc) {
            char *end1, *end2;
            world_time = strtol(argv[++i], &end1, 10);
            world_weather = strtol(argv[++i], &end2, 10);
            if (end1 == argv[i - 1] || end2 == argv[i] || *end1 || *end2 || world_time < 0 || world_time >= (long)W3C_DAY_SECONDS
                || world_weather < 0 || world_weather > 255)
                return usage();
        } else if (!strcmp(argv[i], "--orbit-to") && i + 2 < argc && orbit_tos < 4) {
            char *end1, *end2;
            double r = strtod(argv[++i], &end1);
            long at = strtol(argv[++i], &end2, 10);
            if (end1 == argv[i - 1] || end2 == argv[i] || *end1 || *end2 || !(r > 0) || !isfinite(r) || at < 0
                || (orbit_tos && at <= orbit_to_at[orbit_tos - 1]))
                return usage();
            orbit_to[orbit_tos] = r;
            orbit_to_at[orbit_tos++] = at;
        } else if (!strcmp(argv[i], "--orbit-speed-alt") && i + 2 < argc) {
            char *end1, *end2;
            alt_speed = strtod(argv[++i], &end1);
            alt_period = strtod(argv[++i], &end2);
            if (end1 == argv[i - 1] || end2 == argv[i] || *end1 || *end2 || !(alt_speed > 0) || !isfinite(alt_speed)
                || !(alt_period >= 0.1) || !isfinite(alt_period))
                return usage();
        } else if (!strcmp(argv[i], "--flags-at") && i + 2 < argc && flags_ats < 6) {
            char *end1, *end2;
            long at = strtol(argv[++i], &end1, 10);
            long f = strtol(argv[++i], &end2, 10);
            if (end1 == argv[i - 1] || end2 == argv[i] || *end1 || *end2 || at < 0
                || (f != 0 && f != W3C_STATE_MOUNTED && f != W3C_STATE_SWIMMING && f != W3C_STATE_SAILING && f != W3C_STATE_SCENE
                    && f != W3C_STATE_STEEL && f != W3C_STATE_SILVER && f != (W3C_STATE_MOUNTED | W3C_STATE_STEEL))
                || (flags_ats && at <= flags_at[flags_ats - 1]))
                return usage();
            flags_at[flags_ats] = at;
            flags_to[flags_ats++] = (uint32_t)f;
        } else if (!strcmp(argv[i], "--away-at") && i + 3 < argc) {
            char *e1, *e2, *e3;
            away_x = strtof(argv[++i], &e1);
            away_y = strtof(argv[++i], &e2);
            away_z = strtof(argv[++i], &e3);
            if (e1 == argv[i - 2] || e2 == argv[i - 1] || e3 == argv[i] || *e1 || *e2 || *e3 || !isfinite(away_x) || !isfinite(away_y) || !isfinite(away_z))
                return usage();
            away_at = 1;
        } else if (!strcmp(argv[i], "--area-away") && i + 3 < argc) {
            char *end1, *end2, *end3;
            away_from = strtol(argv[++i], &end1, 10);
            away_to = strtol(argv[++i], &end2, 10);
            away_area = strtol(argv[++i], &end3, 10);
            if (end1 == argv[i - 2] || end2 == argv[i - 1] || end3 == argv[i] || *end1 || *end2 || *end3 || away_from < 0 || away_to <= away_from || away_area < 1 || away_area > 255)
                return usage();
        } else if ((!strcmp(argv[i], "--look") && i + 2 < argc) || (!strcmp(argv[i], "--look-at") && i + 3 < argc)) {
            int at = argv[i][6] == '-';
            char *end;
            long sec = at ? strtol(argv[++i], &end, 10) : 0;
            if (at && (end == argv[i] || *end || sec < 0))
                return usage();
            long slot = strtol(argv[++i], &end, 10);
            const char *name = argv[++i];
            if (end == argv[i - 1] || *end || slot < 0 || slot >= W3C_LOOK_SLOTS || strlen(name) > W3C_LOOK_NAME)
                return usage();
            for (const char *c = name; *c; c++)
                if (*c < 0x20 || *c > 0x7e)
                    return usage();
            if (at) {
                look_at = sec;
                look_at_slot = slot;
                look_at_name = name;
            } else {
                strcpy(look[slot], name);
            }
            have_look = 1;
        } else if (!strcmp(argv[i], "--orbit-speed") && has_arg) {
            char *end;
            orbit_speed = strtod(argv[++i], &end);
            if (*argv[i] == '\0' || *end != '\0' || !(orbit_speed > 0) || !isfinite(orbit_speed))
                return usage();
        } else if (!strcmp(argv[i], "--port") && has_arg) {
            char *end;
            port = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end != '\0' || port < 1 || port > 65535)
                return usage();
        } else if (!strcmp(argv[i], "--host") && has_arg) {
            if (!isdigit((unsigned char)*argv[i + 1]) || inet_pton(AF_INET, argv[i + 1], &host) != 1)
                return usage();
            host_given = 1;
            i++;
        } else if (!strcmp(argv[i], "--local-port") && has_arg) {
            char *end;
            local_port = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end != '\0' || local_port < 1 || local_port > 65535)
                return usage();
        } else if (!strcmp(argv[i], "--protocol") && has_arg) {
            char *end;
            long v = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end != '\0' || v < 1 || v > 65535)
                return usage();
            protocol = (uint16_t)v;
        } else if (!strcmp(argv[i], "--join-seq") && has_arg) {
            char *end;
            errno = 0;
            unsigned long v = strtoul(argv[++i], &end, 10);
            if (!isdigit((unsigned char)*argv[i]) || *end != '\0' || errno == ERANGE || v > UINT32_MAX)
                return usage();
            join_seq = (uint32_t)v;
        } else if (!strcmp(argv[i], "--session") && has_arg) {
            char *end;
            errno = 0;
            const char *arg = argv[++i];
            int hex = arg[0] == '0' && (arg[1] == 'x' || arg[1] == 'X'); /* 0x + the ini's code, or decimal */
            unsigned long long v = strtoull(hex ? arg + 2 : arg, &end, hex ? 16 : 10);
            if (!isxdigit((unsigned char)arg[hex ? 2 : 0]) || *end != '\0' || errno == ERANGE)
                return usage();
            code = v;
        } else if (!strcmp(argv[i], "--dump") && has_arg) {
            dump = fopen(argv[++i], "wb");
            if (!dump) {
                perror("fakeclient: --dump");
                return 1;
            }
        } else if (!strcmp(argv[i], "--flag-toggle") && has_arg) {
            char *end;
            toggle = strtod(argv[++i], &end);
            if (*argv[i] == '\0' || *end != '\0' || !(toggle > 0) || !isfinite(toggle))
                return usage();
        } else if (!strcmp(argv[i], "--time-scale") && has_arg) {
            char *end;
            time_scale = strtod(argv[++i], &end);
            if (*argv[i] == '\0' || *end != '\0' || !(time_scale > 0 && time_scale <= 10))
                return usage();
        } else if (!strcmp(argv[i], "--rate") && has_arg) {
            char *end;
            rate = strtol(argv[++i], &end, 10);
            if (*argv[i] == '\0' || *end != '\0' || rate < 1 || rate > 1000)
                return usage();
        } else if (!strcmp(argv[i], "--seconds") && has_arg) {
            seconds = atol(argv[++i]);
        } else if (!strcmp(argv[i], "--version") && has_arg) {
            unsigned a, b, c;
            if (sscanf(argv[++i], "%u.%u.%u", &a, &b, &c) != 3 || a > 255 || b > 255 || c > 255)
                return usage();
            mod_version = (a << 16) | (b << 8) | c;
        } else {
            return usage();
        }
    }
    if (((toggle > 0 || flags_ats) && flags) || (toggle > 0 && flags_ats) || (record && (silent || orbit_radius)) || (mob_packs && (silent || record)) || ((event_n || event_loss || hit_dmg) && (silent || record)) || (!mob_packs && (mobs_until >= 0 || mob_dead_at >= 0 || mob_dead_after || mob_state_bits)) || (mob_state_bits && mob_n[0] < 2) || (hit_effect && !hit_dmg) || (mob_dead_at >= 0 && mob_dead_after) || (orbit_speed && !orbit_radius) || (away_area && !orbit_radius) || (away_at && !away_area)
        || (attack_every > 0 && attack < 0) || (orbit_tos && !orbit_radius) || (alt_period && (!orbit_radius || orbit_tos)) || (nest_enc && (!orbit_radius || silent)) || (mobhit_dmg && (!orbit_radius || !mob_packs)) || (quest_arg[0] && (!orbit_radius || silent)) || (scheds && (!orbit_radius || silent)) || (orbit_peer && !orbit_radius) || (early_state && !orbit_radius) || (leave_at >= 0 && (silent || record)))
        return usage();
    if ((voice_hz > 0 && voice_flood) || ((voice_hz > 0 || voice_flood) && (silent || record)))
        return usage();
    if (list + join_open + (flood > 0) > 1 || ((list || flood) && (open_area >= 0 || silent || record)) || (open_until >= 0 && open_area < 0) || (open_area >= 0 && silent))
        return usage();
    if (local_port && host_given && host.s_addr != htonl(INADDR_LOOPBACK))
        return usage(); /* --local-port binds loopback: it reaches only a loopback relay */
    if (!attack_every)
        attack_every = 2.0;
    if (!orbit_speed)
        orbit_speed = 1.6;
    setvbuf(stdout, NULL, _IOLBF, 0);
    struct sockaddr_in relay = {.sin_family = AF_INET, .sin_port = htons((uint16_t)port)};
    relay.sin_addr = host;
    sock = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in local = {.sin_family = AF_INET, .sin_port = htons((uint16_t)local_port)};
    local.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (sock < 0 || (local_port && bind(sock, (struct sockaddr *)&local, sizeof local) < 0) || connect(sock, (struct sockaddr *)&relay, sizeof relay) < 0) {
        perror("fakeclient: socket/connect");
        return 1;
    }
    if (flood) {
        list_flood(flood);
        return 0;
    }
    if (list || join_open) {
        struct w3c_packet w;
        if (!list_worlds(&w)) {
            printf("NOREPLY\n");
            return 4;
        }
        print_worlds(&w);
        if (list)
            return 0;
        if (!w.worlds.count) {
            printf("NO-WORLD\n");
            return 4;
        }
        code = w.worlds.entry[0].code;
    }
    w3c_derive_keys(&keys, code);
    session = (uint32_t)keys.routing;
    session_hi = (uint32_t)(keys.routing >> 32);
    printf("HINT %04x\n", (unsigned)(keys.routing >> 48)); /* what the relay logs for this session */

    own_id = (uint8_t)join();
    printf("ACK %d\n", own_id);
    if (!w3c_sender_member(&tx, token, random_bytes)) {
        perror("fakeclient: getrandom"); /* never a guessable instance */
        return 1;
    }
    printf("INSTANCE %08x\n", (unsigned)w3c_get_u32(tx.instance)); /* tests: a peer binds a new instance of ours by this echo */
    uint64_t sent_token = bad_token ? token ^ 1 : token;

    uint32_t sent = 0, voices = 0;
    struct w3c_packet centre = {0};  /* --early-state sends before it is heard */
    int have_centre = 0;
    float own_x = 0, own_y = 0, own_z = 0; /* the position of our last STATE: the mobs orbit it */
    double state_t = 0;                   /* the clock of that STATE */
    int mob_next = W3C_MOB_SLOTS - 1;     /* the pack sent last */
    int64_t next_mobs = 0, next_event = 0;
    int event_last = 0;       /* the peer an EVENT packet went to last */
    long events_queued = 0;
    uint32_t hit_from = 0, hit_enc = 0, hit_id = 0; /* --hit: the last MOBS and its first live record (0 none) */
    long hits_sent = 0;
    int64_t next_hit = 0;
    int64_t end = now_ms() + seconds * 1000, next_tick = now_ms(), next_ping = now_ms(), start = now_ms();
    const int64_t voice_start = start; /* start is reset at the first STATE of an orbit centre; the voice schedule must not jump */
    int64_t next_voice = start, next_open = start, open_end = open_until < 0 ? INT64_MAX : start + (int64_t)(open_until * 1000);
    while (now_ms() < end) {
        if (open_area >= 0 && now_ms() >= next_open && now_ms() < open_end) {
            struct w3c_packet open = {.type = W3C_OPEN, .token = sent_token, .open = {.code = code, .area = (uint8_t)open_area}};
            send_packet(&open);
            next_open += 1000;
        }
        if ((record || (orbit_radius && !have_centre)) && now_ms() >= next_ping) { /* keep membership while the peer loads */
            struct w3c_packet ping = {.type = W3C_PING, .token = sent_token};
            send_packet(&ping);
            next_ping += 1000;
        }
        if ((voice_hz > 0 || voice_flood) && now_ms() >= next_voice) { /* seq +1 per frame, from the ACK on */
            struct w3c_packet v = {.type = W3C_VOICE, .token = sent_token};
            v.voice.seq = (uint16_t)++voices;
            v.voice.len = (uint16_t)(voice_flood ? 1 : encode_tone(voice_hz, v.voice.data));
            if (!v.voice.len)
                return 1;
            next_voice = voice_start + (int64_t)voices * 1000 / (voice_flood ? voice_flood : 1000 / W3C_VOICE_FRAME_MS);
            send_sealed(&v);
        }
        if (!silent && !record && (!orbit_radius || have_centre || early_state) && now_ms() >= next_tick) {
            double t = (double)sent / rate * time_scale;
            struct w3c_packet s = {.type = W3C_STATE, .seq = ++sent, .token = sent_token};
            if (orbit_radius && have_centre) {
                double r = orbit_radius, from = 0, angle = 0, v = orbit_speed; /* the angle sums each stretch: no jump */
                for (int k = 0; k < orbit_tos && t >= orbit_to_at[k]; k++) {
                    angle += (orbit_to_at[k] - from) * orbit_speed / r;
                    from = orbit_to_at[k];
                    r = orbit_to[k];
                }
                if (alt_period) { /* n whole periods, the even ones at --orbit-speed, then the current one */
                    double n = floor(t / alt_period), odd = floor(n / 2);
                    v = n - 2 * odd > 0.5 ? alt_speed : orbit_speed;
                    from = n * alt_period;
                    angle = ((n - odd) * orbit_speed + odd * alt_speed) * alt_period / r;
                }
                angle += (t - from) * v / r;
                s.state = centre.state;
                s.state.x += (float)(r * cos(angle));
                s.state.y += (float)(r * sin(angle));
                s.state.yaw = (float)(angle * 180 / PI); /* the game's heading: degrees counter-clockwise from +Y */
                s.state.speed = (float)v;
            } else {
                s.state.x = (float)(5 * cos(t));
                s.state.y = (float)(5 * sin(t));
                s.state.yaw = (float)(t * 180 / PI);
                s.state.speed = 5; /* radius 5 m, 1 rad/s */
            }
            memcpy(s.state.echo, heard, sizeof heard);
            s.state.echo[own_id - 1] = 0;
            s.state.flags = flags; /* the orbit centre is the peer's STATE, flags included */
            for (int k = 0; k < flags_ats && t >= flags_at[k]; k++)
                s.state.flags = flags_to[k];
            if (toggle > 0)
                s.state.flags = fmod(t, 2 * toggle) < toggle ? W3C_STATE_MOUNTED : 0;
            s.state.flags |= health << W3C_STATE_HEALTH_SHIFT;
            /* action n (1, 2, ...) at n * attack_every s (1e-9: 0.3 / 0.1 must be 3, not 2.999...); with --attack 0 the
               kinds go 1, 2, 3 per action, or per second of the action's time when actions come faster, so a puppet
               that plays one per 0.4 s sees all three */
            if (attack >= 0 && t + 1e-9 >= attack_every) {
                uint32_t n = (uint32_t)(t / attack_every + 1e-9);
                uint32_t step = attack_every < 1.0 ? (uint32_t)(n * attack_every + 1e-9) : n - 1;
                uint32_t kind = attack ? (uint32_t)attack : step % W3C_ACTION_THROW + 1;
                s.state.flags |= kind << W3C_STATE_ACTION_SHIFT | (n & 0xffu) << W3C_STATE_ACTION_SEQ_SHIFT;
            }
            s.state.time = 0;      /* unknown, as is the weather, unless --world */
            s.state.weather = 0;
            if (world_time >= 0) { /* the clock runs as the game's by default: 15 game seconds a second */
                s.state.time = (uint32_t)((world_time + (long)(t * 15)) % (long)W3C_DAY_SECONDS) + 1;
                s.state.weather = (uint32_t)world_weather;
            }
            if (away_area && t >= away_from && t < away_to) {
                s.state.area = (uint32_t)away_area; /* gone to another area, still sending */
                if (away_at) { /* --away-at: the same orbit round that point */
                    s.state.x += away_x - centre.state.x;
                    s.state.y += away_y - centre.state.y;
                    s.state.z = away_z;
                }
            }
            own_x = s.state.x;
            own_y = s.state.y;
            own_z = s.state.z;
            state_t = t;
            if (sent == 1)
                printf("SELF %.3f %.3f %.3f\n", s.state.x, s.state.y, s.state.z);
            send_sealed(&s);
            if (look_at >= 0 && t >= look_at) {
                strcpy(look[look_at_slot], look_at_name);
                look_at = -1;
                printf("LOOK-CHANGED %ld\n", look_at_slot);
            }
            if (have_look && sent % 4 == 0) {
                struct w3c_packet l = {.type = W3C_LOOK, .seq = sent, .token = sent_token};
                l.look.slot = (uint8_t)((sent / 4 - 1) % W3C_LOOK_SLOTS); /* slot 0 first */
                strcpy(l.look.name, look[l.look.slot]);
                send_sealed(&l);
            }
            next_tick = start + (int64_t)sent * 1000 / rate; /* from the start: no rounding drift at any rate */
        }
        if (mob_dead_after && mob_dead_at < 0 && hits_on_first >= mob_dead_after)
            mob_dead_at = state_t; /* dead from now on */
        if (leave_at >= 0 && sent > 0 && state_t >= leave_at)
            break; /* --leave-at: LEAVE now, as a player who quits */
        int mobs_on = mob_packs && sent > 0 && (mobs_until < 0 || state_t < mobs_until);
        if (mobs_on && now_ms() >= next_mobs) {
            mob_next = (mob_next + 1) % mob_packs;
            send_pack(mob_next, mob_enc[mob_next], mob_n, mob_dead_at, state_t, own_x, own_y, own_z, sent_token);
            next_mobs = next_mobs ? next_mobs + MOBS_INTERVAL_MS : now_ms() + MOBS_INTERVAL_MS;
        }
        if (!silent && !record && now_ms() >= next_event) {
            if (event_n && heard[event_to - 1]) { /* TO's instance is known: bind, queue what is left */
                struct w3c_rel_peer *to = &rel.peer[event_to];
                if (w3c_rel_key(to, w3c_get_u32(tx.instance), heard[event_to - 1])) {
                    fprintf(stderr, "fakeclient: --event-send: the target's instance changed, events in flight dropped\n");
                    return 1;
                }
                for (uint32_t arg[3]; events_queued < event_n;) {
                    long i = events_queued + 1;
                    arg[0] = (uint32_t)((i - 1) % 0xffff + 1);
                    arg[1] = (uint32_t)i;
                    arg[2] = (uint32_t)(i % 1000);
                    if (!w3c_rel_send(to, W3C_EVENT_HIT, arg, NULL))
                        break;
                    events_queued++;
                }
            }
            if (hit_id && heard[hit_from - 1] && now_ms() >= next_hit) { /* the sender's instance is known */
                struct w3c_rel_peer *to = &rel.peer[hit_from];
                if (w3c_rel_key(to, w3c_get_u32(tx.instance), heard[hit_from - 1])) {
                    fprintf(stderr, "fakeclient: --hit: the target's instance changed, events in flight dropped\n");
                    return 1;
                }
                int effect = hit_effect && hits_sent >= 2 && (hits_sent - 2) % 3 != 2; /* EFFECT, EFFECT, HIT, ... */
                uint32_t arg[3] = {hits_sent == 1 ? 0xffff : hit_id, hits_sent == 0 ? 1 : hit_enc,
                                   effect ? (uint32_t)hit_effect : (uint32_t)hit_dmg};
                /* the first two must be refused: unknown pack, unknown mob */
                if (w3c_rel_send(to, effect ? W3C_EVENT_EFFECT : W3C_EVENT_HIT, arg, NULL)) {
                    hits_sent++;
                    next_hit = now_ms() + 500;
                }
            }
            if (nest_enc && nests_sent < 2 && have_centre && heard[centre.player - 1] && state_t >= nest_at) {
                struct w3c_rel_peer *to = &rel.peer[centre.player];
                if (w3c_rel_key(to, w3c_get_u32(tx.instance), heard[centre.player - 1])) {
                    fprintf(stderr, "fakeclient: --nest: the target's instance changed, events in flight dropped\n");
                    return 1;
                }
                uint32_t arg[3] = {nests_sent == 0 ? 1 : (uint32_t)(int32_t)nest_enc, 0, 0}; /* the first must be refused */
                if (w3c_rel_send(to, W3C_EVENT_NEST, arg, NULL))
                    nests_sent++;
            }
            if (quest_arg[0] && quest_sent < 2 && have_centre && heard[centre.player - 1] && state_t >= quest_at) {
                struct w3c_rel_peer *to = &rel.peer[centre.player];
                if (w3c_rel_key(to, w3c_get_u32(tx.instance), heard[centre.player - 1])) {
                    fprintf(stderr, "fakeclient: --quest: the target's instance changed, events in flight dropped\n");
                    return 1;
                }
                /* the first for a title no game has (refused as unknown-title by a member) */
                uint32_t arg[3] = {quest_sent == 0 ? INT32_MAX : (uint32_t)quest_arg[0], (uint32_t)quest_arg[1], (uint32_t)quest_arg[2]};
                if (w3c_rel_send(to, W3C_EVENT_QUEST, arg, NULL))
                    quest_sent++;
            }
            while (scheds_sent < scheds && have_centre && heard[centre.player - 1] && state_t >= sched[scheds_sent].at) {
                struct w3c_rel_peer *to = &rel.peer[centre.player];
                if (w3c_rel_key(to, w3c_get_u32(tx.instance), heard[centre.player - 1])) {
                    fprintf(stderr, "fakeclient: --duel-at/--gold-at/--reward-at/--item-at/--ping-at/--fasttravel-at: the target's instance changed, events in flight dropped\n");
                    return 1;
                }
                if (!w3c_rel_send(to, sched[scheds_sent].kind, sched[scheds_sent].arg, sched[scheds_sent].name))
                    break; /* the window is full: again next tick */
                scheds_sent++;
            }
            if (mobhit_dmg && mobhits_sent < 2 && have_centre && heard[centre.player - 1] && state_t >= mobhit_at) {
                struct w3c_rel_peer *to = &rel.peer[centre.player];
                if (w3c_rel_key(to, w3c_get_u32(tx.instance), heard[centre.player - 1])) {
                    fprintf(stderr, "fakeclient: --mobhit: the target's instance changed, events in flight dropped\n");
                    return 1;
                }
                /* the first must be refused: no such mob */
                uint32_t arg[3] = {mobhits_sent == 0 ? 65535 : 1, (uint32_t)mob_enc[0], (uint32_t)mobhit_dmg};
                if (w3c_rel_send(to, W3C_EVENT_MOBHIT, arg, NULL))
                    mobhits_sent++;
            }
            send_event_due(&event_last, sent_token);
            next_event = now_ms() + W3C_EVENT_INTERVAL_MS;
            if (event_n && events_queued == event_n && rel.peer[event_to].base == rel.peer[event_to].next) {
                printf("EVENTS-ACKED %ld\n", event_n);
                break;
            }
        }
        struct w3c_packet r;
        int64_t wake = silent || record || next_tick > end ? end : next_tick;
        if (mobs_on && next_mobs < wake)
            wake = next_mobs;
        if (record || (orbit_radius && !have_centre))
            wake = next_ping < end ? next_ping : end;
        if (open_area >= 0 && next_open < open_end && next_open < wake)
            wake = next_open;
        if ((voice_hz > 0 || voice_flood) && next_voice < wake)
            wake = next_voice;
        if (!silent && !record && next_event < wake)
            wake = next_event;
        if (receive(&r, wake - now_ms())) {
            print_packet(&r);
            if (hit_dmg && r.type == W3C_MOBS && r.player >= 1 && r.player <= W3C_MAX_PLAYERS) {
                hit_from = r.player;
                hit_enc = r.mobs.encounter;
                hit_id = 0;
                for (int i = r.mobs.count - 1; i >= 0; i--)
                    if (r.mobs.rec[i].hp > 0)
                        hit_id = r.mobs.rec[i].id;
            }
            if (orbit_radius && !have_centre && r.type == W3C_STATE && (!orbit_peer || r.player == orbit_peer)) {
                centre = r;
                have_centre = 1;
                if (!early_state)
                    next_tick = start = now_ms(); /* STATEs start now: none went out before the centre */
            } else if (orbit_radius && r.type == W3C_STATE && r.player == centre.player && r.state.area != 0 && r.state.area != centre.state.area) {
                centre = r; /* the peer changed area or world: follow it there */
                printf("RECENTRE %u\n", (unsigned)r.state.area);
            } else if (follow && orbit_radius && r.type == W3C_STATE && r.player == centre.player &&
                       hypotf(r.state.x - centre.state.x, r.state.y - centre.state.y) > 50) {
                centre = r; /* the peer was moved (a test spot): orbit it there */
                printf("RECENTRE-MOVE\n");
            }
        }
    }
    if (!silent && !record) {
        struct w3c_packet leave = {.type = W3C_LEAVE, .token = sent_token};
        send_packet(&leave);
    }
    printf("SENT %u\n", sent);
    return 0;
}
