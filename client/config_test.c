#undef NDEBUG
#include <assert.h>
#include <stdio.h>

#include "config.c"

int main(void)
{
    struct w3c_config c;
    config_init(&c);
    assert(c.port == W3C_DEFAULT_PORT && c.relay_state == W3C_CFG_OK && strcmp(c.relay, W3C_DEFAULT_RELAY) == 0);
    config_parse(&c, "port=5000\n");
    assert(c.relay_state == W3C_CFG_OK && strcmp(c.relay, W3C_DEFAULT_RELAY) == 0);
    config_parse(&c, "relay=1.2.3.4\n");
    assert(c.relay_state == W3C_CFG_OK && strcmp(c.relay, "1.2.3.4") == 0);
    config_init(&c);
    config_parse(&c, "relay=1.2.3\n");
    assert(c.relay_state == W3C_CFG_INVALID);
    config_init(&c);

    config_parse(&c, "# comment\n\n  relay = 10.1.2.3  \nport=4000\nsession=00000000EE6B2800\nunknown=1\nno equals sign\n");
    assert(c.relay_state == W3C_CFG_OK && strcmp(c.relay, "10.1.2.3") == 0);
    assert(c.port_state == W3C_CFG_OK && c.port == 4000);
    assert(c.session_state == W3C_CFG_OK && c.session == 4000000000u);

    /* the second load (.test over .ini) overrides only the keys it sets */
    config_parse(&c, "port=5000\r\nrelay=127.0.0.1");
    config_parse(&c, "\xEF\xBB\xBFport=5001\n");
    assert(c.port_state == W3C_CFG_OK && c.port == 5001);
    config_parse(&c, "port=5000\n");
    assert(c.port == 5000 && strcmp(c.relay, "127.0.0.1") == 0 && c.session == 4000000000u);

    /* host names */
    char line[300], name[300];
    const char *good_relay[] = {"localhost", "LocalHost", "0.0.0.0", "10.0.0.1", "relay.example.org", "Relay-1.Example.ORG", "a.b", "1a.b2", "xn--bcher-kva.de"};
    for (size_t i = 0; i < sizeof good_relay / sizeof *good_relay; i++) {
        config_init(&c);
        snprintf(line, sizeof line, "relay=%s\n", good_relay[i]);
        config_parse(&c, line);
        assert(c.relay_state == W3C_CFG_OK && strcmp(c.relay, good_relay[i]) == 0);
    }
    memset(name, 'a', 253); /* 63 + 1 + 63 + 1 + 63 + 1 + 61 */
    name[63] = name[127] = name[191] = '.';
    name[253] = '\0';
    snprintf(line, sizeof line, "relay=%s", name);
    config_init(&c);
    config_parse(&c, line);
    assert(c.relay_state == W3C_CFG_OK && strlen(c.relay) == 253);
    strcat(line, "a"); /* 254 chars */
    config_parse(&c, line);
    assert(c.relay_state == W3C_CFG_INVALID && strlen(c.relay) == 253);
    memset(name, 'a', 64); /* one 64-char label */
    strcpy(name + 64, ".org");
    snprintf(line, sizeof line, "relay=%s", name);
    config_init(&c);
    config_parse(&c, line);
    assert(c.relay_state == W3C_CFG_INVALID);

    /* invalid values */
    const char *bad_relay[] = {"relay=1.2.3", "relay=1.2.3.4.5", "relay=1.2.3.256", "relay=1..2.3",
                               "relay=", "relay=1.2.3.4.", "relay=-a.org", "relay=a-.org", "relay=a..org",
                               "relay=.a.org", "relay=a.org.", "relay=a b.org", "relay=http://x", "relay=a_b.org",
                               "relay=1.2.3.4:40100", "relay=::1", "relay=\xC4\x85.pl", "relay=myrelay",
                               "relay=localhosts", "relay=010.1.2.3", "relay=08.0.0.1", "relay=1.2.3.00", "relay=0x7f.1", "relay=0x7f000001", "relay=1.0x1", "relay=a.2b", "relay=a.-b"};
    for (size_t i = 0; i < sizeof bad_relay / sizeof *bad_relay; i++) {
        config_init(&c);
        config_parse(&c, bad_relay[i]);
        assert(c.relay_state == W3C_CFG_INVALID);
    }
    const char *bad_port[] = {"port=0", "port=65536", "port=-1", "port=abc", "port=", "port=99999999999999999999"};
    for (size_t i = 0; i < sizeof bad_port / sizeof *bad_port; i++) {
        config_init(&c);
        config_parse(&c, bad_port[i]);
        assert(c.port_state == W3C_CFG_INVALID && c.port == W3C_DEFAULT_PORT);
    }
    config_init(&c);
    const char *bad_session[] = {"session=123", "session=0123456789abcde", "session=0123456789abcdef0",
                                 "session=0123456789abcdeg", "session=0x23456789abcdef", "session=", "session=-123456789abcdef",
                                 "session=0123456789abcde f", "session=0000000000000000"};
    for (size_t i = 0; i < sizeof bad_session / sizeof *bad_session; i++) {
        config_init(&c);
        config_parse(&c, bad_session[i]);
        assert(c.session_state == W3C_CFG_INVALID && c.session == 0);
    }
    config_parse(&c, "session=0123456789abcdef\n");
    assert(c.session_state == W3C_CFG_OK && c.session == 0x0123456789ABCDEFull);
    config_parse(&c, "session=FEDCBA9876543210\n");
    assert(c.session_state == W3C_CFG_OK && c.session == 0xFEDCBA9876543210ull);

    /* test scenario name */
    config_init(&c);
    assert(c.test_state == W3C_CFG_UNSET && c.test[0] == '\0');
    config_parse(&c, "test=smoke\n");
    assert(c.test_state == W3C_CFG_OK && strcmp(c.test, "smoke") == 0);
    config_parse(&c, "test=Bad Name\n");
    assert(c.test_state == W3C_CFG_INVALID && strcmp(c.test, "smoke") == 0);
    config_parse(&c, "test=0123456789012345678901234567890\n");  /* 31 chars */
    assert(c.test_state == W3C_CFG_OK && strlen(c.test) == 31);
    config_parse(&c, "test=01234567890123456789012345678901\n");  /* 32 chars */
    assert(c.test_state == W3C_CFG_INVALID && strlen(c.test) == 31);
    config_parse(&c, "test=a_b-1\n");
    assert(c.test_state == W3C_CFG_OK && strcmp(c.test, "a_b-1") == 0);
    config_parse(&c, "test=\n");
    assert(c.test_state == W3C_CFG_INVALID && strcmp(c.test, "a_b-1") == 0);

    FILE *f = tmpfile();
    assert(f != NULL);
    fputs("port=6000\n", f);
    rewind(f);
    config_load(&c, f);
    assert(c.port == 6000);
    puts("config_test ok");
    return 0;
}
