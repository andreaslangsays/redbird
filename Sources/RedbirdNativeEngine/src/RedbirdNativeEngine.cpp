#include "OpenRB303Voice.h"
#include "OpenRBDrumMachine.h"
#include "LinnDrumMachine.h"
#include "ModernSynth.h"
#include "PeakProtection.h"
#include "CustomPCF.h"
#include "SynthScopeCapture.h"
#include "RedbirdNativeEngine.h"
#include "OriginalPCFData.h"
#include "OriginalControlData.h"
#include "OriginalMixerControl.h"
#include "NativePCF.h"

#include <cmath>
#include <cstring>
#include <algorithm>
#include <array>
#include <vector>

namespace redbird {

static constexpr int kBlockSize = 64;
static constexpr int kNumUnits = 4;        // 0: Bass1, 1: Bass2, 2: TR808, 3: TR909

// Modern rational tanh approximation for output saturation.
inline float fast_tanh(float x) {
    if (std::isnan(x) || std::isinf(x)) return 0.0f;
    float xc = std::max(-3.0f, std::min(3.0f, x));
    float x2 = xc * xc;
    return xc * (27.0f + x2) / (27.0f + 9.0f * x2);
}

// Public normalized controls map to the original 7-bit control domain.
inline int control_code(float value) {
    return std::isfinite(value) ? static_cast<int>(std::round(std::clamp(value,0.0f,1.0f)*127)) : 0;
}
inline int bass_transpose(float value) { return original_controls::tb303Transpose[control_code(value) >> 2]; }
// Drum instrument Level uses squared 7-bit controls (original 808/909 voices).
inline float level_gain(float value) {
    const float x=static_cast<float>(control_code(value))/127.0f;
    return x*x;
}
// Mixer faders and sends use a different, logarithmic controller law.
inline float mixer_gain(float value) { return original_controls::mixer_level[control_code(value)]; }

// ============================================================================
// 1. Original table data (Redbird 0x10011210), modern warm distortion path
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

    // Modern warm mapping over the retained original table data.
    inline float wet(float input, float amt, float shp) const {
        const float drive=1.0f+amt*amt*3.5f+amt;
        const float driven=fast_tanh(std::clamp(input,-4.0f,4.0f)*drive*.75f);
        const float x=driven*127.0f+128.0f;
        const int idx=std::min(254,static_cast<int>(x));
        const float frac=x-static_cast<float>(idx);
        const int row=static_cast<int>(shp*20.0f);
        const float a=table[row*256+idx], b=table[row*256+idx+1];
        const float tableOut=(a+(b-a)*frac)/256.0f;
        const float blended=driven*(1.0f-.55f*shp)+tableOut*(.55f*shp);
        return blended*(.85f/std::sqrt(1.0f+amt*2.2f));
    }
    inline float process(float input, float amount, float shape) const {
        if(!std::isfinite(input)||!std::isfinite(amount)||!std::isfinite(shape))return 0;
        const float amt=std::clamp(amount,0.0f,1.0f), shp=std::clamp(shape,0.0f,1.0f);
        if(amt==0)return input;
        return input*(1-amt)+wet(input,amt,shp)*amt;
    }
};

// Per-unit stereo history; the shared table has no mutable signal state.
class WarmDistortion {
    float left_=0, right_=0, coefficient_=1, lastShape_=-1;
    double sampleRate_=44100;
public:
    void prepare(double rate) { sampleRate_=rate; lastShape_=-1; reset(); }
    void reset() { left_=right_=0; }
    inline void process(float& left, float& right, bool enabled, float amount,
                        float shape, const DistortionTable& table) {
        if(!std::isfinite(left)||!std::isfinite(right)||!std::isfinite(amount)||!std::isfinite(shape)) {
            left=right=0;reset();return;
        }
        const float amt=std::clamp(amount,0.0f,1.0f), shp=std::clamp(shape,0.0f,1.0f);
        if(!enabled||amt==0) { reset();return; }
        if(shp!=lastShape_) {
            // Physical cutoff, independent of the host's sample rate.
            coefficient_=float(1-std::exp(-2*3.141592653589793*(8000-3500*shp)/sampleRate_));
            lastShape_=shp;
        }
        if (left == right && left_ == right_) {
            const float w = table.wet(left, amt, shp);
            left_ += coefficient_ * (w - left_);
            right_ = left_;
            left = right = left * (1 - amt) + left_ * amt;
            return;
        }
        left_+=coefficient_*(table.wet(left,amt,shp)-left_);
        right_+=coefficient_*(table.wet(right,amt,shp)-right_);
        // Only the wet branch is filtered: no tonal jump as Amount approaches 0.
        left=left*(1-amt)+left_*amt;
        right=right*(1-amt)+right_*amt;
    }
};

// ============================================================================
// 2. Original encoded PCF data; envelope interpretation remains modern/provisional.
// ============================================================================
struct PCFTableData {
    static inline uint8_t get_cell(int pattern, int step) {
        if (pattern < 0 || pattern >= 55 || step < 0 || step >= 32) return 0;
        return original_pcf::cells[pattern * 32 + step];
    }
};

// ============================================================================
// 5. TR-808 & TR-909 Drum Engine (Sample Playback & Choke)
// ============================================================================


// ============================================================================
// 7. Stereo Compressor (CCompInsert)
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
            // Logarithmic dB threshold (-6 dB .. -36 dB) so individual channels
            // scaled by the 0.35 mixer bus headroom compress audibly across the knob.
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
// 8. Stereo Tempo Delay (CDelayEffect)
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
        // Invalidate history in constant time. Storage is overwritten before it is read.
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

// ============================================================================
// Top-Level Native Engine Structure & C Interface
// ============================================================================
struct RedbirdNativeEngine {
    double sample_rate = 44100.0;
    float trim_smoothing = 0.004525f;
    int max_frames = 512;
    uint64_t sample_clock = 0;

    // Sub-units
    redbird::OpenRB303Voice bass[2];
    redbird::ModernSynth synth[2];
    float synth_last_l[2]{}, synth_last_r[2]{}, synth_transition[2]{};
    float synth_fade_from_l[2]{}, synth_fade_from_r[2]{};
    float synth_transition_coefficient=.99f;
    redbird::OpenRBDrumMachine drums[2]; // drums[0]: TR-808, drums[1]: TR-909

    // Effects
    redbird::DistortionTable distortion;
    redbird::PatternFilter pcf_l, pcf_r;
    redbird::StereoCompressor compressor;
    redbird::TempoDelay delay;

    // Unit mixer settings
    struct UnitState {
        float trim_db = 0.0f, trim_gain = 1.0f, trim_target = 1.0f;
        float volume = 0.8f;
        float volume_gain = redbird::mixer_gain(0.8f);
        float pan = 0.5f;
        bool mix_on = true;
        bool dist_on = false;
        bool pcf_on = false;
        bool comp_on = false;
        float delay_send = 0.0f;
        float delay_send_gain = 0.0f;
    } units[4];

    // Master FX settings
    float master_volume = 0.8f;
    float master_gain = 2*redbird::mixer_gain(0.8f);
    bool master_comp_on = false;

    // PCF settings
    bool pcf_enabled = false;
    int pcf_pattern = 0;
    bool pcf_is_bp = false;
    float pcf_freq = 0.5f;
    float pcf_q = 0.5f;
    float pcf_amt = 0.5f;
    float pcf_dec = 0.5f;
    redbird::NativePCFEnvelope pcf_envelope;

    // Distortion settings
    bool dist_enabled = false;
    float dist_amount = 0.5f;
    float dist_shape = 0.5f;

    // Delay settings
    bool delay_enabled = false;
    int delay_steps = 3;
    bool delay_is_triplet = false;
    float delay_feedback = 0.4f;
    float delay_pan = 0.5f;

    // Compressor settings
    bool comp_enabled = false;
    float comp_ratio = 0.5f;
    float comp_thres = 0.5f;

    // Transport
    double bpm = 140.0;
    float shuffle = 0.0f;

    // Telemetry peaks
    float peak_left = 0.0f;
    float peak_right = 0.0f;

    // Linked stereo sample-peak guard: modern safety policy, not original Redbird DSP.
    float output_gain = 1.0f;
    float output_release = 0.0f;

    // Keep the existing DSP fields at their original offsets.
    redbird::SynthScopeCapture scope[2];
    redbird::WarmDistortion dist_filter[4];
    redbird::PeakProtection peak_protection;
    redbird::CustomPCF custom_pcf;
    redbird::PCFCoefficients pcf_coefficients;
    float filter_slope_target[6]{1,1,1,1,1,1}, filter_slope_mix[6]{1,1,1,1,1,1};
    float resonance_scale_target[6]{1,1,1,1,1,1}, resonance_scale[6]{1,1,1,1,1,1};
    redbird::SynthCharacter synth_character[6];
    redbird::SynthDrift synth_drift[2];
    bool settle_route_on_next_sample = false;
    float engine_trim_db[6]{};
    float engine_trim_gain[6]{1.0f, 1.0f, 1.0f, 1.0f, 1.0f, 1.0f};
    float engine_trim_target[6]{1.0f, 1.0f, 1.0f, 1.0f, 1.0f, 1.0f};

    // Appended, fixed-size channel topology. The old processors above retain
    // their state and arithmetic for legacy documents and transition renders.
    bool mixer_enabled = false;
    float mixer_topology = 0, mixer_topology_step = 1;
    struct ChannelEffects {
        float target[3]{1,1,1}, wet[3]{};
        redbird::WarmDistortion distortion;
        redbird::PatternFilter left, right;
        redbird::StereoCompressor compressor;
        void reset() { distortion.reset();left.reset();right.reset();compressor.reset(); }
    } channel_fx[4];
    redbird::StereoCompressor channel_master_compressor;
    float channel_master_wet = 0;
    redbird::TempoDelay channel_delay;

    // LinnDrum / LM-1 / Linn 9000 extended Drum 2 engine (appended).
    redbird::LinnDrumMachine linn_drums;
    float drum2_last_l = 0, drum2_last_r = 0, drum2_transition = 0;
    float drum2_fade_from_l = 0, drum2_fade_from_r = 0;
};

extern "C" {

RedbirdNativeEngine* redbird_engine_create(double sample_rate, int max_frames) {
    if (!std::isfinite(sample_rate) || sample_rate < 22050.0 || sample_rate > 192000.0 || max_frames <= 0) {
        return nullptr;
    }
    auto* engine = new RedbirdNativeEngine();
    engine->sample_rate = sample_rate;
    engine->trim_smoothing = static_cast<float>(1.0 - std::exp(-1.0 / (sample_rate * 0.005)));
    engine->output_release = static_cast<float>(std::exp(-1.0 / (sample_rate * 0.05)));
    engine->max_frames = max_frames;
    for(auto& filter:engine->dist_filter)filter.prepare(sample_rate);

    engine->bass[0].init(sample_rate);
    engine->bass[1].init(sample_rate);
    for (int unit = 0; unit < 2; ++unit) {
        auto& drift = engine->synth_drift[unit];
        drift.seed = 0x9E3779B9u + uint32_t(unit) * 0x85EBCA6Bu;
        drift.interval = std::max(1u, uint32_t(sample_rate * .075));
        drift.smoothing = float(1 - std::exp(-1 / (sample_rate * .025)));
    }
    for(int u=0;u<2;++u){engine->synth[u].init(sample_rate);engine->synth[u].pool.next_token=uint64_t(u+1);engine->synth[u].pool.token_stride=2;}
    for(auto& scope:engine->scope)scope.prepare(sample_rate);
    engine->synth_transition_coefficient=float(std::exp(-1/(sample_rate*.003)));

    engine->drums[0].prepare(2, sample_rate);
    engine->drums[1].prepare(3, sample_rate);
    engine->linn_drums.prepare(sample_rate);

    engine->peak_protection.prepare(sample_rate);
    engine->compressor.init(sample_rate);
    engine->delay.init(sample_rate);
    engine->pcf_coefficients.prepare(sample_rate);
    engine->pcf_envelope.prepare(sample_rate);
    engine->pcf_l.prepare(sample_rate,engine->pcf_coefficients);
    engine->pcf_r.prepare(sample_rate,engine->pcf_coefficients);

    engine->mixer_topology_step = float(1 / (sample_rate * .005));
    for(auto& fx:engine->channel_fx) {
        fx.distortion.prepare(sample_rate);
        fx.left.prepare(sample_rate,engine->pcf_coefficients);
        fx.right.prepare(sample_rate,engine->pcf_coefficients);
        fx.compressor.init(sample_rate);
    }
    engine->channel_master_compressor.init(sample_rate);
    engine->channel_delay.init(sample_rate);
    return engine;
}

void redbird_engine_set_pcf_steps(RedbirdNativeEngine* engine,const float* steps,int length){if(engine)engine->custom_pcf.set_steps(steps,length);}
double redbird_engine_pcf_phase(const RedbirdNativeEngine* engine){return engine?engine->custom_pcf.phase:0;}

RedbirdPCFEnvelopeShape redbird_pcf_envelope_shape(uint8_t encoded,float frequency,float amount,float decay) {
    if(!std::isfinite(frequency))frequency=0;
    if(!std::isfinite(amount))amount=0;
    if(!std::isfinite(decay))decay=0;
    return {redbird::NativePCFEnvelope::base_opening(frequency),
        redbird::NativePCFEnvelope::trigger_amount(encoded,frequency,amount),
        (encoded&1)?redbird::NativePCFEnvelope::attack_seconds():0,
        redbird::NativePCFEnvelope::decay_seconds(decay)};
}

int redbird_engine_latency_frames(const RedbirdNativeEngine* engine) { return engine ? engine->peak_protection.latency_frames() : 0; }

void redbird_engine_destroy(RedbirdNativeEngine* engine) {
    delete engine;
}

void redbird_engine_reset(RedbirdNativeEngine* engine) {
    if (!engine) return;
    engine->bass[0].reset();
    engine->bass[1].reset();
    for(auto& synth:engine->synth)synth.reset();
    for(auto& scope:engine->scope)scope.reset();
    for(auto& filter:engine->dist_filter)filter.reset();
    for(int i=0;i<2;++i){engine->synth_transition[i]=0;engine->synth_last_l[i]=engine->synth_last_r[i]=0;engine->synth_fade_from_l[i]=engine->synth_fade_from_r[i]=0;}
    engine->drums[0].reset();
    engine->drums[1].reset();
    engine->linn_drums.reset();
    engine->drum2_transition = 0;
    engine->drum2_last_l = engine->drum2_last_r = 0;
    engine->drum2_fade_from_l = engine->drum2_fade_from_r = 0;
    engine->pcf_l.reset();
    engine->pcf_r.reset();
    engine->compressor.reset();
    engine->delay.reset();
    engine->custom_pcf.reset_clock();
    engine->pcf_envelope.reset();
    engine->peak_left = 0.0f;
    engine->peak_right = 0.0f;
    engine->output_gain = 1.0f;
    engine->peak_protection.reset();
    engine->sample_clock = 0;
    engine->mixer_topology = engine->mixer_enabled ? 1.f : 0.f;
    for(auto& fx:engine->channel_fx) { fx.reset();for(float& wet:fx.wet)wet=0; }
    engine->channel_master_compressor.reset();
    engine->channel_master_wet = 0;
    engine->channel_delay.reset();
}

void redbird_engine_settle_offline_controls(RedbirdNativeEngine* engine) {
    if (!engine) return;
    for (int mode = 0; mode < 6; ++mode) {
        engine->filter_slope_mix[mode] = engine->filter_slope_target[mode];
        engine->resonance_scale[mode] = engine->resonance_scale_target[mode];
        engine->engine_trim_gain[mode] = engine->engine_trim_target[mode];
    }
    for (auto& unit : engine->units) unit.trim_gain = unit.trim_target;
    engine->linn_drums.settle();
    engine->settle_route_on_next_sample = true;
}

void redbird_engine_set_parameter(RedbirdNativeEngine* engine, uint32_t param_id, float value) {
    if (!engine || !std::isfinite(value)) return;

    if (param_id == 0x7500) {
        const int mode = std::clamp(static_cast<int>(std::lround(value)), 0, 3);
        if (mode != engine->linn_drums.engine_mode) {
            engine->drum2_fade_from_l = engine->drum2_last_l;
            engine->drum2_fade_from_r = engine->drum2_last_r;
            engine->drum2_transition = 1.0f;
            engine->drums[1].reset();
            engine->linn_drums.reset();
            engine->linn_drums.engine_mode = mode;
        }
        return;
    }
    if (param_id >= 0x7510 && param_id <= 0x7519) {
        engine->linn_drums.param_pan[param_id - 0x7510] = std::clamp(value, 0.0f, 1.0f);
        return;
    }
    if (param_id >= 0x7520 && param_id <= 0x7522) {
        engine->linn_drums.param_extra_tune[param_id - 0x7520] = std::clamp(value, 0.0f, 1.0f);
        return;
    }
    if (param_id >= 0x7530 && param_id <= 0x7539) {
        const int maxChip = static_cast<int>(kd::chipLibrary().size());
        engine->linn_drums.param_chip[param_id - 0x7530] = std::clamp(static_cast<int>(std::lround(value)), 0, maxChip);
        return;
    }

    if (param_id == 0x7400) {
        const bool enabled=value>.5f;
        if(enabled && !engine->mixer_enabled && engine->mixer_topology==0) {
            for(auto& fx:engine->channel_fx)fx.reset();
            engine->channel_master_compressor.reset();engine->channel_delay.reset();
        }
        engine->mixer_enabled=enabled;return;
    }
    if(param_id>=0x7410 && param_id<=0x7442) {
        const uint32_t offset=param_id-0x7410,unit=offset/16,effect=offset%16;
        if(unit<4 && effect<3) {
            engine->channel_fx[unit].target[effect]=std::clamp(value,0.f,1.f);
            if(!engine->mixer_enabled)redbird_engine_set_parameter(engine,0x7400,1);
        }
        return;
    }
    if (param_id >= 0x7300 && param_id <= 0x7307) {
        auto& p=engine->custom_pcf; float v=std::clamp(value,0.f,1.f);
        switch(param_id-0x7300) {
        case 0:p.enabled=v>=.5f;break; case 1:p.frequency=v;break; case 2:p.resonance=v;break;
        case 3:p.amount=v;break; case 4:p.smoothing=v;break; case 5:p.maximum_opening=v;break;
        case 6:p.maximum_resonance=v;break; case 7:p.bandpass=v>=.5f;break;
        } return;
    }
    if (param_id >= 0x7030 && param_id <= 0x7035) {
        engine->filter_slope_target[param_id - 0x7030] = value < 18 ? 0 : 1; return;
    }
    if (param_id >= 0x7040 && param_id <= 0x7045) {
        engine->resonance_scale_target[param_id - 0x7040] = std::clamp(value, 0.f, 1.5f); return;
    }
    if (param_id >= 0x7050 && param_id <= 0x7055) {
        engine->synth_character[param_id - 0x7050].shape = std::clamp(value, -1.f, 1.f); return;
    }
    if (param_id >= 0x7060 && param_id <= 0x7065) {
        engine->synth_character[param_id - 0x7060].drift = std::clamp(value, 0.f, 1.f); return;
    }
    if (param_id >= 0x7070 && param_id <= 0x7075) {
        engine->synth_character[param_id - 0x7070].filter_after_vca = value >= .5f ? 1.f : 0.f; return;
    }
    if (param_id == 0x7082 || param_id == 0x7085) {
        engine->synth_character[param_id - 0x7080].lfo_rate = std::clamp(value, .25f, 4.f); return;
    }
    if (param_id == 0x7020) { engine->peak_protection.set_strength(std::clamp(value, 0.f, 1.f)); return; }
    if((param_id>=0x7100&&param_id<=0x7106)||(param_id>=0x7200&&param_id<=0x7206)){
        int unit=param_id>=0x7200?1:0, index=param_id-(unit?0x7200:0x7100);
        auto& synth=engine->synth[unit];
        auto& bass=engine->bass[unit];
        if(index==0){
            int mode=std::clamp(int(std::round(value)),0,5);
            if(mode!=synth.mode){
                synth.set_common(0, bass.param_tune);
                synth.set_common(1, bass.param_cutoff);
                synth.set_common(2, bass.param_resonance);
                synth.set_common(3, bass.param_env_mod);
                synth.set_common(4, bass.param_decay);
                synth.set_common(5, bass.param_accent);
                synth.waveform = bass.param_waveform;
                engine->scope[unit].reset();
                synth.reset();
                synth.mode=mode;
                engine->synth_fade_from_l[unit]=engine->synth_last_l[unit];
                engine->synth_fade_from_r[unit]=engine->synth_last_r[unit];
                engine->synth_transition[unit]=1;
                if(bass.gated)synth.note_on(bass.current_note,bass.velocity,false,false);
            }
        }
        else synth.set_extra(index-1,std::clamp(value,0.f,1.f));return;
    }
    if (param_id >= 0x7000 && param_id <= 0x7003) {
        auto& unit = engine->units[param_id - 0x7000];
        unit.trim_db = std::max(-12.0f, std::min(12.0f, value));
        unit.trim_target = std::pow(10.0f, unit.trim_db / 20.0f);
        return;
    }
    if (param_id >= 0x7010 && param_id <= 0x7015) {
        int idx = static_cast<int>(param_id - 0x7010);
        engine->engine_trim_db[idx] = std::max(-12.0f, std::min(12.0f, value));
        engine->engine_trim_target[idx] = std::pow(10.0f, engine->engine_trim_db[idx] / 20.0f);
        return;
    }

    // Helper lambda for boolean switches
    auto bval = [value]() { return value > 0.5f; };
    auto cl01 = [value]() { return std::max(0.0f, std::min(1.0f, value)); };

    switch (param_id) {
        // --- Synth 1 (0x1000) ---
        case 0x1000: engine->bass[0].param_tune = cl01(); engine->synth[0].set_common(0, cl01()); break;
        case 0x1001: engine->bass[0].param_cutoff = cl01(); engine->synth[0].set_common(1, cl01()); break;
        case 0x1002: engine->bass[0].param_resonance = cl01(); engine->synth[0].set_common(2, cl01()); break;
        case 0x1003: engine->bass[0].param_env_mod = cl01(); engine->synth[0].set_common(3, cl01()); break;
        case 0x1004: engine->bass[0].param_decay = cl01(); engine->synth[0].set_common(4, cl01()); break;
        case 0x1005: engine->bass[0].param_accent = cl01(); engine->synth[0].set_common(5, cl01()); break;
        case 0x1006: engine->bass[0].param_waveform = (value > 0.5f) ? 1 : 0; engine->synth[0].waveform = engine->bass[0].param_waveform; break;
        case 0x1007: engine->units[0].volume = cl01(); engine->units[0].volume_gain = redbird::mixer_gain(engine->units[0].volume); break;
        case 0x1008: engine->units[0].pan = cl01(); break;
        case 0x1009: engine->units[0].delay_send = cl01(); engine->units[0].delay_send_gain = redbird::mixer_gain(engine->units[0].delay_send); break;
        case 0x100a: engine->units[0].mix_on = bval(); break;
        case 0x100b: if(engine->units[0].dist_on!=bval())engine->dist_filter[0].reset(); engine->units[0].dist_on = bval(); break;
        case 0x100c: engine->units[0].pcf_on = bval(); break;
        case 0x100d: engine->units[0].comp_on = bval(); break;

        // --- Synth 2 (0x2000) ---
        case 0x2000: engine->bass[1].param_tune = cl01(); engine->synth[1].set_common(0, cl01()); break;
        case 0x2001: engine->bass[1].param_cutoff = cl01(); engine->synth[1].set_common(1, cl01()); break;
        case 0x2002: engine->bass[1].param_resonance = cl01(); engine->synth[1].set_common(2, cl01()); break;
        case 0x2003: engine->bass[1].param_env_mod = cl01(); engine->synth[1].set_common(3, cl01()); break;
        case 0x2004: engine->bass[1].param_decay = cl01(); engine->synth[1].set_common(4, cl01()); break;
        case 0x2005: engine->bass[1].param_accent = cl01(); engine->synth[1].set_common(5, cl01()); break;
        case 0x2006: engine->bass[1].param_waveform = (value > 0.5f) ? 1 : 0; engine->synth[1].waveform = engine->bass[1].param_waveform; break;
        case 0x2007: engine->units[1].volume = cl01(); engine->units[1].volume_gain = redbird::mixer_gain(engine->units[1].volume); break;
        case 0x2008: engine->units[1].pan = cl01(); break;
        case 0x2009: engine->units[1].delay_send = cl01(); engine->units[1].delay_send_gain = redbird::mixer_gain(engine->units[1].delay_send); break;
        case 0x200a: engine->units[1].mix_on = bval(); break;
        case 0x200b: if(engine->units[1].dist_on!=bval())engine->dist_filter[1].reset(); engine->units[1].dist_on = bval(); break;
        case 0x200c: engine->units[1].pcf_on = bval(); break;
        case 0x200d: engine->units[1].comp_on = bval(); break;

        // --- TR-808 (0x3000) ---
        case 0x3000: engine->drums[0].param_variant[3] = bval(); break; // lt conga
        case 0x3001: engine->drums[0].param_variant[4] = bval(); break; // mt conga
        case 0x3002: engine->drums[0].param_variant[5] = bval(); break; // ht conga
        case 0x3003: engine->drums[0].param_variant[6] = bval(); break; // claves
        case 0x3004: engine->drums[0].param_variant[7] = bval(); break; // maracas
        case 0x3005: engine->drums[0].param_accent = cl01(); break;
        case 0x3006: engine->drums[0].param_tone[1] = cl01(); break; // bd tone
        case 0x3007: engine->drums[0].param_decay[1] = cl01(); break; // bd decay
        case 0x3008: engine->drums[0].param_level[1] = cl01(); break; // bd level
        case 0x3009: engine->drums[0].param_tune[2] = cl01(); break; // sd tune
        case 0x300a: engine->drums[0].param_snappy = cl01(); break; // sd snappy
        case 0x300b: engine->drums[0].param_level[2] = cl01(); break; // sd level
        case 0x300c: engine->drums[0].param_tune[3] = cl01(); break; // lt tune
        case 0x300d: engine->drums[0].param_level[3] = cl01(); break; // lt level
        case 0x300e: engine->drums[0].param_tune[4] = cl01(); break; // mt tune
        case 0x300f: engine->drums[0].param_level[4] = cl01(); break; // mt level
        case 0x3010: engine->drums[0].param_tune[5] = cl01(); break; // ht tune
        case 0x3011: engine->drums[0].param_level[5] = cl01(); break; // ht level
        case 0x3012: engine->drums[0].param_level[6] = cl01(); break; // rs level
        case 0x3013: engine->drums[0].param_level[7] = cl01(); break; // cp level
        case 0x3014: engine->drums[0].param_level[8] = cl01(); break; // cb level
        case 0x3015: engine->drums[0].param_tone[9] = cl01(); break; // cy tone
        case 0x3016: engine->drums[0].param_decay[9] = cl01(); break; // cy decay
        case 0x3017: engine->drums[0].param_level[9] = cl01(); break; // cy level
        case 0x3018: engine->drums[0].param_decay[10] = cl01(); break; // oh decay
        case 0x3019: engine->drums[0].param_level[10] = cl01(); break; // oh level
        case 0x301a: engine->drums[0].param_level[11] = cl01(); break; // ch level
        case 0x301b: engine->units[2].volume = cl01(); engine->units[2].volume_gain = redbird::mixer_gain(engine->units[2].volume); break;
        case 0x301c: engine->units[2].pan = cl01(); break;
        case 0x301d: engine->units[2].delay_send = cl01(); engine->units[2].delay_send_gain = redbird::mixer_gain(engine->units[2].delay_send); break;
        case 0x301e: engine->units[2].mix_on = bval(); break;
        case 0x301f: if(engine->units[2].dist_on!=bval())engine->dist_filter[2].reset(); engine->units[2].dist_on = bval(); break;
        case 0x3020: engine->units[2].pcf_on = bval(); break;
        case 0x3021: engine->units[2].comp_on = bval(); break;

        // --- TR-909 (0x4000) ---
        case 0x4000: engine->drums[1].param_accent = cl01(); engine->linn_drums.param_accent = cl01(); break;
        case 0x4001: engine->drums[1].param_flam_time = cl01(); break;
        case 0x4002: engine->drums[1].param_tune[1] = cl01(); engine->linn_drums.param_tune[1] = cl01(); break; // bd tune
        case 0x4003: engine->drums[1].param_tone[1] = cl01(); engine->linn_drums.param_tone[1] = cl01(); break; // bd attack
        case 0x4004: engine->drums[1].param_decay[1] = cl01(); engine->linn_drums.param_decay[1] = cl01(); break; // bd decay
        case 0x4005: engine->drums[1].param_level[1] = cl01(); engine->linn_drums.param_level[1] = cl01(); break; // bd level
        case 0x4006: engine->drums[1].param_tune[2] = cl01(); engine->linn_drums.param_tune[2] = cl01(); break; // sd tune
        case 0x4007: engine->drums[1].param_tone[2] = cl01(); engine->linn_drums.param_tone[2] = cl01(); break; // sd tone
        case 0x4008: engine->drums[1].param_snappy = cl01(); engine->linn_drums.param_snappy = cl01(); break; // sd snappy
        case 0x4009: engine->drums[1].param_level[2] = cl01(); engine->linn_drums.param_level[2] = cl01(); break; // sd level
        case 0x400a: engine->drums[1].param_tune[3] = cl01(); engine->linn_drums.param_tune[3] = cl01(); break; // lt tune
        case 0x400b: engine->drums[1].param_decay[3] = cl01(); engine->linn_drums.param_decay[3] = cl01(); break; // lt decay
        case 0x400c: engine->drums[1].param_level[3] = cl01(); engine->linn_drums.param_level[3] = cl01(); break; // lt level
        case 0x400d: engine->drums[1].param_tune[4] = cl01(); engine->linn_drums.param_tune[4] = cl01(); break; // mt tune
        case 0x400e: engine->drums[1].param_decay[4] = cl01(); engine->linn_drums.param_decay[4] = cl01(); break; // mt decay
        case 0x400f: engine->drums[1].param_level[4] = cl01(); engine->linn_drums.param_level[4] = cl01(); break; // mt level
        case 0x4010: engine->drums[1].param_tune[5] = cl01(); engine->linn_drums.param_tune[5] = cl01(); break; // ht tune
        case 0x4011: engine->drums[1].param_decay[5] = cl01(); engine->linn_drums.param_decay[5] = cl01(); break; // ht decay
        case 0x4012: engine->drums[1].param_level[5] = cl01(); engine->linn_drums.param_level[5] = cl01(); break; // ht level
        case 0x4013: engine->drums[1].param_level[6] = cl01(); engine->linn_drums.param_level[6] = cl01(); break; // rs level
        case 0x4014: engine->drums[1].param_level[7] = cl01(); engine->linn_drums.param_level[7] = cl01(); break; // cp level
        case 0x4015: engine->drums[1].param_decay[8] = cl01(); engine->linn_drums.param_decay[8] = cl01(); break; // ch decay (instrument 8)
        case 0x4016: engine->drums[1].param_decay[9] = cl01(); engine->linn_drums.param_decay[9] = cl01(); break; // oh decay (instrument 9)
        case 0x4017: engine->drums[1].param_level[8] = cl01(); engine->drums[1].param_level[9] = cl01(); engine->linn_drums.param_level[8] = cl01(); engine->linn_drums.param_level[9] = cl01(); break; // hh level (instruments 8 & 9)
        case 0x4018: engine->drums[1].param_tune[10] = cl01(); engine->linn_drums.param_tune[10] = cl01(); break; // cc tune (instrument 10)
        case 0x4019: engine->drums[1].param_level[10] = cl01(); engine->linn_drums.param_level[10] = cl01(); break; // cc level (instrument 10)
        case 0x401a: engine->drums[1].param_tune[11] = cl01(); engine->linn_drums.param_tune[11] = cl01(); break; // rc tune (instrument 11)
        case 0x401b: engine->drums[1].param_level[11] = cl01(); engine->linn_drums.param_level[11] = cl01(); break; // rc level (instrument 11)
        case 0x401c: engine->units[3].volume = cl01(); engine->units[3].volume_gain = redbird::mixer_gain(engine->units[3].volume); break;
        case 0x401d: engine->units[3].pan = cl01(); break;
        case 0x401e: engine->units[3].delay_send = cl01(); engine->units[3].delay_send_gain = redbird::mixer_gain(engine->units[3].delay_send); break;
        case 0x401f: engine->units[3].mix_on = bval(); break;
        case 0x4020: if(engine->units[3].dist_on!=bval())engine->dist_filter[3].reset(); engine->units[3].dist_on = bval(); break;
        case 0x4021: engine->units[3].pcf_on = bval(); break;
        case 0x4022: engine->units[3].comp_on = bval(); break;

        // --- Master FX (0x5000) ---
        case 0x5000: engine->master_volume = cl01(); engine->master_gain = 2*redbird::mixer_gain(engine->master_volume); break;
        case 0x5001: engine->master_comp_on = bval(); break;
        case 0x5002:
            if(engine->pcf_enabled != bval()) { engine->pcf_l.reset();engine->pcf_r.reset(); }
            engine->pcf_enabled = bval(); break;
        case 0x5003: engine->pcf_pattern = std::max(0, std::min(54, static_cast<int>(std::round(value)))); break;
        case 0x5004: engine->pcf_is_bp = bval(); break;
        case 0x5005: engine->pcf_freq = cl01(); break;
        case 0x5006: engine->pcf_q = cl01(); break;
        case 0x5007: engine->pcf_amt = cl01(); break;
        case 0x5008: engine->pcf_dec = cl01(); break;
        case 0x5009: if (engine->delay_enabled != bval()) { engine->delay.reset(); engine->channel_delay.reset(); } engine->delay_enabled = bval(); break;
        case 0x500a: engine->delay_steps = std::max(1, std::min(16, static_cast<int>(std::round(value)))); break;
        case 0x500b: engine->delay_is_triplet = bval(); break;
        case 0x500c: engine->delay_feedback = cl01(); break;
        case 0x500d: engine->delay_pan = cl01(); break;
        case 0x500e: if(engine->dist_enabled!=bval())for(auto& filter:engine->dist_filter)filter.reset(); engine->dist_enabled = bval(); break;
        case 0x500f: engine->dist_amount = cl01(); break;
        case 0x5010: engine->dist_shape = cl01(); break;
        case 0x5011: engine->comp_enabled = bval(); break;
        case 0x5012: engine->comp_ratio = cl01(); break;
        case 0x5013: engine->comp_thres = cl01(); break;

        // --- Transport ---
        case 0x6000: engine->bpm = std::max(20.0, std::min(240.0, static_cast<double>(value))); break;
        case 0x6001: engine->shuffle = cl01(); break;
        default: break;
    }
}

float redbird_engine_get_parameter(RedbirdNativeEngine* engine, uint32_t param_id) {
    if(engine&&((param_id>=0x7100&&param_id<=0x7106)||(param_id>=0x7200&&param_id<=0x7206))){int unit=param_id>=0x7200?1:0,index=param_id-(unit?0x7200:0x7100);return index==0?float(engine->synth[unit].mode):engine->synth[unit].get_extra(index-1);}
    if (engine && param_id >= 0x7000 && param_id <= 0x7003) return engine->units[param_id - 0x7000].trim_db;
    if (engine && param_id >= 0x7010 && param_id <= 0x7015) return engine->engine_trim_db[param_id - 0x7010];
    if (!engine) return 0.0f;
    if (param_id == 0x7500) return static_cast<float>(engine->linn_drums.engine_mode);
    if (param_id >= 0x7510 && param_id <= 0x7519) return engine->linn_drums.param_pan[param_id - 0x7510];
    if (param_id >= 0x7520 && param_id <= 0x7522) return engine->linn_drums.param_extra_tune[param_id - 0x7520];
    if (param_id >= 0x7530 && param_id <= 0x7539) return static_cast<float>(engine->linn_drums.param_chip[param_id - 0x7530]);
    if(param_id==0x7400)return engine->mixer_enabled?1.f:0.f;
    if(param_id>=0x7410 && param_id<=0x7442) {
        const uint32_t offset=param_id-0x7410,unit=offset/16,effect=offset%16;
        return unit<4 && effect<3 ? engine->channel_fx[unit].target[effect] : 0.f;
    }
    if (param_id >= 0x7300 && param_id <= 0x7307) {
        const auto& p=engine->custom_pcf;
        const float values[8]={p.enabled?1.f:0.f,p.frequency,p.resonance,p.amount,p.smoothing,p.maximum_opening,p.maximum_resonance,p.bandpass?1.f:0.f};
        return values[param_id-0x7300];
    }
    if (param_id >= 0x7050 && param_id <= 0x7055) return engine->synth_character[param_id - 0x7050].shape;
    if (param_id >= 0x7060 && param_id <= 0x7065) return engine->synth_character[param_id - 0x7060].drift;
    if (param_id >= 0x7070 && param_id <= 0x7075) return engine->synth_character[param_id - 0x7070].filter_after_vca;
    if (param_id == 0x7082 || param_id == 0x7085) return engine->synth_character[param_id - 0x7080].lfo_rate;
    if (param_id == 0x7020) return engine->peak_protection.target_strength;
    if (param_id >= 0x7030 && param_id <= 0x7035) return engine->filter_slope_target[param_id - 0x7030] ? 24 : 12;
    if (param_id >= 0x7040 && param_id <= 0x7045) return engine->resonance_scale_target[param_id - 0x7040];
    switch (param_id) {
        // --- Synth 1 (0x1000) ---
        case 0x1000: return engine->bass[0].param_tune;
        case 0x1001: return engine->bass[0].param_cutoff;
        case 0x1002: return engine->bass[0].param_resonance;
        case 0x1003: return engine->bass[0].param_env_mod;
        case 0x1004: return engine->bass[0].param_decay;
        case 0x1005: return engine->bass[0].param_accent;
        case 0x1006: return engine->bass[0].param_waveform ? 1.0f : 0.0f;
        case 0x1007: return engine->units[0].volume;
        case 0x1008: return engine->units[0].pan;
        case 0x1009: return engine->units[0].delay_send;
        case 0x100a: return engine->units[0].mix_on ? 1.0f : 0.0f;
        case 0x100b: return engine->units[0].dist_on ? 1.0f : 0.0f;
        case 0x100c: return engine->units[0].pcf_on ? 1.0f : 0.0f;
        case 0x100d: return engine->units[0].comp_on ? 1.0f : 0.0f;

        // --- Synth 2 (0x2000) ---
        case 0x2000: return engine->bass[1].param_tune;
        case 0x2001: return engine->bass[1].param_cutoff;
        case 0x2002: return engine->bass[1].param_resonance;
        case 0x2003: return engine->bass[1].param_env_mod;
        case 0x2004: return engine->bass[1].param_decay;
        case 0x2005: return engine->bass[1].param_accent;
        case 0x2006: return engine->bass[1].param_waveform ? 1.0f : 0.0f;
        case 0x2007: return engine->units[1].volume;
        case 0x2008: return engine->units[1].pan;
        case 0x2009: return engine->units[1].delay_send;
        case 0x200a: return engine->units[1].mix_on ? 1.0f : 0.0f;
        case 0x200b: return engine->units[1].dist_on ? 1.0f : 0.0f;
        case 0x200c: return engine->units[1].pcf_on ? 1.0f : 0.0f;
        case 0x200d: return engine->units[1].comp_on ? 1.0f : 0.0f;

        // --- TR-808 (0x3000) ---
        case 0x3000: return engine->drums[0].param_variant[3] ? 1.0f : 0.0f;
        case 0x3001: return engine->drums[0].param_variant[4] ? 1.0f : 0.0f;
        case 0x3002: return engine->drums[0].param_variant[5] ? 1.0f : 0.0f;
        case 0x3003: return engine->drums[0].param_variant[6] ? 1.0f : 0.0f;
        case 0x3004: return engine->drums[0].param_variant[7] ? 1.0f : 0.0f;
        case 0x3005: return engine->drums[0].param_accent;
        case 0x3006: return engine->drums[0].param_tone[1];
        case 0x3007: return engine->drums[0].param_decay[1];
        case 0x3008: return engine->drums[0].param_level[1];
        case 0x3009: return engine->drums[0].param_tune[2];
        case 0x300a: return engine->drums[0].param_snappy;
        case 0x300b: return engine->drums[0].param_level[2];
        case 0x300c: return engine->drums[0].param_tune[3];
        case 0x300d: return engine->drums[0].param_level[3];
        case 0x300e: return engine->drums[0].param_tune[4];
        case 0x300f: return engine->drums[0].param_level[4];
        case 0x3010: return engine->drums[0].param_tune[5];
        case 0x3011: return engine->drums[0].param_level[5];
        case 0x3012: return engine->drums[0].param_level[6];
        case 0x3013: return engine->drums[0].param_level[7];
        case 0x3014: return engine->drums[0].param_level[8];
        case 0x3015: return engine->drums[0].param_tone[9];
        case 0x3016: return engine->drums[0].param_decay[9];
        case 0x3017: return engine->drums[0].param_level[9];
        case 0x3018: return engine->drums[0].param_decay[10];
        case 0x3019: return engine->drums[0].param_level[10];
        case 0x301a: return engine->drums[0].param_level[11];
        case 0x301b: return engine->units[2].volume;
        case 0x301c: return engine->units[2].pan;
        case 0x301d: return engine->units[2].delay_send;
        case 0x301e: return engine->units[2].mix_on ? 1.0f : 0.0f;
        case 0x301f: return engine->units[2].dist_on ? 1.0f : 0.0f;
        case 0x3020: return engine->units[2].pcf_on ? 1.0f : 0.0f;
        case 0x3021: return engine->units[2].comp_on ? 1.0f : 0.0f;

        // --- TR-909 (0x4000) ---
        case 0x4000: return engine->drums[1].param_accent;
        case 0x4001: return engine->drums[1].param_flam_time;
        case 0x4002: return engine->drums[1].param_tune[1];
        case 0x4003: return engine->drums[1].param_tone[1];
        case 0x4004: return engine->drums[1].param_decay[1];
        case 0x4005: return engine->drums[1].param_level[1];
        case 0x4006: return engine->drums[1].param_tune[2];
        case 0x4007: return engine->drums[1].param_tone[2];
        case 0x4008: return engine->drums[1].param_snappy;
        case 0x4009: return engine->drums[1].param_level[2];
        case 0x400a: return engine->drums[1].param_tune[3];
        case 0x400b: return engine->drums[1].param_decay[3];
        case 0x400c: return engine->drums[1].param_level[3];
        case 0x400d: return engine->drums[1].param_tune[4];
        case 0x400e: return engine->drums[1].param_decay[4];
        case 0x400f: return engine->drums[1].param_level[4];
        case 0x4010: return engine->drums[1].param_tune[5];
        case 0x4011: return engine->drums[1].param_decay[5];
        case 0x4012: return engine->drums[1].param_level[5];
        case 0x4013: return engine->drums[1].param_level[6];
        case 0x4014: return engine->drums[1].param_level[7];
        case 0x4015: return engine->drums[1].param_decay[8];
        case 0x4016: return engine->drums[1].param_decay[9];
        case 0x4017: return engine->drums[1].param_level[8];
        case 0x4018: return engine->drums[1].param_tune[10];
        case 0x4019: return engine->drums[1].param_level[10];
        case 0x401a: return engine->drums[1].param_tune[11];
        case 0x401b: return engine->drums[1].param_level[11];
        case 0x401c: return engine->units[3].volume;
        case 0x401d: return engine->units[3].pan;
        case 0x401e: return engine->units[3].delay_send;
        case 0x401f: return engine->units[3].mix_on ? 1.0f : 0.0f;
        case 0x4020: return engine->units[3].dist_on ? 1.0f : 0.0f;
        case 0x4021: return engine->units[3].pcf_on ? 1.0f : 0.0f;
        case 0x4022: return engine->units[3].comp_on ? 1.0f : 0.0f;

        // --- Master FX (0x5000) ---
        case 0x5000: return engine->master_volume;
        case 0x5001: return engine->master_comp_on ? 1.0f : 0.0f;
        case 0x5002: return engine->pcf_enabled ? 1.0f : 0.0f;
        case 0x5003: return static_cast<float>(engine->pcf_pattern);
        case 0x5004: return engine->pcf_is_bp ? 1.0f : 0.0f;
        case 0x5005: return engine->pcf_freq;
        case 0x5006: return engine->pcf_q;
        case 0x5007: return engine->pcf_amt;
        case 0x5008: return engine->pcf_dec;
        case 0x5009: return engine->delay_enabled ? 1.0f : 0.0f;
        case 0x500a: return static_cast<float>(engine->delay_steps);
        case 0x500b: return engine->delay_is_triplet ? 1.0f : 0.0f;
        case 0x500c: return engine->delay_feedback;
        case 0x500d: return engine->delay_pan;
        case 0x500e: return engine->dist_enabled ? 1.0f : 0.0f;
        case 0x500f: return engine->dist_amount;
        case 0x5010: return engine->dist_shape;
        case 0x5011: return engine->comp_enabled ? 1.0f : 0.0f;
        case 0x5012: return engine->comp_ratio;
        case 0x5013: return engine->comp_thres;

        // --- Transport ---
        case 0x6000: return static_cast<float>(engine->bpm);
        case 0x6001: return engine->shuffle;
        default: return 0.0f;
    }
}

void redbird_engine_load_sample(RedbirdNativeEngine* engine, int sample_id, const float* data, int num_samples, double source_sample_rate) {
    if (!engine) return;
    engine->drums[0].load_sample(sample_id, data, num_samples, source_sample_rate);
    engine->drums[1].load_sample(sample_id, data, num_samples, source_sample_rate);
}

struct RedbirdSampleBank {
    struct Entry {
        std::vector<float> pcm;
        double rate = 44100.0;
    };
    std::array<Entry, 46> samples{};
};

RedbirdSampleBank* redbird_sample_bank_create(void) {
    return new RedbirdSampleBank();
}

void redbird_sample_bank_set(RedbirdSampleBank* bank, int sample_id, const float* data, int num_samples, double source_sample_rate) {
    if (!bank || !data || num_samples <= 0 || sample_id < 1000 || sample_id > 1045) return;
    auto& entry = bank->samples[static_cast<size_t>(sample_id - 1000)];
    entry.pcm.assign(data, data + num_samples);
    entry.rate = source_sample_rate;
}

void redbird_sample_bank_destroy(RedbirdSampleBank* bank) {
    delete bank;
}

bool redbird_engine_swap_drum_samples(RedbirdNativeEngine* engine, int unit, RedbirdSampleBank* bank) {
    if (!bank) return false;
    if (!engine || (unit != 2 && unit != 3)) {
        delete bank;
        return false;
    }
    RedbirdOpenRBDrums* next_device = redbird_openrb_drums_create(static_cast<uint8_t>(unit));
    if (!next_device) {
        delete bank;
        return false;
    }
    const int first_id = (unit == 2) ? 1000 : 1025;
    const int last_id = (unit == 2) ? 1024 : 1045;
    for (int id = first_id; id <= last_id; ++id) {
        const auto& entry = bank->samples[static_cast<size_t>(id - 1000)];
        if (!entry.pcm.empty()) {
            redbird_openrb_drums_load(next_device, static_cast<uint16_t>(id), entry.pcm.data(),
                                      static_cast<uint32_t>(entry.pcm.size()), entry.rate);
        }
    }
    delete bank;
    engine->drums[unit - 2].stage_device(next_device);
    return true;
}

void redbird_engine_reclaim_drum_samples(RedbirdNativeEngine* engine) {
    if (!engine) return;
    engine->drums[0].reclaim_retired_devices();
    engine->drums[1].reclaim_retired_devices();
}

void redbird_engine_all_notes_off_unit(RedbirdNativeEngine* engine, int unit) {
    if(!engine || unit<0 || unit>3) return;
    if(unit<2) {engine->bass[unit].reset();engine->synth[unit].reset();engine->scope[unit].reset();engine->synth_transition[unit]=0;}
    else {engine->drums[unit-2].reset(); if (unit == 3) { engine->linn_drums.reset(); engine->drum2_transition = 0; }}
    engine->dist_filter[unit].reset();
}
void redbird_engine_all_notes_off(RedbirdNativeEngine* engine) {
    if (!engine) return;
    engine->peak_protection.reset();
    engine->bass[0].reset(); engine->bass[1].reset();
    engine->drums[0].reset(); engine->drums[1].reset();
    engine->linn_drums.reset();
    engine->drum2_transition = 0;
    engine->drum2_last_l = engine->drum2_last_r = 0;
    engine->drum2_fade_from_l = engine->drum2_fade_from_r = 0;
    for(auto& synth:engine->synth)synth.reset();
    for(auto& scope:engine->scope)scope.reset();
    for(auto& filter:engine->dist_filter)filter.reset();
    for(int i=0;i<2;++i){engine->synth_transition[i]=0;engine->synth_last_l[i]=engine->synth_last_r[i]=0;engine->synth_fade_from_l[i]=engine->synth_fade_from_r[i]=0;}
}

uint64_t redbird_engine_note_on_synth(RedbirdNativeEngine* engine, int unit, uint8_t note, float velocity, bool accent, uint64_t legatoToken) {
    if(!engine||unit<0||unit>1||note>127||!std::isfinite(velocity)||velocity<=0||velocity>1||engine->synth[unit].mode==0)return 0;
    return engine->synth[unit].note_on_token(note,velocity,accent,legatoToken);
}
void redbird_engine_note_off_synth(RedbirdNativeEngine* engine, int unit, uint64_t token) {
    if(engine&&unit>=0&&unit<2&&engine->synth[unit].mode!=0)engine->synth[unit].note_off_token(token);
}
uint64_t redbird_engine_legacy_synth_token(const RedbirdNativeEngine* engine, int unit) {
    return engine&&unit>=0&&unit<2&&engine->synth[unit].mode!=0?engine->synth[unit].legacy_synth_token():0;
}

void redbird_engine_trigger_bass(RedbirdNativeEngine* engine, int unit, uint8_t note, float velocity, bool accent, bool slide) {
    if (!engine || unit < 0 || unit > 1) return;
    engine->bass[unit].note_on(note, velocity, accent, slide);
    engine->synth[unit].note_on(note,velocity,accent,slide);
}

void redbird_engine_pause_slide_bass(RedbirdNativeEngine* engine, int unit, uint8_t note) {
    if (!engine || unit < 0 || unit > 1) return;
    engine->bass[unit].pause_slide(note);
    engine->synth[unit].note_off(255);
}

void redbird_engine_note_off_bass(RedbirdNativeEngine* engine, int unit, uint8_t note) {
    if (!engine || unit < 0 || unit > 1) return;
    engine->bass[unit].note_off(note);
    engine->synth[unit].note_off(note);
}

void redbird_engine_trigger_drum(RedbirdNativeEngine* engine, int unit, int instrument, float velocity, float tune, float decay, float tone, bool variant, float snappy) {
    if (!engine || unit < 2 || unit > 3) return;
    if (unit == 3 && engine->linn_drums.active()) {
        engine->linn_drums.trigger(instrument, velocity, tune, decay, tone, variant, snappy);
        return;
    }
    engine->drums[unit - 2].trigger(instrument, velocity, tune, decay, tone, variant, snappy);
}

void redbird_engine_drum_step(RedbirdNativeEngine* engine, int unit, const uint8_t* row, bool flam) {
    if (!engine || unit < 2 || unit > 3 || !row) return;
    if (unit == 3 && engine->linn_drums.active()) {
        engine->linn_drums.step(row, flam);
        return;
    }
    engine->drums[unit - 2].step(row, flam);
}

void redbird_engine_choke_hi_hats(RedbirdNativeEngine* engine, int unit) {
    if (!engine || unit < 2 || unit > 3) return;
    if (unit == 3 && engine->linn_drums.active()) {
        engine->linn_drums.choke_hi_hats();
        return;
    }
    engine->drums[unit - 2].choke_hi_hats();
}

void redbird_engine_set_scope_enabled(RedbirdNativeEngine* engine, int unit, bool enabled) {
    if(engine && unit>=0 && unit<2) engine->scope[unit].setEnabled(enabled);
}
bool redbird_engine_copy_scope(RedbirdNativeEngine* engine, int unit, RedbirdScopeFrame* destination) {
    if(!destination)return false;
    if(!engine || unit<0 || unit>1) {
        destination->generation=0; destination->bucketCount=0; destination->durationSeconds=0;
        return false;
    }
    return engine->scope[unit].copy(destination);
}

} // extern "C"

template<bool Capture>
static inline void process_sample(RedbirdNativeEngine* engine, float* out_left, float* out_right, float* scopeTap);

extern "C" {
// One canonical stateful DSP path; captures use a bounded stack chunk independent
// of host buffer size. No samples are rendered or discarded beyond the request.
void redbird_engine_render(RedbirdNativeEngine* engine, int num_frames, float* out_left, float* out_right) {
    if (!engine || num_frames <= 0 || !out_left || !out_right) return;
    for(auto& scope:engine->scope)scope.beginBlock();
    if(!engine->scope[0].enabled() && !engine->scope[1].enabled()) {
        for(int frame=0;frame<num_frames;++frame)
            process_sample<false>(engine,out_left+frame,out_right+frame,nullptr);
        return;
    }
    float scopeTap[2*128];
    for(int offset=0;offset<num_frames;offset+=128) {
        const int count=std::min(128,num_frames-offset);
        for(int frame=0;frame<count;++frame)
            process_sample<true>(engine,out_left+offset+frame,out_right+offset+frame,scopeTap+frame);
        for(int unit=0;unit<2;++unit)engine->scope[unit].pushSamples(scopeTap+unit*128,count);
    }
}

void redbird_engine_process_sample(RedbirdNativeEngine* engine, float* out_left, float* out_right) {
    redbird_engine_render(engine,1,out_left,out_right);
}
} // extern "C"

template<bool Capture, bool MultiBus = true>
static inline void process_sample_multibus(
    RedbirdNativeEngine* engine,
    float* out_bus_l,
    float* out_bus_r,
    float* scopeTap,
    uint32_t active_sub_bus_mask
) {
    const uint32_t mask = MultiBus ? active_sub_bus_mask : 0u;
    if constexpr (MultiBus) {
        for (int b = 0; b < REDBIRD_AU_BUS_COUNT; ++b) {
            out_bus_l[b] = 0.0f;
            out_bus_r[b] = 0.0f;
        }
    }

    const float classic_pcf_cutoff=engine->pcf_envelope.advance(engine->pcf_pattern,engine->bpm,
        engine->pcf_freq,engine->pcf_amt,engine->pcf_dec);

    const auto& custom=engine->custom_pcf;
    const float current_pcf_cutoff=custom.enabled?custom.cutoff():classic_pcf_cutoff;
    const float current_pcf_q=custom.enabled?std::min(custom.resonance,custom.maximum_resonance):engine->pcf_q;
    const bool current_pcf_bp=custom.enabled?custom.bandpass:engine->pcf_is_bp;
    const float current_pcf_maximum=custom.enabled?custom.maximum_opening:1.f;
    const double pcf_slew=custom.enabled?custom.slew_seconds():.003;
    engine->pcf_l.set_smoothing(pcf_slew);
    engine->pcf_r.set_smoothing(pcf_slew);
    engine->custom_pcf.advance(engine->bpm,engine->sample_rate);
    for (int i = 0; i < 6; ++i) {
        engine->filter_slope_mix[i] += (engine->filter_slope_target[i] - engine->filter_slope_mix[i]) * engine->trim_smoothing;
        engine->resonance_scale[i] += (engine->resonance_scale_target[i] - engine->resonance_scale[i]) * engine->trim_smoothing;
    }
    const bool settle_route = engine->settle_route_on_next_sample;
    engine->settle_route_on_next_sample = false;
    float raw_l[4]{}, raw_r[4]{};
    for (int u = 0; u < 2; ++u) {
        auto& synth = engine->synth[u];
        auto& bass = engine->bass[u];
        bass.resonance_scale = engine->resonance_scale[0];
        synth.set_filter_character(engine->filter_slope_mix[synth.mode], engine->resonance_scale[synth.mode]);
        const auto& settings = engine->synth_character[synth.mode];
        const auto character = engine->synth_drift[u].advance(settings, settle_route);
        const float bass_sample = bass.render_sample();
        if (synth.mode == 0) {
            raw_l[u] = raw_r[u] = bass_sample;
        } else {
            synth.set_common(0, bass.param_tune);
            synth.set_common(1, bass.param_cutoff);
            synth.set_common(2, bass.param_resonance);
            synth.set_common(3, bass.param_env_mod);
            synth.set_common(4, bass.param_decay);
            synth.set_common(5, bass.param_accent);
            synth.waveform = bass.param_waveform;
            synth.render(raw_l[u], raw_r[u], character, settings.lfo_rate);
        }
        float transition = engine->synth_transition[u];
        raw_l[u] = raw_l[u] * (1 - transition) + engine->synth_fade_from_l[u] * transition;
        raw_r[u] = raw_r[u] * (1 - transition) + engine->synth_fade_from_r[u] * transition;
        engine->synth_transition[u] *= engine->synth_transition_coefficient;
        engine->synth_last_l[u] = raw_l[u];
        engine->synth_last_r[u] = raw_r[u];
        if constexpr(Capture) {
            if (scopeTap) scopeTap[u * 128] = raw_l[u];
        }
    }

    float drum_groups_808[4]{};
    float drum_groups_909[4]{};
    raw_l[2] = raw_r[2] = engine->drums[0].render_sample_groups(drum_groups_808);
    if (engine->linn_drums.active()) {
        engine->linn_drums.render_sample_stereo_groups(raw_l[3], raw_r[3], drum_groups_909);
    } else {
        raw_l[3] = raw_r[3] = engine->drums[1].render_sample_groups(drum_groups_909);
    }
    if (engine->drum2_transition > 0.0f) {
        const float t = engine->drum2_transition;
        raw_l[3] = raw_l[3] * (1.0f - t) + engine->drum2_fade_from_l * t;
        raw_r[3] = raw_r[3] * (1.0f - t) + engine->drum2_fade_from_r * t;
        engine->drum2_transition *= engine->synth_transition_coefficient;
        if (engine->drum2_transition < 1e-6f) engine->drum2_transition = 0.0f;
    }
    engine->drum2_last_l = raw_l[3];
    engine->drum2_last_r = raw_r[3];

    if(engine->sample_clock==0)engine->mixer_topology=engine->mixer_enabled?1.f:0.f;
    else if(engine->mixer_enabled)engine->mixer_topology=std::min(1.f,engine->mixer_topology+engine->mixer_topology_step);
    else engine->mixer_topology=std::max(0.f,engine->mixer_topology-engine->mixer_topology_step);
    const bool legacy_active=engine->mixer_topology<1;
    const bool channel_active=engine->mixer_topology>0;

    float mix_l = 0.0f;
    float mix_r = 0.0f;
    float delay_send_l = 0.0f;
    float delay_send_r = 0.0f;

    // Route selection is independent. Muted/zero-fader sources cannot excite
    // the shared filter or alter the single-source insertion path.
    bool pcf_route[4]{};
    int pcf_route_count = 0;
    for (int u = 0; u < 4; ++u) {
        pcf_route[u] = engine->pcf_enabled && engine->units[u].pcf_on &&
            engine->units[u].mix_on && engine->units[u].volume_gain > 0.0f && engine->units[u].trim_target > 0.0f;
        if (pcf_route[u]) ++pcf_route_count;
    }
    const bool shared_pcf = pcf_route_count > 1;
    float pcf_bus_l = 0, pcf_bus_r = 0;
    float unit_ch_l[4]{}, unit_ch_r[4]{};
    float dry_gain_l[4]{}, dry_gain_r[4]{};

    for (int m = 0; m < 6; ++m) {
        engine->engine_trim_gain[m] += (engine->engine_trim_target[m] - engine->engine_trim_gain[m]) * engine->trim_smoothing;
    }

    for (int u = 0; u < 4; ++u) {
        auto& unit = engine->units[u];
        unit.trim_gain += (unit.trim_target - unit.trim_gain) * engine->trim_smoothing;
        const float engine_trim = (u < 2) ? engine->engine_trim_gain[std::clamp(engine->synth[u].mode, 0, 5)] : 1.0f;
        float fader = unit.trim_gain * engine_trim * unit.volume_gain * (unit.mix_on ? 1.0f : 0.0f);
        float pan = unit.pan;
        const float gain = 0.35f;
        if constexpr (MultiBus) {
            dry_gain_l[u] = gain * std::min(1.0f, 2.0f * (1.0f - pan)) * fader;
            dry_gain_r[u] = gain * std::min(1.0f, 2.0f * pan) * fader;
        }
        if (!legacy_active) continue;

        float val = raw_l[u], val_r = raw_r[u];
        engine->dist_filter[u].process(val, val_r, engine->dist_enabled && unit.dist_on,
                                       engine->dist_amount, engine->dist_shape, engine->distortion);
        float left_ch = val * gain * std::min(1.0f, 2.0f * (1.0f - pan));
        float right_ch = val_r * gain * std::min(1.0f, 2.0f * pan);

        if (pcf_route[u] && !shared_pcf) {
            if (left_ch == right_ch && engine->pcf_l.state_equals(engine->pcf_r)) {
                left_ch = right_ch = engine->pcf_l.process(left_ch, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
                engine->pcf_r = engine->pcf_l;
            } else {
                left_ch = engine->pcf_l.process(left_ch, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
                right_ch = engine->pcf_r.process(right_ch, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
            }
        }

        if (engine->comp_enabled && unit.comp_on) {
            engine->compressor.process(left_ch, right_ch, engine->comp_thres, engine->comp_ratio);
        }

        left_ch *= fader;
        right_ch *= fader;

        unit_ch_l[u] = left_ch;
        unit_ch_r[u] = right_ch;

        float send = unit.delay_send_gain;
        if (send > 0.0f) {
            delay_send_l += left_ch * send;
            delay_send_r += right_ch * send;
        }
    }

    if (legacy_active) {
        // Bus 1: Synth 1
        if constexpr (MultiBus) {
            out_bus_l[1] = unit_ch_l[0];
            out_bus_r[1] = unit_ch_r[0];
        }
        if ((mask & (1 << 1)) == 0) {
            if (shared_pcf && pcf_route[0]) { pcf_bus_l += unit_ch_l[0]; pcf_bus_r += unit_ch_r[0]; }
            else { mix_l += unit_ch_l[0]; mix_r += unit_ch_r[0]; }
        }

        // Bus 2: Synth 2
        if constexpr (MultiBus) {
            out_bus_l[2] = unit_ch_l[1];
            out_bus_r[2] = unit_ch_r[1];
        }
        if ((mask & (1 << 2)) == 0) {
            if (shared_pcf && pcf_route[1]) { pcf_bus_l += unit_ch_l[1]; pcf_bus_r += unit_ch_r[1]; }
            else { mix_l += unit_ch_l[1]; mix_r += unit_ch_r[1]; }
        }

        if constexpr (MultiBus) {
            // Bus 3: TR-808 Full Mix
            out_bus_l[3] = unit_ch_l[2];
            out_bus_r[3] = unit_ch_r[2];

            // TR-808 Stems (Bus 4: BD, Bus 5: SD/CP, Bus 6: Toms/Perc, Bus 7: Hats/Cymbal)
            // Stems are dry group signals with the unit fader/pan/trim.
            // Nonlinear/shared unit FX remain on Full Mix / master FX return.
            float stem_808_l[4]{}, stem_808_r[4]{};
            for (int g = 0; g < 4; ++g) {
                stem_808_l[g] = drum_groups_808[g] * dry_gain_l[2];
                stem_808_r[g] = drum_groups_808[g] * dry_gain_r[2];
                out_bus_l[4 + g] = stem_808_l[g];
                out_bus_r[4 + g] = stem_808_r[g];
            }

            if ((mask & (1 << 3)) != 0) {
                // Bus 3 (808 Full) active: excluded from master mix
            } else {
                float rem_808_l = unit_ch_l[2];
                float rem_808_r = unit_ch_r[2];
                for (int g = 0; g < 4; ++g) {
                    if ((mask & (1 << (4 + g))) != 0) {
                        rem_808_l -= stem_808_l[g];
                        rem_808_r -= stem_808_r[g];
                    }
                }
                if (shared_pcf && pcf_route[2]) { pcf_bus_l += rem_808_l; pcf_bus_r += rem_808_r; }
                else { mix_l += rem_808_l; mix_r += rem_808_r; }
            }

            // Bus 8: TR-909 Full Mix
            out_bus_l[8] = unit_ch_l[3];
            out_bus_r[8] = unit_ch_r[3];

            // TR-909 Stems (Bus 9: BD, Bus 10: SD/CP, Bus 11: Toms, Bus 12: Hats/Cymbals)
            float stem_909_l[4]{}, stem_909_r[4]{};
            for (int g = 0; g < 4; ++g) {
                stem_909_l[g] = drum_groups_909[g] * dry_gain_l[3];
                stem_909_r[g] = drum_groups_909[g] * dry_gain_r[3];
                out_bus_l[9 + g] = stem_909_l[g];
                out_bus_r[9 + g] = stem_909_r[g];
            }

            if ((mask & (1 << 8)) != 0) {
                // Bus 8 (909 Full) active: excluded from master mix
            } else {
                float rem_909_l = unit_ch_l[3];
                float rem_909_r = unit_ch_r[3];
                for (int g = 0; g < 4; ++g) {
                    if ((mask & (1 << (9 + g))) != 0) {
                        rem_909_l -= stem_909_l[g];
                        rem_909_r -= stem_909_r[g];
                    }
                }
                if (shared_pcf && pcf_route[3]) { pcf_bus_l += rem_909_l; pcf_bus_r += rem_909_r; }
                else { mix_l += rem_909_l; mix_r += rem_909_r; }
            }
        } else {
            if (shared_pcf && pcf_route[2]) { pcf_bus_l += unit_ch_l[2]; pcf_bus_r += unit_ch_r[2]; }
            else { mix_l += unit_ch_l[2]; mix_r += unit_ch_r[2]; }
            if (shared_pcf && pcf_route[3]) { pcf_bus_l += unit_ch_l[3]; pcf_bus_r += unit_ch_r[3]; }
            else { mix_l += unit_ch_l[3]; mix_r += unit_ch_r[3]; }
        }

        // Multi-source insertion follows source compression/faders. Delay sends
        // retain individual source levels pre-PCF. AU Full Mix/stem outputs remain
        // dry in this mode; only their non-diverted residual enters the master PCF
        // return, preventing duplicated routed source audio in the master.
        if (shared_pcf) {
            if (pcf_bus_l == pcf_bus_r && engine->pcf_l.state_equals(engine->pcf_r)) {
                const float wet = engine->pcf_l.process(pcf_bus_l, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
                engine->pcf_r = engine->pcf_l;
                mix_l += wet;
                mix_r += wet;
            } else {
                mix_l += engine->pcf_l.process(pcf_bus_l, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
                mix_r += engine->pcf_r.process(pcf_bus_r, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
            }
        }

        if (engine->pcf_enabled && pcf_route_count == 0) {
            // Drain silently while muted instead of freezing stored ringing until
            // the next audible source is routed back through the shared filter.
            engine->pcf_l.process(0.0f, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
            engine->pcf_r.process(0.0f, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
        }

        // Master Delay
        if (engine->delay_enabled) {
            float dl = 0.0f, dr = 0.0f;
            engine->delay.process(
                delay_send_l, delay_send_r, dl, dr,
                engine->delay_steps, engine->delay_is_triplet,
                engine->delay_feedback, engine->delay_pan, engine->bpm
            );
            mix_l += dl;
            mix_r += dr;
        }

        // Master Compressor
        if (engine->comp_enabled && engine->master_comp_on) {
            engine->compressor.process(mix_l, mix_r, engine->comp_thres, engine->comp_ratio);
        }
    }

    if(channel_active) {
        float channel_bus_l[MultiBus ? REDBIRD_AU_BUS_COUNT : 1]{};
        float channel_bus_r[MultiBus ? REDBIRD_AU_BUS_COUNT : 1]{};
        float channel_mix_l=0,channel_mix_r=0,send_l=0,send_r=0;
        constexpr int full_bus[4]{1,2,3,8};
        for(int u=0;u<4;++u) {
            auto& fx=engine->channel_fx[u];const auto& unit=engine->units[u];
            float left=raw_l[u],right=raw_r[u];
            const int bus=full_bus[u];
            if constexpr (MultiBus) {
                if(u>=2) {
                    const float* groups=u==2?drum_groups_808:drum_groups_909;
                    const int first=u==2?4:9;
                    // Full Mix means the complete channel when explicitly active.
                    // Otherwise remove active dry group sources BEFORE nonlinear FX.
                    float residual=0;
                    const bool any_stem_active = (mask & (0xFu << first)) != 0;
                    for(int g=0;g<4;++g) {
                        channel_bus_l[first+g]=groups[g]*dry_gain_l[u];
                        channel_bus_r[first+g]=groups[g]*dry_gain_r[u];
                        if(!(mask&(1u<<(first+g))))residual+=groups[g];
                    }
                    if(!(mask&(1u<<bus)) && (any_stem_active || u != 3 || !engine->linn_drums.active()))left=right=residual;
                }
            }
            const float effective[3]{engine->dist_enabled&&unit.dist_on?fx.target[0]:0,
                engine->pcf_enabled&&unit.pcf_on?fx.target[1]:0,
                engine->comp_enabled&&unit.comp_on?fx.target[2]:0};
            for(int i=0;i<3;++i) {
                if(engine->sample_clock==0)fx.wet[i]=effective[i];
                else fx.wet[i]+=(effective[i]-fx.wet[i])*engine->trim_smoothing;
                if(std::abs(effective[i]-fx.wet[i])<1e-6f)fx.wet[i]=effective[i];
            }
            if (fx.wet[0] > 0.0f || effective[0] > 0.0f) {
                float wet_l=left,wet_r=right;
                fx.distortion.process(wet_l,wet_r,true,engine->dist_amount,engine->dist_shape,engine->distortion);
                left+=(wet_l-left)*fx.wet[0];right+=(wet_r-right)*fx.wet[0];
            } else {
                fx.distortion.reset();
            }
            // Preserve original distortion-before-preamp, PCF/COMP-after-pan positions.
            const float pan=unit.pan;
            left*=.35f*std::min(1.f,2*(1-pan));right*=.35f*std::min(1.f,2*pan);
            fx.left.set_smoothing(pcf_slew);
            fx.right.set_smoothing(pcf_slew);
            if (fx.wet[1] > 0.0f || effective[1] > 0.0f) {
                float wet_l=left,wet_r=right;
                if (left == right && fx.left.state_equals(fx.right)) {
                    wet_l = wet_r = fx.left.process(left, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
                    fx.right = fx.left;
                } else {
                    wet_l = fx.left.process(left, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
                    wet_r = fx.right.process(right, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
                }
                left+=(wet_l-left)*fx.wet[1];right+=(wet_r-right)*fx.wet[1];
            } else {
                // Drain silently when bypassed so resonant energy never accumulates
                // or replays when PCF is re-enabled on this channel.
                if (fx.left.state_equals(fx.right)) {
                    fx.left.process(0.0f, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
                    fx.right = fx.left;
                } else {
                    fx.left.process(0.0f, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
                    fx.right.process(0.0f, current_pcf_cutoff, current_pcf_q, current_pcf_bp, current_pcf_maximum);
                }
            }
            if (fx.wet[2] > 0.0f || effective[2] > 0.0f) {
                float wet_l=left,wet_r=right;
                fx.compressor.process(wet_l,wet_r,engine->comp_thres,engine->comp_ratio);
                left+=(wet_l-left)*fx.wet[2];right+=(wet_r-right)*fx.wet[2];
            } else {
                fx.compressor.reset();
            }
            const float engine_trim=u<2?engine->engine_trim_gain[std::clamp(engine->synth[u].mode,0,5)]:1.f;
            const float fader=unit.trim_gain*engine_trim*unit.volume_gain*(unit.mix_on?1.f:0.f);
            left*=fader;right*=fader;
            if constexpr (MultiBus) {
                channel_bus_l[bus]=left;channel_bus_r[bus]=right;
            }
            if(!(mask&(1u<<bus))) {channel_mix_l+=left;channel_mix_r+=right;}
            send_l+=left*unit.delay_send_gain;send_r+=right*unit.delay_send_gain;
        }
        if(engine->delay_enabled) {
            float dl=0,dr=0;
            engine->channel_delay.process(send_l,send_r,dl,dr,engine->delay_steps,engine->delay_is_triplet,
                engine->delay_feedback,engine->delay_pan,engine->bpm);
            channel_mix_l+=dl;channel_mix_r+=dr;
        }
        const float master_target=engine->comp_enabled&&engine->master_comp_on?1.f:0.f;
        if(engine->sample_clock==0)engine->channel_master_wet=master_target;
        else engine->channel_master_wet+=(master_target-engine->channel_master_wet)*engine->trim_smoothing;
        if (std::abs(master_target - engine->channel_master_wet) < 1e-6f) engine->channel_master_wet = master_target;
        if (engine->channel_master_wet > 0.0f || master_target > 0.0f) {
            float wet_l=channel_mix_l,wet_r=channel_mix_r;
            engine->channel_master_compressor.process(wet_l,wet_r,engine->comp_thres,engine->comp_ratio);
            channel_mix_l+=(wet_l-channel_mix_l)*engine->channel_master_wet;
            channel_mix_r+=(wet_r-channel_mix_r)*engine->channel_master_wet;
        } else {
            engine->channel_master_compressor.reset();
        }
        const float blend=engine->mixer_topology;
        if(blend==1) {
            mix_l=channel_mix_l;mix_r=channel_mix_r;
            if constexpr (MultiBus) {
                for(int b=1;b<REDBIRD_AU_BUS_COUNT;++b) {
                    out_bus_l[b]=channel_bus_l[b];out_bus_r[b]=channel_bus_r[b];
                }
            }
        } else {
            mix_l+=(channel_mix_l-mix_l)*blend;mix_r+=(channel_mix_r-mix_r)*blend;
            if constexpr (MultiBus) {
                for(int b=1;b<REDBIRD_AU_BUS_COUNT;++b) {
                    out_bus_l[b]+=(channel_bus_l[b]-out_bus_l[b])*blend;
                    out_bus_r[b]+=(channel_bus_r[b]-out_bus_r[b])*blend;
                }
            }
        }
    }

    float master = engine->master_gain;
    float out_sample_l = mix_l * master;
    float out_sample_r = mix_r * master;

    out_bus_l[0] = out_sample_l; out_bus_r[0] = out_sample_r;
    engine->peak_protection.process(out_bus_l, out_bus_r);
    float final_l = redbird::fast_tanh(out_bus_l[0] * 0.9f);
    float final_r = redbird::fast_tanh(out_bus_r[0] * 0.9f);
    constexpr float ceiling = 0.8912509f;
    const float peak = std::max(std::abs(final_l), std::abs(final_r));
    const float required = peak > ceiling ? (ceiling - 1.1920929e-7f) / peak : 1.0f;
    engine->output_gain = required < engine->output_gain ? required :
        std::min(required, 1.0f - engine->output_release * (1.0f - engine->output_gain));
    final_l *= engine->output_gain;
    final_r *= engine->output_gain;

    out_bus_l[0] = final_l;
    out_bus_r[0] = final_r;

    float al = std::abs(final_l);
    float ar = std::abs(final_r);
    if (al > engine->peak_left) engine->peak_left = al;
    if (ar > engine->peak_right) engine->peak_right = ar;
    engine->sample_clock++;
}

template<bool Capture>
static inline void process_sample(RedbirdNativeEngine* engine, float* out_left, float* out_right, float* scopeTap) {
    process_sample_multibus<Capture, false>(engine, out_left, out_right, scopeTap, 0);
}

extern "C" {
void redbird_engine_render_multibus(
    RedbirdNativeEngine* engine,
    int num_frames,
    float* const* out_left_busses,
    float* const* out_right_busses,
    uint32_t active_sub_bus_mask
) {
    if (!engine || num_frames <= 0 || !out_left_busses || !out_right_busses) return;
    if (active_sub_bus_mask == 0 && out_left_busses[0] && out_right_busses[0]) {
        bool any_sub_bus = false;
        for (int b = 1; b < REDBIRD_AU_BUS_COUNT; ++b) {
            if (out_left_busses[b] || out_right_busses[b]) { any_sub_bus = true; break; }
        }
        if (!any_sub_bus) {
            redbird_engine_render(engine, num_frames, out_left_busses[0], out_right_busses[0]);
            return;
        }
    }
    for (auto& scope : engine->scope) scope.beginBlock();
    if (!engine->scope[0].enabled() && !engine->scope[1].enabled()) {
        float bl[REDBIRD_AU_BUS_COUNT]{};
        float br[REDBIRD_AU_BUS_COUNT]{};
        for (int frame = 0; frame < num_frames; ++frame) {
            process_sample_multibus<false>(engine, bl, br, nullptr, active_sub_bus_mask);
            for (int b = 0; b < REDBIRD_AU_BUS_COUNT; ++b) {
                if (out_left_busses[b]) out_left_busses[b][frame] = bl[b];
                if (out_right_busses[b]) out_right_busses[b][frame] = br[b];
            }
        }
        return;
    }
    float scopeTap[2 * 128];
    float bl[REDBIRD_AU_BUS_COUNT]{};
    float br[REDBIRD_AU_BUS_COUNT]{};
    for (int offset = 0; offset < num_frames; offset += 128) {
        const int count = std::min(128, num_frames - offset);
        for (int frame = 0; frame < count; ++frame) {
            process_sample_multibus<true>(engine, bl, br, scopeTap + frame, active_sub_bus_mask);
            for (int b = 0; b < REDBIRD_AU_BUS_COUNT; ++b) {
                if (out_left_busses[b]) out_left_busses[b][offset + frame] = bl[b];
                if (out_right_busses[b]) out_right_busses[b][offset + frame] = br[b];
            }
        }
        for (int unit = 0; unit < 2; ++unit) {
            engine->scope[unit].pushSamples(scopeTap + unit * 128, count);
        }
    }
}
} // extern "C"

extern "C" {
int32_t redbird_control_bass_transpose(int code) {
    return redbird::original_controls::tb303Transpose[std::clamp(code,0,127) >> 2];
}
uint16_t redbird_control_pitch_step(int unit,int code) {
    const int c=std::clamp(code,0,127);
    return unit==2 ? redbird::original_controls::pitch808[c] : unit==3 ? redbird::original_controls::pitch909[c] : 256;
}
float redbird_control_level_gain(float normalized) { return redbird::level_gain(normalized); }
float redbird_control_mixer_gain(float normalized) { return redbird::mixer_gain(normalized); }
float redbird_control_drum_step_gain(int unit,int step,bool accent,float accent_level,bool flam_repeat) {
    if((unit!=2 && unit!=3) || step<1 || step>3 || (flam_repeat && (unit!=3 || step!=3)))return 0;
    // Original 808 step dispatcher and 909 low/high/flam branches. Accent uses
    // the 7-bit code divided by 32, independently of the squared instrument Level.
    const float accent_gain=accent ? 1.0f+redbird::control_code(accent_level)/32.0f : 1.0f;
    const float hit_gain=unit==2 ? 1.0f : flam_repeat ? 1.5f : step==2 ? 2.0f : 0.8f;
    return hit_gain*accent_gain;
}

uint8_t redbird_pcf_period(int pattern) {
    return pattern >= 0 && pattern < 55 ? redbird::original_pcf::periods[pattern] : 0;
}
uint8_t redbird_pcf_grid(int pattern) { return pattern >= 0 && pattern < 55 ? redbird::original_pcf::grids[pattern] : 0; }
uint8_t redbird_pcf_cell(int pattern, int step) {
    return step >= 0 ? redbird::PCFTableData::get_cell(pattern, step) : 0;
}

void redbird_engine_get_peaks(RedbirdNativeEngine* engine, float* out_peak_l, float* out_peak_r) {
    if (!engine) return;
    if (out_peak_l) *out_peak_l = engine->peak_left;
    if (out_peak_r) *out_peak_r = engine->peak_right;
}

int redbird_linn_chip_count(void) {
    return static_cast<int>(kd::chipLibrary().size());
}

bool redbird_linn_chip_info(int index, const char** id, const char** name, const char** line2,
                            int* group, int* kitIndex, uint32_t* fitsMask) {
    const auto& lib = kd::chipLibrary();
    if (index < 0 || index >= static_cast<int>(lib.size())) return false;
    const auto& c = lib[static_cast<size_t>(index)];
    if (id) *id = c.id.c_str();
    if (name) *name = c.name.c_str();
    if (line2) *line2 = c.line2.c_str();
    if (group) *group = kd::chipGroup(c);
    if (kitIndex) *kitIndex = c.kit;
    if (fitsMask) *fitsMask = c.fits;
    return true;
}

int redbird_linn_chip_index_by_id(const char* id) {
    if (!id || !*id) return -1;
    return kd::chipIndexById(std::string(id));
}

int redbird_linn_kit_count(void) {
    return static_cast<int>(kd::kitLibrary().size());
}

bool redbird_linn_kit_info(int kitIndex, const char** id, const char** name, const char** tag, bool* isGenre) {
    const auto& kits = kd::kitLibrary();
    if (kitIndex < 0 || kitIndex >= static_cast<int>(kits.size())) return false;
    const auto& k = kits[static_cast<size_t>(kitIndex)];
    if (id) *id = k.id.c_str();
    if (name) *name = k.name.c_str();
    if (tag) *tag = k.tag.c_str();
    if (isGenre) *isGenre = k.genre;
    return true;
}

int redbird_linn_kit_chip_for_socket(int kitIndex, int socket) {
    return redbird::LinnDrumCatalogCache::kitChipForSocket(kitIndex, socket);
}

int redbird_linn_factory_chip_for_socket(int era, int socket) {
    return redbird::LinnDrumCatalogCache::factoryChipForSocket(era, socket);
}

uint32_t redbird_linn_socket_accept_mask(int socket) {
    return redbird::LinnDrumCatalogCache::socketAcceptMask(socket);
}

void redbird_linn_preburn_chip(int era, int socket, int chipIndex) {
    redbird::LinnDrumCatalogCache::shared().preburnChip(era, socket, chipIndex);
}

void redbird_linn_preburn_kit(int era, int kitIndex) {
    redbird::LinnDrumCatalogCache::shared().preburnKit(era, kitIndex);
}

} // extern "C"
