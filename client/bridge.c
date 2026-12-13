#include <windows.h>

#include "bridge.h"
#include "config.h"
#include "log.h"
#include "wnb.h"

static wnb_get_api_version_fn get_api_version;
static wnb_register_native_fn register_native;
static wnb_read_int_parameter_fn read_int_parameter;
static wnb_return_int_fn return_int;
static wnb_return_name_from_string_fn return_name_from_string;
static const char *scenario = "";

/* Exports the bridge must have; the table is walked once in bridge_init. */
static const struct {
    const char *name;
    void **target;
} exports[] = {
    {"WNB_GetApiVersion", (void **)&get_api_version},
    {"WNB_RegisterNative", (void **)&register_native},
    {"WNB_ReadIntParameter", (void **)&read_int_parameter},
    {"WNB_ReturnInt", (void **)&return_int},
    {"WNB_ReturnNameFromString", (void **)&return_name_from_string},
};

static void native_ping(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int v = read_int_parameter(frame);
    int r = (int)((unsigned)v + 1u); /* wraps at INT_MAX instead of signed overflow */
    log_line("W3C_Ping(%d) -> %d", v, r);
    return_int(frame, result, r);
}

static void native_test_scenario(void *ctx, void *frame, void *result)
{
    (void)ctx;
    wchar_t name[W3C_TEST_NAME_SIZE];
    size_t i = 0;
    for (; scenario[i] != '\0'; i++) {  /* config.c guarantees [a-z0-9_-], so ASCII widening is exact */
        name[i] = (wchar_t)scenario[i];
    }
    name[i] = L'\0';
    return_name_from_string(frame, result, name);
}

static int fail(const char *reason, const char *detail)
{
    log_line("bridge failed: %s%s", reason, detail);
    return -1;
}

int bridge_init(const char *test_scenario)
{
    scenario = test_scenario;
    HMODULE mod = LoadLibraryA("WitcherNativeBridge.asi");
    if (mod == NULL) {
        return fail("not loaded", "");
    }

    for (size_t i = 0; i < sizeof exports / sizeof *exports; i++) {
        *exports[i].target = (void *)(void (*)(void))GetProcAddress(mod, exports[i].name);  /* via fn ptr: -Wcast-function-type */
        if (*exports[i].target == NULL) {
            return fail("missing export ", exports[i].name);
        }
    }

    uint32_t version = get_api_version();
    if (version != WNB_API_VERSION) {
        log_line("bridge failed: api version %u", (unsigned)version);
        return -1;
    }
    if (!register_native("W3C_Ping", native_ping)) {
        return fail("register W3C_Ping failed", "");
    }
    if (!register_native("W3C_TestScenario", native_test_scenario)) {
        return fail("register W3C_TestScenario failed", "");
    }
    log_line("bridge ok api %u", (unsigned)version);
    return 0;
}
