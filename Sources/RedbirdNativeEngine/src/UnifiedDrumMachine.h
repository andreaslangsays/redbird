#pragma once

#include "LinnDrumMachine.h"
#include "SharedDSPBlocks.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <vector>

namespace redbird {

/// Unified, modular 16-pad Drum Machine for Redbird Studio Mode.
/// Supports arbitrary mixes of PCM samples (Factory 808/909, 27 Vintage Packs,
/// User .redbirdkit / WAV) and procedural LinnDrum/LM-1/Linn 9000 EPROMs
/// within a single kit, with full per-pad shaping and individual step accents.
class UnifiedDrumMachine {
public:
    static constexpr int kMaxPads = 16;
    static constexpr int kMaxVoices = 32;
    static constexpr int kMaxFlams = 16;
    static constexpr size_t kRetiredCapacity = 64;

    struct SampleBuffer {
        std::vector<float> data;
        double sample_rate = 44100.0;
    };

    struct PadParams {
        int source_mode = 0;        // 0 = PCM Sample, 1 = Linn EPROM
        int linn_era = 1;           // 0 = 1980 LM-1, 1 = 1982 LinnDrum, 2 = 1984 Linn 9000
        int linn_socket = 0;        // 0..9
        int linn_chip = -1;         // -1 = factory chip, >=0 = catalog index

        float level = 0.82f;
        float pan = 0.5f;
        float tune_semitones = 0.0f; // -24..+24
        float attack = 0.0f;         // 0..1
        float decay = 0.85f;         // 0..1
        int filter_mode = 1;         // 0 = Off, 1 = LP, 2 = HP, 3 = BP
        float filter_cutoff = 1.0f;  // 0..1
        float filter_res = 0.0f;     // 0..1
        float drive = 0.0f;          // 0..1
        float snappy = 0.0f;         // 0..1
        float accent_amount = 0.65f; // 0..1
        float delay_send = 0.0f;     // 0..1
        int choke_group = 0;         // 0 = none, 1..4 = choke group
        bool muted = false;
        bool soloed = false;
    };

    float global_accent_depth = 0.65f;
    float flam_time = 0.40f; // 0..1 -> 10..65 ms
    std::array<PadParams, kMaxPads> pads{};

    UnifiedDrumMachine() {
        for (auto& p : active_samples_) p.store(nullptr, std::memory_order_relaxed);
        for (auto& p : pending_samples_) p.store(nullptr, std::memory_order_relaxed);
        for (auto& r : retired_samples_) r.store(nullptr, std::memory_order_relaxed);
    }

    ~UnifiedDrumMachine() {
        for (auto& p : pending_samples_) {
            if (auto* buf = p.exchange(nullptr, std::memory_order_acq_rel)) delete buf;
        }
        for (auto& p : active_samples_) {
            if (auto* buf = p.exchange(nullptr, std::memory_order_acq_rel)) delete buf;
        }
        reclaim_retired_samples();
    }

    UnifiedDrumMachine(const UnifiedDrumMachine&) = delete;
    UnifiedDrumMachine& operator=(const UnifiedDrumMachine&) = delete;

    void prepare(double sample_rate) {
        sample_rate_ = std::clamp(sample_rate, 22050.0, 192000.0);
        choke_step_ = static_cast<float>(1.0 / std::max(1.0, sample_rate_ * 0.004));
        reset();
    }

    void reset() {
        for (auto& v : voices_) v.active = false;
        for (auto& f : flams_) f.active = false;
    }

    /// HOST-only: lock-free sample upload for one pad.
    void stage_pad_sample(int pad, const float* pcm, int num_samples, double source_rate) {
        if (pad < 0 || pad >= kMaxPads || !pcm || num_samples <= 0) return;
        reclaim_retired_samples();
        auto* buf = new SampleBuffer();
        buf->sample_rate = (std::isfinite(source_rate) && source_rate >= 8000.0) ? source_rate : 44100.0;
        buf->data.assign(pcm, pcm + num_samples);
        if (auto* superseded = pending_samples_[pad].exchange(buf, std::memory_order_acq_rel)) {
            delete superseded;
        }
    }

    /// HOST-only: reclaim sample buffers retired by the audio thread.
    void reclaim_retired_samples() {
        for (auto& slot : retired_samples_) {
            if (auto* buf = slot.exchange(nullptr, std::memory_order_acq_rel)) {
                delete buf;
            }
        }
    }

    void set_pad_linn_prom(int pad, int era, int socket, int chip_index) {
        if (pad < 0 || pad >= kMaxPads) return;
        auto& p = pads[pad];
        p.source_mode = 1;
        p.linn_era = std::clamp(era, 0, 2);
        p.linn_socket = std::clamp(socket, 0, 9);
        p.linn_chip = chip_index;
        // Preburn off-audio-thread when called on host
        if (chip_index >= 0) {
            LinnDrumCatalogCache::shared().preburnChip(p.linn_era, p.linn_socket, chip_index);
        }
    }

    void trigger(int pad, float velocity, bool accent, bool flam) {
        if (pad < 0 || pad >= kMaxPads || !std::isfinite(velocity) || velocity <= 0.0f) return;
        adopt_pending_sample(pad);
        const float vel = std::clamp(velocity, 0.01f, 1.0f);
        spawn_voice(pad, vel, accent);
        if (flam) {
            const double delay_sec = 0.010 + std::clamp(flam_time, 0.0f, 1.0f) * 0.055;
            const int delay_samples = std::max(1, static_cast<int>(std::round(delay_sec * sample_rate_)));
            schedule_flam(pad, std::max(0.05f, vel * 0.78f), accent, delay_samples);
        }
    }

    void render_sample(float& out_l, float& out_r, float& send_l, float& send_r) {
        out_l = out_r = send_l = send_r = 0.0f;

        // Process pending flams (zero allocation)
        for (auto& f : flams_) {
            if (!f.active) continue;
            if (--f.remaining <= 0) {
                f.active = false;
                adopt_pending_sample(f.pad);
                spawn_voice(f.pad, f.velocity, f.accent);
            }
        }

        // Check if any pad is soloed
        bool any_solo = false;
        for (int p = 0; p < kMaxPads; ++p) {
            if (pads[p].soloed) { any_solo = true; break; }
        }

        for (auto& v : voices_) {
            if (!v.active) continue;
            const auto& p = pads[v.pad];
            const bool audible = any_solo ? p.soloed : !p.muted;

            // Advance playback & read interpolated mono sample
            float s = 0.0f;
            if (v.is_linn) {
                if (!v.linn_rom || v.linn_rom->data.empty()) {
                    v.active = false;
                    continue;
                }
                const size_t len = v.linn_rom->data.size();
                const size_t idx = static_cast<size_t>(v.position);
                if (idx >= len) {
                    v.active = false;
                    continue;
                }
                const float frac = static_cast<float>(v.position - static_cast<double>(idx));
                const float a = v.linn_rom->data[idx];
                const float b = (idx + 1 < len) ? v.linn_rom->data[idx + 1] : 0.0f;
                s = a + (b - a) * frac;
                v.position += v.rate;
            } else {
                if (!v.sample || v.sample->data.empty()) {
                    v.active = false;
                    continue;
                }
                const size_t len = v.sample->data.size();
                const size_t idx = static_cast<size_t>(v.position);
                if (idx >= len) {
                    v.active = false;
                    continue;
                }
                const float frac = static_cast<float>(v.position - static_cast<double>(idx));
                const float a = v.sample->data[idx];
                const float b = (idx + 1 < len) ? v.sample->data[idx + 1] : 0.0f;
                s = a + (b - a) * frac;
                v.position += v.rate;
            }

            // Optional snappy transient noise burst (high-passed white noise at attack)
            if (v.snappy_env > 1e-4f && v.snappy_mix > 0.001f) {
                const float n = next_noise();
                v.noise_hp = n - v.noise_prev + 0.85f * v.noise_hp;
                v.noise_prev = n;
                s += v.noise_hp * v.snappy_env * v.snappy_mix * 0.45f;
                v.snappy_env *= v.snappy_decay;
            }

            // Amplitude envelope (Attack + Decay)
            if (v.attack_stage) {
                v.attack_env += v.attack_step;
                if (v.attack_env >= 1.0f) {
                    v.attack_env = 1.0f;
                    v.attack_stage = false;
                }
            } else if (v.apply_decay) {
                v.decay_env *= v.decay_coeff;
                if (v.decay_env < 1e-4f) {
                    v.active = false;
                    continue;
                }
            }

            // Choke fade-out
            if (v.choking) {
                v.choke_gain -= choke_step_;
                if (v.choke_gain <= 0.0f) {
                    v.active = false;
                    continue;
                }
            }

            // Per-pad Cytomic TPT SVF Filter (LP / HP / BP)
            if (v.filter_mode != 0) {
                const float v3 = s - v.ic2eq;
                const float v1 = v.a1 * v.ic1eq + v.a2 * v3;
                const float v2 = v.ic2eq + v.a2 * v.ic1eq + v.a3 * v3;
                v.ic1eq = 2.0f * v1 - v.ic1eq;
                v.ic2eq = 2.0f * v2 - v.ic2eq;
                if (v.filter_mode == 1) s = v2;            // Lowpass
                else if (v.filter_mode == 2) s = s - v.k * v1 - v2; // Highpass
                else s = v1;                               // Bandpass
            }

            // Per-pad warm Drive
            if (v.drive_gain > 1.001f) {
                s = fast_tanh(s * v.drive_gain) * v.drive_comp;
            }

            if (!audible) continue;

            // Apply nominal drum bus makeup gain AFTER filter & drive saturation so drive/accent
            // operate in the canonical [-1..1] domain and match Classic OpenRB / Studio Synth loudness.
            const float bus_scale = v.is_linn ? 3.10f : 3.60f;
            const float amp = v.gain * v.attack_env * v.decay_env * v.choke_gain * p.level * bus_scale;
            const float mono = s * amp;
            const float l = mono * v.pan_l;
            const float r = mono * v.pan_r;
            out_l += l;
            out_r += r;
            if (p.delay_send > 0.001f) {
                const float sg = mixer_gain(p.delay_send);
                send_l += l * sg;
                send_r += r * sg;
            }
        }
    }

private:
    struct Voice {
        bool active = false;
        int pad = 0;
        int choke_group = 0;
        bool is_linn = false;
        const SampleBuffer* sample = nullptr;
        const kd::Rom* linn_rom = nullptr;
        double position = 0.0;
        double rate = 1.0;

        float gain = 1.0f;
        float pan_l = 0.707f;
        float pan_r = 0.707f;

        bool attack_stage = false;
        float attack_env = 1.0f;
        float attack_step = 1.0f;
        bool apply_decay = false;
        float decay_env = 1.0f;
        float decay_coeff = 0.999f;

        bool choking = false;
        float choke_gain = 1.0f;

        // TPT SVF filter state
        int filter_mode = 0;
        float a1 = 0.0f, a2 = 0.0f, a3 = 0.0f, k = 1.0f;
        float ic1eq = 0.0f, ic2eq = 0.0f;

        // Drive & Snappy
        float drive_gain = 1.0f;
        float drive_comp = 1.0f;
        float snappy_mix = 0.0f;
        float snappy_env = 0.0f;
        float snappy_decay = 0.99f;
        float noise_hp = 0.0f;
        float noise_prev = 0.0f;

        uint64_t age = 0;
    };

    struct PendingFlam {
        bool active = false;
        int pad = 0;
        float velocity = 0.7f;
        bool accent = false;
        int remaining = 0;
    };

    double sample_rate_ = 44100.0;
    float choke_step_ = 1.0f / 176.0f;
    uint64_t voice_counter_ = 0;
    uint32_t rng_state_ = 0x243F6A88u;

    std::array<Voice, kMaxVoices> voices_{};
    std::array<PendingFlam, kMaxFlams> flams_{};
    std::array<std::atomic<SampleBuffer*>, kMaxPads> active_samples_{};
    std::array<std::atomic<SampleBuffer*>, kMaxPads> pending_samples_{};
    std::array<std::atomic<SampleBuffer*>, kRetiredCapacity> retired_samples_{};

    inline float next_noise() {
        rng_state_ ^= rng_state_ << 13;
        rng_state_ ^= rng_state_ >> 17;
        rng_state_ ^= rng_state_ << 5;
        return (static_cast<float>(rng_state_ & 0xFFFFu) / 32768.0f) - 1.0f;
    }

    bool push_retired(SampleBuffer* old_buf) {
        if (!old_buf) return true;
        // Make sure no active voice still references old_buf before retiring
        for (const auto& v : voices_) {
            if (v.active && !v.is_linn && v.sample == old_buf) {
                return false;
            }
        }
        for (auto& slot : retired_samples_) {
            if (slot.load(std::memory_order_relaxed) == nullptr) {
                slot.store(old_buf, std::memory_order_release);
                return true;
            }
        }
        return false;
    }

    void adopt_pending_sample(int pad) {
        if (pending_samples_[pad].load(std::memory_order_acquire) == nullptr) return;
        SampleBuffer* current = active_samples_[pad].load(std::memory_order_relaxed);
        // Stop any ringing voices still pointing to the replaced buffer so sample changes
        // take effect immediately even while a fast loop is playing.
        if (current != nullptr) {
            for (auto& v : voices_) {
                if (v.active && !v.is_linn && v.sample == current) {
                    v.active = false;
                    v.sample = nullptr;
                }
            }
            if (!push_retired(current)) return;
        }
        SampleBuffer* next = pending_samples_[pad].exchange(nullptr, std::memory_order_acq_rel);
        if (next) {
            active_samples_[pad].store(next, std::memory_order_release);
        }
    }

    void schedule_flam(int pad, float velocity, bool accent, int delay_samples) {
        for (auto& f : flams_) {
            if (!f.active) {
                f = {true, pad, velocity, accent, delay_samples};
                return;
            }
        }
    }

    int allocate_voice() {
        int oldest_idx = 0;
        uint64_t oldest_age = UINT64_MAX;
        for (int i = 0; i < kMaxVoices; ++i) {
            if (!voices_[i].active) return i;
            if (voices_[i].age < oldest_age) {
                oldest_age = voices_[i].age;
                oldest_idx = i;
            }
        }
        return oldest_idx;
    }

    void spawn_voice(int pad, float velocity, bool accent) {
        const auto& p = pads[pad];

        // Choke any active voices in the same choke group (e.g., CH chokes OH)
        if (p.choke_group > 0) {
            for (auto& existing : voices_) {
                if (existing.active && existing.choke_group == p.choke_group) {
                    existing.choking = true;
                }
            }
        }

        const bool use_linn = (p.source_mode == 1);
        const kd::Rom* linn_rom = nullptr;
        const SampleBuffer* sample_buf = nullptr;
        double src_rate = 44100.0;

        if (use_linn) {
            auto& cache = LinnDrumCatalogCache::shared();
            linn_rom = (p.linn_chip >= 0)
                ? cache.chipRom(p.linn_era, p.linn_socket, p.linn_chip)
                : cache.factoryRom(p.linn_era, p.linn_socket, accent);
            if (!linn_rom || linn_rom->data.empty()) return;
            src_rate = linn_rom->rate;
        } else {
            sample_buf = active_samples_[pad].load(std::memory_order_acquire);
            if (!sample_buf || sample_buf->data.empty()) return;
            src_rate = sample_buf->sample_rate;
        }

        const int slot = allocate_voice();
        auto& v = voices_[slot];
        v = Voice{};
        v.active = true;
        v.pad = pad;
        v.choke_group = p.choke_group;
        v.is_linn = use_linn;
        v.sample = sample_buf;
        v.linn_rom = linn_rom;
        v.age = ++voice_counter_;

        // Individual accent effect (isolated to THIS pad & trigger!)
        const float accent_eff = accent
            ? std::clamp(p.accent_amount * global_accent_depth, 0.0f, 1.0f)
            : 0.0f;

        // Pitch rate (-24..+24 semitones) + subtle accent punch (+0..0.35 st)
        const double pitch_st = std::clamp(static_cast<double>(p.tune_semitones), -24.0, 24.0)
            + static_cast<double>(accent_eff) * 0.35;
        v.rate = (src_rate / sample_rate_) * std::exp2(pitch_st / 12.0);
        v.position = 0.0;

        // Velocity + Individual Accent gain boost (+0..+5.5 dB)
        v.gain = velocity * (1.0f + accent_eff * 0.85f);

        // Constant-power-like stereo pan
        const float pan = std::clamp(p.pan, 0.0f, 1.0f);
        const float angle = pan * 1.57079632679f;
        v.pan_l = std::cos(angle) * 1.41421356f;
        v.pan_r = std::sin(angle) * 1.41421356f;

        // Attack envelope (0.1 ms .. 80 ms)
        const float atk = std::clamp(p.attack, 0.0f, 1.0f);
        if (atk > 0.005f) {
            const double atk_sec = 0.0005 + atk * atk * 0.080;
            v.attack_stage = true;
            v.attack_env = 0.0f;
            v.attack_step = static_cast<float>(1.0 / std::max(1.0, atk_sec * sample_rate_));
        } else {
            v.attack_stage = false;
            v.attack_env = 1.0f;
        }

        // Decay envelope (at decay >= 0.98 play full sample naturally)
        const float dec = std::clamp(p.decay, 0.0f, 1.0f);
        if (dec < 0.98f) {
            const double dec_sec = 0.025 + dec * dec * 2.4;
            v.apply_decay = true;
            v.decay_env = 1.0f;
            v.decay_coeff = static_cast<float>(std::exp(-4.60517 / std::max(1.0, dec_sec * sample_rate_)));
        } else {
            v.apply_decay = false;
            v.decay_env = 1.0f;
        }

        // Per-pad Cytomic TPT SVF Filter
        v.filter_mode = std::clamp(p.filter_mode, 0, 3);
        const float eff_cutoff = std::clamp(p.filter_cutoff + accent_eff * 0.22f, 0.0f, 1.0f);
        if (v.filter_mode == 1 && eff_cutoff >= 0.995f && p.filter_res <= 0.01f) {
            v.filter_mode = 0; // Transparent bypass at full-open LP with zero resonance
        } else if (v.filter_mode != 0) {
            const double hz = std::clamp(40.0 * std::exp2(static_cast<double>(eff_cutoff) * 8.8), 40.0, sample_rate_ * 0.44);
            const double g = std::tan(3.141592653589793 * hz / sample_rate_);
            const double q = 0.707 + std::clamp(static_cast<double>(p.filter_res), 0.0, 1.0) * 8.5;
            const double k = 1.0 / q;
            const double a1 = 1.0 / (1.0 + g * (g + k));
            const double a2 = g * a1;
            const double a3 = g * a2;
            v.k = static_cast<float>(k);
            v.a1 = static_cast<float>(a1);
            v.a2 = static_cast<float>(a2);
            v.a3 = static_cast<float>(a3);
        }

        // Warm Drive + accent punch
        const float eff_drive = std::clamp(p.drive + accent_eff * 0.18f, 0.0f, 1.0f);
        if (eff_drive > 0.005f) {
            v.drive_gain = 1.0f + eff_drive * 3.8f;
            v.drive_comp = 1.0f / std::sqrt(1.0f + eff_drive * 1.4f);
        }

        // Snappy transient burst
        const float eff_snappy = std::clamp(p.snappy + accent_eff * 0.12f * p.snappy, 0.0f, 1.0f);
        if (eff_snappy > 0.005f) {
            v.snappy_mix = eff_snappy;
            v.snappy_env = 1.0f;
            v.snappy_decay = static_cast<float>(std::exp(-1.0 / std::max(1.0, sample_rate_ * 0.022)));
        }
    }
};

} // namespace redbird
