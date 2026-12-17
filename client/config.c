#include "config.h"

#include <ctype.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "protocol.h"

#define MAX_FILE 4096
#define MAX_LINE 512 /* room for a 253-char host name */

/* Strict decimal: digits only, no sign, no spaces, at most max. */
static int parse_number(const char *s, uint32_t max, uint32_t *out)
{
    if (!isdigit((unsigned char)*s))
        return 0;
    char *end;
    errno = 0;
    unsigned long long v = strtoull(s, &end, 10);
    if (*end != '\0' || errno != 0 || v > max)
        return 0;
    *out = (uint32_t)v;
    return 1;
}

/* Exactly 16 hex digits, either case, not all 0. */
static int parse_session(const char *s, uint64_t *out)
{
    uint64_t v = 0;
    size_t n = 0;
    for (;; n++) { /* explicit ranges: the CRT's isxdigit follows the locale */
        char c = s[n], l = (char)(c | 0x20);
        if (c >= '0' && c <= '9')
            v = v << 4 | (uint64_t)(c - '0');
        else if (l >= 'a' && l <= 'f')
            v = v << 4 | (uint64_t)(l - 'a' + 10);
        else
            break;
    }
    if (n != 16 || s[n] != '\0' || v == 0) /* 0 means no session in the plugin */
        return 0;
    *out = v;
    return 1;
}

static int parse_ipv4(const char *s, uint8_t out[4])
{
    char buf[16];
    if (strlen(s) >= sizeof buf)
        return 0;
    strcpy(buf, s);
    char *part = buf;
    for (int i = 0; i < 4; i++) {
        char *dot = strchr(part, '.');
        if ((dot == NULL) != (i == 3))
            return 0;
        if (dot != NULL)
            *dot = '\0';
        uint32_t v;
        if ((part[0] == '0' && part[1] != '\0') || !parse_number(part, 255, &v))
            return 0; /* no leading zeros: a resolver reads 010 as octal (8) */
        out[i] = (uint8_t)v;
        if (dot != NULL)
            part = dot + 1;
    }
    return 1;
}

/* An IPv4 literal, or a host name: labels of 1..63 letters, digits and '-', not starting or ending with '-', at
 * most 253 chars, at least one dot and the last label starting with a letter. Digits and dots only must be a valid
 * literal, so a typo is not sent to DNS. A numeric last label would let the resolver parse "0x7f.1" as an address; a
 * name without a dot goes to LLMNR/NetBIOS, which anyone on the LAN can answer (localhost stays local). */
static int valid_relay(const char *s)
{
    size_t n = strlen(s), label = 0;
    if (n == 0 || n >= W3C_RELAY_NAME_SIZE)
        return 0;
    if (strspn(s, "0123456789.") == n) {
        uint8_t ip[4];
        return parse_ipv4(s, ip);
    }
    if (n == 9) { /* "localhost" in any case */
        size_t i = 0;
        while (i < n && (char)(s[i] | 0x20) == "localhost"[i])
            i++;
        if (i == n)
            return 1;
    }
    const char *last = strrchr(s, '.');
    if (last == NULL || !(((last[1] | 0x20) >= 'a') && ((last[1] | 0x20) <= 'z')))
        return 0;
    for (const char *p = s;; p++) {
        char c = *p, l = (char)(c | 0x20);
        if (c == '.' || c == '\0') {
            if (label == 0 || label > 63 || p[-1] == '-')
                return 0;
            if (c == '\0')
                return 1;
            label = 0;
        } else if ((l >= 'a' && l <= 'z') || (c >= '0' && c <= '9') || (c == '-' && label > 0)) {
            label++;
        } else {
            return 0;
        }
    }
}

static int valid_scenario(const char *s)
{
    size_t n = strlen(s);
    if (n < 1 || n >= W3C_TEST_NAME_SIZE)
        return 0;
    for (; *s != '\0'; s++) {
        if (!(*s >= 'a' && *s <= 'z') && !(*s >= '0' && *s <= '9') && *s != '_' && *s != '-')
            return 0;
    }
    return 1;
}

static void set_key(struct w3c_config *c, const char *key, const char *val)
{
    uint32_t v;
    if (strcmp(key, "relay") == 0) {
        if (valid_relay(val)) {
            strcpy(c->relay, val);
            c->relay_state = W3C_CFG_OK;
        } else {
            c->relay_state = W3C_CFG_INVALID;
        }
    } else if (strcmp(key, "port") == 0) {
        if (parse_number(val, 65535, &v) && v >= 1) {
            c->port = (uint16_t)v;
            c->port_state = W3C_CFG_OK;
        } else {
            c->port_state = W3C_CFG_INVALID;
        }
    } else if (strcmp(key, "session") == 0) {
        uint64_t code;
        if (parse_session(val, &code)) {
            c->session = code;
            c->session_state = W3C_CFG_OK;
        } else {
            c->session_state = W3C_CFG_INVALID;
        }
    } else if (strcmp(key, "test") == 0) {
        if (valid_scenario(val)) {
            strcpy(c->test, val);
            c->test_state = W3C_CFG_OK;
        } else {
            c->test_state = W3C_CFG_INVALID;
        }
    }
}

static char *trim(char *s)
{
    while (isspace((unsigned char)*s))
        s++;
    char *end = s + strlen(s);
    while (end > s && isspace((unsigned char)end[-1]))
        *--end = '\0';
    return s;
}

static void parse_line(struct w3c_config *c, char *line)
{
    line = trim(line);
    char *eq = strchr(line, '=');
    if (line[0] == '#' || eq == NULL)
        return;
    *eq = '\0';
    set_key(c, trim(line), trim(eq + 1));
}

void config_init(struct w3c_config *c)
{
    memset(c, 0, sizeof *c);
    strcpy(c->relay, W3C_DEFAULT_RELAY);
    c->relay_state = W3C_CFG_OK;
    c->port = W3C_DEFAULT_PORT;
}

void config_parse(struct w3c_config *c, const char *text)
{
    if (strncmp(text, "\xEF\xBB\xBF", 3) == 0) /* UTF-8 BOM from Windows editors */
        text += 3;
    while (*text != '\0') {
        size_t len = strcspn(text, "\n");
        if (len < MAX_LINE) { /* ponytail: over-long lines are skipped whole */
            char line[MAX_LINE];
            memcpy(line, text, len);
            line[len] = '\0';
            parse_line(c, line);
        }
        text += len;
        if (*text == '\n')
            text++;
    }
}

void config_load(struct w3c_config *c, FILE *f)
{
    char buf[MAX_FILE];
    size_t n = fread(buf, 1, sizeof buf - 1, f);
    fclose(f);
    buf[n] = '\0';
    config_parse(c, buf);
}
