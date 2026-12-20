#include "game.h"

#include <math.h>
#include <stdlib.h>
#include <stdbool.h>
#include <string.h>

void audio_shutdown(void);

#define AUDIO_RATE 22050

static Sound g_sounds[SND_COUNT];
static bool g_soundsLoaded[SND_COUNT];
static bool g_audioReady = false;
static bool g_audioEnabled = true;
static unsigned int g_noiseState = 0x1234567u;

static unsigned int next_noise(void) {
    g_noiseState = g_noiseState * 1664525u + 1013904223u;
    return g_noiseState;
}

static float noise_signed(void) {
    return ((float)(next_noise() >> 8) / 8388608.0f) - 1.0f;
}

static Wave make_wave(const short *samples, int count) {
    Wave wave;
    wave.frameCount = (unsigned int)count;
    wave.sampleRate = AUDIO_RATE;
    wave.sampleSize = 16;
    wave.channels = 1;
    wave.data = malloc((size_t)count * sizeof(short));
    if (wave.data) {
        memcpy(wave.data, samples, (size_t)count * sizeof(short));
    }
    return wave;
}

static short *alloc_samples(float duration, int *countOut) {
    int count = (int)(duration * (float)AUDIO_RATE);
    if (count < 16) { count = 16; }
    short *samples = (short *)malloc((size_t)count * sizeof(short));
    if (!samples) { return NULL; }
    memset(samples, 0, (size_t)count * sizeof(short));
    *countOut = count;
    return samples;
}

static short quantize(float value) {
    if (value > 1.0f) { value = 1.0f; }
    if (value < -1.0f) { value = -1.0f; }
    return (short)(value * 30000.0f);
}

static Wave wave_shoot(void) {
    int count = 0;
    short *s = alloc_samples(0.16f, &count);
    if (!s) { return (Wave){ 0 }; }
    for (int i = 0; i < count; i++) {
        float t = (float)i / (float)AUDIO_RATE;
        float env = expf(-t * 26.0f);
        float body = sinf(6.2831853f * (150.0f - 400.0f * t) * t);
        float crack = noise_signed();
        s[i] = quantize((crack * 0.55f + body * 0.55f) * env);
    }
    Wave w = make_wave(s, count);
    free(s);
    return w;
}

static Wave wave_hit(void) {
    int count = 0;
    short *s = alloc_samples(0.10f, &count);
    if (!s) { return (Wave){ 0 }; }
    for (int i = 0; i < count; i++) {
        float t = (float)i / (float)AUDIO_RATE;
        float env = expf(-t * 34.0f);
        float tone = sinf(6.2831853f * (1250.0f + 900.0f * t) * t);
        s[i] = quantize((tone * 0.6f + noise_signed() * 0.2f) * env);
    }
    Wave w = make_wave(s, count);
    free(s);
    return w;
}

static Wave wave_pickup(void) {
    int count = 0;
    short *s = alloc_samples(0.42f, &count);
    if (!s) { return (Wave){ 0 }; }
    for (int i = 0; i < count; i++) {
        float t = (float)i / (float)AUDIO_RATE;
        float env = expf(-t * 5.5f);
        float freq = t < 0.16f ? 620.0f : 930.0f;
        float tone = sinf(6.2831853f * freq * t);
        float shimmer = sinf(6.2831853f * (freq * 2.01f) * t) * 0.3f;
        s[i] = quantize((tone + shimmer) * env * 0.55f);
    }
    Wave w = make_wave(s, count);
    free(s);
    return w;
}

static Wave wave_hurt(void) {
    int count = 0;
    short *s = alloc_samples(0.32f, &count);
    if (!s) { return (Wave){ 0 }; }
    for (int i = 0; i < count; i++) {
        float t = (float)i / (float)AUDIO_RATE;
        float env = expf(-t * 9.0f);
        float low = sinf(6.2831853f * (160.0f - 70.0f * t) * t);
        s[i] = quantize((low * 0.7f + noise_signed() * 0.25f) * env);
    }
    Wave w = make_wave(s, count);
    free(s);
    return w;
}

static Wave wave_kill(void) {
    int count = 0;
    short *s = alloc_samples(0.40f, &count);
    if (!s) { return (Wave){ 0 }; }
    for (int i = 0; i < count; i++) {
        float t = (float)i / (float)AUDIO_RATE;
        float env = expf(-t * 6.0f);
        float freq = 700.0f - 480.0f * (t / 0.40f);
        float tone = sinf(6.2831853f * freq * t);
        float square = tone > 0.0f ? 0.4f : -0.4f;
        s[i] = quantize((tone * 0.5f + square) * env);
    }
    Wave w = make_wave(s, count);
    free(s);
    return w;
}

static Wave wave_reload(void) {
    int count = 0;
    short *s = alloc_samples(0.30f, &count);
    if (!s) { return (Wave){ 0 }; }
    for (int i = 0; i < count; i++) {
        float t = (float)i / (float)AUDIO_RATE;
        float env = 0.0f;
        if (t < 0.08f) { env = expf(-t * 90.0f); }
        else if (t > 0.18f && t < 0.28f) { env = expf(-(t - 0.18f) * 80.0f); }
        s[i] = quantize(noise_signed() * env * 0.8f);
    }
    Wave w = make_wave(s, count);
    free(s);
    return w;
}

static Wave wave_win(void) {
    int count = 0;
    short *s = alloc_samples(1.10f, &count);
    if (!s) { return (Wave){ 0 }; }
    const float notes[5] = { 523.25f, 659.25f, 783.99f, 1046.5f, 1318.5f };
    for (int i = 0; i < count; i++) {
        float t = (float)i / (float)AUDIO_RATE;
        int step = (int)(t / 0.18f);
        if (step > 4) { step = 4; }
        float local = t - (float)step * 0.18f;
        float env = expf(-local * 7.0f) * expf(-t * 1.2f);
        float tone = sinf(6.2831853f * notes[step] * t);
        float harm = sinf(6.2831853f * notes[step] * 2.0f * t) * 0.25f;
        s[i] = quantize((tone + harm) * env * 0.5f);
    }
    Wave w = make_wave(s, count);
    free(s);
    return w;
}

static Wave wave_pulse(void) {
    int count = 0;
    short *s = alloc_samples(0.55f, &count);
    if (!s) { return (Wave){ 0 }; }
    for (int i = 0; i < count; i++) {
        float t = (float)i / (float)AUDIO_RATE;
        float env = expf(-t * 5.0f) * (t < 0.03f ? t / 0.03f : 1.0f);
        float sweep = 105.0f - 70.0f * (t / 0.55f);
        float low = sinf(6.2831853f * sweep * t);
        float mid = sinf(6.2831853f * (sweep * 2.7f) * t) * 0.35f;
        float air = noise_signed() * 0.18f;
        s[i] = quantize((low * 0.75f + mid + air) * env * 0.75f);
    }
    Wave w = make_wave(s, count);
    free(s);
    return w;
}

static Wave wave_empty(void) {
    int count = 0;
    short *s = alloc_samples(0.07f, &count);
    if (!s) { return (Wave){ 0 }; }
    for (int i = 0; i < count; i++) {
        float t = (float)i / (float)AUDIO_RATE;
        float env = expf(-t * 95.0f);
        s[i] = quantize(noise_signed() * env * 0.5f);
    }
    Wave w = make_wave(s, count);
    free(s);
    return w;
}

void audio_set_enabled(bool enabled) {
    g_audioEnabled = enabled;
}

void audio_init(void) {
    memset(g_sounds, 0, sizeof(g_sounds));
    memset(g_soundsLoaded, 0, sizeof(g_soundsLoaded));
    if (!g_audioEnabled) { return; }
    InitAudioDevice();
    if (!IsAudioDeviceReady()) {
        TraceLog(LOG_WARNING, "AUDIO: no audio device, continuing muted");
        return;
    }
    g_audioReady = true;

    Wave waves[SND_COUNT];
    waves[SND_SHOOT] = wave_shoot();
    waves[SND_HIT] = wave_hit();
    waves[SND_PICKUP] = wave_pickup();
    waves[SND_HURT] = wave_hurt();
    waves[SND_KILL] = wave_kill();
    waves[SND_RELOAD] = wave_reload();
    waves[SND_WIN] = wave_win();
    waves[SND_EMPTY] = wave_empty();
    waves[SND_PULSE] = wave_pulse();

    for (int i = 0; i < SND_COUNT; i++) {
        if (waves[i].data == NULL) { continue; }
        g_sounds[i] = LoadSoundFromWave(waves[i]);
        g_soundsLoaded[i] = true;
        SetSoundVolume(g_sounds[i], 0.65f);
        UnloadWave(waves[i]);
    }
}

void audio_play(int id) {
    if (!g_audioReady || !g_audioEnabled) { return; }
    if (id < 0 || id >= SND_COUNT) { return; }
    if (!g_soundsLoaded[id]) { return; }
    PlaySound(g_sounds[id]);
}

void audio_shutdown(void) {
    if (g_audioReady) {
        for (int i = 0; i < SND_COUNT; i++) {
            if (g_soundsLoaded[i]) {
                UnloadSound(g_sounds[i]);
                g_soundsLoaded[i] = false;
            }
        }
        CloseAudioDevice();
        g_audioReady = false;
    }
}
