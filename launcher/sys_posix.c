/* sys.h on Linux. Phase 1 needs the file calls only (the command-line build the tests run); the store, download and
 * launch calls answer "none" until the Linux window (Phase 2) brings Steam, Proton and curl. */
#define _DEFAULT_SOURCE
#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <unistd.h>

#include "sys.h"

static int g_err;

static int ok(int success)
{
    g_err = success ? 0 : errno; /* only the last call counts */
    return success;
}

void sys_init(void) {}

FILE *sys_fopen(const char *path, const char *mode)
{
    FILE *f = fopen(path, mode);
    ok(f != NULL);
    return f;
}

int sys_exists(const char *path)
{
    struct stat st;
    return lstat(path, &st) == 0;
}

int sys_is_dir(const char *path)
{
    struct stat st;
    return stat(path, &st) == 0 && S_ISDIR(st.st_mode);
}

int sys_mkdir(const char *path) { return ok(mkdir(path, 0777) == 0); }
int sys_rmdir(const char *path) { return ok(rmdir(path) == 0); }
int sys_remove(const char *path) { return ok(unlink(path) == 0); }
int sys_rename(const char *from, const char *to) { return ok(rename(from, to) == 0); }
int sys_denied(void) { return g_err == EACCES || g_err == EPERM || g_err == EROFS; }

int sys_copy(const char *from, const char *to)
{
    FILE *in = sys_fopen(from, "rb"), *out = in ? sys_fopen(to, "wb") : NULL;
    char buf[65536];
    size_t n;
    int good = out != NULL;
    while (good && (n = fread(buf, 1, sizeof buf, in)) > 0) {
        good = ok(fwrite(buf, 1, n, out) == n);
    }
    good = good && !ferror(in);
    if (out != NULL && fclose(out) != 0) {
        good = ok(0);
    }
    if (in != NULL) {
        fclose(in);
    }
    return good;
}

int sys_list(const char *dir, sys_entry_fn fn, void *ctx)
{
    DIR *d = dir[0] ? opendir(dir) : NULL;
    if (d == NULL) {
        return ok(0);
    }
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        if (strcmp(e->d_name, ".") == 0 || strcmp(e->d_name, "..") == 0) {
            continue;
        }
        char p[SYS_PATH];
        struct stat st;
        snprintf(p, sizeof p, "%s/%s", dir, e->d_name);
        fn(e->d_name, lstat(p, &st) == 0 && S_ISDIR(st.st_mode), ctx);
    }
    closedir(d);
    return 1;
}

int sys_same_dir(const char *a, const char *b)
{
    char ra[PATH_MAX], rb[PATH_MAX];
    return realpath(a, ra) != NULL && realpath(b, rb) != NULL && strcmp(ra, rb) == 0;
}

const char *sys_os_name(void)
{
    static char name[128];
    struct utsname u;
    if (uname(&u) == 0) {
        snprintf(name, sizeof name, "%s %s", u.sysname, u.release);
    }
    return name;
}

/* Phase 2 */
int sys_download(const char *url, const char *dest) { return (void)url, (void)dest, g_err = 0; }
int sys_runtime_dll(char *out, size_t cap) { return (void)out, (void)cap, 0; }
int sys_game_running(void) { return 0; }
int sys_steam_root(char *out, size_t cap) { return (void)out, (void)cap, 0; }
int sys_gog_game(char *out, size_t cap) { return (void)out, (void)cap, 0; }
int sys_epic_dir(char *out, size_t cap) { return (void)out, (void)cap, 0; }
int sys_docs_dir(char *out, size_t cap) { return (void)out, (void)cap, 0; }
int sys_downloads_dir(char *out, size_t cap) { return (void)out, (void)cap, 0; }
int sys_start(const char *program, const char *args, const char *dir) { return (void)program, (void)args, (void)dir, 0; }
void sys_open_url(const char *url) { (void)url; }
void sys_show_file(const char *path) { (void)path; }
