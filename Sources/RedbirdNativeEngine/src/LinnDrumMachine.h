#pragma once

#include "LinnDrum/DrumModel.h"
#include "LinnDrum/Proms.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <memory>
#if !defined(__wasm__)
#include <mutex>
#endif
#include <string>
#include <vector>

namespace redbird {

// LinnDrum / LM-1 / Linn 9000 engine mapped onto Drum 2 (TR-909) slots.
// Sockets 0..9 map to Drum 2 instruments 1..11:
//   0: BD (inst 1)  -> kd::BASS
//   1: SD (inst 2)  -> kd::SNARE
//   2: LT (inst 3)  -> kd::TOMLO   (also accepts Conga Lo / Toms)
//   3: MT (inst 4)  -> kd::TOMMID  (also accepts Conga Hi / Toms)
//   4: HT (inst 5)  -> kd::TOMHI   (also accepts Cowbell / Toms)
//   5: RS (inst 6)  -> kd::SIDESTICK (1980: Claves; also accepts Cabasa)
//   6: CP (inst 7)  -> kd::CLAPS   (also accepts Tambourine)
//   7: HH (inst 8/9)-> kd::HIHAT   (CH closed + OH open, shared voice & choke)
//   8: CR (inst 10) -> kd::CRASH   (1984 accent -> Crash 2)
//   9: RD (inst 11) -> kd::RIDE    (1984 accent -> Ride 2)
class LinnDrumCatalogCache {
public:
    static constexpr int kSockets = 10;
    static constexpr int kEras = 3;

    static constexpr int kSocketKdVoice[kSockets] = {
        kd::BASS, kd::SNARE, kd::TOMLO, kd::TOMMID, kd::TOMHI,
        kd::SIDESTICK, kd::CLAPS, kd::HIHAT, kd::CRASH, kd::RIDE
    };

    static constexpr int kSocketStemGroup[kSockets] = {
        0, // BD -> Kick
        1, // SD -> Snare & Clap
        2, // LT -> Toms
        2, // MT -> Toms
        2, // HT -> Toms
        1, // RS -> Snare & Clap
        1, // CP -> Snare & Clap
        3, // HH -> Hats & Cymbals
        3, // CR -> Hats & Cymbals
        3  // RD -> Hats & Cymbals
    };

    static uint32_t socketAcceptMask(int socket) {
        switch (socket) {
            case 0: return kd::bit(kd::BASS);
            case 1: return kd::bit(kd::SNARE);
            case 2: return kd::bit(kd::TOMLO) | kd::bit(kd::TOMMID) | kd::bit(kd::TOMHI)
                         | kd::bit(kd::CONGALO) | kd::bit(kd::CONGAHI);
            case 3: return kd::bit(kd::TOMMID) | kd::bit(kd::TOMLO) | kd::bit(kd::TOMHI)
                         | kd::bit(kd::CONGAHI) | kd::bit(kd::CONGALO);
            case 4: return kd::bit(kd::TOMHI) | kd::bit(kd::TOMMID) | kd::bit(kd::TOMLO)
                         | kd::bit(kd::COWBELL);
            case 5: return kd::bit(kd::SIDESTICK) | kd::bit(kd::CABASA);
            case 6: return kd::bit(kd::CLAPS) | kd::bit(kd::TAMB);
            case 7: return kd::bit(kd::HIHAT);
            case 8: return kd::bit(kd::CRASH);
            case 9: return kd::bit(kd::RIDE);
            default: return 0;
        }
    }

    static int kitChipForSocket(int kitIndex, int socket) {
        if (socket < 0 || socket >= kSockets) return -1;
        const auto& kits = kd::kitLibrary();
        if (kitIndex < 0 || kitIndex >= static_cast<int>(kits.size())) return -1;
        return kd::kitChip(kitIndex, kSocketKdVoice[socket]);
    }

    static int factoryChipForSocket(int era, int socket) {
        if (era < 0 || era >= kEras || socket < 0 || socket >= kSockets) return -1;
        return kd::factoryChip(era, kSocketKdVoice[socket]);
    }

    static LinnDrumCatalogCache& shared() {
        static LinnDrumCatalogCache instance;
        return instance;
    }

    const kd::Rom* factoryRom(int era, int socket, bool accentVariant) const {
        era = std::clamp(era, 0, kEras - 1);
        socket = std::clamp(socket, 0, kSockets - 1);
        if (era == kd::E1984 && accentVariant) {
            if (socket == 8) return &rom1984Crash2_;
            if (socket == 9) return &rom1984Ride2_;
        }
        return &factoryRoms_[era][socket];
    }

    // Lock-free on hit when preburned; falls back to one-time mutex burn on cache miss.
    const kd::Rom* chipRom(int era, int socket, int chipIndex) {
        era = std::clamp(era, 0, kEras - 1);
        socket = std::clamp(socket, 0, kSockets - 1);
        const auto& lib = kd::chipLibrary();
        if (chipIndex < 0 || chipIndex >= static_cast<int>(lib.size())) {
            return factoryRom(era, socket, false);
        }
        const auto& c = lib[static_cast<size_t>(chipIndex)];
        if (c.kit >= 0) {
            const kd::Rom* cached = kitRoms_[static_cast<size_t>(chipIndex)].load(std::memory_order_acquire);
            if (cached) return cached;
            return burnKitChip(chipIndex);
        }
        if (chipIndex >= kMaxNonKitChips) {
            return factoryRom(era, socket, false);
        }
        const size_t key = static_cast<size_t>(era * kSockets * kMaxNonKitChips + socket * kMaxNonKitChips + chipIndex);
        const kd::Rom* cached = nonKitRoms_[key].load(std::memory_order_acquire);
        if (cached) return cached;
        return burnNonKitChip(era, socket, chipIndex, key);
    }

    void preburnChip(int era, int socket, int chipIndex) {
        if (chipIndex < 0 || chipIndex >= static_cast<int>(kd::chipLibrary().size())) return;
        (void)chipRom(era, socket, chipIndex);
    }

    void preburnKit(int era, int kitIndex) {
        for (int s = 0; s < kSockets; ++s) {
            int chip = kitChipForSocket(kitIndex, s);
            if (chip >= 0) preburnChip(era, s, chip);
        }
    }

private:
    static constexpr int kMaxNonKitChips = 128;

    LinnDrumCatalogCache() {
        const auto& lib = kd::chipLibrary();
        kitRoms_ = std::make_unique<std::atomic<const kd::Rom*>[]>(lib.size());
        for (size_t i = 0; i < lib.size(); ++i) kitRoms_[i].store(nullptr, std::memory_order_relaxed);
        nonKitRoms_ = std::make_unique<std::atomic<const kd::Rom*>[]>(kEras * kSockets * kMaxNonKitChips);
        for (size_t i = 0; i < kEras * kSockets * kMaxNonKitChips; ++i) {
            nonKitRoms_[i].store(nullptr, std::memory_order_relaxed);
        }
        for (int e = 0; e < kEras; ++e) {
            for (int s = 0; s < kSockets; ++s) {
                const int v = kSocketKdVoice[s];
                if (e == kd::E1980 && (v == kd::RIDE || v == kd::CRASH)) {
                    factoryRoms_[e][s] = kd::RomBuilder::build(kd::E1982, v);
                    factoryRoms_[e][s].rate = 28000.0;
                    factoryRoms_[e][s].filterHz = kd::RomBuilder::filterFor(kd::E1980, 28000.0);
                } else {
                    factoryRoms_[e][s] = kd::RomBuilder::build(e, v);
                }
            }
        }
        rom1984Ride2_ = kd::RomBuilder::build(kd::E1984, kd::RIDE, 1);
        rom1984Crash2_ = kd::RomBuilder::build(kd::E1984, kd::CRASH, 1);
    }

    const kd::Rom* burnKitChip(int chipIndex) {
#if !defined(__wasm__)
        std::lock_guard<std::mutex> lock(mutex_);
#endif
        const kd::Rom* existing = kitRoms_[static_cast<size_t>(chipIndex)].load(std::memory_order_acquire);
        if (existing) return existing;
        auto rom = std::make_unique<kd::Rom>(kd::ChipBuilder::build(chipIndex, kd::E1982, 0));
        const kd::Rom* ptr = rom.get();
        storage_.push_back(std::move(rom));
        kitRoms_[static_cast<size_t>(chipIndex)].store(ptr, std::memory_order_release);
        return ptr;
    }

    const kd::Rom* burnNonKitChip(int era, int socket, int chipIndex, size_t key) {
#if !defined(__wasm__)
        std::lock_guard<std::mutex> lock(mutex_);
#endif
        const kd::Rom* existing = nonKitRoms_[key].load(std::memory_order_acquire);
        if (existing) return existing;
        const auto& c = kd::chipLibrary()[static_cast<size_t>(chipIndex)];
        const int nativeSlot = (!c.recreation && c.srcVoice >= 0) ? c.srcVoice : kSocketKdVoice[socket];
        auto rom = std::make_unique<kd::Rom>(kd::ChipBuilder::build(chipIndex, era, nativeSlot));
        const kd::Rom* ptr = rom.get();
        storage_.push_back(std::move(rom));
        nonKitRoms_[key].store(ptr, std::memory_order_release);
        return ptr;
    }

    std::array<std::array<kd::Rom, kSockets>, kEras> factoryRoms_;
    kd::Rom rom1984Ride2_;
    kd::Rom rom1984Crash2_;
    std::unique_ptr<std::atomic<const kd::Rom*>[]> kitRoms_;
    std::unique_ptr<std::atomic<const kd::Rom*>[]> nonKitRoms_;
#if !defined(__wasm__)
    std::mutex mutex_;
#endif
    std::vector<std::unique_ptr<kd::Rom>> storage_;
};

class LinnDrumMachine {
public:
    static constexpr int kSockets = LinnDrumCatalogCache::kSockets;
    static constexpr int kOversample = 2;

    // 0 = TR-909 (inactive), 1 = Linn 1980 (LM-1), 2 = Linn 1982 (LinnDrum), 3 = Linn 1984 (Linn 9000)
    int engine_mode = 0;

    // Mirror of Drum 2 (TR-909) front-panel controls (0..1)
    float param_accent = 0.58f;
    std::array<float, 12> param_tune{};
    std::array<float, 12> param_decay{};
    std::array<float, 12> param_tone{};
    std::array<float, 12> param_level{};
    float param_snappy = 0.65f;

    // Linn-specific controls
    std::array<float, kSockets> param_pan{};        // 0..1 (0.5 = center)
    std::array<float, 3> param_extra_tune{};        // 0: RS, 1: CP, 2: HH (0..1, 0.5 = 0 st)
    std::array<int, kSockets> param_chip{};         // 0 = Factory Stock for era, >=1 = chipIndex + 1

    void prepare(double sample_rate) {
        host_rate_ = std::max(22050.0, sample_rate);
        os_rate_ = host_rate_ * static_cast<double>(kOversample);
        // Ensure stock ROMs are constructed during prepare (off audio thread).
        (void)LinnDrumCatalogCache::shared();

        param_tune.fill(0.5f);
        param_decay.fill(0.5f);
        param_decay[1] = 0.55f;
        param_decay[8] = 0.50f;
        param_decay[9] = 0.65f;
        param_tone.fill(0.55f);
        param_tone[1] = 0.65f;
        param_level.fill(0.75f);
        param_level[1] = 0.85f;
        param_level[2] = 0.80f;
        param_level[3] = 0.70f;
        param_level[4] = 0.70f;
        param_level[5] = 0.70f;
        param_pan.fill(0.5f);
        param_extra_tune.fill(0.5f);
        param_chip.fill(0);

        smooth_coeff_ = static_cast<float>(1.0 - std::exp(-1.0 / (0.01 * os_rate_)));
        dc_coeff_ = 1.0 - 2.0 * kd::kPi * 8.0 / host_rate_;
        const double aa_cutoff = std::min(19500.0, host_rate_ * 0.42);
        aa_l_.set(0, aa_cutoff, 0.70710678, os_rate_);
        aa_r_.set(0, aa_cutoff, 0.70710678, os_rate_);
        for (auto& g : aa_group_) g.set(0, aa_cutoff, 0.70710678, os_rate_);

        reset();
        snap_smoothers();
    }

    void reset() {
        for (auto& v : voices_) {
            v.active = false;
            v.recon.reset();
        }
        aa_l_.reset();
        aa_r_.reset();
        for (auto& g : aa_group_) g.reset();
        dc_l_ = dc_r_ = dcx_l_ = dcx_r_ = 0.0;
        for (int g = 0; g < 4; ++g) { dc_grp_[g] = dcx_grp_[g] = 0.0; }
    }

    void settle() {
        snap_smoothers();
    }

    bool active() const { return engine_mode >= 1 && engine_mode <= 3; }
    int era() const { return std::clamp(engine_mode - 1, 0, 2); }

    void choke_hi_hats() {
        voices_[7].choke(os_rate_);
    }

    void trigger(int instrument, float velocity, float tune_override, float decay_override,
                 float tone_override, bool /*variant*/, float snappy_override) {
        if (!active() || instrument < 1 || instrument > 11 || !std::isfinite(velocity) || velocity <= 0.0f) return;
        const int socket = socket_for_instrument(instrument);
        const bool is_open_hat = (instrument == 9);
        const bool accent_variant = (velocity >= 0.92f);
        const float gain = std::clamp(velocity, 0.05f, 1.5f);
        fire_socket(socket, instrument, gain, is_open_hat, accent_variant,
                    tune_override, decay_override, tone_override, snappy_override);
    }

    void step(const uint8_t* row, bool flam) {
        if (!active() || !row) return;
        const bool global_accent = row[0] > 0;
        const int e = era();
        for (int inst = 1; inst <= 11; ++inst) {
            const uint8_t hit = row[inst];
            if (hit == 0) continue;
            if (flam && hit < 3) continue;

            // Compute authentic Linn dynamics scaled by TR-909 Accent knob & step level.
            const bool is_high = (hit == 2 || hit == 4);
            const float acc = std::clamp(param_accent, 0.0f, 1.0f);
            float dyn = 1.0f;
            if (e == kd::E1980) {
                const float soft = 0.85f - 0.38f * acc;
                dyn = (is_high || global_accent) ? 1.0f : soft;
            } else if (e == kd::E1982) {
                const float soft = 0.78f - 0.36f * acc;
                const float med = 0.84f - 0.14f * acc;
                dyn = (is_high && global_accent) ? 1.12f : (is_high || global_accent) ? 1.0f : (hit >= 3 ? med : soft);
            } else {
                const float soft = 0.76f - 0.40f * acc;
                const float med = 0.82f - 0.14f * acc;
                dyn = (is_high && global_accent) ? 1.14f : (is_high || global_accent) ? 1.0f : (hit >= 3 ? med : soft);
            }
            if (flam) dyn *= 0.78f;

            const int socket = socket_for_instrument(inst);
            const bool is_open_hat = (inst == 9);
            const bool accent_variant = is_high || global_accent;
            fire_socket(socket, inst, dyn, is_open_hat, accent_variant, -1.f, -1.f, -1.f, -1.f);
        }
    }

    void render_sample_stereo_groups(float& out_l, float& out_r, float* groups) {
        if (!active()) {
            out_l = out_r = 0.0f;
            for (int g = 0; g < 4; ++g) groups[g] = 0.0f;
            return;
        }

        float target_level[kSockets];
        float target_pan_l[kSockets];
        float target_pan_r[kSockets];
        for (int s = 0; s < kSockets; ++s) {
            const float l = std::clamp(level_for_socket(s), 0.0f, 1.0f);
            target_level[s] = l * l * 1.15f;
            const float pan = std::clamp(param_pan[s], 0.0f, 1.0f) * 2.0f - 1.0f;
            const float angle = (pan + 1.0f) * static_cast<float>(kd::kPi * 0.25);
            target_pan_l[s] = std::cos(angle);
            target_pan_r[s] = std::sin(angle);
        }

        double filt_l = 0.0, filt_r = 0.0;
        double filt_grp[4]{};

        for (int os = 0; os < kOversample; ++os) {
            float mix_l = 0.0f, mix_r = 0.0f;
            float grp[4]{};
            for (int s = 0; s < kSockets; ++s) {
                sm_level_[s] += (target_level[s] - sm_level_[s]) * smooth_coeff_;
                sm_pan_l_[s] += (target_pan_l[s] - sm_pan_l_[s]) * smooth_coeff_;
                sm_pan_r_[s] += (target_pan_r[s] - sm_pan_r_[s]) * smooth_coeff_;
                if (!voices_[s].active) continue;
                const float sample = voices_[s].tick() * sm_level_[s];
                mix_l += sample * sm_pan_l_[s];
                mix_r += sample * sm_pan_r_[s];
                grp[LinnDrumCatalogCache::kSocketStemGroup[s]] += sample;
            }
            // KnightDrum output op-amp soft limit, calibrated to match OpenRB TR-909 headroom.
            constexpr float kBusHeadroom = 0.82f * 1.15f;
            constexpr float kCalibration = 1.60f;
            const float lim_l = std::tanh(mix_l * kBusHeadroom) * 0.9f * kCalibration;
            const float lim_r = std::tanh(mix_r * kBusHeadroom) * 0.9f * kCalibration;
            filt_l = aa_l_.p(static_cast<double>(lim_l));
            filt_r = aa_r_.p(static_cast<double>(lim_r));
            for (int g = 0; g < 4; ++g) {
                const float lim_g = std::tanh(grp[g] * kBusHeadroom * 0.70710678f) * 0.9f * kCalibration;
                filt_grp[g] = aa_group_[g].p(static_cast<double>(lim_g));
            }
        }

        // 8 Hz DC blocker at host sample rate (exact KnightDrum output stage).
        dc_l_ = filt_l - dcx_l_ + dc_coeff_ * dc_l_;
        dcx_l_ = filt_l;
        dc_r_ = filt_r - dcx_r_ + dc_coeff_ * dc_r_;
        dcx_r_ = filt_r;
        out_l = std::isfinite(dc_l_) ? static_cast<float>(dc_l_) : 0.0f;
        out_r = std::isfinite(dc_r_) ? static_cast<float>(dc_r_) : 0.0f;

        for (int g = 0; g < 4; ++g) {
            dc_grp_[g] = filt_grp[g] - dcx_grp_[g] + dc_coeff_ * dc_grp_[g];
            dcx_grp_[g] = filt_grp[g];
            groups[g] = std::isfinite(dc_grp_[g]) ? static_cast<float>(dc_grp_[g]) : 0.0f;
        }
    }

private:
    static int socket_for_instrument(int inst) {
        switch (inst) {
            case 1: return 0; // BD
            case 2: return 1; // SD
            case 3: return 2; // LT
            case 4: return 3; // MT
            case 5: return 4; // HT
            case 6: return 5; // RS
            case 7: return 6; // CP
            case 8: return 7; // CH
            case 9: return 7; // OH (shared HH socket)
            case 10: return 8; // CR
            case 11: return 9; // RD
            default: return 0;
        }
    }

    float level_for_socket(int socket) const {
        switch (socket) {
            case 0: return param_level[1];
            case 1: return param_level[2];
            case 2: return param_level[3];
            case 3: return param_level[4];
            case 4: return param_level[5];
            case 5: return param_level[6];
            case 6: return param_level[7];
            case 7: return param_level[8];
            case 8: return param_level[10];
            case 9: return param_level[11];
            default: return 0.75f;
        }
    }

    double tune_semis_for_socket(int socket, float tune_override) const {
        float norm = 0.5f;
        if (tune_override >= 0.0f) {
            norm = std::clamp(tune_override, 0.0f, 1.0f);
        } else {
            switch (socket) {
                case 0: norm = param_tune[1]; break;
                case 1: norm = param_tune[2]; break;
                case 2: norm = param_tune[3]; break;
                case 3: norm = param_tune[4]; break;
                case 4: norm = param_tune[5]; break;
                case 5: norm = param_extra_tune[0]; break;
                case 6: norm = param_extra_tune[1]; break;
                case 7: norm = param_extra_tune[2]; break;
                case 8: norm = param_tune[10]; break;
                case 9: norm = param_tune[11]; break;
                default: norm = 0.5f; break;
            }
        }
        return (static_cast<double>(std::clamp(norm, 0.0f, 1.0f)) - 0.5) * 24.0;
    }

    void fire_socket(int socket, int inst, float gain, bool is_open_hat, bool accent_variant,
                     float tune_override, float decay_override, float tone_override, float snappy_override) {
        auto& cache = LinnDrumCatalogCache::shared();
        const int e = era();
        const int chip_sel = param_chip[socket];
        const kd::Rom* rom = (chip_sel > 0)
            ? cache.chipRom(e, socket, chip_sel - 1)
            : cache.factoryRom(e, socket, accent_variant);
        if (!rom || rom->data.empty()) return;

        const double tune_semis = tune_semis_for_socket(socket, tune_override);
        float decay_mul = 1.0f;

        if (socket == 7) {
            if (!is_open_hat) {
                // Authentic LinnDrum Hi-Hat Decay VCA formula.
                const float k = std::clamp(decay_override >= 0.0f ? decay_override : param_decay[8], 0.0f, 1.0f);
                const double t_sec = 0.025 * (1.0 + 26.0 * static_cast<double>(k) * static_cast<double>(k));
                decay_mul = static_cast<float>(std::exp(-1.0 / (t_sec * os_rate_)));
            } else {
                const float k = std::clamp(decay_override >= 0.0f ? decay_override : param_decay[9], 0.0f, 1.0f);
                if (k < 0.92f) {
                    const double t_sec = 0.06 * std::pow(32.0, static_cast<double>(k) / 0.92);
                    decay_mul = static_cast<float>(std::exp(-1.0 / (t_sec * os_rate_)));
                }
            }
        } else if (socket == 0 || (socket >= 2 && socket <= 4)) {
            // BD & Toms VCA decay shaping: natural full EPROM above 0.85, progressively tighter below.
            const float k = std::clamp(decay_override >= 0.0f ? decay_override : param_decay[inst], 0.0f, 1.0f);
            if (k < 0.85f) {
                const double t_sec = 0.03 * std::pow(80.0, static_cast<double>(k) / 0.85);
                decay_mul = static_cast<float>(std::exp(-1.0 / (t_sec * os_rate_)));
            }
        } else if (socket == 1) {
            // Snare SNAP knob controls snare VCA tightness / crack.
            const float k = std::clamp(snappy_override >= 0.0f ? snappy_override : param_snappy, 0.0f, 1.0f);
            if (k < 0.65f) {
                const double t_sec = 0.035 * std::pow(35.0, static_cast<double>(k) / 0.65);
                decay_mul = static_cast<float>(std::exp(-1.0 / (t_sec * os_rate_)));
            } else {
                gain *= 1.0f + (k - 0.65f) * 0.45f;
            }
        }

        if (!voices_[socket].active) {
            const float l = std::clamp(level_for_socket(socket), 0.0f, 1.0f);
            sm_level_[socket] = l * l * 1.15f;
            const float pan = std::clamp(param_pan[socket], 0.0f, 1.0f) * 2.0f - 1.0f;
            const float angle = (pan + 1.0f) * static_cast<float>(kd::kPi * 0.25);
            sm_pan_l_[socket] = std::cos(angle);
            sm_pan_r_[socket] = std::sin(angle);
        }

        voices_[socket].trigger(rom, os_rate_, tune_semis, gain, decay_mul);

        // Voice-card analog reconstruction filter override for BD (ATK) and SD (TONE).
        if (socket == 0 || socket == 1) {
            const float def = (socket == 0) ? 0.65f : 0.55f;
            const float tone = std::clamp(tone_override >= 0.0f ? tone_override : param_tone[inst], 0.0f, 1.0f);
            const double scale = (tone >= def)
                ? (1.0 + static_cast<double>(tone - def) / std::max(0.05, 1.0 - def) * 0.85)
                : (0.18 + static_cast<double>(tone) / std::max(0.05, static_cast<double>(def)) * 0.82);
            const double cutoff = std::clamp(rom->filterHz * scale, 500.0, std::min(19500.0, os_rate_ * 0.45));
            voices_[socket].recon.set(0, cutoff, 0.62, os_rate_);
        }
    }

    void snap_smoothers() {
        for (int s = 0; s < kSockets; ++s) {
            const float l = std::clamp(level_for_socket(s), 0.0f, 1.0f);
            sm_level_[s] = l * l * 1.15f;
            const float pan = std::clamp(param_pan[s], 0.0f, 1.0f) * 2.0f - 1.0f;
            const float angle = (pan + 1.0f) * static_cast<float>(kd::kPi * 0.25);
            sm_pan_l_[s] = std::cos(angle);
            sm_pan_r_[s] = std::sin(angle);
        }
    }

    double host_rate_ = 44100.0;
    double os_rate_ = 88200.0;
    float smooth_coeff_ = 0.001f;
    double dc_coeff_ = 0.999;

    std::array<kd::VoicePlayer, kSockets> voices_{};
    std::array<float, kSockets> sm_level_{};
    std::array<float, kSockets> sm_pan_l_{};
    std::array<float, kSockets> sm_pan_r_{};
    kd::Biquad aa_l_{}, aa_r_{};
    std::array<kd::Biquad, 4> aa_group_{};
    double dc_l_ = 0.0, dc_r_ = 0.0, dcx_l_ = 0.0, dcx_r_ = 0.0;
    std::array<double, 4> dc_grp_{};
    std::array<double, 4> dcx_grp_{};
};

} // namespace redbird
