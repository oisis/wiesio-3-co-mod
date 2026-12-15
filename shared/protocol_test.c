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
    if (in.type == W3C_STATE || in.type == W3C_LEAVE || in.type == W3C_LOOK)
        assert(out.gen == in.gen);
    if (in.type == W3C_LOOK)
        assert(out.look.slot == in.look.slot && strcmp(out.look.name, in.look.name) == 0);
    if (in.type == W3C_JOIN_COOKIE)
        assert(out.cookie == in.cookie && out.session_hi == in.session_hi);
    assert(out.token == in.token);
    if (in.type == W3C_STATE) {
        assert(out.state.x == in.state.x && out.state.y == in.state.y);
        assert(out.state.z == in.state.z && out.state.yaw == in.state.yaw);
        assert(out.state.speed == in.state.speed && out.state.area == in.state.area);
        assert(out.state.flags == in.state.flags && out.state.time == in.state.time);
        assert(out.state.weather == in.state.weather);
    }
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
    roundtrip(p, W3C_HEADER_SIZE + W3C_TOKEN_SIZE);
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
    p.state.flags = W3C_STATE_MOUNTED;
    p.state.time = W3C_DAY_SECONDS;
    p.state.weather = 0xA1B2C3D4u;
    p.gen = 0xFEEDF00Du;
    p.token = 0x1122334455667788ull;
    roundtrip(p, W3C_HEADER_SIZE + W3C_STATE_SIZE);
    assert(w3c_encode(&p, buf, sizeof buf) == W3C_HEADER_SIZE + W3C_STATE_SIZE); /* flags, time, weather, generation */
    assert(buf[44] == W3C_STATE_MOUNTED && buf[48] == 0x80 && buf[50] == 0x01 && buf[52] == 0xD4 && buf[55] == 0xA1);
    assert(buf[56] == 0x0D && buf[59] == 0xFE && buf[60] == 0x88 && buf[67] == 0x11);
    p.state.time = 0; /* unknown */
    roundtrip(p, W3C_HEADER_SIZE + W3C_STATE_SIZE);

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
    buf[6] = W3C_LOOK + 1;
    assert(w3c_decode(buf, len, &out) == W3C_ERR_TYPE);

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
    for (int t = W3C_JOIN_ACK; t <= W3C_LOOK; t++) { /* nothing else crosses versions */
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
    for (int t = W3C_JOIN_ACK; t <= W3C_LOOK; t++) {
        if (t != W3C_JOIN_ACK && t != W3C_PING && t != W3C_PONG && t != W3C_LEAVE && t != W3C_LOOK)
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

    /* value rejects */
    const uint32_t bad_floats[] = {0x7FC00000u /* NaN */, 0x7F800000u /* +inf */, 0xFF800000u /* -inf */};
    const size_t float_offsets[] = {20, 24, 28, 32, 36}; /* x, y, z, yaw, speed */
    for (size_t i = 0; i < sizeof bad_floats / sizeof bad_floats[0]; i++) {
        for (size_t o = 0; o < sizeof float_offsets / sizeof float_offsets[0]; o++) {
            len = encode_state(buf);
            w3c_put_u32(buf + float_offsets[o], bad_floats[i]);
            assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
        }
    }
    len = encode_state(buf);
    w3c_put_f32(buf + 36, -0.5f); /* negative speed */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    len = encode_state(buf);
    w3c_put_f32(buf + 36, -0.0f); /* -0 compares equal to 0: allowed */
    assert(w3c_decode(buf, len, &out) == 0);
    len = encode_state(buf);
    w3c_put_u32(buf + 48, W3C_DAY_SECONDS + 1); /* time of day past midnight */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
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
    p.look.name[0] = '\0';
    p.look.slot = W3C_LOOK_SLOTS - 1;
    roundtrip(p, W3C_HEADER_SIZE + W3C_LOOK_SIZE);
    memset(p.look.name, 'x', W3C_LOOK_NAME);
    p.look.name[W3C_LOOK_NAME] = '\0';
    roundtrip(p, W3C_HEADER_SIZE + W3C_LOOK_SIZE);
    assert(W3C_HEADER_SIZE + W3C_LOOK_SIZE == W3C_MAX_PACKET && 21 + W3C_LOOK_NAME + 3 + 4 + W3C_TOKEN_SIZE == W3C_MAX_PACKET);
    strcpy(p.look.name, "Starting Armor");
    len = w3c_encode(&p, buf, sizeof buf);
    buf[20] = W3C_LOOK_SLOTS;
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    buf[20] = 0;
    buf[70] = 1; /* padding */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    buf[70] = 0;
    buf[23] = 0x7f; /* not printable */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    buf[23] = 0xc3; /* not ASCII */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    buf[23] = 'a';
    buf[21 + 20] = 'z'; /* a byte after the end of the name */
    assert(w3c_decode(buf, len, &out) == W3C_ERR_VALUE);
    buf[21 + 20] = 0;
    assert(w3c_decode(buf, len, &out) == 0 && strcmp(out.look.name, "Starting Armor") == 0);

    /* encode limits */
    p = make(W3C_STATE);
    assert(w3c_encode(&p, buf, W3C_HEADER_SIZE + W3C_STATE_SIZE - 1) == 0);
    p = make(W3C_LOOK);
    assert(w3c_encode(&p, buf, W3C_MAX_PACKET - 1) == 0);
    p = make(0);
    assert(w3c_encode(&p, buf, sizeof buf) == 0);

    puts("protocol_test: ok");
    return 0;
}
