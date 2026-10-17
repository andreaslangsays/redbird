#pragma once
#include "SynthVoicePool.h"
namespace redbird {
// Track facade: one control clock, five note states and one summed Juno chorus.
class ModernSynth {
    static constexpr std::array<float,6> nominal_output_gain{1.f,2.3f,2.65f,1.65f,1.10f,1.70f};
    SynthVoiceControls controls;
    std::array<float,4096> chorus{};
    float chorus_lp_l=0,chorus_lp_r=0,chorus_pole=0;
    int write=0;unsigned tick=0;
    uint64_t legacy_token=0;
    std::array<float,6> common{.5f,.5f,.5f,.5f,.5f,.5f};
    std::array<float,6> extra{.01f,.2f,.75f,.5f,.35f,.3f};
    std::array<float,5> coefficient_controls{-1,-1,-1,-1,-1};
    float read_delay(double delay) const {
        double pos=write-delay;if(pos<0)pos+=chorus.size();int i=int(pos);float f=float(pos-i);
        return chorus[i]+f*(chorus[(i+1)&(chorus.size()-1)]-chorus[i]);
    }

public:
    SynthVoicePool pool;
    int mode=0,waveform=0;
    void init(double rate){controls.sr=rate;controls.tables=&synth_tables();controls.smoothing=float(1-std::exp(-1/(rate*.005)));controls.glide=float(1-std::exp(-1/(rate*.06)));chorus_pole=float(1-std::exp(-6.28318530718*4500/rate));controls.highpass_pole=float(1-std::exp(-6.28318530718*8/rate));reset();}
    void reset(){pool.reset();legacy_token=0;chorus.fill(0);chorus_lp_l=chorus_lp_r=0;write=0;tick=0;controls.lfo=0;controls.current=common;controls.smooth_extra=extra;coefficient_controls.fill(-1);}
    void set_extra(int i,float v){if(i>=0&&i<6)extra[i]=v;}
    float get_extra(int i)const{return i>=0&&i<6?extra[i]:0;}
    void set_common(int i,float v){if(i>=0&&i<6)common[i]=v;}
    uint64_t note_on_token(int n,float v,bool accent,uint64_t legato){return pool.note_on(n,v,accent,legato,controls);}
    void note_off_token(uint64_t token){int i=pool.find(token);if(i>=0)pool.voices[i].note_off();}
    uint64_t legacy_synth_token()const{return pool.find(legacy_token)>=0?legacy_token:0;}
    void note_on(int n,float v,bool accent,bool slide){
        int i=pool.find(legacy_token);
        if(i>=0)pool.voices[i].note_on(n,v,accent,slide&&pool.voices[i].gate,controls);
        else legacy_token=pool.note_on(n,v,accent,0,controls);
        tick=0;
    }
    void note_off(int n){int i=pool.find(legacy_token);if(i>=0&&(n==pool.voices[i].note||n==0||n==255))pool.voices[i].note_off();}
    void render(float& left,float& right){
        auto& current=controls.current;auto& x=controls.smooth_extra;
        const double sr=controls.sr;const float smoothing=controls.smoothing;
        for(int i=0;i<6;++i){current[i]+=(common[i]-current[i])*smoothing;x[i]+=(extra[i]-x[i])*smoothing;}
        auto& attack_coeff=controls.attack_coeff;auto& decay_coeff=controls.decay_coeff;auto& release_coeff=controls.release_coeff;auto& env_coeff=controls.env_coeff;auto& base_cutoff=controls.base_cutoff;
        bool tune_changed=false;
        if((tick++&31)==0){
            if(std::abs(coefficient_controls[0]-current[0])>1e-5f){coefficient_controls[0]=current[0];tune_changed=true;}
            if(std::abs(coefficient_controls[1]-x[0])>1e-5f){coefficient_controls[1]=x[0];attack_coeff=float(1-std::exp(-1/(sr*(.001+3*x[0]*x[0]))));}
            if(std::abs(coefficient_controls[2]-current[4])>1e-5f){coefficient_controls[2]=current[4];decay_coeff=float(1-std::exp(-1/(sr*(.02+2*current[4]*current[4]))));env_coeff=float(std::exp(-1/(sr*(.03+2*current[4]*current[4]))));}
            if(std::abs(coefficient_controls[3]-x[1])>1e-5f){coefficient_controls[3]=x[1];release_coeff=float(1-std::exp(-1/(sr*(.005+4*x[1]*x[1]))));}
            if(std::abs(coefficient_controls[4]-current[1])>1e-5f){coefficient_controls[4]=current[1];base_cutoff=30*std::exp2(current[1]*9);}

        }
        controls.mode=mode;left=right=0;
        for(auto& voice:pool.voices)if(voice.stage!=0){float l,r;voice.render(l,r,controls,tune_changed);left+=l;right+=r;}
        auto& lfo=controls.lfo;
        if(mode==2||mode==5){lfo+=(.15+x[5]*1.4)/sr;if(lfo>=1)lfo-=1;}
        if(mode==2){const float out=left;chorus[write]=out;double base=sr*.009,depth=sr*.003;
            const double modulation=1-4*std::abs(lfo-.5);
            chorus_lp_l+=(read_delay(base+depth*modulation)-chorus_lp_l)*chorus_pole;
            chorus_lp_r+=(read_delay(base-depth*modulation)-chorus_lp_r)*chorus_pole;
            left=out*(1-x[5]*.4f)+chorus_lp_l*x[5]*.4f;
            right=out*(1-x[5]*.4f)+chorus_lp_r*x[5]*.4f;write=(write+1)&(chorus.size()-1);
        }
        const float gain=nominal_output_gain[std::clamp(mode,0,5)];left*=gain;right*=gain;
    }
};
}
