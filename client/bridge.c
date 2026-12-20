#include <string.h>
#include <windows.h>

#include "bridge.h"
#include "backup.h"
#include "config.h"
#include "log.h"
#include "net.h"
#include "pwinput.h"
#include "voice.h"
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
    int time = read_int_parameter(frame);
    int weather = read_int_parameter(frame);
    net_set_state(x, y, z, yaw, speed, area, flags, time, weather);
    return_void(frame);
}

/* W3C_SetMobs(slot: int, encounter: int, count: int): call it after the W3C_SetMob of all the records of the frame; it
 * publishes them at once (nothing if one is incomplete). Count 0 closes the slot. */
static void native_set_mobs(void *ctx, void *frame, void *result)
{
    (void)ctx;
    (void)result;
    int slot = read_int_parameter(frame);
    int encounter = read_int_parameter(frame);
    int count = read_int_parameter(frame);
    net_set_mobs(slot, encounter, count);
    return_void(frame);
}

/* W3C_SetMob(slot, i, id, template, hp: int; x, y, z, yaw, speed: float; state: int): stages record i, sent only by
 * W3C_SetMobs. */
static void native_set_mob(void *ctx, void *frame, void *result)
{
    (void)ctx;
    (void)result;
    int slot = read_int_parameter(frame);
    int i = read_int_parameter(frame);
    int id = read_int_parameter(frame);
    int template = read_int_parameter(frame);
    int hp = read_int_parameter(frame);
    float x = read_float_parameter(frame);
    float y = read_float_parameter(frame);
    float z = read_float_parameter(frame);
    float yaw = read_float_parameter(frame);
    float speed = read_float_parameter(frame);
    int state = read_int_parameter(frame);
    net_set_mob(slot, i, id, template, hp, x, y, z, yaw, speed, state);
    return_void(frame);
}

/* W3C_MobSeq(peer, slot: int): int */
static void native_mob_seq(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int id = read_int_parameter(frame);
    int slot = read_int_parameter(frame);
    return_int(frame, result, net_peer_mobs(id, slot));
}

/* W3C_MobInt(slot, i, field: int): int */
static void native_mob_int(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int slot = read_int_parameter(frame);
    int i = read_int_parameter(frame);
    int field = read_int_parameter(frame);
    return_int(frame, result, net_mob_int(slot, i, field));
}

/* W3C_MobF(slot, i, field: int): float */
static void native_mob_f(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int slot = read_int_parameter(frame);
    int i = read_int_parameter(frame);
    int field = read_int_parameter(frame);
    return_float(frame, result, net_mob_f(slot, i, field));
}

/* W3C_SendEvent(to, kind, a, b, c: int): int, the stream key (not 0) when queued, 0 when not */
static void native_send_event(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int to = read_int_parameter(frame);
    int kind = read_int_parameter(frame);
    int a = read_int_parameter(frame);
    int b = read_int_parameter(frame);
    int c = read_int_parameter(frame);
    return_int(frame, result, net_send_event(to, kind, a, b, c));
}

/* W3C_SendEventOn(to, key, kind, a, b, c: int): int, as W3C_SendEvent, but only while the stream with `to` still has `key` */
static void native_send_event_on(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int to = read_int_parameter(frame);
    int key = read_int_parameter(frame);
    int kind = read_int_parameter(frame);
    int a = read_int_parameter(frame);
    int b = read_int_parameter(frame);
    int c = read_int_parameter(frame);
    return_int(frame, result, net_send_event_on(to, key, kind, a, b, c));
}

/* W3C_EventKey(id: int): int, the key of the stream with player id (0 = none); a changed key means the events in flight are gone */
static void native_event_key(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_event_key(read_int_parameter(frame)));
}

/* W3C_PeerMember(id: int): int, 1 while player id is a member of our session as we know it (not left, whatever the age of its STATE) */
static void native_peer_member(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_peer_member(read_int_parameter(frame)));
}

/* W3C_NextEvent(): int, the kind of the next received event (0 = none); captures it for W3C_EventField */
static void native_next_event(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_next_event());
}

/* W3C_EventField(field: int): int */
static void native_event_field(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_event_field(read_int_parameter(frame)));
}

static void native_status(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_status());
}

static void native_backup_done(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, backup_state());
}

static void native_rtt(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_rtt());
}

static void native_player_id(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_player_id());
}

/* W3C_KeepState(): the last state is sent on, standing, while a menu pauses the scripts that set it */
static void native_keep_state(void *ctx, void *frame, void *result)
{
    (void)ctx;
    (void)result;
    net_keep_state();
    return_void(frame);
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

/* Reads `ints` packed ints into name: 4 ASCII codes per int, low byte first, ending at the first 0 (the scripts pack
 * names this way, docs/re/witcherscript-api.md, "Puppet appearance"). name has room for ints * 4 + 1 bytes. */
static void read_packed_name(void *frame, int ints, char *name)
{
    size_t n = 0;
    int ended = 0;
    for (int i = 0; i < ints; i++) {
        unsigned v = (unsigned)read_int_parameter(frame);
        for (int b = 0; b < 4; b++) {
            char c = (char)((v >> (8 * b)) & 0xffu);
            ended |= c == '\0';
            if (!ended)
                name[n++] = c;
        }
    }
    name[n] = '\0';
}

/* W3C_SetLook(slot, 12 ints): an item name packed by the scripts (docs/re/witcherscript-api.md, "Puppet appearance"). */
static void native_set_look(void *ctx, void *frame, void *result)
{
    (void)ctx;
    (void)result;
    int slot = read_int_parameter(frame);
    char name[W3C_LOOK_NAME + 1];
    read_packed_name(frame, W3C_LOOK_NAME / 4, name);
    net_set_look(slot, name);
    return_void(frame);
}

/* W3C_SendReward(to, 10 ints): as W3C_SendEvent for a REWARD event; the reward name is packed like W3C_SetLook's */
static void native_send_reward(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int to = read_int_parameter(frame);
    char name[W3C_EVENT_NAME + 1];
    read_packed_name(frame, W3C_EVENT_NAME / 4, name);
    return_int(frame, result, net_send_reward(to, name));
}

/* W3C_SendItem(to, key, a, b, c, 10 ints): an ITEM event (net_send_item; key 0 = any stream), the name packed as
 * W3C_SendReward's (all 0 for none) */
static void native_send_item(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int to = read_int_parameter(frame);
    int key = read_int_parameter(frame);
    int a = read_int_parameter(frame);
    int b = read_int_parameter(frame);
    int c = read_int_parameter(frame);
    char name[W3C_EVENT_NAME + 1];
    read_packed_name(frame, W3C_EVENT_NAME / 4, name);
    return_int(frame, result, net_send_item(to, key, a, b, c, name));
}

static void native_peer_look(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_peer_look(read_int_parameter(frame)));
}

/* name: a LOOK item or an EVENT (REWARD, ITEM) name, printable ASCII of at most W3C_LOOK_NAME bytes */
_Static_assert(W3C_EVENT_NAME <= W3C_LOOK_NAME, "return_ascii_name sizes for the longer name");
static void return_ascii_name(void *frame, void *result, const char *name)
{
    wchar_t wide[W3C_LOOK_NAME + 1];
    size_t i = 0;
    for (; name[i] != '\0'; i++) {
        wide[i] = (wchar_t)(unsigned char)name[i]; /* printable ASCII (protocol.h), so widening is exact */
    }
    wide[i] = L'\0';
    return_name_from_string(frame, result, wide);
}

static void native_peer_item(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int id = read_int_parameter(frame);
    int slot = read_int_parameter(frame);
    char name[W3C_LOOK_NAME + 1];
    net_peer_item(id, slot, name);
    return_ascii_name(frame, result, name);
}

/* W3C_EventName(): name, the name of the event W3C_NextEvent took (REWARD, ITEM GIVE or PART; "" when none) */
static void native_event_name(void *ctx, void *frame, void *result)
{
    (void)ctx;
    char name[W3C_EVENT_NAME + 1];
    net_event_name(name);
    return_ascii_name(frame, result, name);
}

/* W3C_Join(q0, q1, q2, q3): the session code as four 16-bit quarters, q0 the highest (scripts have no shifts). */
static void native_join(void *ctx, void *frame, void *result)
{
    (void)ctx;
    (void)result;
    uint64_t c = 0;
    for (int i = 0; i < 4; i++) {
        c = c << 16 | ((unsigned)read_int_parameter(frame) & 0xFFFFu);
    }
    net_join(c);
    return_void(frame);
}

static void native_leave(void *ctx, void *frame, void *result)
{
    (void)ctx;
    (void)result;
    net_leave();
    return_void(frame);
}

static void native_new_session(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_new_session());
}

static void native_code_quarter(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_code_quarter(read_int_parameter(frame)));
}

/* W3C_PwBegin(): int, 1 when typing the session password started (the plugin reads the keyboard until Enter or Esc) */
static void native_pw_begin(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, pw_begin());
}

/* W3C_PwState(): int, PW_* of pwinput.h */
static void native_pw_state(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, pw_state());
}

/* W3C_PwAck(): the outcome was shown, the state goes back to idle */
static void native_pw_ack(void *ctx, void *frame, void *result)
{
    (void)ctx;
    (void)result;
    pw_ack();
    return_void(frame);
}

/* W3C_PwLen(): int, characters typed so far (0 when not typing) */
static void native_pw_len(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, pw_length());
}

/* W3C_PwChar(i: int): int, code point i of the typed text (the screen shows the password as typed) */
static void native_pw_char(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, (int)pw_char(read_int_parameter(frame)));
}

/* W3C_PwTest(which: int): scenario pw_input only, types keys into the game window */
static void native_pw_test(void *ctx, void *frame, void *result)
{
    (void)ctx;
    (void)result;
    int which = read_int_parameter(frame);
    if (strcmp(scenario, "pw_input") == 0) {
        pw_test_type(which);
    }
    return_void(frame);
}

static void native_set_open(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_set_open(read_int_parameter(frame)));
}

static void native_list_worlds(void *ctx, void *frame, void *result)
{
    (void)ctx;
    (void)result;
    net_list_worlds();
    return_void(frame);
}

static void native_worlds(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_worlds());
}

static void native_world(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int i = read_int_parameter(frame);
    int field = read_int_parameter(frame);
    return_int(frame, result, net_world(i, field));
}

static void native_join_world(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_join_world(read_int_parameter(frame)));
}

static void native_net_ready(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, net_ready());
}

/* W3C_Voice(mode, key, volume, mute: int): int, 1 when the values are in range and taken (client/voice.h) */
static void native_voice(void *ctx, void *frame, void *result)
{
    (void)ctx;
    int mode = read_int_parameter(frame);
    int key = read_int_parameter(frame);
    int volume = read_int_parameter(frame);
    int mute = read_int_parameter(frame);
    return_int(frame, result, voice_set(mode, key, volume, mute));
}

/* W3C_VoiceCleared(): int, the mute bits the plugin dropped because the slot changed member (client/voice.h) */
static void native_voice_cleared(void *ctx, void *frame, void *result)
{
    (void)ctx;
    return_int(frame, result, voice_cleared());
}

/* W3C_Listener(heading: float): the camera heading in degrees, every frame */
static void native_listener(void *ctx, void *frame, void *result)
{
    (void)ctx;
    (void)result;
    voice_listener(read_float_parameter(frame));
    return_void(frame);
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
        {"W3C_SetMobs", native_set_mobs},
        {"W3C_SetMob", native_set_mob},
        {"W3C_MobSeq", native_mob_seq},
        {"W3C_MobInt", native_mob_int},
        {"W3C_MobF", native_mob_f},
        {"W3C_SendEvent", native_send_event},
        {"W3C_SendReward", native_send_reward},
        {"W3C_SendEventOn", native_send_event_on},
        {"W3C_SendItem", native_send_item},
        {"W3C_EventKey", native_event_key},
        {"W3C_PeerMember", native_peer_member},
        {"W3C_NextEvent", native_next_event},
        {"W3C_EventField", native_event_field},
        {"W3C_EventName", native_event_name},
        {"W3C_Status", native_status},
        {"W3C_BackupDone", native_backup_done},
        {"W3C_Rtt", native_rtt},
        {"W3C_PlayerId", native_player_id},
        {"W3C_PeerSeq", native_peer_seq},
        {"W3C_KeepState", native_keep_state},
        {"W3C_Peer", native_peer},
        {"W3C_SetLook", native_set_look},
        {"W3C_PeerLook", native_peer_look},
        {"W3C_PeerItem", native_peer_item},
        {"W3C_Join", native_join},
        {"W3C_Leave", native_leave},
        {"W3C_NewSession", native_new_session},
        {"W3C_CodeQuarter", native_code_quarter},
        {"W3C_SetOpen", native_set_open},
        {"W3C_ListWorlds", native_list_worlds},
        {"W3C_Worlds", native_worlds},
        {"W3C_World", native_world},
        {"W3C_JoinWorld", native_join_world},
        {"W3C_NetReady", native_net_ready},
        {"W3C_Voice", native_voice},
        {"W3C_VoiceCleared", native_voice_cleared},
        {"W3C_Listener", native_listener},
        {"W3C_PwBegin", native_pw_begin},
        {"W3C_PwState", native_pw_state},
        {"W3C_PwLen", native_pw_len},
        {"W3C_PwChar", native_pw_char},
        {"W3C_PwAck", native_pw_ack},
        {"W3C_PwTest", native_pw_test},
    };
    for (size_t i = 0; i < sizeof natives / sizeof *natives; i++) {
        if (!register_native(natives[i].name, natives[i].impl)) {
            return fail("register failed: ", natives[i].name);
        }
    }
    log_line("bridge ok api %u", (unsigned)version);
    return 0;
}
