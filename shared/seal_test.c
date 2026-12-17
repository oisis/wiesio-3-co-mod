#undef NDEBUG
#include <assert.h>
#include <stdio.h>

#include "seal.h"

static void from_hex(uint8_t *out, const char *hex)
{
    for (size_t i = 0; hex[2 * i]; i++) {
        unsigned v;
        assert(sscanf(hex + 2 * i, "%2x", &v) == 1);
        out[i] = (uint8_t)v;
    }
}

static void assert_key(uint64_t code, const char *key_hex, uint64_t routing)
{
    struct w3c_keys k;
    uint8_t want[W3C_KEY_SIZE];
    from_hex(want, key_hex);
    w3c_derive_keys(&k, code);
    assert(memcmp(k.key, want, sizeof want) == 0 && k.routing == routing);
}

static int fake_calls, fake_fails;

static int fake_random(uint8_t *buf, size_t n)
{
    if (fake_fails)
        return 0;
    memset(buf, ++fake_calls, n);
    return 1;
}

int main(void)
{
    /* Known answers, computed with Python (never with this code):
     *   c8 = code.to_bytes(8, "little")
     *   key = hashlib.blake2b(b"w3c-coop v9 key", key=c8, digest_size=32).digest()
     *   routing = int.from_bytes(hashlib.blake2b(b"w3c-coop v9 routing", key=c8, digest_size=32).digest()[:8], "little") */
    assert_key(0x0123456789ABCDEFull, "74b4882d12bc567d708c608b1639f6d958a1132a894ab55382f5f5a87dbf5ffa", 0x1561f545cd0f961full);
    assert_key(1, "6c24d2089b63c4bf8f248de5ec752ffc6f703461ef6b08607c141fa23b8ca5f5", 0x3f09ab93aedbf771ull);

    /* One sealed STATE: key of the code above, instance 0x10..0x1f, counter 7, player 3, protocol 17. Computed with an
     * independent pure-Python XChaCha20-Poly1305 (RFC draft-irtf-cfrg-xchacha) over
     *   body = struct.pack("<5f4I5I", 1.5, -2.25, 100.0, 90.0, 3.5, 5, 1, 43201, 3,
     *           0, 0x11223344, 0, 0xAABBCCDD, 0)
     *   ad = struct.pack("<HBBQ", 17, 5, 3, routing)
     * and the result is nonce || ciphertext || mac. */
    static const char sealed_hex[] =
        "101112131415161718191a1b1c1d1e1f0700000000000000eb3aef7e883cedb957af3c044dd4a043301909a970cab85871c72d9a48659d897c"
        "14040a10e154af3cc5b7556f0b45447f29ef40ddd1d12d7528f1cb5ce4664ccdc48d1ca9c9b113";
    assert(W3C_PROTOCOL_VERSION == 17);
    struct w3c_keys k, other;
    w3c_derive_keys(&k, 0x0123456789ABCDEFull);
    w3c_derive_keys(&other, 1);
    uint8_t instance[W3C_INSTANCE_SIZE], want[W3C_SEALED_MAX], body[W3C_BODY_MAX];
    for (int i = 0; i < W3C_INSTANCE_SIZE; i++)
        instance[i] = (uint8_t)(0x10 + i);
    from_hex(want, sealed_hex);
    struct w3c_packet p;
    memset(&p, 0, sizeof p);
    p.type = W3C_STATE;
    p.player = 3;
    p.state.x = 1.5f;
    p.state.y = -2.25f;
    p.state.z = 100.0f;
    p.state.yaw = 90.0f;
    p.state.speed = 3.5f;
    p.state.area = 5;
    p.state.flags = 1;
    p.state.time = 43201;
    p.state.weather = 3;
    p.state.echo[1] = 0x11223344u;
    p.state.echo[3] = 0xAABBCCDDu;
    w3c_seal(&p, &k, instance, 7);
    assert(w3c_sealed_size(W3C_STATE) == sizeof sealed_hex / 2 && memcmp(p.sealed, want, w3c_sealed_size(W3C_STATE)) == 0);
    assert(w3c_unseal(&p, &k, body) == 0);
    struct w3c_packet got;
    memset(&got, 0, sizeof got);
    got.type = W3C_STATE;
    assert(w3c_body_get(&got, body) == 0 && got.state.x == 1.5f && got.state.y == -2.25f && got.state.time == 43201);
    assert(got.state.echo[0] == 0 && got.state.echo[1] == 0x11223344u && got.state.echo[3] == 0xAABBCCDDu);

    /* anything changed fails: a bit anywhere in the sealed part, the sender's id, the type's size, the key */
    for (size_t i = 0; i < w3c_sealed_size(W3C_STATE); i++) {
        struct w3c_packet t = p;
        t.sealed[i] ^= 1;
        assert(w3c_unseal(&t, &k, body) != 0);
    }
    struct w3c_packet t = p;
    t.player = 4;
    assert(w3c_unseal(&t, &k, body) != 0);
    t = p;
    t.type = W3C_LOOK; /* another type: another size and another AD */
    assert(w3c_unseal(&t, &k, body) != 0);
    t.type = W3C_PING; /* no sealed part at all */
    assert(w3c_unseal(&t, &k, body) != 0);
    assert(w3c_unseal(&p, &other, body) != 0);
    struct w3c_keys wiped = k, zero;
    memset(&zero, 0, sizeof zero);
    w3c_wipe_keys(&wiped);
    assert(memcmp(&wiped, &zero, sizeof zero) == 0);

    /* a LOOK too, and a counter that needs all 8 bytes */
    memset(&p, 0, sizeof p);
    p.type = W3C_LOOK;
    p.player = 5;
    p.look.slot = W3C_LOOK_STEEL_SWORD;
    strcpy(p.look.name, "Long Steel Sword");
    w3c_seal(&p, &k, instance, 0x0102030405060708ull);
    assert(w3c_get_u64(p.sealed + W3C_INSTANCE_SIZE) == 0x0102030405060708ull);
    assert(w3c_unseal(&p, &k, body) == 0);
    memset(&got, 0, sizeof got);
    got.type = W3C_LOOK;
    assert(w3c_body_get(&got, body) == 0 && got.look.slot == W3C_LOOK_STEEL_SWORD && strcmp(got.look.name, p.look.name) == 0);
    assert(memcmp(p.sealed + W3C_NONCE_SIZE + 1, "Long Steel", 10) != 0); /* the name is not in the clear */

    /* a full MOBS: encode, decode, open, body_get; 304 bytes */
    memset(&p, 0, sizeof p);
    p.type = W3C_MOBS;
    p.player = 2;
    p.mobs.encounter = 0x80000001u;
    p.mobs.slot = 3;
    p.mobs.count = W3C_MOB_MAX;
    for (int i = 0; i < W3C_MOB_MAX; i++) {
        p.mobs.rec[i].id = (uint16_t)(i + 1);
        p.mobs.rec[i].template = 1;
        p.mobs.rec[i].hp = 255;
        p.mobs.rec[i].x = (float)i;
    }
    w3c_seal(&p, &k, instance, 9);
    uint8_t wire[W3C_MAX_PACKET];
    struct w3c_packet dec;
    assert(w3c_encode(&p, wire, sizeof wire) == W3C_MAX_PACKET);
    assert(w3c_decode(wire, W3C_MAX_PACKET, &dec) == 0 && dec.type == W3C_MOBS);
    assert(w3c_unseal(&dec, &k, body) == 0);
    memset(&got, 0, sizeof got);
    got.type = W3C_MOBS;
    assert(w3c_body_get(&got, body) == 0 && got.mobs.encounter == 0x80000001u && got.mobs.rec[7].id == 8 && got.mobs.rec[7].x == 7.0f);
    dec.type = W3C_LOOK; /* the type is in the AD */
    assert(w3c_unseal(&dec, &k, body) != 0);

    /* an EVENT: sealed, sent, opened; a flipped bit anywhere in the sealed part fails */
    memset(&p, 0, sizeof p);
    p.type = W3C_EVENT;
    p.player = 4;
    p.event = (struct w3c_event){.to = 2, .kind = W3C_EVENT_HIT, .echo = 0x01020304u, .seq = 6, .ack = 3, .arg = {12, 34, 56}};
    w3c_seal(&p, &k, instance, 11);
    assert(w3c_encode(&p, wire, sizeof wire) == W3C_HEADER_SIZE + W3C_EVENT_SIZE);
    assert(w3c_decode(wire, W3C_HEADER_SIZE + W3C_EVENT_SIZE, &dec) == 0 && dec.type == W3C_EVENT);
    assert(w3c_unseal(&dec, &k, body) == 0);
    memset(&got, 0, sizeof got);
    got.type = W3C_EVENT;
    assert(w3c_body_get(&got, body) == 0);
    assert(got.event.to == p.event.to && got.event.kind == p.event.kind && got.event.echo == p.event.echo);
    assert(got.event.seq == p.event.seq && got.event.ack == p.event.ack);
    assert(memcmp(got.event.arg, p.event.arg, sizeof got.event.arg) == 0);
    for (size_t i = 0; i < w3c_sealed_size(W3C_EVENT); i++) {
        struct w3c_packet f = dec;
        f.sealed[i] ^= 1;
        assert(w3c_unseal(&f, &k, body) != 0);
    }

    /* sender: a repeated ACK (the same token) keeps the instance and the counter, a new token draws a new instance and
     * starts at 1, no random source means no sender */
    struct w3c_sender tx;
    memset(&tx, 0, sizeof tx);
    memset(&p, 0, sizeof p);
    p.type = W3C_STATE;
    p.player = 3;
    assert(w3c_sender_member(&tx, 0x1111, fake_random) && fake_calls == 1 && tx.instance[0] == 1);
    w3c_seal_next(&p, &k, &tx);
    w3c_seal_next(&p, &k, &tx);
    assert(w3c_get_u64(p.sealed + W3C_INSTANCE_SIZE) == 2 && p.sealed[0] == 1);
    assert(w3c_sender_member(&tx, 0x1111, fake_random) && fake_calls == 1);
    w3c_seal_next(&p, &k, &tx);
    assert(w3c_get_u64(p.sealed + W3C_INSTANCE_SIZE) == 3 && p.sealed[0] == 1);
    assert(w3c_sender_member(&tx, 0x2222, fake_random) && fake_calls == 2);
    w3c_seal_next(&p, &k, &tx);
    assert(w3c_get_u64(p.sealed + W3C_INSTANCE_SIZE) == 1 && p.sealed[0] == 2);
    fake_fails = 1;
    assert(!w3c_sender_member(&tx, 0x3333, fake_random) && tx.token == 0x2222); /* nothing changed */
    memset(&tx, 0, sizeof tx);
    assert(!w3c_sender_member(&tx, 0, fake_random) && !tx.started); /* a first token of 0 is a token too */
    fake_fails = 0;
    fake_calls = 255; /* the next draw is all zeros (a prefix of 0 is "none" in the echo): drawn again */
    assert(w3c_sender_member(&tx, 0x4444, fake_random) && fake_calls == 257 && tx.instance[0] == 1);

    puts("seal_test: ok");
    return 0;
}
