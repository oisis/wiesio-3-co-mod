/* Traffic encryption glue (docs/protocol-security.md): key derivation, sealing and opening of a STATE, LOOK or MOBS body.
 * Header-only; included by the plugin, the fakeclient and the tests, never by the relay (it never decrypts).
 * Needs -I third_party/monocypher. */
#ifndef W3C_SEAL_H
#define W3C_SEAL_H

#include "monocypher.h"
#include "protocol.h"

#define W3C_KEY_SIZE 32
#define W3C_AD_SIZE 12

struct w3c_keys {
    uint8_t key[W3C_KEY_SIZE];
    uint64_t routing; /* header session = its low half, JOIN_COOKIE carries the high half */
};

/* From the session code (docs/protocol-security.md, section 2): BLAKE2b with hash_size 32 and the code as its key. */
static inline void w3c_derive_keys(struct w3c_keys *k, uint64_t code)
{
    uint8_t code8[8], routing[W3C_KEY_SIZE];
    w3c_put_u64(code8, code);
    crypto_blake2b_keyed(k->key, W3C_KEY_SIZE, code8, sizeof code8, (const uint8_t *)"w3c-coop v9 key", 15);
    crypto_blake2b_keyed(routing, W3C_KEY_SIZE, code8, sizeof code8, (const uint8_t *)"w3c-coop v9 routing", 19);
    k->routing = w3c_get_u64(routing);
    crypto_wipe(code8, sizeof code8);
    crypto_wipe(routing, sizeof routing);
}

static inline void w3c_wipe_keys(struct w3c_keys *k)
{
    crypto_wipe(k, sizeof *k);
}

/* Associated data: protocol version, type, the sender's player id (the header's), routing id. */
static inline void w3c_seal_ad(uint8_t ad[W3C_AD_SIZE], const struct w3c_packet *p, const struct w3c_keys *k)
{
    w3c_put_u16(ad, W3C_PROTOCOL_VERSION);
    ad[2] = p->type;
    ad[3] = p->player;
    w3c_put_u64(ad + 4, k->routing);
}

/* The sender side of one member (docs/protocol-security.md, section 4): an instance and a counter per member token. */
struct w3c_sender {
    int started;
    uint64_t token;
    uint64_t counter; /* the last one used: 1, 2, 3, ... never reused for the instance */
    uint8_t instance[W3C_INSTANCE_SIZE];
};

/* Call with the token of the JOIN_ACK. A new token starts a new membership: a fresh instance from random (fills n
 * bytes, returns 0 on failure) and the counter from 1; the same token (a repeated ACK) changes nothing. Returns 0 if
 * the random source failed: the sender is then not usable, and never gets a guessable instance. */
static inline int w3c_sender_member(struct w3c_sender *tx, uint64_t token, int (*random)(uint8_t *buf, size_t n))
{
    if (tx->started && tx->token == token)
        return 1;
    uint8_t instance[W3C_INSTANCE_SIZE];
    do { /* a prefix of 0 means "none" in the echo */
        if (!random(instance, sizeof instance))
            return 0;
    } while (w3c_get_u32(instance) == 0);
    memset(tx, 0, sizeof *tx);
    tx->started = 1;
    tx->token = token;
    memcpy(tx->instance, instance, sizeof instance);
    return 1;
}

/* Seals the body of a STATE, LOOK or MOBS (p->state / p->look / p->mobs, p->player = the sender's id) into p->sealed. The caller never
 * reuses a counter for an instance; w3c_seal_next does that. */
static inline void w3c_seal(struct w3c_packet *p, const struct w3c_keys *k, const uint8_t instance[W3C_INSTANCE_SIZE],
                            uint64_t counter)
{
    if (p->type != W3C_STATE && p->type != W3C_LOOK && p->type != W3C_MOBS)
        return; /* only these three have a sealed part */
    uint8_t body[W3C_BODY_MAX], ad[W3C_AD_SIZE];
    size_t n = w3c_sealed_size(p->type) - W3C_NONCE_SIZE - W3C_MAC_SIZE;
    w3c_body_put(p, body);
    memcpy(p->sealed, instance, W3C_INSTANCE_SIZE);
    w3c_put_u64(p->sealed + W3C_INSTANCE_SIZE, counter);
    w3c_seal_ad(ad, p, k);
    crypto_aead_lock(p->sealed + W3C_NONCE_SIZE, p->sealed + W3C_NONCE_SIZE + n, k->key, p->sealed, ad, sizeof ad, body, n);
    crypto_wipe(body, sizeof body);
}

static inline void w3c_seal_next(struct w3c_packet *p, const struct w3c_keys *k, struct w3c_sender *tx)
{
    w3c_seal(p, k, tx->instance, ++tx->counter);
}

/* Authenticates p->sealed and writes the plaintext body to body (W3C_BODY_MAX bytes). 0, or -1 on a bad MAC: then body
 * holds nothing to use. The body still needs w3c_body_get. */
static inline int w3c_unseal(const struct w3c_packet *p, const struct w3c_keys *k, uint8_t *body)
{
    if (p->type != W3C_STATE && p->type != W3C_LOOK && p->type != W3C_MOBS)
        return -1;
    uint8_t ad[W3C_AD_SIZE];
    size_t n = w3c_sealed_size(p->type) - W3C_NONCE_SIZE - W3C_MAC_SIZE;
    w3c_seal_ad(ad, p, k);
    return crypto_aead_unlock(body, p->sealed + W3C_NONCE_SIZE + n, k->key, p->sealed, ad, sizeof ad,
                              p->sealed + W3C_NONCE_SIZE, n);
}

#endif
