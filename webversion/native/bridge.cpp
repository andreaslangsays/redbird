#include "RedbirdNativeEngine.h"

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
}
