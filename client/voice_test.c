/* Opus round trip with the voice settings (docs/tickets/m9-voice.md, V1): 1 s of a 440 Hz tone in 40 ms frames. */
#undef NDEBUG
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "opus.h"
#include "voice_mix.h"

#define RATE 48000
#define FRAME 1920

static void mix_test(void)
{
    /* gain: full to 5 m, linear to 0 at 40 m, none in another area */
    assert(voice_gain(0, 1) == 1.0f && voice_gain(5, 1) == 1.0f);
    assert(fabsf(voice_gain(22.5f, 1) - 0.5f) < 1e-6f);
    assert(voice_gain(40, 1) == 0.0f && voice_gain(50, 1) == 0.0f);
    assert(voice_gain(1, 0) == 0.0f && voice_gain(NAN, 1) == 0.0f);
    /* pan: heading 0 faces +Y (north), right is +X (east); heading -90 faces east, right is south */
    assert(fabsf(voice_pan(0, 10, 0) - 0.8f) < 1e-5f);
    assert(fabsf(voice_pan(0, -10, 0) + 0.8f) < 1e-5f);
    assert(fabsf(voice_pan(0, 0, 10)) < 1e-5f && fabsf(voice_pan(0, 0, -10)) < 1e-5f);
    assert(voice_pan(-90, 0, -10) > 0.79f && voice_pan(-90, 0, 10) < -0.79f);
    assert(voice_pan(90, 0, 10) > 0.79f); /* facing west, north is on the right */
    assert(voice_pan(0, 0.1f, 0.1f) == 0.0f); /* on top of the listener */
    float m[2];
    voice_pan_matrix(0, m);
    assert(fabsf(m[0] - m[1]) < 1e-6f && fabsf(m[0] * m[0] + m[1] * m[1] - 1) < 1e-5f);
    voice_pan_matrix(0.8f, m);
    assert(m[1] > m[0] && fabsf(m[0] * m[0] + m[1] * m[1] - 1) < 1e-5f);
    /* loss: in order, 1-2 lost = conceal, more = reset; a pause or a first frame = reset; the seq wraps */
    int missing;
    assert(voice_plc(1, 10, 11, 40, &missing) == VOICE_PLC_NONE && missing == 0);
    assert(voice_plc(1, 10, 12, 80, &missing) == VOICE_PLC_CONCEAL && missing == 1);
    assert(voice_plc(1, 10, 13, 120, &missing) == VOICE_PLC_CONCEAL && missing == 2);
    assert(voice_plc(1, 10, 14, 160, &missing) == VOICE_PLC_RESET);
    assert(voice_plc(1, 65535, 1, 80, &missing) == VOICE_PLC_CONCEAL && missing == 1);
    assert(voice_plc(1, 10, 11, 1000, &missing) == VOICE_PLC_RESET);
    assert(voice_plc(0, 0, 5, 0, &missing) == VOICE_PLC_RESET);
}

static double rms_db(const short *x, int n)
{
    double e = 0;
    for (int i = 0; i < n; i++) {
        e += (double)x[i] * x[i];
    }
    return 20 * log10(sqrt(e / n) / 32768.0);
}

static void agc_test(void)
{
    enum { N = RATE / 50 * 150 }; /* 3 s of a 300 Hz tone */
    static short x[N];
    /* amplitude, expected level of the last 0.5 s: quiet speech is raised by at most AGC_MAX_DB, the rest meets the target */
    static const double cases[][2] = {{300, -43.2 + 24}, {3000, -10}, {30000, -10}};
    for (int c = 0; c < 3; c++) {
        struct voice_agc a = {0};
        for (int i = 0; i < N; i++) {
            x[i] = (short)(cases[c][0] * sin(2 * 3.14159265358979 * 300.0 * i / RATE));
        }
        voice_agc_run(&a, x, N, RATE);
        double db = rms_db(x + N - RATE / 2, RATE / 2);
        int peak = 0;
        for (int i = 0; i < N; i++) {
            peak = abs(x[i]) > peak ? abs(x[i]) : peak;
        }
        printf("voice_test: agc amp %.0f -> %.1f dBFS, peak %d\n", cases[c][0], db, peak);
        assert(fabs(db - cases[c][1]) < 1.5 && peak <= 32000);
    }
}

int main(void)
{
    mix_test();
    agc_test();
    static char enc_mem[65536], dec_mem[32768];
    static short in[RATE], out[RATE];
    unsigned char pkt[160];
    assert(opus_encoder_get_size(1) <= (int)sizeof enc_mem && opus_decoder_get_size(1) <= (int)sizeof dec_mem);
    OpusEncoder *enc = (OpusEncoder *)enc_mem;
    OpusDecoder *dec = (OpusDecoder *)dec_mem;
    assert(opus_encoder_init(enc, RATE, 1, OPUS_APPLICATION_VOIP) == OPUS_OK);
    assert(opus_decoder_init(dec, RATE, 1) == OPUS_OK);
    assert(opus_encoder_ctl(enc, OPUS_SET_BITRATE(24000)) == OPUS_OK);
    assert(opus_encoder_ctl(enc, OPUS_SET_MAX_BANDWIDTH(OPUS_BANDWIDTH_WIDEBAND)) == OPUS_OK);
    assert(opus_encoder_ctl(enc, OPUS_SET_COMPLEXITY(5)) == OPUS_OK);
    assert(strcmp(opus_get_version_string(), "libopus 1.6.1") == 0);
    for (int i = 0; i < RATE; i++)
        in[i] = (short)(8000.0 * sin(2 * 3.14159265358979 * 440.0 * i / RATE));
    for (int f = 0; f < RATE / FRAME; f++) {
        int n = opus_encode(enc, in + f * FRAME, FRAME, pkt, sizeof pkt);
        assert(n > 0 && n <= 160);
        assert(opus_decode(dec, pkt, n, out + f * FRAME, FRAME, 0) == FRAME);
    }
    /* skip the first 200 ms (encoder look-ahead and start-up) */
    double ein = 0, eout = 0;
    int crossings = 0;
    for (int i = RATE / 5; i < RATE; i++) {
        ein += (double)in[i] * in[i];
        eout += (double)out[i] * out[i];
        crossings += (out[i - 1] < 0) != (out[i] < 0);
    }
    double db = 10 * log10(eout / ein), hz = crossings / 2.0 / 0.8;
    printf("voice_test: level %+.2f dB, %.0f Hz\n", db, hz);
    assert(fabs(db) < 3.0);
    assert(hz > 430 && hz < 450);
    /* a lost frame: concealment returns a frame */
    assert(opus_decode(dec, NULL, 0, out, FRAME, 0) == FRAME);
    printf("voice_test: ok\n");
    return 0;
}
