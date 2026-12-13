#include "log.h"

#include <stdarg.h>
#include <stdio.h>
#include <windows.h>

static FILE *log_file;

void log_open(void)
{
    wchar_t path[MAX_PATH];
    DWORD len = GetModuleFileNameW(NULL, path, MAX_PATH);
    if (len == 0 || len >= MAX_PATH) {
        return;
    }
    wchar_t *name = wcsrchr(path, L'\\');
    if (name == NULL) {
        return;
    }
    name++;
    if (wcscpy_s(name, (size_t)(path + MAX_PATH - name), L"witcher3-coop.log") != 0) {
        return;
    }
    log_file = _wfopen(path, L"w");
}

void log_line(const char *fmt, ...)
{
    if (log_file == NULL) {
        return;
    }
    SYSTEMTIME t;
    GetLocalTime(&t);
    fprintf(log_file, "%04u-%02u-%02u %02u:%02u:%02u.%03u ", t.wYear, t.wMonth, t.wDay,
            t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
    va_list args;
    va_start(args, fmt);
    vfprintf(log_file, fmt, args);
    va_end(args);
    fputc('\n', log_file);
    fflush(log_file);
}
