/* Level 1: the launcher core's parsers against files made here: Steam's library list and Epic's manifests (a library
 * on a drive that is gone, a broken manifest), the exe's PE timestamp, a DLL's file version, the built-in pins, the
 * window's texts. */
#undef NDEBUG
#define _DEFAULT_SOURCE
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "core.c"
#include "sys_posix.c"
#include "ui.h"

static char g_tmp[256];

static void put_file(const char *rel, const void *data, size_t n)
{
    char p[SYS_PATH], dir[SYS_PATH];
    join(p, g_tmp, rel);
    snprintf(dir, sizeof dir, "%s", p);
    for (char *s = dir + strlen(g_tmp) + 1; (s = strchr(s, '/')) != NULL; s++) { /* parents */
        *s = '\0';
        sys_mkdir(dir);
        *s = '/';
    }
    assert(write_file(p, data, n));
}

static void put_text(const char *rel, const char *text) { put_file(rel, text, strlen(text)); }

static void test_steam(void)
{
    char out[SYS_PATH], vdf[2048];
    /* the first library is on a drive that is gone, the second has the manifest but no game, the third has it */
    snprintf(vdf, sizeof vdf,
             "\"libraryfolders\"\n{\n\t\"0\"\n\t{\n\t\t\"path\"\t\t\"Q:\\\\SteamLibrary\"\n\t}\n"
             "\t\"1\"\n\t{\n\t\t\"path\"\t\t\"%s/half\"\n\t}\n\t\"2\"\n\t{\n\t\t\"path\"\t\t\"%s/lib\"\n\t}\n}\n",
             g_tmp, g_tmp);
    put_text("steam/steamapps/libraryfolders.vdf", vdf);
    put_text("half/steamapps/appmanifest_292030.acf", "");
    char root[SYS_PATH];
    join(root, g_tmp, "steam");
    assert(!core_steam_game(root, out, sizeof out));
    put_text("lib/steamapps/appmanifest_292030.acf", "");
    put_text("lib/steamapps/common/The Witcher 3/bin/x64_dx12/witcher3.exe", "exe");
    assert(core_steam_game(root, out, sizeof out));
    char want[SYS_PATH];
    snprintf(want, sizeof want, "%s/lib/steamapps/common/The Witcher 3", g_tmp);
    assert(strcmp(out, want) == 0);
    assert(!core_steam_game("/nonexistent", out, sizeof out));
}

static void test_epic(void)
{
    char out[SYS_PATH], json[1024], dir[SYS_PATH];
    join(dir, g_tmp, "epic");
    put_text("epic/a.item", "{ not json");
    put_text("epic/b.item", "{\"InstallLocation\": \"Q:\\\\Games\\\\The Witcher 3\"}");
    put_text("epic/c.txt", "{\"InstallLocation\": \"/x\"}");
    assert(!core_epic_game(dir, out, sizeof out));
    char v[64]; /* broken \u escapes: never read past the text */
    assert(!json_string("{\"k\": \"a\\u1\"}", "k", v, sizeof v) && !json_string("{\"k\": \"\\u 123\"}", "k", v, sizeof v));
    assert(!json_string("{\"k\": \"\\u12", "k", v, sizeof v));
    assert(json_string("{\"k\": \"\\ud83d\\ude00\"}", "k", v, sizeof v) && strcmp(v, "\xf0\x9f\x98\x80") == 0);
    put_text("ep\xc3\xad" "c game/bin/x64_dx12/witcher3.exe", "exe");
    snprintf(json, sizeof json, "{\n\t\"DisplayName\": \"The Witcher 3\",\n\t\"InstallLocation\" : \"%s\\/ep\\u00edc game\"\n}",
             g_tmp);
    put_text("epic/d.item", json);
    assert(core_epic_game(dir, out, sizeof out));
    char want[SYS_PATH];
    snprintf(want, sizeof want, "%s/ep\xc3\xad" "c game", g_tmp);
    assert(strcmp(out, want) == 0);
}

static void test_versions(void)
{
    unsigned char pe[256] = {'M', 'Z'}, dll[64] = {0};
    pe[0x3C] = 0x80;
    memcpy(pe + 0x80, "PE\0\0\x64\x86\x07\x00\x71\x06\x07\x6b", 12);
    put_file("witcher3.exe", pe, sizeof pe);
    char p[SYS_PATH];
    unsigned stamp = 0;
    assert(core_exe_stamp(join(p, g_tmp, "witcher3.exe"), &stamp) && stamp == W3C_EXE_TIMESTAMP);
    pe[0x80] = 'X';
    put_file("bad.exe", pe, sizeof pe);
    assert(!core_exe_stamp(join(p, g_tmp, "bad.exe"), &stamp));
    assert(!core_exe_stamp(join(p, g_tmp, "missing.exe"), &stamp));

    memcpy(dll + 16, "\xbd\x04\xef\xfe\x00\x00\x01\x00\x2a\x00\x0e\x00", 12); /* 14.42 */
    put_file("msvcp140.dll", dll, sizeof dll);
    int major = 0, minor = 0;
    assert(core_dll_version(join(p, g_tmp, "msvcp140.dll"), &major, &minor) && major == 14 && minor == 42);
    assert(runtime_ok(14, 40) && !runtime_ok(14, 38) && runtime_ok(15, 0));
}

static void test_pins(void)
{
    core_init(g_tmp, NULL, g_tmp, NULL);
    assert(g_pins_bad[0] == '\0' && g_pins >= 2);
    assert(wnb_pin() != NULL && strncmp(core_wnb_page(), "https://www.nexusmods.com/", 26) == 0);
    core_init(g_tmp, "a 1 x m d u extra\n", g_tmp, NULL);
    assert(strstr(g_pins_bad, "bad line") != NULL);
    core_init(g_tmp, "a 1 x m ../d u\n", g_tmp, NULL);
    assert(strstr(g_pins_bad, "bad destination") != NULL);
}

static void test_prefix(void) /* Proton's prefix next to a Steam library's game folder; none for other folders */
{
    char game[SYS_PATH], p[SYS_PATH], want[SYS_PATH];
    put_text("lib/steamapps/common/The Witcher 3/x", "");
    put_text("lib/steamapps/compatdata/292030/pfx/x", "");
    put_text("heroic/The Witcher 3/x", "");
    snprintf(want, sizeof want, "%s/lib/steamapps/compatdata/292030/pfx", g_tmp);
    assert(proton_prefix(join(game, g_tmp, "lib/steamapps/common/The Witcher 3"), p) && strcmp(p, want) == 0);
    assert(proton_prefix(join(game, g_tmp, "lib/steamapps/common/The Witcher 3//"), p) && strcmp(p, want) == 0);
    assert(!proton_prefix(join(game, g_tmp, "heroic/The Witcher 3"), p));
    assert(!proton_prefix("The Witcher 3", p));
    assert(runtime_dll(join(game, g_tmp, "lib/steamapps/common/The Witcher 3"), p) &&
           strcmp(p, strcat(want, "/drive_c/windows/system32/msvcp140.dll")) == 0);
}

/* user.reg as wineserver writes it: the section with a time line, without the section, with another value, set */
static void test_override(void)
{
    static const char head[] = "WINE REGISTRY Version 2\n\n[Software\\\\Wine\\\\Fonts] 1797543052\n#time=1dd8e\n\"a\"=\"b\"\n\n";
    static const char sect[] = "[Software\\\\Wine\\\\DllOverrides] 1797543052\n#time=1dd8e\n\"*msvcp140\"=\"native,builtin\"\n\n";
    static const char set[] = "\"dinput8\"=\"native,builtin\"";
    char pfx[SYS_PATH], p[SYS_PATH], text[600];
    join(pfx, g_tmp, "lib/steamapps/compatdata/292030/pfx");
    join(p, pfx, "user.reg");
    assert(override_state(pfx) == -1); /* no user.reg yet */

    snprintf(text, sizeof text, "%s%s[Software\\\\Wine\\\\X] 1\n", head, sect);
    put_text("lib/steamapps/compatdata/292030/pfx/user.reg", text);
    assert(override_state(pfx) == 0 && set_override(pfx) == CORE_OK && override_state(pfx) == 1);
    char *got = read_file(p, NULL), want[700];
    snprintf(want, sizeof want, "%s[Software\\\\Wine\\\\DllOverrides] 1797543052\n#time=1dd8e\n%s\n\"*msvcp140\"=\"native,builtin\"\n\n[Software\\\\Wine\\\\X] 1\n", head, set);
    assert(strcmp(got, want) == 0);
    free(got);
    got = read_file(join(text, pfx, "user.reg.w3c-backup"), NULL);
    assert(got != NULL && strstr(got, set) == NULL);
    free(got);
    assert(set_override(pfx) == CORE_OK && override_state(pfx) == 1); /* again: replaced in place, not added twice */
    got = read_file(p, NULL);
    assert(strcmp(got, want) == 0);
    free(got);

    put_text("lib/steamapps/compatdata/292030/pfx/user.reg", head); /* no section: a new one at the end */
    assert(override_state(pfx) == 0 && set_override(pfx) == CORE_OK && override_state(pfx) == 1);
    got = read_file(p, NULL);
    snprintf(want, sizeof want, "%s\n[Software\\\\Wine\\\\DllOverrides]\n%s\n", head, set);
    assert(strcmp(got, want) == 0);
    free(got);

    snprintf(text, sizeof text, "%s[Software\\\\Wine\\\\DllOverrides] 1\n\"dinput8\"=\"builtin\"\n", head);
    put_text("lib/steamapps/compatdata/292030/pfx/user.reg", text); /* another value, no time line, at the end */
    assert(override_state(pfx) == 0 && set_override(pfx) == CORE_OK && override_state(pfx) == 1);
    got = read_file(p, NULL);
    snprintf(want, sizeof want, "%s[Software\\\\Wine\\\\DllOverrides] 1\n%s\n", head, set);
    assert(strcmp(got, want) == 0);
    free(got);

    snprintf(text, sizeof text, "%s[software\\\\wine\\\\dlloverrides] 1\n#time=1\n#class=\"x\"\n\"DINPUT8\"=\"builtin\"\n", head);
    put_text("lib/steamapps/compatdata/292030/pfx/user.reg", text); /* another case, two # lines: the key replaced */
    assert(override_state(pfx) == 0 && set_override(pfx) == CORE_OK && override_state(pfx) == 1);
    got = read_file(p, NULL);
    snprintf(want, sizeof want, "%s[software\\\\wine\\\\dlloverrides] 1\n#time=1\n#class=\"x\"\n%s\n", head, set);
    assert(strcmp(got, want) == 0);
    free(got);

    snprintf(text, sizeof text, "%s[Software\\\\Wine\\\\DllOverrides] 1", head);
    put_text("lib/steamapps/compatdata/292030/pfx/user.reg", text); /* the header is the last line, no newline */
    assert(override_state(pfx) == 0 && set_override(pfx) == CORE_OK && override_state(pfx) == 1);
    got = read_file(p, NULL);
    snprintf(want, sizeof want, "%s\n%s\n", text, set);
    assert(strcmp(got, want) == 0);
    free(got);
}

static int g_waits;
static int cancel_soon(void) { return ++g_waits >= 3; } /* the window's Cancel, 150 ms in */

/* a download that never ends (a curl that sleeps) is cancelled through the wait function and ends at once */
static void test_download_cancel(void)
{
    char path[SYS_PATH], dest[SYS_PATH], *old = getenv("PATH") ? strdup(getenv("PATH")) : NULL, *both;
    put_text("bin/curl", "#!/bin/sh\nexec sleep 30\n");
    chmod(join(path, g_tmp, "bin/curl"), 0755);
    assert(asprintf(&both, "%s/bin:%s", g_tmp, old ? old : "/usr/bin:/bin") > 0);
    setenv("PATH", both, 1);
    free(both);
    sys_set_wait(cancel_soon);
    time_t start = time(NULL);
    assert(!sys_download("https://example.invalid/x.zip", join(dest, g_tmp, "x.part")) && sys_cancelled());
    assert(time(NULL) - start < 5 && g_waits >= 3);
    sys_set_wait(NULL);
    setenv("PATH", old ? old : "/usr/bin:/bin", 1);
    free(old);
}

static void test_read_text(void) /* UTF-16LE with a BOM, as PowerShell and some tools write; UTF-8 with a BOM */
{
    static const unsigned char u16[] = {0xFF, 0xFE, 'a', 0, 0x05, 0x01, '\n', 0, 0x3D, 0xD8, 0x00, 0xDE};
    put_file("u16.txt", u16, sizeof u16);
    put_text("u8.txt", "\xef\xbb\xbf" "b");
    char p[SYS_PATH], *t = read_text(join(p, g_tmp, "u16.txt"));
    assert(t != NULL && strcmp(t, "a\xc4\x85\n\xf0\x9f\x98\x80") == 0); /* a, a-ogonek, newline, U+1F600 */
    free(t);
    t = read_text(join(p, g_tmp, "u8.txt"));
    assert(t != NULL && strcmp(t, "b") == 0);
    free(t);
}

static void test_texts(void) /* every language has every text, and the same printf arguments as English */
{
    for (int l = 0; l < LANG_COUNT; l++) {
        for (int t = 0; t < T_COUNT; t++) {
            assert(UI_TEXT[l][t] != NULL && UI_TEXT[l][t][0] != '\0');
            const char *a = UI_TEXT[L_EN][t], *b = UI_TEXT[l][t];
            while ((a = strchr(a, '%')) != NULL) {
                b = strchr(b, '%');
                assert(b != NULL && a[1] == b[1]);
                a += 2, b += 2;
            }
            assert(strchr(b, '%') == NULL);
        }
    }
}

static void test_ui_status(void) /* the status lines both windows show */
{
    const char *const *T = UI_TEXT[L_EN];
    struct core_status st = {.exe = 1, .runtime = -1, .wnb = 1, .override = 0};
    int state[S_COUNT];
    char text[S_COUNT][512];
    snprintf(st.installed, sizeof st.installed, "%s", W3C_VERSION);
    ui_status(T, 1, 1, &st, -1, state, text);
    assert(state[S_RELAY] == NEUTRAL && strcmp(text[S_RELAY], T[T_RELAY_CHECK]) == 0);
    assert(state[S_RUNTIME] == NEUTRAL && strcmp(text[S_RUNTIME], T[T_RT_NONE]) == 0);
    assert(state[S_MOD] == BAD && strstr(text[S_MOD], "Proton does not load it") != NULL);
    st.override = -1; /* Windows */
    ui_status(T, 1, 0, &st, 0, state, text);
    assert(state[S_MOD] == GOOD && strcmp(text[S_GAME], T[T_GAME_OTHER]) == 0);
    assert(state[S_RELAY] == NEUTRAL && strcmp(text[S_RELAY], T[T_RELAY_NONE]) == 0);
    const long ours = W3C_VERSION_MAJOR << 16 | W3C_VERSION_MINOR << 8 | W3C_VERSION_PATCH;
    char want[512];
    ui_status(T, 0, 0, &st, ours, state, text); /* the relay line also without a game */
    assert(state[S_GAME] == BAD && text[S_MOD][0] == '\0');
    snprintf(want, sizeof want, "Mod %s, relay %s: up to date", W3C_VERSION, W3C_VERSION);
    assert(state[S_RELAY] == GOOD && strcmp(text[S_RELAY], want) == 0);
    ui_status(T, 0, 0, &st, ours + (1 << 16), state, text);
    snprintf(want, sizeof want, "Mod %s, relay %d.%d.%d: download the new version", W3C_VERSION, W3C_VERSION_MAJOR + 1,
             W3C_VERSION_MINOR, W3C_VERSION_PATCH);
    assert(state[S_RELAY] == BAD && strcmp(text[S_RELAY], want) == 0);
    ui_status(T, 0, 0, &st, 1, state, text); /* 0.0.1: older */
    assert(state[S_RELAY] == NEUTRAL && strstr(text[S_RELAY], "relay 0.0.1: the relay is older") != NULL);
    assert(ui_error(CORE_OK) == 0 && ui_error(CORE_DENIED) == 0 && ui_error(CORE_RUNNING) == T_ERR_RUNNING &&
           ui_error(CORE_CANCELLED) == 0); /* a cancel needs no dialog */
    assert(ui_error(CORE_PW_SHORT) == T_ERR_PW_SHORT && ui_error(CORE_PW_LONG) == T_ERR_PW_LONG);
}

static void test_argon2_rfc9106(void) /* §5.3 test vector: the primitive is the real Argon2id */
{
    uint8_t pass[32], salt[16], key[8], ad[12], tag[32], *work = malloc(32 * 1024);
    memset(pass, 1, sizeof pass);
    memset(salt, 2, sizeof salt);
    memset(key, 3, sizeof key);
    memset(ad, 4, sizeof ad);
    const uint8_t want[32] = {0x0d, 0x64, 0x0d, 0xf5, 0x8d, 0x78, 0x76, 0x6c, 0x08, 0xc0, 0x37, 0xa3, 0x4a, 0x8b, 0x53, 0xc9,
                              0xd0, 0x1e, 0xf0, 0x45, 0x2d, 0x75, 0xb6, 0x5e, 0xb5, 0x25, 0x20, 0xe9, 0x6b, 0x01, 0xe6, 0x59};
    assert(work != NULL);
    crypto_argon2(tag, sizeof tag, work, (crypto_argon2_config){CRYPTO_ARGON2_ID, 32, 3, 4},
                  (crypto_argon2_inputs){pass, salt, sizeof pass, sizeof salt}, (crypto_argon2_extras){key, ad, 8, 12});
    assert(memcmp(tag, want, sizeof want) == 0);
    free(work);
}

static void test_password(void)
{
    unsigned long long code = 0, other = 0;
    assert(core_password_code("correct-horse-battery-staple-x", &code) == CORE_OK);
    assert(code == 0x90332a94e2ce2696ULL);
    assert(core_password_code("  correct-horse-battery-staple-x\r\n", &other) == CORE_OK && other == code);
    assert(core_password_code("Correct-horse-battery-staple-x", &other) == CORE_OK && other != code);
    assert(code_from_hash((const unsigned char[8]){0}) == 1);
    assert(code_from_hash((const unsigned char[8]){0x96, 0x26, 0xce, 0xe2, 0x94, 0x2a, 0x33, 0x90}) == code);
    /* any length from 1 byte: short ones are the player's choice; empty or only whitespace is none */
    assert(core_password_code("a", &other) == CORE_OK && other != code);
    assert(core_password_code("abcde", &other) == CORE_OK);
    assert(core_password_code("ż", &other) == CORE_OK);
    assert(core_password_code("", &other) == CORE_PW_SHORT);
    assert(core_password_code(" \t\r\n   ", &other) == CORE_PW_SHORT);
    char long_pw[200];
    memset(long_pw, 'a', 128);
    long_pw[128] = '\0';
    assert(core_password_code(long_pw, &other) == CORE_OK);
    long_pw[128] = 'a';
    long_pw[129] = '\0';
    assert(core_password_code(long_pw, &other) == CORE_PW_LONG);
}

static void test_password_random(void)
{
    static const char alpha[] = "abcdefghijklmnopqrstuvwxyz";
    for (int i = 0; i < 256; i++) {
        size_t n = strlen(pw_word[i]);
        assert(n >= 3 && n <= 6 && strspn(pw_word[i], alpha) == n);
        for (int j = 0; j < i; j++) {
            assert(strcmp(pw_word[i], pw_word[j]) != 0);
        }
    }
    char a[64], b[64];
    unsigned long long code;
    assert(core_password_random(a, sizeof a) == CORE_OK && core_password_random(b, sizeof b) == CORE_OK);
    assert(strcmp(a, b) != 0);
    int dashes = 0;
    for (const char *s = a; *s; s++) {
        dashes += *s == '-';
        assert(*s == '-' || strchr(alpha, *s) != NULL);
    }
    assert(dashes == PW_WORDS - 1 && a[0] != '-' && a[strlen(a) - 1] != '-' && strstr(a, "--") == NULL);
    assert(core_password_code(a, &code) == CORE_OK);
    assert(core_password_random(a, 10) == CORE_FAIL); /* too small */
}

static char *read_ini(const char *game) { return read_file(join((char[SYS_PATH]){0}, game, SESSION_INI), NULL); }

static void check_session(const char *text, unsigned long long code)
{
    struct w3c_config c;
    config_init(&c);
    config_parse(&c, text);
    assert(c.session_state == W3C_CFG_OK && c.session == code);
    assert(strstr(text, "session = ") == NULL);
}

static void test_session_ini(void)
{
    char game[SYS_PATH], ini[SYS_PATH];
    join(game, g_tmp, "sgame");
    sys_mkdir(game);
    sys_mkdir(join(ini, game, "bin"));
    sys_mkdir(join(ini, game, BIN));
    join(ini, game, SESSION_INI);
    const unsigned long long code = 0x90332a94e2ce2696ULL;
    char *t;
    assert(core_session_forget(game, 0) == CORE_OK && !sys_exists(ini)); /* no file: nothing to do */
    assert(core_session_set(game, code, 1) == CORE_OK && !sys_exists(ini)); /* dry run */
    assert(core_session_set(game, code, 0) == CORE_OK);
    t = read_ini(game);
    assert(strcmp(t, "session=90332a94e2ce2696\n") == 0);
    free(t);
    struct core_status st;
    core_status(game, &st);
    assert(st.session == 1);
    /* old lines go, comments and the other keys stay, ours comes first */
    const char *old = "# my settings\nrelay=example.org\n  session = 1111111111111111\nport=40101\n"
                      "# session=2222222222222222\nsession=3333333333333333\n";
    put_text("sgame/" SESSION_INI, old);
    assert(core_session_set(game, code, 1) == CORE_OK);
    t = read_ini(game);
    assert(strcmp(t, old) == 0); /* dry run: unchanged */
    free(t);
    /* a bare "session" (no '=') is no key to the plugin: it stays; over 4095 bytes in all is refused, nothing written */
    char big[4100];
    memset(big, '#', sizeof big - 2);
    big[sizeof big - 2] = '\n';
    big[sizeof big - 1] = '\0';
    put_text("sgame/" SESSION_INI, big);
    assert(core_session_set(game, code, 0) == CORE_FAIL);
    t = read_ini(game);
    assert(strcmp(t, big) == 0);
    free(t);
    put_text("sgame/" SESSION_INI, "session\n");
    assert(core_session_set(game, code, 0) == CORE_OK);
    t = read_ini(game);
    assert(strcmp(t, "session=90332a94e2ce2696\nsession\n") == 0);
    free(t);
    put_text("sgame/" SESSION_INI, old);
    assert(core_session_set(game, code, 0) == CORE_OK);
    t = read_ini(game);
    assert(strcmp(t, "session=90332a94e2ce2696\n# my settings\nrelay=example.org\nport=40101\n"
                     "# session=2222222222222222\n") == 0);
    check_session(t, code);
    free(t);
    assert(!sys_exists(join(ini, game, SESSION_INI ".w3c-tmp")) && !sys_exists(join(ini, game, SESSION_INI ".w3c-backup")));
    /* forget keeps the rest; a second forget changes nothing */
    assert(core_session_forget(game, 0) == CORE_OK);
    const char *rest = "# my settings\nrelay=example.org\nport=40101\n# session=2222222222222222\n";
    t = read_ini(game);
    assert(strcmp(t, rest) == 0);
    free(t);
    core_status(game, &st);
    assert(st.session == 0);
    assert(core_session_forget(game, 0) == CORE_OK);
    t = read_ini(game);
    assert(strcmp(t, rest) == 0);
    free(t);
    /* CRLF file, and the last line without a newline */
    put_text("sgame/" SESSION_INI, "relay=example.org\r\nsession=1111111111111111");
    assert(core_session_set(game, code, 0) == CORE_OK);
    t = read_ini(game);
    assert(strcmp(t, "session=90332a94e2ce2696\r\nrelay=example.org\r\n") == 0);
    check_session(t, code);
    free(t);
    /* a BOM stays the first bytes */
    put_text("sgame/" SESSION_INI, "\xEF\xBB\xBFrelay=example.org\nsession=1111111111111111\n");
    assert(core_session_set(game, code, 0) == CORE_OK);
    t = read_ini(game);
    assert(strcmp(t, "\xEF\xBB\xBFsession=90332a94e2ce2696\nrelay=example.org\n") == 0);
    check_session(t, code);
    free(t);
    /* forget may leave an empty file: it was not ours to delete */
    assert(core_session_forget(game, 0) == CORE_OK);
    put_text("sgame/" SESSION_INI, "session=1111111111111111\n");
    assert(core_session_forget(game, 0) == CORE_OK);
    t = read_ini(game);
    assert(t != NULL && t[0] == '\0');
    free(t);
    /* no bin folder: the write fails */
    join(game, g_tmp, "nogame");
    assert(core_session_set(game, code, 0) == CORE_FAIL);
}

int main(void)
{
    snprintf(g_tmp, sizeof g_tmp, "%s/launcher_test.XXXXXX", getenv("TMPDIR") ? getenv("TMPDIR") : "/tmp");
    assert(mkdtemp(g_tmp) != NULL);
    test_steam();
    test_epic();
    test_versions();
    test_pins();
    test_prefix();
    test_override();
    test_read_text();
    test_texts();
    test_ui_status();
    test_download_cancel();
    test_argon2_rfc9106();
    test_password();
    test_password_random();
    test_session_ini();
    char cmd[300];
    snprintf(cmd, sizeof cmd, "rm -rf '%s'", g_tmp);
    assert(system(cmd) == 0);
    printf("launcher_test ok\n");
    return 0;
}
