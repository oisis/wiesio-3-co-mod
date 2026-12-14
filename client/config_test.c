#undef NDEBUG
#include <assert.h>
#include <stdio.h>

#include "config.c"

int main(void)
{
    struct w3c_config c;
    config_init(&c);
    assert(c.port == W3C_DEFAULT_PORT && c.relay_state == W3C_CFG_UNSET);

    config_parse(&c, "# comment\n\n  relay = 10.1.2.3  \nport=4000\nsession=00000000EE6B2800\nunknown=1\nno equals sign\n");
    assert(c.relay_state == W3C_CFG_OK && c.relay[0] == 10 && c.relay[1] == 1 && c.relay[2] == 2 && c.relay[3] == 3);
    assert(c.port_state == W3C_CFG_OK && c.port == 4000);
    assert(c.session_state == W3C_CFG_OK && c.session == 4000000000u);

    /* the second load (.test over .ini) overrides only the keys it sets */
    config_parse(&c, "port=5000\r\nrelay=127.0.0.1");
    config_parse(&c, "\xEF\xBB\xBFport=5001\n");
    assert(c.port_state == W3C_CFG_OK && c.port == 5001);
    config_parse(&c, "port=5000\n");
    assert(c.port == 5000 && c.relay[0] == 127 && c.relay[3] == 1 && c.session == 4000000000u);

    /* invalid values */
    const char *bad_relay[] = {"relay=1.2.3", "relay=1.2.3.4.5", "relay=1.2.3.256", "relay=a.b.c.d", "relay=1..2.3",
                               "relay=example.com", "relay=", "relay=1.2.3.4."};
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
                                 "session=0123456789abcde f"};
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
