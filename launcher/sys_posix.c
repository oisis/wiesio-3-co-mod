/* sys.h on Linux and the Steam Deck: Steam with Proton (tools/launch/linux.sh), curl for downloads, xdg-open for
 * pages and folders. The game's Windows side (runtime, Documents) lives in the Proton prefix, which core.c finds. */
#define _DEFAULT_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pwd.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <netdb.h>
#include <poll.h>
#include <signal.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "sys.h"

static _Thread_local int g_err; /* per thread: the relay check runs beside the window's work */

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

static const char *home(void)
{
    const char *h = getenv("HOME");
    struct passwd *pw = h && h[0] ? NULL : getpwuid(getuid());
    return h && h[0] ? h : pw ? pw->pw_dir : "";
}

const char *sys_user_name(void) /* once: the report asks for every line */
{
    static char name[256];
    static int done;
    if (!done) {
        struct passwd *pw = getpwuid(getuid());
        const char *u = pw ? pw->pw_name : getenv("USER");
        snprintf(name, sizeof name, "%s", u ? u : "");
        done = 1;
    }
    return name;
}

static int (*g_wait)(void);
static int g_cancelled;

void sys_set_wait(int (*fn)(void)) { g_wait = fn; }
int sys_cancelled(void) { return g_cancelled; }

int sys_udp_ask(const char *host, unsigned port, const void *req, size_t len, void *reply, size_t cap, int timeout_ms)
{
    struct addrinfo hints = {.ai_family = AF_INET, .ai_socktype = SOCK_DGRAM}, *res = NULL;
    char service[8];
    snprintf(service, sizeof service, "%u", port);
    if (getaddrinfo(host, service, &hints, &res) != 0) {
        return -1;
    }
    int s = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, 0), got = -1; /* not inherited by curl or steam */
    /* connected: replies from other addresses are dropped, a refused port shows as an error */
    if (s >= 0 && connect(s, res->ai_addr, res->ai_addrlen) == 0 && send(s, req, len, 0) == (ssize_t)len) {
        struct pollfd p = {.fd = s, .events = POLLIN};
        if (poll(&p, 1, timeout_ms) == 1) {
            got = (int)recv(s, reply, cap, 0);
        }
    }
    if (s >= 0) {
        close(s);
    }
    freeaddrinfo(res);
    return got;
}

/* Runs argv[0] from PATH, in dir (NULL: here). wait 1: until it exits, then 1 for exit code 0; 2: the same, calling
 * sys_set_wait's function meanwhile, which can cancel it (the download); 0: detached (its own session, never a
 * zombie of ours), 1 once it started. */
static int spawn(char *const argv[], const char *dir, int wait)
{
    int fds[2];
    if (pipe(fds) != 0) {
        return 0;
    }
    fcntl(fds[1], F_SETFD, FD_CLOEXEC); /* closed by a successful exec: the parent reads 0 bytes */
    pid_t pid = fork();
    if (pid == 0) {
        close(fds[0]);
        pid_t grandchild = wait ? 0 : setsid() < 0 ? -1 : fork();
        if (grandchild > 0) {
            _exit(0);
        }
        if (grandchild < 0) {
            char e = 1;
            (void)!write(fds[1], &e, 1);
            _exit(127);
        }
        int null = wait ? -1 : open("/dev/null", O_RDWR);
        for (int fd = 0; null >= 0 && fd <= 2; fd++) { /* detached: not on our terminal or a caller's pipe */
            dup2(null, fd);
        }
        if (dir == NULL || chdir(dir) == 0) {
            execvp(argv[0], argv);
        }
        char e = 1;
        (void)!write(fds[1], &e, 1);
        _exit(127);
    }
    close(fds[1]);
    char e;
    ssize_t failed = 1;
    while (pid > 0 && (failed = read(fds[0], &e, 1)) < 0 && errno == EINTR) {
    }
    close(fds[0]);
    int status = -1; /* not an exit code 0 */
    int hooked = wait == 2 && g_wait != NULL, ticks = 0;
    for (pid_t w = 0; pid > 0 && w != pid;) { /* hooked: the window goes on until the child is gone */
        w = waitpid(pid, &status, hooked ? WNOHANG : 0);
        if (w < 0 && errno != EINTR) {
            break;
        }
        if (w == 0) {
            if (g_wait() && !g_cancelled) {
                g_cancelled = 1;
                kill(pid, SIGTERM);
            }
            if (g_cancelled && ++ticks == 40) { /* 2 s after the cancel */
                kill(pid, SIGKILL);
            }
            struct timespec tick = {0, 50000000};
            nanosleep(&tick, NULL);
        }
    }
    return failed == 0 && (!wait || (WIFEXITED(status) && WEXITSTATUS(status) == 0));
}

int sys_download(const char *url, const char *dest)
{
    g_cancelled = 0;
    FILE *f = sys_fopen(dest, "wb"); /* a denied folder shows here, not as a curl error */
    if (f == NULL) {
        return 0;
    }
    fclose(f);
    char *argv[] = {"curl", "-fsSL", "--proto", "=https", "--proto-redir", "=https", "--connect-timeout", "30",
                    "--max-time", "180", "-o", (char *)dest, (char *)url, NULL}; /* the window waits for it */
    int good = spawn(argv, NULL, 2);
    if (!g_cancelled && g_wait != NULL && g_wait()) { /* a Cancel that came as curl finished */
        g_cancelled = 1;
    }
    return good && !g_cancelled;
}

/* /proc, or W3C_PROC: the tests' own process list, so a game running on the test machine changes nothing */
static const char *proc_root(void)
{
    const char *p = getenv("W3C_PROC");
    return p != NULL && p[0] != '\0' ? p : "/proc";
}

/* the process list as Proton shows it: argv[0] is the Windows path; the main thread is renamed, so comm will not do */
static int read_proc(const char *pid, const char *what, char *out, size_t cap)
{
    char p[SYS_PATH];
    snprintf(p, sizeof p, "%s/%s/%s", proc_root(), pid, what);
    int fd = open(p, O_RDONLY | O_CLOEXEC);
    size_t n = 0;
    for (ssize_t got = 1; fd >= 0 && n < cap - 1 && got != 0;) {
        got = read(fd, out + n, cap - 1 - n);
        if (got < 0 && errno != EINTR) {
            break;
        }
        n += got > 0 ? (size_t)got : 0;
    }
    if (fd >= 0) {
        close(fd);
    }
    out[n] = '\0';
    return (int)n;
}

/* calls fn for each process; stops at the first fn that returns 1 */
static int any_process(int (*fn)(const char *pid, const void *arg), const void *arg)
{
    DIR *d = opendir(proc_root());
    struct dirent *e;
    int found = 0;
    while (d != NULL && !found && (e = readdir(d)) != NULL) {
        found = e->d_name[0] >= '1' && e->d_name[0] <= '9' && fn(e->d_name, arg);
    }
    if (d != NULL) {
        closedir(d);
    }
    return found;
}

static int is_game(const char *pid, const void *arg)
{
    (void)arg;
    char cmd[4096];
    read_proc(pid, "cmdline", cmd, sizeof cmd);
    const char *base = cmd;
    for (const char *c = cmd; *c; c++) {
        if (*c == '/' || *c == '\\') {
            base = c + 1;
        }
    }
    return strcasecmp(base, "witcher3.exe") == 0;
}

int sys_game_running(void) { return any_process(is_game, NULL); }

int sys_random(void *buf, size_t n)
{
    unsigned char *p = buf;
    while (n > 0) {
        ssize_t got = getrandom(p, n, 0);
        if (got < 0 && errno == EINTR) {
            continue;
        }
        if (got <= 0) {
            return 0;
        }
        p += got;
        n -= (size_t)got;
    }
    return 1;
}

static int serves_prefix(const char *pid, const void *prefix)
{
    char comm[64], env[65536];
    if (!read_proc(pid, "comm", comm, sizeof comm) || strcmp(comm, "wineserver\n") != 0) {
        return 0;
    }
    int n = read_proc(pid, "environ", env, sizeof env);
    for (const char *v = env; v < env + n; v += strlen(v) + 1) {
        if (strncmp(v, "WINEPREFIX=", 11) == 0) { /* this prefix, or the game's in a sandbox (Flatpak Steam) */
            size_t len = strlen(v + 11), tail = strlen("/compatdata/292030/pfx");
            while (len > 1 && v[11 + len - 1] == '/') {
                len--;
            }
            return sys_same_dir(v + 11, prefix) ||
                   (len >= tail && strncmp(v + 11 + len - tail, "/compatdata/292030/pfx", tail) == 0);
        }
    }
    return 0;
}

int sys_prefix_busy(const char *prefix) { return any_process(serves_prefix, prefix); }

/* STEAM_ROOT alone when set; else each of native and Flatpak Steam that has a library list (core.c takes the one
 * whose libraries hold the game, so an old native folder does not hide the Flatpak) */
int sys_steam_root(int i, char *out, size_t cap)
{
    static const char *const dirs[] = {".local/share/Steam", ".steam/steam", ".var/app/com.valvesoftware.Steam/.local/share/Steam"};
    const char *env = getenv("STEAM_ROOT");
    if (env != NULL && env[0] != '\0') {
        return i == 0 && snprintf(out, cap, "%s", env) < (int)cap;
    }
    for (size_t d = 0; d < sizeof dirs / sizeof *dirs; d++) {
        char vdf[SYS_PATH];
        if (snprintf(out, cap, "%s/%s", home(), dirs[d]) < (int)cap &&
            snprintf(vdf, sizeof vdf, "%s/steamapps/libraryfolders.vdf", out) < (int)sizeof vdf && sys_exists(vdf) &&
            i-- == 0) {
            return 1;
        }
    }
    return 0;
}

/* XDG_DOWNLOAD_DIR from user-dirs.dirs ("$HOME/Pobrane" on a Polish desktop), else ~/Downloads */
int sys_downloads_dir(char *out, size_t cap)
{
    char conf[SYS_PATH], line[SYS_PATH];
    const char *xdg = getenv("XDG_CONFIG_HOME");
    if (xdg != NULL && xdg[0] != '\0') {
        snprintf(conf, sizeof conf, "%s/user-dirs.dirs", xdg);
    } else {
        snprintf(conf, sizeof conf, "%s/.config/user-dirs.dirs", home());
    }
    snprintf(out, cap, "%s/Downloads", home());
    FILE *f = fopen(conf, "r");
    while (f != NULL && fgets(line, sizeof line, f) != NULL) {
        char *v = strncmp(line, "XDG_DOWNLOAD_DIR=\"", 18) == 0 ? line + 18 : NULL, *end = v ? strchr(v, '"') : NULL;
        if (end != NULL) {
            *end = '\0';
            if (strcmp(v, "$HOME") == 0) { /* Downloads turned off: they land in the home folder */
                snprintf(out, cap, "%s", home());
            } else if (strncmp(v, "$HOME/", 6) == 0) {
                snprintf(out, cap, "%s/%s", home(), v + 6);
            } else if (v[0] == '/') {
                snprintf(out, cap, "%s", v);
            }
        }
    }
    if (f != NULL) {
        fclose(f);
    }
    return sys_is_dir(out);
}

/* lead, then args split at spaces (ours never need quoting) */
static int start_words(char *const lead[], const char *args, const char *dir)
{
    char buf[1024], *argv[24];
    int n = 0;
    for (; lead[n] != NULL; n++) {
        argv[n] = lead[n];
    }
    snprintf(buf, sizeof buf, "%s", args);
    for (char *w = strtok(buf, " "); w != NULL && n < 23; w = strtok(NULL, " ")) {
        argv[n++] = w;
    }
    argv[n] = NULL;
    return spawn(argv, dir, 0);
}

/* core_play's witcher3.exe of a copy outside Steam: a Windows program, which Heroic or Lutris start with their own
 * prefix and overrides. Started here it would run in whatever wine binfmt picks, so it is not started at all. */
int sys_start(const char *program, const char *args, const char *dir)
{
    return (void)program, (void)args, (void)dir, 0;
}

int sys_start_steam(const char *steam_root, const char *args)
{
    char *steam[] = {"steam", NULL}, *info[] = {"flatpak", "info", "com.valvesoftware.Steam", NULL},
         *flat[] = {"flatpak", "run", "com.valvesoftware.Steam", NULL};
    if (strstr(steam_root, "/.var/app/com.valvesoftware.Steam/") != NULL) { /* the game is in the Flatpak's library */
        return start_words(flat, args, NULL);
    }
    return start_words(steam, args, NULL) || (spawn(info, NULL, 1) && start_words(flat, args, NULL));
}

void sys_open_url(const char *url)
{
    char *argv[] = {"xdg-open", (char *)url, NULL};
    if (strncmp(url, "https://", 8) == 0) {
        spawn(argv, NULL, 0);
    }
}

void sys_show_file(const char *path)
{
    char dir[SYS_PATH];
    snprintf(dir, sizeof dir, "%s", path);
    char *slash = strrchr(dir, '/');
    if (slash != NULL && slash > dir) {
        *slash = '\0';
    }
    char *argv[] = {"xdg-open", dir, NULL};
    spawn(argv, NULL, 0);
}

/* the game's Windows side is in the Proton prefix (core.c); GOG and Epic are Windows stores */
int sys_runtime_dll(char *out, size_t cap) { return (void)out, (void)cap, 0; }
int sys_gog_game(char *out, size_t cap) { return (void)out, (void)cap, 0; }
int sys_epic_dir(char *out, size_t cap) { return (void)out, (void)cap, 0; }
int sys_docs_dir(char *out, size_t cap) { return (void)out, (void)cap, 0; }
int sys_appdata(int local, char *out, size_t cap) { return (void)local, (void)out, (void)cap, 0; }

int sys_file_time(const char *path, long long *size, char *when, size_t cap)
{
    struct stat st;
    struct tm tm;
    char day[32], zone[8];
    if (stat(path, &st) != 0 || localtime_r(&st.st_mtim.tv_sec, &tm) == NULL) {
        return 0;
    }
    strftime(day, sizeof day, "%Y-%m-%d %H:%M:%S", &tm);
    strftime(zone, sizeof zone, "%z", &tm);
    *size = (long long)st.st_size;
    return snprintf(when, cap, "%s.%09ld %s", day, (long)st.st_mtim.tv_nsec, zone) < (int)cap;
}
