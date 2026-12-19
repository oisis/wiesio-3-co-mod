/* witcher3-coop launcher: everything except the window. Shared by the Windows window (win.c), the Linux window
 * (gtk.c) and the command line (cli.c). Install and uninstall keep the manifest format of the retired
 * tools/install.sh and install.ps1, so an install made by them is undone here. */
#ifndef CORE_H
#define CORE_H

#include <stddef.h>

#ifndef W3C_VERSION
#define W3C_VERSION "dev"
#endif
#define CORE_APP_ID "292030"

/* Results the window turns into a message the player can act on; details go to the log. */
enum {
    CORE_OK,
    CORE_FAIL,      /* see the log */
    CORE_DENIED,    /* no write access to the game folder: run as administrator */
    CORE_RUNNING,   /* the game is running */
    CORE_RUNTIME,   /* VC++ runtime missing or older than 14.40 */
    CORE_NEED_WNB,  /* the WitcherNativeBridge archive is missing */
    CORE_BAD_SHA,   /* an archive is not the pinned one */
    CORE_DOWNLOAD,  /* the ASI loader download failed */
    CORE_NO_FILES,  /* our own files (out/) are missing next to the launcher: the zip was not unpacked whole */
    CORE_BAD_GAME,  /* no bin/x64_dx12/witcher3.exe in the folder */
    CORE_CANCELLED, /* the player cancelled the download: nothing changed */
    CORE_PW_SHORT,  /* the session password has fewer than 12 characters */
    CORE_PW_LONG,   /* the session password is longer than 128 bytes */
};

/* One line of progress or error text per call, UTF-8, no newline. */
typedef void (*core_log_fn)(const char *line);

/* app_dir: the folder with out/ and vendor/ (the unpacked release). pins: the text of tools/third_party.txt, NULL for
 * the copy built in. docs: Documents/The Witcher 3, NULL to ask the system. */
void core_init(const char *app_dir, const char *pins, const char *docs, core_log_fn log);

int core_check_game(const char *dir);
/* Steam, then GOG, then Epic, as tools/launch/windows.ps1. Returns 1 and the game root. */
int core_find_game(char *out, size_t cap);
/* The game in a Steam installation (libraryfolders.vdf, appmanifest), and in a folder of Epic manifests (*.item). */
int core_steam_game(const char *steam_root, char *out, size_t cap);
int core_epic_game(const char *manifest_dir, char *out, size_t cap);
int core_is_steam(const char *game, char *steam_root, size_t cap);
/* The relay's mod version (major << 16 | minor << 8 | patch), asked the way the plugin joins: one JOIN of a random
 * session to relay= and port= of the game's witcher3-coop.ini, else the public relay. The relay answers it with its
 * own version in the header (CHALLENGE when it is ours, a version reject when not). game may be "". 0 when no relay
 * answered. Blocking for up to 3 s plus the name lookup: a window runs it off its thread. */
unsigned long core_relay_version(const char *game);
#define CORE_RELEASES_URL "https://github.com/oisis/wiesio-3-co-mod/releases"

/* PE TimeDateStamp of an exe, and the file version (VS_FIXEDFILEINFO) of a DLL. Return 1 on success. */
int core_exe_stamp(const char *path, unsigned *stamp);
int core_dll_version(const char *path, int *major, int *minor);

struct core_status {
    int exe;           /* 1 the supported build, 0 another build, -1 unreadable */
    unsigned stamp;
    int runtime;       /* 1 >= 14.40, 0 missing or older, -1 nothing to check here */
    int rt_major, rt_minor;
    int wnb;           /* 1 archive ready, 0 missing, -1 not the pinned file */
    char installed[32]; /* version of the installed mod, "" not installed, "?" installed, version unknown */
    int disabled;      /* the game disabled the mod in mods.settings */
    int override;      /* dinput8 override in the Proton prefix: 1 set, 0 not set, -2 a Steam copy on Linux whose
                          prefix the game's first start has not made yet, -1 not ours to set (Windows, Heroic) */
    int session;       /* the game's witcher3-coop.ini has a valid session= line */
};
void core_status(const char *game, struct core_status *st);

int core_install(const char *game, int dry);
int core_uninstall(const char *game, int dry);

/* WitcherNativeBridge: the version and Nexus page from the pins, the archive's place in vendor/. */
const char *core_wnb_version(void);
const char *core_wnb_page(void);
/* Looks in dir for a zip that is the pinned WitcherNativeBridge. Returns 1 and its path, -1 when only zips named like
 * it with another sha256 were found (another version), 0 when none. */
int core_wnb_search(const char *dir, char *found, size_t cap);
/* Copies zip into vendor/ under the pinned name when its sha256 matches. CORE_OK, CORE_BAD_SHA or CORE_FAIL. */
int core_wnb_import(const char *zip);

/* The anonymised report tools/launch/windows.ps1 report writes, in docs. Returns 1 and its path. */
int core_report(const char *game, char *out, size_t cap);

/* Steam copy: steam -applaunch; any other: bin/x64_dx12/witcher3.exe. Returns 1 when it started. */
int core_play(const char *game);

/* The session password: the same text gives the same 64-bit session code (Argon2id, fixed salt), so players who share
 * a password join the same session. Trimmed of whitespace, case-sensitive, 12 characters to 128 bytes. CORE_OK,
 * CORE_PW_SHORT, CORE_PW_LONG or CORE_FAIL. Takes ~0.1 s and 64 MiB. */
#define CORE_PW_MIN_CHARS 12
#define CORE_PW_MAX_BYTES 128
int core_password_code(const char *password, unsigned long long *code);
/* Five random words joined by '-', always >= 12 characters. CORE_OK or CORE_FAIL. */
int core_password_random(char *out, size_t cap);
/* session=<code> as the first line of the game's witcher3-coop.ini (the plugin joins it at every game start), in place
 * of older session lines; every other line stays. forget removes the session lines. dry: write nothing. */
int core_session_set(const char *game, unsigned long long code, int dry);
int core_session_forget(const char *game, int dry);

#endif
