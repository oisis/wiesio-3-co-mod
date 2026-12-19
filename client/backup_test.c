/* backup_pick.h: the newest BACKUP_KEEP saves, ties by name, only .sav names. */
#undef NDEBUG
#include <assert.h>
#include <stdio.h>

#include "backup_pick.h"

static void offer(backup_entry *top, size_t *n, uint64_t mtime, const wchar_t *name)
{
    backup_entry e = {mtime, L""};
    wcscpy(e.name, name);
    backup_offer(top, n, &e);
}

int main(void)
{
    assert(backup_is_sav(L"a.sav") && backup_is_sav(L"QuickSave.SAV") && backup_is_sav(L".sav"));
    assert(!backup_is_sav(L"a.savx") && !backup_is_sav(L"a.png") && !backup_is_sav(L"sav") && !backup_is_sav(L""));

    backup_entry top[BACKUP_KEEP];
    size_t n = 0;
    /* fewer than BACKUP_KEEP: all, newest first */
    offer(top, &n, 10, L"b.sav");
    offer(top, &n, 30, L"c.sav");
    offer(top, &n, 20, L"a.sav");
    assert(n == 3 && !wcscmp(top[0].name, L"c.sav") && !wcscmp(top[1].name, L"a.sav") && !wcscmp(top[2].name, L"b.sav"));

    /* more than BACKUP_KEEP: the oldest drop out, whatever the arrival order */
    offer(top, &n, 40, L"d.sav");
    offer(top, &n, 50, L"e.sav");
    offer(top, &n, 5, L"old.sav");  /* older than all five: dropped */
    offer(top, &n, 25, L"f.sav");   /* displaces b.sav (10) */
    assert(n == BACKUP_KEEP);
    const wchar_t *want[] = {L"e.sav", L"d.sav", L"c.sav", L"f.sav", L"a.sav"};
    for (int i = 0; i < BACKUP_KEEP; i++) {
        assert(!wcscmp(top[i].name, want[i]));
    }

    /* equal times: by name, also at the cut */
    n = 0;
    offer(top, &n, 7, L"z.sav");
    offer(top, &n, 7, L"m.sav");
    offer(top, &n, 7, L"a.sav");
    offer(top, &n, 7, L"y.sav");
    offer(top, &n, 7, L"b.sav");
    offer(top, &n, 7, L"c.sav"); /* sixth: displaces z.sav */
    offer(top, &n, 7, L"zz.sav"); /* sorts after the last kept: dropped */
    const wchar_t *tie[] = {L"a.sav", L"b.sav", L"c.sav", L"m.sav", L"y.sav"};
    for (int i = 0; i < BACKUP_KEEP; i++) {
        assert(!wcscmp(top[i].name, tie[i]));
    }
    printf("backup_test: ok\n");
    return 0;
}
