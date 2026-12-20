#include "net.h"

#include <winsock2.h>
#include <windows.h>
#include <bcrypt.h>
#include <math.h>
#include <ws2tcpip.h>

#include "backup.h"
#include "log.h"
#include "session.h"

#define JOIN_INTERVAL_MS 500
#define UNREACHABLE_JOIN_INTERVAL_MS 2000
#define FULL_JOIN_INTERVAL_MS 5000 /* rejected full: a slot frees when someone leaves or times out */
#define VERSION_JOIN_INTERVAL_MS 30000 /* rejected version: the relay (or our mod) may be updated; a forged REJECT is not final */
#define PING_INTERVAL_MS 1000
#define STATE_INTERVAL_MS 50  /* 20 Hz */
#define STATE_MAX_AGE_MS 500  /* older script state is not sent */
#define MOBS_INTERVAL_MS 50   /* one slot per MOBS, round robin over the active slots */
#define LOOK_INTERVAL_MS 200  /* one slot per LOOK: every slot once in W3C_LOOK_SLOTS * 200 ms */
#define RECV_TIMEOUT_MS 10
#define RESOLVE_RETRY_MS 5000
#define UNREACHABLE_RESOLVE_MS 30000 /* the relay may have moved: look its name up again this often */
#define LIST_RESEND_MS 1000   /* a LIST without an answer is sent once more after this */
#define LIST_GIVE_UP_MS 3000  /* then the browse has no answer */
#define OPEN_MAX_AGE_MS 60000 /* no OPEN once the scripts went quiet this long (the player quit to the main menu) */

/* Latest local state from the scripts; updated_ms == 0 means never written. W3C_SetState fills it under lock. */
struct local_state {
    float x, y, z, yaw, speed;
    uint32_t area, flags, time, weather;
    uint64_t updated_ms;
};

/* A local mobs slot from the scripts; updated_ms == 0 means inactive. W3C_SetMob stages records, W3C_SetMobs then publishes them
 * into body under lock. */
struct local_mobs {
    struct w3c_mobs body;    /* what the net thread sends */
    struct w3c_mobs staging; /* only rec[] is used: the records of the frame being written, never sent */
    uint64_t updated_ms;
};

static SRWLOCK lock = SRWLOCK_INIT;
static struct w3c_session session;     /* guarded by lock */
static struct local_state local_state; /* guarded by lock */
static char local_look[W3C_LOOK_SLOTS][W3C_LOOK_NAME + 1]; /* guarded by lock; W3C_SetLook fills it */
static uint32_t local_look_set;                            /* guarded by lock: bit per slot the scripts set */
static struct local_mobs local_mobs[W3C_MOB_SLOTS];        /* guarded by lock */
/* Encoded frames from the voice thread (net_voice_send) waiting for the network thread; a full queue drops its oldest. */
#define VOICE_TX_QUEUE 4
static struct {
    uint16_t len;
    uint8_t data[W3C_VOICE_OPUS_MAX];
} voice_tx[VOICE_TX_QUEUE];
static unsigned voice_tx_head, voice_tx_count; /* guarded by lock */
static uint16_t voice_seq;                     /* frame seq of the next VOICE, +1 per frame sent: network thread only */

static SOCKET sock = INVALID_SOCKET;
static char relay_name[W3C_RELAY_NAME_SIZE]; /* from the config: IPv4 literal or host name */
static uint16_t relay_port;
static struct sockaddr_in relay_addr; /* the resolved relay_name; the socket is connected to it */
static uint64_t session_id; /* the session code, never on the wire; 0 = none */
static struct w3c_keys keys; /* derived from session_id: the key and the routing id (header session = its low half,
                              * JOIN_COOKIE carries the high half); the network thread only, after net_start */
static struct w3c_sender tx; /* sealing of STATE, LOOK, MOBS and EVENT, network thread only */
/* Requests from the scripts (W3C_Join, W3C_Leave, W3C_NewSession), guarded by lock: the network thread acts on them.
 * code is the session the scripts see (W3C_CodeQuarter): the configured one, then the last one asked for. */
enum { REQ_NONE, REQ_JOIN, REQ_LEAVE };
static int request;
static uint64_t code;
static int net_running; /* guarded by lock: the network thread was started (the relay is configured) */
static uint32_t seq; /* JOIN: join request id; later packets: send counter */
/* The code the player opened to the list (W3C_SetOpen), guarded by lock. Latched: OPEN goes out only while it equals
 * session_id, and every session change clears it, so a closed session's code never reaches the wire. */
static uint64_t open_code;
/* The last Browse (W3C_ListWorlds), guarded by lock. state: -1 pending, -2 no answer, >= 0 the number of entries. */
static struct {
    int state, sends;
    uint32_t seq[2]; /* of the LIST and its resend of this Browse: the only answers taken */
    uint64_t started_ms;
    struct {
        uint64_t code;
        uint8_t area, players;
    } entry[W3C_WORLDS_MAX];
} worlds = {.state = -2};

static void send_packet(struct w3c_packet *p)
{
    uint8_t buf[W3C_MAX_PACKET];
    p->mod_version = W3C_MOD_VERSION;
    p->session = (uint32_t)keys.routing;
    p->seq = seq++;
    size_t len = w3c_encode(p, buf, sizeof buf);
    if (len > 0) {
        send(sock, (const char *)buf, (int)len, 0); /* connected to the relay in net_thread */
    }
}

/* An OPEN with the code of the session the player opened: the one place a code goes on the wire, and only while it is
 * the current session's (a closed session sends nothing). */
static void send_open(uint8_t own_id, uint64_t token)
{
    struct w3c_packet open = {.type = W3C_OPEN, .player = own_id, .token = token};
    AcquireSRWLockShared(&lock);
    open.open.code = open_code;
    open.open.area = (uint8_t)(local_state.area > 255 ? 255 : local_state.area);
    uint64_t updated = local_state.updated_ms;
    int send = open_code != 0 && open_code == session_id && updated != 0 && GetTickCount64() - updated < OPEN_MAX_AGE_MS;
    ReleaseSRWLockShared(&lock);
    if (send) {
        send_packet(&open);
    }
}

/* Seals p (a STATE, LOOK or MOBS with its body filled in) with the next counter and sends it. */
static void send_sealed(struct w3c_packet *p, uint8_t own_id)
{
    p->player = own_id; /* part of the associated data: the relay stamps the same id */
    w3c_seal_next(p, &keys, &tx);
    send_packet(p);
}

static void send_state(uint64_t token, uint8_t own_id)
{
    struct w3c_packet p = {.type = W3C_STATE, .token = token};
    AcquireSRWLockShared(&lock);
    p.state.x = local_state.x;
    p.state.y = local_state.y;
    p.state.z = local_state.z;
    p.state.yaw = local_state.yaw;
    p.state.speed = local_state.speed;
    p.state.area = local_state.area;
    p.state.flags = local_state.flags;
    p.state.time = local_state.time;
    p.state.weather = local_state.weather;
    session_echo(&session, p.state.echo);
    uint64_t updated = local_state.updated_ms;
    ReleaseSRWLockShared(&lock);
    if (updated != 0 && GetTickCount64() - updated < STATE_MAX_AGE_MS) {
        send_sealed(&p, own_id);
    }
}

/* Sends every frame the voice thread queued (W3C_VOICE_FRAME_MS apart, so one or two per call). */
static void send_voice(uint64_t token, uint8_t own_id)
{
    for (;;) {
        struct w3c_packet p = {.type = W3C_VOICE, .token = token};
        AcquireSRWLockExclusive(&lock);
        int have = voice_tx_count > 0;
        if (have) {
            p.voice.len = voice_tx[voice_tx_head].len;
            memcpy(p.voice.data, voice_tx[voice_tx_head].data, sizeof p.voice.data);
            voice_tx_head = (voice_tx_head + 1) % VOICE_TX_QUEUE;
            voice_tx_count--;
        }
        ReleaseSRWLockExclusive(&lock);
        if (!have) {
            return;
        }
        p.voice.seq = voice_seq++;
        send_sealed(&p, own_id);
    }
}

static void send_look(uint64_t token, uint8_t own_id, int slot)
{
    struct w3c_packet p = {.type = W3C_LOOK, .token = token};
    p.look.slot = (uint8_t)slot;
    AcquireSRWLockShared(&lock);
    int set = (local_look_set >> slot) & 1u; /* a slot the scripts have not set yet is not sent as empty */
    memcpy(p.look.name, local_look[slot], sizeof p.look.name);
    uint64_t updated = local_state.updated_ms;
    ReleaseSRWLockShared(&lock);
    if (set && updated != 0 && GetTickCount64() - updated < STATE_MAX_AGE_MS) { /* in the world, as for STATE */
        send_sealed(&p, own_id);
    }
}

/* The next complete slot after *slot (round robin), sent as a MOBS; nothing if none is. A pack the scripts have not filled
 * yet (an id or template 0 within count) is skipped: the receiver would drop it. */
static void send_mobs(uint64_t token, uint8_t own_id, int *slot)
{
    struct w3c_packet p = {.type = W3C_MOBS, .token = token};
    int found = 0;
    AcquireSRWLockShared(&lock);
    uint64_t now = GetTickCount64(); /* under the lock: net_set_mobs cannot stamp a time after it */
    for (int n = 1; n <= W3C_MOB_SLOTS && !found; n++) {
        int s = (*slot + n) % W3C_MOB_SLOTS;
        const struct local_mobs *lm = &local_mobs[s];
        if (lm->updated_ms == 0 || now - lm->updated_ms >= STATE_MAX_AGE_MS)
            continue;
        int complete = 1;
        for (int i = 0; i < lm->body.count; i++)
            complete &= lm->body.rec[i].id != 0 && lm->body.rec[i].template != 0;
        if (!complete)
            continue;
        found = 1;
        *slot = s;
        p.mobs = lm->body;
    }
    ReleaseSRWLockShared(&lock);
    if (!found)
        return;
    for (int i = p.mobs.count; i < W3C_MOB_MAX; i++)
        memset(&p.mobs.rec[i], 0, sizeof p.mobs.rec[i]);
    send_sealed(&p, own_id);
}

/* One due packet (data, retransmission or ack) to one peer; drops of restarted streams are logged. */
static void send_event(uint64_t token, uint8_t own_id, int *last)
{
    struct w3c_packet p = {.type = W3C_EVENT, .token = token};
    AcquireSRWLockExclusive(&lock);
    int to = session_event_poll(&session, last, (uint32_t)GetTickCount64(), &p.event);
    int drops = session_take_event_drops(&session);
    ReleaseSRWLockExclusive(&lock);
    if (to != 0) {
        send_sealed(&p, own_id);
    }
    if (drops > 0) {
        log_line("net: %d events dropped (a membership changed)", drops);
    }
}

/* The LIST of a Browse: sent at once, once more after LIST_RESEND_MS. net_worlds gives up. Works in any status. */
static void send_list_due(uint64_t now)
{
    AcquireSRWLockExclusive(&lock);
    if (worlds.state == -1 &&
        (worlds.sends == 0 || (worlds.sends == 1 && now - worlds.started_ms >= LIST_RESEND_MS))) {
        struct w3c_packet list = {.type = W3C_LIST};
        send_packet(&list);
        worlds.seq[worlds.sends++] = list.seq;
    }
    ReleaseSRWLockExclusive(&lock);
}

/* The answer to our last LIST, without our own session; the codes are never logged. */
static void take_worlds(const struct w3c_packet *p)
{
    int count = -1;
    AcquireSRWLockExclusive(&lock);
    int ours = worlds.sends >= 1 && (p->seq == worlds.seq[0] || (worlds.sends == 2 && p->seq == worlds.seq[1]));
    if (worlds.state == -1 && ours && GetTickCount64() - worlds.started_ms < LIST_GIVE_UP_MS) {
        count = 0;
        for (int i = 0; i < p->worlds.count; i++) {
            if (session.status == W3C_OFF || p->worlds.entry[i].code != session_id) { /* not the session we are in */
                worlds.entry[count].code = p->worlds.entry[i].code;
                worlds.entry[count].area = p->worlds.entry[i].area;
                worlds.entry[count].players = p->worlds.entry[i].players;
                count++;
            }
        }
        worlds.state = count;
    }
    ReleaseSRWLockExclusive(&lock);
    if (count >= 0) {
        log_line("worlds %d", count);
    }
}

static void receive_one(void)
{
    uint8_t buf[W3C_MAX_PACKET + 1]; /* one spare byte: a datagram that fills it is too long for w3c_decode */
    int n = recv(sock, (char *)buf, sizeof buf, 0);
    struct w3c_packet p;
    if (n < 0) {
        int err = WSAGetLastError();
        /* Winsock fails an oversized datagram with WSAEMSGSIZE (no truncated length) and reports an ICMP unreachable
         * as WSAECONNRESET: each is one dropped datagram, and sleeping on them would let a flood of either stall us */
        if (err != WSAETIMEDOUT && err != WSAEMSGSIZE && err != WSAECONNRESET)
            Sleep(RECV_TIMEOUT_MS); /* an error that returns at once must not spin a core */
        return;
    }
    if (n == 0 || w3c_decode(buf, (size_t)n, &p) != 0) {
        return; /* malformed: drop silently */
    }
    if (p.type == W3C_WORLDS) { /* before session_on_packet: it drops everything while off or for another session */
        take_worlds(&p);
        return;
    }
    AcquireSRWLockExclusive(&lock);
    int failed = session_on_packet(&session, &p, (uint32_t)GetTickCount64());
    int silent = session_take_echo_report(&session);
    ReleaseSRWLockExclusive(&lock);
    if (failed != 0) {
        log_line("net: p=%d fails authentication (another code, or not a member)", failed);
    }
    if (silent != 0) {
        log_line("net: p=%d sends without our echo for %d s (it does not hear us, or a replay)", silent,
                 W3C_PEER_TIMEOUT_MS / 1000);
    }
}

/* The instance of a membership: never guessable, a repeated one reuses nonces. */
static int random_bytes(uint8_t *buf, size_t n)
{
    return BCRYPT_SUCCESS(BCryptGenRandom(NULL, buf, (ULONG)n, BCRYPT_USE_SYSTEM_PREFERRED_RNG));
}

/* A failed startup must show as off to the scripts, not as joining forever. */
static void set_status_off(void)
{
    AcquireSRWLockExclusive(&lock);
    session_start(&session, &keys, (uint32_t)GetTickCount64()); /* no player id, no peers */
    session.status = W3C_OFF;
    net_running = 0; /* the thread is gone: join requests can no longer be served */
    w3c_wipe_keys(&keys);
    request = REQ_NONE;
    ReleaseSRWLockExclusive(&lock);
}

/* DNS can block for seconds: only the network thread resolves. A literal resolves without a lookup. */
static int resolve_relay(struct sockaddr_in *out)
{
    struct addrinfo hints = {.ai_family = AF_INET, .ai_socktype = SOCK_DGRAM, .ai_protocol = IPPROTO_UDP}, *res;
    if (getaddrinfo(relay_name, NULL, &hints, &res) != 0) {
        return 0;
    }
    *out = *(const struct sockaddr_in *)res->ai_addr;
    out->sin_port = htons(relay_port);
    freeaddrinfo(res);
    /* a blocking resolver answers 0.0.0.0; connect() to it, to broadcast or to multicast would leave no relay */
    static uint32_t last_rejected; /* logged once per address, not on every retry */
    const uint8_t *b = (const uint8_t *)&out->sin_addr;
    if (b[0] == 0 || b[0] >= 224) {
        uint32_t key = out->sin_addr.s_addr != 0 ? out->sin_addr.s_addr : 1; /* 0 means none logged yet */
        if (key != last_rejected) {
            log_line("relay %s -> %u.%u.%u.%u rejected", relay_name, b[0], b[1], b[2], b[3]);
        }
        last_rejected = key;
        return 0;
    }
    return 1;
}

/* Connects the socket to addr: from then on datagrams from any other address are discarded. */
static int use_relay(const struct sockaddr_in *addr)
{
    const uint8_t *b = (const uint8_t *)&addr->sin_addr;
    if (connect(sock, (const struct sockaddr *)addr, sizeof *addr) != 0) {
        return 0;
    }
    relay_addr = *addr;
    log_line("relay %s -> %u.%u.%u.%u", relay_name, b[0], b[1], b[2], b[3]);
    return 1;
}

/* The relay unreachable: it may have moved. A changed address takes over; a failed lookup keeps the old one. */
/* 1 when the relay moved to another address (connected there) */
static int resolve_again(void)
{
    struct sockaddr_in addr;
    uint32_t old = relay_addr.sin_addr.s_addr;
    if (!resolve_relay(&addr)) {
        log_line("relay %s not resolved, keeping the old address", relay_name);
    } else if (addr.sin_addr.s_addr != relay_addr.sin_addr.s_addr && !use_relay(&addr)) {
        log_line("net: connect %d, keeping the old address", WSAGetLastError());
        if (relay_addr.sin_addr.s_addr != 0 && connect(sock, (const struct sockaddr *)&relay_addr, sizeof relay_addr) != 0) {
            log_line("net: connect %d to the old address", WSAGetLastError());
            relay_addr.sin_addr.s_addr = 0; /* connected nowhere: the next lookup connects whatever it finds */
        }
    }
    return relay_addr.sin_addr.s_addr != old && relay_addr.sin_addr.s_addr != 0;
}

static DWORD WINAPI net_thread(LPVOID arg)
{
    (void)arg;
    WSADATA wsa;
    int err = WSAStartup(MAKEWORD(2, 2), &wsa);
    if (err != 0) {
        log_line("net failed: WSAStartup %d", err);
        set_status_off();
        return 0;
    }
    sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    DWORD timeout = RECV_TIMEOUT_MS;
    if (sock == INVALID_SOCKET ||
        setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, (const char *)&timeout, sizeof timeout) != 0) {
        log_line("net failed: socket %d", WSAGetLastError());
        if (sock != INVALID_SOCKET) {
            closesocket(sock);
        }
        set_status_off();
        return 0;
    }
    struct sockaddr_in addr;
    if (!resolve_relay(&addr)) {
        log_line("relay %s not resolved, still trying", relay_name);
        AcquireSRWLockExclusive(&lock);
        session.status = W3C_UNRESOLVED;
        ReleaseSRWLockExclusive(&lock);
        do {
            Sleep(RESOLVE_RETRY_MS);
        } while (!resolve_relay(&addr));
    }
    if (!use_relay(&addr)) {
        log_line("net failed: connect %d", WSAGetLastError());
        closesocket(sock);
        set_status_off();
        return 0;
    }
    AcquireSRWLockExclusive(&lock);
    if (session_id != 0) {
        session_start(&session, &keys, (uint32_t)GetTickCount64()); /* a slow lookup must not eat the join deadline */
    } else {
        session.status = W3C_OFF; /* the lookup loop may have left UNRESOLVED */
    }
    ReleaseSRWLockExclusive(&lock);

    uint64_t next_join = 0, next_ping = 0, next_state = 0, next_look = 0, next_mobs = 0, next_event = 0, next_resolve = 0;
    int look_slot = 0, event_peer = 0, mobs_slot = W3C_MOB_SLOTS - 1;
    /* random: a forged ACK or REJECT has to hit this attempt's ids, and a restarted game does not reuse old ones */
    if (!BCRYPT_SUCCESS(BCryptGenRandom(NULL, (PUCHAR)&seq, sizeof seq, BCRYPT_USE_SYSTEM_PREFERRED_RNG))) {
        log_line("net: no random join id, using the tick count");
        seq = GetTickCount();
    }
    enum w3c_status last = session_id != 0 ? W3C_JOINING : W3C_OFF;
    uint8_t own_id = 0;
    uint64_t token = 0; /* the member token from JOIN_ACK */
    for (;;) {
        /* one lock for taking the request and switching the session: the scripts never see the old status in between */
        AcquireSRWLockExclusive(&lock);
        int req = request;
        request = REQ_NONE;
        /* no-ops: joining the session we are in or joining, leaving while off */
        if (req != REQ_NONE && !(req == REQ_JOIN && code == session_id && last != W3C_OFF) &&
            !(req == REQ_LEAVE && last == W3C_OFF)) {
            if (last == W3C_JOINED) { /* the relay frees our slot at once instead of after its timeout; old session id */
                struct w3c_packet leave = {.type = W3C_LEAVE, .player = own_id, .token = token};
                send_packet(&leave);
            }
            voice_tx_head = voice_tx_count = 0; /* frames recorded in one session are never sealed into another */
            memset(&tx, 0, sizeof tx); /* a new instance even if the relay hands back our token: old recordings echo the old one */
            open_code = 0; /* the session changes: an opened world stays with the old one */
            if (req == REQ_JOIN) {
                session_id = code;
                w3c_derive_keys(&keys, session_id); /* overwrites the old key */
                session_start(&session, &keys, (uint32_t)GetTickCount64());
            } else {
                w3c_wipe_keys(&keys);
                session_start(&session, &keys, (uint32_t)GetTickCount64()); /* peers cleared */
                session.status = W3C_OFF;
            }
            last = session.status;
            ReleaseSRWLockExclusive(&lock);
            next_join = 0;
            if (req == REQ_JOIN) {
                log_line("join session=%04x...", (unsigned)(keys.routing >> 48)); /* a hint: the routing id, never the code */
            } else {
                log_line("left");
            }
        } else {
            ReleaseSRWLockExclusive(&lock);
        }
        uint64_t now = GetTickCount64();
        /* before the JOIN: the first one after a move goes to the new address. Rejected for the version too: an updated
         * relay may run elsewhere while the old one still answers */
        if ((last == W3C_UNREACHABLE || last == W3C_REJECTED_VERSION) && now >= next_resolve) {
            if (resolve_again())
                next_join = 0;
            now = GetTickCount64(); /* the lookup may have blocked for a while */
            next_resolve = now + UNREACHABLE_RESOLVE_MS;
        }
        if ((last == W3C_JOINING || last == W3C_UNREACHABLE || last == W3C_REJECTED_FULL || last == W3C_REJECTED_VERSION) &&
            now >= next_join) {
            struct w3c_packet join = {.type = W3C_JOIN}; /* seq grows per packet: every JOIN has a new id */
            send_packet(&join);
            AcquireSRWLockExclusive(&lock);
            session_join_sent(&session, join.seq);
            ReleaseSRWLockExclusive(&lock);
            next_join = now + (last == W3C_JOINING         ? JOIN_INTERVAL_MS
                               : last == W3C_UNREACHABLE   ? UNREACHABLE_JOIN_INTERVAL_MS
                               : last == W3C_REJECTED_FULL ? FULL_JOIN_INTERVAL_MS
                                                           : VERSION_JOIN_INTERVAL_MS);
        } else if (last == W3C_JOINED) {
            if (now >= next_ping) {
                struct w3c_packet ping = {.type = W3C_PING, .player = own_id, .token = token};
                send_packet(&ping);
                AcquireSRWLockExclusive(&lock);
                session_ping_sent(&session, ping.seq, (uint32_t)GetTickCount64());
                ReleaseSRWLockExclusive(&lock);
                send_open(own_id, token);
                next_ping = now + PING_INTERVAL_MS;
            }
            if (now >= next_state) {
                send_state(token, own_id);
                next_state = now + STATE_INTERVAL_MS;
            }
            if (now >= next_mobs) {
                send_mobs(token, own_id, &mobs_slot);
                next_mobs = now + MOBS_INTERVAL_MS;
            }
            if (now >= next_event) {
                send_event(token, own_id, &event_peer);
                next_event = now + W3C_EVENT_INTERVAL_MS;
            }
            send_voice(token, own_id);
            if (now >= next_look) {
                send_look(token, own_id, look_slot);
                look_slot = (look_slot + 1) % W3C_LOOK_SLOTS;
                next_look = now + LOOK_INTERVAL_MS;
            }
        }
        send_list_due(now);
        receive_one();
        uint32_t cookie;
        AcquireSRWLockExclusive(&lock);
        int have_cookie = session_take_cookie(&session, &cookie);
        ReleaseSRWLockExclusive(&lock);
        if (have_cookie) {
            struct w3c_packet jc = {.type = W3C_JOIN_COOKIE, .cookie = cookie, .session_hi = (uint32_t)(keys.routing >> 32)};
            send_packet(&jc);
            AcquireSRWLockExclusive(&lock);
            session_cookie_sent(&session, jc.seq);
            ReleaseSRWLockExclusive(&lock);
        }

        AcquireSRWLockExclusive(&lock);
        session_tick(&session, (uint32_t)GetTickCount64());
        enum w3c_status status = session.status;
        own_id = session.own_id;
        token = session.token;
        if (status != W3C_JOINED) {
            voice_tx_head = voice_tx_count = 0; /* a re-join is a new instance: old frames are not sealed into it */
        }
        ReleaseSRWLockExclusive(&lock);
        if (status == W3C_JOINED && !w3c_sender_member(&tx, token, random_bytes)) {
            log_line("net failed: no random instance, not joined");
            struct w3c_packet leave = {.type = W3C_LEAVE, .player = own_id, .token = token};
            send_packet(&leave); /* free the slot now */
            closesocket(sock);
            set_status_off();
            return 0;
        }
        if (status == W3C_JOINED) { /* session_start clears it: set again after every re-join */
            AcquireSRWLockExclusive(&lock);
            session.own_echo = w3c_get_u32(tx.instance);
            ReleaseSRWLockExclusive(&lock);
        }
        if (status == last || status == W3C_OFF) {
            last = status;
            if (status == W3C_OFF) {
                Sleep(RECV_TIMEOUT_MS); /* receive_one returns at once with nothing to receive on some stacks */
            }
            continue;
        }
        last = status;
        if (status != W3C_JOINED) { /* membership ended: the scripts open it again only once they see us host again */
            AcquireSRWLockExclusive(&lock);
            open_code = 0;
            ReleaseSRWLockExclusive(&lock);
        }
        if (status == W3C_JOINED) {
            log_line("joined p=%u", (unsigned)own_id);
            backup_start(); /* once per process, before any co-op experience */
        } else if (status == W3C_UNREACHABLE) {
            log_line("relay unreachable, still trying");
            next_resolve = 0; /* at once, then every UNREACHABLE_RESOLVE_MS */
            next_join = 0;    /* at once: after a rejection the next JOIN may be up to 30 s away */
        } else if (status == W3C_JOINING) {
            log_line("rejoin: no pong for %d ms", W3C_PONG_TIMEOUT_MS);
            next_join = 0;
        } else if (status == W3C_REJECTED_FULL) {
            log_line("rejected full, still trying");
            next_join = now + FULL_JOIN_INTERVAL_MS;
        } else {
            log_line("rejected version, trying again every %d s", VERSION_JOIN_INTERVAL_MS / 1000);
            next_join = now + VERSION_JOIN_INTERVAL_MS;
            next_resolve = now + UNREACHABLE_RESOLVE_MS; /* then the relay name every 30 s: an update may move it */
        }
    }
}

void net_start(const struct w3c_config *c)
{
    if (c->relay_state == W3C_CFG_INVALID) {
        log_line("net off: bad relay");
        return;
    }
    if (c->port_state == W3C_CFG_INVALID) {
        log_line("net off: bad port");
        return;
    }
    if (c->session_state == W3C_CFG_INVALID) {
        log_line("net off: bad session");
        return;
    }
    session_id = c->session_state == W3C_CFG_OK ? c->session : 0;
    if (session_id != 0) {
        w3c_derive_keys(&keys, session_id);
        log_line("config relay=%s:%u session=%04x...", c->relay, (unsigned)c->port,
                 (unsigned)(keys.routing >> 48)); /* a hint: the routing id, never the code */
    } else {
        log_line("config relay=%s:%u, no session: off until one is joined", c->relay, (unsigned)c->port);
    }

    strcpy(relay_name, c->relay);
    relay_port = c->port;
    AcquireSRWLockExclusive(&lock);
    code = session_id;
    net_running = 1;
    if (session_id != 0) {
        session_start(&session, &keys, (uint32_t)GetTickCount64());
    }
    ReleaseSRWLockExclusive(&lock);
    HANDLE h = CreateThread(NULL, 0, net_thread, NULL, 0, NULL);
    if (h == NULL) {
        log_line("net failed: CreateThread %lu", GetLastError());
        set_status_off();
        return;
    }
    CloseHandle(h);
}

void net_join(uint64_t want)
{
    if (want == 0) {
        return; /* 0 means no session */
    }
    AcquireSRWLockExclusive(&lock);
    /* the session we are in or joining stays as it is (a reload re-applies the page): no request, no status blip */
    if (net_running && !(want == code && request != REQ_LEAVE && session.status != W3C_OFF)) {
        code = want;
        request = REQ_JOIN;
        open_code = 0;
    }
    ReleaseSRWLockExclusive(&lock);
}

void net_leave(void)
{
    AcquireSRWLockExclusive(&lock);
    if (net_running) {
        request = REQ_LEAVE;
        open_code = 0;
    }
    ReleaseSRWLockExclusive(&lock);
}

int net_new_session(void)
{
    uint64_t fresh = 0;
    while (fresh == 0) {
        if (!BCRYPT_SUCCESS(BCryptGenRandom(NULL, (PUCHAR)&fresh, sizeof fresh, BCRYPT_USE_SYSTEM_PREFERRED_RNG))) {
            log_line("net: no random session code");
            return 0; /* never a guessable code */
        }
    }
    AcquireSRWLockExclusive(&lock); /* one lock: the thread may end between a check and the request */
    int running = net_running;
    if (running) {
        code = fresh;
        request = REQ_JOIN;
        open_code = 0;
    }
    ReleaseSRWLockExclusive(&lock);
    return running;
}

int net_set_open(int on)
{
    AcquireSRWLockExclusive(&lock);
    open_code = on && request == REQ_NONE && session.status == W3C_JOINED ? session_id : 0;
    int open = open_code != 0;
    ReleaseSRWLockExclusive(&lock);
    return open;
}

void net_list_worlds(void)
{
    AcquireSRWLockExclusive(&lock);
    worlds.state = net_running ? -1 : -2;
    worlds.sends = 0;
    worlds.started_ms = GetTickCount64();
    ReleaseSRWLockExclusive(&lock);
}

int net_worlds(void)
{
    AcquireSRWLockExclusive(&lock);
    if (worlds.state == -1 && GetTickCount64() - worlds.started_ms >= LIST_GIVE_UP_MS) {
        worlds.state = -2;
    }
    int state = worlds.state;
    ReleaseSRWLockExclusive(&lock);
    return state;
}

int net_world(int i, int field)
{
    int v = 0;
    AcquireSRWLockShared(&lock);
    if (i >= 0 && i < worlds.state) { /* a negative state is no list */
        v = field == 0   ? worlds.entry[i].area
            : field == 1 ? worlds.entry[i].players
            : field == 2 ? (int)(worlds.entry[i].code >> 48)
                         : 0;
    }
    ReleaseSRWLockShared(&lock);
    return v;
}

int net_join_world(int i)
{
    uint64_t want = 0;
    AcquireSRWLockShared(&lock);
    if (i >= 0 && i < worlds.state && net_running) {
        want = worlds.entry[i].code;
    }
    ReleaseSRWLockShared(&lock);
    net_join(want); /* 0 is ignored */
    return want != 0;
}

int net_ready(void)
{
    AcquireSRWLockShared(&lock);
    int running = net_running;
    ReleaseSRWLockShared(&lock);
    return running;
}

int net_code_quarter(int i)
{
    if (i < 0 || i > 3) {
        return 0;
    }
    AcquireSRWLockShared(&lock);
    uint64_t c = code;
    ReleaseSRWLockShared(&lock);
    return (int)((c >> (48 - 16 * i)) & 0xFFFFu);
}

void net_set_state(float x, float y, float z, float yaw, float speed, int area, int flags, int time, int weather)
{
    if (!isfinite(x) || !isfinite(y) || !isfinite(z) || !isfinite(yaw) || !isfinite(speed)) {
        return;
    }
    if (time < 0 || (uint32_t)time > W3C_DAY_SECONDS) {
        time = 0; /* unknown: a receiver drops a STATE with a time of day past midnight */
    }
    if (weather < 0) {
        weather = 0;
    }
    if (speed < 0.0f) {
        speed = 0.0f; /* a receiver drops a STATE with a negative speed */
    }
    AcquireSRWLockExclusive(&lock);
    local_state = (struct local_state){x, y, z, yaw, speed, (uint32_t)area, (uint32_t)flags, (uint32_t)time, (uint32_t)weather,
                                       GetTickCount64()};
    ReleaseSRWLockExclusive(&lock);
}

void net_keep_state(void)
{
    AcquireSRWLockExclusive(&lock);
    if (local_state.updated_ms != 0) {
        local_state.speed = 0.0f; /* standing in the menu */
        local_state.updated_ms = GetTickCount64();
    }
    ReleaseSRWLockExclusive(&lock);
}

int net_rtt(void)
{
    AcquireSRWLockShared(&lock);
    int rtt = session.status == W3C_JOINED ? (int)session.rtt_ms : 0;
    ReleaseSRWLockShared(&lock);
    return rtt;
}

int net_status(void)
{
    AcquireSRWLockShared(&lock);
    enum w3c_status status = session.status;
    /* a request the thread has not taken yet: the scripts see the outcome at once (not while the relay name is unresolved:
     * the thread takes requests only once it resolves) */
    if (request != REQ_NONE && status != W3C_UNRESOLVED) {
        status = request == REQ_JOIN ? W3C_JOINING : W3C_OFF;
    }
    ReleaseSRWLockShared(&lock);
    switch (status) {
    case W3C_JOINING:
        return 1;
    case W3C_JOINED:
        return 2;
    case W3C_REJECTED_VERSION:
        return -1;
    case W3C_REJECTED_FULL:
        return -2;
    case W3C_UNREACHABLE:
        return -3;
    case W3C_UNRESOLVED:
        return -4;
    default:
        return 0;
    }
}

int net_player_id(void)
{
    AcquireSRWLockShared(&lock);
    int id = session.own_id;
    ReleaseSRWLockShared(&lock);
    return id;
}

int net_voice_take(int id, struct w3c_voice_frame *frame, struct net_voice_peer *peer)
{
    memset(peer, 0, sizeof *peer);
    if (id < 1 || id > W3C_MAX_PLAYERS) {
        return 0;
    }
    AcquireSRWLockExclusive(&lock); /* session_voice_take pops the ring */
    peer->changes = session_voice_member_changes(&session, id);
    peer->alive = session_peer_alive(&session, id, (uint32_t)GetTickCount64());
    if (peer->alive) {
        const struct w3c_packet *st = &session.peers[id].last_state;
        peer->x = st->state.x;
        peer->y = st->state.y;
        peer->z = st->state.z;
        peer->area = st->state.area;
    }
    int got = session_voice_take(&session, id, frame);
    ReleaseSRWLockExclusive(&lock);
    return got;
}

void net_voice_self(struct net_voice_self *self)
{
    AcquireSRWLockShared(&lock);
    uint64_t age = local_state.updated_ms != 0 ? GetTickCount64() - local_state.updated_ms : UINT32_MAX;
    self->age_ms = age > UINT32_MAX ? UINT32_MAX : (uint32_t)age;
    self->x = local_state.x;
    self->y = local_state.y;
    self->z = local_state.z;
    self->yaw = local_state.yaw;
    self->area = local_state.area;
    self->joined = session.status == W3C_JOINED;
    ReleaseSRWLockShared(&lock);
}

int net_voice_send(const uint8_t *data, int len)
{
    if (len < 1 || len > W3C_VOICE_OPUS_MAX) {
        return 0;
    }
    AcquireSRWLockExclusive(&lock);
    int joined = session.status == W3C_JOINED;
    if (joined) {
        if (voice_tx_count == VOICE_TX_QUEUE) {
            voice_tx_head = (voice_tx_head + 1) % VOICE_TX_QUEUE;
            voice_tx_count--;
        }
        unsigned at = (voice_tx_head + voice_tx_count++) % VOICE_TX_QUEUE;
        voice_tx[at].len = (uint16_t)len;
        memcpy(voice_tx[at].data, data, (size_t)len);
        memset(voice_tx[at].data + len, 0, W3C_VOICE_OPUS_MAX - (size_t)len);
    }
    ReleaseSRWLockExclusive(&lock);
    return joined;
}

/* Peer snapshot taken by net_peer_seq and read by net_peer_field. Only the script thread calls the natives, so it
 * needs no lock. It keeps the fields of one state together although packets arrive between the script's calls. */
static struct {
    int present;
    uint32_t seq;
    uint32_t age_ms; /* since the last STATE, when the snapshot was taken */
    struct w3c_packet state;
} peer_snapshot[W3C_MAX_PLAYERS + 1];

int net_peer_seq(int id)
{
    if (id < 1 || id > W3C_MAX_PLAYERS) {
        return 0;
    }
    AcquireSRWLockShared(&lock);
    uint32_t now_ms = (uint32_t)GetTickCount64();
    int alive = session_peer_alive(&session, id, now_ms);
    if (alive) {
        peer_snapshot[id].seq = session.peers[id].last_seq;
        peer_snapshot[id].age_ms = now_ms - session.peers[id].last_heard_ms;
        peer_snapshot[id].state = session.peers[id].last_state;
    }
    ReleaseSRWLockShared(&lock);
    peer_snapshot[id].present = alive;
    if (!alive) {
        return 0;
    }
    return (int)(peer_snapshot[id].seq != 0 ? peer_snapshot[id].seq : 1u); /* wraps above INT_MAX; scripts only compare for change */
}

float net_peer_field(int id, int field)
{
    if (id < 1 || id > W3C_MAX_PLAYERS || !peer_snapshot[id].present) {
        return field == 9 ? -1.0f : 0.0f; /* field 9: -1 = unknown; 10, 11: no action */
    }
    const struct w3c_packet *st = &peer_snapshot[id].state;
    switch (field) {
    case 0:
        return st->state.x;
    case 1:
        return st->state.y;
    case 2:
        return st->state.z;
    case 3:
        return st->state.yaw;
    case 4:
        return st->state.speed;
    case 5:
        return (float)st->state.area;
    case 6:
        return (float)(st->state.flags & (W3C_STATE_MOUNTED | W3C_STATE_SWIMMING | W3C_STATE_SAILING | W3C_STATE_DOWN | W3C_STATE_SCENE
                                          | W3C_STATE_STEEL | W3C_STATE_SILVER)); /* known bits */
    case 7:
        return (float)st->state.time; /* at most W3C_DAY_SECONDS: exact in a float */
    case 8:
        return st->state.weather < 256 ? (float)st->state.weather : 0.0f; /* a code past any table: unknown */
    case 9: { /* health in percent, -1 = unknown */
        uint32_t h = (st->state.flags & W3C_STATE_HEALTH_MASK) >> W3C_STATE_HEALTH_SHIFT;
        return h >= 1 && h <= 101 ? (float)(h - 1) : -1.0f;
    }
    case 10: /* the last action's kind (W3C_ACTION_*, 0..15; scripts ignore unknown kinds) */
        return (float)((st->state.flags & W3C_STATE_ACTION_MASK) >> W3C_STATE_ACTION_SHIFT);
    case 11: /* the action counter, 0..255 */
        return (float)((st->state.flags & W3C_STATE_ACTION_SEQ_MASK) >> W3C_STATE_ACTION_SEQ_SHIFT);
    case 12: /* ms since the last STATE, at most W3C_PEER_TIMEOUT_MS: exact in a float */
        return (float)peer_snapshot[id].age_ms;
    default:
        return 0.0f;
    }
}

void net_set_look(int slot, const char *name)
{
    if (slot < 0 || slot >= W3C_LOOK_SLOTS || strlen(name) > W3C_LOOK_NAME) {
        return;
    }
    for (const char *c = name; *c; c++) {
        if (*c < 0x20 || *c > 0x7e) {
            return; /* the wire takes printable ASCII only */
        }
    }
    AcquireSRWLockExclusive(&lock);
    strcpy(local_look[slot], name);
    local_look_set |= 1u << slot;
    ReleaseSRWLockExclusive(&lock);
}

/* expect_key 0 = any stream; else the event is queued only if the stream with `to` still has that key, checked under the
 * same lock as the queue (the network thread cannot bind a new stream in between). */
static int send_event_locked(int to, int expect_key, int kind, int a, int b, int c, const char *name)
{
    if (kind < 0 || kind > 0xff)
        return 0;
    const uint32_t arg[3] = {(uint32_t)a, (uint32_t)b, (uint32_t)c};
    AcquireSRWLockExclusive(&lock);
    int key = 0;
    if (expect_key == 0 || (int)session_event_key(&session, to) == expect_key)
        key = (int)session_event_send(&session, to, (uint8_t)kind, arg, name, (uint32_t)GetTickCount64());
    ReleaseSRWLockExclusive(&lock);
    return key;
}

int net_send_event(int to, int kind, int a, int b, int c)
{
    return send_event_locked(to, 0, kind, a, b, c, NULL);
}

int net_send_reward(int to, const char *name)
{
    return send_event_locked(to, 0, W3C_EVENT_REWARD, 0, 0, 0, name);
}

int net_send_item(int to, int key, int a, int b, int c, const char *name)
{
    return send_event_locked(to, key, W3C_EVENT_ITEM, a, b, c, name[0] != '\0' ? name : NULL);
}

int net_send_event_on(int to, int key, int kind, int a, int b, int c)
{
    return key == 0 ? 0 : send_event_locked(to, key, kind, a, b, c, NULL);
}

int net_event_key(int id)
{
    if (id < 1 || id > W3C_MAX_PLAYERS)
        return 0;
    AcquireSRWLockShared(&lock);
    int key = (int)session_event_key(&session, id);
    ReleaseSRWLockShared(&lock);
    return key;
}

int net_peer_member(int id)
{
    AcquireSRWLockShared(&lock);
    int member = session_peer_member(&session, id);
    ReleaseSRWLockShared(&lock);
    return member;
}

/* Script thread only: the event net_next_event popped, so its fields stay together. */
static struct w3c_rel_item event_snapshot;
static int event_key;

int net_next_event(void)
{
    AcquireSRWLockExclusive(&lock);
    int got = session_event_next(&session, &event_snapshot);
    /* session_event_next drops an event whose stream changed, so the key now is the key the event came on */
    event_key = got ? (int)session_event_key(&session, event_snapshot.from) : 0;
    ReleaseSRWLockExclusive(&lock);
    if (!got)
        memset(&event_snapshot, 0, sizeof event_snapshot);
    return event_snapshot.ev.kind;
}

int net_event_field(int field)
{
    const struct w3c_rel_item *it = &event_snapshot;
    switch (field) {
    case 0:
        return it->from;
    case 1:
    case 2:
    case 3:
        return (int)it->ev.arg[field - 1];
    case 4:
        return event_key;
    default:
        return 0;
    }
}

/* name (W3C_EVENT_NAME + 1 bytes): the captured event's name (REWARD, ITEM GIVE or PART), "" when there is none. */
void net_event_name(char *name)
{
    memcpy(name, event_snapshot.ev.name, W3C_EVENT_NAME + 1);
}

/* Script thread only: the look net_peer_look returned, so its version and items cannot come from different moments. */
static char look_snapshot[W3C_MAX_PLAYERS + 1][W3C_LOOK_SLOTS][W3C_LOOK_NAME + 1];

int net_peer_look(int id)
{
    if (id < 1 || id > W3C_MAX_PLAYERS) {
        return 0;
    }
    AcquireSRWLockShared(&lock);
    int v = session_peer_look(&session, id, (uint32_t)GetTickCount64());
    if (v != 0) {
        memcpy(look_snapshot[id], session.peers[id].look, sizeof look_snapshot[id]);
    } else {
        memset(look_snapshot[id], 0, sizeof look_snapshot[id]);
    }
    ReleaseSRWLockShared(&lock);
    return v;
}

void net_peer_item(int id, int slot, char out[W3C_LOOK_NAME + 1])
{
    out[0] = '\0';
    if (id < 1 || id > W3C_MAX_PLAYERS || slot < 0 || slot >= W3C_LOOK_SLOTS) {
        return;
    }
    memcpy(out, look_snapshot[id][slot], W3C_LOOK_NAME + 1);
}

void net_set_mobs(int slot, int encounter, int count)
{
    if (slot < 0 || slot >= W3C_MOB_SLOTS || count < 0 || count > W3C_MOB_MAX || (count > 0 && encounter == 0)) {
        return;
    }
    AcquireSRWLockExclusive(&lock);
    struct local_mobs *lm = &local_mobs[slot];
    if (count == 0) {
        memset(lm, 0, sizeof *lm);
    } else {
        int complete = 1;
        for (int i = 0; i < count; i++)
            complete &= lm->staging.rec[i].id != 0 && lm->staging.rec[i].template != 0;
        if (complete) { /* else nothing is published: the slot keeps its content and updated_ms, so it expires normally */
            memset(&lm->body, 0, sizeof lm->body);
            lm->body.encounter = (uint32_t)encounter;
            lm->body.slot = (uint8_t)slot;
            lm->body.count = (uint8_t)count;
            memcpy(lm->body.rec, lm->staging.rec, count * sizeof lm->body.rec[0]);
            lm->updated_ms = GetTickCount64();
        }
        memset(lm->staging.rec, 0, sizeof lm->staging.rec); /* a later frame cannot reuse a stale record */
    }
    ReleaseSRWLockExclusive(&lock);
}

void net_set_mob(int slot, int i, int id, int template, int hp, float x, float y, float z, float yaw, float speed,
                 int state)
{
    if (slot < 0 || slot >= W3C_MOB_SLOTS || i < 0 || i >= W3C_MOB_MAX)
        return;
    if (id < 1 || id > 0xffff || template < 1 || template > 0xff || !isfinite(x) || !isfinite(y) || !isfinite(z) ||
        !isfinite(yaw) || !isfinite(speed)) {
        AcquireSRWLockExclusive(&lock); /* a bad record leaves a hole, not an older frame's record: nothing is published */
        memset(&local_mobs[slot].staging.rec[i], 0, sizeof local_mobs[slot].staging.rec[i]);
        ReleaseSRWLockExclusive(&lock);
        return;
    }
    hp = hp < 0 ? 0 : hp > 0xff ? 0xff : hp; /* as net_set_state: a bad value is clamped, the record still goes out */
    speed = speed < 0.0f ? 0.0f : speed;
    AcquireSRWLockExclusive(&lock);
    struct local_mobs *lm = &local_mobs[slot];
    lm->staging.rec[i].id = (uint16_t)id;
    lm->staging.rec[i].template = (uint8_t)template;
    lm->staging.rec[i].hp = (uint8_t)hp;
    lm->staging.rec[i].x = x;
    lm->staging.rec[i].y = y;
    lm->staging.rec[i].z = z;
    lm->staging.rec[i].yaw = yaw;
    lm->staging.rec[i].speed = speed;
    lm->staging.rec[i].state = (uint8_t)((unsigned)state & W3C_MOB_STATES); /* unknown bits dropped, as hp is clamped */
    ReleaseSRWLockExclusive(&lock);
}

/* Script thread only: the slots net_peer_mobs captured, so the fields of one MOBS stay together. */
static struct w3c_mobs mobs_snapshot[W3C_MOB_SLOTS];

int net_peer_mobs(int id, int slot)
{
    if (slot < 0 || slot >= W3C_MOB_SLOTS) {
        return 0;
    }
    AcquireSRWLockShared(&lock);
    int seq = session_peer_mobs(&session, id, slot, (uint32_t)GetTickCount64(), &mobs_snapshot[slot]);
    ReleaseSRWLockShared(&lock);
    if (seq == 0) {
        memset(&mobs_snapshot[slot], 0, sizeof mobs_snapshot[slot]);
    }
    return seq;
}

int net_mob_int(int slot, int i, int field)
{
    if (slot < 0 || slot >= W3C_MOB_SLOTS) {
        return 0;
    }
    const struct w3c_mobs *m = &mobs_snapshot[slot];
    if (field == 0) {
        return (int)m->encounter; /* the bits of a hash, negative or not */
    }
    if (field == 1) {
        return m->count;
    }
    if (i < 0 || i >= m->count) {
        return 0;
    }
    switch (field) {
    case 2:
        return m->rec[i].id;
    case 3:
        return m->rec[i].template;
    case 4:
        return m->rec[i].hp;
    case 5:
        return m->rec[i].state;
    default:
        return 0;
    }
}

float net_mob_f(int slot, int i, int field)
{
    if (slot < 0 || slot >= W3C_MOB_SLOTS || i < 0 || i >= mobs_snapshot[slot].count) {
        return 0.0f;
    }
    const struct w3c_mobs *m = &mobs_snapshot[slot];
    switch (field) {
    case 0:
        return m->rec[i].x;
    case 1:
        return m->rec[i].y;
    case 2:
        return m->rec[i].z;
    case 3:
        return m->rec[i].yaw;
    case 4:
        return m->rec[i].speed;
    default:
        return 0.0f;
    }
}
