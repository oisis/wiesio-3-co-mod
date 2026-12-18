/* Proximity voice: one thread captures (waveIn), encodes (Opus), decodes what peers sent and plays it (XAudio2) with a
 * distance gain and a pan. Polling every 10 ms, no audio callbacks. Sealing and sending stay on the network thread
 * (net_voice_send). Adapted from nightreign-pvp mod/dll/voice.h, same author. */
#define COBJMACROS
#include <windows.h>
#include <math.h>
#include <mmsystem.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>
#include <xaudio2.h>

#include "log.h"
#include "net.h"
#include "opus.h"
#include "voice.h"
#include "voice_mix.h"

#define RATE 48000
#define FRAME (RATE / 1000 * W3C_VOICE_FRAME_MS) /* samples of one Opus frame */
#define CHUNK (RATE / 50)                        /* samples per XAudio2 buffer (20 ms) */
#define POOL 8
#define RING 32768                               /* samples per speaker, a power of two above VOICE_MAX_MS */
#define MAX_MS 400
#define PREBUFFER_MS 120
#define LOOP_MS 10
#define TAIL_MS 200                              /* the microphone stays on this long after the push-to-talk key is released */
#define PLAY_FRESH_MS 500                        /* our state older than this: playback gain 0 */
#define CAP_FRESH_MS 250                         /* capture needs a younger state ... */
#define CAP_STABLE_MS 1200                       /* ... that has been fresh this long (the options menu timer, 1 s, has applied the mode) */
#define RETRY_MS 2000                            /* between failed microphone opens */
#define LOG_MS 1000
#define DEAD_MS 1000                             /* an open microphone returns a buffer every 40 ms: none for this long is a dead device */
#define CAP_BUFFERS 4
#define SLOTS (W3C_MAX_PLAYERS + 1)              /* slot 0 is the loopback speaker, then one per player id */
#define OPUS_ENC_MEM 65536
#define OPUS_DEC_MEM 32768

/* Settings from the script thread, read by the voice thread. */
static _Atomic int cfg_mode, cfg_key, cfg_volume = 100, cfg_mute;
static _Atomic float listener_heading;
static _Atomic uint64_t listener_ms; /* 0 = never set */
static atomic_flag thread_started = ATOMIC_FLAG_INIT;

/* Everything below belongs to the voice thread. */
static IXAudio2 *xa;
/* Mute bits cleared by a member change: the page may still send them (its toggle stays on until the player turns it
 * off), so they stay ignored until the page drops them. Effective mute = cfg_mute & ~ignored. */
static int ignored;
static _Atomic int cleared; /* copy of ignored for the script thread, written by the voice thread only */
static unsigned out_channels = 2;
static _Alignas(16) char enc_mem[OPUS_ENC_MEM];
static _Alignas(16) char dec_mem[SLOTS][OPUS_DEC_MEM];

struct speaker {
    IXAudio2SourceVoice *src;
    struct voice_agc agc;
    unsigned wr, rd, next; /* ring counters (samples) and the next pool buffer */
    int playing;
    int have_seq, seen, failed; /* failed: the last source voice open failed, retry_ms is the wait */
    uint16_t last_seq;
    uint32_t heard_ms, changes, retry_ms, log_ms;
    float gain, pan;       /* applied to the source voice; pan 2 = the matrix is not set yet */
    float want_gain, want_pan, dist; /* for the log */
    unsigned frames, played; /* decoded frames received, XAudio2 buffers submitted, since the last log line */
};
static struct speaker spk[SLOTS];
static short ring[SLOTS][RING];
static short pool[SLOTS][POOL][CHUNK];

static OpusDecoder *decoder(int slot)
{
    return (OpusDecoder *)dec_mem[slot];
}

/* ---- playback ---- */

static void speaker_apply(struct speaker *s, float gain, float pan)
{
    if (s->src == NULL) {
        return;
    }
    if ((gain == 0) != (s->gain == 0) || fabsf(gain - s->gain) > 0.01f) {
        IXAudio2SourceVoice_SetVolume(s->src, gain, XAUDIO2_COMMIT_NOW);
        s->gain = gain;
    }
    if (out_channels >= 2 && fabsf(pan - s->pan) > 0.02f) {
        float mx[8] = {1, 1, 0, 0, 0, 0, 0, 0};
        voice_pan_matrix(pan, mx);
        IXAudio2SourceVoice_SetOutputMatrix(s->src, NULL, 1, out_channels, mx, XAUDIO2_COMMIT_NOW);
        s->pan = pan;
    }
}

static int speaker_open(struct speaker *s, uint32_t now)
{
    if (s->src != NULL) {
        return 1;
    }
    if (s->failed && (int32_t)(now - s->retry_ms) < 0) {
        return 0;
    }
    WAVEFORMATEX fmt = {WAVE_FORMAT_PCM, 1, RATE, RATE * 2, 2, 16, 0};
    HRESULT hr = IXAudio2_CreateSourceVoice(xa, &s->src, &fmt, 0, 2.0f, NULL, NULL, NULL);
    if (FAILED(hr)) {
        s->src = NULL;
        s->failed = 1;
        s->retry_ms = now + RETRY_MS;
        log_line("voice: source voice failed (0x%08lx)", (unsigned long)hr);
        return 0;
    }
    s->failed = 0;
    IXAudio2SourceVoice_Start(s->src, 0, XAUDIO2_COMMIT_NOW);
    s->gain = 1;
    s->pan = 2;
    return 1;
}

/* Drops what is buffered and the loss state: a new speaker, a pause the decoder must not bridge, voice off. */
static void speaker_flush(struct speaker *s, int slot)
{
    if (s->src != NULL) {
        IXAudio2SourceVoice_FlushSourceBuffers(s->src);
    }
    s->wr = s->rd = 0;
    s->playing = 0;
    s->have_seq = 0;
    memset(&s->agc, 0, sizeof s->agc);
    opus_decoder_ctl(decoder(slot), OPUS_RESET_STATE);
}

/* Decodes data (NULL, 0: conceal one lost frame) into the speaker's ring; returns the samples decoded. */
static int speaker_decode(struct speaker *s, int slot, const uint8_t *data, int len)
{
    static short pcm[FRAME];
    int n = opus_decode(decoder(slot), data, len, pcm, FRAME, 0);
    if (n <= 0) {
        return 0;
    }
    voice_agc_run(&s->agc, pcm, (unsigned)n, RATE);
    for (int i = 0; i < n; i++) {
        ring[slot][s->wr++ & (RING - 1)] = pcm[i];
    }
    if (s->wr - s->rd > RATE / 1000 * MAX_MS) {
        s->rd = s->wr - RATE / 1000 * MAX_MS;
    }
    return n;
}

static void speaker_play(struct speaker *s, int slot, uint16_t seq, const uint8_t *data, int len, uint32_t now)
{
    if (!speaker_open(s, now)) {
        return;
    }
    int missing;
    enum voice_plc plc = voice_plc(s->have_seq, s->last_seq, seq, now - s->heard_ms, &missing);
    if (plc == VOICE_PLC_RESET) {
        opus_decoder_ctl(decoder(slot), OPUS_RESET_STATE);
    }
    for (int i = 0; i < missing && plc == VOICE_PLC_CONCEAL; i++) {
        speaker_decode(s, slot, NULL, 0);
    }
    int decoded = speaker_decode(s, slot, data, len);
    s->last_seq = seq;
    s->have_seq = 1;
    s->heard_ms = now;
    if (decoded > 0) {
        s->frames++;
    }
}

/* Hands the ring to XAudio2 in 20 ms buffers once the prebuffer is there. */
static void speaker_feed(struct speaker *s, int slot, uint32_t now)
{
    if (s->src == NULL) {
        return;
    }
    XAUDIO2_VOICE_STATE st;
    IXAudio2SourceVoice_GetState(s->src, &st, XAUDIO2_VOICE_NOSAMPLESPLAYED);
    unsigned have = s->wr - s->rd;
    if (!s->playing && have < RATE / 1000 * PREBUFFER_MS && !(have && now - s->heard_ms > PREBUFFER_MS)) {
        return;
    }
    s->playing = 1;
    while (st.BuffersQueued < 4 && have) {
        unsigned n = have < CHUNK ? have : CHUNK;
        short *b = pool[slot][s->next++ % POOL];
        for (unsigned i = 0; i < n; i++) {
            b[i] = ring[slot][s->rd++ & (RING - 1)];
        }
        XAUDIO2_BUFFER xb = {0};
        xb.AudioBytes = n * 2;
        xb.pAudioData = (const BYTE *)b;
        if (FAILED(IXAudio2SourceVoice_SubmitSourceBuffer(s->src, &xb, NULL))) {
            break;
        }
        s->played++;
        st.BuffersQueued++;
        have -= n;
    }
    if (!have && !st.BuffersQueued) {
        s->playing = 0; /* ran dry: the next words wait for the prebuffer again */
    }
}

/* ---- receive ---- */

/* A slot whose membership changed belongs to another player: its buffered audio goes, and so does its mute. */
static void sync_member(int id, const struct net_voice_peer *peer, int page)
{
    struct speaker *s = &spk[id];
    if (!s->seen) {
        s->seen = 1;
        s->changes = peer->changes;
        return;
    }
    if (peer->changes == s->changes) {
        return;
    }
    s->changes = peer->changes;
    speaker_flush(s, id);
    int bit = 1 << id;
    if (voice_mutes_changed(&ignored, page, bit)) {
        cleared = ignored;
        log_line("voice: p=%d changed, mute cleared", id);
    }
}

static float listener_forward_heading(const struct net_voice_self *self)
{
    uint64_t at = listener_ms;
    if (at != 0 && GetTickCount64() - at <= 1000) {
        return listener_heading;
    }
    return self->yaw; /* the scripts' heading of the player, same convention */
}

static void receive(uint32_t now)
{
    struct net_voice_self self;
    net_voice_self(&self);
    float heading = listener_forward_heading(&self);
    int page = cfg_mute;
    float volume = (float)cfg_volume / 100.0f;
    for (int id = 1; id <= W3C_MAX_PLAYERS; id++) {
        struct speaker *s = &spk[id];
        struct net_voice_peer peer;
        struct w3c_voice_frame f;
        while (net_voice_take(id, &f, &peer)) {
            sync_member(id, &peer, page);
            if (!(page & ~ignored & (1 << id))) {
                speaker_play(s, id, f.seq, f.data, f.len, now);
            }
        }
        sync_member(id, &peer, page);
        float dx = peer.x - self.x, dy = peer.y - self.y, dz = peer.z - self.z;
        s->dist = sqrtf(dx * dx + dy * dy + dz * dz);
        s->want_gain = voice_gain(s->dist, peer.alive && self.age_ms < PLAY_FRESH_MS && peer.area == self.area) * volume;
        if (page & ~ignored & (1 << id)) {
            s->want_gain = 0;
        }
        s->want_pan = voice_pan(heading, dx, dy);
        speaker_apply(s, s->want_gain, s->want_pan);
        if ((s->frames | s->played) != 0 && now - s->log_ms >= LOG_MS) {
            log_line("voice: p=%d frames=%u played=%u gain=%.2f pan=%.2f dist=%.1f", id, s->frames, s->played,
                     (double)s->want_gain, (double)s->want_pan, (double)s->dist);
            s->frames = 0;
            s->played = 0;
            s->log_ms = now;
        }
    }
}

/* ---- capture ---- */

static struct {
    HWAVEIN in;
    HANDLE event;
    WAVEHDR hdr[CAP_BUFFERS];
    short buf[CAP_BUFFERS][FRAME];
    int open;
    unsigned next;           /* the buffer that completes next */
    uint32_t want_ms;        /* when the key (or the open microphone) last asked for capture */
    uint32_t retry_ms;
    int tried;
    uint32_t done_ms;        /* when a buffer last came back */
    long last_err;           /* the last logged open failure, -1 after a success or a mode change */
    unsigned frames;         /* since the last log line */
    int peak;
    int loopback;
    uint32_t log_ms;
} cap;

static void capture_log(void)
{
    if (cap.frames == 0) {
        return;
    }
    if (cap.loopback) {
        log_line("voice: loopback frames=%u level=%d", cap.frames, cap.peak);
    } else {
        log_line("voice: tx frames=%u level=%d", cap.frames, cap.peak);
    }
    cap.frames = 0;
    cap.peak = 0;
}

static void capture_close(void)
{
    if (!cap.open) {
        return;
    }
    waveInStop(cap.in);
    waveInReset(cap.in);
    for (int i = 0; i < CAP_BUFFERS; i++) {
        waveInUnprepareHeader(cap.in, &cap.hdr[i], sizeof cap.hdr[i]);
    }
    waveInClose(cap.in);
    cap.open = 0;
    capture_log();
}

/* The wait before the next open, and one log line per distinct failure (not one every RETRY_MS). */
static void capture_failed(uint32_t now, MMRESULT r)
{
    cap.tried = 1; /* until the next press, or a success, a failure waits RETRY_MS */
    cap.retry_ms = now + RETRY_MS;
    if ((long)r != cap.last_err) {
        log_line("voice: mic unavailable (%u)", (unsigned)r);
        cap.last_err = (long)r;
    }
}

static void capture_open(uint32_t now)
{
    if (cap.event == NULL) {
        cap.event = CreateEventA(NULL, FALSE, FALSE, NULL);
    }
    WAVEFORMATEX fmt = {WAVE_FORMAT_PCM, 1, RATE, RATE * 2, 2, 16, 0};
    MMRESULT r = cap.event == NULL ? MMSYSERR_NOMEM
                                   : waveInOpen(&cap.in, WAVE_MAPPER, &fmt, (DWORD_PTR)cap.event, 0, CALLBACK_EVENT);
    if (r != MMSYSERR_NOERROR) {
        capture_failed(now, r);
        return;
    }
    for (int i = 0; i < CAP_BUFFERS && r == MMSYSERR_NOERROR; i++) {
        memset(&cap.hdr[i], 0, sizeof cap.hdr[i]);
        cap.hdr[i].lpData = (LPSTR)cap.buf[i];
        cap.hdr[i].dwBufferLength = sizeof cap.buf[i];
        r = waveInPrepareHeader(cap.in, &cap.hdr[i], sizeof cap.hdr[i]);
        if (r == MMSYSERR_NOERROR) {
            r = waveInAddBuffer(cap.in, &cap.hdr[i], sizeof cap.hdr[i]);
        }
    }
    if (r == MMSYSERR_NOERROR) {
        r = waveInStart(cap.in);
    }
    if (r != MMSYSERR_NOERROR) {
        capture_failed(now, r);
        cap.open = 1; /* capture_close releases what was prepared */
        capture_close();
        return;
    }
    cap.open = 1;
    cap.tried = 0;
    cap.last_err = -1;
    cap.done_ms = now;
    cap.next = 0;
    opus_encoder_ctl((OpusEncoder *)enc_mem, OPUS_RESET_STATE);
}

/* One captured frame: encoded, then sent to the network thread, or (loopback) played back through the pseudo speaker. */
static void capture_frame(const short *pcm, int mode, uint32_t now)
{
    static uint16_t loop_seq;
    uint8_t pkt[W3C_VOICE_OPUS_MAX];
    int n = opus_encode((OpusEncoder *)enc_mem, pcm, FRAME, pkt, sizeof pkt);
    if (n <= 0) {
        return;
    }
    if (mode == 3) {
        speaker_play(&spk[0], 0, loop_seq++, pkt, n, now);
        speaker_apply(&spk[0], 1.0f, 0.0f);
    } else if (!net_voice_send(pkt, n)) {
        return;
    }
    if (cap.frames == 0) {
        cap.log_ms = now;
    }
    cap.frames++;
    cap.loopback = mode == 3;
    for (int i = 0; i < FRAME; i++) {
        int v = pcm[i] < 0 ? -pcm[i] : pcm[i];
        cap.peak = v > cap.peak ? v : cap.peak;
    }
}

static int game_has_focus(void)
{
    DWORD pid = 0;
    HWND fg = GetForegroundWindow();
    if (fg != NULL) {
        GetWindowThreadProcessId(fg, &pid);
    }
    return pid == GetCurrentProcessId();
}

/* Loopback records always (a test mode); the others only while joined in a session, the game has the focus and our
 * state is young and has been young for CAP_STABLE_MS. Losing that closes the microphone at once. */
static int capture_eligible(int mode, uint32_t now)
{
    static int was_fresh;
    static uint32_t fresh_since;
    if (mode == 3) {
        return 1;
    }
    struct net_voice_self self;
    net_voice_self(&self);
    if (!self.joined) {
        was_fresh = 0;
        return 0;
    }
    if (self.age_ms > CAP_FRESH_MS) { /* a menu, the pause or a loading screen, where voice cannot be turned off by game input */
        was_fresh = 0;
        return 0;
    }
    if (!was_fresh) {
        was_fresh = 1;
        fresh_since = now;
    }
    return now - fresh_since >= CAP_STABLE_MS && game_has_focus();
}

static void capture_step(int mode, uint32_t now)
{
    if (!capture_eligible(mode, now)) {
        cap.tried = 0;
        capture_close(); /* no tail, pending buffers dropped */
    } else if (mode == 1 && (GetAsyncKeyState(cfg_key) & 0x8000) == 0) {
        cap.tried = 0;
        if (cap.open && now - cap.want_ms >= TAIL_MS) {
            capture_close();
        }
    } else {
        cap.want_ms = now;
        if (!cap.open && (!cap.tried || (int32_t)(now - cap.retry_ms) >= 0)) {
            capture_open(now);
        }
    }
    if (!cap.open) {
        return;
    }
    while (cap.hdr[cap.next].dwFlags & WHDR_DONE) {
        WAVEHDR *h = &cap.hdr[cap.next];
        if (h->dwBytesRecorded == sizeof cap.buf[0]) {
            capture_frame(cap.buf[cap.next], mode, now);
        }
        h->dwFlags &= ~(DWORD)WHDR_DONE;
        cap.done_ms = now;
        MMRESULT r = waveInAddBuffer(cap.in, h, sizeof *h);
        if (r != MMSYSERR_NOERROR) { /* a dead device: close it and wait before the next open */
            capture_close();
            capture_failed(now, r);
            return;
        }
        cap.next = (cap.next + 1) % CAP_BUFFERS;
    }
    if (now - cap.done_ms >= DEAD_MS) { /* no buffer returns any more (a device that went away) */
        capture_close();
        capture_failed(now, MMSYSERR_ERROR);
        return;
    }
    if (cap.frames != 0 && now - cap.log_ms >= LOG_MS) {
        capture_log();
        cap.log_ms = now;
    }
}

/* ---- thread ---- */

static int engine_start(char *why, size_t cap_why)
{
    OpusEncoder *enc = (OpusEncoder *)enc_mem;
    if (opus_encoder_get_size(1) > OPUS_ENC_MEM || opus_decoder_get_size(1) > OPUS_DEC_MEM ||
        opus_encoder_init(enc, RATE, 1, OPUS_APPLICATION_VOIP) != OPUS_OK) {
        snprintf(why, cap_why, "opus init failed");
        return 0;
    }
    opus_encoder_ctl(enc, OPUS_SET_BITRATE(24000));
    opus_encoder_ctl(enc, OPUS_SET_MAX_BANDWIDTH(OPUS_BANDWIDTH_WIDEBAND));
    opus_encoder_ctl(enc, OPUS_SET_COMPLEXITY(5));
    for (int i = 0; i < SLOTS; i++) {
        if (opus_decoder_init(decoder(i), RATE, 1) != OPUS_OK) {
            snprintf(why, cap_why, "opus init failed");
            return 0;
        }
    }
    HMODULE ole = LoadLibraryA("ole32.dll"); /* COM on this thread, in case the device lookup under XAudio2Create wants it */
    HRESULT(WINAPI * co_init)(void *, DWORD) = ole ? (void *)GetProcAddress(ole, "CoInitializeEx") : NULL;
    if (co_init != NULL) {
        co_init(NULL, COINIT_MULTITHREADED);
    }
    HMODULE xm = LoadLibraryA("xaudio2_9.dll");
    HRESULT(WINAPI * create)(IXAudio2 **, UINT32, XAUDIO2_PROCESSOR) = xm ? (void *)GetProcAddress(xm, "XAudio2Create") : NULL;
    if (create == NULL) {
        snprintf(why, cap_why, "xaudio2_9.dll %s", xm ? "has no XAudio2Create" : "not loaded");
        return 0;
    }
    IXAudio2MasteringVoice *master = NULL;
    HRESULT hr = create(&xa, 0, XAUDIO2_DEFAULT_PROCESSOR);
    if (SUCCEEDED(hr)) {
        hr = IXAudio2_CreateMasteringVoice(xa, &master, 0, 0, 0, NULL, NULL, AudioCategory_GameEffects);
    }
    if (FAILED(hr)) {
        snprintf(why, cap_why, "xaudio2 engine failed 0x%08lx", (unsigned long)hr);
        return 0; /* an engine that came up half stays as it is: never released, like a running one */
    }
    XAUDIO2_VOICE_DETAILS det = {0};
    IXAudio2MasteringVoice_GetVoiceDetails(master, &det);
    out_channels = det.InputChannels >= 1 && det.InputChannels <= 8 ? det.InputChannels : 2;
    log_line("voice: started (xaudio2 %u ch %u Hz, wavein %u devices)", out_channels, (unsigned)det.InputSampleRate,
             (unsigned)waveInGetNumDevs());
    return 1;
}

/* Voice off: the microphone is closed, nothing is sent, the source voices stop with their buffers gone. */
static void drain_peers(void)
{
    struct w3c_voice_frame f;
    struct net_voice_peer peer;
    for (int id = 1; id <= W3C_MAX_PLAYERS; id++) {
        while (net_voice_take(id, &f, &peer)) {
        }
    }
}

static void mode_changed(int old, int mode)
{
    cap.last_err = -1;
    cap.tried = 0;
    capture_close(); /* what was recorded under the old mode (loopback!) is never sent under the new one */
    if (old == 0) {
        drain_peers(); /* what queued while voice was off is stale */
    }
    if (mode != 3) {
        speaker_flush(&spk[0], 0);
    }
    for (int i = 0; i < SLOTS; i++) {
        if (spk[i].src == NULL) {
            continue;
        }
        if (mode == 0) {
            IXAudio2SourceVoice_Stop(spk[i].src, 0, XAUDIO2_COMMIT_NOW);
            speaker_flush(&spk[i], i);
        } else if (old == 0) {
            IXAudio2SourceVoice_Start(spk[i].src, 0, XAUDIO2_COMMIT_NOW);
        }
    }
}

static DWORD WINAPI voice_thread(LPVOID arg)
{
    (void)arg;
    char why[96];
    if (!engine_start(why, sizeof why)) {
        log_line("voice: NOT started (%s)", why);
        return 0;
    }
    int mode = 0;
    for (;;) {
        Sleep(LOOP_MS);
        int now_mode = cfg_mode;
        if (now_mode != mode) {
            mode_changed(mode, now_mode);
            mode = now_mode;
        }
        voice_mutes_sync(&ignored, cfg_mute); /* also while off: a bit the page dropped must not outlive it */
        cleared = ignored;
        if (mode == 0) {
            continue;
        }
        uint32_t now = GetTickCount();
        receive(now);
        capture_step(mode, now);
        for (int i = 0; i < SLOTS; i++) {
            speaker_feed(&spk[i], i, now);
        }
    }
}

/* ---- script thread ---- */

int voice_cleared(void)
{
    return cleared;
}

int voice_set(int mode, int key, int volume, int mute)
{
    if (mode < 0 || mode > 3 || key < 1 || key > 254 || volume < 25 || volume > 100 || (mute & ~(((1 << W3C_MAX_PLAYERS) - 1) << 1))) {
        return 0;
    }
    int changed = mode != cfg_mode || key != cfg_key || volume != cfg_volume || mute != cfg_mute;
    cfg_key = key;
    cfg_volume = volume;
    cfg_mute = mute;
    cfg_mode = mode;
    if (changed) {
        log_line("voice: mode %d key 0x%02x volume %d mute 0x%02x", mode, key, volume, mute);
    }
    if (mode != 0 && !atomic_flag_test_and_set(&thread_started)) {
        HANDLE h = CreateThread(NULL, 0, voice_thread, NULL, 0, NULL);
        if (h != NULL) {
            CloseHandle(h);
        } else {
            atomic_flag_clear(&thread_started); /* a later voice_set retries */
            log_line("voice: NOT started (thread %lu)", (unsigned long)GetLastError());
        }
    }
    return 1;
}

void voice_listener(float heading)
{
    if (isfinite(heading)) {
        listener_heading = heading;
        listener_ms = GetTickCount64();
    }
}
