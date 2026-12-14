/* JOIN cookie: SipHash-2-4 (Aumasson, Bernstein; reference github.com/veorq/SipHash) of the sender's address and a
 * 30 s epoch under a random relay secret, truncated to 32 bits. Stateless: the relay keeps nothing for a JOIN, and only
 * the owner of the address learns the cookie that lets it join. */
#ifndef W3C_COOKIE_H
#define W3C_COOKIE_H

#include <stddef.h>
#include <stdint.h>

#define W3C_COOKIE_EPOCH_MS 30000 /* a cookie is valid in its epoch and the next: 30-60 s */

static inline uint64_t sip_rotl(uint64_t x, int b)
{
    return (x << b) | (x >> (64 - b));
}

static inline uint64_t sip_u64le(const uint8_t *p)
{
    uint64_t v = 0;
    for (int i = 7; i >= 0; i--)
        v = v << 8 | p[i];
    return v;
}

#define SIP_ROUND(v0, v1, v2, v3)                                                                                    \
    do {                                                                                                             \
        v0 += v1; v1 = sip_rotl(v1, 13); v1 ^= v0; v0 = sip_rotl(v0, 32);                                            \
        v2 += v3; v3 = sip_rotl(v3, 16); v3 ^= v2;                                                                   \
        v0 += v3; v3 = sip_rotl(v3, 21); v3 ^= v0;                                                                   \
        v2 += v1; v1 = sip_rotl(v1, 17); v1 ^= v2; v2 = sip_rotl(v2, 32);                                            \
    } while (0)

static inline uint64_t siphash24(const uint8_t key[16], const uint8_t *msg, size_t len)
{
    uint64_t k0 = sip_u64le(key), k1 = sip_u64le(key + 8);
    uint64_t v0 = 0x736f6d6570736575ull ^ k0, v1 = 0x646f72616e646f6dull ^ k1;
    uint64_t v2 = 0x6c7967656e657261ull ^ k0, v3 = 0x7465646279746573ull ^ k1;
    size_t full = len - len % 8;
    for (size_t i = 0; i < full; i += 8) {
        uint64_t m = sip_u64le(msg + i);
        v3 ^= m;
        SIP_ROUND(v0, v1, v2, v3);
        SIP_ROUND(v0, v1, v2, v3);
        v0 ^= m;
    }
    uint64_t b = (uint64_t)len << 56;
    for (size_t i = 0; i < len % 8; i++)
        b |= (uint64_t)msg[full + i] << (8 * i);
    v3 ^= b;
    SIP_ROUND(v0, v1, v2, v3);
    SIP_ROUND(v0, v1, v2, v3);
    v0 ^= b;
    v2 ^= 0xff;
    for (int i = 0; i < 4; i++)
        SIP_ROUND(v0, v1, v2, v3);
    return v0 ^ v1 ^ v2 ^ v3;
}

/* ip and port as stored in sockaddr_in (encoded little-endian; the relay both issues and checks, so host order does not
 * matter), epoch = (uint32_t)(monotonic ms / W3C_COOKIE_EPOCH_MS). */
static inline uint32_t cookie_of(const uint8_t secret[16], uint32_t ip, uint16_t port, uint32_t epoch)
{
    uint8_t msg[10];
    for (int i = 0; i < 4; i++) {
        msg[i] = (uint8_t)(ip >> (8 * i));
        msg[6 + i] = (uint8_t)(epoch >> (8 * i));
    }
    msg[4] = (uint8_t)port;
    msg[5] = (uint8_t)(port >> 8);
    return (uint32_t)siphash24(secret, msg, sizeof msg);
}

/* Valid in the current epoch and the one before. */
static inline int cookie_ok(const uint8_t secret[16], uint32_t ip, uint16_t port, uint32_t cookie, uint32_t epoch_now)
{
    return cookie == cookie_of(secret, ip, port, epoch_now) || cookie == cookie_of(secret, ip, port, epoch_now - 1);
}

#endif
