/* Session password → session code (docs/protocol-security.md, section 2): Argon2id, 64 MiB, 3 passes, 1 lane, fixed
 * salt; the first 8 bytes of the hash little-endian, 0 becomes 1. Header-only, shared by the launcher and the plugin so
 * both derive the same code. Needs -I third_party/monocypher. */
#ifndef W3C_PASSWORD_H
#define W3C_PASSWORD_H

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "monocypher.h"

#define W3C_PW_MAX_BYTES 128
#define W3C_PW_BLOCKS 65536 /* Argon2id memory: 64 MiB */

enum { W3C_PW_OK, W3C_PW_EMPTY, W3C_PW_LONG, W3C_PW_NOMEM };

static inline int w3c_pw_space(char c)
{
    return c == ' ' || c == '\t' || c == '\r' || c == '\n';
}

/* the first 8 bytes of the hash, little-endian; 0 means no session to the plugin, so it becomes 1 */
static inline uint64_t w3c_code_from_hash(const uint8_t hash[8])
{
    uint64_t c = 0;
    for (int i = 7; i >= 0; i--) {
        c = c << 8 | hash[i];
    }
    return c != 0 ? c : 1;
}

/* password: len bytes (not NUL-terminated); ASCII whitespace at both ends is ignored. ~0.1-0.3 s. */
static inline int w3c_password_code(const char *password, size_t len, uint64_t *code)
{
    static const char salt[] = "witcher3-coop session v1"; /* fixed: every player derives the same code */
    while (len > 0 && w3c_pw_space(*password)) {
        password++;
        len--;
    }
    while (len > 0 && w3c_pw_space(password[len - 1])) {
        len--;
    }
    if (len == 0) { /* the length is the player's choice (owner, 2026-12-19); empty is no password */
        return W3C_PW_EMPTY;
    }
    if (len > W3C_PW_MAX_BYTES) {
        return W3C_PW_LONG;
    }
    uint8_t *work = malloc((size_t)W3C_PW_BLOCKS * 1024);
    if (work == NULL) {
        return W3C_PW_NOMEM;
    }
    uint8_t hash[8];
    crypto_argon2(hash, sizeof hash, work, (crypto_argon2_config){CRYPTO_ARGON2_ID, W3C_PW_BLOCKS, 3, 1},
                  (crypto_argon2_inputs){(const uint8_t *)password, (const uint8_t *)salt, (uint32_t)len,
                                         sizeof salt - 1},
                  crypto_argon2_no_extras);
    *code = w3c_code_from_hash(hash);
    crypto_wipe(work, (size_t)W3C_PW_BLOCKS * 1024);
    crypto_wipe(hash, sizeof hash);
    free(work);
    return W3C_PW_OK;
}

#endif
