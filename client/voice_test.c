/* Opus round trip with the voice settings (docs/tickets/m9-voice.md, V1): 1 s of a 440 Hz tone in 40 ms frames. */
#undef NDEBUG
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

#include "opus.h"

#define RATE 48000
#define FRAME 1920

int main(void)
{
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
