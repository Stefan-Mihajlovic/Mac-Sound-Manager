#ifndef MSM_NATIVE_DSP_H
#define MSM_NATIVE_DSP_H
#include <stdint.h>
#include <stdbool.h>

// This module belongs exclusively to the macOS app. No shared desktop engine.
typedef struct MSMAudioPipe MSMAudioPipe;
MSMAudioPipe *msm_create(double sampleRate);
void msm_destroy(MSMAudioPipe *pipe);
void msm_set_gain(MSMAudioPipe *pipe, float gain);
void msm_set_band(MSMAudioPipe *pipe, int band, float decibels);
void msm_set_balance(MSMAudioPipe *pipe, float balance);
void msm_set_playback(MSMAudioPipe *pipe, bool enabled);
void msm_push(MSMAudioPipe *pipe, const float *left, const float *right, uint32_t frames, uint32_t stride);
void msm_render(MSMAudioPipe *pipe, float *left, float *right, uint32_t frames, uint32_t stride);
float msm_peak(MSMAudioPipe *pipe);
bool msm_has_signal(MSMAudioPipe *pipe);
uint64_t msm_underruns(MSMAudioPipe *pipe);
#endif
