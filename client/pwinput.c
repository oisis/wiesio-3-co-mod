#include "pwinput.h"

#include <string.h>
#include <windows.h>

#include "log.h"
#include "net.h"
#include "password.h"
#include "pwtext.h"

static SRWLOCK lock = SRWLOCK_INIT;
static HWND window;
static WNDPROC game_proc;
static int state = PW_IDLE;  /* guarded by lock, like the rest below */
static struct pw_text typed;
static int steam_shown; /* our ShowGamepadTextInput is open: only its one dismissed callback counts */
static int steam_floating; /* our floating keyboard is open */
static int seen;             /* which keyboard messages came while typing (bits), logged once: no text, no length */

enum { SEEN_KEYDOWN = 1, SEEN_CHAR = 2, SEEN_RAWKB = 4 };

/* steam_api64.dll as the game loaded it (Steam builds only): never loaded or linked by us. Big Picture and the Steam
 * Deck show their text input (its own field, the text as typed) and answer by a callback; the floating keyboard is
 * the fallback and types into the window like a keyboard. */
typedef void *(*steam_utils_fn)(void);
typedef _Bool (*steam_show_fn)(void *utils, int mode, int x, int y, int w, int h);
typedef _Bool (*steam_input_fn)(void *utils, int mode, int line_mode, const char *description, unsigned max_chars,
                                const char *existing);
typedef _Bool (*steam_flag_fn)(void *utils);
typedef unsigned (*steam_len_fn)(void *utils);
typedef _Bool (*steam_text_fn)(void *utils, char *out, unsigned cap);
typedef void (*steam_register_fn)(void *callback, int id);

#define STEAM_GAMEPAD_TEXT_DISMISSED 714 /* k_iSteamUtilsCallbacks + 14: GamepadTextInputDismissed_t */

struct steam_dismissed { /* GamepadTextInputDismissed_t */
    _Bool submitted;
    uint32_t length;
    uint32_t app_id;
};

/* A CCallbackBase as steam_api64.dll sees it: a vtable, then the flags and the id RegisterCallback fills. Its two Run
 * overloads sit in an order the C++ compiler picks: both slots get the same function, which reads only the first
 * argument after this (x64: the rest are in registers it ignores). */
struct steam_callback {
    void *const *vtable;
    uint8_t flags;
    int id;
};

static void start_hash(void);
static void finish(int s);

static int steam_get(const char *name, void *out)
{
    HMODULE m = GetModuleHandleW(L"steam_api64.dll");
    FARPROC f = m != NULL ? GetProcAddress(m, name) : NULL;
    memcpy(out, &f, sizeof f);
    return f != NULL;
}

static void *steam_utils(void)
{
    steam_utils_fn utils_of;
    return steam_get("SteamAPI_SteamUtils_v011", &utils_of) ? utils_of() : NULL;
}

/* Runs on the thread that calls SteamAPI_RunCallbacks (the game's). The submitted text replaces what was typed. */
static void steam_dismissed_run(void *self, void *param)
{
    (void)self;
    const struct steam_dismissed *d = param;
    char in[4 * W3C_PW_MAX_BYTES + 8];
    steam_len_fn len_fn;
    steam_text_fn text_fn;
    AcquireSRWLockShared(&lock);
    int ours = state == PW_TYPING && steam_shown;
    ReleaseSRWLockShared(&lock);
    if (!ours) { /* another text input of the game: its text is not read */
        return;
    }
    void *utils = steam_utils();
    int got = d->submitted && utils != NULL && steam_get("SteamAPI_ISteamUtils_GetEnteredGamepadTextLength", &len_fn) &&
              steam_get("SteamAPI_ISteamUtils_GetEnteredGamepadTextInput", &text_fn) && len_fn(utils) < sizeof in &&
              text_fn(utils, in, sizeof in);
    in[sizeof in - 1] = '\0';
    size_t n = got ? strlen(in) : 0;
    AcquireSRWLockExclusive(&lock);
    int start = 0;
    if (state == PW_TYPING && steam_shown) {
        steam_shown = 0;
        if (!d->submitted) {
            finish(PW_CANCELLED);
        } else if (!got || n > sizeof typed.bytes) {
            finish(PW_FAILED);
        } else {
            memcpy(typed.bytes, in, n);
            typed.len = n;
            state = PW_HASHING;
            start = 1;
        }
    }
    ReleaseSRWLockExclusive(&lock);
    SecureZeroMemory(in, sizeof in);
    log_line("pw steam text input %s", !d->submitted ? "cancelled" : got ? "submitted" : "unreadable");
    if (start) {
        start_hash();
    }
}

static int steam_dismissed_size(void *self)
{
    (void)self;
    return (int)sizeof(struct steam_dismissed);
}

static void *const steam_dismissed_vtable[] = {(void *)steam_dismissed_run, (void *)steam_dismissed_run,
                                               (void *)steam_dismissed_size};
static struct steam_callback steam_dismissed_cb = {steam_dismissed_vtable, 0, 0};

static void steam_keyboard(int show)
{
    steam_flag_fn flag_fn;
    void *utils = steam_utils();
    if (utils == NULL) {
        if (show) {
            log_line("pw steam api absent");
        }
        return;
    }
    if (!show) {
        AcquireSRWLockExclusive(&lock);
        int input = steam_shown, floating = steam_floating;
        steam_shown = steam_floating = 0; /* a dismissed callback that comes after this is not ours */
        ReleaseSRWLockExclusive(&lock);
        /* only what we opened: an input the game opened stays */
        if (input && steam_get("SteamAPI_ISteamUtils_DismissGamepadTextInput", &flag_fn)) {
            flag_fn(utils);
        }
        if (floating && steam_get("SteamAPI_ISteamUtils_DismissFloatingGamepadTextInput", &flag_fn)) {
            flag_fn(utils);
        }
        return;
    }
    static int registered;
    steam_register_fn register_fn;
    if (!registered && steam_get("SteamAPI_RegisterCallback", &register_fn)) {
        register_fn(&steam_dismissed_cb, STEAM_GAMEPAD_TEXT_DISMISSED);
        registered = 1;
    }
    int big = steam_get("SteamAPI_ISteamUtils_IsSteamInBigPictureMode", &flag_fn) ? flag_fn(utils) : -1;
    steam_input_fn input_fn;
    steam_show_fn show_fn;
    int input = registered && steam_get("SteamAPI_ISteamUtils_ShowGamepadTextInput", &input_fn)
                    ? input_fn(utils, 0 /* normal: shown as typed */, 0 /* single line */, "Co-op session password",
                               W3C_PW_MAX_BYTES, "")
                    : -1;
    int floating = input == 1 ? 0
                   : steam_get("SteamAPI_ISteamUtils_ShowFloatingGamepadTextInput", &show_fn)
                       ? show_fn(utils, 0 /* single line */, 0, 0, 0, 0)
                       : -1;
    AcquireSRWLockExclusive(&lock);
    steam_shown = input == 1;
    steam_floating = floating == 1;
    ReleaseSRWLockExclusive(&lock);
    log_line("pw steam text input %d floating keyboard %d big picture %d", input, floating, big);
}

static void finish(int s) /* lock held */
{
    SecureZeroMemory(&typed, sizeof typed);
    state = s;
}

static DWORD WINAPI hash_thread(LPVOID arg)
{
    (void)arg;
    char pw[PW_TEXT_CAP];
    AcquireSRWLockExclusive(&lock);
    size_t len = typed.len;
    memcpy(pw, typed.bytes, len);
    SecureZeroMemory(&typed, sizeof typed);
    ReleaseSRWLockExclusive(&lock);

    uint64_t code = 0;
    DWORD t0 = GetTickCount();
    int r = w3c_password_code(pw, len, &code);
    SecureZeroMemory(pw, sizeof pw);
    log_line("pw hashed in %lu ms", (unsigned long)(GetTickCount() - t0));
    if (r == W3C_PW_OK) {
        net_join(code);
    }
    code = 0;
    AcquireSRWLockExclusive(&lock);
    finish(r == W3C_PW_OK ? PW_JOINED : r == W3C_PW_EMPTY ? PW_EMPTY : PW_FAILED);
    ReleaseSRWLockExclusive(&lock);
    log_line(r == W3C_PW_OK ? "pw joined" : r == W3C_PW_EMPTY ? "pw empty" : "pw failed");
    return 0;
}

static void start_hash(void)
{
    HANDLE t = CreateThread(NULL, 0, hash_thread, NULL, 0, NULL);
    if (t != NULL) {
        SetThreadPriority(t, THREAD_PRIORITY_BELOW_NORMAL);
        CloseHandle(t);
    } else {
        AcquireSRWLockExclusive(&lock);
        finish(PW_FAILED);
        ReleaseSRWLockExclusive(&lock);
    }
}

/* One WM_CHAR unit while typing (lock held). Returns 1 when Enter ends the typing. */
static int on_char(WCHAR c)
{
    switch (pw_text_key(&typed, c)) {
    case PW_KEY_ENTER:
        if (typed.overflow) { /* longer than any password: never hash a cut one */
            finish(PW_FAILED);
            return 0;
        }
        state = PW_HASHING;
        return 1;
    case PW_KEY_ESC:
        finish(PW_CANCELLED);
        return 0;
    default:
        return 0;
    }
}

static int raw_keyboard(LPARAM lp)
{
    RAWINPUTHEADER h;
    UINT size = sizeof h;
    return GetRawInputData((HRAWINPUT)lp, RID_HEADER, &h, &size, sizeof h) == sizeof h && h.dwType == RIM_TYPEKEYBOARD;
}

/* The game window's procedure while we are installed: outside typing everything goes to the game unchanged. While
 * typing the keyboard goes to us (Alt+F4 still closes the game). */
static LRESULT CALLBACK pw_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    AcquireSRWLockExclusive(&lock);
    int typing = state == PW_TYPING;
    int done = 0;
    if (typing) {
        switch (msg) {
        case WM_CHAR:
            seen |= SEEN_CHAR;
            done = on_char((WCHAR)wp);
            break;
        case WM_KEYDOWN:
            seen |= SEEN_KEYDOWN;
            break;
        case WM_INPUT:
            if (raw_keyboard(lp)) {
                seen |= SEEN_RAWKB;
            } else {
                typing = 0; /* the mouse stays the game's */
            }
            break;
        case WM_SYSKEYDOWN:
            typing = wp != VK_F4;
            break;
        case WM_KEYUP: case WM_SYSKEYUP: case WM_SYSCHAR: case WM_DEADCHAR: case WM_SYSDEADCHAR:
            break;
        default:
            typing = 0;
        }
    }
    int ended = state != PW_TYPING && typing; /* Enter or Esc in this message */
    int seen_now = seen;
    ReleaseSRWLockExclusive(&lock);
    if (ended) {
        log_line("pw keys seen: keydown %d char %d rawkb %d", !!(seen_now & SEEN_KEYDOWN), !!(seen_now & SEEN_CHAR),
                 !!(seen_now & SEEN_RAWKB));
        steam_keyboard(0);
    }
    if (done) {
        start_hash();
    }
    if (typing) {
        return msg == WM_INPUT ? DefWindowProcW(hwnd, msg, wp, lp) : 0; /* raw input still needs its cleanup */
    }
    /* a message between SetWindowLongPtrW and game_proc being set (no other thread installs, but cheap) */
    return game_proc != NULL ? CallWindowProcW(game_proc, hwnd, msg, wp, lp) : DefWindowProcW(hwnd, msg, wp, lp);
}

static BOOL CALLBACK pick_window(HWND hwnd, LPARAM arg)
{
    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    RECT r;
    if (pid == GetCurrentProcessId() && IsWindowVisible(hwnd) && GetWindow(hwnd, GW_OWNER) == NULL &&
        GetClientRect(hwnd, &r) && r.right > 0 && r.bottom > 0) {
        HWND *best = (HWND *)arg;
        RECT b;
        if (*best == NULL || !GetClientRect(*best, &b) || (long long)r.right * r.bottom > (long long)b.right * b.bottom) {
            *best = hwnd;
        }
    }
    return TRUE;
}

/* Our procedure goes in once, on the first pw_begin: a later game window (none known) would need it again. */
static int install(void)
{
    if (window != NULL && IsWindow(window)) {
        return 1;
    }
    HWND w = NULL;
    EnumWindows(pick_window, (LPARAM)&w);
    if (w == NULL) {
        log_line("pw no game window");
        return 0;
    }
    WNDPROC old = (WNDPROC)SetWindowLongPtrW(w, GWLP_WNDPROC, (LONG_PTR)pw_proc);
    if (old == NULL) {
        log_line("pw subclass failed %lu", (unsigned long)GetLastError());
        return 0;
    }
    game_proc = old;
    window = w;
    log_line("pw window unicode %d", IsWindowUnicode(w) ? 1 : 0);
    return 1;
}

int pw_begin(void)
{
    if (!net_ready() || !install()) {
        return 0;
    }
    AcquireSRWLockExclusive(&lock);
    int ok = state != PW_HASHING;
    if (ok) {
        finish(PW_TYPING);
        seen = 0;
    }
    ReleaseSRWLockExclusive(&lock);
    if (ok) {
        log_line("pw typing");
        steam_keyboard(1);
    }
    return ok;
}

int pw_state(void)
{
    AcquireSRWLockShared(&lock);
    int s = state;
    ReleaseSRWLockShared(&lock);
    return s;
}

void pw_ack(void)
{
    AcquireSRWLockExclusive(&lock);
    if (state >= PW_JOINED) {
        state = PW_IDLE;
    }
    ReleaseSRWLockExclusive(&lock);
}

unsigned pw_char(int i)
{
    AcquireSRWLockShared(&lock);
    unsigned c = state == PW_TYPING && i >= 0 && i < typed.chars ? typed.cps[i] : 0;
    ReleaseSRWLockShared(&lock);
    return c;
}

int pw_length(void)
{
    AcquireSRWLockShared(&lock);
    int n = state == PW_TYPING ? typed.chars : 0;
    ReleaseSRWLockShared(&lock);
    return n;
}

/* ---- test only */

static void send_key(WORD vk, WCHAR unicode)
{
    if (GetForegroundWindow() != window) { /* keys go to whatever has the focus: never to another program */
        return;
    }
    INPUT in[2] = {{.type = INPUT_KEYBOARD}, {.type = INPUT_KEYBOARD}};
    in[0].ki.wVk = in[1].ki.wVk = vk;
    in[0].ki.wScan = in[1].ki.wScan = unicode;
    in[0].ki.dwFlags = unicode ? KEYEVENTF_UNICODE : 0;
    in[1].ki.dwFlags = in[0].ki.dwFlags | KEYEVENTF_KEYUP;
    SendInput(2, in, sizeof *in);
    Sleep(60);
}

/* A character as a keyboard types it: its virtual key (with Shift) when the layout has one, otherwise as Unicode
 * (VK_PACKET), like an on-screen keyboard. */
static void send_char(WCHAR c)
{
    SHORT k = VkKeyScanW(c);
    if (k == -1 || (k & 0x600) != 0) {
        send_key(0, c);
        return;
    }
    if (GetForegroundWindow() != window) {
        return;
    }
    INPUT shift = {.type = INPUT_KEYBOARD};
    shift.ki.wVk = VK_SHIFT;
    if (k & 0x100) {
        SendInput(1, &shift, sizeof shift);
    }
    send_key((WORD)(k & 0xFF), 0);
    if (k & 0x100) {
        shift.ki.dwFlags = KEYEVENTF_KEYUP;
        SendInput(1, &shift, sizeof shift);
    }
}

static DWORD WINAPI test_thread(LPVOID arg)
{
    static const WCHAR pw[] = L"Zażółć gęślą jaźń 42"; /* M14's ASCII vector is covered by the launcher's tests */
    Sleep(1000);
    if (arg == NULL) { /* game keys: map, inventory, journal, then a deleted letter and Esc */
        for (const WCHAR *p = L"mij"; *p != 0; p++) {
            send_char(*p);
        }
        send_key(VK_BACK, 0);
        send_key(VK_ESCAPE, 0);
        return 0;
    }
    send_char(L'x');
    send_key(VK_BACK, 0);
    for (const WCHAR *p = pw; *p != 0; p++) {
        send_char(*p);
    }
    Sleep(8000); /* the script checks the text on the screen meanwhile */
    send_key(VK_RETURN, 0);
    return 0;
}

void pw_test_type(int which)
{
    HANDLE t = CreateThread(NULL, 0, test_thread, which ? (LPVOID)1 : NULL, 0, NULL);
    if (t != NULL) {
        CloseHandle(t);
    }
}
