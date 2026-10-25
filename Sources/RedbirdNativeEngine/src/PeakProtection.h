#pragma once
#include <algorithm>
#include <cmath>

namespace redbird {
// Immediate linked soft-knee peak control. No audio buffering or lookahead;
// only the user-controlled strength is slewed to avoid control-change clicks.
class PeakProtection {
    float strength = .5f;
    bool started = false;
    double smoothing = 0;
public:
    float target_strength = .5f;
    int latency_frames() const { return 0; }
    void set_strength(float value) { target_strength = value; if(!started) strength=value; }
    void prepare(double rate) { smoothing = 1 - std::exp(-1 / (rate * .005)); reset(); }
    void reset() { strength = target_strength; started=false; }
    void process(float* l, float* r) {
        started=true;
        strength += float((target_strength - strength) * smoothing);
        const float peak = std::max(std::abs(l[0]), std::abs(r[0]));
        float required = 1;
        if (peak > .7f * .707945784f) {
            const float excess_db = 20 * std::log10(peak / .7f);
            const float reduction_db = excess_db < 3 ? (excess_db + 3) * (excess_db + 3) / 12 : excess_db;
            required = std::pow(10.f, -reduction_db / 20);
        }
        const float gain = 1 - strength * (1 - required);
        l[0] *= gain; r[0] *= gain;
    }
};
}
