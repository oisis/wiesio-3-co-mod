/* Witcher3Coop.exe: the launcher's window (plain Win32). Everything it does is in core.c; this file only shows it. */
#include <windows.h>
#include <commdlg.h>
#include <shellapi.h>
#include <shlobj.h>

#include <stdio.h>
#include <string.h>

#include "core.h"
#include "monocypher.h"
#include "sys.h"
#include "ui.h"

#define VC_REDIST_URL "https://aka.ms/vs/17/release/vc_redist.x64.exe"

enum {
    ID_FOLDER_LABEL = 100, ID_FOLDER, ID_BROWSE, ID_LANG_LABEL, ID_LANG,
    ID_STATUS, /* S_COUNT lines: game, exe, runtime, bridge, mod, relay */
    ID_GET_WNB = ID_STATUS + S_COUNT, ID_GET_VC, ID_INSTALL, ID_UNINSTALL, ID_LOG, ID_PLAY, ID_REPORT, ID_HELP, ID_CLOSE,
    ID_RELEASES, ID_PW_LABEL, ID_PW, ID_PW_SET, ID_PW_RANDOM, ID_PW_FORGET,
};

static const char *const *T = UI_TEXT[L_EN];
static int g_lang;
static HWND g_window, g_folder, g_log, g_pw;
static HFONT g_font;
static int g_dpi = 96, g_busy, g_elevated; /* g_elevated: restarted as administrator */
static int g_cancel, g_quit;               /* g_cancel: stop the download, g_quit: then close */
static long g_relay = -1;                  /* core_relay_version, -1 while it runs */
static int g_state[S_COUNT];
static struct core_status g_st;
static int g_game_ok;

static int px(int n) { return MulDiv(n, g_dpi, 96); }

static wchar_t *wide(const char *utf8)
{
    static wchar_t buf[4][4096];
    static int slot;
    wchar_t *w = buf[slot++ & 3];
    if (MultiByteToWideChar(CP_UTF8, 0, utf8, -1, w, 4096) == 0) {
        w[0] = 0;
    }
    return w;
}

static void pump(void);

static void log_line(const char *line)
{
    for (const char *s = line; s != NULL;) { /* the edit box breaks lines at \r\n only */
        const char *nl = strchr(s, '\n');
        char part[2048];
        snprintf(part, sizeof part, "%.*s", nl ? (int)(nl - s) : (int)strlen(s), s);
        int end = GetWindowTextLengthW(g_log);
        SendMessageW(g_log, EM_SETSEL, end, end);
        SendMessageW(g_log, EM_REPLACESEL, FALSE, (LPARAM)wide(part));
        SendMessageW(g_log, EM_REPLACESEL, FALSE, (LPARAM)L"\r\n");
        s = nl ? nl + 1 : NULL;
    }
    pump();
}

static int waiting(void) /* sys_download waits: the window goes on, Close turns into Cancel and stops it */
{
    HWND close = GetDlgItem(g_window, ID_CLOSE);
    if (!g_cancel && !IsWindowEnabled(close)) {
        SetWindowTextW(close, wide(T[T_CANCEL]));
        EnableWindow(close, TRUE);
    }
    pump();
    return g_cancel;
}

static void pump(void)
{
    MSG msg; /* keep the window painted during long steps; g_busy keeps the buttons from running twice */
    while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
        if (msg.message == WM_QUIT) { /* for the main loop */
            PostQuitMessage((int)msg.wParam);
            break;
        }
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
}

static int message(const char *text, UINT type)
{
    return MessageBoxW(g_window, wide(text), wide(T[T_TITLE]), type);
}

static const char *game_dir(void)
{
    static char dir[SYS_PATH];
    wchar_t w[SYS_PATH];
    GetWindowTextW(g_folder, w, SYS_PATH);
    if (WideCharToMultiByte(CP_UTF8, 0, w, -1, dir, sizeof dir, NULL, NULL) == 0) {
        dir[0] = '\0';
    }
    return dir;
}

/* a path for the folder box: Windows' own separators */
static void set_folder(const char *dir)
{
    wchar_t *w = wide(dir);
    for (wchar_t *c = w; *c; c++) {
        if (*c == L'/') {
            *c = L'\\';
        }
    }
    SetWindowTextW(g_folder, w);
}

static void refresh(void)
{
    char text[S_COUNT][512], steam[SYS_PATH];
    const char *game = game_dir();
    g_game_ok = core_check_game(game);
    memset(&g_st, 0, sizeof g_st);
    if (g_game_ok) {
        core_status(game, &g_st);
    }
    ui_status(T, g_game_ok, g_game_ok && core_is_steam(game, steam, sizeof steam), &g_st, g_relay, g_state,
              text);
    for (int i = 0; i < S_COUNT; i++) {
        SetWindowTextW(GetDlgItem(g_window, ID_STATUS + i), wide(text[i]));
    }
    if (!g_busy) {
        EnableWindow(GetDlgItem(g_window, ID_GET_VC), g_game_ok && g_st.runtime == 0);
        EnableWindow(GetDlgItem(g_window, ID_INSTALL), g_game_ok);
        EnableWindow(GetDlgItem(g_window, ID_UNINSTALL), g_game_ok && g_st.installed[0] != '\0');
        EnableWindow(GetDlgItem(g_window, ID_PLAY), g_game_ok);
        EnableWindow(GetDlgItem(g_window, ID_REPORT), g_game_ok);
        EnableWindow(GetDlgItem(g_window, ID_PW_SET), g_game_ok);
        EnableWindow(GetDlgItem(g_window, ID_PW_RANDOM), g_game_ok);
        EnableWindow(GetDlgItem(g_window, ID_PW_FORGET), g_game_ok && g_st.session);
    }
    SetWindowTextW(GetDlgItem(g_window, ID_PW_LABEL), wide(T[g_st.session ? T_PW_LABEL_ON : T_PW_LABEL_OFF]));
    InvalidateRect(g_window, NULL, TRUE);
}

static void set_texts(void)
{
    static const struct { int id, text; } items[] = {
        {ID_FOLDER_LABEL, T_GAME_FOLDER}, {ID_BROWSE, T_BROWSE}, {ID_LANG_LABEL, T_LANGUAGE}, {ID_GET_WNB, T_GET_WNB},
        {ID_GET_VC, T_GET_VC}, {ID_INSTALL, T_INSTALL}, {ID_UNINSTALL, T_UNINSTALL}, {ID_PLAY, T_PLAY},
        {ID_REPORT, T_REPORT}, {ID_HELP, T_HELP}, {ID_CLOSE, T_CLOSE}, {ID_RELEASES, T_RELEASES},
        {ID_PW_SET, T_PW_SET}, {ID_PW_RANDOM, T_PW_RANDOM}, {ID_PW_FORGET, T_PW_FORGET},
    };
    SetWindowTextW(g_window, wide(T[T_TITLE]));
    for (size_t i = 0; i < sizeof items / sizeof *items; i++) {
        SetWindowTextW(GetDlgItem(g_window, items[i].id), wide(T[items[i].text]));
    }
    refresh();
}

/* A result the player can act on, in their language; the details are in the log box already. */
static void show_result(int r)
{
    if (g_quit) { /* the player closed the window: no more questions */
        return;
    }
    if (r == CORE_DENIED) { /* a game under Program Files: the same launcher again, elevated, on the same folder */
        if (message(T[T_ERR_DENIED], MB_YESNO | MB_ICONWARNING) == IDYES) {
            wchar_t exe[SYS_PATH], args[SYS_PATH + 32], *dir = wide(game_dir());
            size_t n = wcslen(dir);
            while (n > 0 && (dir[n - 1] == L'\\' || dir[n - 1] == L'/')) { /* \" would escape the quote */
                dir[--n] = 0;
            }
            GetModuleFileNameW(NULL, exe, SYS_PATH);
            swprintf(args, SYS_PATH + 32, L"--elevated --game \"%ls\"", dir);
            if ((INT_PTR)ShellExecuteW(g_window, L"runas", exe, args, NULL, SW_SHOWNORMAL) > 32) {
                DestroyWindow(g_window);
            }
        }
        return;
    }
    if (ui_error(r) != 0) {
        log_line(T[ui_error(r)]);
        message(T[ui_error(r)], MB_OK | MB_ICONWARNING);
    }
}

static void busy(int on)
{
    static const int ids[] = {ID_FOLDER, ID_LANG, ID_BROWSE, ID_GET_WNB, ID_GET_VC, ID_INSTALL, ID_UNINSTALL, ID_PLAY,
                              ID_REPORT, ID_RELEASES, ID_CLOSE, ID_PW, ID_PW_SET, ID_PW_RANDOM, ID_PW_FORGET};
    g_busy = on;
    g_cancel = 0;
    for (size_t i = 0; i < sizeof ids / sizeof *ids; i++) {
        EnableWindow(GetDlgItem(g_window, ids[i]), !on); /* Close comes back as Cancel while a download runs (waiting) */
    }
    SetWindowTextW(GetDlgItem(g_window, ID_CLOSE), wide(T[T_CLOSE]));
    if (!on) {
        refresh();
    }
}

static void browse(void)
{
    BROWSEINFOW bi = {0};
    bi.hwndOwner = g_window;
    bi.lpszTitle = wide(T[T_PICK]);
    bi.ulFlags = BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE;
    PIDLIST_ABSOLUTE pid = SHBrowseForFolderW(&bi);
    wchar_t path[MAX_PATH];
    if (pid != NULL && SHGetPathFromIDListW(pid, path)) {
        SetWindowTextW(g_folder, path);
        refresh();
    }
    CoTaskMemFree(pid);
}

static int pick_zip(char *out, size_t cap)
{
    wchar_t file[MAX_PATH] = L"", dir[MAX_PATH];
    char downloads[SYS_PATH];
    OPENFILENAMEW of = {0};
    of.lStructSize = sizeof of;
    of.hwndOwner = g_window;
    of.lpstrFilter = L"zip\0*.zip\0\0";
    of.lpstrFile = file;
    of.nMaxFile = MAX_PATH;
    of.lpstrTitle = wide(T[T_WNB_PICK]);
    of.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
    if (sys_downloads_dir(downloads, sizeof downloads)) {
        wcsncpy(dir, wide(downloads), MAX_PATH - 1);
        dir[MAX_PATH - 1] = 0;
        of.lpstrInitialDir = dir;
    }
    return GetOpenFileNameW(&of) && WideCharToMultiByte(CP_UTF8, 0, file, -1, out, (int)cap, NULL, NULL) > 0;
}

/* The bridge comes from Nexus Mods, which needs a login: the player downloads it, the launcher finds and checks it. */
static void get_wnb(void)
{
    char downloads[SYS_PATH] = "", zip[SYS_PATH], text[1024];
    int have = sys_downloads_dir(downloads, sizeof downloads);
    int r = have ? core_wnb_search(downloads, zip, sizeof zip) : 0;
    if (r != 1) {
        sys_open_url(core_wnb_page());
        snprintf(text, sizeof text, T[T_WNB_HOWTO], core_wnb_version());
        if (message(text, MB_OKCANCEL | MB_ICONINFORMATION) != IDOK) {
            return;
        }
        r = have ? core_wnb_search(downloads, zip, sizeof zip) : 0;
        if (r < 0) {
            snprintf(text, sizeof text, T[T_WNB_OTHER], core_wnb_version());
            message(text, MB_OK | MB_ICONWARNING);
        }
    }
    if (r != 1 && !pick_zip(zip, sizeof zip)) {
        return;
    }
    int ir = core_wnb_import(zip);
    if (ir == CORE_BAD_SHA) {
        snprintf(text, sizeof text, T[T_WNB_OTHER], core_wnb_version());
        message(text, MB_OK | MB_ICONWARNING);
    } else {
        show_result(ir);
    }
}

static void install(void)
{
    int r = core_install(game_dir(), 0);
    if (r == CORE_OK) {
        log_line(T[T_INSTALLED]);
    }
    show_result(r);
}

static void uninstall(void)
{
    if (message(T[T_CONFIRM_UNINSTALL], MB_OKCANCEL | MB_ICONQUESTION) != IDOK) {
        return;
    }
    int r = core_uninstall(game_dir(), 0);
    if (r == CORE_OK) {
        log_line(T[T_UNINSTALLED]);
    }
    show_result(r);
}

static void play(void)
{
    char text[512];
    if (g_elevated) { /* the game, its saves and Steam belong to the player, not to the administrator */
        message(T[T_PLAY_ELEVATED], MB_OK | MB_ICONINFORMATION);
        return;
    }
    refresh(); /* the folder as it is now */
    if (g_st.installed[0] == '\0') {
        message(T[T_NOT_INSTALLED], MB_OK | MB_ICONINFORMATION);
        return;
    }
    if (strcmp(g_st.installed, W3C_VERSION) != 0) {
        snprintf(text, sizeof text, T[T_OLD_INSTALLED], g_st.installed, W3C_VERSION);
        if (message(text, MB_YESNO | MB_ICONWARNING) != IDYES) {
            return;
        }
    }
    if (core_play(game_dir())) {
        log_line(T[T_STARTING]);
    } else {
        log_line(T[T_PLAY_FAIL]);
        message(T[T_PLAY_FAIL], MB_OK | MB_ICONWARNING);
    }
}

static void report(void)
{
    char path[SYS_PATH], text[SYS_PATH + 300];
    if (!core_report(game_dir(), path, sizeof path)) {
        log_line(T[T_REPORT_FAIL]);
        return;
    }
    snprintf(text, sizeof text, T[T_REPORT_DONE], path);
    log_line(text);
    sys_show_file(path);
}

/* Set takes the box's text; Random password makes a new one and shows it in the box once it is set (a write that fails,
 * as under Program Files before the elevated restart, shows no password nobody has). The copies are wiped after use. */
static void set_password(int random_pw)
{
    char pw[512] = "";
    wchar_t w[512] = L"";
    unsigned long long code;
    int r = CORE_OK;
    if (random_pw) {
        r = core_password_random(pw, sizeof pw);
    } else {
        GetWindowTextW(g_pw, w, 512);
        if (GetWindowTextLengthW(g_pw) >= 512 /* cut: the rest must not vanish unseen */
            || WideCharToMultiByte(CP_UTF8, 0, w, -1, pw, sizeof pw, NULL, NULL) == 0) {
            r = CORE_PW_LONG; /* does not fit the buffer */
        }
    }
    if (r == CORE_OK) {
        r = core_password_code(pw, &code);
    }
    if (r == CORE_OK) {
        r = core_session_set(game_dir(), code, 0);
    }
    if (r == CORE_OK && random_pw && MultiByteToWideChar(CP_UTF8, 0, pw, -1, w, 512) > 0) {
        SetWindowTextW(g_pw, w);
    }
    crypto_wipe(pw, sizeof pw);
    crypto_wipe(w, sizeof w);
    if (r == CORE_OK) {
        log_line(T[T_PW_DONE]);
        if (random_pw) {
            log_line(T[T_PW_NEW]);
        }
    }
    show_result(r);
}

static void forget_password(void)
{
    int r = core_session_forget(game_dir(), 0);
    if (r == CORE_OK) {
        SetWindowTextW(g_pw, L""); /* the password is no longer in use: nothing left on screen */
        log_line(T[T_PW_FORGOTTEN]);
    }
    show_result(r);
}

static void command(int id)
{
    if (g_busy) {
        if (id == ID_CLOSE) { /* Cancel: taken, once */
            g_cancel = 1;
            EnableWindow(GetDlgItem(g_window, ID_CLOSE), FALSE);
        }
        return;
    }
    switch (id) {
    case ID_BROWSE: browse(); return;
    case ID_HELP: message(T[T_HELP_TEXT], MB_OK | MB_ICONINFORMATION); return;
    case ID_CLOSE: DestroyWindow(g_window); return;
    case ID_RELEASES: sys_open_url(CORE_RELEASES_URL); return;
    case ID_GET_VC:
        sys_open_url(VC_REDIST_URL);
        message(T[T_VC_HOWTO], MB_OK | MB_ICONINFORMATION);
        refresh();
        return;
    }
    busy(1);
    switch (id) {
    case ID_GET_WNB: get_wnb(); break;
    case ID_INSTALL: install(); break;
    case ID_UNINSTALL: uninstall(); break;
    case ID_PLAY: play(); break;
    case ID_REPORT: report(); break;
    case ID_PW_SET: set_password(0); break;
    case ID_PW_RANDOM: set_password(1); break;
    case ID_PW_FORGET: forget_password(); break;
    }
    if (IsWindow(g_window)) {
        busy(0);
    }
    if (g_quit && IsWindow(g_window)) { /* closed while busy */
        DestroyWindow(g_window);
    }
}

static HWND child(const wchar_t *cls, DWORD style, int id, int x, int y, int w, int h)
{
    HWND c = CreateWindowExW(wcscmp(cls, L"EDIT") == 0 ? WS_EX_CLIENTEDGE : 0, cls, L"", WS_CHILD | WS_VISIBLE | style,
                             px(x), px(y), px(w), px(h), g_window, (HMENU)(INT_PTR)id, GetModuleHandleW(NULL), NULL);
    SendMessageW(c, WM_SETFONT, (WPARAM)g_font, TRUE);
    return c;
}

/* 760 x 600 at 96 dpi: folder row, six status lines, action buttons, the password row, the log, the bottom row */
static void create_children(void)
{
    const int m = 12, w = 736;
    child(L"STATIC", 0, ID_FOLDER_LABEL, m, 12, w - 220, 20);
    child(L"STATIC", SS_RIGHT, ID_LANG_LABEL, m + w - 212, 12, 70, 20);
    HWND lang = child(L"COMBOBOX", CBS_DROPDOWNLIST | WS_VSCROLL | WS_TABSTOP, ID_LANG, m + w - 132, 8, 132, 200);
    for (int i = 0; i < LANG_COUNT; i++) {
        SendMessageW(lang, CB_ADDSTRING, 0, (LPARAM)wide(LANG_NAME[i]));
    }
    SendMessageW(lang, CB_SETCURSEL, g_lang, 0);
    g_folder = child(L"EDIT", ES_AUTOHSCROLL | WS_TABSTOP, ID_FOLDER, m, 36, w - 110, 26);
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_BROWSE, m + w - 100, 35, 100, 28);
    for (int i = 0; i < S_COUNT; i++) {
        child(L"STATIC", SS_LEFTNOWORDWRAP | SS_NOPREFIX | SS_ENDELLIPSIS, ID_STATUS + i, m, 76 + i * 22, w, 20);
    }
    const int bw = (w - 3 * 8) / 4;
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_GET_WNB, m, 214, bw, 32);
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_GET_VC, m + (bw + 8), 214, bw, 32);
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_INSTALL, m + 2 * (bw + 8), 214, bw, 32);
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_UNINSTALL, m + 3 * (bw + 8), 214, bw, 32);
    child(L"STATIC", SS_LEFTNOWORDWRAP | SS_NOPREFIX | SS_ENDELLIPSIS, ID_PW_LABEL, m, 256, w, 20);
    g_pw = child(L"EDIT", ES_AUTOHSCROLL | WS_TABSTOP, ID_PW, m, 280, w - 340, 26);
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_PW_SET, m + w - 332, 279, 80, 28);
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_PW_RANDOM, m + w - 244, 279, 150, 28);
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_PW_FORGET, m + w - 86, 279, 86, 28);
    g_log = child(L"EDIT", ES_MULTILINE | ES_READONLY | ES_AUTOVSCROLL | WS_VSCROLL, ID_LOG, m, 318, w, 218);
    SendMessageW(g_log, EM_SETLIMITTEXT, 0, 0); /* past the default 30000 characters */
    child(L"BUTTON", BS_DEFPUSHBUTTON | WS_TABSTOP, ID_PLAY, m, 548, 220, 40);
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_REPORT, m + 236, 554, 140, 30);
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_HELP, m + 384, 554, 90, 30);
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_RELEASES, m + 482, 554, 136, 30); /* up to m + 618, Close at 626 */
    child(L"BUTTON", BS_PUSHBUTTON | WS_TABSTOP, ID_CLOSE, m + w - 110, 554, 110, 30);
}

static LRESULT CALLBACK proc(HWND w, UINT msg, WPARAM wp, LPARAM lp)
{
    switch (msg) {
    case WM_COMMAND:
        if (LOWORD(wp) == ID_LANG && HIWORD(wp) == CBN_SELCHANGE) {
            int l = (int)SendMessageW(GetDlgItem(w, ID_LANG), CB_GETCURSEL, 0, 0);
            if (l >= 0 && l < LANG_COUNT && !g_busy) {
                g_lang = l;
                T = UI_TEXT[l];
                set_texts();
            }
        } else if (LOWORD(wp) == ID_FOLDER && HIWORD(wp) == EN_CHANGE && !g_busy) { /* typed or pasted too */
            refresh();
        } else if (HIWORD(wp) == BN_CLICKED) {
            command(LOWORD(wp));
        }
        return 0;
    case WM_ACTIVATEAPP: /* back from the browser or the VC++ installer */
        if (wp && !g_busy && g_folder != NULL) {
            refresh();
        }
        return 0;
    case WM_CTLCOLORSTATIC: {
        int id = GetDlgCtrlID((HWND)lp) - ID_STATUS;
        LRESULT brush = DefWindowProcW(w, msg, wp, lp);
        if (id >= 0 && id < S_COUNT && g_state[id] != NEUTRAL) {
            SetTextColor((HDC)wp, g_state[id] == GOOD ? RGB(0, 120, 0) : RGB(190, 0, 0));
        }
        return brush;
    }
    case WM_CLOSE:
        if (!g_busy) {
            DestroyWindow(w);
        } else { /* cancel the download, close once the step has ended */
            g_cancel = g_quit = 1;
        }
        return 0;
    case WM_APP: /* relay_thread is done */
        g_relay = (long)wp;
        if (!g_busy) {
            refresh();
        }
        return 0;
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(w, msg, wp, lp);
}

static DWORD WINAPI relay_thread(void *game)
{
    PostMessageW(g_window, WM_APP, (WPARAM)core_relay_version(game), 0);
    return 0;
}

int WINAPI WinMain(HINSTANCE inst, HINSTANCE prev, LPSTR cmd, int show)
{
    (void)prev, (void)cmd;
    sys_init();
    sys_set_wait(waiting);
    CoInitializeEx(NULL, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    g_lang = PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_POLISH ? L_PL : L_EN;
    T = UI_TEXT[g_lang];

    /* the release folder is the one this exe is in; --elevated --game <dir> come from the elevated restart */
    wchar_t exe[SYS_PATH];
    char app[SYS_PATH] = ".", game[SYS_PATH] = "";
    DWORD len = GetModuleFileNameW(NULL, exe, SYS_PATH);
    wchar_t *slash = len > 0 && len < SYS_PATH ? wcsrchr(exe, L'\\') : NULL;
    if (slash != NULL) {
        *slash = 0;
        if (WideCharToMultiByte(CP_UTF8, 0, exe, -1, app, sizeof app, NULL, NULL) == 0) {
            snprintf(app, sizeof app, ".");
        }
    }
    int argc;
    wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    for (int i = 1; argv != NULL && i < argc; i++) {
        if (i + 1 < argc && wcscmp(argv[i], L"--game") == 0) {
            WideCharToMultiByte(CP_UTF8, 0, argv[i + 1], -1, game, sizeof game, NULL, NULL);
        }
        g_elevated |= wcscmp(argv[i], L"--elevated") == 0;
    }
    LocalFree(argv);
    core_init(app, NULL, NULL, log_line);

    HDC screen = GetDC(NULL);
    g_dpi = GetDeviceCaps(screen, LOGPIXELSY);
    ReleaseDC(NULL, screen);
    NONCLIENTMETRICSW ncm = {0};
    ncm.cbSize = sizeof ncm;
    SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof ncm, &ncm, 0); /* Segoe UI at the system's size */
    g_font = CreateFontIndirectW(&ncm.lfMessageFont);

    WNDCLASSW wc = {0};
    wc.lpfnWndProc = proc;
    wc.hInstance = inst;
    wc.hCursor = LoadCursor(NULL, IDC_ARROW);
    wc.hIcon = LoadIcon(NULL, IDI_APPLICATION);
    wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
    wc.lpszClassName = L"Witcher3Coop";
    RegisterClassW(&wc);
    DWORD style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX;
    RECT r = {0, 0, px(760), px(600)};
    AdjustWindowRect(&r, style, FALSE);
    g_window = CreateWindowW(wc.lpszClassName, L"", style, CW_USEDEFAULT, CW_USEDEFAULT, r.right - r.left,
                             r.bottom - r.top, NULL, NULL, inst, NULL);
    create_children();
    if (game[0] != '\0' || core_find_game(game, sizeof game)) {
        set_folder(game);
    }
    set_texts();
    static char probe_game[SYS_PATH]; /* the relay of this folder's ini, asked once, off the window's thread */
    snprintf(probe_game, sizeof probe_game, "%s", game_dir());
    HANDLE probe = CreateThread(NULL, 0, relay_thread, probe_game, 0, NULL);
    if (probe != NULL) {
        CloseHandle(probe);
    } else {
        g_relay = 0;
    }
    ShowWindow(g_window, show);
    UpdateWindow(g_window);
    char p[SYS_PATH];
    snprintf(p, sizeof p, "%s/out/witcher3-coop.asi", app);
    if (!sys_exists(p)) { /* started from inside the zip, or from a folder without the rest of the release */
        message(T[T_ERR_FILES], MB_OK | MB_ICONWARNING);
    }

    MSG msg;
    while (GetMessageW(&msg, NULL, 0, 0) > 0) {
        if (!IsDialogMessageW(g_window, &msg)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    return 0;
}
