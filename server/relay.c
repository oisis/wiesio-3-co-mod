/* UDP relay: sessions, party, forwarding. No game simulation.
 * A sender's identity is its source address plus, after JOIN, its member token; header player/session are never
 * trusted. It routes by the routing id and forwards the sealed part of a STATE, LOOK, MOBS or EVENT byte for byte: it never has the
 * session code or the key. It does not route an EVENT by its target (sealed): every member gets it and drops what is not for it. */
#define _POSIX_C_SOURCE 200809L
#include <arpa/inet.h>
#include <netinet/in.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#include "cookie.h"
#include "protocol.h"

#define MAX_MEMBERS 1024
#define TIMEOUT_MS 10000
/* STATE, LOOK and MOBS per member: a client sends 20 STATE, 5 LOOK and 20 MOBS = 45 a second; more is dropped, not forwarded. Credit is in
 * thousandths of a packet: RATE_PER_S packets a second refill it, up to BURST packets. EVENTs have a bucket of their own (a
 * client sends at most one every W3C_EVENT_INTERVAL_MS) so a burst of them cannot starve the state stream, nor the reverse. */
#define RATE_PER_S 60
#define BURST 120
#define EVENT_RATE_PER_S 60
#define EVENT_BURST 120
/* VOICE: a talking client sends one every W3C_VOICE_FRAME_MS; a bucket of its own, so voice cannot starve the state stream. */
#define VOICE_RATE_PER_S 30
#define VOICE_BURST 30
/* LIST has one bucket for everybody: behind Traefik every source address is the proxy's. A LIST costs O(members) per candidate
 * (OPEN_CANDIDATES at most), so 200 a second stay far below a core. */
#define LIST_RATE_PER_S 200
#define LIST_BURST 400
#define OPEN_MS 3000        /* an OPEN keeps its world listed this long; a client repeats it each second */
#define OPEN_CANDIDATES 16  /* open members one LIST looks at; ponytail: an attacker's full open sessions can hide others past this */
_Static_assert(EVENT_RATE_PER_S >= 1000 / W3C_EVENT_INTERVAL_MS, "the relay must pass every EVENT a client may send");
_Static_assert(VOICE_RATE_PER_S >= 1000 / W3C_VOICE_FRAME_MS, "the relay must pass every VOICE a client may send");

/* The relay sees a routing id, never the session code. Logs show only its top 16 bits, as the plugin's log does. */
#define SESSION_HINT(routing) ((unsigned)((routing) >> 48))

/* A packet allowance in thousandths of a packet, and the drops over it since the last limit line. */
struct bucket {
    int64_t credit;
    int64_t credit_ms;      /* when credit was last refilled */
    unsigned dropped;       /* over the limit since the last limit line */
    int64_t limit_logged;   /* when the last limit line of this bucket was printed (0: never) */
};

struct member {
    int used;
    uint64_t session;  /* the routing id: header session is its low half, JOIN_COOKIE carries the high half */
    uint8_t player;
    struct sockaddr_in addr;
    int64_t last_seen;
    uint32_t gen;      /* membership generation, stamped into its STATE and LEAVE */
    uint64_t token;    /* random; its PING, STATE and LEAVE must carry it */
    uint64_t open_code;  /* OPEN: the plaintext code of its open world (0: closed) */
    uint8_t open_area;
    int64_t open_until;  /* the OPEN is listed while now < open_until */
    struct bucket state; /* STATE, LOOK and MOBS */
    struct bucket event; /* EVENT */
    struct bucket voice; /* VOICE */
};

static struct member members[MAX_MEMBERS];
static int max_members = MAX_MEMBERS; /* members in the whole table; --max-members */
static int max_per_ip = 8; /* members from one source address; --max-per-ip (behind docker-proxy all share one) */
/* Log lines at most max a second; the rest are counted in one "<label> <n>" line: a flood cannot fill the log, and
 * ordinary traffic (tests too) keeps every line. Rejects answer anyone, even a spoofed source, so they have their own
 * budget (one a second, as before T67) and cannot hide the members' join, leave, timeout and limit lines. */
struct log_budget {
    unsigned max;
    const char *label;
    int64_t window;  /* start of the current one-second window */
    unsigned lines;  /* lines printed in it */
    unsigned quiet;  /* lines not printed since the last label line */
};
static struct log_budget reject_log = {.max = 1, .label = "reject suppressed"};
static struct log_budget member_log = {.max = 50, .label = "suppressed"}; /* the concurrent net.sh cases stay well below */
/* Counts since the last stats line (T179), printed by print_stats and then reset. */
static struct {
    unsigned long long in, out, joins, leaves, timeouts, reject_version, reject_full, reject_cookie, limited, suppressed;
} stats;
static struct bucket list_bucket = {.credit = LIST_BURST * 1000};
static int stats_every_s = 60; /* --stats-every */
static int sock;
static uint8_t secret[16]; /* JOIN cookies (server/cookie.h), random per relay run */
static uint32_t mod_version = W3C_MOD_VERSION; /* --mod-version overrides it for tests */
static uint64_t next_gen; /* at least the wall clock in ms: a restarted relay continues above the values it gave out
                           * unless it gave out more than one per millisecond of uptime or the clock went back */
static volatile sig_atomic_t stop;

static void on_signal(int sig)
{
    (void)sig;
    stop = 1;
}

static int64_t now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static const char *addr_str(const struct sockaddr_in *a)
{
    static char buf[32];
    snprintf(buf, sizeof buf, "%s:%u", inet_ntoa(a->sin_addr), ntohs(a->sin_port));
    return buf;
}

static void send_packet(const struct sockaddr_in *to, struct w3c_packet *p)
{
    uint8_t buf[W3C_MAX_PACKET];
    p->mod_version = mod_version;
    size_t len = w3c_encode(p, buf, sizeof buf);
    if (len && sendto(sock, buf, len, 0, (const struct sockaddr *)to, sizeof *to) >= 0)
        stats.out++;
}

/* Sends p to every other member of the sender's session; p carries the sender's table identity, each copy the
 * recipient's token. */
static void broadcast(const struct member *from, const struct w3c_packet *p)
{
    for (int i = 0; i < MAX_MEMBERS; i++) {
        struct member *m = &members[i];
        if (m->used && m != from && m->session == from->session) {
            struct w3c_packet out = *p;
            out.token = m->token;
            send_packet(&m->addr, &out);
        }
    }
}

/* gen[id - 1] = the generation of the session's member with player id; 0 = none. */
static void member_gens(uint64_t session, uint32_t gen[W3C_MAX_PLAYERS])
{
    memset(gen, 0, sizeof(uint32_t) * W3C_MAX_PLAYERS);
    for (int i = 0; i < MAX_MEMBERS; i++)
        if (members[i].used && members[i].session == session)
            gen[members[i].player - 1] = members[i].gen;
}

static struct member *find_member(const struct sockaddr_in *a)
{
    for (int i = 0; i < MAX_MEMBERS; i++) {
        struct member *m = &members[i];
        if (m->used && m->addr.sin_addr.s_addr == a->sin_addr.s_addr && m->addr.sin_port == a->sin_port)
            return m;
    }
    return NULL;
}

__attribute__((format(printf, 2, 3))) static int log_event(struct log_budget *b, const char *fmt, ...);

static void remove_member(struct member *m, const char *why)
{
    log_event(&member_log, "%s s=%04x... p=%u %s\n", why, SESSION_HINT(m->session), m->player, addr_str(&m->addr));
    struct w3c_packet leave = {.type = W3C_LEAVE, .player = m->player, .session = (uint32_t)m->session, .gen = m->gen};
    m->used = 0;
    if (strcmp(why, "timeout") == 0)
        stats.timeouts++;
    else
        stats.leaves++;
    broadcast(m, &leave);
}

/* A new membership generation: at least the wall clock in ms, increasing. */
static uint32_t next_gen_now(void)
{
    struct timespec wall;
    clock_gettime(CLOCK_REALTIME, &wall);
    uint64_t ms = (uint64_t)wall.tv_sec * 1000 + (uint64_t)wall.tv_nsec / 1000000;
    if (next_gen < ms)
        next_gen = ms;
    if ((uint32_t)next_gen == 0) /* 0 = no member in a PONG */
        next_gen++;
    return (uint32_t)next_gen++;
}

/* Lowest free player id in the session; NULL when the session, the table (--max-members) or the sender's address quota is full. */
static struct member *add_member(const struct sockaddr_in *from, uint64_t session, uint64_t token, int64_t now)
{
    int taken[W3C_MAX_PLAYERS + 1] = {0};
    int same_ip = 0, used = 0;
    struct member *slot = NULL;
    for (int i = 0; i < MAX_MEMBERS; i++) {
        if (!members[i].used) {
            slot = slot ? slot : &members[i];
            continue;
        }
        used++;
        if (members[i].session == session)
            taken[members[i].player] = 1;
        same_ip += members[i].addr.sin_addr.s_addr == from->sin_addr.s_addr;
    }
    int id = 1;
    while (id <= W3C_MAX_PLAYERS && taken[id])
        id++;
    if (!slot || used >= max_members || id > W3C_MAX_PLAYERS || same_ip >= max_per_ip)
        return NULL;
    *slot = (struct member){.used = 1, .session = session, .player = (uint8_t)id, .addr = *from, .last_seen = now,
                            .gen = next_gen_now(), .token = token,
                            .state = {.credit = BURST * 1000, .credit_ms = now},
                            .event = {.credit = EVENT_BURST * 1000, .credit_ms = now},
                            .voice = {.credit = VOICE_BURST * 1000, .credit_ms = now}};
    return slot;
}

/* Ends a window one second after its first line: the count of the lines it suppressed. The next line opens a new
 * window, so a burst never straddles two (rejects stay one line a second). */
static void flush_log(struct log_budget *b, int64_t now)
{
    if (b->lines == 0 || now - b->window < 1000)
        return;
    if (b->quiet > 0) {
        printf("%s %u\n", b->label, b->quiet);
        b->quiet = 0;
    }
    b->lines = 0;
}

/* Prints a line and returns 1, unless b's lines for this second are used up: then it is only counted (0). */
__attribute__((format(printf, 2, 3))) static int log_event(struct log_budget *b, const char *fmt, ...)
{
    int64_t now = now_ms();
    flush_log(b, now);
    if (b->lines >= b->max) {
        b->quiet++;
        stats.suppressed++;
        return 0;
    }
    if (b->lines++ == 0)
        b->window = now;
    va_list ap;
    va_start(ap, fmt);
    vprintf(fmt, ap);
    va_end(ap);
    return 1;
}

/* 1 if one more packet may pass bucket b (rate packets a second, up to burst) now; else counts the drop. */
static int bucket_take(struct bucket *b, int rate, int burst, int64_t now)
{
    b->credit += (now - b->credit_ms) * rate; /* ms * packets/s = thousandths of a packet */
    b->credit_ms = now;
    if (b->credit > burst * 1000)
        b->credit = burst * 1000;
    if (b->credit >= 1000) {
        b->credit -= 1000;
        return 1;
    }
    b->dropped++;
    stats.limited++;
    return 0;
}

/* One limit line a second per bucket; a suppressed line keeps the count for the next. Drops of the last second before the
 * member stops or leaves are not logged. */
static int limit_line_due(const struct bucket *b, int64_t now)
{
    return b->limit_logged == 0 || now - b->limit_logged >= 1000;
}

/* 1 if m may send one more packet through bucket b now. label is "limit" (STATE, LOOK, MOBS), "limit-event" or "limit-voice". */
static int within_rate(const struct member *m, struct bucket *b, int rate, int burst, const char *label, int64_t now)
{
    if (bucket_take(b, rate, burst, now))
        return 1;
    if (limit_line_due(b, now)) {
        b->limit_logged = now;
        if (log_event(&member_log, "%s s=%04x... p=%u %s dropped %u\n", label, SESSION_HINT(m->session), m->player,
                      addr_str(&m->addr), b->dropped))
            b->dropped = 0;
    }
    return 0;
}

/* Answers in the JOIN's own protocol version (handshake frame, shared/protocol.h). */
static void reject(const struct sockaddr_in *to, const struct w3c_packet *join, uint8_t reason)
{
    if (reason == W3C_REJECT_VERSION)
        stats.reject_version++;
    else
        stats.reject_full++;
    log_event(&reject_log, "reject %s %s\n", reason == W3C_REJECT_VERSION ? "version" : "full", addr_str(to));
    struct w3c_packet p = {.protocol = join->protocol, .type = W3C_JOIN_REJECT, .session = join->session,
                           .seq = join->seq, .reason = reason};
    send_packet(to, &p);
}

static uint32_t epoch_now(int64_t now)
{
    return (uint32_t)(now / W3C_COOKIE_EPOCH_MS);
}

/* JOIN: the version check, then a CHALLENGE with the cookie for this address; nothing is stored. */
static void handle_join(const struct sockaddr_in *from, const struct w3c_packet *p, int64_t now)
{
    if (p->protocol != W3C_PROTOCOL_VERSION || p->mod_version != mod_version) {
        reject(from, p, W3C_REJECT_VERSION);
        return;
    }
    struct w3c_packet ch = {.type = W3C_CHALLENGE, .session = p->session,
                            .seq = cookie_of(secret, from->sin_addr.s_addr, from->sin_port, epoch_now(now))};
    send_packet(from, &ch);
}

/* JOIN_COOKIE with this address's cookie: the sender owns the address, so it may join. */
static void handle_join_cookie(const struct sockaddr_in *from, const struct w3c_packet *p, int64_t now)
{
    if (!cookie_ok(secret, from->sin_addr.s_addr, from->sin_port, p->cookie, epoch_now(now))) {
        stats.reject_cookie++;
        return; /* spoofed or stale: no reply */
    }
    if (p->mod_version != mod_version) {
        reject(from, p, W3C_REJECT_VERSION);
        return;
    }
    uint64_t session = (uint64_t)p->session_hi << 32 | p->session;
    struct member *m = find_member(from);
    /* a member moves to another session only after its LEAVE or its timeout (its old session never sees a spoofed
     * eviction, and a delayed JOIN_COOKIE cannot move it) */
    if (m && m->session != session)
        return;
    if (!m) {
        uint64_t token;
        if (getrandom(&token, sizeof token, 0) != (ssize_t)sizeof token)
            return; /* no unguessable token, no membership; the client retries (8 bytes fail only before seeding) */
        m = add_member(from, session, token, now);
        if (!m) {
            reject(from, p, W3C_REJECT_FULL);
            return;
        }
        stats.joins++;
        log_event(&member_log, "join s=%04x... p=%u %s\n", SESSION_HINT(m->session), m->player, addr_str(from));
    }
    /* a repeated join is re-ACKed but keeps nothing alive: only PING/STATE with the token refresh last_seen */
    struct w3c_packet ack = {.type = W3C_JOIN_ACK, .player = m->player, .session = p->session, .seq = p->seq,
                             .token = m->token};
    send_packet(from, &ack);
}

/* Members of session; counts open worlds too. */
static int session_size(uint64_t session)
{
    int n = 0;
    for (int i = 0; i < MAX_MEMBERS; i++)
        n += members[i].used && members[i].session == session;
    return n;
}

/* The open worlds of sessions that are not full, at most W3C_WORLDS_MAX, one per session (its first opener from the slot
 * where the previous LIST stopped, so with more than a page of open worlds successive LISTs show them all in turn).
 * O(members) per candidate, OPEN_CANDIDATES at most. */
static void collect_worlds(struct w3c_packet *w, int64_t now)
{
    static int start;
    uint64_t seen[OPEN_CANDIDATES];
    int checked = 0, k = 0;
    for (; k < MAX_MEMBERS && w->worlds.count < W3C_WORLDS_MAX && checked < OPEN_CANDIDATES; k++) {
        const struct member *m = &members[(start + k) % MAX_MEMBERS];
        if (!m->used || m->open_code == 0 || now >= m->open_until)
            continue;
        int again = 0;
        for (int j = 0; j < checked; j++)
            again |= seen[j] == m->session;
        if (again)
            continue;
        seen[checked++] = m->session;
        int players = session_size(m->session);
        if (players >= W3C_MAX_PLAYERS)
            continue;
        int n = w->worlds.count++;
        w->worlds.entry[n].code = m->open_code;
        w->worlds.entry[n].area = m->open_area;
        w->worlds.entry[n].players = (uint8_t)players;
    }
    start = (start + k) % MAX_MEMBERS; /* a whole pass (k == MAX_MEMBERS) starts where it did */
}

/* LIST from anyone of this mod version: the open worlds, answered to its source, never larger than the LIST. */
static void handle_list(const struct sockaddr_in *from, const struct w3c_packet *p, int64_t now)
{
    if (p->mod_version != mod_version) /* decode has refused other protocols */
        return;
    if (!bucket_take(&list_bucket, LIST_RATE_PER_S, LIST_BURST, now)) {
        if (limit_line_due(&list_bucket, now)) {
            list_bucket.limit_logged = now;
            if (log_event(&member_log, "limit-list dropped %u\n", list_bucket.dropped))
                list_bucket.dropped = 0;
        }
        return;
    }
    struct w3c_packet w = {.type = W3C_WORLDS, .session = p->session, .seq = p->seq};
    collect_worlds(&w, now);
    send_packet(from, &w);
}

/* OPEN from a member (token checked by the caller): its world is listed for the next OPEN_MS. */
static void handle_open(struct member *m, const struct w3c_packet *p, int64_t now)
{
    if (m->open_until <= now)
        log_event(&member_log, "open s=%04x... p=%u\n", SESSION_HINT(m->session), m->player);
    m->open_code = p->open.code;
    m->open_area = p->open.area;
    m->open_until = now + OPEN_MS;
}

static void expire_members(int64_t now);

static void handle_packet(const struct sockaddr_in *from, struct w3c_packet *p, int64_t now)
{
    expire_members(now); /* a member past its timeout must not hold a slot for up to a poll interval */
    if (p->type == W3C_JOIN) {
        handle_join(from, p, now);
        return;
    }
    if (p->type == W3C_JOIN_COOKIE) {
        handle_join_cookie(from, p, now);
        return;
    }
    if (p->type == W3C_LIST) {
        handle_list(from, p, now);
        return;
    }
    if (!w3c_is_sealed(p->type) && p->type != W3C_PING && p->type != W3C_LEAVE && p->type != W3C_OPEN)
        return;
    struct member *m = find_member(from);
    /* a delayed packet from a previous session must not act on the current membership */
    if (!m || p->session != (uint32_t)m->session || p->mod_version != mod_version || p->token != m->token)
        return; /* the token: a spoofed source address alone does not make a member */
    m->last_seen = now;
    p->player = m->player;
    p->gen = m->gen;
    if (w3c_is_sealed(p->type)) {
        int ok = p->type == W3C_EVENT   ? within_rate(m, &m->event, EVENT_RATE_PER_S, EVENT_BURST, "limit-event", now)
                 : p->type == W3C_VOICE ? within_rate(m, &m->voice, VOICE_RATE_PER_S, VOICE_BURST, "limit-voice", now)
                                        : within_rate(m, &m->state, RATE_PER_S, BURST, "limit", now);
        if (ok)
            broadcast(m, p);
    } else if (p->type == W3C_PING) {
        struct w3c_packet pong = {.type = W3C_PONG, .player = m->player, .session = p->session, .seq = p->seq,
                                  .token = m->token};
        member_gens(m->session, pong.member_gen);
        send_packet(from, &pong);
    } else if (p->type == W3C_OPEN) {
        handle_open(m, p, now);
    } else if (p->type == W3C_LEAVE) {
        remove_member(m, "leave");
    }
}

static void expire_members(int64_t now)
{
    for (int i = 0; i < MAX_MEMBERS; i++)
        if (members[i].used && now - members[i].last_seen > TIMEOUT_MS)
            remove_member(&members[i], "timeout");
}

static void receive_one(void)
{
    uint8_t buf[W3C_MAX_PACKET + 1];
    struct sockaddr_in from;
    socklen_t flen = sizeof from;
    ssize_t n = recvfrom(sock, buf, sizeof buf, 0, (struct sockaddr *)&from, &flen);
    struct w3c_packet p;
    if (n >= 0 && w3c_decode(buf, (size_t)n, &p) == 0) {
        stats.in++;
        handle_packet(&from, &p, now_ms());
    }
}

/* One line of health for the operator, outside the log budgets (the caller prints at most one a second). No addresses. */
static void print_stats(int64_t now, int64_t start)
{
    int used = 0, sessions = 0;
    for (int i = 0; i < MAX_MEMBERS; i++) {
        if (!members[i].used)
            continue;
        used++;
        int first = 1;
        for (int j = 0; j < i; j++)
            first &= !(members[j].used && members[j].session == members[i].session);
        sessions += first;
    }
    printf("stats up=%lld sessions=%d members=%d in=%llu out=%llu joins=%llu leaves=%llu timeouts=%llu rejects=%llu/%llu/%llu "
           "limited=%llu suppressed=%llu\n",
           (long long)((now - start) / 1000), sessions, used, stats.in, stats.out, stats.joins, stats.leaves,
           stats.timeouts, stats.reject_version, stats.reject_full, stats.reject_cookie, stats.limited, stats.suppressed);
    memset(&stats, 0, sizeof stats);
}

static int usage(void)
{
    fprintf(stderr, "usage: relay [--mod-version X.Y.Z] [--max-per-ip N] [--max-members N] [--stats-every S] [port 1-65535]\n");
    return 2;
}

int main(int argc, char **argv)
{
    long port = W3C_DEFAULT_PORT;
    int i = 1;
    while (i + 1 < argc && strncmp(argv[i], "--", 2) == 0) {
        const char *v = argv[i + 1];
        if (strcmp(argv[i], "--mod-version") == 0) {
            unsigned a, b, c;
            char tail;
            /* digits and dots only, short: no signs or spaces for sscanf, no overflow before the range check */
            if (strspn(v, "0123456789.") != strlen(v) || strlen(v) > 11 ||
                sscanf(v, "%u.%u.%u%c", &a, &b, &c, &tail) != 3 || a > 255 || b > 255 || c > 255)
                return usage();
            mod_version = (uint32_t)(a << 16 | b << 8 | c);
        } else if (strcmp(argv[i], "--max-per-ip") == 0) {
            char *end;
            long n = strtol(v, &end, 10);
            if (*v == '\0' || *end != '\0' || n < 1 || n > MAX_MEMBERS)
                return usage();
            max_per_ip = (int)n;
        } else if (strcmp(argv[i], "--max-members") == 0) {
            char *end;
            long n = strtol(v, &end, 10);
            if (*v == '\0' || *end != '\0' || n < 1 || n > MAX_MEMBERS)
                return usage();
            max_members = (int)n;
        } else if (strcmp(argv[i], "--stats-every") == 0) {
            char *end;
            long n = strtol(v, &end, 10);
            if (*v == '\0' || *end != '\0' || n < 1 || n > 3600)
                return usage();
            stats_every_s = (int)n;
        } else {
            return usage();
        }
        i += 2;
    }
    if (i < argc) {
        char *end;
        port = strtol(argv[i], &end, 10);
        if (*argv[i] == '\0' || *end != '\0' || port < 1 || port > 65535 || i + 1 < argc)
            return usage();
    }
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (getrandom(secret, sizeof secret, 0) != (ssize_t)sizeof secret) {
        perror("relay: getrandom"); /* no secret, no cookies an attacker cannot compute */
        return 1;
    }
    /* Before anything slow: as PID 1 in a container, SIGTERM without a handler is ignored. */
    struct sigaction sa = {.sa_handler = on_signal};  /* no SA_RESTART: poll must return */
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);

    sock = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in bind_addr = {.sin_family = AF_INET, .sin_port = htons((uint16_t)port)};
    if (sock < 0 || bind(sock, (struct sockaddr *)&bind_addr, sizeof bind_addr) < 0) {
        perror("relay: socket/bind");
        return 1;
    }

    printf("listening %ld\n", port);
    int64_t start = now_ms(), next_stats = start + stats_every_s * 1000;
    struct pollfd pfd = {.fd = sock, .events = POLLIN};
    while (!stop) {
        if (poll(&pfd, 1, 1000) > 0)
            receive_one();
        expire_members(now_ms());
        flush_log(&reject_log, now_ms());
        flush_log(&member_log, now_ms());
        if (now_ms() >= next_stats) {
            print_stats(now_ms(), start);
            next_stats = now_ms() + stats_every_s * 1000;
        }
    }
    flush_log(&reject_log, now_ms() + 1000);
    flush_log(&member_log, now_ms() + 1000);
    printf("stopping\n");
    return 0;
}
