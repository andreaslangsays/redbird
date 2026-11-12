#pragma once
#include <algorithm>
#include <cstdint>
#include <cmath>

namespace redbird {

struct SynthCharacter {
    float shape = 0;
    float drift = 0;
    float filter_after_vca = 0;
    float lfo_rate = 1;
};

struct OscillatorCharacter {
    float skew = 0;
    float pitch_ratio = 1;
    float filter_after_vca = 0;

    // Endpoints stay fixed. The derivative adjusts the width of the BLEP at
    // warped edges, while the monotone phase map preserves the fundamental.
    double phase(double p) const { return p + skew * p * (1 - p); }
    double step(double p, double dt) const { return std::min(.49, dt * (1 + skew * (1 - 2 * p))); }
};

struct SynthDrift {
    uint32_t seed = 1;
    uint32_t remaining = 0;
    uint32_t interval = 1;
    float target = 0;
    float value = 0;
    float smoothing = 0;
    float route = 0;

    OscillatorCharacter advance(const SynthCharacter& character, bool starting) {
        if (character.drift > 0) {
            if (remaining == 0) {
                seed ^= seed << 13;
                seed ^= seed >> 17;
                seed ^= seed << 5;
                target = float(seed >> 8) / 8388608.f - 1.f;
                remaining = interval;
            }
            --remaining;
            value += (target - value) * smoothing;
        }
        if (starting) route = character.filter_after_vca;
        else route += (character.filter_after_vca - route) * smoothing;
        if (std::abs(route - character.filter_after_vca) < 1e-5f) route = character.filter_after_vca;
        const float drift = value * character.drift;
        return {std::clamp(character.shape * .72f + drift * .24f, -.96f, .96f),
                1 + drift * .00695f, route};
    }
};

}
