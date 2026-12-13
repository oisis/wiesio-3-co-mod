#ifndef W3C_LOG_H
#define W3C_LOG_H

#include <stddef.h>
#include <wchar.h>

/* Writes the path of <file> in the host exe's directory into out (cap wide chars). Returns 0 if it does not fit. */
int exe_dir_path(const wchar_t *file, wchar_t *out, size_t cap);

/* Opens witcher3-coop.log next to the host exe, truncating it. Failure disables logging. */
void log_open(void);

/* Writes "YYYY-MM-DD HH:MM:SS.mmm <message>" and flushes. No-op if the log is not open. */
void log_line(const char *fmt, ...) __attribute__((format(printf, 1, 2)));

#endif
