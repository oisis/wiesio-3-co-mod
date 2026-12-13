#ifndef W3C_LOG_H
#define W3C_LOG_H

/* Opens witcher3-coop.log next to the host exe, truncating it. Failure disables logging. */
void log_open(void);

/* Writes "YYYY-MM-DD HH:MM:SS.mmm <message>" and flushes. No-op if the log is not open. */
void log_line(const char *fmt, ...) __attribute__((format(printf, 1, 2)));

#endif
