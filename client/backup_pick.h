#ifndef W3C_BACKUP_PICK_H
#define W3C_BACKUP_PICK_H

/* Which saves the backup copies: the newest BACKUP_KEEP .sav files. Plain C, no Windows (tested in backup_test.c). */

#include <stddef.h>
#include <stdint.h>
#include <wchar.h>
#include <wctype.h>

#define BACKUP_KEEP 5
#define BACKUP_NAME 260

typedef struct {
    uint64_t mtime; /* last write time, any monotonic unit */
    wchar_t name[BACKUP_NAME];
} backup_entry;

/* 1 when `name` ends in ".sav" (any case): FindFirstFileW's "*.sav" also matches short names like "x.savx". */
static inline int backup_is_sav(const wchar_t *name)
{
    static const wchar_t ext[] = L".sav";
    size_t len = wcslen(name);
    if (len < 4) {
        return 0;
    }
    for (size_t i = 0; i < 4; i++) {
        if ((wchar_t)towlower(name[len - 4 + i]) != ext[i]) {
            return 0;
        }
    }
    return 1;
}

/* 1 when a goes before b: newer first, equal times by name. */
static inline int backup_before(const backup_entry *a, const backup_entry *b)
{
    return a->mtime != b->mtime ? a->mtime > b->mtime : wcscmp(a->name, b->name) < 0;
}

/* Offers e to top[0..*n) (sorted, capacity BACKUP_KEEP): keeps the best BACKUP_KEEP entries in order. */
static inline void backup_offer(backup_entry *top, size_t *n, const backup_entry *e)
{
    size_t i = *n;
    if (i == BACKUP_KEEP && !backup_before(e, &top[BACKUP_KEEP - 1])) {
        return;
    }
    if (i < BACKUP_KEEP) {
        (*n)++;
    } else {
        i = BACKUP_KEEP - 1;
    }
    for (; i > 0 && backup_before(e, &top[i - 1]); i--) {
        top[i] = top[i - 1];
    }
    top[i] = *e;
}

#endif
