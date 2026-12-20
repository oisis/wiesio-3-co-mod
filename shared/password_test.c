#undef NDEBUG
#include <assert.h>
#include <stdio.h>

#include "password.h"

static uint64_t code_of(const char *pw)
{
    uint64_t c = 0;
    assert(w3c_password_code(pw, strlen(pw), &c) == W3C_PW_OK);
    return c;
}

int main(void)
{
    /* M14's vector (confirmed with OpenSSL): the launcher and the plugin must derive exactly this */
    assert(code_of("correct-horse-battery-staple-x") == 0x90332a94e2ce2696ULL);
    assert(w3c_code_from_hash((const uint8_t[8]){0}) == 1); /* 0 is no session to the plugin */
    assert(w3c_code_from_hash((const uint8_t[8]){0x96, 0x26, 0xce, 0xe2, 0x94, 0x2a, 0x33, 0x90}) == 0x90332a94e2ce2696ULL);
    /* UTF-8 as the plugin builds it from WM_CHAR: Polish letters are bytes like any other */
    assert(code_of("Zażółć gęślą jaźń 42") == 0x64bc4af6fb327702ULL);
    assert(code_of(" \tcorrect-horse-battery-staple-x\r\n") == 0x90332a94e2ce2696ULL);
    /* the length counts, not a NUL: the plugin's buffer is not terminated */
    uint64_t c = 0;
    assert(w3c_password_code("correct-horse-battery-staple-xyz", 30, &c) == W3C_PW_OK && c == 0x90332a94e2ce2696ULL);
    assert(w3c_password_code("abc", 0, &c) == W3C_PW_EMPTY);
    assert(w3c_password_code(" \t\r\n", 4, &c) == W3C_PW_EMPTY);
    char pw[W3C_PW_MAX_BYTES + 2];
    memset(pw, 'a', sizeof pw);
    assert(w3c_password_code(pw, W3C_PW_MAX_BYTES, &c) == W3C_PW_OK);
    assert(w3c_password_code(pw, W3C_PW_MAX_BYTES + 1, &c) == W3C_PW_LONG);
    /* a hash of 0 would be "no session" to the plugin */
    assert(w3c_code_from_hash((const uint8_t[8]){0}) == 1);
    assert(w3c_code_from_hash((const uint8_t[8]){0x96, 0x26, 0xce, 0xe2, 0x94, 0x2a, 0x33, 0x90}) == 0x90332a94e2ce2696ULL);
    puts("password_test: ok");
    return 0;
}
