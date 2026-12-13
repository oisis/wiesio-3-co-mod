#include <windows.h>

#include "bridge.h"
#include "log.h"
#include "wnb.h"

static wnb_read_int_parameter_fn read_int_parameter;
static wnb_return_int_fn return_int;

/* Via void (*)(void) so -Wcast-function-type stays quiet. */
static void (*export_of(HMODULE mod, const char *name))(void)
{
    return (void (*)(void))GetProcAddress(mod, name);
}

static void native_ping(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int v = read_int_parameter(frame);
    int r = (int)((unsigned)v + 1u); /* wraps at INT_MAX instead of signed overflow */
    log_line("W3C_Ping(%d) -> %d", v, r);
    return_int(frame, result, r);
}

static int fail(const char *reason, const char *detail)
{
    log_line("bridge failed: %s%s", reason, detail);
    return -1;
}

int bridge_init(void)
{
    HMODULE mod = LoadLibraryA("WitcherNativeBridge.asi");
    if (mod == NULL) {
        return fail("not loaded", "");
    }

    wnb_get_api_version_fn get_api_version = (wnb_get_api_version_fn)export_of(mod, "WNB_GetApiVersion");
    wnb_register_native_fn register_native = (wnb_register_native_fn)export_of(mod, "WNB_RegisterNative");
    read_int_parameter = (wnb_read_int_parameter_fn)export_of(mod, "WNB_ReadIntParameter");
    return_int = (wnb_return_int_fn)export_of(mod, "WNB_ReturnInt");

    if (get_api_version == NULL) {
        return fail("missing export ", "WNB_GetApiVersion");
    }
    if (register_native == NULL) {
        return fail("missing export ", "WNB_RegisterNative");
    }
    if (read_int_parameter == NULL) {
        return fail("missing export ", "WNB_ReadIntParameter");
    }
    if (return_int == NULL) {
        return fail("missing export ", "WNB_ReturnInt");
    }

    uint32_t version = get_api_version();
    if (version != WNB_API_VERSION) {
        log_line("bridge failed: api version %u", (unsigned)version);
        return -1;
    }
    if (!register_native("W3C_Ping", native_ping)) {
        return fail("register W3C_Ping failed", "");
    }
    log_line("bridge ok api %u", (unsigned)version);
    return 0;
}
