/* Window texts: one table, one column per language, UTF-8. English is the default; a Polish Windows starts in Polish.
 * A new language: one enum entry before LANG_COUNT, its code and name, and its column (the compiler counts the rows). */
#ifndef UI_H
#define UI_H

#include <stdio.h>
#include <string.h>

#include "core.h"

enum { L_EN, L_PL, LANG_COUNT };
static const char *const LANG_NAME[LANG_COUNT] = {"English", "Polski"};

enum {
    T_TITLE, T_LANGUAGE, T_GAME_FOLDER, T_BROWSE, T_PICK,
    T_GAME_STEAM, T_GAME_OTHER, T_GAME_NONE, T_EXE_OK, T_EXE_BAD, T_RT_OK, T_RT_BAD,
    T_WNB_OK, T_WNB_MISSING, T_WNB_WRONG, T_MOD_OK, T_MOD_OLD, T_MOD_NONE, T_MOD_DISABLED,
    T_GET_WNB, T_GET_VC, T_INSTALL, T_UNINSTALL, T_PLAY, T_REPORT, T_HELP, T_CLOSE,
    T_WNB_HOWTO, T_WNB_PICK, T_WNB_OTHER, T_VC_HOWTO,
    T_INSTALLED, T_UNINSTALLED, T_CONFIRM_UNINSTALL, T_NOT_INSTALLED, T_OLD_INSTALLED, T_STARTING, T_PLAY_FAIL,
    T_PLAY_ELEVATED,
    T_REPORT_DONE, T_REPORT_FAIL,
    T_ERR_FAIL, T_ERR_DENIED, T_ERR_RUNNING, T_ERR_RUNTIME, T_ERR_WNB, T_ERR_SHA, T_ERR_DOWNLOAD, T_ERR_FILES,
    T_ERR_GAME,
    T_HELP_TEXT,
    T_RT_NONE, T_MOD_NO_OVERRIDE, T_VC_HOWTO_PROTON, T_ERR_DENIED_LINUX, T_HELP_TEXT_LINUX, T_CANCEL,
    T_RELAY_CHECK, T_RELAY_SAME, T_RELAY_NEWER, T_RELAY_OLDER, T_RELAY_NONE, T_RELEASES,
    T_PW_LABEL_OFF, T_PW_LABEL_ON, T_PW_SET, T_PW_RANDOM, T_PW_FORGET, T_PW_DONE, T_PW_NEW, T_PW_FORGOTTEN,
    T_ERR_PW_SHORT, T_ERR_PW_LONG, T_COUNT
};

static const char *const UI_TEXT[LANG_COUNT][T_COUNT] = {
    [L_EN] = {
        [T_TITLE] = "Witcher 3 Co-op " W3C_VERSION,
        [T_LANGUAGE] = "Language",
        [T_GAME_FOLDER] = "Game folder (the one with bin\\x64_dx12\\witcher3.exe):",
        [T_BROWSE] = "Browse...",
        [T_PICK] = "Choose The Witcher 3 folder (the one with bin\\x64_dx12\\witcher3.exe)",
        [T_GAME_STEAM] = "The Witcher 3 found (Steam).",
        [T_GAME_OTHER] = "The Witcher 3 found.",
        [T_GAME_NONE] = "The Witcher 3 was not found here. Choose its folder with Browse.",
        [T_EXE_OK] = "Game version supported.",
        [T_EXE_BAD] = "Game version not supported: the mod would switch itself off. Update the game or the mod.",
        [T_RT_OK] = "VC++ runtime %d.%d installed.",
        [T_RT_BAD] = "VC++ runtime missing or too old (14.40 or newer needed): press \"Get VC++ runtime\".",
        [T_WNB_OK] = "WitcherNativeBridge %s ready.",
        [T_WNB_MISSING] = "WitcherNativeBridge %s missing: press \"Get WitcherNativeBridge\".",
        [T_WNB_WRONG] = "The WitcherNativeBridge file in the vendor folder is not version %s: press \"Get "
                        "WitcherNativeBridge\".",
        [T_MOD_OK] = "Mod %s installed. Press Play.",
        [T_MOD_OLD] = "Mod %s installed, this release is %s: press Install / Update.",
        [T_MOD_NONE] = "Mod not installed: press Install / Update.",
        [T_MOD_DISABLED] = "The game switched the mod off: delete [modWitcher3Coop] from Documents\\The Witcher "
                           "3\\mods.settings.",
        [T_GET_WNB] = "Get WitcherNativeBridge",
        [T_GET_VC] = "Get VC++ runtime",
        [T_INSTALL] = "Install / Update",
        [T_UNINSTALL] = "Uninstall",
        [T_PLAY] = "Play",
        [T_REPORT] = "Report a problem",
        [T_HELP] = "Help",
        [T_CLOSE] = "Close",
        [T_CANCEL] = "Cancel",
        [T_RELAY_CHECK] = "Relay: checking its version...",
        [T_RELAY_SAME] = "Mod %s, relay %s: up to date",
        [T_RELAY_NEWER] = "Mod %s, relay %s: download the new version",
        [T_RELAY_OLDER] = "Mod %s, relay %s: the relay is older, co-op over it works once it is updated",
        [T_RELAY_NONE] = "Relay not reachable: version not checked",
        [T_RELEASES] = "Download page",
        [T_PW_LABEL_OFF] = "Session password (not set; the in-game code digits work too):",
        [T_PW_LABEL_ON] = "Session password (set; every player uses the same one):",
        [T_PW_SET] = "Set",
        [T_PW_RANDOM] = "Random password",
        [T_PW_FORGET] = "Forget",
        [T_PW_DONE] = "Session password set. Every player sets the same password here, then presses Play.",
        [T_PW_NEW] = "New password in the box: send it to the other players privately (a message, not a public "
                     "chat).",
        [T_PW_FORGOTTEN] = "Session password removed. Join with the Co-op code digits in the game (Options, Gameplay).",
        [T_ERR_PW_SHORT] = "Type a password first, or press Random password.",
        [T_ERR_PW_LONG] = "The password is too long: at most 128 bytes.",
        [T_WNB_HOWTO] = "The WitcherNativeBridge page on Nexus Mods opens in your browser.\n\n"
                        "1. Log in (a free account is enough).\n"
                        "2. Open the Files tab and download \"Witcher Native Bridge API - Remastered\" version %s with "
                        "Manual download. Do not unpack it.\n"
                        "3. When the download has finished, press OK here: the launcher finds the file in Downloads.",
        [T_WNB_PICK] = "Choose the WitcherNativeBridge zip you downloaded",
        [T_WNB_OTHER] = "This is not WitcherNativeBridge %s. The mod needs exactly that version: on Nexus Mods, Files "
                        "tab, it may be listed under Old files.",
        [T_VC_HOWTO] = "Your browser downloads vc_redist.x64.exe from Microsoft. Run it, install, then come back here.",
        [T_INSTALLED] = "Installed. Press Play.",
        [T_UNINSTALLED] = "The mod was removed and the game's own files are back.",
        [T_CONFIRM_UNINSTALL] = "Remove the mod from the game? The game files it replaced are put back.",
        [T_NOT_INSTALLED] = "The mod is not installed yet. Press Install / Update first.",
        [T_OLD_INSTALLED] = "The installed mod is %s, this release is %s. Players with different versions cannot "
                            "play together. Start the game anyway?",
        [T_STARTING] = "Starting the game. The first start after an install takes longer: the game compiles the "
                       "scripts.",
        [T_PLAY_FAIL] = "The game could not be started.",
        [T_PLAY_ELEVATED] = "This window runs as administrator, and so would the game. Close it, start "
                            "Witcher3Coop.exe again the usual way and press Play there.",
        [T_REPORT_DONE] = "Report written: %s\nSend this file with a few lines: what you did, what you expected, "
                          "what happened.",
        [T_REPORT_FAIL] = "The report could not be written.",
        [T_ERR_FAIL] = "That did not work. The box below says why; \"Report a problem\" collects the details.",
        [T_ERR_DENIED] = "Windows allows changes to this game folder only with administrator rights. Start the "
                         "launcher again as administrator?",
        [T_ERR_RUNNING] = "The game is running. Close it first.",
        [T_ERR_RUNTIME] = "The VC++ runtime is missing or too old. Press \"Get VC++ runtime\", install it, then try "
                          "again.",
        [T_ERR_WNB] = "WitcherNativeBridge is missing. Press \"Get WitcherNativeBridge\" first.",
        [T_ERR_SHA] = "A file is not the expected one (its sha256 differs). The box below names it.",
        [T_ERR_DOWNLOAD] = "The ASI loader could not be downloaded. Check the internet connection and try again.",
        [T_ERR_FILES] = "The launcher's files are incomplete. Unpack the whole zip into a folder and start "
                        "Witcher3Coop from there.",
        [T_ERR_GAME] = "This folder has no bin\\x64_dx12\\witcher3.exe. Choose The Witcher 3 folder with Browse.",
        [T_HELP_TEXT] =
            "1. Game folder: Steam, GOG and Epic copies are found by themselves. If yours is not, press Browse and "
            "choose the folder with bin\\x64_dx12\\witcher3.exe.\n\n"
            "2. Get WitcherNativeBridge: the mod needs it, and Nexus Mods gives it only to logged-in users, so you "
            "download it once yourself. The launcher opens the page, finds the zip in Downloads and checks it.\n\n"
            "3. Install / Update (with the game closed): puts the mod into the game folder. Every game file it "
            "replaces is kept and put back by Uninstall. After downloading a new release, run it again.\n\n"
            "4. Play: starts the game with the mod (through Steam for a Steam copy).\n\n"
            "Session password: every player types the same password (or one presses Random password and sends it "
            "privately to the others), presses Set and then Play. The 16-digit code in the game's Co-op options still "
            "works without a password.\n\n"
            "In the game: Options, Gameplay, the Co-op options at the end of the page. The host sets Online to New "
            "session and sends the 16-digit code to the others; they enter it and set Online to On.\n\n"
            "Report a problem: writes the mod's logs, without addresses and your user name, into Documents\\The "
            "Witcher 3 and shows the file. Send it with a few lines on what happened.",
        [T_RT_NONE] = "VC++ runtime not checked: no Proton prefix next to the game.",
        [T_MOD_NO_OVERRIDE] = "Mod %s installed, but Proton does not load it yet: start the game once from Steam, close "
                              "it, then press Install / Update.",
        [T_VC_HOWTO_PROTON] = "Protontricks installs the VC++ runtime into the game's Proton prefix (Steam Deck: "
                              "install Protontricks from Discover first). In a terminal run\n\n"
                              "protontricks 292030 -q vcrun2022\n\n(Protontricks from Discover: flatpak run "
                              "com.github.Matoking.protontricks 292030 -q vcrun2022), then come back here.",
        [T_ERR_DENIED_LINUX] = "Your user cannot change a folder the launcher needs (the log says which). "
                               "Choose a game folder you own, or fix the permissions.",
        [T_HELP_TEXT_LINUX] =
            "1. Game folder: a Steam copy is found by itself. Otherwise press Browse and choose the folder with "
            "bin/x64_dx12/witcher3.exe.\n\n"
            "2. Get WitcherNativeBridge: the mod needs it, and Nexus Mods gives it only to logged-in users, so you "
            "download it once yourself. The launcher opens the page, finds the zip in Downloads and checks it.\n\n"
            "3. Install / Update (with the game closed): puts the mod into the game folder and tells Proton to load "
            "it. Start the game once from Steam before the first install, so that Proton has made its prefix. Every "
            "game file it replaces is kept and put back by Uninstall. After downloading a new release, run it "
            "again.\n\n"
            "4. Play: starts the game through Steam.\n\n"
            "Session password: every player types the same password (or one presses Random password and sends it "
            "privately to the others), presses Set and then Play. The 16-digit code in the game's Co-op options still "
            "works without a password.\n\n"
            "In the game: Options, Gameplay, the Co-op options at the end of the page. The host sets Online to New "
            "session and sends the 16-digit code to the others; they enter it and set Online to On.\n\n"
            "Report a problem: writes the mod's logs, without addresses and your user name, next to the game's own "
            "logs (Documents/The Witcher 3 in the Proton prefix) and shows the folder. Send the file with a few "
            "lines on what happened.",
    },
    [L_PL] = {
        [T_TITLE] = "Witcher 3 Co-op " W3C_VERSION,
        [T_LANGUAGE] = "Język",
        [T_GAME_FOLDER] = "Folder gry (ten z bin\\x64_dx12\\witcher3.exe):",
        [T_BROWSE] = "Wybierz...",
        [T_PICK] = "Wskaż folder The Witcher 3 (ten z bin\\x64_dx12\\witcher3.exe)",
        [T_GAME_STEAM] = "Znaleziono The Witcher 3 (Steam).",
        [T_GAME_OTHER] = "Znaleziono The Witcher 3.",
        [T_GAME_NONE] = "Tu nie ma The Witcher 3. Wskaż folder gry przyciskiem Wybierz.",
        [T_EXE_OK] = "Wersja gry obsługiwana.",
        [T_EXE_BAD] = "Ta wersja gry nie jest obsługiwana: mod by się wyłączył. Zaktualizuj grę albo moda.",
        [T_RT_OK] = "Środowisko VC++ %d.%d zainstalowane.",
        [T_RT_BAD] = "Brak środowiska VC++ albo jest za stare (potrzebne 14.40 lub nowsze): naciśnij \"Pobierz "
                     "VC++\".",
        [T_WNB_OK] = "WitcherNativeBridge %s gotowy.",
        [T_WNB_MISSING] = "Brak WitcherNativeBridge %s: naciśnij \"Pobierz WitcherNativeBridge\".",
        [T_WNB_WRONG] = "Plik WitcherNativeBridge w folderze vendor to nie wersja %s: naciśnij \"Pobierz "
                        "WitcherNativeBridge\".",
        [T_MOD_OK] = "Mod %s zainstalowany. Naciśnij Graj.",
        [T_MOD_OLD] = "Zainstalowany mod %s, to wydanie to %s: naciśnij Zainstaluj / Aktualizuj.",
        [T_MOD_NONE] = "Mod nie jest zainstalowany: naciśnij Zainstaluj / Aktualizuj.",
        [T_MOD_DISABLED] = "Gra wyłączyła moda: usuń sekcję [modWitcher3Coop] z Dokumenty\\The Witcher "
                           "3\\mods.settings.",
        [T_GET_WNB] = "Pobierz WitcherNativeBridge",
        [T_GET_VC] = "Pobierz VC++",
        [T_INSTALL] = "Zainstaluj / Aktualizuj",
        [T_UNINSTALL] = "Odinstaluj",
        [T_PLAY] = "Graj",
        [T_REPORT] = "Zgłoś problem",
        [T_HELP] = "Pomoc",
        [T_CLOSE] = "Zamknij",
        [T_CANCEL] = "Anuluj",
        [T_RELAY_CHECK] = "Serwer: sprawdzam jego wersję...",
        [T_RELAY_SAME] = "Mod %s, serwer %s: aktualny",
        [T_RELAY_NEWER] = "Mod %s, serwer %s: pobierz nową wersję",
        [T_RELAY_OLDER] = "Mod %s, serwer %s: serwer jest starszy, gra przez niego ruszy po jego aktualizacji",
        [T_RELAY_NONE] = "Serwer nieosiągalny: wersji nie sprawdzono",
        [T_RELEASES] = "Strona pobierania",
        [T_PW_LABEL_OFF] = "Hasło sesji (nieustawione; cyfry kodu w grze też działają):",
        [T_PW_LABEL_ON] = "Hasło sesji (ustawione; każdy gracz używa tego samego):",
        [T_PW_SET] = "Ustaw",
        [T_PW_RANDOM] = "Losowe hasło",
        [T_PW_FORGET] = "Zapomnij",
        [T_PW_DONE] = "Hasło sesji ustawione. Każdy gracz ustawia tu to samo hasło, a potem naciska Graj.",
        [T_PW_NEW] = "Nowe hasło jest w polu: wyślij je pozostałym graczom prywatnie (wiadomością, nie na "
                     "publicznym czacie).",
        [T_PW_FORGOTTEN] = "Hasło sesji usunięte. Dołącz kodem z cyfr Co-op w grze (Opcje, Rozgrywka).",
        [T_ERR_PW_SHORT] = "Najpierw wpisz hasło albo naciśnij Losowe hasło.",
        [T_ERR_PW_LONG] = "Hasło jest za długie: najwyżej 128 bajtów.",
        [T_WNB_HOWTO] = "W przeglądarce otworzy się strona WitcherNativeBridge w Nexus Mods.\n\n"
                        "1. Zaloguj się (wystarczy darmowe konto).\n"
                        "2. Otwórz zakładkę Files i pobierz \"Witcher Native Bridge API - Remastered\" w wersji %s "
                        "przyciskiem Manual download. Nie rozpakowuj go.\n"
                        "3. Gdy pobieranie się skończy, naciśnij tu OK: launcher znajdzie plik w folderze Pobrane.",
        [T_WNB_PICK] = "Wskaż pobrany plik zip WitcherNativeBridge",
        [T_WNB_OTHER] = "To nie jest WitcherNativeBridge %s. Mod potrzebuje dokładnie tej wersji: w Nexus Mods, "
                        "zakładka Files, może być na liście Old files.",
        [T_VC_HOWTO] = "Przeglądarka pobierze vc_redist.x64.exe od Microsoftu. Uruchom go, zainstaluj i wróć tutaj.",
        [T_INSTALLED] = "Zainstalowano. Naciśnij Graj.",
        [T_UNINSTALLED] = "Mod usunięty, oryginalne pliki gry wróciły na miejsce.",
        [T_CONFIRM_UNINSTALL] = "Usunąć moda z gry? Pliki gry, które zastąpił, wrócą na miejsce.",
        [T_NOT_INSTALLED] = "Mod nie jest jeszcze zainstalowany. Najpierw naciśnij Zainstaluj / Aktualizuj.",
        [T_OLD_INSTALLED] = "Zainstalowany mod to %s, a to wydanie to %s. Gracze z różnymi wersjami nie zagrają "
                            "razem. Uruchomić grę mimo to?",
        [T_STARTING] = "Uruchamiam grę. Pierwsze uruchomienie po instalacji trwa dłużej: gra kompiluje skrypty.",
        [T_PLAY_FAIL] = "Nie udało się uruchomić gry.",
        [T_PLAY_ELEVATED] = "To okno działa jako administrator, więc gra też by tak działała. Zamknij je, uruchom "
                            "Witcher3Coop.exe ponownie zwyczajnie i tam kliknij Graj.",
        [T_REPORT_DONE] = "Raport zapisany: %s\nWyślij ten plik z kilkoma zdaniami: co robiłeś, czego się "
                          "spodziewałeś, co się stało.",
        [T_REPORT_FAIL] = "Nie udało się zapisać raportu.",
        [T_ERR_FAIL] = "Nie udało się. Powód jest w polu poniżej; \"Zgłoś problem\" zbiera szczegóły.",
        [T_ERR_DENIED] = "Windows pozwala zmieniać ten folder gry tylko z uprawnieniami administratora. Uruchomić "
                         "launcher ponownie jako administrator?",
        [T_ERR_RUNNING] = "Gra jest uruchomiona. Najpierw ją zamknij.",
        [T_ERR_RUNTIME] = "Brak środowiska VC++ albo jest za stare. Naciśnij \"Pobierz VC++\", zainstaluj je i "
                          "spróbuj ponownie.",
        [T_ERR_WNB] = "Brak WitcherNativeBridge. Najpierw naciśnij \"Pobierz WitcherNativeBridge\".",
        [T_ERR_SHA] = "Plik nie jest tym, którego się spodziewano (inna suma sha256). Pole poniżej podaje, który.",
        [T_ERR_DOWNLOAD] = "Nie udało się pobrać ASI Loadera. Sprawdź połączenie z internetem i spróbuj ponownie.",
        [T_ERR_FILES] = "Brakuje plików launchera. Rozpakuj cały zip do folderu i uruchom Witcher3Coop "
                        "stamtąd.",
        [T_ERR_GAME] = "W tym folderze nie ma bin\\x64_dx12\\witcher3.exe. Wskaż folder The Witcher 3 przyciskiem "
                       "Wybierz.",
        [T_HELP_TEXT] =
            "1. Folder gry: kopie ze Steam, GOG i Epic launcher znajduje sam. Jeśli nie znalazł twojej, naciśnij "
            "Wybierz i wskaż folder z bin\\x64_dx12\\witcher3.exe.\n\n"
            "2. Pobierz WitcherNativeBridge: mod go potrzebuje, a Nexus Mods daje go tylko zalogowanym, więc "
            "pobierasz go raz sam. Launcher otwiera stronę, znajduje zip w Pobranych i go sprawdza.\n\n"
            "3. Zainstaluj / Aktualizuj (przy zamkniętej grze): wgrywa moda do folderu gry. Każdy plik gry, który "
            "zastępuje, zostaje zachowany i wraca na miejsce przy Odinstaluj. Po pobraniu nowego wydania uruchom "
            "ponownie.\n\n"
            "4. Graj: uruchamia grę z modem (kopię ze Steam przez Steam).\n\n"
            "Hasło sesji: każdy gracz wpisuje to samo hasło (albo jeden naciska Losowe hasło i wysyła je "
            "pozostałym prywatnie), naciska Ustaw, a potem Graj. 16-cyfrowy kod w opcjach Co-op w grze nadal działa "
            "bez hasła.\n\n"
            "W grze: Opcje, Rozgrywka, opcje Co-op na końcu strony. Host ustawia Online na New "
            "session i wysyła pozostałym 16-cyfrowy kod; oni go wpisują i ustawiają Online na On.\n\n"
            "Zgłoś problem: zapisuje logi moda, bez adresów i nazwy użytkownika, do Dokumenty\\The Witcher 3 i "
            "pokazuje plik. Wyślij go z kilkoma zdaniami o tym, co się stało.",
        [T_RT_NONE] = "Środowiska VC++ nie sprawdzono: obok gry nie ma prefiksu Protona.",
        [T_MOD_NO_OVERRIDE] = "Mod %s zainstalowany, ale Proton jeszcze go nie ładuje: uruchom grę raz ze Steam, "
                              "zamknij ją i naciśnij Zainstaluj / Aktualizuj.",
        [T_VC_HOWTO_PROTON] = "Środowisko VC++ do prefiksu Protona gry instaluje Protontricks (na Steam Decku najpierw "
                              "zainstaluj Protontricks z Discover). W terminalu uruchom\n\n"
                              "protontricks 292030 -q vcrun2022\n\n(Protontricks z Discover: flatpak run "
                              "com.github.Matoking.protontricks 292030 -q vcrun2022) i wróć tutaj.",
        [T_ERR_DENIED_LINUX] = "Twój użytkownik nie może zmieniać folderu, którego potrzebuje launcher (który, "
                               "pokazuje dziennik). Wybierz folder gry, który należy do ciebie, albo popraw uprawnienia.",
        [T_HELP_TEXT_LINUX] =
            "1. Folder gry: kopię ze Steam launcher znajduje sam. W innym razie naciśnij Wybierz i wskaż folder z "
            "bin/x64_dx12/witcher3.exe.\n\n"
            "2. Pobierz WitcherNativeBridge: mod go potrzebuje, a Nexus Mods daje go tylko zalogowanym, więc "
            "pobierasz go raz sam. Launcher otwiera stronę, znajduje zip w Pobranych i go sprawdza.\n\n"
            "3. Zainstaluj / Aktualizuj (przy zamkniętej grze): wgrywa moda do folderu gry i każe Protonowi go "
            "ładować. Przed pierwszą instalacją uruchom grę raz ze Steam, żeby Proton utworzył swój prefiks. Każdy "
            "plik gry, który mod zastępuje, zostaje zachowany i wraca na miejsce przy Odinstaluj. Po pobraniu nowego "
            "wydania uruchom ponownie.\n\n"
            "4. Graj: uruchamia grę przez Steam.\n\n"
            "Hasło sesji: każdy gracz wpisuje to samo hasło (albo jeden naciska Losowe hasło i wysyła je "
            "pozostałym prywatnie), naciska Ustaw, a potem Graj. 16-cyfrowy kod w opcjach Co-op w grze nadal działa "
            "bez hasła.\n\n"
            "W grze: Opcje, Rozgrywka, opcje Co-op na końcu strony. Host ustawia Online na New "
            "session i wysyła pozostałym 16-cyfrowy kod; oni go wpisują i ustawiają Online na On.\n\n"
            "Zgłoś problem: zapisuje logi moda, bez adresów i nazwy użytkownika, obok logów gry (Documents/The "
            "Witcher 3 w prefiksie Protona) i pokazuje folder. Wyślij plik z kilkoma zdaniami o tym, co się stało.",
    },
};

/* ---- what both windows show (win.c, gtk.c) */

enum { S_GAME, S_EXE, S_RUNTIME, S_WNB, S_MOD, S_RELAY, S_COUNT };
enum { NEUTRAL, GOOD, BAD };

/* The status lines for a game folder (st: core_status of it when game_ok) and the relay (relay: core_relay_version,
 * -1 while it runs). */
static void ui_status(const char *const *T, int game_ok, int steam, const struct core_status *st, long relay,
                      int state[S_COUNT], char text[S_COUNT][512])
{
    for (int i = 0; i < S_COUNT; i++) {
        state[i] = NEUTRAL;
        text[i][0] = '\0';
    }
    const long ours = W3C_VERSION_MAJOR << 16 | W3C_VERSION_MINOR << 8 | W3C_VERSION_PATCH;
    char theirs[16];
    unsigned long v = relay > 0 ? (unsigned long)relay : 0;
    snprintf(theirs, sizeof theirs, "%lu.%lu.%lu", v >> 16 & 255, v >> 8 & 255, v & 255);
    state[S_RELAY] = relay == ours ? GOOD : relay > ours ? BAD : NEUTRAL;
    snprintf(text[S_RELAY], 512,
             T[relay < 0      ? T_RELAY_CHECK
               : relay == 0   ? T_RELAY_NONE
               : relay == ours ? T_RELAY_SAME
               : relay > ours  ? T_RELAY_NEWER
                               : T_RELAY_OLDER],
             W3C_VERSION, theirs);
    if (!game_ok) {
        state[S_GAME] = BAD;
        snprintf(text[S_GAME], 512, "%s", T[T_GAME_NONE]);
        return;
    }
    state[S_GAME] = GOOD;
    snprintf(text[S_GAME], 512, "%s", T[steam ? T_GAME_STEAM : T_GAME_OTHER]);
    state[S_EXE] = st->exe == 1 ? GOOD : BAD;
    snprintf(text[S_EXE], 512, "%s", T[st->exe == 1 ? T_EXE_OK : T_EXE_BAD]);
    state[S_RUNTIME] = st->runtime == 1 ? GOOD : st->runtime == 0 ? BAD : NEUTRAL;
    snprintf(text[S_RUNTIME], 512, T[st->runtime == 1 ? T_RT_OK : st->runtime == 0 ? T_RT_BAD : T_RT_NONE],
             st->rt_major, st->rt_minor);
    state[S_WNB] = st->wnb == 1 ? GOOD : BAD;
    snprintf(text[S_WNB], 512, T[st->wnb == 1 ? T_WNB_OK : st->wnb == 0 ? T_WNB_MISSING : T_WNB_WRONG],
             core_wnb_version());
    state[S_MOD] = BAD;
    if (st->disabled) {
        snprintf(text[S_MOD], 512, "%s", T[T_MOD_DISABLED]);
    } else if (st->installed[0] == '\0') {
        snprintf(text[S_MOD], 512, "%s", T[T_MOD_NONE]);
    } else if (strcmp(st->installed, W3C_VERSION) != 0) {
        snprintf(text[S_MOD], 512, T[T_MOD_OLD], st->installed, W3C_VERSION);
    } else if (st->override == 0 || st->override == -2) {
        snprintf(text[S_MOD], 512, T[T_MOD_NO_OVERRIDE], st->installed);
    } else {
        state[S_MOD] = GOOD;
        snprintf(text[S_MOD], 512, T[T_MOD_OK], st->installed);
    }
}

/* The text for a core result the player can act on; 0 for none (CORE_OK) and for CORE_DENIED, which each window
 * handles its own way. */
static int ui_error(int r)
{
    static const int text[] = {
        [CORE_FAIL] = T_ERR_FAIL, [CORE_RUNNING] = T_ERR_RUNNING, [CORE_RUNTIME] = T_ERR_RUNTIME,
        [CORE_NEED_WNB] = T_ERR_WNB, [CORE_BAD_SHA] = T_ERR_SHA, [CORE_DOWNLOAD] = T_ERR_DOWNLOAD,
        [CORE_NO_FILES] = T_ERR_FILES, [CORE_BAD_GAME] = T_ERR_GAME,
        [CORE_PW_SHORT] = T_ERR_PW_SHORT, [CORE_PW_LONG] = T_ERR_PW_LONG,
    };
    return r > CORE_OK && r < (int)(sizeof text / sizeof *text) ? text[r] : 0;
}

#endif
