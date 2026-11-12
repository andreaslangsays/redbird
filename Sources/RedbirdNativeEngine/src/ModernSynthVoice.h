#pragma once
#include "SynthResonance.h"
#include "SynthCharacter.h"
#include <array>
#include <algorithm>
#include <cmath>
namespace redbird {
// Tables are prepared during engine creation, never first touched by the callback.
struct SynthTables {
    static constexpr int size=1024, levels=9;
    std::array<std::array<std::array<float,size+1>,levels>,4> waves{};
    SynthTables() {
        constexpr double tau=6.283185307179586;
        for(int w=0;w<4;++w) for(int level=0;level<levels;++level) {
            const int harmonics=1<<level;
            double energy=0;
            for(int i=0;i<=size;++i) {
                double sum=0, p=tau*i/size;
                for(int h=1;h<=harmonics;++h) {
                    double a=w==0?(h==1?1:0):w==1?((h&1)?((h%4==1?1:-1)/double(h*h)):0):w==2?((h&1)?1.0/h:0):1.0/h;
                    sum+=a*std::sin(p*h);
                }
                waves[w][level][i]=float(sum*(w==2?0.636619772:w==3?0.636619772:1));
                if(i<size)energy+=double(waves[w][level][i])*waves[w][level][i];
            }
            // Equal RMS at every morph endpoint, including the fundamental-only bank.
            const float gain=float(std::sqrt(.5*size/energy));
            for(auto& value:waves[w][level])value*=gain;
        }
    }
    float lookup(int wave,int level,double phase) const {
        phase-=std::floor(phase);double pos=phase*size;int i=int(pos);float f=float(pos-i);
        auto& t=waves[wave][level];return t[i]+f*(t[i+1]-t[i]);
    }
};
inline const SynthTables& synth_tables(){static const SynthTables bank;return bank;}


// Track controls are advanced once per output sample, regardless of voice count.
struct SynthVoiceControls {
    const SynthTables* tables=nullptr;
    const SynthResonanceTable* resonance_table=&synth_resonance_table();
    double sr=44100,lfo=0,base_cutoff=30;
    int mode=0;
    OscillatorCharacter character;
    float smoothing=.004f,glide=.001f,highpass_pole=0;
    float filter_slope_mix=1, resonance_scale=1;
    float attack_coeff=.01f,decay_coeff=.001f,release_coeff=.001f,env_coeff=.001f;
    std::array<float,6> current{},smooth_extra{};
};
// Only note-dependent state lives here; no delay buffers or parameter smoothing.
struct ModernSynthVoice {
    const SynthTables* tables=nullptr;
    double frequency=220,target_frequency=220,cached_cutoff=-1;
    std::array<double,7> phase{};
    std::array<float,4> filter{},side_filter{},analog_memory_gain{};
    float highpass_memory=0,pole=.1f,feedback=0,feedback_gain=1,cached_resonance=-1,resonance_gain=1;
    int stage=0,note=60,wavetable_level=0;
    unsigned tick=0;
    bool gate=false,sliding=false;
    float envelope=0,filter_env=0,velocity=0;
    float last_l=0,last_r=0,steal_l=0,steal_r=0;
    unsigned steal_remaining=0,steal_length=1;
    static float blep(double t,double dt){if(t<dt){t/=dt;return float(t+t-t*t-1);}if(t>1-dt){t=(t-1)/dt;return float(t*t+t+t+1);}return 0;}
    float saw(double p,double dt) const {return float(2*p-1)-blep(p,dt);}
    float pulse(double p,double dt,double width) const {double q=p+1-width;q-=std::floor(q);return (p<width?1.f:-1.f)+blep(p,dt)-blep(q,dt);}
    void advance(int oscillator,double increment){phase[oscillator]+=increment;if(phase[oscillator]>=1)phase[oscillator]-=1;}
    float sine(double p) const {return tables->lookup(0,0,p);}
    static float saturate(float v,float drive){return v/(1+std::abs(v)*drive);}
    float run_ladder(std::array<float,4>& st,float source,float drive,float slope_mix) {
        // Trapezoidal integrators; solve the linear four-stage feedback path
        // before the bounded input nonlinearity. A compact approximation, not
        // an iterative transistor/OTA circuit solver.
        const float memory=analog_memory_gain[0]*st[0]+analog_memory_gain[1]*st[1]+analog_memory_gain[2]*st[2]+analog_memory_gain[3]*st[3];
        float input=source*feedback_gain-memory;
        input=saturate(input,drive);
        float second=0; int stage_index=0;
        for(auto& state:st){const float delta=(input-state)*pole;input=state+delta;state=input+delta;if(std::abs(state)<1e-20f)state=0;if (++stage_index==2) second=input;}
        const float filtered=slope_mix>=1?input:second+(input-second)*slope_mix;
        return filtered*resonance_gain;
    }

    void note_on(int n,float v,bool accent,bool legato,const SynthVoiceControls& c) {
        note=n;velocity=v*(accent?1.25f:1.f);sliding=legato;gate=true;
        if(!legato){
            if(stage!=0){steal_l=last_l;steal_r=last_r;steal_length=steal_remaining=std::max(1u,unsigned(c.sr*.002));}
            stage=1;envelope=0;filter_env=c.smooth_extra[0]>.05f?0.f:(accent?1.15f:1.f);
            if(c.mode==3){
                constexpr std::array<double,7> init_phases{0.0,0.13,0.31,0.47,0.61,0.79,0.91};
                phase=init_phases;
            }
        }
        else if(stage==4)stage=3;
        target_frequency=std::min(c.sr*.2,440*std::exp2((note-69+(c.current[0]-.5f)*24)/12.0));
        if(!legato)frequency=target_frequency;
        tick=0;
    }
    void note_off(){gate=false;stage=4;}
    void render(float& left,float& right,const SynthVoiceControls& c,bool tune_changed) {
        const auto& current=c.current;const auto& x=c.smooth_extra;
        const auto sr=c.sr,lfo=c.lfo,base_cutoff=c.base_cutoff;const int mode=c.mode;
        const auto smoothing=c.smoothing,glide=c.glide,highpass_pole=c.highpass_pole;
        const auto attack_coeff=c.attack_coeff,decay_coeff=c.decay_coeff,release_coeff=c.release_coeff,env_coeff=c.env_coeff;
        tables=c.tables;
        const float resonance=std::min(1.f,current[2]*c.resonance_scale);
        if(tune_changed)target_frequency=std::min(sr*.2,440*std::exp2((note-69+(current[0]-.5f)*24)/12.0));
        if((tick++&7)==0){
            double cutoff=base_cutoff*std::exp2(filter_env*current[3]*5.2);
            cutoff=std::clamp(cutoff,25.0,sr*.40);
            if(std::abs(cutoff-cached_cutoff)>.01||std::abs(resonance-cached_resonance)>1e-5f){
              cached_cutoff=cutoff;cached_resonance=resonance;
              const double a=3.141592653589793*cutoff/sr,a2=a*a;
              const double t=a*(135135.0+a2*(-17325.0+a2*(378.0-a2)))/
                  (135135.0+a2*(-62370.0+a2*(3150.0-28.0*a2)));
              pole=float(t/(1.0+t));
              const auto response=c.resonance_table->at(cutoff,resonance);
              feedback=std::min(response.feedback,mode==1?3.8f:mode==2?3.9f:3.65f);
              // Compensate linear feedback loss after saturation, preserving drive.
              resonance_gain=(1+feedback)*response.relative_level;
              const float g2=pole*pole;feedback_gain=1.f/(1.f+feedback*g2*g2);
              const float memory_scale=(1.f-pole)*feedback*feedback_gain;
              analog_memory_gain={memory_scale*g2*pole,memory_scale*g2,memory_scale*pole,memory_scale};
            }
        }
        frequency+=float(sliding?glide:smoothing)*(target_frequency-frequency);
        if(stage==1){
            envelope+=(1.26f-envelope)*attack_coeff;
            if(filter_env<1.f)filter_env=std::min(1.f,filter_env+(1.26f-filter_env)*attack_coeff);
            if(envelope>=1.f){envelope=1.f;stage=2;}
        }
        else if(stage==2){envelope+=(x[2]-envelope)*decay_coeff;if(std::abs(envelope-x[2])<.001f)stage=3;}
        else if(stage==3)envelope+=(x[2]-envelope)*decay_coeff;
        else if(stage==4){envelope*=1-release_coeff;if(envelope<1e-6f){envelope=0;stage=0;}}
        if(stage!=1)filter_env*=env_coeff;
        const auto& character = c.character;
        const double dt = std::min(.2, frequency / sr * character.pitch_ratio), spread = x[4];
        auto saw_wave = [&](double p, double step) { return saw(character.phase(p), character.step(p, step)); };
        auto pulse_wave = [&](double p, double step, double width) {
            return pulse(character.phase(p), character.step(p, step), width);
        };
        float osc=0, stereo=0;
        // Seven-saw topology inspired by the JP-8000; these are our own
        // asymmetric spacings and cubic detune taper, not measured Roland data.
        const double offsets[7]={0,-.18,.19,-.58,.57,-1,1};
        if(mode==1){ // Three VCOs, oscillator mixer and saturating four-pole feedback filter.
            const double detune=spread*(.002+.014*spread);
            for(int i=0;i<3;++i){double step=dt*(i==2?.5*(1+detune*.25):1+(i==0?-1:1)*detune);advance(i,step);float v=saw_wave(phase[i],step)*(1-x[3])+pulse_wave(phase[i],step,.22)*x[3];osc+=v*(i==2?1.35f*x[5]:1.f);}
            osc/=2.f+.45f*x[5];
        } else if(mode==2){ // DCO saw/pulse, octave sub and a stereo modulated delay.
            advance(0,dt);advance(1,dt*.5);
            osc=(saw_wave(phase[0],dt)*.5f+pulse_wave(phase[0],dt,.1+.8*x[3])*.5f+pulse_wave(phase[1],dt*.5,.5)*spread*1.15f)/(1.f+spread*.45f);
            // Remove PWM DC before the resonant OTA-inspired filter.
            highpass_memory+=(osc-highpass_memory)*highpass_pole;osc-=highpass_memory;
        } else if(mode==3){
            const double detune=spread*(.0015+.026*spread*spread);
            for(int i=0;i<7;++i){phase[i]+=dt*(1+offsets[i]*detune);phase[i]-=std::floor(phase[i]);}
            const float center_gain=.25f+1.15f*x[3], side_gain=.72f-.34f*x[3];
            for(int i=0;i<7;++i){const double step=dt*(1+offsets[i]*detune);float v=saw_wave(phase[i],step);float gain=i==0?center_gain:side_gain;osc+=v*gain;stereo+=v*float(offsets[i])*x[5]*.26f;}
            osc/=3.5f;
        } else if(mode==4){ // Two-operator phase modulation; bounded index at high pitches.
            // Carson-style sideband budget accounts for modulator frequency.
            // PM has infinitely many sidebands; this is mitigation, not alias-free FM.
            // Eight reachable bins; floor(shape*7) never reaches 8:1 while a
            // smoothed float approaches (but does not equal) its upper endpoint.
            const double ratio=1+std::min(7,int(x[3]*8+1e-4f));
            advance(0,dt);phase[1]+=dt*ratio;phase[1]-=std::floor(phase[1]);
            double index=std::min(9.0*spread*(.25+.75*filter_env),std::max(0.0,(.45/dt-1)/ratio-1));
            const double harm=x[5]*(.28*sine(phase[1]*2)+.22*sine(phase[0]*2));
            osc=sine(character.phase(phase[0])+sine(character.phase(phase[1])+harm)*index/6.28318530718+harm*.6);
        } else if(mode==5){
            advance(0,dt);advance(1,dt*.5);
            // Track the previous bank rather than searching from zero. Check
            // every sample: wide upward glides can outrun a 32-sample cache.
            const double table_dt = dt * (1 + std::abs(character.skew));
            while(wavetable_level>0&&(1<<wavetable_level)*table_dt>=.4)--wavetable_level;
            while(wavetable_level<8&&(1<<(wavetable_level+1))*table_dt<.4)++wavetable_level;
            const int level=wavetable_level;
            const float mod=(sine(lfo)*.42f+(filter_env-.35f)*.28f)*x[5];
            float position=std::clamp(x[3]+mod,0.f,1.f)*3;int a=std::min(2,int(position));float f=position-a;
            // Fade the upper harmonic bank out BEFORE its Nyquist boundary.
            // At each bank change both sides meet at the same lower table.
            // Crossfade over the last 1/8 of the safe band. Away from a band
            // boundary, only the two morph endpoints need table reads.
            const float blend=level?float(std::clamp((.4-(1<<level)*table_dt)/.05,0.0,1.0)):1;
            const double table_position=character.phase(phase[0])*SynthTables::size;const int index=int(table_position);const float fraction=float(table_position-index);
            auto sample=[&](int w,int band){const auto& t=tables->waves[w][band];return t[index]+fraction*(t[index+1]-t[index]);};
            auto wave=[&](int w){const float high=sample(w,level);return level&&blend<1?sample(w,level-1)*(1-blend)+high*blend:high;};
            osc=wave(a)*(1-f)+wave(a+1)*f;
            osc=(osc+spread*1.15f*sine(phase[1]))/(1.f+spread*.55f);
        }
        const float drive=mode==1?.45f:mode==2?.18f:.28f;
        const float voice_level=current[5]*(.9f+current[5]);
        const float order=character.filter_after_vca;
        const float amp=envelope*velocity*voice_level;
        if(order>0){
            const float before=1+(amp-1)*order;
            osc*=before;stereo*=before;
        }
        const float input=run_ladder(filter,osc*(mode==1?1.25f:1.f),drive,c.filter_slope_mix);
        if(mode==3)stereo=run_ladder(side_filter,stereo,drive,c.filter_slope_mix);
        const auto amplify = [&](float sample) {
            return order>0 ? sample*(amp+(1-amp)*order) : sample*envelope*velocity*voice_level;
        };
        left=right=amplify(input);
        if(mode==3){const float side=amplify(stereo);left+=side;right-=side;}
        // A bounded 2ms sample ramp conceals steals without a sixth/tail voice.
        if(steal_remaining){const float mix=float(steal_remaining)/steal_length;left=left*(1-mix)+steal_l*mix;right=right*(1-mix)+steal_r*mix;--steal_remaining;}
        last_l=left;last_r=right;
    }
};
}
