#undef NDEBUG
#include <assert.h>
#include <stdio.h>

#include "pwtext.h"

static void keys(struct pw_text *t, const uint16_t *units, size_t n)
{
    for (size_t i = 0; i < n; i++) {
        assert(pw_text_key(t, units[i]) == PW_KEY_TEXT);
    }
}

int main(void)
{
    struct pw_text t = {0};
    /* "Zażółć" as WM_CHAR sends it: UTF-16 units; the hash gets UTF-8, the screen the code points */
    static const uint16_t zazolc[] = {'Z', 'a', 0x17C, 0xF3, 0x142, 0x107};
    keys(&t, zazolc, 6);
    assert(t.chars == 6 && t.len == 10 && memcmp(t.bytes, "Za\xc5\xbc\xc3\xb3\xc5\x82\xc4\x87", 10) == 0);
    assert(t.cps[2] == 0x17C && t.cps[5] == 0x107);
    /* Backspace removes a whole character, its every byte */
    assert(pw_text_key(&t, '\b') == PW_KEY_TEXT && t.chars == 5 && t.len == 8);
    /* a surrogate pair is one character of 4 bytes; an unpaired half is dropped */
    keys(&t, (const uint16_t[]){0xD83D, 0xDE00}, 2);
    assert(t.chars == 6 && t.len == 12 && t.cps[5] == 0x1F600 && memcmp(t.bytes + 8, "\xf0\x9f\x98\x80", 4) == 0);
    keys(&t, (const uint16_t[]){0xDE00, 0xD83D, 'x'}, 3);
    assert(t.chars == 7 && t.len == 13 && t.cps[6] == 'x');
    assert(pw_text_key(&t, '\b') == PW_KEY_TEXT && pw_text_key(&t, '\b') == PW_KEY_TEXT && t.chars == 5 && t.len == 8);
    /* control characters and DEL are not text; Backspace on nothing does nothing */
    keys(&t, (const uint16_t[]){'\t', 0x7F, 0x01}, 3);
    assert(t.chars == 5 && t.len == 8);
    struct pw_text e = {0};
    assert(pw_text_key(&e, '\b') == PW_KEY_TEXT && e.chars == 0 && e.len == 0);
    /* Enter and Esc end the typing */
    assert(pw_text_key(&t, '\r') == PW_KEY_ENTER && pw_text_key(&t, 0x1B) == PW_KEY_ESC);
    /* full: a character that does not fit whole is dropped */
    struct pw_text f = {0};
    for (int i = 0; i < PW_TEXT_CAP - 1; i++) {
        pw_text_key(&f, 'a');
    }
    assert(pw_text_key(&f, 0x17C) == PW_KEY_TEXT && f.len == PW_TEXT_CAP - 1 && f.chars == PW_TEXT_CAP - 1);
    assert(f.overflow == 1); /* pwinput.c refuses it at Enter */
    assert(pw_text_key(&f, 'b') == PW_KEY_TEXT && f.len == PW_TEXT_CAP && f.bytes[PW_TEXT_CAP - 1] == 'b');
    while (f.chars > 0) {
        pw_text_key(&f, '\b');
    }
    assert(f.len == 0 && f.overflow == 0); /* deleted to empty: typing starts over */
    struct pw_text g = {0};
    pw_text_key(&g, 'a');
    assert(g.overflow == 0);
    /* the typed text hashes like the launcher's: the same code for the same password */
    uint64_t a = 0, b = 0;
    struct pw_text p = {0};
    static const uint16_t pw[] = {'Z', 'a', 0x17C, 0xF3, 0x142, 0x107, ' ', 'g', 0x119, 0x15B, 'l', 0x105, ' ',
                                  'j', 'a', 0x17A, 0x144, ' ', '4', '2'};
    keys(&p, pw, sizeof pw / sizeof *pw);
    assert(w3c_password_code(p.bytes, p.len, &a) == W3C_PW_OK && a == 0x64bc4af6fb327702ULL);
    static const char utf8[] = "Za\xc5\xbc\xc3\xb3\xc5\x82\xc4\x87 g\xc4\x99\xc5\x9bl\xc4\x85 ja\xc5\xba\xc5\x84 42";
    assert(p.len == sizeof utf8 - 1 && memcmp(p.bytes, utf8, p.len) == 0);
    assert(w3c_password_code(utf8, sizeof utf8 - 1, &b) == W3C_PW_OK && a == b);
    puts("pwtext_test: ok");
    return 0;
}
