#include "RedbirdNativeEngine.h"
#include "RedbirdStudioEngine.h"

#include <array>
#include <cstdint>
#include <vector>

// Each AudioWorklet owns a separate WASM instance and its stereo output.
namespace {
constexpr int frames_per_render = 128;
std::array<float, frames_per_render> left{};
std::array<float, frames_per_render> right{};
}

extern "C" {
// Classic 4-unit engine exports
RedbirdNativeEngine* rb_web_create(double rate) {
    return redbird_engine_create(rate, frames_per_render);
}

void rb_web_load_pcm(RedbirdNativeEngine* engine, int sample_id, const int16_t* pcm, int count) {
    if (!engine || !pcm || count <= 0) return;
    std::vector<float> samples(pcm, pcm + count);
    for (auto& sample : samples) sample *= 1.0f / 32768.0f;
    redbird_engine_load_sample(engine, sample_id, samples.data(), count, 44100);
}

void rb_web_render(RedbirdNativeEngine* engine, int frames) {
    if (frames > 0 && frames <= frames_per_render) redbird_engine_render(engine, frames, left.data(), right.data());
}

float* rb_web_left() { return left.data(); }
float* rb_web_right() { return right.data(); }

// Studio multi-track engine exports (up to 32 tracks + 16-pad Unified Drum Machine)
RedbirdStudioEngine* rb_studio_web_create(double rate) {
    return redbird_studio_create(rate, frames_per_render);
}

void rb_studio_web_load_pad_pcm(RedbirdStudioEngine* engine, int track_slot, int pad, const int16_t* pcm, int count) {
    if (!engine || !pcm || count <= 0) return;
    std::vector<float> samples(pcm, pcm + count);
    for (auto& sample : samples) sample *= 1.0f / 32768.0f;
    redbird_studio_load_pad_sample(engine, track_slot, pad, samples.data(), count, 44100);
}

void rb_studio_web_render(RedbirdStudioEngine* engine, int frames) {
    if (frames > 0 && frames <= frames_per_render) redbird_studio_render(engine, frames, left.data(), right.data());
}
}
