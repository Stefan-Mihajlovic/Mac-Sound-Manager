#include "NativeDSP.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>

#define CAPACITY 16384u
#define BANDS 10
typedef struct { double b0, b1, b2, a1, a2, z1[2], z2[2]; float db; } Biquad;
struct MSMAudioPipe {
    float ring[CAPACITY][2];
    _Atomic uint64_t readIndex, writeIndex, underruns;
    _Atomic float gain, balance, bands[BANDS], peak;
    _Atomic bool playback, signal;
    double sampleRate;
    float smoothing, release;
    float smoothGain, smoothBalance, limiterGain;
    Biquad filters[BANDS];
};
static const double frequencies[BANDS] = {32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000};
static float bounded(float x, float lo, float hi) { return isfinite(x) ? fminf(hi, fmaxf(lo, x)) : lo; }
MSMAudioPipe *msm_create(double rate) {
    if (!isfinite(rate) || rate < 8000 || rate > 384000) return NULL;
    MSMAudioPipe *p = calloc(1, sizeof(*p));
    if (!p) return NULL;
    p->sampleRate = rate;
    p->smoothing = (float)(1 - exp(-1 / (rate * 0.010)));
    p->release = (float)(1 - exp(-1 / (rate * 0.100)));
    atomic_init(&p->readIndex, 0); atomic_init(&p->writeIndex, 0);
    atomic_init(&p->underruns, 0); atomic_init(&p->gain, 1);
    atomic_init(&p->balance, 0); atomic_init(&p->peak, 0);
    atomic_init(&p->playback, false); atomic_init(&p->signal, false);
    p->limiterGain = 1;
    for (int i = 0; i < BANDS; ++i) { atomic_init(&p->bands[i], 0); p->filters[i].db = NAN; }
    return p;
}
void msm_destroy(MSMAudioPipe *p) { free(p); }
void msm_set_gain(MSMAudioPipe *p, float gain) { atomic_store_explicit(&p->gain, bounded(gain, 0, 2), memory_order_relaxed); }
void msm_set_band(MSMAudioPipe *p, int band, float db) { if (band >= 0 && band < BANDS) atomic_store_explicit(&p->bands[band], bounded(db, -12, 12), memory_order_relaxed); }
void msm_set_balance(MSMAudioPipe *p, float value) { atomic_store_explicit(&p->balance, bounded(value, -1, 1), memory_order_relaxed); }
void msm_set_playback(MSMAudioPipe *p, bool value) { atomic_store_explicit(&p->playback, value, memory_order_release); }
float msm_peak(MSMAudioPipe *p) { return atomic_load_explicit(&p->peak, memory_order_relaxed); }
bool msm_has_signal(MSMAudioPipe *p) { return atomic_load_explicit(&p->signal, memory_order_acquire); }
uint64_t msm_underruns(MSMAudioPipe *p) { return atomic_load_explicit(&p->underruns, memory_order_relaxed); }
void msm_push(MSMAudioPipe *p, const float *left, const float *right, uint32_t frames, uint32_t stride) {
    if (!left || !right || !stride) return;
    uint64_t w = atomic_load_explicit(&p->writeIndex, memory_order_relaxed);
    const uint64_t r = atomic_load_explicit(&p->readIndex, memory_order_acquire);
    uint32_t count = (uint32_t)fmin((double)frames, (double)(CAPACITY - (w - r)));
    bool signal = false;
    for (uint32_t i = 0; i < count; ++i) {
        float l = left[i * stride], rr = right[i * stride];
        l = isfinite(l) ? bounded(l, -16, 16) : 0; rr = isfinite(rr) ? bounded(rr, -16, 16) : 0;
        signal |= fabsf(l) > 0.00001f || fabsf(rr) > 0.00001f;
        p->ring[(w + i) % CAPACITY][0] = l;
        p->ring[(w + i) % CAPACITY][1] = rr;
    }
    atomic_store_explicit(&p->writeIndex, w + count, memory_order_release);
    if (signal) atomic_store_explicit(&p->signal, true, memory_order_release);
}
static void configure(Biquad *b, double frequency, double rate, float db) {
    double a = pow(10, db / 40.0), w = 2 * 3.141592653589793 * fmin(frequency, rate * 0.45) / rate;
    double alpha = sin(w) / 2.0, a0 = 1 + alpha / a;
    b->b0 = (1 + alpha * a) / a0; b->b1 = -2 * cos(w) / a0;
    b->b2 = (1 - alpha * a) / a0; b->a1 = b->b1; b->a2 = (1 - alpha / a) / a0;
    b->db = db;
}
static float filter(Biquad *b, float x, int c) {
    double y = b->b0 * x + b->z1[c];
    b->z1[c] = b->b1 * x - b->a1 * y + b->z2[c];
    b->z2[c] = b->b2 * x - b->a2 * y;
    if (fabs(b->z1[c]) < 1e-20) b->z1[c] = 0;
    if (fabs(b->z2[c]) < 1e-20) b->z2[c] = 0;
    return (float)y;
}
void msm_render(MSMAudioPipe *p, float *left, float *right, uint32_t frames, uint32_t stride) {
    if (!left || !right || !stride) return;
    uint64_t r = atomic_load_explicit(&p->readIndex, memory_order_relaxed);
    const uint64_t w = atomic_load_explicit(&p->writeIndex, memory_order_acquire);
    // Bound accumulated latency if the hardware clock drifts or the output stalls.
    if (w - r > 4096) r = w - 2048;
    const bool enabled = atomic_load_explicit(&p->playback, memory_order_acquire);
    const float target = atomic_load_explicit(&p->gain, memory_order_relaxed);
    const float balance = atomic_load_explicit(&p->balance, memory_order_relaxed);
    const float smoothing = p->smoothing;
    const float release = p->release;
    Biquad *active[BANDS];
    int activeCount = 0;
    for (int b = 0; b < BANDS; ++b) {
        float desired = atomic_load_explicit(&p->bands[b], memory_order_relaxed);
        float old = p->filters[b].db;
        // Slew coefficients over successive buffers rather than abruptly swapping filters.
        float db = isnan(old) ? desired : old + bounded(desired - old, -0.25f, 0.25f);
        if (db != old) configure(&p->filters[b], frequencies[b], p->sampleRate, db);
        Biquad *f = &p->filters[b];
        // A flat filter is identity only after its previous EQ tail has drained.
        // Keep that tail and coefficient slewing intact when returning to flat.
        if (db != 0 || f->z1[0] != 0 || f->z1[1] != 0 || f->z2[0] != 0 || f->z2[1] != 0)
            active[activeCount++] = f;
    }
    float peak = 0;
    bool underrun = false;
    for (uint32_t i = 0; i < frames; ++i) {
        float l = 0, rr = 0;
        if (r < w) { l = p->ring[r % CAPACITY][0]; rr = p->ring[r % CAPACITY][1]; ++r; }
        else underrun = true;
        p->smoothGain += (target - p->smoothGain) * smoothing;
        p->smoothBalance += (balance - p->smoothBalance) * smoothing;
        for (int b = 0; b < activeCount; ++b) { l = filter(active[b], l, 0); rr = filter(active[b], rr, 1); }
        l *= p->smoothGain * (1 - fmaxf(0, p->smoothBalance));
        rr *= p->smoothGain * (1 + fminf(0, p->smoothBalance));
        float maximum = fmaxf(fabsf(l), fabsf(rr));
        float desired = maximum > 0.97f ? 0.97f / maximum : 1;
        p->limiterGain = desired < p->limiterGain ? desired : p->limiterGain + (desired - p->limiterGain) * release;
        l = enabled ? l * p->limiterGain : 0; rr = enabled ? rr * p->limiterGain : 0;
        left[i * stride] = l; right[i * stride] = rr;
        peak = fmaxf(peak, fmaxf(fabsf(l), fabsf(rr)));
    }
    atomic_store_explicit(&p->readIndex, r, memory_order_release);
    atomic_store_explicit(&p->peak, peak, memory_order_relaxed);
    if (underrun && enabled) atomic_fetch_add_explicit(&p->underruns, 1, memory_order_relaxed);
}
