#ifndef W3C_CONFIG_H
#define W3C_CONFIG_H

#include <stdint.h>
#include <stdio.h>

#define W3C_TEST_NAME_SIZE 32
#define W3C_RELAY_NAME_SIZE 254 /* a host name has at most 253 chars */

/* State of one key: never seen, seen with a valid value, or seen with a bad value. relay starts OK with
 * W3C_DEFAULT_RELAY. */
enum w3c_cfg_state { W3C_CFG_UNSET, W3C_CFG_OK, W3C_CFG_INVALID };

/* A later parse/load overrides keys of an earlier one. A bad value marks the key INVALID and keeps the
 * previous value; a later good value fixes it. Unknown keys are ignored. */
struct w3c_config {
    char relay[W3C_RELAY_NAME_SIZE]; /* IPv4 literal or host name, default W3C_DEFAULT_RELAY; net.c resolves it (IPv4 only) */
    uint16_t port;    /* 1..65535, default W3C_DEFAULT_PORT */
    uint64_t session; /* exactly 16 hex digits: a random code, guessing it is how strangers would join */
    char test[W3C_TEST_NAME_SIZE]; /* in-game test scenario: 1..31 chars of [a-z0-9_-] */
    enum w3c_cfg_state relay_state, port_state, session_state, test_state;
};

void config_init(struct w3c_config *c);

/* Parses NUL-terminated "key=value" lines; '#' starts a comment line; whitespace is trimmed. */
void config_parse(struct w3c_config *c, const char *text);

/* Reads an open file (at most 4095 bytes), parses it and closes it. */
void config_load(struct w3c_config *c, FILE *f);

#endif
