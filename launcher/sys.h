/* What the launcher core needs from the operating system: sys_win.c (Windows) and sys_posix.c (Linux).
 * Paths are UTF-8 everywhere; on Windows they become UTF-16 at each call, so non-ASCII folders work. */
#ifndef SYS_H
#define SYS_H

#include <stddef.h>
#include <stdio.h>

#define SYS_PATH 1024

void sys_init(void); /* once at start */
FILE *sys_fopen(const char *path, const char *mode);
int sys_exists(const char *path); /* anything at that name, a dangling link too */
int sys_is_dir(const char *path);
int sys_mkdir(const char *path);
int sys_rmdir(const char *path);             /* only an empty directory */
int sys_remove(const char *path);            /* a file or a link, never a directory */
int sys_rename(const char *from, const char *to); /* replaces to, hidden files too */
int sys_copy(const char *from, const char *to);
/* 1 when the last failed call above failed for lack of rights (a game under Program Files) */
int sys_denied(void);

/* Calls fn for each entry of dir except . and .., in no particular order. Returns 0 when dir cannot be read. */
typedef void (*sys_entry_fn)(const char *name, int is_dir, void *ctx);
int sys_list(const char *dir, sys_entry_fn fn, void *ctx);

/* https GET of url into the file dest, off the calling thread (Windows: a worker thread, Linux: curl), given up
 * after 180 s. Returns 1 on HTTP 200 with the whole body written. */
int sys_download(const char *url, const char *dest);
/* Called about every 50 ms while sys_download waits, so a window keeps handling its events; returning 1 cancels the
 * download. NULL (the command line) just waits. */
void sys_set_wait(int (*fn)(void));
int sys_cancelled(void); /* 1 when the last sys_download was cancelled through that function */
/* One UDP datagram to host:port (an IPv4 literal or a name, resolved to IPv4) and the first reply from that address
 * within timeout_ms. Blocking, name lookup included: a window calls it off its thread. The reply's length, or -1. */
int sys_udp_ask(const char *host, unsigned port, const void *req, size_t len, void *reply, size_t cap, int timeout_ms);
/* The VC++ runtime DLL (msvcp140.dll) the 64-bit game loads. Returns 0 where there is none to check. */
int sys_runtime_dll(char *out, size_t cap);
int sys_game_running(void);

/* Steam's folder, a GOG copy of the game (registry), the folder of Epic's manifests. Return 0 when there is none. */
int sys_steam_root(int i, char *out, size_t cap); /* the i-th place Steam may be (native, Flatpak), from 0 */
int sys_gog_game(char *out, size_t cap);
int sys_epic_dir(char *out, size_t cap);
/* 1 when a and b name the same folder */
int sys_same_dir(const char *a, const char *b);
/* AppData\Local (local 1) or AppData\Roaming of this user; 0 where there is none (Linux: core.c takes the prefix's) */
int sys_appdata(int local, char *out, size_t cap);
/* a file's size and its time as GNU stat's %y prints it, in local time: 2026-12-17 11:15:00.123456789 +0100 */
int sys_file_time(const char *path, long long *size, char *when, size_t cap);
/* Documents\The Witcher 3 and the Downloads folder. */
int sys_docs_dir(char *out, size_t cap);
int sys_downloads_dir(char *out, size_t cap);
/* Starts program with args (one string, already quoted) in dir (NULL: inherit). Returns 1 when it started. */
int sys_start(const char *program, const char *args, const char *dir);
/* Steam (in steam_root on Windows; steam or its flatpak on Linux) with args. Returns 1 when it started. */
int sys_start_steam(const char *steam_root, const char *args);
/* 1 while a Wine server runs for that prefix (it rewrites user.reg when it stops) */
int sys_prefix_busy(const char *prefix);
void sys_open_url(const char *url);
void sys_show_file(const char *path); /* the folder, with the file selected */
/* n bytes from the system's random generator. Returns 1 on success; there is no fallback. */
int sys_random(void *buf, size_t n);
const char *sys_os_name(void);
const char *sys_user_name(void); /* "" where the report needs no extra rule (Windows: the Users folder) */

#endif
