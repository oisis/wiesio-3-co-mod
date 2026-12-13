#include <stdio.h>
#include <windows.h>

#include "bridge.h"
#include "config.h"
#include "log.h"
#include "net.h"

/* witcher3.exe 5.0.17.31492; source of truth: docs/re/native-bridge.md */
#define W3C_EXE_TIMESTAMP 0x6b070671u

static int exe_timestamp(DWORD *out)
{
    const BYTE *base = (const BYTE *)GetModuleHandleW(NULL);
    const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)base;
    if (base == NULL || dos->e_magic != IMAGE_DOS_SIGNATURE) {
        return 0;
    }
    const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE) {
        return 0;
    }
    *out = nt->FileHeader.TimeDateStamp;
    return 1;
}

static struct w3c_config config;

/* A missing file is normal. */
static void load_config_file(const wchar_t *name)
{
    wchar_t path[MAX_PATH];
    if (!exe_dir_path(name, path, MAX_PATH)) {
        return;
    }
    FILE *f = _wfopen(path, L"rb");
    if (f != NULL) {
        config_load(&config, f);
    }
}

static DWORD WINAPI worker(LPVOID arg)
{
    (void)arg;
    log_open();
    log_line("witcher3-coop %s loaded", W3C_VERSION);

    DWORD stamp = 0;
    if (!exe_timestamp(&stamp) || stamp != W3C_EXE_TIMESTAMP) {
        log_line("exe mismatch 0x%08x", (unsigned)stamp);
        log_line("plugin inert");
        return 0;
    }
    log_line("exe ok");
    config_init(&config);
    load_config_file(L"witcher3-coop.ini");
    load_config_file(L"witcher3-coop.test");  /* overrides the ini */
    if (config.test_state == W3C_CFG_INVALID) {
        log_line("config test invalid");
    }
    const char *scenario = config.test_state == W3C_CFG_OK ? config.test : "";  /* an invalid override must not run the ini's scenario */
    if (scenario[0] != '\0') {
        log_line("config test=%s", scenario);
    }
    if (bridge_init(scenario) == 0) {
        net_start(&config);
    }
    return 0;
}

BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, LPVOID reserved)
{
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(inst);
        HANDLE h = CreateThread(NULL, 0, worker, NULL, 0, NULL);
        if (h != NULL) {
            CloseHandle(h);
        }
    }
    return TRUE;
}
