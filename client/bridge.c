#include <string.h>
#include <windows.h>

#include "bridge.h"
#include "config.h"
#include "log.h"
#include "net.h"
#include "wnb.h"

static wnb_get_api_version_fn get_api_version;
static wnb_register_native_fn register_native;
static wnb_read_int_parameter_fn read_int_parameter;
static wnb_read_float_parameter_fn read_float_parameter;
static wnb_return_void_fn return_void;
static wnb_return_float_fn return_float;
static wnb_return_int_fn return_int;
static wnb_return_name_from_string_fn return_name_from_string;
static const char *scenario = "";

_Static_assert(sizeof(FARPROC) == sizeof(wnb_get_api_version_fn), "all bridge function pointers have the size of FARPROC");

/* Exports the bridge must have; the table is walked once in bridge_init. */
static const struct {
    const char *name;
    void *target;  /* address of the typed pointer above */
} exports[] = {
    {"WNB_GetApiVersion", &get_api_version},
    {"WNB_RegisterNative", &register_native},
    {"WNB_ReadIntParameter", &read_int_parameter},
    {"WNB_ReadFloatParameter", &read_float_parameter},
    {"WNB_ReturnVoid", &return_void},
    {"WNB_ReturnFloat", &return_float},
    {"WNB_ReturnInt", &return_int},
    {"WNB_ReturnNameFromString", &return_name_from_string},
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
        name[i] = (wchar_t)(unsigned char)scenario[i];
    }
    name[i] = L'\0';
    return_name_from_string(frame, result, name);
}

static void native_set_state(void *ctx, void *frame, void *result)
{
    (void)ctx;
    (void)result;
    float x = read_float_parameter(frame);
    float y = read_float_parameter(frame);
    float z = read_float_parameter(frame);
    float yaw = read_float_parameter(frame);
    float speed = read_float_parameter(frame);
    int area = read_int_parameter(frame);
    int flags = read_int_parameter(frame);
    net_set_state(x, y, z, yaw, speed, area, flags);
    return_void(frame);
}

static void native_status(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_status());
}

static void native_player_id(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_player_id());
}

static void native_peer_seq(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_peer_seq(read_int_parameter(frame)));
}

static void native_peer(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int id = read_int_parameter(frame);
    int field = read_int_parameter(frame);
    return_float(frame, result, net_peer_field(id, field));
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
        FARPROC fn = GetProcAddress(mod, exports[i].name);
        if (fn == NULL) {
            return fail("missing export ", exports[i].name);
        }
        memcpy(exports[i].target, &fn, sizeof fn);
    }

    uint32_t version = get_api_version();
    if (version != WNB_API_VERSION) {
        log_line("bridge failed: api version %u", (unsigned)version);
        return -1;
    }
    static const struct {
        const char *name;
        wnb_native_fn impl;
    } natives[] = {
        {"W3C_Ping", native_ping},
        {"W3C_TestScenario", native_test_scenario},
        {"W3C_SetState", native_set_state},
        {"W3C_Status", native_status},
        {"W3C_PlayerId", native_player_id},
        {"W3C_PeerSeq", native_peer_seq},
        {"W3C_Peer", native_peer},
    };
    for (size_t i = 0; i < sizeof natives / sizeof *natives; i++) {
        if (!register_native(natives[i].name, natives[i].impl)) {
            return fail("register failed: ", natives[i].name);
        }
    }
    log_line("bridge ok api %u", (unsigned)version);
    return 0;
}
