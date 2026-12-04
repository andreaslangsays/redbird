#pragma once

#include "OpenRBResampler.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>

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
    static constexpr size_t retired_capacity = 16;
    using Controls = std::array<uint8_t, 30>;

    struct DrumSlot {
        RedbirdOpenRBDrums* device = nullptr;
        OpenRBResampler<channels, true> resampler;
        std::array<float, channels * block_size> block{};
        unsigned block_position = block_size;
        bool started = false;
        int quiet_samples = 0;
        float fade_gain = 1.0f;

        void clear_buffer() {
            block_position = block_size;
            started = false;
            quiet_samples = 0;
            fade_gain = 1.0f;
            resampler.reset();
        }

        std::array<float, channels> source_frame() {
            if (block_position == block_size) {
                redbird_openrb_drums_render(device, block.data());
                block_position = 0;
            }
            std::array<float, channels> frame{};
            for (unsigned i = 0; i < channels; ++i) frame[i] = block[i * block_size + block_position];
            ++block_position;
            return frame;
        }

        std::array<float, channels> next_frame() {
            if (!device || !started) return {};
            return resampler.next([this] { return source_frame(); });
        }
    };

    DrumSlot active_;
    DrumSlot tail_;
    bool tail_fading_out_ = false;
    float tail_fade_step_ = 1.0f / 220.0f; // ~5 ms smooth fade if rapid consecutive swaps occur
    std::atomic<RedbirdOpenRBDrums*> pending_device_{nullptr};
    std::array<std::atomic<RedbirdOpenRBDrums*>, retired_capacity> retired_slots_{};
    int unit_ = 2;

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

    bool push_retired(RedbirdOpenRBDrums* old_device) {
        if (!old_device) return true;
        for (auto& slot : retired_slots_) {
            if (slot.load(std::memory_order_relaxed) == nullptr) {
                slot.store(old_device, std::memory_order_release);
                return true;
            }
        }
        return false;
    }

    // Audio-thread lock-free, zero-allocation, zero-deallocation hot-swap.
    // Moves the active device into tail_ so decaying hits finish naturally without
    // any discontinuity click, while subsequent triggers immediately use the new kit.
    void apply_pending_device() {
        if (pending_device_.load(std::memory_order_acquire) == nullptr) return;
        if (tail_.device != nullptr) {
            if (tail_.started && tail_.fade_gain > 0.0f) {
                tail_fading_out_ = true;
                return;
            }
            if (!push_retired(tail_.device)) return;
            tail_.device = nullptr;
            tail_.clear_buffer();
            tail_fading_out_ = false;
        }
        RedbirdOpenRBDrums* next = pending_device_.exchange(nullptr, std::memory_order_acq_rel);
        if (!next) return;
        if (active_.device != nullptr && active_.started) {
            tail_ = active_;
            tail_.quiet_samples = 0;
            tail_.fade_gain = 1.0f;
            tail_fading_out_ = false;
        } else if (active_.device != nullptr) {
            if (!push_retired(active_.device)) {
                // Keep old device in tail_ until a retired slot opens.
                tail_ = active_;
                tail_.started = false;
                tail_.fade_gain = 0.0f;
            }
        }
        active_.device = next;
        active_.clear_buffer();
    }

public:
    OpenRBDrumMachine() {
        for (auto& slot : retired_slots_) slot.store(nullptr, std::memory_order_relaxed);
    }
    ~OpenRBDrumMachine() {
        if (RedbirdOpenRBDrums* pending = pending_device_.exchange(nullptr, std::memory_order_acq_rel)) {
            redbird_openrb_drums_destroy(pending);
        }
        for (auto& slot : retired_slots_) {
            if (RedbirdOpenRBDrums* retired = slot.exchange(nullptr, std::memory_order_acq_rel)) {
                redbird_openrb_drums_destroy(retired);
            }
        }
        if (tail_.device) {
            redbird_openrb_drums_destroy(tail_.device);
            tail_.device = nullptr;
        }
        if (active_.device) {
            redbird_openrb_drums_destroy(active_.device);
            active_.device = nullptr;
        }
    }
    OpenRBDrumMachine(const OpenRBDrumMachine&) = delete;
    OpenRBDrumMachine& operator=(const OpenRBDrumMachine&) = delete;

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
        if (active_.device) redbird_openrb_drums_destroy(active_.device);
        if (tail_.device) {
            redbird_openrb_drums_destroy(tail_.device);
            tail_.device = nullptr;
        }
        active_.device = redbird_openrb_drums_create(static_cast<uint8_t>(unit));
        active_.resampler.prepare(sample_rate);
        tail_.resampler.prepare(sample_rate);
        active_.clear_buffer();
        tail_.clear_buffer();
        tail_fading_out_ = false;
        tail_fade_step_ = static_cast<float>(1.0 / std::max(1.0, sample_rate * 0.005));
        param_tune.fill(.5f);
        param_decay.fill(.5f);
        param_tone.fill(.8f);
        param_level.fill(.8f);
    }

    void reset() {
        apply_pending_device();
        if (active_.device) redbird_openrb_drums_reset(active_.device);
        active_.clear_buffer();
        if (tail_.device) {
            redbird_openrb_drums_reset(tail_.device);
            if (push_retired(tail_.device)) tail_.device = nullptr;
            tail_.clear_buffer();
            tail_fading_out_ = false;
        }
    }

    void load_sample(int id, const float* pcm, int count, double source_rate) {
        const bool belongs = unit_ == 2 ? id >= 1000 && id <= 1024 : id >= 1025 && id <= 1045;
        if (!belongs || !pcm || count <= 0 || !active_.device) return;
        redbird_openrb_drums_load(active_.device, static_cast<uint16_t>(id), pcm, static_cast<uint32_t>(count), source_rate);
        active_.clear_buffer();
    }

    // HOST-only: reclaim retired OpenRB instances off the audio thread.
    void reclaim_retired_devices() {
        for (auto& slot : retired_slots_) {
            if (RedbirdOpenRBDrums* retired = slot.exchange(nullptr, std::memory_order_acq_rel)) {
                redbird_openrb_drums_destroy(retired);
            }
        }
    }

    // HOST-only: stages a preloaded OpenRB instance for immediate, click-free adoption.
    void stage_device(RedbirdOpenRBDrums* next_device) {
        if (!next_device) return;
        reclaim_retired_devices();
        if (RedbirdOpenRBDrums* superseded = pending_device_.exchange(next_device, std::memory_order_acq_rel)) {
            redbird_openrb_drums_destroy(superseded);
        }
    }

    void trigger(int instrument, float gain, float tune, float decay, float tone, bool variant, float snappy) {
        apply_pending_device();
        if (!active_.device || instrument < 1 || instrument > 11 || !std::isfinite(gain) || gain <= 0) return;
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
        redbird_openrb_drums_hit(active_.device, values.data(), static_cast<uint8_t>(instrument), std::min(gain, 9.9375f));
        active_.started = true;
    }

    void step(const uint8_t* row, bool flam) {
        apply_pending_device();
        if (!active_.device || std::none_of(row + 1, row + 12, [](uint8_t hit) { return hit != 0; })) return;
        const auto values = controls();
        redbird_openrb_drums_step(active_.device, values.data(), row, flam);
        active_.started = true;
    }

    void choke_hi_hats() {
        apply_pending_device();
        if (active_.device) redbird_openrb_drums_choke(active_.device);
        if (tail_.device && tail_.started) redbird_openrb_drums_choke(tail_.device);
    }

    float render_sample_groups(float* groups) {
        apply_pending_device();
        std::array<float, channels> frame = active_.next_frame();
        if (tail_.device != nullptr && tail_.started) {
            std::array<float, channels> tail_frame = tail_.next_frame();
            const float g = tail_.fade_gain;
            float tail_peak = 0.0f;
            for (unsigned i = 0; i < channels; ++i) {
                const float s = tail_frame[i] * g;
                frame[i] += s;
                tail_peak = std::max(tail_peak, std::abs(s));
            }
            if (tail_fading_out_) {
                tail_.fade_gain = std::max(0.0f, tail_.fade_gain - tail_fade_step_);
            }
            if (tail_peak < 1e-6f) {
                ++tail_.quiet_samples;
            } else {
                tail_.quiet_samples = 0;
            }
            if (tail_.fade_gain <= 0.0f || tail_.quiet_samples >= 256) {
                if (push_retired(tail_.device)) {
                    tail_.device = nullptr;
                    tail_.clear_buffer();
                    tail_fading_out_ = false;
                } else {
                    tail_.started = false;
                    tail_.fade_gain = 0.0f;
                }
            }
        }
        std::copy(frame.begin() + 1, frame.end(), groups);
        return frame[0];
    }
};

} // namespace redbird
