/* sys.h on Windows. Every path goes to the wide (UTF-16) API, '/' turned into '\'. */
#include <winsock2.h> /* before windows.h, which would bring the old winsock.h */
#include <ws2tcpip.h>
#include <windows.h>
#include <bcrypt.h>
#include <knownfolders.h>
#include <shellapi.h>
#include <shlobj.h>
#include <tlhelp32.h>
#include <winhttp.h>

#include <errno.h>
#include <string.h>
#include <wchar.h>

#include "core.h"
#include "sys.h"

#ifndef WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY
#define WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY 4
#endif

static _Thread_local DWORD g_err; /* per thread: the relay check runs beside the window's work */

static int ok(BOOL success)
{
    g_err = success ? 0 : GetLastError(); /* only the last call counts */
    return success != 0;
}

/* UTF-8 to UTF-16 in buf (SYS_PATH wide chars), '/' as '\'; "" when it does not fit */
static wchar_t *wide(const char *s, wchar_t *buf)
{
    if (MultiByteToWideChar(CP_UTF8, 0, s, -1, buf, SYS_PATH) == 0) {
        buf[0] = 0;
    }
    for (wchar_t *p = buf; *p; p++) {
        if (*p == L'/') {
            *p = L'\\';
        }
    }
    return buf;
}

static int utf8(const wchar_t *w, char *out, size_t cap)
{
    return WideCharToMultiByte(CP_UTF8, 0, w, -1, out, (int)cap, NULL, NULL) > 0;
}

void sys_init(void)
{
    /* a library or registry path on a removable drive with no disk must not stop detection with a dialog */
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOOPENFILEERRORBOX);
}

FILE *sys_fopen(const char *path, const char *mode)
{
    wchar_t p[SYS_PATH], m[8];
    MultiByteToWideChar(CP_UTF8, 0, mode, -1, m, 8);
    FILE *f = _wfopen(wide(path, p), m);
    ok(f != NULL);
    if (f == NULL && errno == EACCES) { /* the CRT documents errno, not the last error */
        g_err = ERROR_ACCESS_DENIED;
    }
    return f;
}

int sys_exists(const char *path)
{
    wchar_t p[SYS_PATH];
    return GetFileAttributesW(wide(path, p)) != INVALID_FILE_ATTRIBUTES; /* a link is not followed */
}

int sys_is_dir(const char *path)
{
    wchar_t p[SYS_PATH];
    DWORD a = GetFileAttributesW(wide(path, p));
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY);
}

int sys_mkdir(const char *path)
{
    wchar_t p[SYS_PATH];
    return ok(CreateDirectoryW(wide(path, p), NULL));
}

int sys_rmdir(const char *path)
{
    wchar_t p[SYS_PATH];
    return ok(RemoveDirectoryW(wide(path, p)));
}

int sys_remove(const char *path) /* read-only files too, as Remove-Item -Force */
{
    wchar_t p[SYS_PATH];
    wide(path, p);
    DWORD a = GetFileAttributesW(p);
    if (a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_READONLY)) {
        SetFileAttributesW(p, a & ~(DWORD)FILE_ATTRIBUTE_READONLY);
    }
    return ok(DeleteFileW(p));
}

int sys_rename(const char *from, const char *to)
{
    wchar_t f[SYS_PATH], t[SYS_PATH];
    return ok(MoveFileExW(wide(from, f), wide(to, t), MOVEFILE_REPLACE_EXISTING));
}

int sys_copy(const char *from, const char *to)
{
    wchar_t f[SYS_PATH], t[SYS_PATH];
    return ok(CopyFileW(wide(from, f), wide(to, t), FALSE));
}

int sys_denied(void) { return g_err == ERROR_ACCESS_DENIED; }

int sys_list(const char *dir, sys_entry_fn fn, void *ctx)
{
    wchar_t pattern[SYS_PATH];
    char name[SYS_PATH], all[SYS_PATH];
    if (dir[0] == '\0' || snprintf(all, sizeof all, "%s/*", dir) >= (int)sizeof all) {
        return 0; /* never the current drive's root */
    }
    WIN32_FIND_DATAW d;
    HANDLE h = FindFirstFileW(wide(all, pattern), &d);
    if (h == INVALID_HANDLE_VALUE) {
        return ok(FALSE);
    }
    do {
        if (wcscmp(d.cFileName, L".") != 0 && wcscmp(d.cFileName, L"..") != 0 && utf8(d.cFileName, name, sizeof name)) {
            /* a directory link is not walked into, as lstat on Linux */
            fn(name, (d.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && !(d.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT),
               ctx);
        }
    } while (FindNextFileW(h, &d));
    FindClose(h);
    return 1;
}

static int (*g_wait)(void);
static int g_cancelled;

void sys_set_wait(int (*fn)(void)) { g_wait = fn; }
int sys_cancelled(void) { return g_cancelled; }

/* One download, shared by the window's thread and the worker. Only the worker touches its WinHTTP handles: a stop
 * takes effect at its next step, and no step waits longer than the 30 s timeouts. */
struct download {
    wchar_t host[256], path[SYS_PATH];
    INTERNET_PORT port;
    const char *dest;
    volatile LONG stop;
    int good, err;
};

static int stopped(struct download *d) { return InterlockedCompareExchange(&d->stop, 0, 0) != 0; }

static DWORD WINAPI download_run(void *arg)
{
    struct download *d = arg;
    HINTERNET s = WinHttpOpen(L"witcher3-coop-launcher", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME,
                              WINHTTP_NO_PROXY_BYPASS, 0);
    if (s == NULL) { /* before Windows 8.1 */
        s = WinHttpOpen(L"witcher3-coop-launcher", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, WINHTTP_NO_PROXY_NAME,
                        WINHTTP_NO_PROXY_BYPASS, 0);
    }
    if (s != NULL) { /* no single step waits forever: name lookup included */
        WinHttpSetTimeouts(s, 30000, 30000, 30000, 30000);
    }
    HINTERNET con = s ? WinHttpConnect(s, d->host, d->port, 0) : NULL;
    /* redirects (GitHub's release assets) are followed, https to http never */
    HINTERNET r = con ? WinHttpOpenRequest(con, L"GET", d->path, NULL, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES,
                                           WINHTTP_FLAG_SECURE)
                      : NULL;
    DWORD status = 0, size = sizeof status;
    int good = !stopped(d) && r != NULL &&
               WinHttpSendRequest(r, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) && !stopped(d) &&
               WinHttpReceiveResponse(r, NULL) && !stopped(d) &&
               WinHttpQueryHeaders(r, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX,
                                   &status, &size, WINHTTP_NO_HEADER_INDEX) &&
               status == 200;
    FILE *f = good ? sys_fopen(d->dest, "wb") : NULL;
    d->err = good && f == NULL ? g_err : 0; /* a denied folder */
    good = f != NULL;
    for (;;) {
        char buf[65536];
        DWORD got = 0;
        if (!good || stopped(d) || !WinHttpReadData(r, buf, sizeof buf, &got)) {
            good = 0;
            break;
        }
        if (got == 0) {
            break;
        }
        good = fwrite(buf, 1, got, f) == got;
    }
    if (f != NULL && fclose(f) != 0) {
        good = 0;
    }
    if (r) {
        WinHttpCloseHandle(r);
    }
    if (con) {
        WinHttpCloseHandle(con);
    }
    if (s) {
        WinHttpCloseHandle(s);
    }
    d->good = good;
    return 0;
}

int sys_download(const char *url, const char *dest)
{
    static struct download d; /* one at a time: the window is busy meanwhile */
    wchar_t u[SYS_PATH];
    URL_COMPONENTSW c = {0};
    memset(&d, 0, sizeof d);
    c.dwStructSize = sizeof c;
    c.lpszHostName = d.host;
    c.dwHostNameLength = 256;
    c.lpszUrlPath = d.path;
    c.dwUrlPathLength = SYS_PATH;
    g_err = 0; /* a failed download is not a denied write unless writing the file says so */
    g_cancelled = 0;
    if (MultiByteToWideChar(CP_UTF8, 0, url, -1, u, SYS_PATH) == 0 || !WinHttpCrackUrl(u, 0, 0, &c) || c.nScheme != INTERNET_SCHEME_HTTPS) {
        return 0;
    }
    d.port = c.nPort;
    d.dest = dest;
    HANDLE t = CreateThread(NULL, 0, download_run, &d, 0, NULL);
    ULONGLONG start = GetTickCount64();
    while (t != NULL && WaitForSingleObject(t, g_wait ? 50 : 1000) == WAIT_TIMEOUT) {
        int cancel = g_wait != NULL && g_wait(); /* the window goes on until the worker has stopped */
        int late = GetTickCount64() - start > 180000;
        if (!stopped(&d) && (late || cancel)) {
            g_cancelled = !late;
            InterlockedExchange(&d.stop, 1);
        }
    }
    if (t != NULL) {
        CloseHandle(t);
    }
    if (!stopped(&d) && g_wait != NULL && g_wait()) { /* a Cancel that came as the worker finished */
        g_cancelled = 1;
    }
    g_err = d.err;
    return t != NULL && d.good && !stopped(&d) && !g_cancelled;
}

int sys_udp_ask(const char *host, unsigned port, const void *req, size_t len, void *reply, size_t cap, int timeout_ms)
{
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
        return -1;
    }
    struct addrinfo hints = {0}, *res = NULL;
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_DGRAM;
    char service[8];
    snprintf(service, sizeof service, "%u", port);
    int got = -1;
    if (getaddrinfo(host, service, &hints, &res) == 0) {
        SOCKET s = socket(AF_INET, SOCK_DGRAM, 0);
        /* connected: replies from other addresses are dropped, a refused port shows as an error */
        if (s != INVALID_SOCKET && connect(s, res->ai_addr, (int)res->ai_addrlen) == 0 &&
            send(s, req, (int)len, 0) == (int)len) {
            fd_set r;
            FD_ZERO(&r);
            FD_SET(s, &r);
            struct timeval tv = {timeout_ms / 1000, timeout_ms % 1000 * 1000};
            if (select(0, &r, NULL, NULL, &tv) == 1) {
                got = recv(s, reply, (int)cap, 0);
            }
        }
        if (s != INVALID_SOCKET) {
            closesocket(s);
        }
        freeaddrinfo(res);
    }
    WSACleanup();
    return got;
}

int sys_runtime_dll(char *out, size_t cap)
{
    wchar_t sys[MAX_PATH];
    char dir[SYS_PATH];
    /* this is a 64-bit process: System32 is the 64-bit one the game uses */
    UINT n = GetSystemDirectoryW(sys, MAX_PATH);
    return n > 0 && n < MAX_PATH && utf8(sys, dir, sizeof dir) &&
           snprintf(out, cap, "%s/msvcp140.dll", dir) < (int)cap;
}

int sys_random(void *buf, size_t n)
{
    return BCRYPT_SUCCESS(BCryptGenRandom(NULL, buf, (ULONG)n, BCRYPT_USE_SYSTEM_PREFERRED_RNG));
}

int sys_game_running(void)
{
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    PROCESSENTRY32W e;
    e.dwSize = sizeof e;
    int found = 0;
    for (BOOL more = snap != INVALID_HANDLE_VALUE && Process32FirstW(snap, &e); more && !found;
         more = Process32NextW(snap, &e)) {
        found = _wcsicmp(e.szExeFile, L"witcher3.exe") == 0;
    }
    if (snap != INVALID_HANDLE_VALUE) {
        CloseHandle(snap);
    }
    return found;
}

static int reg_string(HKEY root, const wchar_t *key, const wchar_t *value, char *out, size_t cap)
{
    wchar_t buf[SYS_PATH];
    DWORD size = sizeof buf;
    return RegGetValueW(root, key, value, RRF_RT_REG_SZ, NULL, buf, &size) == ERROR_SUCCESS && buf[0] &&
           utf8(buf, out, cap);
}

int sys_steam_root(int i, char *out, size_t cap)
{
    return i == 0 && reg_string(HKEY_CURRENT_USER, L"Software\\Valve\\Steam", L"SteamPath", out, cap);
}

/* GOG installers (and Galaxy) write one key per game with its folder in 'path' (docs/re/runtime-and-platforms.md 1.4) */
int sys_gog_game(char *out, size_t cap)
{
    static const wchar_t *const roots[] = {L"SOFTWARE\\WOW6432Node\\GOG.com\\Games", L"SOFTWARE\\GOG.com\\Games"};
    for (int i = 0; i < 2; i++) {
        HKEY games;
        if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, roots[i], 0, KEY_READ, &games) != ERROR_SUCCESS) {
            continue;
        }
        wchar_t name[256];
        int found = 0;
        for (DWORD k = 0, len = 256; !found && RegEnumKeyExW(games, k, name, &len, NULL, NULL, NULL, NULL) == ERROR_SUCCESS;
             k++, len = 256) {
            found = reg_string(games, name, L"path", out, cap) && core_check_game(out);
        }
        RegCloseKey(games);
        if (found) {
            return 1;
        }
    }
    return 0;
}

static int known_folder(REFKNOWNFOLDERID id, const char *sub, char *out, size_t cap)
{
    wchar_t *w = NULL;
    char dir[SYS_PATH];
    int good = SHGetKnownFolderPath(id, 0, NULL, &w) == S_OK && utf8(w, dir, sizeof dir) &&
               snprintf(out, cap, "%s%s", dir, sub) < (int)cap;
    CoTaskMemFree(w);
    return good;
}

/* The Epic launcher keeps one JSON manifest per installed game, with InstallLocation (same section) */
int sys_epic_dir(char *out, size_t cap) { return known_folder(&FOLDERID_ProgramData, "/Epic/EpicGamesLauncher/Data/Manifests", out, cap); }
int sys_docs_dir(char *out, size_t cap) { return known_folder(&FOLDERID_Documents, "/The Witcher 3", out, cap); }
int sys_downloads_dir(char *out, size_t cap) { return known_folder(&FOLDERID_Downloads, "", out, cap); }
int sys_appdata(int local, char *out, size_t cap)
{
    return known_folder(local ? &FOLDERID_LocalAppData : &FOLDERID_RoamingAppData, "", out, cap);
}

int sys_file_time(const char *path, long long *size, char *when, size_t cap)
{
    wchar_t p[SYS_PATH];
    WIN32_FILE_ATTRIBUTE_DATA a;
    SYSTEMTIME utc, loc;
    FILETIME back;
    if (!GetFileAttributesExW(wide(path, p), GetFileExInfoStandard, &a) || !FileTimeToSystemTime(&a.ftLastWriteTime, &utc) ||
        !SystemTimeToTzSpecificLocalTime(NULL, &utc, &loc) || !SystemTimeToFileTime(&loc, &back)) {
        return 0;
    }
    /* 100 ns ticks; SYSTEMTIME keeps milliseconds, so the offset comes from the time cut to them */
    long long t = (long long)((ULONGLONG)a.ftLastWriteTime.dwHighDateTime << 32 | a.ftLastWriteTime.dwLowDateTime);
    long long l = (long long)((ULONGLONG)back.dwHighDateTime << 32 | back.dwLowDateTime);
    long long off = (l - (t - t % 10000)) / 600000000, abs_off = off < 0 ? -off : off;
    *size = (long long)a.nFileSizeHigh << 32 | a.nFileSizeLow;
    return snprintf(when, cap, "%04u-%02u-%02u %02u:%02u:%02u.%07lld00 %c%02lld%02lld", loc.wYear, loc.wMonth, loc.wDay,
                    loc.wHour, loc.wMinute, loc.wSecond, t % 10000000, off < 0 ? '-' : '+', abs_off / 60,
                    abs_off % 60) < (int)cap;
}

int sys_same_dir(const char *a, const char *b)
{
    wchar_t wa[SYS_PATH], wb[SYS_PATH], fa[SYS_PATH], fb[SYS_PATH];
    DWORD na = GetFullPathNameW(wide(a, wa), SYS_PATH, fa, NULL), nb = GetFullPathNameW(wide(b, wb), SYS_PATH, fb, NULL);
    if (na == 0 || na >= SYS_PATH || nb == 0 || nb >= SYS_PATH) {
        return 0;
    }
    if (na > 3 && fa[na - 1] == L'\\') {
        fa[na - 1] = 0;
    }
    if (nb > 3 && fb[nb - 1] == L'\\') {
        fb[nb - 1] = 0;
    }
    return CompareStringOrdinal(fa, -1, fb, -1, TRUE) == CSTR_EQUAL;
}

int sys_start(const char *program, const char *args, const char *dir)
{
    wchar_t p[SYS_PATH], a[SYS_PATH], d[SYS_PATH];
    MultiByteToWideChar(CP_UTF8, 0, args, -1, a, SYS_PATH);
    return (INT_PTR)ShellExecuteW(NULL, L"open", wide(program, p), a, dir ? wide(dir, d) : NULL, SW_SHOWNORMAL) > 32;
}

int sys_start_steam(const char *steam_root, const char *args)
{
    char exe[SYS_PATH];
    return snprintf(exe, sizeof exe, "%s/steam.exe", steam_root) < (int)sizeof exe && sys_start(exe, args, NULL);
}

int sys_prefix_busy(const char *prefix) { return (void)prefix, 0; }
const char *sys_user_name(void) { return ""; }

void sys_open_url(const char *url)
{
    wchar_t u[SYS_PATH];
    if (strncmp(url, "https://", 8) != 0 || MultiByteToWideChar(CP_UTF8, 0, url, -1, u, SYS_PATH) == 0) {
        return;
    }
    ShellExecuteW(NULL, L"open", u, NULL, NULL, SW_SHOWNORMAL);
}

void sys_show_file(const char *path)
{
    wchar_t p[SYS_PATH], args[SYS_PATH + 16];
    swprintf(args, SYS_PATH + 16, L"/select,\"%ls\"", wide(path, p));
    ShellExecuteW(NULL, L"open", L"explorer.exe", args, NULL, SW_SHOWNORMAL);
}

const char *sys_os_name(void)
{
    static char name[64];
    typedef LONG(WINAPI * rtl_get_version)(OSVERSIONINFOW *);
    rtl_get_version get = (rtl_get_version)(void (*)(void))GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "RtlGetVersion");
    OSVERSIONINFOW v = {0};
    v.dwOSVersionInfoSize = sizeof v;
    if (get != NULL && get(&v) == 0) {
        snprintf(name, sizeof name, "Windows %lu.%lu.%lu", v.dwMajorVersion, v.dwMinorVersion, v.dwBuildNumber);
    } else {
        snprintf(name, sizeof name, "Windows");
    }
    return name;
}
