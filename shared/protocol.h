/* The only wire protocol definition. Header-only; included by client, relay, fakeclient and tests.
 * Build must define W3C_VERSION_MAJOR / _MINOR / _PATCH (tools/build.sh does, from VERSION).
 *
 * Header, little-endian, 20 bytes:
 *   off  size  field
 *     0    4   magic (W3C_MAGIC; bytes "W3CO" on the wire)
 *     4    2   protocol version (W3C_PROTOCOL_VERSION)
 *     6    1   type (enum w3c_type)
 *     7    1   player id (0 = none)
 *     8    4   mod version (W3C_MOD_VERSION)
 *    12    4   routing id, low half (the session code is never on the wire: the routing id is derived from it, shared/seal.h)
 *    16    4   seq (JOIN, JOIN_COOKIE: join request id, a new one per JOIN; JOIN_ACK and JOIN_REJECT carry the
 *                  seq of the JOIN or JOIN_COOKIE they answer, PONG that of its PING; CHALLENGE: the cookie)
 * Join handshake: JOIN → CHALLENGE (the relay's cookie for the sender's address, nothing stored) → JOIN_COOKIE (that
 * cookie, sent once per CHALLENGE) → JOIN_ACK or JOIN_REJECT. A wrong or expired cookie gets no reply, so a spoofed
 * source address cannot join or fill the table. Reply sizes: CHALLENGE (20) ≤ JOIN (20), JOIN_ACK (28) and
 * JOIN_REJECT (21) ≤ JOIN_COOKIE (28); only REJECT version to a JOIN (21 to 20, frozen frame) is one byte larger.
 * A JOIN_COOKIE from an address that is a member of another session gets no reply: it moves only after its LEAVE or
 * timeout.
 * Handshake frame, frozen across protocol versions: this header, JOIN = 1 with no payload and JOIN_REJECT = 3 with one
 * reason byte. Decode accepts these two from any protocol version, so a relay can tell a client of another version
 * "version mismatch" in that client's own version.
 * Payload after the header:
 *   JOIN, CHALLENGE: none
 *   JOIN_COOKIE: u32 cookie (from CHALLENGE), u32 routing id high half (the header field is the low half); 8 bytes
 *   JOIN_REJECT: u8 reason (enum w3c_reject)
 *   JOIN_ACK, PING, PONG: u64 member token; 8 bytes
 *   LEAVE: u32 membership generation, u64 member token; 12 bytes
 *   STATE, LOOK: the sealed part, then u32 membership generation, u64 member token (plaintext, the relay stamps both).
 *     STATE 108 bytes, LOOK 104 bytes. The sealed part is nonce (24: instance 16, counter u64) || ciphertext of the body ||
 *     mac (16), XChaCha20-Poly1305 (shared/seal.h); the relay forwards it byte for byte and checks only the length.
 *     STATE body, 56 bytes: f32 x, y, z, yaw (degrees), speed (m/s, never negative), then u32 area code, u32 flags
 *       (W3C_STATE_*), u32 time of day (game seconds since midnight + 1, at most W3C_DAY_SECONDS; 0 = unknown), u32
 *       weather code (1 + the index into the weather table of scripts/w3c_world.ws; 0 = unknown). Floats are IEEE-754
 *       bits, little-endian. A mounted player sends the horse's position, heading and speed, a sailing one its boat's.
 *       Then u32 echo[5], little-endian: for player id 1..5, the first 4 bytes (as a u32) of the instance the sender last
 *       heard in an authenticated STATE from that slot; 0 = nothing heard, and 0 in the sender's own slot. A receiver binds a
 *       new instance only if the echo for its own slot is the prefix of its own instance (docs/protocol-security.md).
 *     LOOK body, 52 bytes: u8 slot (enum w3c_look_slot), 48 bytes item name (printable ASCII, then zero bytes; all zero =
 *       nothing in that slot), 3 zero bytes. A member sends its slots in turn, so a lost LOOK is repeated within one round.
 *     w3c_decode checks only the length of STATE and LOOK; w3c_body_get validates a body after decryption.
 * Member token: the relay draws a random one per membership and sends it in JOIN_ACK; the member puts it into every
 * PING, STATE, LOOK and LEAVE, and the relay ignores those with another token (a spoofed source address alone is not
 * enough). Every STATE, LOOK, LEAVE and PONG the relay sends carries the recipient's token, and the client drops those with
 * another one (a spoofed relay source alone is not enough either). A sender's token is never forwarded.
 * Membership generation: the relay gives every membership (a JOIN that adds an address to a session) a new value,
 * increasing (wrap-safe compare), and stamps the sender's into every STATE, LOOK and LEAVE it forwards; clients send 0. A
 * client drops a STATE of a generation it has seen leave, and a LEAVE of an older generation than the current one.
 */
#ifndef W3C_PROTOCOL_H
#define W3C_PROTOCOL_H

#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#if !defined(W3C_VERSION_MAJOR) || !defined(W3C_VERSION_MINOR) || !defined(W3C_VERSION_PATCH)
#error "define W3C_VERSION_MAJOR, W3C_VERSION_MINOR and W3C_VERSION_PATCH"
#endif
#define W3C_MOD_VERSION \
    (((uint32_t)(W3C_VERSION_MAJOR) << 16) | ((uint32_t)(W3C_VERSION_MINOR) << 8) | (uint32_t)(W3C_VERSION_PATCH))

#define W3C_MAGIC 0x4F433357u
#define W3C_PROTOCOL_VERSION 10
#define W3C_DEFAULT_PORT 40100
#define W3C_MAX_PLAYERS 5

#define W3C_HEADER_SIZE 20
#define W3C_TOKEN_SIZE 8
#define W3C_JOIN_COOKIE_SIZE 8
#define W3C_DAY_SECONDS 86400u
#define W3C_LEAVE_SIZE 12
#define W3C_LOOK_NAME 48 /* item name bytes in a LOOK */
#define W3C_INSTANCE_SIZE 16 /* random per membership; with the u64 counter it is the 24-byte nonce */
#define W3C_NONCE_SIZE 24
#define W3C_MAC_SIZE 16
#define W3C_STATE_BODY (36 + 4 * W3C_MAX_PLAYERS) /* nine 4-byte fields, then the echo */
#define W3C_LOOK_BODY (1 + W3C_LOOK_NAME + 3)
#define W3C_BODY_MAX (W3C_STATE_BODY > W3C_LOOK_BODY ? W3C_STATE_BODY : W3C_LOOK_BODY)
#define W3C_SEALED_MAX (W3C_NONCE_SIZE + W3C_BODY_MAX + W3C_MAC_SIZE)
#define W3C_TRAILER_SIZE (4 + W3C_TOKEN_SIZE) /* generation and token behind the sealed part */
#define W3C_STATE_SIZE (W3C_NONCE_SIZE + W3C_STATE_BODY + W3C_MAC_SIZE + W3C_TRAILER_SIZE)
#define W3C_LOOK_SIZE (W3C_NONCE_SIZE + W3C_LOOK_BODY + W3C_MAC_SIZE + W3C_TRAILER_SIZE)
#define W3C_MAX_PACKET (W3C_HEADER_SIZE + (W3C_STATE_SIZE > W3C_LOOK_SIZE ? W3C_STATE_SIZE : W3C_LOOK_SIZE))

#define W3C_STATE_MOUNTED 1u  /* STATE flags: rides a horse */
#define W3C_STATE_SWIMMING 2u /* swims (the puppet floats at swimming depth); not with MOUNTED */
#define W3C_STATE_SAILING 4u  /* in a boat (the puppet stands at its helm); not with MOUNTED or SWIMMING */

enum w3c_type {
    W3C_JOIN = 1,
    W3C_JOIN_ACK,
    W3C_JOIN_REJECT,
    W3C_LEAVE,
    W3C_STATE,
    W3C_PING,
    W3C_PONG,
    W3C_CHALLENGE,
    W3C_JOIN_COOKIE,
    W3C_LOOK
};
/* LOOK slots: what a puppet wears (docs/re/witcherscript-api.md, "Puppet appearance"). Append only. */
enum w3c_look_slot {
    W3C_LOOK_ARMOR,
    W3C_LOOK_PANTS,
    W3C_LOOK_BOOTS,
    W3C_LOOK_GLOVES,
    W3C_LOOK_STEEL_SWORD,
    W3C_LOOK_SILVER_SWORD,
    W3C_LOOK_HAIR,
    W3C_LOOK_STEEL_SCABBARD,
    W3C_LOOK_SILVER_SCABBARD,
    W3C_LOOK_SLOTS
};

enum w3c_reject { W3C_REJECT_VERSION = 1, W3C_REJECT_FULL = 2 };

enum w3c_err {
    W3C_ERR_SHORT = -1,
    W3C_ERR_MAGIC = -2,
    W3C_ERR_PROTOCOL = -3,
    W3C_ERR_TYPE = -4,
    W3C_ERR_LENGTH = -5,
    W3C_ERR_VALUE = -6
};

struct w3c_packet {
    uint16_t protocol; /* decode: the sender's protocol version; encode: 0 = W3C_PROTOCOL_VERSION */
    uint8_t type, player;
    uint32_t mod_version, session, seq; /* session: routing id, low half */
    uint32_t gen;   /* STATE, LOOK, LEAVE */
    uint64_t token; /* JOIN_ACK, PING, PONG, STATE, LOOK, LEAVE */
    uint32_t cookie, session_hi; /* JOIN_COOKIE */
    uint8_t sealed[W3C_SEALED_MAX]; /* STATE, LOOK: nonce || ciphertext || mac, as on the wire */
    union {
        uint8_t reason;
        struct {
            float x, y, z, yaw, speed;
            uint32_t area, flags, time, weather;
            uint32_t echo[W3C_MAX_PLAYERS]; /* slot i + 1: the instance prefix heard from it */
        } state; /* STATE, LOOK: the body, filled by w3c_body_get (after decryption) */
        struct {
            uint8_t slot;
            char name[W3C_LOOK_NAME + 1]; /* NUL-terminated; "" = empty slot */
        } look;
    };
};

static inline void w3c_put_u16(uint8_t *b, uint16_t v)
{
    b[0] = (uint8_t)v;
    b[1] = (uint8_t)(v >> 8);
}

static inline void w3c_put_u32(uint8_t *b, uint32_t v)
{
    b[0] = (uint8_t)v;
    b[1] = (uint8_t)(v >> 8);
    b[2] = (uint8_t)(v >> 16);
    b[3] = (uint8_t)(v >> 24);
}

static inline uint16_t w3c_get_u16(const uint8_t *b)
{
    return (uint16_t)(b[0] | (b[1] << 8));
}

static inline void w3c_put_u64(uint8_t *b, uint64_t v)
{
    w3c_put_u32(b, (uint32_t)v);
    w3c_put_u32(b + 4, (uint32_t)(v >> 32));
}

static inline uint32_t w3c_get_u32(const uint8_t *b)
{
    return (uint32_t)b[0] | ((uint32_t)b[1] << 8) | ((uint32_t)b[2] << 16) | ((uint32_t)b[3] << 24);
}

static inline void w3c_put_f32(uint8_t *b, float f)
{
    uint32_t v;
    memcpy(&v, &f, sizeof v);
    w3c_put_u32(b, v);
}

static inline uint64_t w3c_get_u64(const uint8_t *b)
{
    return (uint64_t)w3c_get_u32(b) | (uint64_t)w3c_get_u32(b + 4) << 32;
}

static inline float w3c_get_f32(const uint8_t *b)
{
    uint32_t v = w3c_get_u32(b);
    float f;
    memcpy(&f, &v, sizeof f);
    return f;
}

/* Payload size of a type, or -1 if the type is unknown. */
static inline int w3c_payload_size(uint8_t type)
{
    switch (type) {
    case W3C_JOIN:
    case W3C_CHALLENGE:
        return 0;
    case W3C_JOIN_COOKIE:
        return W3C_JOIN_COOKIE_SIZE;
    case W3C_JOIN_ACK:
    case W3C_PING:
    case W3C_PONG:
        return W3C_TOKEN_SIZE;
    case W3C_JOIN_REJECT:
        return 1;
    case W3C_LEAVE:
        return W3C_LEAVE_SIZE;
    case W3C_STATE:
        return W3C_STATE_SIZE;
    case W3C_LOOK:
        return W3C_LOOK_SIZE;
    default:
        return -1;
    }
}

/* Sealed bytes of a STATE or LOOK: nonce, ciphertext, mac. */
static inline size_t w3c_sealed_size(uint8_t type)
{
    return (size_t)w3c_payload_size(type) - W3C_TRAILER_SIZE;
}

/* The plaintext body of a STATE or LOOK (p->state / p->look), the bytes that get sealed. */
static inline void w3c_body_put(const struct w3c_packet *p, uint8_t *b)
{
    if (p->type == W3C_STATE) {
        w3c_put_f32(b, p->state.x);
        w3c_put_f32(b + 4, p->state.y);
        w3c_put_f32(b + 8, p->state.z);
        w3c_put_f32(b + 12, p->state.yaw);
        w3c_put_f32(b + 16, p->state.speed);
        w3c_put_u32(b + 20, p->state.area);
        w3c_put_u32(b + 24, p->state.flags);
        w3c_put_u32(b + 28, p->state.time);
        w3c_put_u32(b + 32, p->state.weather);
        for (int i = 0; i < W3C_MAX_PLAYERS; i++)
            w3c_put_u32(b + 36 + 4 * i, p->state.echo[i]);
    } else {
        memset(b, 0, W3C_LOOK_BODY);
        b[0] = p->look.slot;
        for (size_t i = 0; i < W3C_LOOK_NAME && p->look.name[i] != '\0'; i++)
            b[1 + i] = (uint8_t)p->look.name[i];
    }
}

/* Reads and validates a decrypted body into p->state or p->look (p is unchanged on error): 0 or W3C_ERR_VALUE. */
static inline int w3c_body_get(struct w3c_packet *p, const uint8_t *b)
{
    if (p->type == W3C_STATE) {
        float x = w3c_get_f32(b), y = w3c_get_f32(b + 4), z = w3c_get_f32(b + 8), yaw = w3c_get_f32(b + 12);
        float speed = w3c_get_f32(b + 16);
        uint32_t time = w3c_get_u32(b + 28);
        if (!isfinite(x) || !isfinite(y) || !isfinite(z) || !isfinite(yaw) || !isfinite(speed) || speed < 0.0f ||
            time > W3C_DAY_SECONDS)
            return W3C_ERR_VALUE;
        p->state.x = x;
        p->state.y = y;
        p->state.z = z;
        p->state.yaw = yaw;
        p->state.speed = speed;
        p->state.area = w3c_get_u32(b + 20);
        p->state.flags = w3c_get_u32(b + 24);
        p->state.time = time;
        p->state.weather = w3c_get_u32(b + 32);
        for (int i = 0; i < W3C_MAX_PLAYERS; i++)
            p->state.echo[i] = w3c_get_u32(b + 36 + 4 * i);
        return 0;
    }
    if (b[0] >= W3C_LOOK_SLOTS || b[1 + W3C_LOOK_NAME] || b[2 + W3C_LOOK_NAME] || b[3 + W3C_LOOK_NAME])
        return W3C_ERR_VALUE;
    char name[W3C_LOOK_NAME + 1] = {0};
    size_t n = 0;
    while (n < W3C_LOOK_NAME && b[1 + n] >= 0x20 && b[1 + n] <= 0x7e) {
        name[n] = (char)b[1 + n];
        n++;
    }
    for (size_t i = n; i < W3C_LOOK_NAME; i++)
        if (b[1 + i] != 0)
            return W3C_ERR_VALUE; /* not printable ASCII, or a byte after the end of the name */
    p->look.slot = b[0];
    memcpy(p->look.name, name, sizeof name);
    return 0;
}

/* Returns bytes written; 0 if cap is too small or the type is unknown. */
static inline size_t w3c_encode(const struct w3c_packet *p, uint8_t *buf, size_t cap)
{
    int payload = w3c_payload_size(p->type);
    if (payload < 0)
        return 0;
    size_t len = W3C_HEADER_SIZE + (size_t)payload;
    if (cap < len)
        return 0;
    w3c_put_u32(buf, W3C_MAGIC);
    w3c_put_u16(buf + 4, p->protocol ? p->protocol : W3C_PROTOCOL_VERSION);
    buf[6] = p->type;
    buf[7] = p->player;
    w3c_put_u32(buf + 8, p->mod_version);
    w3c_put_u32(buf + 12, p->session);
    w3c_put_u32(buf + 16, p->seq);
    if (p->type == W3C_JOIN_REJECT) {
        buf[20] = p->reason;
    } else if (p->type == W3C_STATE || p->type == W3C_LOOK) {
        size_t sealed = w3c_sealed_size(p->type);
        memcpy(buf + W3C_HEADER_SIZE, p->sealed, sealed);
        w3c_put_u32(buf + W3C_HEADER_SIZE + sealed, p->gen);
    } else if (p->type == W3C_LEAVE) {
        w3c_put_u32(buf + 20, p->gen);
    } else if (p->type == W3C_JOIN_COOKIE) {
        w3c_put_u32(buf + 20, p->cookie);
        w3c_put_u32(buf + 24, p->session_hi);
    }
    if (p->type == W3C_JOIN_ACK || p->type == W3C_PING || p->type == W3C_PONG || p->type == W3C_STATE || p->type == W3C_LEAVE ||
        p->type == W3C_LOOK)
        w3c_put_u64(buf + len - W3C_TOKEN_SIZE, p->token);
    return len;
}

/* Returns 0 or a negative enum w3c_err. Does not check the mod version (the relay does). A JOIN or JOIN_REJECT of
 * another protocol version (1..65535) decodes (handshake frame) with p->protocol set; such a JOIN_REJECT reads as a version
 * mismatch whatever its reason byte. */
static inline int w3c_decode(const uint8_t *buf, size_t len, struct w3c_packet *p)
{
    if (len < W3C_HEADER_SIZE)
        return W3C_ERR_SHORT;
    if (w3c_get_u32(buf) != W3C_MAGIC)
        return W3C_ERR_MAGIC;
    uint16_t protocol = w3c_get_u16(buf + 4);
    int foreign = protocol != W3C_PROTOCOL_VERSION;
    if (protocol == 0 || (foreign && buf[6] != W3C_JOIN && buf[6] != W3C_JOIN_REJECT)) /* 0: encode's default */
        return W3C_ERR_PROTOCOL;
    int payload = w3c_payload_size(buf[6]);
    if (payload < 0)
        return W3C_ERR_TYPE;
    if (len != W3C_HEADER_SIZE + (size_t)payload)
        return W3C_ERR_LENGTH;

    struct w3c_packet out;
    memset(&out, 0, sizeof out);
    out.protocol = protocol;
    out.type = buf[6];
    out.player = buf[7];
    out.mod_version = w3c_get_u32(buf + 8);
    out.session = w3c_get_u32(buf + 12);
    out.seq = w3c_get_u32(buf + 16);
    if (out.type == W3C_JOIN_REJECT && foreign) {
        out.reason = W3C_REJECT_VERSION;
    } else if (out.type == W3C_JOIN_REJECT) {
        out.reason = buf[20];
        if (out.reason != W3C_REJECT_VERSION && out.reason != W3C_REJECT_FULL)
            return W3C_ERR_VALUE;
    } else if (out.type == W3C_STATE || out.type == W3C_LOOK) {
        size_t sealed = w3c_sealed_size(out.type);
        memcpy(out.sealed, buf + W3C_HEADER_SIZE, sealed);
        out.gen = w3c_get_u32(buf + W3C_HEADER_SIZE + sealed);
    } else if (out.type == W3C_LEAVE) {
        out.gen = w3c_get_u32(buf + 20);
    } else if (out.type == W3C_JOIN_COOKIE) {
        out.cookie = w3c_get_u32(buf + 20);
        out.session_hi = w3c_get_u32(buf + 24);
    }
    if (out.type == W3C_JOIN_ACK || out.type == W3C_PING || out.type == W3C_PONG || out.type == W3C_STATE || out.type == W3C_LEAVE ||
        out.type == W3C_LOOK)
        out.token = w3c_get_u64(buf + len - W3C_TOKEN_SIZE);
    *p = out;
    return 0;
}

#endif
