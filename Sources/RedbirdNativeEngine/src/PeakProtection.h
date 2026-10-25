#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>

namespace redbird {
// Fixed-storage linked stereo lookahead. All buses retain the same delay at
// every strength; reduction applies only to the master before its waveshaper.
class PeakProtection {
    static constexpr int max_delay = 576; // 3 ms at the maximum supported 192 kHz.
    static constexpr int buses = 13;
    std::array<std::array<float, buses>, max_delay + 1> left{}, right{};
    std::array<float, max_delay + 1> peaks{};
    std::array<uint64_t, max_delay + 1> times{};
    int delay = 133, capacity = 134, write = 0, head = 0, count = 0;
    uint64_t clock = 0;
    double attack = 0, release = 0, smoothing = 0;
    float envelope_gain = 1, strength = .5f;
public:
    float target_strength = .5f;
    int latency_frames() const { return delay; }
    void set_strength(float value) { target_strength = value; if (clock == 0) strength = value; }
    void prepare(double rate) {
        delay = std::clamp(int(std::ceil(rate * .003)), 1, max_delay);
        capacity = delay + 1;
        attack = std::exp(-1 / (rate * .0005));
        release = std::exp(-1 / (rate * .030));
        smoothing = 1 - std::exp(-1 / (rate * .005));
        reset();
    }
    void reset() {
        write = head = count = 0; clock = 0;
        envelope_gain = 1; strength = target_strength;
        // Old ring contents are invalid until the delay fills again.
    }
    void process(float* l, float* r) {
        for (int b = 0; b < buses; ++b) { left[write][b] = l[b]; right[write][b] = r[b]; }
        const float peak = std::max(std::abs(l[0]), std::abs(r[0]));
        while (count && times[head] + uint64_t(delay) < clock) { head = (head + 1) % capacity; --count; }
        while (count && peaks[(head + count - 1) % capacity] <= peak) --count;
        int tail = (head + count) % capacity;
        peaks[tail] = peak; times[tail] = clock; ++count;
        const float window_peak = peaks[head];
        float required = 1;
        // Soft knee around 0.7 (-3.1 dBFS). Below the knee, unity is exact.
        if (window_peak > .7f * .707945784f) {
            const float excess_db = 20 * std::log10(window_peak / .7f);
            const float reduction_db = excess_db < 3 ? (excess_db + 3) * (excess_db + 3) / 12 : excess_db;
            required = std::pow(10.f, -reduction_db / 20);
        }
        const double coefficient = required < envelope_gain ? attack : release;
        envelope_gain = float(required + (envelope_gain - required) * coefficient);
        strength += float((target_strength - strength) * smoothing);
        const float gain = 1 - strength * (1 - envelope_gain);
        const int read = (write + 1) % capacity;
        for (int b = 0; b < buses; ++b) {
            l[b] = clock >= uint64_t(delay) ? left[read][b] : 0;
            r[b] = clock >= uint64_t(delay) ? right[read][b] : 0;
        }
        l[0] *= gain; r[0] *= gain;
        write = read; ++clock;
    }
};
}
