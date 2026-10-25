#pragma once
#include <array>
#include <algorithm>
#include <cmath>
namespace redbird {
class CustomPCF {
public:
    bool enabled=false, bandpass=false;
    float frequency=.35f, resonance=.65f, amount=.5f, smoothing=.1f, maximum_opening=.85f, maximum_resonance=.7f;
    std::array<float,64> steps{};
    int length=32;
    double phase=0, phase_error=0;
    void reset_clock(){phase=phase_error=0;}
    CustomPCF(){ for(int i=0;i<32;i++) steps[i]=float(i%8)/7; }
    void set_steps(const float* data,int count) {
        if(!data || (count!=16 && count!=32 && count!=64)) return;
        for(int i=0;i<count;i++) if(!std::isfinite(data[i]) || data[i]<0 || data[i]>1) return;
        std::copy_n(data,count,steps.begin()); length=count; // Preserve clock on edits.
    }
    float cutoff() const { return std::min(maximum_opening,frequency+steps[std::min(length-1,int(phase*length+1e-9))]*amount); }
    void advance(double bpm,double rate) {
        const double increment=bpm/(rate*240)-phase_error;
        const double next=phase+increment;
        phase_error=(next-phase)-increment; phase=next;
        if(phase>=1-1e-12){phase=std::max(0.,phase-1);phase_error=0;}
    }
    double slew_seconds() const { return .003+.097*double(smoothing)*double(smoothing); }
};
}
