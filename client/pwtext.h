/* The session password as it is typed (client/pwinput.c): UTF-16 units from WM_CHAR in, UTF-8 bytes for the hash and
 * code points for the screen out. No Windows here, so client/pwtext_test.c covers it. */
#ifndef W3C_PWTEXT_H
#define W3C_PWTEXT_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "password.h"

#define PW_TEXT_CAP (W3C_PW_MAX_BYTES + 8) /* whitespace at the ends is trimmed by the hash; typing stops when full */

struct pw_text {
    char bytes[PW_TEXT_CAP];   /* UTF-8, not terminated */
    size_t len;                /* bytes */
    unsigned cps[PW_TEXT_CAP]; /* the same text as code points, for the screen */
    int chars;                 /* code points */
    uint16_t high;             /* a UTF-16 high surrogate waiting for its pair */
    int overflow;              /* a character was dropped: the text is not what was typed */
};

enum { PW_KEY_TEXT, PW_KEY_ENTER, PW_KEY_ESC };

/* A character that does not fit is dropped whole, and the text is marked as overflowed. */
static inline void pw_text_append(struct pw_text *t, unsigned cp)
{
    char u[4];
    size_t n;
    if (cp < 0x80) {
        u[0] = (char)cp;
        n = 1;
    } else if (cp < 0x800) {
        u[0] = (char)(0xC0 | cp >> 6);
        u[1] = (char)(0x80 | (cp & 0x3F));
        n = 2;
    } else if (cp < 0x10000) {
        u[0] = (char)(0xE0 | cp >> 12);
        u[1] = (char)(0x80 | (cp >> 6 & 0x3F));
        u[2] = (char)(0x80 | (cp & 0x3F));
        n = 3;
    } else {
        u[0] = (char)(0xF0 | cp >> 18);
        u[1] = (char)(0x80 | (cp >> 12 & 0x3F));
        u[2] = (char)(0x80 | (cp >> 6 & 0x3F));
        u[3] = (char)(0x80 | (cp & 0x3F));
        n = 4;
    }
    if (t->len + n <= sizeof t->bytes) {
        memcpy(t->bytes + t->len, u, n);
        t->len += n;
        t->cps[t->chars++] = cp;
    } else {
        t->overflow = 1;
    }
}

/* One WM_CHAR unit: Enter and Esc end the typing (PW_KEY_ENTER / PW_KEY_ESC), Backspace removes a whole character,
 * other control characters and an unpaired surrogate are dropped. */
static inline int pw_text_key(struct pw_text *t, uint16_t c)
{
    if (c >= 0xD800 && c < 0xDC00) {
        t->high = c;
        return PW_KEY_TEXT;
    }
    if (c >= 0xDC00 && c < 0xE000) {
        if (t->high != 0) {
            pw_text_append(t, 0x10000 + ((unsigned)(t->high - 0xD800) << 10) + (unsigned)(c - 0xDC00));
        }
        t->high = 0;
        return PW_KEY_TEXT;
    }
    t->high = 0;
    if (c == '\r') {
        return PW_KEY_ENTER;
    }
    if (c == 0x1B) {
        return PW_KEY_ESC;
    }
    if (c == '\b') {
        if (t->chars > 0) {
            while (((unsigned char)t->bytes[t->len - 1] & 0xC0) == 0x80) {
                t->len--;
            }
            t->len--;
            t->cps[--t->chars] = 0;
        }
        if (t->chars == 0) { /* all deleted: what is typed next is the whole text again */
            t->overflow = 0;
        }
        return PW_KEY_TEXT;
    }
    if (c >= 0x20 && c != 0x7F) {
        pw_text_append(t, c);
    }
    return PW_KEY_TEXT;
}

#endif
