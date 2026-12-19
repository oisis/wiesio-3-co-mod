/* Command-line front end of the launcher core, for tests and for scripts:
 *   launcher-cli [--app DIR] [--pins FILE] [--docs DIR] [--game DIR] [--dry-run] COMMAND [ARG]
 * COMMAND: find | status | install | uninstall | report | wnb-search DIR | wnb-import ZIP | play |
 *          password [--random | --forget]
 * password: one line from stdin (never argv: ps and the shell history show it) becomes the session code in the game's
 * witcher3-coop.ini; --random makes a password, prints it once on stdout and sets it; --forget removes the code.
 * --app: the unpacked release (out/, vendor/), default the current folder. --pins: a third_party.txt in place of the
 * one built in. --docs: Documents/The Witcher 3. --game: the game root, default found through the stores.
 * Exit code: 0 success, otherwise the core's result code (core.h), 2 for usage. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "core.h"
#include "monocypher.h"
#include "sys.h"

#ifdef _WIN32
#include <windows.h>
#include <shellapi.h>

/* argv as UTF-8: the C runtime's argv is in the ANSI code page, which loses non-ASCII folder names */
static char **utf8_args(int *argc)
{
    wchar_t **w = CommandLineToArgvW(GetCommandLineW(), argc);
    char **v = w ? calloc((size_t)*argc + 1, sizeof *v) : NULL;
    if (v == NULL) {
        return NULL;
    }
    for (int i = 0; i < *argc; i++) {
        int n = WideCharToMultiByte(CP_UTF8, 0, w[i], -1, NULL, 0, NULL, NULL);
        v[i] = malloc((size_t)n);
        if (v[i] == NULL || WideCharToMultiByte(CP_UTF8, 0, w[i], -1, v[i], n, NULL, NULL) == 0) {
            exit(2);
        }
    }
    LocalFree(w);
    return v;
}
#endif

static void print(const char *line) { printf("%s\n", line), fflush(stdout); }

static int usage(void)
{
    fprintf(stderr, "usage: launcher-cli [--app DIR] [--pins FILE] [--docs DIR] [--game DIR] [--dry-run] "
                    "find|status|install|uninstall|report|wnb-search DIR|wnb-import ZIP|play|relay|password [--random|--forget]\n");
    return 2;
}

/* the password command: the core logs what it did; a bad password is the one error worth a sentence */
static int password(const char *game, int dry, int random_pw, int forget)
{
    char pw[512] = "";
    unsigned long long code;
    int r = CORE_OK;
    if (forget) {
        return core_session_forget(game, dry);
    }
    if (random_pw) {
        r = core_password_random(pw, sizeof pw);
    } else if (fgets(pw, sizeof pw, stdin) != NULL && strchr(pw, '\n') == NULL && !feof(stdin)) {
        r = CORE_PW_LONG; /* the line did not fit the buffer */
    }
    if (r == CORE_OK) {
        r = core_password_code(pw, &code);
    }
    if (r == CORE_OK) {
        r = core_session_set(game, code, dry);
    }
    if (r == CORE_OK && random_pw) { /* only once it is set: a failed write prints no password nobody has */
        printf("%s\n", pw);
        fflush(stdout);
    }
    crypto_wipe(pw, sizeof pw);
    if (r == CORE_PW_SHORT || r == CORE_PW_LONG) {
        fprintf(stderr, r == CORE_PW_SHORT ? "password too short: at least %d characters\n"
                                           : "password too long: at most %d bytes\n",
                r == CORE_PW_SHORT ? CORE_PW_MIN_CHARS : CORE_PW_MAX_BYTES);
    }
    return r;
}

int main(int argc, char **argv)
{
#ifdef _WIN32
    argv = utf8_args(&argc);
    if (argv == NULL) {
        return 2;
    }
#endif
    const char *app = ".", *pins_file = NULL, *docs = NULL, *cmd = NULL, *arg = NULL;
    char game[SYS_PATH] = "";
    int dry = 0, random_pw = 0, forget = 0;
    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (i + 1 < argc && strcmp(a, "--app") == 0) {
            app = argv[++i];
        } else if (i + 1 < argc && strcmp(a, "--pins") == 0) {
            pins_file = argv[++i];
        } else if (i + 1 < argc && strcmp(a, "--docs") == 0) {
            docs = argv[++i];
        } else if (i + 1 < argc && strcmp(a, "--game") == 0) {
            snprintf(game, sizeof game, "%s", argv[++i]);
        } else if (strcmp(a, "--dry-run") == 0) {
            dry = 1;
        } else if (strcmp(a, "--random") == 0) {
            random_pw = 1;
        } else if (strcmp(a, "--forget") == 0) {
            forget = 1;
        } else if (cmd == NULL && a[0] != '-') {
            cmd = a;
        } else if (arg == NULL && a[0] != '-') {
            arg = a;
        } else {
            return usage();
        }
    }
    char known[64];
    snprintf(known, sizeof known, " %s ", cmd ? cmd : "");
    if (strstr(" find status install uninstall report wnb-search wnb-import play relay password ", known) == NULL) {
        return usage();
    }
    int pw_cmd = strcmp(cmd, "password") == 0;
    if (((random_pw || forget) && !pw_cmd) || (pw_cmd && arg != NULL)) { /* the flags belong to password; its text */
        return usage();                                                   /* comes on stdin, never in the history */
    }
    sys_init();
    char *pins = NULL;
    if (pins_file != NULL) {
        FILE *f = sys_fopen(pins_file, "rb");
        long n = f && fseek(f, 0, SEEK_END) == 0 ? ftell(f) : -1;
        pins = n >= 0 ? calloc(1, (size_t)n + 1) : NULL;
        if (pins == NULL || fseek(f, 0, SEEK_SET) != 0 || fread(pins, 1, (size_t)n, f) != (size_t)n) {
            fprintf(stderr, "cannot read %s\n", pins_file);
            return 2;
        }
        fclose(f);
    }
    core_init(app, pins, docs, print);
    if (game[0] == '\0' && !core_find_game(game, sizeof game) && strcmp(cmd, "find") == 0) {
        print("game not found");
        return CORE_BAD_GAME;
    }
    if (strcmp(cmd, "relay") == 0) { /* the relay's mod version against ours; no game needed */
        unsigned long v = core_relay_version(game);
        if (v == 0) {
            printf("relay    not reachable\nmod      %s\n", W3C_VERSION);
        } else {
            printf("relay    %lu.%lu.%lu\nmod      %s\n", v >> 16 & 255, v >> 8 & 255, v & 255, W3C_VERSION);
        }
        return 0;
    }
    if (game[0] == '\0' && strncmp(cmd, "wnb-", 4) != 0) {
        print("game not found: pass --game");
        return CORE_BAD_GAME;
    }
    char steam[SYS_PATH], path[SYS_PATH];
    if (strcmp(cmd, "find") == 0) {
        printf("game     %s\nstore    %s\n", game, core_is_steam(game, steam, sizeof steam) ? "steam" : "other");
        return 0;
    }
    if (strcmp(cmd, "status") == 0) {
        struct core_status st;
        core_status(game, &st);
        printf("exe      0x%08x %s\n", st.stamp, st.exe == 1 ? "supported" : st.exe == 0 ? "another build" : "unreadable");
        if (st.runtime < 0) {
            printf("runtime  not checked\n");
        } else {
            printf("runtime  %d.%d %s\n", st.rt_major, st.rt_minor, st.runtime ? "ok" : "missing or too old");
        }
        printf("wnb      %s %s\n", core_wnb_version(), st.wnb == 1 ? "ready" : st.wnb == 0 ? "missing" : "wrong file");
        printf("page     %s\n", core_wnb_page());
        printf("mod      %s\n", st.installed[0] ? st.installed : "none");
        printf("disabled %s\n", st.disabled ? "yes" : "no");
        printf("override %s\n", st.override == 1   ? "set"
                                      : st.override == 0  ? "not set"
                                      : st.override == -2 ? "no prefix"
                                                          : "not needed");
        return 0;
    }
    if (strcmp(cmd, "install") == 0) {
        return core_install(game, dry);
    }
    if (strcmp(cmd, "uninstall") == 0) {
        return core_uninstall(game, dry);
    }
    if (strcmp(cmd, "report") == 0) {
        if (!core_report(game, path, sizeof path)) {
            return CORE_FAIL;
        }
        printf("report: %s\n", path);
        return 0;
    }
    if (strcmp(cmd, "wnb-search") == 0 && arg != NULL) {
        int r = core_wnb_search(arg, path, sizeof path);
        printf("%s\n", r == 1 ? path : r < 0 ? "another version" : "none");
        return r == 1 ? 0 : CORE_NEED_WNB;
    }
    if (strcmp(cmd, "wnb-import") == 0 && arg != NULL) {
        return core_wnb_import(arg);
    }
    if (strcmp(cmd, "play") == 0) {
        return core_play(game) ? 0 : CORE_FAIL;
    }
    if (strcmp(cmd, "password") == 0) {
        return random_pw && forget ? usage() : password(game, dry, random_pw, forget);
    }
    return usage();
}
