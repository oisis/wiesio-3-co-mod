#include "backup.h"

#include <windows.h>
#include <knownfolders.h>
#include <shlobj.h>
#include <stdio.h>

#include "backup_pick.h"
#include "log.h"

static volatile LONG started;
static volatile LONG state;

static int fail(const char *step, DWORD err)
{
    log_line("backup failed: %s %lu", step, (unsigned long)err);
    InterlockedExchange(&state, -1);
    return -1;
}

/* out = dir\name; 0 when it fits, never truncated. */
static int join(wchar_t *out, const wchar_t *dir, const wchar_t *name)
{
    int n = swprintf(out, MAX_PATH, L"%ls\\%ls", dir, name);
    return n > 0 && n < MAX_PATH ? 0 : -1;
}

static int attributes(const wchar_t *path, WIN32_FILE_ATTRIBUTE_DATA *a)
{
    return GetFileAttributesExW(path, GetFileExInfoStandard, a) ? 0 : -1;
}

static int same_source(const WIN32_FILE_ATTRIBUTE_DATA *a, const WIN32_FILE_ATTRIBUTE_DATA *b)
{
    return a->nFileSizeHigh == b->nFileSizeHigh && a->nFileSizeLow == b->nFileSizeLow &&
           CompareFileTime(&a->ftLastWriteTime, &b->ftLastWriteTime) == 0;
}

/* Copies src to dst and checks the source did not change meanwhile and the copy has its size; one retry that
 * overwrites only our own copy. */
static int copy_checked(const wchar_t *src, const wchar_t *dst)
{
    for (int attempt = 0; attempt < 2; attempt++) {
        WIN32_FILE_ATTRIBUTE_DATA before, after, copy;
        if (attributes(src, &before) != 0) {
            return fail("check", GetLastError());
        }
        if (!CopyFileW(src, dst, attempt == 0)) {
            return fail("copy", GetLastError());
        }
        if (attributes(src, &after) != 0 || attributes(dst, &copy) != 0) {
            return fail("check", GetLastError());
        }
        if (same_source(&before, &after) && before.nFileSizeHigh == copy.nFileSizeHigh &&
            before.nFileSizeLow == copy.nFileSizeLow) {
            return 0;
        }
    }
    return fail("check", 0);
}

/* The newest BACKUP_KEEP saves of dir into top; -1 (logged) when the folder cannot be listed. */
static int list_saves(const wchar_t *dir, backup_entry *top, size_t *count)
{
    wchar_t pattern[MAX_PATH];
    WIN32_FIND_DATAW fd;
    if (join(pattern, dir, L"*.sav") != 0) {
        return fail("list", ERROR_BUFFER_OVERFLOW);
    }
    HANDLE h = FindFirstFileW(pattern, &fd);
    if (h == INVALID_HANDLE_VALUE) {
        DWORD err = GetLastError();
        /* an existing folder without saves: nothing to protect; no gamesaves folder may be a Documents the game does
         * not use (redirected, unavailable), so no grant on it */
        return err == ERROR_FILE_NOT_FOUND ? 0 : fail("list", err);
    }
    do {
        if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && backup_is_sav(fd.cFileName)) {
            backup_entry e = {((uint64_t)fd.ftLastWriteTime.dwHighDateTime << 32) | fd.ftLastWriteTime.dwLowDateTime, L""};
            wcscpy(e.name, fd.cFileName); /* fits: both are MAX_PATH */
            backup_offer(top, count, &e);
        }
    } while (FindNextFileW(h, &fd));
    DWORD err = GetLastError();
    FindClose(h);
    return err == ERROR_NO_MORE_FILES ? 0 : fail("list", err);
}

/* Copies dir\name and, if it exists, the .png of the same base name into tmp. */
static int copy_save(const wchar_t *dir, const wchar_t *tmp, const wchar_t *name)
{
    static const wchar_t *const ext[] = {L".sav", L".png"};
    for (int i = 0; i < 2; i++) {
        wchar_t file[BACKUP_NAME];
        wchar_t src[MAX_PATH], dst[MAX_PATH];
        size_t base = wcslen(name) - 4;
        if (swprintf(file, BACKUP_NAME, L"%.*ls%ls", (int)base, name, ext[i]) < 0 || join(src, dir, file) != 0 ||
            join(dst, tmp, file) != 0) {
            return fail("copy", ERROR_BUFFER_OVERFLOW);
        }
        if (i == 1 && GetFileAttributesW(src) == INVALID_FILE_ATTRIBUTES) {
            continue;
        }
        if (copy_checked(src, dst) != 0) {
            return -1;
        }
    }
    return 0;
}

static int make_dir(const wchar_t *path, int may_exist)
{
    if (CreateDirectoryW(path, NULL) || (may_exist && GetLastError() == ERROR_ALREADY_EXISTS)) {
        return 0;
    }
    return fail("mkdir", GetLastError());
}

static int backup_saves(const wchar_t *tw3, const backup_entry *top, size_t count)
{
    SYSTEMTIME t;
    GetLocalTime(&t);
    char stamp[16];
    snprintf(stamp, sizeof stamp, "%04u%02u%02u_%02u%02u%02u", t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond);
    wchar_t saves[MAX_PATH], root[MAX_PATH], name[32], tmp[MAX_PATH], done[MAX_PATH];
    if (join(saves, tw3, L"gamesaves") != 0 || join(root, tw3, L"witcher3-coop-backup") != 0 ||
        swprintf(name, 32, L"%hs.tmp", stamp) < 0 || join(tmp, root, name) != 0 ||
        swprintf(name, 32, L"%hs", stamp) < 0 || join(done, root, name) != 0) {
        return fail("mkdir", ERROR_BUFFER_OVERFLOW);
    }
    if (make_dir(root, 1) != 0 || make_dir(tmp, 0) != 0) {
        return -1;
    }
    for (size_t i = 0; i < count; i++) {
        if (copy_save(saves, tmp, top[i].name) != 0) {
            return -1;
        }
    }
    if (!MoveFileW(tmp, done)) {
        return fail("rename", GetLastError());
    }
    log_line("backup: %u saves to %s", (unsigned)count, stamp);
    return 0;
}

static DWORD WINAPI worker(LPVOID arg)
{
    (void)arg;
    PWSTR docs = NULL;
    if (SHGetKnownFolderPath(&FOLDERID_Documents, 0, NULL, &docs) != S_OK) {
        CoTaskMemFree(docs);
        fail("docs", 0);
        return 0;
    }
    wchar_t tw3[MAX_PATH], saves[MAX_PATH];
    int ok = join(tw3, docs, L"The Witcher 3") == 0;
    CoTaskMemFree(docs);
    if (!ok) {
        fail("docs", ERROR_BUFFER_OVERFLOW);
        return 0;
    }
    backup_entry top[BACKUP_KEEP];
    size_t count = 0;
    if (join(saves, tw3, L"gamesaves") != 0) {
        fail("list", ERROR_BUFFER_OVERFLOW);
        return 0;
    }
    if (list_saves(saves, top, &count) != 0) {
        return 0;
    }
    if (count == 0) {
        log_line("backup: no saves");
    } else if (backup_saves(tw3, top, count) != 0) {
        return 0;
    }
    InterlockedExchange(&state, 1);
    return 0;
}

void backup_start(void)
{
    if (InterlockedExchange(&started, 1) != 0) {
        return;
    }
    HANDLE h = CreateThread(NULL, 0, worker, NULL, 0, NULL);
    if (h == NULL) {
        fail("thread", GetLastError());
        return;
    }
    CloseHandle(h);
}

int backup_state(void)
{
    return (int)InterlockedCompareExchange(&state, 0, 0);
}
