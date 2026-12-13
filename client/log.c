#include "log.h"

#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>
#include <windows.h>

static FILE *log_file;

int exe_dir_path(const wchar_t *file, wchar_t *out, size_t cap)
{
    DWORD len = GetModuleFileNameW(NULL, out, (DWORD)cap);
    if (len == 0 || len >= cap) {
        return 0;
    }
    wchar_t *name = wcsrchr(out, L'\\');
    if (name == NULL) {
        return 0;
    }
    name++;
    if ((size_t)(out + cap - name) < wcslen(file) + 1) {  /* wcscpy_s would terminate the game */
        return 0;
    }
    wmemcpy(name, file, wcslen(file) + 1);
    return 1;
}

void log_open(void)
{
    wchar_t path[MAX_PATH];
    if (exe_dir_path(L"witcher3-coop.log", path, MAX_PATH)) {
        log_file = _wfopen(path, L"w");
    }
}

void log_line(const char *fmt, ...)
{
    if (log_file == NULL) {
        return;
    }
    char line[512];  /* one buffer, one write: lines from different threads must not interleave */
    SYSTEMTIME t;
    GetLocalTime(&t);
    int n = snprintf(line, sizeof line, "%04u-%02u-%02u %02u:%02u:%02u.%03u ", t.wYear, t.wMonth, t.wDay,
                     t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
    va_list args;
    va_start(args, fmt);
    vsnprintf(line + n, sizeof line - (size_t)n - 1, fmt, args);  /* -1 keeps room for the newline */
    va_end(args);
    size_t len = strlen(line);
    line[len] = '\n';
    line[len + 1] = '\0';
    fputs(line, log_file);
    fflush(log_file);
}
