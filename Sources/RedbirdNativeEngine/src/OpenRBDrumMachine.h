#pragma once

#include "OpenRBResampler.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <memory>

extern "C" {
struct RedbirdOpenRBDrums;
RedbirdOpenRBDrums* redbird_openrb_drums_create(uint8_t unit);
void redbird_openrb_drums_destroy(RedbirdOpenRBDrums*);
void redbird_openrb_drums_reset(RedbirdOpenRBDrums*);
void redbird_openrb_drums_load(RedbirdOpenRBDrums*, uint16_t id, const float* pcm, uint32_t count, double rate);
void redbird_openrb_drums_step(RedbirdOpenRBDrums*, const uint8_t* controls, const uint8_t* row, bool flam);
void redbird_openrb_drums_hit(RedbirdOpenRBDrums*, const uint8_t* controls, uint8_t instrument, float gain);
void redbird_openrb_drums_choke(RedbirdOpenRBDrums*);
void redbird_openrb_drums_render(RedbirdOpenRBDrums*, float* block);
}

namespace redbird {

class OpenRBDrumMachine {
    static constexpr unsigned block_size = 64;
    static constexpr unsigned channels = 5;
    using Controls = std::array<uint8_t, 30>;

    std::unique_ptr<RedbirdOpenRBDrums, decltype(&redbird_openrb_drums_destroy)> device_{
        nullptr, redbird_openrb_drums_destroy
    };
    OpenRBResampler<channels, true> resampler_;
    std::array<float, channels * block_size> block_{};
    unsigned block_position_ = block_size;
    int unit_ = 2;
    bool started_ = false;

    static uint8_t code(float value) {
        return static_cast<uint8_t>(std::lround(std::clamp(value, 0.f, 1.f) * 127.f));
    }

    Controls controls() const {
        const auto level = [this](int instrument) { return code(param_level[instrument]); };
        const auto tune = [this](int instrument) { return code(param_tune[instrument]); };
        const auto decay = [this](int instrument) { return code(param_decay[instrument]); };
        const auto tone = [this](int instrument) { return code(param_tone[instrument]); };
        const auto selector = [this](int instrument) { return static_cast<uint8_t>(!param_variant[instrument]); };
        if (unit_ == 2) {
            return {1, 0, code(param_accent), level(1), tone(1), decay(1), level(2), tune(2), code(param_snappy),
                level(3), tune(3), selector(3), level(4), tune(4), selector(4), level(5), tune(5), selector(5),
                level(6), selector(6), level(7), selector(7), level(8), level(9), tone(9), decay(9),
                level(10), decay(10), level(11), 0};
        }
        // The 909's in-memory order places HH before RS and CP.
        return {1, 0, code(param_accent), level(1), tune(1), tone(1), decay(1), level(2), tune(2), tone(2),
            code(param_snappy), level(3), tune(3), decay(3), level(4), tune(4), decay(4), level(5), tune(5),
            decay(5), level(8), level(6), level(7), decay(8), decay(9), level(10), tune(10), level(11),
            tune(11), code(param_flam_time)};
    }

    std::array<float, channels> source_frame() {
        if (block_position_ == block_size) {
            redbird_openrb_drums_render(device_.get(), block_.data());
            block_position_ = 0;
        }
        std::array<float, channels> frame{};
        for (unsigned i = 0; i < channels; ++i) frame[i] = block_[i * block_size + block_position_];
        ++block_position_;
        return frame;
    }

    void clear_buffer() {
        block_position_ = block_size;
        started_ = false;
        resampler_.reset();
    }

public:
    float param_accent = 0.58f;
    std::array<float, 12> param_tune{};
    std::array<float, 12> param_decay{};
    std::array<float, 12> param_tone{};
    std::array<float, 12> param_level{};
    std::array<bool, 12> param_variant{};
    float param_snappy = 0.55f;
    float param_flam_time = 0.40f;

    void prepare(int unit, double sample_rate) {
        unit_ = unit;
        device_.reset(redbird_openrb_drums_create(static_cast<uint8_t>(unit)));
        resampler_.prepare(sample_rate);
        param_tune.fill(.5f);
        param_decay.fill(.5f);
        param_tone.fill(.8f);
        param_level.fill(.8f);
    }

    void reset() {
        redbird_openrb_drums_reset(device_.get());
        clear_buffer();
    }

    void load_sample(int id, const float* pcm, int count, double source_rate) {
        const bool belongs = unit_ == 2 ? id >= 1000 && id <= 1024 : id >= 1025 && id <= 1045;
        if (!belongs || !pcm || count <= 0) return;
        redbird_openrb_drums_load(device_.get(), static_cast<uint16_t>(id), pcm, static_cast<uint32_t>(count), source_rate);
        clear_buffer();
    }

    void trigger(int instrument, float gain, float tune, float decay, float tone, bool variant, float snappy) {
        if (instrument < 1 || instrument > 11 || !std::isfinite(gain) || gain <= 0) return;
        auto values = controls();
        // Controls passed to audition are per-hit overrides. They never change
        // the persistent rack controls used by the following pattern hit.
        if (unit_ == 2) {
            const int tune_index = instrument == 2 ? 7 : instrument >= 3 && instrument <= 5 ? 10 + (instrument - 3) * 3 : -1;
            const int tone_index = instrument == 1 ? 4 : instrument == 9 ? 24 : -1;
            const int decay_index = instrument == 1 ? 5 : instrument == 9 ? 25 : instrument == 10 ? 27 : -1;
            if (tune >= 0 && tune_index >= 0) values[tune_index] = code(tune);
            if (tone >= 0 && tone_index >= 0) values[tone_index] = code(tone);
            if (decay >= 0 && decay_index >= 0) values[decay_index] = code(decay);
            if (snappy >= 0 && instrument == 2) values[8] = code(snappy);
            if (variant && instrument >= 3 && instrument <= 7) {
                constexpr int selectors[]{11, 14, 17, 19, 21};
                values[selectors[instrument - 3]] = 0;
            }
        } else {
            constexpr int tune_indices[]{-1, 4, 8, 12, 15, 18, -1, -1, -1, -1, 26, 28};
            constexpr int decay_indices[]{-1, 6, -1, 13, 16, 19, -1, -1, 23, 24, -1, -1};
            if (tune >= 0 && tune_indices[instrument] >= 0) values[tune_indices[instrument]] = code(tune);
            if (decay >= 0 && decay_indices[instrument] >= 0) values[decay_indices[instrument]] = code(decay);
            if (tone >= 0 && instrument <= 2) values[instrument == 1 ? 5 : 9] = code(tone);
            if (snappy >= 0 && instrument == 2) values[10] = code(snappy);
        }
        redbird_openrb_drums_hit(device_.get(), values.data(), static_cast<uint8_t>(instrument), std::min(gain, 9.9375f));
        started_ = true;
    }

    void step(const uint8_t* row, bool flam) {
        if (std::none_of(row + 1, row + 12, [](uint8_t hit) { return hit != 0; })) return;
        const auto values = controls();
        redbird_openrb_drums_step(device_.get(), values.data(), row, flam);
        started_ = true;
    }

    void choke_hi_hats() { redbird_openrb_drums_choke(device_.get()); }

    float render_sample_groups(float* groups) {
        std::array<float, channels> frame{};
        if (started_) frame = resampler_.next([this] { return source_frame(); });
        std::copy(frame.begin() + 1, frame.end(), groups);
        return frame[0];
    }
};

} // namespace redbird
