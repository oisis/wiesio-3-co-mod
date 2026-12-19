/* Witcher3Coop: the launcher's window on Linux and the Steam Deck (GTK 3). The twin of win.c: everything it does is in
 * core.c, what it shows is in ui.h. */
#define _DEFAULT_SOURCE
#include <gtk/gtk.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "core.h"
#include "monocypher.h"
#include "sys.h"
#include "ui.h"

enum { B_GET_WNB, B_GET_VC, B_INSTALL, B_UNINSTALL, B_PLAY, B_REPORT, B_HELP, B_RELEASES, B_CLOSE, B_PW_SET, B_PW_RANDOM, B_PW_FORGET,
       B_COUNT };

static const char *const *T = UI_TEXT[L_EN];
static long g_relay = -1; /* core_relay_version, -1 while it runs */
static int g_lang, g_busy, g_game_ok, g_cancel, g_quit; /* g_cancel: stop the download, g_quit: then close */
static GtkWidget *g_window, *g_folder, *g_browse, *g_lang_box, *g_folder_label, *g_lang_label, *g_logbox, *g_pw, *g_pw_label;
static GtkWidget *g_status[S_COUNT], *g_button[B_COUNT];
static struct core_status g_st;

/* The texts name Windows paths (bin\x64_dx12\witcher3.exe); here they are shown with / */
static const char *tr(int id)
{
    static char buf[4][4096];
    static int slot;
    char *b = buf[slot++ & 3];
    snprintf(b, sizeof buf[0], "%s", T[id]);
    for (char *c = b; *c; c++) {
        if (*c == '\\') {
            *c = '/';
        }
    }
    return b;
}

static void pump(void)
{
    while (gtk_events_pending()) {
        gtk_main_iteration();
    }
}

static int waiting(void) /* sys_download waits: the window goes on, Close turns into Cancel and stops it */
{
    if (!g_cancel && !gtk_widget_get_sensitive(g_button[B_CLOSE])) {
        gtk_button_set_label(GTK_BUTTON(g_button[B_CLOSE]), T[T_CANCEL]);
        gtk_widget_set_sensitive(g_button[B_CLOSE], TRUE);
    }
    pump();
    return g_cancel;
}

static void log_line(const char *line)
{
    GtkTextBuffer *b = gtk_text_view_get_buffer(GTK_TEXT_VIEW(g_logbox));
    GtkTextIter end;
    char *valid = g_utf8_make_valid(line, -1); /* a path in a legacy encoding; GTK takes UTF-8 only */
    gtk_text_buffer_get_end_iter(b, &end);
    gtk_text_buffer_insert(b, &end, valid, -1);
    g_free(valid);
    gtk_text_buffer_get_end_iter(b, &end);
    gtk_text_buffer_insert(b, &end, "\n", 1);
    GtkTextMark *last = gtk_text_buffer_get_mark(b, "last"); /* the insert mark moves where the player clicks */
    if (last == NULL) {
        last = gtk_text_buffer_create_mark(b, "last", &end, FALSE);
    }
    gtk_text_view_scroll_mark_onscreen(GTK_TEXT_VIEW(g_logbox), last);
    pump(); /* keep the window painted during long steps; g_busy keeps the buttons from running twice */
}

/* kind: GTK_MESSAGE_INFO / WARNING / QUESTION; buttons: GTK_BUTTONS_OK / OK_CANCEL / YES_NO. Returns the response. */
static int message(const char *text, GtkMessageType kind, GtkButtonsType buttons)
{
    GtkWidget *d = gtk_message_dialog_new(GTK_WINDOW(g_window), GTK_DIALOG_MODAL, kind, buttons, "%s", text);
    gtk_window_set_title(GTK_WINDOW(d), T[T_TITLE]);
    int r = gtk_dialog_run(GTK_DIALOG(d));
    gtk_widget_destroy(d);
    return r;
}

static const char *game_dir(void) { return gtk_entry_get_text(GTK_ENTRY(g_folder)); }

static void refresh(void)
{
    static const char *const color[] = {[NEUTRAL] = NULL, [GOOD] = "#007800", [BAD] = "#be0000"};
    char text[S_COUNT][512], steam[SYS_PATH];
    int state[S_COUNT];
    const char *game = game_dir();
    g_game_ok = core_check_game(game);
    memset(&g_st, 0, sizeof g_st);
    if (g_game_ok) {
        core_status(game, &g_st);
    }
    int is_steam = g_game_ok && core_is_steam(game, steam, sizeof steam);
    ui_status(T, g_game_ok, is_steam, &g_st, g_relay, state, text);
    for (int i = 0; i < S_COUNT; i++) {
        for (char *c = text[i]; *c; c++) {
            *c = *c == '\\' ? '/' : *c;
        }
        char *valid = g_utf8_make_valid(text[i], -1), *escaped = g_markup_escape_text(valid, -1), *markup;
        g_free(valid);
        markup = color[state[i]] ? g_strdup_printf("<span foreground=\"%s\">%s</span>", color[state[i]], escaped)
                                 : g_strdup(escaped);
        gtk_label_set_markup(GTK_LABEL(g_status[i]), markup);
        g_free(markup);
        g_free(escaped);
    }
    if (!g_busy) {
        gtk_widget_set_sensitive(g_button[B_GET_VC], g_game_ok && g_st.runtime == 0);
        gtk_widget_set_sensitive(g_button[B_INSTALL], g_game_ok);
        gtk_widget_set_sensitive(g_button[B_UNINSTALL], g_game_ok && g_st.installed[0] != '\0');
        gtk_widget_set_sensitive(g_button[B_PLAY], is_steam); /* Heroic and Lutris start their own copies */
        gtk_widget_set_sensitive(g_button[B_REPORT], g_game_ok);
        gtk_widget_set_sensitive(g_button[B_PW_SET], g_game_ok);
        gtk_widget_set_sensitive(g_button[B_PW_RANDOM], g_game_ok);
        gtk_widget_set_sensitive(g_button[B_PW_FORGET], g_game_ok && g_st.session);
    }
    gtk_label_set_text(GTK_LABEL(g_pw_label), T[g_st.session ? T_PW_LABEL_ON : T_PW_LABEL_OFF]);
}

static void set_texts(void)
{
    static const int text[B_COUNT] = {T_GET_WNB, T_GET_VC, T_INSTALL, T_UNINSTALL, T_PLAY, T_REPORT, T_HELP,
                                      T_RELEASES, T_CLOSE, T_PW_SET, T_PW_RANDOM, T_PW_FORGET};
    gtk_window_set_title(GTK_WINDOW(g_window), T[T_TITLE]);
    gtk_label_set_text(GTK_LABEL(g_folder_label), tr(T_GAME_FOLDER));
    gtk_label_set_text(GTK_LABEL(g_lang_label), T[T_LANGUAGE]);
    gtk_button_set_label(GTK_BUTTON(g_browse), T[T_BROWSE]);
    for (int i = 0; i < B_COUNT; i++) {
        gtk_button_set_label(GTK_BUTTON(g_button[i]), T[text[i]]);
    }
    refresh();
}

static void show_result(int r)
{
    if (g_quit) { /* the player closed the window: no more questions */
        return;
    }
    int text = r == CORE_DENIED ? T_ERR_DENIED_LINUX : ui_error(r);
    if (text != 0) {
        log_line(tr(text));
        message(tr(text), GTK_MESSAGE_WARNING, GTK_BUTTONS_OK);
    }
}

static void busy(int on)
{
    GtkWidget *const others[] = {g_folder, g_browse, g_lang_box, g_pw};
    g_busy = on;
    g_cancel = 0;
    for (int i = 0; i < B_COUNT; i++) {
        gtk_widget_set_sensitive(g_button[i], !on); /* Close comes back as Cancel while a download runs (waiting) */
    }
    gtk_button_set_label(GTK_BUTTON(g_button[B_CLOSE]), T[T_CLOSE]);
    for (size_t i = 0; i < sizeof others / sizeof *others; i++) {
        gtk_widget_set_sensitive(others[i], !on);
    }
    if (!on) {
        refresh();
    }
}

/* a folder or a zip file through GTK's own chooser; 1 and the path in out when one was chosen */
static int choose(GtkFileChooserAction action, const char *title, const char *start, char *out, size_t cap)
{
    GtkWidget *d = gtk_file_chooser_dialog_new(title, GTK_WINDOW(g_window), action, T[T_CLOSE], GTK_RESPONSE_CANCEL,
                                               "OK", GTK_RESPONSE_ACCEPT, NULL);
    if (action == GTK_FILE_CHOOSER_ACTION_OPEN) {
        GtkFileFilter *zip = gtk_file_filter_new();
        gtk_file_filter_set_name(zip, "zip");
        gtk_file_filter_add_pattern(zip, "*.zip");
        gtk_file_filter_add_pattern(zip, "*.ZIP");
        gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(d), zip);
    }
    if (start != NULL && start[0] != '\0') {
        gtk_file_chooser_set_current_folder(GTK_FILE_CHOOSER(d), start);
    }
    int chosen = 0;
    if (gtk_dialog_run(GTK_DIALOG(d)) == GTK_RESPONSE_ACCEPT) {
        char *f = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(d));
        chosen = f != NULL && snprintf(out, cap, "%s", f) < (int)cap;
        g_free(f);
    }
    gtk_widget_destroy(d);
    return chosen;
}

static void browse(void)
{
    char dir[SYS_PATH];
    if (choose(GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER, tr(T_PICK), game_dir(), dir, sizeof dir)) {
        gtk_entry_set_text(GTK_ENTRY(g_folder), dir); /* "changed" refreshes */
    }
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
        if (message(text, GTK_MESSAGE_INFO, GTK_BUTTONS_OK_CANCEL) != GTK_RESPONSE_OK) {
            return;
        }
        have = sys_downloads_dir(downloads, sizeof downloads); /* the browser may have just made it */
        r = have ? core_wnb_search(downloads, zip, sizeof zip) : 0;
        if (r < 0) {
            snprintf(text, sizeof text, T[T_WNB_OTHER], core_wnb_version());
            message(text, GTK_MESSAGE_WARNING, GTK_BUTTONS_OK);
        }
    }
    if (r != 1 && !choose(GTK_FILE_CHOOSER_ACTION_OPEN, T[T_WNB_PICK], have ? downloads : NULL, zip, sizeof zip)) {
        return;
    }
    int ir = core_wnb_import(zip);
    if (ir == CORE_BAD_SHA) {
        snprintf(text, sizeof text, T[T_WNB_OTHER], core_wnb_version());
        message(text, GTK_MESSAGE_WARNING, GTK_BUTTONS_OK);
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
    if (message(T[T_CONFIRM_UNINSTALL], GTK_MESSAGE_QUESTION, GTK_BUTTONS_OK_CANCEL) != GTK_RESPONSE_OK) {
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
    refresh(); /* the folder as it is now */
    if (g_st.installed[0] == '\0') {
        message(T[T_NOT_INSTALLED], GTK_MESSAGE_INFO, GTK_BUTTONS_OK);
        return;
    }
    if (strcmp(g_st.installed, W3C_VERSION) != 0) {
        snprintf(text, sizeof text, T[T_OLD_INSTALLED], g_st.installed, W3C_VERSION);
        if (message(text, GTK_MESSAGE_WARNING, GTK_BUTTONS_YES_NO) != GTK_RESPONSE_YES) {
            return;
        }
    }
    if (core_play(game_dir())) {
        log_line(T[T_STARTING]);
    } else {
        log_line(T[T_PLAY_FAIL]);
        message(T[T_PLAY_FAIL], GTK_MESSAGE_WARNING, GTK_BUTTONS_OK);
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

/* Set takes the box's text; Random password makes a new one and shows it in the box once it is set (a failed write
 * shows no password nobody has). The copy is wiped after use. */
static void set_password(int random_pw)
{
    char pw[512] = "";
    unsigned long long code;
    int r = CORE_OK;
    if (random_pw) {
        r = core_password_random(pw, sizeof pw);
    } else if (snprintf(pw, sizeof pw, "%s", gtk_entry_get_text(GTK_ENTRY(g_pw))) >= (int)sizeof pw) {
        r = CORE_PW_LONG; /* does not fit the buffer */
    }
    if (r == CORE_OK) {
        r = core_password_code(pw, &code);
    }
    if (r == CORE_OK) {
        r = core_session_set(game_dir(), code, 0);
    }
    if (r == CORE_OK && random_pw) {
        gtk_entry_set_text(GTK_ENTRY(g_pw), pw);
    }
    crypto_wipe(pw, sizeof pw);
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
        gtk_entry_set_text(GTK_ENTRY(g_pw), ""); /* the password is no longer in use: nothing left on screen */
        log_line(T[T_PW_FORGOTTEN]);
    }
    show_result(r);
}

static void clicked(GtkWidget *w, gpointer id)
{
    (void)w;
    if (g_busy) {
        if (GPOINTER_TO_INT(id) == B_CLOSE) { /* Cancel: taken, once */
            g_cancel = 1;
            gtk_widget_set_sensitive(g_button[B_CLOSE], FALSE);
        }
        return;
    }
    switch (GPOINTER_TO_INT(id)) {
    case B_HELP: message(T[T_HELP_TEXT_LINUX], GTK_MESSAGE_INFO, GTK_BUTTONS_OK); return;
    case B_CLOSE: gtk_widget_destroy(g_window); return;
    case B_RELEASES: sys_open_url(CORE_RELEASES_URL); return;
    case B_GET_VC: message(T[T_VC_HOWTO_PROTON], GTK_MESSAGE_INFO, GTK_BUTTONS_OK); refresh(); return;
    }
    busy(1);
    switch (GPOINTER_TO_INT(id)) {
    case B_GET_WNB: get_wnb(); break;
    case B_INSTALL: install(); break;
    case B_UNINSTALL: uninstall(); break;
    case B_PLAY: play(); break;
    case B_REPORT: report(); break;
    case B_PW_SET: set_password(0); break;
    case B_PW_RANDOM: set_password(1); break;
    case B_PW_FORGET: forget_password(); break;
    }
    busy(0);
    if (g_quit) { /* closed while busy */
        gtk_widget_destroy(g_window);
    }
}

static void on_browse(GtkWidget *w, gpointer data) { (void)w, (void)data, g_busy ? (void)0 : browse(); }

static void on_folder(GtkEditable *e, gpointer data)
{
    (void)e, (void)data;
    if (!g_busy) { /* typed or pasted too */
        refresh();
    }
}

static void on_lang(GtkComboBox *c, gpointer data)
{
    (void)data;
    int l = gtk_combo_box_get_active(c);
    if (l >= 0 && l < LANG_COUNT && !g_busy) {
        g_lang = l;
        T = UI_TEXT[l];
        set_texts();
    }
}

static gboolean on_focus(GtkWidget *w, GdkEvent *e, gpointer data) /* back from the browser or the file manager */
{
    (void)w, (void)e, (void)data;
    if (!g_busy) {
        refresh();
    }
    return FALSE;
}

static gboolean on_delete(GtkWidget *w, GdkEvent *e, gpointer data)
{
    (void)w, (void)e, (void)data;
    if (g_busy) { /* cancel the download, close once the step has ended */
        g_cancel = g_quit = 1;
    }
    return g_busy;
}

static GtkWidget *button(int id)
{
    g_button[id] = gtk_button_new_with_label("");
    g_signal_connect(g_button[id], "clicked", G_CALLBACK(clicked), GINT_TO_POINTER(id));
    return g_button[id];
}

/* folder row, six status lines, action buttons, the password row, the log, the bottom row: win.c's layout */
static void create_window(void)
{
    g_window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_default_size(GTK_WINDOW(g_window), 760, 620);
    g_signal_connect(g_window, "destroy", G_CALLBACK(gtk_main_quit), NULL);
    g_signal_connect(g_window, "delete-event", G_CALLBACK(on_delete), NULL);
    g_signal_connect(g_window, "focus-in-event", G_CALLBACK(on_focus), NULL);
    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 8);
    gtk_container_set_border_width(GTK_CONTAINER(box), 12);
    gtk_container_add(GTK_CONTAINER(g_window), box);

    GtkWidget *row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    g_folder_label = gtk_label_new("");
    gtk_label_set_xalign(GTK_LABEL(g_folder_label), 0);
    gtk_box_pack_start(GTK_BOX(row), g_folder_label, TRUE, TRUE, 0);
    g_lang_label = gtk_label_new("");
    gtk_box_pack_start(GTK_BOX(row), g_lang_label, FALSE, FALSE, 0);
    g_lang_box = gtk_combo_box_text_new();
    for (int i = 0; i < LANG_COUNT; i++) {
        gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(g_lang_box), LANG_NAME[i]);
    }
    gtk_combo_box_set_active(GTK_COMBO_BOX(g_lang_box), g_lang);
    g_signal_connect(g_lang_box, "changed", G_CALLBACK(on_lang), NULL);
    gtk_box_pack_start(GTK_BOX(row), g_lang_box, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(box), row, FALSE, FALSE, 0);

    row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    g_folder = gtk_entry_new();
    g_signal_connect(g_folder, "changed", G_CALLBACK(on_folder), NULL);
    gtk_box_pack_start(GTK_BOX(row), g_folder, TRUE, TRUE, 0);
    g_browse = gtk_button_new_with_label("");
    g_signal_connect(g_browse, "clicked", G_CALLBACK(on_browse), NULL);
    gtk_box_pack_start(GTK_BOX(row), g_browse, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(box), row, FALSE, FALSE, 0);

    for (int i = 0; i < S_COUNT; i++) {
        g_status[i] = gtk_label_new("");
        gtk_label_set_xalign(GTK_LABEL(g_status[i]), 0);
        gtk_label_set_ellipsize(GTK_LABEL(g_status[i]), PANGO_ELLIPSIZE_END);
        gtk_box_pack_start(GTK_BOX(box), g_status[i], FALSE, FALSE, 0);
    }

    row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    for (int id = B_GET_WNB; id <= B_UNINSTALL; id++) {
        gtk_box_pack_start(GTK_BOX(row), button(id), TRUE, TRUE, 0);
    }
    gtk_box_pack_start(GTK_BOX(box), row, FALSE, FALSE, 4);

    g_pw_label = gtk_label_new("");
    gtk_label_set_xalign(GTK_LABEL(g_pw_label), 0);
    gtk_box_pack_start(GTK_BOX(box), g_pw_label, FALSE, FALSE, 0);
    row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    g_pw = gtk_entry_new();
    gtk_box_pack_start(GTK_BOX(row), g_pw, TRUE, TRUE, 0);
    for (int id = B_PW_SET; id <= B_PW_FORGET; id++) {
        gtk_box_pack_start(GTK_BOX(row), button(id), FALSE, FALSE, 0);
    }
    gtk_box_pack_start(GTK_BOX(box), row, FALSE, FALSE, 0);

    g_logbox = gtk_text_view_new();
    gtk_text_view_set_editable(GTK_TEXT_VIEW(g_logbox), FALSE);
    gtk_text_view_set_cursor_visible(GTK_TEXT_VIEW(g_logbox), FALSE);
    gtk_text_view_set_wrap_mode(GTK_TEXT_VIEW(g_logbox), GTK_WRAP_WORD_CHAR);
    GtkWidget *scroll = gtk_scrolled_window_new(NULL, NULL);
    gtk_container_add(GTK_CONTAINER(scroll), g_logbox);
    gtk_box_pack_start(GTK_BOX(box), scroll, TRUE, TRUE, 0);

    row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    gtk_box_pack_start(GTK_BOX(row), button(B_PLAY), FALSE, FALSE, 0);
    gtk_widget_set_size_request(g_button[B_PLAY], 220, 40);
    gtk_style_context_add_class(gtk_widget_get_style_context(g_button[B_PLAY]), "suggested-action");
    gtk_box_pack_start(GTK_BOX(row), button(B_REPORT), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(row), button(B_HELP), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(row), button(B_RELEASES), FALSE, FALSE, 0);
    gtk_box_pack_end(GTK_BOX(row), button(B_CLOSE), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(box), row, FALSE, FALSE, 0);
}

static gboolean on_relay(gpointer v) /* relay_thread is done; on the window's thread */
{
    g_relay = (long)(uintptr_t)v;
    if (!g_busy) {
        refresh();
    }
    return G_SOURCE_REMOVE;
}

static gpointer relay_thread(gpointer game)
{
    g_idle_add(on_relay, (gpointer)(uintptr_t)core_relay_version(game));
    return NULL;
}

int main(int argc, char **argv)
{
    gtk_init(&argc, &argv);
    sys_init();
    sys_set_wait(waiting);
    const char *lang = getenv("LC_ALL") && getenv("LC_ALL")[0] ? getenv("LC_ALL")
                       : getenv("LC_MESSAGES") && getenv("LC_MESSAGES")[0] ? getenv("LC_MESSAGES")
                                                                             : getenv("LANG");
    g_lang = lang != NULL && strncmp(lang, "pl", 2) == 0 ? L_PL : L_EN;
    T = UI_TEXT[g_lang];

    /* the release folder is the one this program is in */
    char app[SYS_PATH] = ".", game[SYS_PATH] = "", p[SYS_PATH];
    ssize_t n = readlink("/proc/self/exe", app, sizeof app - 1);
    app[n > 0 ? n : 1] = '\0';
    char *slash = n > 0 ? strrchr(app, '/') : NULL;
    if (slash != NULL && slash > app) {
        *slash = '\0';
    }
    core_init(app, NULL, NULL, log_line);

    create_window();
    if (core_find_game(game, sizeof game)) {
        gtk_entry_set_text(GTK_ENTRY(g_folder), game);
    }
    set_texts();
    static char probe_game[SYS_PATH]; /* the relay of this folder's ini, asked once, off the window's thread */
    snprintf(probe_game, sizeof probe_game, "%s", game_dir());
    g_thread_unref(g_thread_new("relay", relay_thread, probe_game));
    gtk_widget_show_all(g_window);
    snprintf(p, sizeof p, "%s/out/witcher3-coop.asi", app);
    if (!sys_exists(p)) { /* started from inside the zip, or from a folder without the rest of the release */
        message(T[T_ERR_FILES], GTK_MESSAGE_WARNING, GTK_BUTTONS_OK);
    }
    gtk_main();
    return 0;
}
