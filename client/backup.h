#ifndef W3C_BACKUP_H
#define W3C_BACKUP_H

/* Copies the newest saves to <Documents>\The Witcher 3\witcher3-coop-backup\<stamp> once per game process, on its own
 * thread, before any co-op experience can be granted. Never deletes anything. Further calls do nothing. */
void backup_start(void);

/* 0 not done yet or running, 1 done (also when there was nothing to copy), -1 failed. */
int backup_state(void);

#endif
