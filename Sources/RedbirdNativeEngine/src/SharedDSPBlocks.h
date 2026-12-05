#pragma once

#include "OriginalControlData.h"
#include "OriginalMixerControl.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace redbird {

// Modern rational tanh approximation for output saturation.
inline float fast_tanh(float x) {
    if (std::isnan(x) || std::isinf(x)) return 0.0f;
    float xc = std::max(-3.0f, std::min(3.0f, x));
    float x2 = xc * xc;
    return xc * (27.0f + x2) / (27.0f + 9.0f * x2);
}

// Public normalized controls map to the original 7-bit control domain.
inline int control_code(float value) {
    return std::isfinite(value) ? static_cast<int>(std::round(std::clamp(value, 0.0f, 1.0f) * 127)) : 0;
}

inline int bass_transpose(float value) {
    return original_controls::tb303Transpose[control_code(value) >> 2];
}

// Drum instrument Level uses squared 7-bit controls (original 808/909 voices).
inline float level_gain(float value) {
    const float x = static_cast<float>(control_code(value)) / 127.0f;
    return x * x;
}

// Mixer faders and sends use a different, logarithmic controller law.
inline float mixer_gain(float value) {
    return original_controls::mixer_level[control_code(value)];
}

// ============================================================================
// Original table data (Redbird 0x10011210), modern warm distortion path
// ============================================================================
class DistortionTable {
public:
    std::array<float, 32 * 256> table{};

    DistortionTable() {
        const double c0 = static_cast<double>(static_cast<float>(0.0010405827779322863));
        const double c1 = 0.3926987648010254;
        const double c2 = 0.003067959100008011;

        for (int shape = 0; shape < 32; ++shape) {
            double angle = 0.0;
            double ramp = 0.0;
            double delta = static_cast<double>(shape * shape) * c0 * c1 + c2;
            for (int idx = 128; idx < 256; ++idx) {
                float res = static_cast<float>(0.7 * (std::sin(angle) * 256.0 * (1.0 - ramp) + ramp * ramp * 256.0));
                table[shape * 256 + idx] = res;
                table[shape * 256 + 256 - idx] = -res;
                angle += delta;
                ramp += 1.0 / 128.0;
            }
            table[shape * 256] = table[shape * 256 + 1];
        }
    }

    inline float wet(float input, float amt, float shp) const {
        const float drive = 1.0f + amt * amt * 3.5f + amt;
        const float driven = fast_tanh(std::clamp(input, -4.0f, 4.0f) * drive * .75f);
        const float x = driven * 127.0f + 128.0f;
        const int idx = std::min(254, static_cast<int>(x));
        const float frac = x - static_cast<float>(idx);
        const int row = static_cast<int>(shp * 20.0f);
        const float a = table[row * 256 + idx], b = table[row * 256 + idx + 1];
        const float tableOut = (a + (b - a) * frac) / 256.0f;
        const float blended = driven * (1.0f - .55f * shp) + tableOut * (.55f * shp);
        return blended * (.85f / std::sqrt(1.0f + amt * 2.2f));
    }

    inline float process(float input, float amount, float shape) const {
        if (!std::isfinite(input) || !std::isfinite(amount) || !std::isfinite(shape)) return 0;
        const float amt = std::clamp(amount, 0.0f, 1.0f), shp = std::clamp(shape, 0.0f, 1.0f);
        if (amt == 0) return input;
        return input * (1 - amt) + wet(input, amt, shp) * amt;
    }
};

// Per-unit stereo history; the shared table has no mutable signal state.
class WarmDistortion {
    float left_ = 0, right_ = 0, coefficient_ = 1, lastShape_ = -1;
    double sampleRate_ = 44100;

public:
    void prepare(double rate) { sampleRate_ = rate; lastShape_ = -1; reset(); }
    void reset() { left_ = right_ = 0; }
    inline void process(float& left, float& right, bool enabled, float amount,
                        float shape, const DistortionTable& table) {
        if (!std::isfinite(left) || !std::isfinite(right) || !std::isfinite(amount) || !std::isfinite(shape)) {
            left = right = 0; reset(); return;
        }
        const float amt = std::clamp(amount, 0.0f, 1.0f), shp = std::clamp(shape, 0.0f, 1.0f);
        if (!enabled || amt == 0) { reset(); return; }
        if (shp != lastShape_) {
            coefficient_ = float(1 - std::exp(-2 * 3.141592653589793 * (8000 - 3500 * shp) / sampleRate_));
            lastShape_ = shp;
        }
        if (left == right && left_ == right_) {
            const float w = table.wet(left, amt, shp);
            left_ += coefficient_ * (w - left_);
            right_ = left_;
            left = right = left * (1 - amt) + left_ * amt;
            return;
        }
        left_ += coefficient_ * (table.wet(left, amt, shp) - left_);
        right_ += coefficient_ * (table.wet(right, amt, shp) - right_);
        left = left * (1 - amt) + left_ * amt;
        right = right * (1 - amt) + right_ * amt;
    }
};

// ============================================================================
// Stereo Compressor (CCompInsert)
// ============================================================================
class StereoCompressor {
public:
    double sample_rate = 44100.0;
    float trim_smoothing = 0.004525f;
    float envelope = 0.0f;
    float attack_coeff = 0.9f;
    float release_coeff = 0.999f;
    float last_threshold = -1.0f;
    float last_ratio = -1.0f;
    float thres_linear = 0.5f;
    float r_eff = 1.0f;

    void init(double sr) {
        sample_rate = sr;
        attack_coeff = static_cast<float>(std::exp(-1.0 / (sr * 0.003)));
        release_coeff = static_cast<float>(std::exp(-1.0 / (sr * 0.100)));
        envelope = 0.0f;
        last_threshold = -1.0f;
        last_ratio = -1.0f;
    }

    void reset() { envelope = 0.0f; }

    inline void process(float& l, float& r, float threshold, float ratio) {
        float peak = std::max(std::abs(l), std::abs(r));
        float coeff = (peak > envelope) ? attack_coeff : release_coeff;
        envelope = peak + (envelope - peak) * coeff;

        if (threshold != last_threshold || ratio != last_ratio) {
            thres_linear = std::pow(10.0f, (-6.0f - 30.0f * std::clamp(threshold, 0.0f, 1.0f)) / 20.0f);
            r_eff = 1.0f + std::clamp(ratio, 0.0f, 1.0f) * 15.0f;
            last_threshold = threshold;
            last_ratio = ratio;
        }
        float gain = 1.0f;
        if (envelope > thres_linear) {
            float excess = envelope - thres_linear;
            gain = (thres_linear + excess / r_eff) / envelope;
        }
        l *= gain;
        r *= gain;
    }
};

// ============================================================================
// Stereo Tempo Delay (CDelayEffect)
// ============================================================================
class TempoDelay {
public:
    static constexpr double kMaxDelaySeconds = 12.0;
    int capacity = 1;
    int valid_frames = 0;
    std::vector<float> buffer_l;
    std::vector<float> buffer_r;
    int write_pos = 0;
    double sample_rate = 44100.0;
    float trim_smoothing = 0.004525f;

    void init(double sr) {
        sample_rate = sr;
        capacity = static_cast<int>(std::ceil(sr * kMaxDelaySeconds)) + 1;
        buffer_l.assign(capacity, 0.0f);
        buffer_r.assign(capacity, 0.0f);
        write_pos = 0;
        valid_frames = 0;
    }

    void reset() {
        valid_frames = 0;
        write_pos = 0;
    }

    inline void process(float in_l, float in_r, float& out_l, float& out_r,
                        int delay_steps, bool triplet, float feedback, float pan, double bpm) {
        double sixteenth = (sample_rate * 60.0) / (bpm * 4.0);
        if (triplet) sixteenth *= (2.0 / 3.0);
        int delay_samples = std::max(1, std::min(capacity - 1, static_cast<int>(sixteenth * std::max(1, delay_steps))));

        int read_pos = write_pos - delay_samples;
        if (read_pos < 0) read_pos += capacity;

        float delayed_l = valid_frames >= delay_samples ? buffer_l[read_pos] : 0.0f;
        float delayed_r = valid_frames >= delay_samples ? buffer_r[read_pos] : 0.0f;

        float fb = std::max(0.0f, std::min(0.95f, feedback));
        buffer_l[write_pos] = in_l + delayed_l * fb;
        buffer_r[write_pos] = in_r + delayed_r * fb;

        if (++write_pos >= capacity) write_pos = 0;
        if (valid_frames < capacity) ++valid_frames;

        float p = std::max(0.0f, std::min(1.0f, pan));
        out_l = delayed_l * std::min(1.0f, 2.0f * (1.0f - p));
        out_r = delayed_r * std::min(1.0f, 2.0f * p);
    }
};

} // namespace redbird
