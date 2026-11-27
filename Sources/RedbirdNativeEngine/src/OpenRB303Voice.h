#pragma once

#include "OpenRBResampler.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <memory>

extern "C" {
struct RedbirdOpenRBVoice;
RedbirdOpenRBVoice* redbird_openrb_create();
void redbird_openrb_destroy(RedbirdOpenRBVoice*);
void redbird_openrb_reset(RedbirdOpenRBVoice*);
void redbird_openrb_control(RedbirdOpenRBVoice*, uint8_t control, uint8_t value);
void redbird_openrb_note(RedbirdOpenRBVoice*, uint8_t note, bool accent, bool legato, bool rest, bool retrigger);
void redbird_openrb_release(RedbirdOpenRBVoice*);
void redbird_openrb_render_block(RedbirdOpenRBVoice*, float* block);
}

namespace redbird {

class OpenRB303Voice {
    static constexpr unsigned block_size = 64;
    // Match the level of Redbird's other synths without changing OpenRB's DSP.
    static constexpr float nominal_gain = 1.32f;

    OpenRBResampler<1> resampler_;
    std::unique_ptr<RedbirdOpenRBVoice, decltype(&redbird_openrb_destroy)> voice_{
        redbird_openrb_create(), redbird_openrb_destroy
    };
    std::array<float, block_size> block_{};
    unsigned block_position_ = block_size;
    float block_gain_ = nominal_gain;
    bool has_note_ = false;
    bool slide_from_rest_ = false;
    std::array<uint8_t, 7> controls_{};

    static uint8_t code(float value) {
        return static_cast<uint8_t>(std::lround(std::clamp(value, 0.f, 1.f) * 127.f));
    }

    void sync_controls() {
        const std::array<uint8_t, 7> values{
            code(param_tune), code(param_cutoff), code(param_resonance * resonance_scale),
            code(param_env_mod), code(param_decay), code(param_accent),
            static_cast<uint8_t>(param_waveform)
        };
        for (unsigned i = 0; i < values.size(); ++i) {
            if (controls_[i] != values[i]) {
                redbird_openrb_control(voice_.get(), static_cast<uint8_t>(i + 2), values[i]);
                controls_[i] = values[i];
            }
        }
    }

    float source_sample() {
        if (block_position_ == block_size) {
            sync_controls();
            redbird_openrb_render_block(voice_.get(), block_.data());
            block_position_ = 0;
            block_gain_ = velocity * nominal_gain;
        }
        return block_[block_position_++] * block_gain_;
    }

public:
    bool gated = false;
    uint8_t current_note = 36;
    float velocity = 1.0f;
    float resonance_scale = 1.0f;
    float param_tune = .5f, param_cutoff = .5f, param_resonance = .5f;
    float param_env_mod = .5f, param_decay = .5f, param_accent = .5f;
    int param_waveform = 0;

    void init(double sample_rate) {
        resampler_.prepare(sample_rate);
        controls_.fill(255);
    }

    void reset() {
        redbird_openrb_reset(voice_.get());
        block_position_ = block_size;
        resampler_.reset();
        gated = has_note_ = slide_from_rest_ = false;
    }

    void note_on(uint8_t note, float gain, bool accent, bool slide) {
        sync_controls();
        redbird_openrb_note(voice_.get(), note, accent, slide_from_rest_ || (slide && gated), false, slide_from_rest_);
        slide_from_rest_ = false;
        current_note = note;
        velocity = std::clamp(gain, 0.f, 1.f);
        gated = has_note_ = true;
    }

    void pause_slide(uint8_t note) {
        sync_controls();
        redbird_openrb_note(voice_.get(), note, false, false, true, false);
        slide_from_rest_ = true;
        current_note = note;
        gated = false;
    }

    void note_off(uint8_t note) {
        if (note == current_note || note == 0 || note == 255) {
            redbird_openrb_release(voice_.get());
            gated = slide_from_rest_ = false;
        }
    }

    float render_sample() {
        if (!has_note_) return 0.0f;
        return resampler_.next([this] { return std::array<float, 1>{source_sample()}; })[0];
    }
};

} // namespace redbird
