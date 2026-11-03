#include "../Sources/Audio/NativeDSP.h"
#include <assert.h>
#include <float.h>
#include <math.h>
#include <stdio.h>
#include <pthread.h>

static void run(MSMAudioPipe *p, float l, float r, float *outL, float *outR) {
    float input[512];
    for (int i = 0; i < 256; ++i) { input[2*i] = l; input[2*i+1] = r; }
    msm_push(p, input, input+1, 256, 2);
    msm_render(p, outL, outR, 256, 1);
}
static double energy(float db, double frequency) {
    MSMAudioPipe *p = msm_create(48000);
    msm_set_playback(p, true); msm_set_band(p, 5, db);
    float input[256], left[256], right[256]; double result = 0;
    for (int block = 0; block < 150; ++block) {
        for (int i = 0; i < 256; ++i) input[i] = (float)(0.02 * sin(2 * 3.141592653589793 * frequency * (block*256+i) / 48000));
        msm_push(p, input, input, 256, 1); msm_render(p, left, right, 256, 1);
        if (block > 100) for (int i = 0; i < 256; ++i) result += left[i] * left[i];
    }
    msm_destroy(p); return result;
}
static void *producer(void *context) {
    MSMAudioPipe *p = context; float input[256];
    for (int i = 0; i < 256; ++i) input[i] = 0.1f;
    for (int i = 0; i < 20000; ++i) { msm_push(p, input, input, 256, 1); msm_set_gain(p, (i % 200) / 100.0f); }
    return NULL;
}
static void eqReturnToFlat(void) {
    // Exercise the slowest band: returning to identity must preserve its decay,
    // then settle back to transparent stereo output (including interleaved IO).
    const double rates[] = {8000, 44100, 48000, 96000, 384000};
    for (unsigned rate = 0; rate < sizeof(rates) / sizeof(rates[0]); ++rate) {
        MSMAudioPipe *p = msm_create(rates[rate]);
        msm_set_playback(p, true);
        msm_set_band(p, 0, 12);
        float input[512], output[512];
        for (int block = 0; block < 1200; ++block) {
            if (block == 100) msm_set_band(p, 0, 0);
            if (block == 700) msm_set_band(p, 0, -6); // Reactivate a bypassed band.
            if (block == 800) msm_set_band(p, 0, 0);
            for (int i = 0; i < 256; ++i) {
                input[2*i] = (float)(0.02 * sin(2 * 3.141592653589793 * 32 * (block*256+i) / rates[rate]));
                input[2*i+1] = -0.5f * input[2*i];
            }
            msm_push(p, input, input+1, 256, 2);
            msm_render(p, output, output+1, 256, 2);
            for (int i = 0; i < 512; ++i) {
                assert(isfinite(output[i]));
                if (block == 1199) assert(fabsf(output[i] - input[i]) < 0.00002f);
            }
        }
        msm_destroy(p);
    }
}
int main(void) {
    eqReturnToFlat();
    assert(msm_create(NAN) == NULL && msm_create(0) == NULL);
    MSMAudioPipe *p = msm_create(48000); assert(p);
    float left[256], right[256];
    run(p, 0.2f, -0.1f, left, right);
    assert(msm_has_signal(p));
    for (int i = 0; i < 256; ++i) assert(left[i] == 0 && right[i] == 0); // Preflight must be silent.
    msm_set_playback(p, true);
    for (int i = 0; i < 50; ++i) run(p, 0.2f, -0.1f, left, right);
    assert(fabsf(left[255] - 0.2f) < 0.0001f && fabsf(right[255] + 0.1f) < 0.0001f);
    msm_set_gain(p, 0);
    for (int i = 0; i < 50; ++i) run(p, 0.2f, -0.1f, left, right);
    assert(fabsf(left[255]) < 0.00001f); // Mute settles without a discontinuity.
    msm_set_gain(p, 1); msm_set_balance(p, 1);
    for (int i = 0; i < 50; ++i) run(p, 0.2f, 0.2f, left, right);
    assert(fabsf(left[255]) < 0.00001f && fabsf(right[255] - 0.2f) < 0.0001f);
    msm_set_balance(p, 0); msm_set_gain(p, 2);
    for (int i = 0; i < 80; ++i) {
        run(p, 4, -4, left, right);
        for (int j = 0; j < 256; ++j) assert(isfinite(left[j]) && fabsf(left[j]) <= 0.97001f && fabsf(right[j]) <= 0.97001f);
    }
    run(p, NAN, INFINITY, left, right);
    for (int j = 0; j < 256; ++j) assert(isfinite(left[j]) && isfinite(right[j]));
    run(p, FLT_MAX, -FLT_MAX, left, right);
    for (int j = 0; j < 256; ++j) assert(isfinite(left[j]) && fabsf(left[j]) <= 0.97001f);
    msm_render(p, left, right, 256, 1); assert(msm_underruns(p) > 0);
    msm_destroy(p);
    double flat = energy(0, 1000), boosted = energy(6, 1000), cut = energy(-6, 1000);
    assert(boosted / flat > 3.8 && boosted / flat < 4.2); // +6 dB at the band center.
    assert(cut / flat > 0.24 && cut / flat < 0.26);
    p = msm_create(44100); msm_set_playback(p, true);
    pthread_t thread; assert(pthread_create(&thread, NULL, producer, p) == 0);
    for (int i = 0; i < 20000; ++i) {
        msm_render(p, left, right, 256, 1);
        for (int j = 0; j < 256; ++j) assert(isfinite(left[j]) && fabsf(left[j]) <= 0.97001f);
    }
    pthread_join(thread, NULL); msm_destroy(p);
    puts("DSP checks passed: preflight, stereo, gain, mute, balance, limiter, invalid input, underrun, EQ response, concurrent ring wrap.");
}
