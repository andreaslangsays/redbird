#pragma once

#include <array>
#include <cmath>
#include <cstddef>

namespace redbird {

// Causal conversion from OpenRB's native clock. Equal-rate renders pass through.
template <std::size_t Channels, bool InterpolateFromCurrentFrame = false>
class OpenRBResampler {
    static constexpr double native_rate = 44100.0;

    struct LowPassSection {
        double b0 = 0, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
        double state1 = 0, state2 = 0;

        void prepare(double g, double q) {
            const double norm = 1.0 / (1.0 + g / q + g * g);
            b0 = g * g * norm;
            b1 = 2.0 * b0;
            b2 = b0;
            a1 = 2.0 * (g * g - 1.0) * norm;
            a2 = (1.0 - g / q + g * g) * norm;
        }

        double process(double input) {
            const double output = b0 * input + state1;
            state1 = b1 * input - a1 * output + state2;
            state2 = b2 * input - a2 * output;
            return output;
        }
    };

    using Frame = std::array<float, Channels>;
    std::array<std::array<LowPassSection, 4>, Channels> antialias_{};
    double step_ = 1.0, phase_ = 0.0;
    Frame previous_{}, current_{};
    bool started_ = false;

    template <class Source>
    Frame source_frame(Source& source) {
        auto frame = source();
        if (step_ > 1.0) {
            for (std::size_t channel = 0; channel < Channels; ++channel) {
                double sample = frame[channel];
                for (auto& section : antialias_[channel]) sample = section.process(sample);
                frame[channel] = static_cast<float>(sample);
            }
        }
        return frame;
    }

public:
    void prepare(double sample_rate) {
        step_ = native_rate / sample_rate;
        if (step_ > 1.0) {
            constexpr double pi = 3.14159265358979323846;
            const double g = std::tan(pi * .44 * sample_rate / native_rate);
            for (auto& channel : antialias_) {
                for (unsigned i = 0; i < channel.size(); ++i) {
                    channel[i].prepare(g, .5 / std::cos((2 * i + 1) * pi / 16));
                }
            }
        }
        reset();
    }

    void reset() {
        phase_ = 0;
        previous_.fill(0);
        current_.fill(0);
        started_ = false;
        for (auto& channel : antialias_) {
            for (auto& section : channel) section.state1 = section.state2 = 0;
        }
    }

    template <class Source>
    Frame next(Source source) {
        if (step_ == 1.0) return source();
        if (!started_) {
            if constexpr (InterpolateFromCurrentFrame) previous_ = source_frame(source);
            current_ = source_frame(source);
            started_ = true;
        }
        while (phase_ >= 1.0) {
            previous_ = current_;
            current_ = source_frame(source);
            phase_ -= 1.0;
        }
        Frame result{};
        for (std::size_t channel = 0; channel < Channels; ++channel) {
            result[channel] = previous_[channel] + static_cast<float>(phase_) * (current_[channel] - previous_[channel]);
        }
        phase_ += step_;
        return result;
    }
};

} // namespace redbird
