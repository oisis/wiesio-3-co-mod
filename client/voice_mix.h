#ifndef W3C_VOICE_MIX_H
#define W3C_VOICE_MIX_H

/* Pure voice maths, no Windows and no libm headers: distance gain, pan, the loss decision and the receiving AGC
 * (docs/tickets/m9-voice.md, section 6). voice_agc_run is adapted from nightreign-pvp mod/dll/voice.h, same author. */

#include <stdint.h>

#define VOICE_FULL_M 5.0f   /* full volume up to here */
#define VOICE_RANGE_M 40.0f /* silent from here */
#define VOICE_PAN_MAX 0.8f

/* Gain 0..1 of a speaker `dist` metres away; 0 in another area. */
static inline float voice_gain(float dist, int same_area)
{
    if (!same_area || !(dist < VOICE_RANGE_M)) { /* also NaN */
        return 0.0f;
    }
    return dist <= VOICE_FULL_M ? 1.0f : 1.0f - (dist - VOICE_FULL_M) / (VOICE_RANGE_M - VOICE_FULL_M);
}

/* Pan -1..1 (positive = right) of a speaker at offset (dx, dy) from a listener whose camera heading is `heading_deg`
 * (VecFromHeading: forward (-sin h, cos h), right (cos h, sin h)). 0 when the speaker is on top of the listener. */
static inline float voice_pan(float heading_deg, float dx, float dy)
{
    float h = heading_deg * 0.017453292f;
    float len = __builtin_sqrtf(dx * dx + dy * dy);
    if (!(len > 0.5f)) {
        return 0.0f;
    }
    return VOICE_PAN_MAX * (dx * __builtin_cosf(h) + dy * __builtin_sinf(h)) / len;
}

/* Constant-power 1 x 2 matrix for a pan. */
static inline void voice_pan_matrix(float pan, float out[2])
{
    out[0] = __builtin_sqrtf((1.0f - pan) * 0.5f);
    out[1] = __builtin_sqrtf((1.0f + pan) * 0.5f);
}

/* What to do with a frame, from the frame seq gap and the time since the speaker's last frame. A talk spurt after a pause
 * continues the seq (the sender counts only frames it sends), so a long pause is a new spurt, not a loss. */
enum voice_plc { VOICE_PLC_NONE, VOICE_PLC_CONCEAL, VOICE_PLC_RESET };
#define VOICE_PLC_MAX_MISSING 2
#define VOICE_PAUSE_MS 200

static inline enum voice_plc voice_plc(int have_last, uint16_t last_seq, uint16_t seq, uint32_t idle_ms, int *missing)
{
    *missing = 0;
    if (!have_last || idle_ms > VOICE_PAUSE_MS) {
        return VOICE_PLC_RESET;
    }
    *missing = (uint16_t)(seq - last_seq - 1u);
    if (*missing == 0) {
        return VOICE_PLC_NONE;
    }
    return *missing <= VOICE_PLC_MAX_MISSING ? VOICE_PLC_CONCEAL : VOICE_PLC_RESET;
}

/* Receiving-side automatic gain: the speech level is the RMS of 20 ms frames above the gate, smoothed (fast up, slow
 * down), and the gain takes it to the target; quiet frames keep the gain but are not brought above AGC_NOISE_DB; a
 * frame's gain never takes its peak past full scale. 10^(dB/20) is expf(dB * 0.115129255f). */
#define AGC_TARGET_DB -10.0f
#define AGC_MAX_DB 24.0f
#define AGC_MIN_DB -12.0f
#define AGC_GATE_DB -50.0f
#define AGC_NOISE_DB -40.0f
#define AGC_ATTACK_S 0.03f
#define AGC_RELEASE_S 1.0f

struct voice_agc {
    int primed;
    float lvl_db, agc_db, g; /* speech level; the gain toward the target; the last frame's applied gain (linear) */
};

static inline void voice_agc_run(struct voice_agc *a, int16_t *x, unsigned n, unsigned rate)
{
    unsigned fr = rate / 50;
    if (a->g <= 0) {
        a->g = 1;
    }
    for (unsigned at = 0; at < n; at += fr) {
        unsigned m = n - at < fr ? n - at : fr;
        int16_t *p = x + at;
        float e = 0, pk = 0;
        for (unsigned i = 0; i < m; i++) {
            float v = p[i];
            e += v * v;
            v = __builtin_fabsf(v);
            pk = v > pk ? v : pk;
        }
        float rms = __builtin_sqrtf(e / (float)m) / 32768.0f;
        float db = rms > 1e-6f ? 20 * __builtin_log10f(rms) : -120;
        if (db > AGC_GATE_DB) {
            if (!a->primed) {
                a->primed = 1;
                a->lvl_db = db;
            } else {
                a->lvl_db += (db - a->lvl_db) *
                             (1 - __builtin_expf(-(float)m / ((float)rate * (db > a->lvl_db ? AGC_ATTACK_S : AGC_RELEASE_S))));
            }
            float t = AGC_TARGET_DB - a->lvl_db;
            a->agc_db = t > AGC_MAX_DB ? AGC_MAX_DB : t < AGC_MIN_DB ? AGC_MIN_DB : t;
        }
        float g = __builtin_expf(a->agc_db * 0.115129255f);
        if (db <= AGC_GATE_DB && db > AGC_NOISE_DB - AGC_MAX_DB) {
            float cap = __builtin_expf((AGC_NOISE_DB - db) * 0.115129255f);
            g = g > cap ? cap : g;
        }
        if (pk * g > 32000) {
            g = 32000 / pk;
        }
        float gi = g < a->g ? g : a->g, step = (g - gi) / (float)m; /* down at once, up over the frame */
        for (unsigned i = 0; i < m; i++) {
            float v = p[i] * (gi += step);
            p[i] = (int16_t)(v >= 32767 ? 32767 : v <= -32768 ? -32768 : v < 0 ? v - 0.5f : v + 0.5f);
        }
        a->g = g;
    }
}

/* Mutes (bit 1 << id) and slot changes. `ignored` holds the bits a member change cleared while the page still sends them;
 * the effective mute is page & ~ignored. voice_mutes_sync runs every loop of the voice thread, whatever the mode, so a
 * bit the page dropped is forgotten even while voice is off. */
static inline int voice_mutes_sync(int *ignored, int page)
{
    *ignored &= page;
    return page & ~*ignored;
}

/* A member change in the slot of bit: 1 if it was muted (the mute stops applying to the newcomer). */
static inline int voice_mutes_changed(int *ignored, int page, int bit)
{
    if (!(page & ~*ignored & bit))
        return 0;
    *ignored |= bit;
    return 1;
}

#endif
