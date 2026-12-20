#undef NDEBUG
#include <assert.h>
#include <stdio.h>

#include "protocol.h"

static struct w3c_packet make(uint8_t type)
{
    struct w3c_packet p;
    memset(&p, 0, sizeof p);
    p.type = type;
    p.player = 3;
    p.mod_version = W3C_MOD_VERSION;
    p.session = 0xA1B2C3D4u;
    p.seq = 77;
    for (size_t i = 0; i < sizeof p.sealed; i++) /* the relay forwards these bytes untouched, whatever they are */
        p.sealed[i] = (uint8_t)(i * 7 + 1);
    return p;
}

static void roundtrip(struct w3c_packet in, size_t expect_len)
{
    uint8_t buf[W3C_MAX_PACKET];
    struct w3c_packet out;
    assert(w3c_encode(&in, buf, sizeof buf) == expect_len);
    assert(w3c_decode(buf, expect_len, &out) == 0);
    assert(out.type == in.type && out.player == in.player && out.mod_version == in.mod_version);
    assert(out.session == in.session && out.seq == in.seq);
    if (in.type == W3C_JOIN_REJECT)
        assert(out.reason == in.reason);
    if (in.type == W3C_LEAVE || w3c_is_sealed(in.type))
        assert(out.gen == in.gen);
    if (in.type == W3C_PONG)
        assert(memcmp(out.member_gen, in.member_gen, sizeof in.member_gen) == 0);
    if (w3c_is_sealed(in.type))
        assert(memcmp(out.sealed, in.sealed, w3c_sealed_size(in.type)) == 0);
    if (in.type == W3C_JOIN_COOKIE)
        assert(out.cookie == in.cookie && out.session_hi == in.session_hi);
    if (in.type == W3C_OPEN)
        assert(out.open.code == in.open.code && out.open.area == in.open.area);
    if (in.type == W3C_WORLDS) {
        assert(out.worlds.count == in.worlds.count);
        for (int i = 0; i < in.worlds.count; i++)
            assert(out.worlds.entry[i].code == in.worlds.entry[i].code &&
                   out.worlds.entry[i].area == in.worlds.entry[i].area &&
                   out.worlds.entry[i].players == in.worlds.entry[i].players);
    }
    assert(out.token == in.token);
}

/* OPEN, LIST, WORLDS (protocol 28): layouts, sizes, the refusals. */
static void open_worlds_tests(void)
{
    uint8_t buf[W3C_MAX_PACKET];
    struct w3c_packet p, out;
    size_t len;

    assert(W3C_HEADER_SIZE + W3C_OPEN_SIZE == 40 && W3C_HEADER_SIZE + W3C_LIST_SIZE == 72);
    assert(W3C_WORLDS_SIZE == 52 && W3C_WORLDS_SIZE <= W3C_LIST_SIZE);
    p = make(W3C_OPEN);
    p.open.code = 0x0123456789ABCDEFull;
    p.open.area = 7;
    p.token = 0x1122334455667788ull;
    roundtrip(p, W3C_HEADER_SIZE + W3C_OPEN_SIZE);
    len = w3c_encode(&p, buf, sizeof buf);
    assert(buf[20] == 0xEF && buf[27] == 0x01 && buf[28] == 7 && buf[29] == 0 && buf[32] == 0x88); /* code, area, token */
    buf[30] = 1; /* a padding byte */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    p.open.code = 0; /* no code */
    len = w3c_encode(&p, buf, sizeof buf);
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    assert(w3c_decode(buf, len - 1, &out) == W3C_ERR_LENGTH);

    p = make(W3C_LIST);
    roundtrip(p, W3C_HEADER_SIZE + W3C_LIST_SIZE);
    len = w3c_encode(&p, buf, sizeof buf);
    buf[len - 1] = 1; /* the padding is zero */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    assert(w3c_decode(buf, len - 1, &out) == W3C_ERR_LENGTH);

    p = make(W3C_WORLDS);
    roundtrip(p, W3C_HEADER_SIZE + W3C_WORLDS_SIZE); /* none */
    p.worlds.count = W3C_WORLDS_MAX;
    for (int i = 0; i < W3C_WORLDS_MAX; i++) {
        p.worlds.entry[i].code = 0x1000000000000001ull * (uint64_t)(i + 1);
        p.worlds.entry[i].area = (uint8_t)(i + 2);
        p.worlds.entry[i].players = (uint8_t)(i + 1); /* 1..4 */
    }
    roundtrip(p, W3C_HEADER_SIZE + W3C_WORLDS_SIZE);
    len = w3c_encode(&p, buf, sizeof buf);
    assert(buf[20] == W3C_WORLDS_MAX && buf[24] == 0x01 && buf[32] == 2 && buf[33] == 1); /* count, entry 0 */
    buf[33] = W3C_MAX_PLAYERS; /* a full session is never listed */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    buf[33] = 0;
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    buf[33] = 1;
    buf[34] = 1; /* the entry's zero bytes */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    buf[34] = 0;
    buf[20] = W3C_WORLDS_MAX + 1;
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    p.worlds.count = 1;
    len = w3c_encode(&p, buf, sizeof buf);
    assert(w3c_decode(buf, len, &out) == 0 && out.worlds.count == 1 && out.worlds.entry[1].code == 0);
    buf[24 + W3C_WORLD_ENTRY + 3] = 1; /* a byte of an entry past count */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    p.worlds.entry[0].code = 0;
    len = w3c_encode(&p, buf, sizeof buf);
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
}

/* A STATE or LOOK body through w3c_body_put and w3c_body_get. */
static void body_roundtrip(const struct w3c_packet *in)
{
    uint8_t body[W3C_BODY_MAX];
    struct w3c_packet out;
    memset(&out, 0, sizeof out);
    out.type = in->type;
    w3c_body_put(in, body);
    assert(w3c_body_get(&out, body) == 0);
    if (in->type == W3C_STATE) {
        assert(out.state.x == in->state.x && out.state.y == in->state.y);
        assert(out.state.z == in->state.z && out.state.yaw == in->state.yaw);
        assert(out.state.speed == in->state.speed && out.state.area == in->state.area);
        assert(out.state.flags == in->state.flags && out.state.time == in->state.time);
        assert(out.state.weather == in->state.weather);
        assert(memcmp(out.state.echo, in->state.echo, sizeof out.state.echo) == 0);
    } else if (in->type == W3C_EVENT) {
        assert(out.event.to == in->event.to && out.event.kind == in->event.kind && out.event.echo == in->event.echo);
        assert(out.event.seq == in->event.seq && out.event.ack == in->event.ack);
        assert(memcmp(out.event.arg, in->event.arg, sizeof out.event.arg) == 0);
    } else if (in->type == W3C_MOBS) {
        assert(out.mobs.encounter == in->mobs.encounter && out.mobs.slot == in->mobs.slot && out.mobs.count == in->mobs.count);
        for (int i = 0; i < W3C_MOB_MAX; i++) { /* field by field: the record struct has padding */
            assert(out.mobs.rec[i].id == in->mobs.rec[i].id && out.mobs.rec[i].template == in->mobs.rec[i].template);
            assert(out.mobs.rec[i].hp == in->mobs.rec[i].hp && out.mobs.rec[i].state == in->mobs.rec[i].state);
            assert(out.mobs.rec[i].x == in->mobs.rec[i].x && out.mobs.rec[i].y == in->mobs.rec[i].y);
            assert(out.mobs.rec[i].z == in->mobs.rec[i].z && out.mobs.rec[i].yaw == in->mobs.rec[i].yaw);
            assert(out.mobs.rec[i].speed == in->mobs.rec[i].speed);
        }
    } else if (in->type == W3C_VOICE) {
        assert(out.voice.seq == in->voice.seq && out.voice.len == in->voice.len);
        assert(memcmp(out.voice.data, in->voice.data, out.voice.len) == 0);
    } else {
        assert(out.look.slot == in->look.slot && strcmp(out.look.name, in->look.name) == 0);
    }
}

/* A sealed part is opaque to w3c_decode: whatever the bytes, only the length counts. */
static int body_get_state(const uint8_t *body)
{
    struct w3c_packet p;
    memset(&p, 0, sizeof p);
    p.type = W3C_STATE;
    return w3c_body_get(&p, body);
}

static size_t encode_state(uint8_t *buf)
{
    struct w3c_packet p = make(W3C_STATE);
    p.state.x = 1.5f;
    return w3c_encode(&p, buf, W3C_MAX_PACKET);
}

int main(void)
{
    struct w3c_packet p, out;
    uint8_t buf[W3C_MAX_PACKET + 1];
    size_t len;

    roundtrip(make(W3C_JOIN), W3C_HEADER_SIZE);
    p = make(W3C_PONG);
    p.token = 0x1122334455667788ull;
    p.member_gen[0] = 0x01020304u; /* players 1, 3 and 5 are members */
    p.member_gen[2] = 7;
    p.member_gen[4] = 0xFFFFFFFFu;
    roundtrip(p, W3C_HEADER_SIZE + W3C_PONG_SIZE);
    assert(w3c_encode(&p, buf, sizeof buf) == 48 && buf[20] == 0x04 && buf[23] == 0x01 && buf[28] == 7 && buf[31] == 0 &&
           buf[39] == 0xFF && buf[40] == 0x88 && buf[47] == 0x11);
    p = make(W3C_CHALLENGE);
    p.seq = 0xC00C1E5u; /* the cookie */
    roundtrip(p, W3C_HEADER_SIZE);
    p = make(W3C_JOIN_COOKIE);
    p.cookie = 0xDEADBEEFu;
    p.session_hi = 0x01020304u;
    roundtrip(p, W3C_HEADER_SIZE + W3C_JOIN_COOKIE_SIZE);
    assert(w3c_encode(&p, buf, sizeof buf) == 28 && buf[20] == 0xEF && buf[23] == 0xDE && buf[24] == 0x04 && buf[27] == 0x01);
    /* no reply larger than its request, but the frozen REJECT version to a JOIN */
    {
        uint8_t b2[W3C_MAX_PACKET];
        struct w3c_packet join = make(W3C_JOIN), jc = make(W3C_JOIN_COOKIE), ch = make(W3C_CHALLENGE);
        struct w3c_packet ack = make(W3C_JOIN_ACK), full = make(W3C_JOIN_REJECT);
        full.reason = W3C_REJECT_FULL;
        size_t join_len = w3c_encode(&join, b2, sizeof b2), jc_len = w3c_encode(&jc, b2, sizeof b2);
        assert(w3c_encode(&ch, b2, sizeof b2) <= join_len);
        assert(w3c_encode(&ack, b2, sizeof b2) <= jc_len);
        assert(w3c_encode(&full, b2, sizeof b2) <= jc_len);
    }
    p = make(W3C_JOIN_ACK);
    p.token = 0x0102030405060708ull;
    roundtrip(p, W3C_HEADER_SIZE + W3C_TOKEN_SIZE);
    assert(w3c_encode(&p, buf, sizeof buf) == W3C_HEADER_SIZE + W3C_TOKEN_SIZE); /* little-endian, last 8 bytes */
    assert(buf[20] == 0x08 && buf[27] == 0x01);
    p = make(W3C_PING);
    p.token = 0xFFFFFFFF00000001ull;
    roundtrip(p, W3C_HEADER_SIZE + W3C_TOKEN_SIZE);
    p = make(W3C_JOIN_REJECT);
    p.reason = W3C_REJECT_VERSION;
    roundtrip(p, W3C_HEADER_SIZE + 1);
    p.reason = W3C_REJECT_FULL;
    roundtrip(p, W3C_HEADER_SIZE + 1);
    p = make(W3C_LEAVE);
    p.gen = 0x01020304u;
    p.token = 0xA0A1A2A3A4A5A6A7ull;
    roundtrip(p, W3C_HEADER_SIZE + W3C_LEAVE_SIZE);

    p = make(W3C_STATE);
    p.state.x = -1234.5f;
    p.state.y = 0.0f;
    p.state.z = 98.25f;
    p.state.yaw = -179.5f;
    p.state.speed = 5.5f;
    p.state.area = 0xDEADBEEFu;
    p.state.flags = W3C_STATE_MOUNTED | W3C_STATE_DOWN | W3C_STATE_SCENE | W3C_STATE_SILVER | (51u << W3C_STATE_HEALTH_SHIFT) /* down, 50 % */
        | (W3C_ACTION_THROW << W3C_STATE_ACTION_SHIFT) | (0xA5u << W3C_STATE_ACTION_SEQ_SHIFT); /* throw, counter 0xA5 */
    p.state.time = W3C_DAY_SECONDS;
    p.state.weather = 0xA1B2C3D4u;
    for (int i = 0; i < W3C_MAX_PLAYERS; i++)
        p.state.echo[i] = 0x01020304u * (uint32_t)(i + 1);
    p.gen = 0xFEEDF00Du;
    p.token = 0x1122334455667788ull;
    roundtrip(p, W3C_HEADER_SIZE + W3C_STATE_SIZE);
    assert(W3C_STATE_SIZE == 108 && W3C_LOOK_SIZE == 104 && W3C_MOBS_SIZE == 284 && W3C_EVENT_SIZE == 120 && W3C_MAX_PACKET == 304);
    assert(W3C_VOICE_SIZE == 216 && W3C_HEADER_SIZE + W3C_VOICE_SIZE == 236 && W3C_VOICE_BODY == 164);
    assert(w3c_encode(&p, buf, sizeof buf) == W3C_HEADER_SIZE + W3C_STATE_SIZE); /* sealed part, generation, token */
    assert(memcmp(buf + 20, p.sealed, 96) == 0); /* nonce 24, body 56, mac 16 */
    assert(buf[116] == 0x0D && buf[119] == 0xFE && buf[120] == 0x88 && buf[127] == 0x11);
    body_roundtrip(&p); /* the body: x ... weather, little-endian */
    {
        uint8_t body[W3C_BODY_MAX];
        w3c_body_put(&p, body);
        assert(body[20] == 0xEF && body[23] == 0xDE && body[24] == (W3C_STATE_MOUNTED | W3C_STATE_DOWN | W3C_STATE_SCENE | W3C_STATE_SILVER) && body[25] == 51 && body[26] == 0x53 && body[27] == 0x0A && body[28] == 0x80 && body[30] == 0x01);
        assert(body[32] == 0xD4 && body[35] == 0xA1);
        assert(body[36] == 0x04 && body[39] == 0x01 && body[52] == 0x14 && body[55] == 0x05); /* echo[0], echo[4] */
    }
    p.state.time = 0; /* unknown */
    body_roundtrip(&p);

    /* layout: little-endian, magic bytes "W3CO" */
    p = make(W3C_CHALLENGE);
    p.player = 2;
    p.mod_version = 0x00010203u;
    p.session = 0x11223344u;
    p.seq = 0xAABBCCDDu;
    const uint8_t want[W3C_HEADER_SIZE] = {'W', '3', 'C', 'O', W3C_PROTOCOL_VERSION, 0, W3C_CHALLENGE, 2, 0x03, 0x02, 0x01, 0x00,
                                           0x44, 0x33, 0x22, 0x11, 0xDD, 0xCC, 0xBB, 0xAA};
    assert(w3c_encode(&p, buf, sizeof buf) == W3C_HEADER_SIZE);
    assert(memcmp(buf, want, sizeof want) == 0);

    /* header rejects */
    len = encode_state(buf);
    assert(len == W3C_HEADER_SIZE + W3C_STATE_SIZE);
    buf[0] ^= 0xFF;
    assert(w3c_decode(buf, len, &out) == W3C_ERR_MAGIC);
    len = encode_state(buf);
    buf[4] = 3; /* v3 packet */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_PROTOCOL);
    len = encode_state(buf);
    buf[6] = 0;
    assert(w3c_decode(buf, len, &out) == W3C_ERR_TYPE);
    buf[6] = 99;
    assert(w3c_decode(buf, len, &out) == W3C_ERR_TYPE);
    buf[6] = W3C_VOICE + 1;
    assert(w3c_decode(buf, len, &out) == W3C_ERR_TYPE);
    open_worlds_tests();

    /* handshake frame: a JOIN or JOIN_REJECT of another protocol version decodes, a foreign REJECT reads as version */
    p = make(W3C_JOIN);
    p.protocol = W3C_PROTOCOL_VERSION + 7;
    len = w3c_encode(&p, buf, sizeof buf);
    assert(len == W3C_HEADER_SIZE && w3c_get_u16(buf + 4) == W3C_PROTOCOL_VERSION + 7);
    assert(w3c_decode(buf, len, &out) == 0 && out.type == W3C_JOIN && out.protocol == W3C_PROTOCOL_VERSION + 7);
    assert(out.session == p.session && out.seq == p.seq);
    p = make(W3C_JOIN_REJECT);
    p.protocol = 1;
    p.reason = W3C_REJECT_FULL;
    len = w3c_encode(&p, buf, sizeof buf);
    buf[20] = 99; /* any reason byte */
    assert(w3c_decode(buf, len, &out) == 0 && out.protocol == 1 && out.reason == W3C_REJECT_VERSION);
    for (int t = W3C_JOIN_ACK; t <= W3C_VOICE; t++) { /* nothing else crosses versions */
        if (t == W3C_JOIN_REJECT)
            continue;
        p = make((uint8_t)t);
        len = w3c_encode(&p, buf, sizeof buf);
        w3c_put_u16(buf + 4, W3C_PROTOCOL_VERSION - 1);
        assert(w3c_decode(buf, len, &out) == W3C_ERR_PROTOCOL);
    }
    p = make(W3C_JOIN);
    len = w3c_encode(&p, buf, sizeof buf);
    assert(w3c_decode(buf, len, &out) == 0 && out.protocol == W3C_PROTOCOL_VERSION);
    w3c_put_u16(buf + 4, 2);
    assert(w3c_decode(buf, len + 1, &out) == W3C_ERR_LENGTH); /* the frozen length still applies */
    w3c_put_u16(buf + 4, 0);
    assert(w3c_decode(buf, len, &out) == W3C_ERR_PROTOCOL); /* 0 is encode's default, never on the wire */

    /* STATE (a protocol 7 size), LEAVE, JOIN_ACK, PING, PONG and LOOK without their token */
    len = encode_state(buf);
    assert(w3c_decode(buf, len - W3C_TOKEN_SIZE, &out) == W3C_ERR_LENGTH);
    for (int t = W3C_JOIN_ACK; t <= W3C_VOICE; t++) {
        if (t != W3C_JOIN_ACK && t != W3C_PING && t != W3C_PONG && t != W3C_LEAVE && !w3c_is_sealed((uint8_t)t))
            continue;
        p = make((uint8_t)t);
        len = w3c_encode(&p, buf, sizeof buf);
        assert(w3c_decode(buf, len - W3C_TOKEN_SIZE, &out) == W3C_ERR_LENGTH);
    }

    /* every truncation, then a trailing byte */
    len = encode_state(buf);
    for (size_t n = 0; n < len; n++) {
        int r = w3c_decode(buf, n, &out);
        assert(r == (n < W3C_HEADER_SIZE ? W3C_ERR_SHORT : W3C_ERR_LENGTH));
    }
    buf[len] = 0;
    assert(w3c_decode(buf, len + 1, &out) == W3C_ERR_LENGTH);

    /* value rejects: of a decrypted STATE body (w3c_decode never sees them) */
    uint8_t body[W3C_BODY_MAX];
    p = make(W3C_STATE);
    w3c_body_put(&p, body);
    assert(body_get_state(body) == 0);
    const uint32_t bad_floats[] = {0x7FC00000u /* NaN */, 0x7F800000u /* +inf */, 0xFF800000u /* -inf */};
    const size_t float_offsets[] = {0, 4, 8, 12, 16}; /* x, y, z, yaw, speed */
    for (size_t i = 0; i < sizeof bad_floats / sizeof bad_floats[0]; i++) {
        for (size_t o = 0; o < sizeof float_offsets / sizeof float_offsets[0]; o++) {
            w3c_body_put(&p, body);
            w3c_put_u32(body + float_offsets[o], bad_floats[i]);
            assert(body_get_state(body) == W3C_ERR_VALUE);
        }
    }
    w3c_body_put(&p, body);
    w3c_put_f32(body + 16, -0.5f); /* negative speed */
    assert(body_get_state(body) == W3C_ERR_VALUE);
    w3c_put_f32(body + 16, -0.0f); /* -0 compares equal to 0: allowed */
    assert(body_get_state(body) == 0);
    w3c_body_put(&p, body);
    w3c_put_u32(body + 28, W3C_DAY_SECONDS + 1); /* time of day past midnight */
    assert(body_get_state(body) == W3C_ERR_VALUE);
    {
        struct w3c_packet keep = make(W3C_STATE); /* an error leaves the packet as it was */
        keep.state.x = 7.0f;
        w3c_put_u32(body + 28, W3C_DAY_SECONDS + 1);
        assert(w3c_body_get(&keep, body) == W3C_ERR_VALUE && keep.state.x == 7.0f);
    }
    /* w3c_decode checks only the length of a STATE or LOOK, so the relay needs no key */
    len = encode_state(buf);
    memset(buf + 20, 0xFF, w3c_sealed_size(W3C_STATE));
    assert(w3c_decode(buf, len, &out) == 0);
    p = make(W3C_JOIN_REJECT);
    p.reason = 3;
    len = w3c_encode(&p, buf, sizeof buf);
    assert(len == W3C_HEADER_SIZE + 1);
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);

    /* LOOK: a name, an empty slot, a full 48 characters; bad slot, padding, characters and gaps are refused */
    p = make(W3C_LOOK);
    p.look.slot = W3C_LOOK_STEEL_SWORD;
    strcpy(p.look.name, "Long Steel Sword");
    p.gen = 9;
    p.token = 0x0102030405060708ull;
    roundtrip(p, W3C_HEADER_SIZE + W3C_LOOK_SIZE);
    body_roundtrip(&p);
    p.look.name[0] = '\0';
    p.look.slot = W3C_LOOK_SLOTS - 1;
    body_roundtrip(&p);
    memset(p.look.name, 'x', W3C_LOOK_NAME);
    p.look.name[W3C_LOOK_NAME] = '\0';
    body_roundtrip(&p);
    assert(W3C_BODY_MAX == W3C_MOBS_BODY && W3C_MOBS_BODY == 232 && W3C_LOOK_BODY == 1 + W3C_LOOK_NAME + 3);
    strcpy(p.look.name, "Starting Armor");
    w3c_body_put(&p, body);
    w3c_encode(&p, buf, sizeof buf);
    assert(w3c_get_u32(buf + W3C_HEADER_SIZE + 92) == 9); /* the generation follows the 92 sealed bytes */
    struct w3c_packet lk = make(W3C_LOOK);
    body[0] = W3C_LOOK_SLOTS;
    assert(w3c_body_get(&lk, body) == W3C_ERR_VALUE);
    body[0] = 0;
    body[50] = 1; /* padding */
    assert(w3c_body_get(&lk, body) == W3C_ERR_VALUE);
    body[50] = 0;
    body[3] = 0x7f; /* not printable */
    assert(w3c_body_get(&lk, body) == W3C_ERR_VALUE);
    body[3] = 0xc3; /* not ASCII */
    assert(w3c_body_get(&lk, body) == W3C_ERR_VALUE);
    body[3] = 'a';
    body[1 + 20] = 'z'; /* a byte after the end of the name */
    assert(w3c_body_get(&lk, body) == W3C_ERR_VALUE);
    body[1 + 20] = 0;
    assert(w3c_body_get(&lk, body) == 0 && strcmp(lk.look.name, "Starting Armor") == 0);

    /* MOBS: eight records round trip at W3C_MAX_PACKET; every bad body is refused, and an error leaves p as it was */
    p = make(W3C_MOBS);
    p.mobs.encounter = 0xFEDCBA98u;
    p.mobs.slot = W3C_MOB_SLOTS - 1;
    p.mobs.count = W3C_MOB_MAX;
    for (int i = 0; i < W3C_MOB_MAX; i++) {
        p.mobs.rec[i].id = (uint16_t)(1000 + i);
        p.mobs.rec[i].template = (uint8_t)(1 + i);
        p.mobs.rec[i].hp = (uint8_t)(255 - 30 * i);
        p.mobs.rec[i].x = 1.5f + (float)i;
        p.mobs.rec[i].y = -2.5f;
        p.mobs.rec[i].z = 100.0f;
        p.mobs.rec[i].yaw = 90.0f;
        p.mobs.rec[i].speed = 0.25f * (float)i;
        p.mobs.rec[i].state = (uint8_t)(i * 2 & W3C_MOB_STATES);
    }
    p.gen = 5;
    p.token = 0x0102030405060708ull;
    roundtrip(p, W3C_MAX_PACKET);
    assert(w3c_get_u32(buf) == W3C_MAGIC && W3C_HEADER_SIZE + W3C_MOBS_SIZE == 304);
    body_roundtrip(&p);
    p.mobs.count = 1; /* a short pack: the rest of the records is zero */
    memset(p.mobs.rec + 1, 0, sizeof p.mobs.rec - sizeof p.mobs.rec[0]);
    body_roundtrip(&p);
    p.mobs.rec[0].hp = 0; /* dead */
    body_roundtrip(&p);
    p.mobs.rec[0].hp = 255;
    struct w3c_packet mb = make(W3C_MOBS);
    mb.mobs.encounter = 7;
    w3c_body_put(&p, body);
    assert(w3c_body_get(&mb, body) == 0 && mb.mobs.encounter == 0xFEDCBA98u && mb.mobs.rec[0].state == 0);
    p.mobs.rec[0].state = W3C_MOB_STATES; /* every bit */
    body_roundtrip(&p);
    mb.mobs.encounter = 7;
#define MOBS_BAD(edit)                                                   \
    do {                                                                 \
        w3c_body_put(&p, body);                                          \
        edit;                                                            \
        assert(w3c_body_get(&mb, body) == W3C_ERR_VALUE && mb.mobs.encounter == 7); \
    } while (0)
    MOBS_BAD(body[5] = 0);                 /* count 0 */
    MOBS_BAD(body[5] = W3C_MOB_MAX + 1);   /* count 9 */
    MOBS_BAD(body[4] = W3C_MOB_SLOTS);     /* slot 4 */
    MOBS_BAD(w3c_put_u32(body, 0));        /* encounter 0 */
    MOBS_BAD(w3c_put_u16(body + 8, 0));    /* id 0 within count */
    MOBS_BAD(body[8 + 2] = 0);             /* template 0 within count */
    MOBS_BAD(body[6] = 1);                 /* u16 pad */
    MOBS_BAD(body[7] = 1);
    MOBS_BAD(body[8 + W3C_MOB_RECORD + 3] = 1); /* a record past count */
    MOBS_BAD(body[8 + 7 * W3C_MOB_RECORD + 27] = 1);
    MOBS_BAD(body[8 + 24] = 16); /* an unknown state bit */
    MOBS_BAD(body[8 + 25] = 1);  /* state padding */
    MOBS_BAD(body[8 + 26] = 1);
    MOBS_BAD(body[8 + 27] = 1);
    for (size_t i = 0; i < sizeof bad_floats / sizeof bad_floats[0]; i++)
        for (size_t o = 4; o <= 20; o += 4) /* x, y, z, yaw, speed of record 0 */
            MOBS_BAD(w3c_put_u32(body + 8 + o, bad_floats[i]));
    MOBS_BAD(w3c_put_f32(body + 8 + 20, -0.5f)); /* negative speed */
#undef MOBS_BAD
    p = make(W3C_MOBS);
    assert(w3c_encode(&p, buf, W3C_MAX_PACKET - 1) == 0);

    /* VOICE: 236 bytes on the wire; length 0, above W3C_VOICE_OPUS_MAX and data after the length are refused */
    p = make(W3C_VOICE);
    p.voice.seq = 0xFFFE;
    p.voice.len = 37;
    for (int i = 0; i < p.voice.len; i++)
        p.voice.data[i] = (uint8_t)(i + 1);
    p.gen = 3;
    p.token = 0x0102030405060708ull;
    roundtrip(p, 236);
    w3c_body_put(&p, body);
    assert(body[0] == 0xFE && body[1] == 0xFF && body[2] == 37 && body[3] == 0 && body[4] == 1 && body[40] == 37 && body[41] == 0);
    struct w3c_packet vo = make(W3C_VOICE);
    body_roundtrip(&p);
    assert(w3c_body_get(&vo, body) == 0 && vo.voice.seq == 0xFFFE && vo.voice.len == 37 && vo.voice.data[36] == 37 &&
           vo.voice.data[37] == 0);
    vo.voice.len = 9; /* an error leaves p as it was */
#define VOICE_BAD(edit)                                                 \
    do {                                                                \
        w3c_body_put(&p, body);                                         \
        edit;                                                           \
        assert(w3c_body_get(&vo, body) == W3C_ERR_VALUE && vo.voice.len == 9); \
    } while (0)
    VOICE_BAD(w3c_put_u16(body + 2, 0));                       /* length 0 */
    VOICE_BAD(w3c_put_u16(body + 2, W3C_VOICE_OPUS_MAX + 1)); /* length 161 */
    VOICE_BAD(w3c_put_u16(body + 2, 0xFFFF));
    VOICE_BAD(body[4 + 37] = 1);                               /* a byte after the data */
    VOICE_BAD(body[4 + W3C_VOICE_OPUS_MAX - 1] = 1);           /* the last byte */
    p.voice.len = W3C_VOICE_OPUS_MAX; /* the largest frame is valid */
    memset(p.voice.data, 0xAB, sizeof p.voice.data);
    w3c_body_put(&p, body);
    assert(w3c_body_get(&vo, body) == 0 && vo.voice.len == W3C_VOICE_OPUS_MAX && vo.voice.data[159] == 0xAB);
    p.voice.len = 0; /* put never reads past the data */
    w3c_body_put(&p, body);
    assert(w3c_body_get(&vo, body) == W3C_ERR_VALUE);

    /* EVENT: a HIT and an ACK round trip (120 bytes sealed, 140 with the header); every bad body is refused */
    p = make(W3C_EVENT);
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_HIT, .echo = 0xA1B2C3D4u, .seq = 0xFFFFFFFFu, .ack = 5,
                                 .arg = {0xFFFF, 7, INT32_MAX}};
    p.gen = 3;
    p.token = 0x0102030405060708ull;
    roundtrip(p, W3C_HEADER_SIZE + W3C_EVENT_SIZE);
    assert(W3C_HEADER_SIZE + W3C_EVENT_SIZE == 140 && W3C_EVENT_BODY == 68);
    body_roundtrip(&p);
    w3c_body_put(&p, body);
    assert(body[0] == 2 && body[1] == W3C_EVENT_HIT && body[4] == 0xD4 && body[7] == 0xA1 && body[8] == 0xFF && body[12] == 5);
    assert(body[16] == 0xFF && body[17] == 0xFF && body[20] == 7 && body[24] == 0xFF && body[27] == 0x7F);
    struct w3c_packet ev = make(W3C_EVENT);
    ev.event.to = 9; /* an error leaves p as it was */
#define EVENT_BAD(edit)                                                  \
    do {                                                                 \
        w3c_body_put(&p, body);                                          \
        edit;                                                            \
        assert(w3c_body_get(&ev, body) == W3C_ERR_VALUE && ev.event.to == 9); \
    } while (0)
    EVENT_BAD(body[0] = 0);                     /* to 0 */
    EVENT_BAD(body[0] = W3C_MAX_PLAYERS + 1);   /* to 6 */
    EVENT_BAD(body[2] = 1);                     /* u16 */
    EVENT_BAD(w3c_put_u32(body + 4, 0));        /* echo 0 */
    EVENT_BAD(body[1] = W3C_EVENT_FASTTRAVEL + 1); /* unknown kind */
    EVENT_BAD(body[28] = 'x');                  /* a name on a HIT */
    EVENT_BAD(w3c_put_u32(body + 16, 0));       /* mob 0 */
    EVENT_BAD(w3c_put_u32(body + 16, 0x10000)); /* mob 65536 */
    EVENT_BAD(w3c_put_u32(body + 20, 0));       /* encounter 0 */
    EVENT_BAD(w3c_put_u32(body + 24, 0x80000000u)); /* damage past INT32_MAX */
    w3c_put_u32(body + 24, 0); /* damage 0 is a valid HIT */
    w3c_put_u32(body + 16, 1);
    assert(w3c_body_get(&ev, body) == 0 && ev.event.arg[2] == 0 && ev.event.to == 2);
    /* EFFECT: the same mob and encounter rules, a known effect code */
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_EFFECT, .echo = 1, .seq = 1, .arg = {0xFFFF, 7, W3C_EFFECT_STAGGER}};
    body_roundtrip(&p);
    ev.event.to = 9;
    EVENT_BAD(w3c_put_u32(body + 24, 0));                /* no effect */
    EVENT_BAD(w3c_put_u32(body + 24, W3C_EFFECT_COUNT)); /* unknown effect */
    EVENT_BAD(w3c_put_u32(body + 24, W3C_EFFECT_SLOWDOWN)); /* a duel HIT's effect, not a monster's */
    EVENT_BAD(w3c_put_u32(body + 16, 0));                /* mob 0 */
    EVENT_BAD(w3c_put_u32(body + 20, 0));                /* encounter 0 */
    /* NEST: the nest's encounter, not 0, and nothing else */
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_NEST, .echo = 1, .seq = 1, .arg = {0xA9330891u, 0, 0}};
    body_roundtrip(&p);
    ev.event.to = 9;
    EVENT_BAD(w3c_put_u32(body + 16, 0)); /* encounter 0 */
    EVENT_BAD(w3c_put_u32(body + 20, 1)); /* a second arg */
    EVENT_BAD(w3c_put_u32(body + 24, 1)); /* a third arg */
    /* MOBHIT: as HIT */
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_MOBHIT, .echo = 1, .seq = 1, .arg = {3, 0xA9330891u, 142}};
    body_roundtrip(&p);
    ev.event.to = 9;
    EVENT_BAD(w3c_put_u32(body + 16, 0));           /* mob 0 */
    EVENT_BAD(w3c_put_u32(body + 16, 0x10000));     /* mob 65536 */
    EVENT_BAD(w3c_put_u32(body + 20, 0));           /* encounter 0 */
    EVENT_BAD(w3c_put_u32(body + 24, 0x80000000u)); /* damage past INT32_MAX */
    /* QUEST: a quest title id, an objective title id or 0, a status 1..3 */
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_QUEST, .echo = 1, .seq = 1, .arg = {INT32_MAX, 0, 3}};
    body_roundtrip(&p);
    p.event.arg[1] = INT32_MAX;
    body_roundtrip(&p);
    ev.event.to = 9;
    EVENT_BAD(w3c_put_u32(body + 16, 0));           /* no quest */
    EVENT_BAD(w3c_put_u32(body + 16, 0x80000000u)); /* quest id past INT32_MAX */
    EVENT_BAD(w3c_put_u32(body + 20, 0x80000000u)); /* objective id past INT32_MAX */
    EVENT_BAD(w3c_put_u32(body + 24, 0));           /* inactive */
    EVENT_BAD(w3c_put_u32(body + 24, 4));           /* unknown status */
    /* DUEL: an op, then per op a player and a value in range (docs/m7-design.md section 3) */
    {
        static const struct {
            uint32_t op, a, b;
        } good[] = {
            {W3C_DUEL_CHALLENGE, 1, 0}, {W3C_DUEL_ACCEPT, W3C_MAX_PLAYERS, 0}, {W3C_DUEL_START, 2, 0},
            {W3C_DUEL_END, 0, W3C_DUEL_KNOCKOUT}, {W3C_DUEL_END, W3C_MAX_PLAYERS, W3C_DUEL_REASON_COUNT - 1},
            {W3C_DUEL_FORFEIT, 3, 0}, {W3C_DUEL_CLAIM, 4, 0}, {W3C_DUEL_CLAIM, 4, 255}, {W3C_DUEL_HIT, 5, 1},
            {W3C_DUEL_HIT, 5, W3C_DUEL_POINTS - 1}, {W3C_DUEL_CANCEL, 1, 0},
            {W3C_DUEL_CLAIM, 2, 7 | W3C_DUEL_SIGN_AARD << W3C_DUEL_SIGN_SHIFT},
            {W3C_DUEL_CLAIM, 2, 255 | (W3C_DUEL_SIGN_COUNT - 1) << W3C_DUEL_SIGN_SHIFT},
            {W3C_DUEL_HIT, 3, 4 | W3C_EFFECT_STAGGER << W3C_DUEL_SIGN_SHIFT},
            {W3C_DUEL_HIT, 3, (W3C_DUEL_POINTS - 1) | W3C_EFFECT_STAGGER << W3C_DUEL_SIGN_SHIFT},
            {W3C_DUEL_HIT, 3, 1 | W3C_EFFECT_BURNING << W3C_DUEL_SIGN_SHIFT},
            {W3C_DUEL_CLAIM, 2, 9 | W3C_DUEL_SIGN_YRDEN << W3C_DUEL_SIGN_SHIFT},
            {W3C_DUEL_CLAIM, 2, 9 | W3C_DUEL_SIGN_AXII << W3C_DUEL_SIGN_SHIFT},
            {W3C_DUEL_CLAIM, 2, 9 | W3C_DUEL_SIGN_GRAPESHOT << W3C_DUEL_SIGN_SHIFT},
            {W3C_DUEL_CLAIM, 2, 9 | W3C_DUEL_SIGN_DRAGONS_DREAM << W3C_DUEL_SIGN_SHIFT},
            {W3C_DUEL_CLAIM, 2, 9 | W3C_DUEL_SIGN_BOLT << W3C_DUEL_SIGN_SHIFT}, /* the last one */
            {W3C_DUEL_HIT, 3, 2 | W3C_EFFECT_SLOWDOWN << W3C_DUEL_SIGN_SHIFT},
        };
        static const struct {
            uint32_t op, a, b;
        } bad[] = {
            {0, 1, 0}, {W3C_DUEL_OP_COUNT, 1, 0},                                      /* unknown op */
            {W3C_DUEL_CHALLENGE, 0, 0}, {W3C_DUEL_ACCEPT, W3C_MAX_PLAYERS + 1, 0}, /* no such player */
            {W3C_DUEL_START, 2, 1}, {W3C_DUEL_FORFEIT, 2, 1}, {W3C_DUEL_CANCEL, 2, 1}, /* a value where 0 belongs */
            {W3C_DUEL_END, W3C_MAX_PLAYERS + 1, W3C_DUEL_KNOCKOUT}, {W3C_DUEL_END, 1, 0},
            {W3C_DUEL_END, 1, W3C_DUEL_REASON_COUNT},                                  /* winner, reason */
            {W3C_DUEL_CLAIM, 0, 1}, {W3C_DUEL_CLAIM, 1, W3C_DUEL_SIGN_COUNT << W3C_DUEL_SIGN_SHIFT}, /* victim, sign */
            {W3C_DUEL_CLAIM, 1, 1u << 16}, {W3C_DUEL_CLAIM, 1, 0x80000000u},      /* bits above the sign */
            {W3C_DUEL_HIT, 0, 1}, {W3C_DUEL_HIT, 1, 0}, {W3C_DUEL_HIT, 1, W3C_DUEL_POINTS}, /* attacker, points */
            {W3C_DUEL_HIT, 1, 0x100}, {W3C_DUEL_HIT, 1, 1 | W3C_EFFECT_COUNT << W3C_DUEL_SIGN_SHIFT}, /* effect only, effect */
            {W3C_DUEL_HIT, 1, 1 | W3C_EFFECT_KNOCKDOWN << W3C_DUEL_SIGN_SHIFT}, /* an effect no sign gives */
            {W3C_DUEL_HIT, 1, 1u << 16}, {W3C_DUEL_HIT, 1, 1 | 0x80000000u},       /* bits above the effect */
        };
        for (size_t i = 0; i < sizeof good / sizeof good[0]; i++) {
            p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_DUEL, .echo = 1, .seq = 1, .arg = {good[i].op, good[i].a, good[i].b}};
            body_roundtrip(&p);
        }
        for (size_t i = 0; i < sizeof bad / sizeof bad[0]; i++) {
            p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_DUEL, .echo = 1, .seq = 1, .arg = {bad[i].op, bad[i].a, bad[i].b}};
            ev.event.to = 9;
            EVENT_BAD((void)0);
        }
    }
    {
        static const uint32_t good[][3] = {
            {W3C_GOLD_GIVE, 1, 1}, {W3C_GOLD_GOT, INT32_MAX, W3C_GOLD_MAX}, {W3C_GOLD_GIVE, 77, 500},
        };
        static const uint32_t bad[][3] = {
            {0, 1, 1}, {W3C_GOLD_OP_COUNT, 1, 1},                              /* op */
            {W3C_GOLD_GIVE, 0, 1}, {W3C_GOLD_GOT, 0x80000000u, 1},             /* id 0, id past INT32_MAX */
            {W3C_GOLD_GIVE, 1, 0}, {W3C_GOLD_GOT, 1, W3C_GOLD_MAX + 1},        /* amount */
            {W3C_GOLD_GIVE, 1, 0xFFFFFFFFu}, {W3C_GOLD_GIVE, 1, 0x80000000u},  /* amount -1 and past INT32_MAX as a script int */
        };
        for (size_t i = 0; i < sizeof good / sizeof good[0]; i++) {
            p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_GOLD, .echo = 1, .seq = 1, .arg = {good[i][0], good[i][1], good[i][2]}};
            body_roundtrip(&p);
        }
        for (size_t i = 0; i < sizeof bad / sizeof bad[0]; i++) {
            p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_GOLD, .echo = 1, .seq = 1, .arg = {bad[i][0], bad[i][1], bad[i][2]}};
            ev.event.to = 9;
            EVENT_BAD((void)0);
        }
    }
    p.event = (struct w3c_event){.to = 4, .kind = W3C_EVENT_ACK, .echo = 1, .ack = 0xFFFFFFFFu};
    body_roundtrip(&p);
    ev.event.to = 9;
    EVENT_BAD(w3c_put_u32(body + 8, 1));  /* ACK with a seq */
    EVENT_BAD(w3c_put_u32(body + 20, 1)); /* ACK with an arg */
    /* REWARD: a name of [A-Za-z0-9_], 1..40 chars, then zeros; no arg */
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_REWARD, .echo = 1, .seq = 1, .name = "Reward_Q101"};
    body_roundtrip(&p);
    roundtrip(p, W3C_HEADER_SIZE + W3C_EVENT_SIZE);
    w3c_body_put(&p, body);
    assert(w3c_body_get(&ev, body) == 0 && strcmp(ev.event.name, "Reward_Q101") == 0);
    ev.event.to = 9;
    EVENT_BAD(body[28] = 0);                    /* empty name */
    EVENT_BAD(body[30] = '-');
    EVENT_BAD(body[30] = ' ');
    EVENT_BAD(body[30] = 0x80);
    EVENT_BAD(body[28 + 39] = 'x');             /* a byte after the end of the name */
    EVENT_BAD(w3c_put_u32(body + 16, 1));       /* arg with a REWARD */
    w3c_body_put(&p, body);
    memset(body + 28, 'a', W3C_EVENT_NAME);     /* 40 characters fill the field */
    assert(w3c_body_get(&ev, body) == 0 && strlen(ev.event.name) == W3C_EVENT_NAME);
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_GOLD, .echo = 1, .seq = 1, .arg = {1, 1, 1}, .name = "x"};
    w3c_body_put(&p, body);
    assert(w3c_body_get(&ev, body) == W3C_ERR_VALUE); /* a name on a GOLD */
    /* ITEM (protocol 31): GIVE and PART carry a name of [A-Za-z0-9_ ] (no leading space), GOT and BACK none */
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_ITEM, .echo = 1, .seq = 1,
                                 .arg = {W3C_ITEM_GIVE | 101u << 8 | (uint32_t)W3C_ITEM_PARTS << 16, INT32_MAX, W3C_ITEM_MAX},
                                 .name = "Short sword 1"};
    body_roundtrip(&p);
    w3c_body_put(&p, body);
    assert(w3c_body_get(&ev, body) == 0 && strcmp(ev.event.name, "Short sword 1") == 0);
    ev.event.to = 9;
    EVENT_BAD(body[28] = 0);                                         /* GIVE without a name */
    EVENT_BAD(body[28] = ' ');                                       /* a leading space */
    EVENT_BAD(body[30] = '-');
    EVENT_BAD(w3c_put_u32(body + 16, W3C_ITEM_GIVE | 102u << 8));     /* durability past 100 % + 1 */
    EVENT_BAD(w3c_put_u32(body + 16, W3C_ITEM_GIVE | (W3C_ITEM_PARTS + 1u) << 16)); /* too many parts */
    EVENT_BAD(w3c_put_u32(body + 20, 0));                             /* transfer id 0 */
    EVENT_BAD(w3c_put_u32(body + 20, 0x80000000u));                   /* transfer id past INT32_MAX */
    EVENT_BAD(w3c_put_u32(body + 24, 0));                             /* quantity 0 */
    EVENT_BAD(w3c_put_u32(body + 24, W3C_ITEM_MAX + 1));
    EVENT_BAD(w3c_put_u32(body + 16, 0));                             /* op 0 */
    EVENT_BAD(w3c_put_u32(body + 16, W3C_ITEM_OP_COUNT));             /* unknown op */
    EVENT_BAD(w3c_put_u32(body + 16, W3C_ITEM_GOT));                  /* GOT with a name */
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_ITEM, .echo = 1, .seq = 1, .arg = {W3C_ITEM_PART | 255u << 8, 1, W3C_ITEM_PARTS},
                                 .name = "autogen_steel_dmg"};
    body_roundtrip(&p);
    ev.event.to = 9;
    EVENT_BAD(w3c_put_u32(body + 16, W3C_ITEM_PART));                 /* count 0 */
    EVENT_BAD(w3c_put_u32(body + 16, W3C_ITEM_PART | 1u << 8 | 1u << 16)); /* y on a PART */
    EVENT_BAD(w3c_put_u32(body + 24, 0));                             /* index 0 */
    EVENT_BAD(w3c_put_u32(body + 24, W3C_ITEM_PARTS + 1));
    for (uint32_t op = W3C_ITEM_GOT; op <= W3C_ITEM_BACK; op++) {
        p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_ITEM, .echo = 1, .seq = 1, .arg = {op, 7, 1}};
        body_roundtrip(&p);
        ev.event.to = 9;
        EVENT_BAD(body[28] = 'x');                                    /* a name on a GOT or BACK */
        EVENT_BAD(w3c_put_u32(body + 16, op | 1u << 8));              /* x on a GOT or BACK */
        EVENT_BAD(w3c_put_u32(body + 24, 0));                         /* quantity 0 */
    }
    /* PING (protocol 32): an area code and x, y as int32 within W3C_MAP_MAX, no name */
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_PING, .echo = 1, .seq = 1,
                                 .arg = {255, (uint32_t)-W3C_MAP_MAX, W3C_MAP_MAX}};
    body_roundtrip(&p);
    w3c_body_put(&p, body);
    assert(w3c_body_get(&ev, body) == 0 && (int32_t)ev.event.arg[1] == -W3C_MAP_MAX && ev.event.arg[2] == W3C_MAP_MAX);
    ev.event.to = 9;
    EVENT_BAD(w3c_put_u32(body + 16, 0));                             /* area 0 */
    EVENT_BAD(w3c_put_u32(body + 16, 256));                           /* area past 255 */
    EVENT_BAD(w3c_put_u32(body + 20, (uint32_t)-(W3C_MAP_MAX + 1)));   /* x past -W3C_MAP_MAX */
    EVENT_BAD(w3c_put_u32(body + 24, W3C_MAP_MAX + 1));               /* y past W3C_MAP_MAX */
    EVENT_BAD(w3c_put_u32(body + 24, 0x80000000u));                   /* y INT32_MIN */
    EVENT_BAD(body[28] = 'x');                                        /* a name */
    /* FASTTRAVEL (protocol 32): area | the world left (1..255) << 8 | int16 z << 16, x and y as PING */
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_FASTTRAVEL, .echo = 1, .seq = 1,
                                 .arg = {4 | 255u << 8 | (uint32_t)(uint16_t)-W3C_MAP_Z << 16, 1589, (uint32_t)-920}};
    body_roundtrip(&p);
    w3c_body_put(&p, body);
    assert(w3c_body_get(&ev, body) == 0 && (int16_t)(ev.event.arg[0] >> 16) == -W3C_MAP_Z && (ev.event.arg[0] >> 8 & 0xff) == 255 &&
           (int32_t)ev.event.arg[2] == -920);
    ev.event.to = 9;
    EVENT_BAD(w3c_put_u32(body + 16, 4));                             /* no world left */
    EVENT_BAD(w3c_put_u32(body + 16, (uint32_t)(W3C_MAP_Z + 1) << 16 | 1u << 8 | 4)); /* z past W3C_MAP_Z */
    EVENT_BAD(w3c_put_u32(body + 16, (uint32_t)(uint16_t)-(W3C_MAP_Z + 1) << 16 | 1u << 8 | 4)); /* z past -W3C_MAP_Z */
    EVENT_BAD(w3c_put_u32(body + 16, (uint32_t)W3C_MAP_Z << 16 | 1u << 8)); /* area 0 */
    EVENT_BAD(w3c_put_u32(body + 20, W3C_MAP_MAX + 1));               /* x past W3C_MAP_MAX */
    EVENT_BAD(body[28] = 'x');                                        /* a name */
#undef EVENT_BAD

    /* encode limits */
    p = make(W3C_STATE);
    assert(w3c_encode(&p, buf, W3C_HEADER_SIZE + W3C_STATE_SIZE - 1) == 0);
    p = make(W3C_LOOK);
    assert(w3c_encode(&p, buf, W3C_HEADER_SIZE + W3C_LOOK_SIZE - 1) == 0);
    p = make(W3C_EVENT);
    assert(w3c_encode(&p, buf, W3C_HEADER_SIZE + W3C_EVENT_SIZE - 1) == 0);
    p = make(0);
    assert(w3c_encode(&p, buf, sizeof buf) == 0);

    puts("protocol_test: ok");
    return 0;
}
