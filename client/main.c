#include <windows.h>

#include "bridge.h"
#include "log.h"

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
    bridge_init();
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
