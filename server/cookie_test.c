#undef NDEBUG
#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "cookie.h"

/* SipHash-2-4 reference vectors (github.com/veorq/SipHash vectors.h, vectors_sip64): key 00..0f, message 00..n-1,
 * output bytes little-endian. */
static const struct {
    size_t len;
    uint8_t out[8];
} vectors[] = {
    {0, {0x31, 0x0e, 0x0e, 0xdd, 0x47, 0xdb, 0x6f, 0x72}},
    {1, {0xfd, 0x67, 0xdc, 0x93, 0xc5, 0x39, 0xf8, 0x74}},
    {7, {0x37, 0xd1, 0x01, 0x8b, 0xf5, 0x00, 0x02, 0xab}},
    {8, {0x62, 0x24, 0x93, 0x9a, 0x79, 0xf5, 0xf5, 0x93}},
    {15, {0xe5, 0x45, 0xbe, 0x49, 0x61, 0xca, 0x29, 0xa1}},
};

int main(void)
{
    uint8_t key[16], msg[16];
    for (int i = 0; i < 16; i++)
        key[i] = msg[i] = (uint8_t)i;
    for (size_t v = 0; v < sizeof vectors / sizeof vectors[0]; v++) {
        uint64_t h = siphash24(key, msg, vectors[v].len);
        for (int i = 0; i < 8; i++)
            assert((uint8_t)(h >> (8 * i)) == vectors[v].out[i]);
    }

    uint8_t secret[16] = {9, 8, 7, 6, 5, 4, 3, 2, 1, 0, 1, 2, 3, 4, 5, 6};
    uint32_t c = cookie_of(secret, 0x0100007f, 40100, 1000);
    assert(c != cookie_of(secret, 0x0200007f, 40100, 1000)); /* per ip */
    assert(c != cookie_of(secret, 0x0100007f, 40101, 1000)); /* per port */
    assert(c != cookie_of(secret, 0x0100007f, 40100, 1001)); /* per epoch */
    secret[0] ^= 1;
    assert(c != cookie_of(secret, 0x0100007f, 40100, 1000)); /* per secret */
    secret[0] ^= 1;
    assert(cookie_ok(secret, 0x0100007f, 40100, c, 1000));
    assert(cookie_ok(secret, 0x0100007f, 40100, c, 1001));  /* the previous epoch */
    assert(!cookie_ok(secret, 0x0100007f, 40100, c, 1002)); /* two epochs on */
    assert(!cookie_ok(secret, 0x0100007f, 40100, c, 999));  /* a future epoch */
    assert(!cookie_ok(secret, 0x0100007f, 40101, c, 1000));
    puts("cookie_test ok");
    return 0;
}
