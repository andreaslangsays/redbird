#pragma once
#include <algorithm>
#include <array>
#include <cmath>

namespace redbird {
// Control abstraction of the original 303 initializer (0x100234a0), not a
// replacement for our ladder models. Original Q depends on both bank and cutoff;
// its passband normalization is 1 / (.8 * (normalized Q + 1)).
struct SynthResonancePoint { float feedback=0, relative_level=1; };
class SynthResonanceTable {
    static constexpr int intervals=1024;
    static constexpr double maximum_frequency=17640;
    std::array<std::array<SynthResonancePoint,intervals+1>,8> table{};
    static double quality(double hz,int bank) {
        const double frequency_scale=.6+bank*double(1.f/7)*.4;
        const double index=std::clamp(1023*(1+std::log(std::max(1.,hz)/(maximum_frequency*frequency_scale))/std::log(1602.)),0.,1023.);
        const double blend=std::clamp(index*index/512000.-.3,0.,1.);
        return (1-blend)*(.5+bank/6.)+blend*(.52*std::pow(1.7799999713897705,bank));
    }
    static double normalizer(double q) { return .8*(1+(q>4?3:q)); }
public:
    SynthResonanceTable() {
        for(int i=0;i<=intervals;++i) {
            const double hz=maximum_frequency*i/intervals,base=quality(hz,0);
            for(int bank=0;bank<8;++bank) {
                const double q=quality(hz,bank);
                table[bank][i]={float(4*(1-base/q)),float(normalizer(base)/normalizer(q))};
            }
        }
    }
    SynthResonancePoint at(double hz,float resonance) const {
        const double position=std::clamp(hz/maximum_frequency,0.,1.)*intervals;
        const int i=std::min(intervals-1,int(position));const float fraction=float(position-i);
        // Spread the original eight bank landmarks across the full modern knob
        // and interpolate to avoid the original 16-code resonance steps.
        const float bank=std::clamp(resonance,0.f,1.f)*7;
        const int lower=std::min(6,int(bank));const float f=bank-lower;
        const auto mix=[](SynthResonancePoint a,SynthResonancePoint b,float t) {
            return SynthResonancePoint{a.feedback+(b.feedback-a.feedback)*t,a.relative_level+(b.relative_level-a.relative_level)*t};
        };
        return mix(mix(table[lower][i],table[lower][i+1],fraction),mix(table[lower+1][i],table[lower+1][i+1],fraction),f);
    }
};
// Both synth tracks share immutable data. Default control/filter construction
// touches this during engine creation, before the first audio callback.
inline const SynthResonanceTable& synth_resonance_table() { static const SynthResonanceTable table;return table; }
}
