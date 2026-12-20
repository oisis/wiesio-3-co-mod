/* Session password typed in the game (spike M15): the plugin reads it from the game window's messages. */
#ifndef W3C_PWINPUT_H
#define W3C_PWINPUT_H

enum { PW_IDLE, PW_TYPING, PW_HASHING, PW_JOINED, PW_CANCELLED, PW_EMPTY, PW_FAILED };

/* Starts typing: 1, or 0 without the game window, without a relay or while a password is hashed. Also asks Steam for
 * its floating keyboard (Steam Deck, Big Picture); it types into the window like a keyboard. */
int pw_begin(void);
int pw_state(void);
/* an outcome (PW_JOINED and later) was shown: back to PW_IDLE */
void pw_ack(void);
int pw_length(void);    /* characters typed so far (0 when not typing) */
unsigned pw_char(int i); /* code point i of the typed text, shown on the screen as typed (0 when not typing) */
/* Test only (scenario pw_input): types into the game window through SendInput, as a keyboard would. which: 0 a cancel
 * (keys of game actions, then Esc), 1 the test password, then Enter. */
void pw_test_type(int which);

#endif
