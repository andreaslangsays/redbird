#pragma once
#include "OriginalPCFData.h"
#include <algorithm>
#include <array>
#include <cmath>
#include <limits>

namespace redbird {
// Original initializers: LP 0x100172c4, BP 0x10017574 (nominal 44.1 kHz).
// Host-rate adaptation, interpolation and control slew are modern extensions.
// Equations reconstructed from the original PCF initializers. Tables are built
// during preparation; the callback never calls pow/exp/cos/sqrt for filtering.
struct PCFCoefficient {
    double feedback1=0, feedback2=0;
    float lowpass=0, bandpass=0;
};
class PCFCoefficients {
    std::array<std::array<PCFCoefficient,512>,8> table{};
    float last_cutoff=-1, last_q=-1;
    PCFCoefficient cached;
public:
    void prepare(double rate) {
        constexpr double ratio=1.0145453214645386;
        for(int q=0;q<8;++q) {
            const double shape=.52*std::pow(1.7799999713897705,q);
            const double frequency_scale=.6+q*double(1.f/7)*.4;
            for(int i=0;i<512;++i) {
                const double frequency=std::min(.4, .4*std::pow(ratio,i-511)*frequency_scale*44100/rate);
                const double blend=std::clamp(i*i/128000.0-.3,0.0,1.0);
                const double quality=(1-blend)*(.5+q/6.0)+blend*shape;
                const double pole=std::exp(-3.141592654*frequency/quality);
                // Double feedback retains the stable-pole margin at low cutoff/high rates.
                const double a1=2*pole*std::cos(6.283185308*frequency),a2=pole*pole;
                const double dc=std::max(0.0,1-a1+a2);
                const double normalizer=((quality>4 ? 3 : quality)+1)*.8;
                table[q][i]={a1,a2,float(2*dc/normalizer),float(3*std::cos(3.141592654*frequency)*std::sqrt(dc)/normalizer)};
            }
        }
        last_cutoff=last_q=-1;
    }
    PCFCoefficient at(float cutoff,float q) {
        if(cutoff==last_cutoff && q==last_q)return cached;
        const float position=std::clamp(cutoff,0.f,1.f)*511;
        const int index=std::min(510,int(position));
        const float fraction=position-index;
        // Original Q uses eight banks. Interpolate between banks for smooth
        // host automation while retaining the exact original 7-bit landmarks.
        const float bank=std::min(7.f,float(std::round(std::clamp(q,0.f,1.f)*127))/16);
        const int lower=std::min(6,int(bank));const float bank_fraction=bank-lower;
        const auto interpolate=[](PCFCoefficient a,PCFCoefficient b,float f) {
            return PCFCoefficient{a.feedback1+(b.feedback1-a.feedback1)*f,a.feedback2+(b.feedback2-a.feedback2)*f,
                a.lowpass+(b.lowpass-a.lowpass)*f,a.bandpass+(b.bandpass-a.bandpass)*f};
        };
        cached=interpolate(interpolate(table[lower][index],table[lower][index+1],fraction),
            interpolate(table[lower+1][index],table[lower+1][index+1],fraction),bank_fraction);
        last_cutoff=cutoff;last_q=q;return cached;
    }
};

// One state per stereo side, one shared prepared coefficient table per engine.
class PatternFilter {
    PCFCoefficients* coefficients=nullptr;
    double previous=0,older=0,last_input=0;
    double sample_rate=44100, smoothing_time=.003, cutoff_smoothing=0, smoothed_cutoff=0;
    bool has_cutoff=false, last_bandpass=false;
public:
    void prepare(double rate,PCFCoefficients& table) {
        sample_rate=rate;coefficients=&table;
        cutoff_smoothing=1-std::exp(-1/(rate*smoothing_time));reset();
    }
    void set_smoothing(double seconds) {
        if(seconds!=smoothing_time) { smoothing_time=seconds;cutoff_smoothing=1-std::exp(-1/(sample_rate*seconds)); }
    }
    void reset() { previous=older=last_input=0;has_cutoff=false; }
    bool state_equals(const PatternFilter& other) const {
        return previous==other.previous && older==other.older && last_input==other.last_input &&
            has_cutoff==other.has_cutoff && smoothed_cutoff==other.smoothed_cutoff &&
            last_bandpass==other.last_bandpass && smoothing_time==other.smoothing_time;
    }
    float process(float input,float cutoff,float q,bool bandpass,float maximum_cutoff=1) {
        if(!coefficients || !std::isfinite(input)) { reset();return 0; }
        const double target=std::clamp(double(cutoff),0.0,1.0);
        if(!has_cutoff) { smoothed_cutoff=target;has_cutoff=true;last_bandpass=bandpass; }
        else smoothed_cutoff+=cutoff_smoothing*(target-smoothed_cutoff);
        if(std::abs(target-smoothed_cutoff)<1e-9)smoothed_cutoff=target;
        smoothed_cutoff=std::min(smoothed_cutoff,double(maximum_cutoff));
        if(last_bandpass!=bandpass) { previous=older=last_input=0;last_bandpass=bandpass; }
        const auto c=coefficients->at(float(smoothed_cutoff),q);
        const double output=(bandpass?c.bandpass*(double(input)-last_input):c.lowpass*double(input))+
            c.feedback1*previous-c.feedback2*older;
        older=previous;previous=output;last_input=input;
        if(!std::isfinite(output) || std::abs(output)>std::numeric_limits<float>::max()) { reset();return 0; }
        if(std::abs(previous)<1e-24)previous=0;
        if(std::abs(older)<1e-24)older=0;
        return float(output);
    }
};

class NativePCFEnvelope {
    inline static constexpr std::array<float,16> original_decay{
        .99f,.993f,.995f,.996f,.997f,.998f,.999f,.9993f,.9995f,.9996f,.9997f,.9998f,.9999f,.99993f,.99995f,1.f};
    std::array<double,16> decay_poles{};
    double rate=44100,remaining=0,envelope=0,opening=0,attack_pole=0;
    float last_frequency=-1,last_amount=-1,last_decay=-1;
    double base=0;int amount_code=0,decay_index=0,step=0,last_pattern=-1;
    bool slow_attack=false,started=false;
    static int code(float v) { return int(std::round(std::clamp(v,0.f,1.f)*127)); }
public:
    static double base_opening(float frequency) { return code(frequency)*4.0/511; }
    static double trigger_amount(uint8_t encoded,float frequency,float amount) {
        return std::min((int(encoded)*code(amount)>>5)/511.0,std::max(0.0,1-base_opening(frequency)));
    }
    static double decay_seconds(float decay) {
        const double pole=original_decay[code(decay)>>3];
        return pole==1?INFINITY:-4/(44100*std::log(pole));
    }
    static double attack_seconds() { return -4/(44100*std::log(double(.995f))); }
    void prepare(double sr) {
        rate=sr;
        const double scale=44100/(4*sr);
        for(int i=0;i<16;++i)decay_poles[i]=std::pow(double(original_decay[i]),scale);
        attack_pole=std::pow(double(.995f),scale);reset();
    }
    void reset() {
        remaining=envelope=opening=0;step=0;last_pattern=-1;slow_attack=started=false;
        last_frequency=last_amount=last_decay=-1;
    }
    float advance(int pattern,double bpm,float frequency,float amount,float decay) {
        if(frequency!=last_frequency) { base=code(frequency)*4.0/511;last_frequency=frequency; }
        if(amount!=last_amount) { amount_code=code(amount);last_amount=amount; }
        if(decay!=last_decay) { decay_index=code(decay)>>3;last_decay=decay; }
        if(!started) { opening=base;started=true; }
        if(pattern!=last_pattern) { remaining=0;step=0;last_pattern=pattern; }
        if(remaining<=0) {
            const auto encoded=original_pcf::cells[pattern*32+step];
            if(encoded) {
                envelope=std::min((int(encoded)*amount_code>>5)/511.0,std::max(0.0,1-base));
                slow_attack=(encoded&1)!=0;
            }
            step=(step+1)%original_pcf::periods[pattern];
            remaining+=rate*240/bpm/original_pcf::grids[pattern];
        }
        --remaining;envelope*=decay_poles[decay_index];
        const double target=base+envelope;
        opening=slow_attack?target+(opening-target)*attack_pole:target;
        return float(std::clamp(opening,0.0,1.0));
    }
};
}
