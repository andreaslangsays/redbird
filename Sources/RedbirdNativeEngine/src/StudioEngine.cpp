#include "RedbirdStudioEngine.h"
#include "RedbirdNativeEngine.h"

#include "CustomPCF.h"
#include "NativePCF.h"
#include "OpenRB303Voice.h"
#include "ModernSynth.h"
#include "PeakProtection.h"
#include "SharedDSPBlocks.h"
#include "SynthCharacter.h"
#include "SynthScopeCapture.h"
#include "UnifiedDrumMachine.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <memory>

namespace redbird {

struct StudioMetronome {
    double sample_rate = 44100.0;
    bool active = false;
    double phase = 0.0;
    double inc = 0.0;
    float env = 0.0f;
    float decay = 0.995f;
    float gain = 0.28f;

    void prepare(double sr) {
        sample_rate = sr;
        decay = static_cast<float>(std::exp(-1.0 / std::max(1.0, sr * 0.018)));
        reset();
    }

    void reset() {
        active = false;
        phase = 0.0;
        env = 0.0f;
    }

    void trigger(bool downbeat) {
        active = true;
        phase = 0.0;
        env = 1.0f;
        const double hz = downbeat ? 1760.0 : 1174.66;
        inc = 6.283185307179586 * hz / sample_rate;
        gain = downbeat ? 0.34f : 0.24f;
    }

    inline float render() {
        if (!active) return 0.0f;
        const float out = static_cast<float>(std::sin(phase)) * env * gain;
        phase += inc;
        env *= decay;
        if (env < 1e-4f) {
            active = false;
            env = 0.0f;
        }
        return out;
    }
};

struct StudioTrackSlot {
    int kind = REDBIRD_STUDIO_TRACK_NONE;

    // Lazily allocated on configure_track (never in render)
    std::unique_ptr<OpenRB303Voice> bass;
    std::unique_ptr<ModernSynth> synth;
    std::unique_ptr<UnifiedDrumMachine> drums;

    // Synth state & smooth transition
    int synth_engine = 0; // 0=303, 1=Mini3, 2=Juno, 3=Supersaw, 4=FM2, 5=Wavetable
    float synth_last_l = 0.0f, synth_last_r = 0.0f;
    float synth_fade_from_l = 0.0f, synth_fade_from_r = 0.0f;
    float synth_transition = 0.0f;

    // Per-track synth character & filter controls
    float filter_slope_target = 1.0f; // 0 = 12 dB, 1 = 24 dB
    float filter_slope_mix = 1.0f;
    float resonance_scale_target = 1.0f;
    float resonance_scale = 1.0f;
    SynthCharacter character;
    SynthDrift drift;

    // Channel mixer & FX
    float volume = 0.80f;
    float volume_gain = mixer_gain(0.80f);
    float pan = 0.5f;
    bool muted = false;
    bool soloed = false;
    float delay_send = 0.0f;
    float delay_send_gain = 0.0f;

    bool dist_on = false;
    float dist_amount = 1.0f;
    bool pcf_on = false;
    float pcf_amount = 1.0f;
    bool comp_on = false;
    float comp_amount = 1.0f;

    WarmDistortion distortion;
    PatternFilter pcf_l, pcf_r;
    StereoCompressor compressor;

    // Per-track peak telemetry
    float peak_l = 0.0f;
    float peak_r = 0.0f;

    void prepare_fx(double sr, PCFCoefficients& pcf_coeffs, int slot_index) {
        distortion.prepare(sr);
        pcf_l.prepare(sr, pcf_coeffs);
        pcf_r.prepare(sr, pcf_coeffs);
        compressor.init(sr);
        drift.seed = 0x9E3779B9u + static_cast<uint32_t>(slot_index) * 0x85EBCA6Bu;
        drift.interval = std::max(1u, static_cast<uint32_t>(sr * 0.075));
        drift.smoothing = static_cast<float>(1.0 - std::exp(-1.0 / (sr * 0.025)));
        // Pre-allocate DSP engines during engine creation so configure_track is 100% allocation-free
        // and host sample staging works at any time regardless of render thread ordering.
        bass = std::make_unique<OpenRB303Voice>();
        bass->init(sr);
        synth = std::make_unique<ModernSynth>();
        synth->init(sr);
        synth->pool.next_token = static_cast<uint64_t>(slot_index + 1);
        synth->pool.token_stride = static_cast<uint64_t>(REDBIRD_STUDIO_MAX_TRACKS);
        drums = std::make_unique<UnifiedDrumMachine>();
        drums->prepare(sr);
    }

    void reset_dsp() {
        if (bass) bass->reset();
        if (synth) synth->reset();
        if (drums) drums->reset();
        distortion.reset();
        pcf_l.reset();
        pcf_r.reset();
        compressor.reset();
        synth_last_l = synth_last_r = 0.0f;
        synth_fade_from_l = synth_fade_from_r = 0.0f;
        synth_transition = 0.0f;
        peak_l = peak_r = 0.0f;
    }

    void configure(int new_kind, double /*sr*/, int /*slot_index*/) {
        if (kind != new_kind) {
            kind = new_kind;
            reset_dsp();
        }
    }
};

} // namespace redbird

struct RedbirdStudioEngine {
    double sample_rate = 44100.0;
    int max_frames = 512;
    uint64_t sample_clock = 0;
    float synth_transition_coeff = 0.99f;
    float control_smoothing = 0.004525f;

    std::array<redbird::StudioTrackSlot, REDBIRD_STUDIO_MAX_TRACKS> tracks{};

    // Shared Master Effects
    redbird::DistortionTable distortion_table;
    redbird::PCFCoefficients pcf_coefficients;
    redbird::NativePCFEnvelope pcf_envelope;
    redbird::CustomPCF custom_pcf;
    redbird::TempoDelay delay;
    redbird::WarmDistortion master_distortion;
    redbird::PatternFilter master_pcf_l;
    redbird::PatternFilter master_pcf_r;
    redbird::StereoCompressor master_compressor;
    redbird::PeakProtection peak_protection;
    redbird::StudioMetronome metronome;

    // Master parameters
    float master_volume = 0.82f;
    float master_gain = 2.0f * redbird::mixer_gain(0.82f);
    bool master_dist_on = true;
    bool master_pcf_on = true;
    bool master_comp_on = false;
    double bpm = 124.0;
    float shuffle = 0.0f;

    // Global FX settings
    bool pcf_enabled = false;
    int pcf_pattern = 0;
    bool pcf_is_bp = false;
    float pcf_freq = 0.5f;
    float pcf_q = 0.5f;
    float pcf_amt = 0.5f;
    float pcf_dec = 0.5f;

    bool dist_enabled = false;
    float dist_amount = 0.5f;
    float dist_shape = 0.5f;

    bool delay_enabled = false;
    int delay_steps = 3;
    bool delay_is_triplet = false;
    float delay_feedback = 0.4f;
    float delay_pan = 0.5f;

    bool comp_enabled = false;
    float comp_ratio = 0.5f;
    float comp_thres = 0.5f;

    // Telemetry & Scope
    float peak_left = 0.0f;
    float peak_right = 0.0f;
    std::atomic<int> scope_track{-1};
    redbird::SynthScopeCapture scope;
};

static inline bool valid_track(const RedbirdStudioEngine* engine, int slot) {
    return engine != nullptr && slot >= 0 && slot < REDBIRD_STUDIO_MAX_TRACKS;
}

extern "C" {

RedbirdStudioEngine* redbird_studio_create(double sample_rate, int max_frames) {
    if (!std::isfinite(sample_rate) || sample_rate < 22050.0 || sample_rate > 192000.0 || max_frames <= 0) {
        return nullptr;
    }
    auto* engine = new RedbirdStudioEngine();
    engine->sample_rate = sample_rate;
    engine->max_frames = max_frames;
    engine->control_smoothing = static_cast<float>(1.0 - std::exp(-1.0 / (sample_rate * 0.005)));
    engine->synth_transition_coeff = static_cast<float>(std::exp(-1.0 / (sample_rate * 0.003)));

    engine->pcf_coefficients.prepare(sample_rate);
    engine->pcf_envelope.prepare(sample_rate);
    engine->delay.init(sample_rate);
    engine->master_distortion.prepare(sample_rate);
    engine->master_pcf_l.prepare(sample_rate, engine->pcf_coefficients);
    engine->master_pcf_r.prepare(sample_rate, engine->pcf_coefficients);
    engine->master_compressor.init(sample_rate);
    engine->peak_protection.prepare(sample_rate);
    engine->metronome.prepare(sample_rate);
    engine->scope.prepare(sample_rate);

    for (int i = 0; i < REDBIRD_STUDIO_MAX_TRACKS; ++i) {
        engine->tracks[i].prepare_fx(sample_rate, engine->pcf_coefficients, i);
    }
    return engine;
}

void redbird_studio_destroy(RedbirdStudioEngine* engine) {
    delete engine;
}

void redbird_studio_reset(RedbirdStudioEngine* engine) {
    if (!engine) return;
    engine->sample_clock = 0;
    engine->pcf_envelope.reset();
    engine->custom_pcf.reset_clock();
    engine->delay.reset();
    engine->master_distortion.reset();
    engine->master_pcf_l.reset();
    engine->master_pcf_r.reset();
    engine->master_compressor.reset();
    engine->peak_protection.reset();
    engine->metronome.reset();
    engine->scope.reset();
    engine->peak_left = engine->peak_right = 0.0f;
    for (auto& t : engine->tracks) {
        t.reset_dsp();
    }
}

bool redbird_studio_configure_track(RedbirdStudioEngine* engine, int track_slot, int track_kind) {
    if (!valid_track(engine, track_slot)) return false;
    if (track_kind < REDBIRD_STUDIO_TRACK_NONE || track_kind > REDBIRD_STUDIO_TRACK_DRUMS) return false;
    engine->tracks[track_slot].configure(track_kind, engine->sample_rate, track_slot);
    return true;
}

void redbird_studio_clear_all_tracks(RedbirdStudioEngine* engine) {
    if (!engine) return;
    for (int i = 0; i < REDBIRD_STUDIO_MAX_TRACKS; ++i) {
        engine->tracks[i].configure(REDBIRD_STUDIO_TRACK_NONE, engine->sample_rate, i);
    }
}

void redbird_studio_set_track_param(RedbirdStudioEngine* engine, int track_slot, int param_id, float value) {
    if (!valid_track(engine, track_slot) || !std::isfinite(value)) return;
    auto& t = engine->tracks[track_slot];
    const float u = std::clamp(value, 0.0f, 1.0f);

    switch (param_id) {
        case RB_STUDIO_PARAM_ENGINE: {
            const int next = std::clamp(static_cast<int>(std::lround(value)), 0, 5);
            if (next != t.synth_engine) {
                t.synth_fade_from_l = t.synth_last_l;
                t.synth_fade_from_r = t.synth_last_r;
                t.synth_transition = 1.0f;
                if (t.bass) t.bass->reset();
                if (t.synth) t.synth->reset();
                t.synth_engine = next;
                if (t.synth) t.synth->mode = next;
            }
            break;
        }
        case RB_STUDIO_PARAM_WAVEFORM:
            if (t.bass) t.bass->param_waveform = value >= 0.5f ? 1 : 0;
            if (t.synth) t.synth->waveform = value >= 0.5f ? 1 : 0;
            break;
        case RB_STUDIO_PARAM_TUNE:
            if (t.bass) t.bass->param_tune = u;
            if (t.synth) t.synth->set_common(0, u);
            break;
        case RB_STUDIO_PARAM_CUTOFF:
            if (t.bass) t.bass->param_cutoff = u;
            if (t.synth) t.synth->set_common(1, u);
            break;
        case RB_STUDIO_PARAM_RESONANCE:
            if (t.bass) t.bass->param_resonance = u;
            if (t.synth) t.synth->set_common(2, u);
            break;
        case RB_STUDIO_PARAM_ENV_MOD:
            if (t.bass) t.bass->param_env_mod = u;
            if (t.synth) t.synth->set_common(3, u);
            break;
        case RB_STUDIO_PARAM_DECAY:
            if (t.bass) t.bass->param_decay = u;
            if (t.synth) t.synth->set_common(4, u);
            break;
        case RB_STUDIO_PARAM_ACCENT:
            if (t.bass) t.bass->param_accent = u;
            if (t.synth) t.synth->set_common(5, u);
            break;
        case RB_STUDIO_PARAM_ATTACK:
            if (t.synth) t.synth->set_extra(0, u);
            break;
        case RB_STUDIO_PARAM_RELEASE:
            if (t.synth) t.synth->set_extra(1, u);
            break;
        case RB_STUDIO_PARAM_SUSTAIN:
            if (t.synth) t.synth->set_extra(2, u);
            break;
        case RB_STUDIO_PARAM_SHAPE:
            if (t.synth) t.synth->set_extra(3, u);
            break;
        case RB_STUDIO_PARAM_SPREAD:
            if (t.synth) t.synth->set_extra(4, u);
            break;
        case RB_STUDIO_PARAM_MOTION:
            if (t.synth) t.synth->set_extra(5, u);
            break;
        case RB_STUDIO_PARAM_FILTER_SLOPE:
            t.filter_slope_target = (value < 18.0f) ? 0.0f : 1.0f;
            break;
        case RB_STUDIO_PARAM_RESO_SCALE:
            t.resonance_scale_target = std::clamp(value, 0.0f, 1.5f);
            break;
        case RB_STUDIO_PARAM_WAVE_SKEW:
            t.character.shape = std::clamp(value, -1.0f, 1.0f);
            break;
        case RB_STUDIO_PARAM_ANALOG_DRIFT:
            t.character.drift = u;
            break;
        case RB_STUDIO_PARAM_FILTER_AFTER_VCA:
            t.character.filter_after_vca = (value >= 0.5f) ? 1.0f : 0.0f;
            break;
        case RB_STUDIO_PARAM_LFO_RATE:
            t.character.lfo_rate = std::clamp(value, 0.25f, 4.0f);
            break;
        case RB_STUDIO_PARAM_DRUM_ACCENT_DEPTH:
            if (t.drums) t.drums->global_accent_depth = u;
            break;
        case RB_STUDIO_PARAM_DRUM_FLAM_TIME:
            if (t.drums) t.drums->flam_time = u;
            break;
        case RB_STUDIO_PARAM_VOLUME:
            t.volume = u;
            t.volume_gain = redbird::mixer_gain(u);
            break;
        case RB_STUDIO_PARAM_PAN:
            t.pan = u;
            break;
        case RB_STUDIO_PARAM_MUTED:
            t.muted = (value >= 0.5f);
            break;
        case RB_STUDIO_PARAM_SOLOED:
            t.soloed = (value >= 0.5f);
            break;
        case RB_STUDIO_PARAM_DELAY_SEND:
            t.delay_send = u;
            t.delay_send_gain = redbird::mixer_gain(u);
            break;
        case RB_STUDIO_PARAM_DIST_ON:
            t.dist_on = (value >= 0.5f);
            break;
        case RB_STUDIO_PARAM_DIST_AMOUNT:
            t.dist_amount = u;
            break;
        case RB_STUDIO_PARAM_PCF_ON:
            t.pcf_on = (value >= 0.5f);
            break;
        case RB_STUDIO_PARAM_PCF_AMOUNT:
            t.pcf_amount = u;
            break;
        case RB_STUDIO_PARAM_COMP_ON:
            t.comp_on = (value >= 0.5f);
            break;
        case RB_STUDIO_PARAM_COMP_AMOUNT:
            t.comp_amount = u;
            break;
        default:
            break;
    }
}

float redbird_studio_get_track_param(const RedbirdStudioEngine* engine, int track_slot, int param_id) {
    if (!valid_track(engine, track_slot)) return 0.0f;
    const auto& t = engine->tracks[track_slot];
    switch (param_id) {
        case RB_STUDIO_PARAM_ENGINE: return static_cast<float>(t.synth_engine);
        case RB_STUDIO_PARAM_WAVEFORM: return t.bass ? static_cast<float>(t.bass->param_waveform) : 0.0f;
        case RB_STUDIO_PARAM_TUNE: return t.bass ? t.bass->param_tune : 0.5f;
        case RB_STUDIO_PARAM_CUTOFF: return t.bass ? t.bass->param_cutoff : 0.5f;
        case RB_STUDIO_PARAM_RESONANCE: return t.bass ? t.bass->param_resonance : 0.5f;
        case RB_STUDIO_PARAM_ENV_MOD: return t.bass ? t.bass->param_env_mod : 0.5f;
        case RB_STUDIO_PARAM_DECAY: return t.bass ? t.bass->param_decay : 0.5f;
        case RB_STUDIO_PARAM_ACCENT: return t.bass ? t.bass->param_accent : 0.5f;
        case RB_STUDIO_PARAM_ATTACK: return t.synth ? t.synth->get_extra(0) : 0.01f;
        case RB_STUDIO_PARAM_RELEASE: return t.synth ? t.synth->get_extra(1) : 0.2f;
        case RB_STUDIO_PARAM_SUSTAIN: return t.synth ? t.synth->get_extra(2) : 0.75f;
        case RB_STUDIO_PARAM_SHAPE: return t.synth ? t.synth->get_extra(3) : 0.5f;
        case RB_STUDIO_PARAM_SPREAD: return t.synth ? t.synth->get_extra(4) : 0.35f;
        case RB_STUDIO_PARAM_MOTION: return t.synth ? t.synth->get_extra(5) : 0.3f;
        case RB_STUDIO_PARAM_FILTER_SLOPE: return t.filter_slope_target < 0.5f ? 12.0f : 24.0f;
        case RB_STUDIO_PARAM_RESO_SCALE: return t.resonance_scale_target;
        case RB_STUDIO_PARAM_WAVE_SKEW: return t.character.shape;
        case RB_STUDIO_PARAM_ANALOG_DRIFT: return t.character.drift;
        case RB_STUDIO_PARAM_FILTER_AFTER_VCA: return t.character.filter_after_vca;
        case RB_STUDIO_PARAM_LFO_RATE: return t.character.lfo_rate;
        case RB_STUDIO_PARAM_DRUM_ACCENT_DEPTH: return t.drums ? t.drums->global_accent_depth : 0.65f;
        case RB_STUDIO_PARAM_DRUM_FLAM_TIME: return t.drums ? t.drums->flam_time : 0.40f;
        case RB_STUDIO_PARAM_VOLUME: return t.volume;
        case RB_STUDIO_PARAM_PAN: return t.pan;
        case RB_STUDIO_PARAM_MUTED: return t.muted ? 1.0f : 0.0f;
        case RB_STUDIO_PARAM_SOLOED: return t.soloed ? 1.0f : 0.0f;
        case RB_STUDIO_PARAM_DELAY_SEND: return t.delay_send;
        case RB_STUDIO_PARAM_DIST_ON: return t.dist_on ? 1.0f : 0.0f;
        case RB_STUDIO_PARAM_DIST_AMOUNT: return t.dist_amount;
        case RB_STUDIO_PARAM_PCF_ON: return t.pcf_on ? 1.0f : 0.0f;
        case RB_STUDIO_PARAM_PCF_AMOUNT: return t.pcf_amount;
        case RB_STUDIO_PARAM_COMP_ON: return t.comp_on ? 1.0f : 0.0f;
        case RB_STUDIO_PARAM_COMP_AMOUNT: return t.comp_amount;
        default: return 0.0f;
    }
}

void redbird_studio_set_drum_pad_param(RedbirdStudioEngine* engine, int track_slot, int pad, int param_id, float value) {
    if (!valid_track(engine, track_slot) || pad < 0 || pad >= REDBIRD_STUDIO_MAX_PADS || !std::isfinite(value)) return;
    auto* drums = engine->tracks[track_slot].drums.get();
    if (!drums) return;
    auto& p = drums->pads[pad];
    const float u = std::clamp(value, 0.0f, 1.0f);
    switch (param_id) {
        case RB_STUDIO_PAD_SOURCE_MODE: p.source_mode = (value >= 0.5f) ? 1 : 0; break;
        case RB_STUDIO_PAD_LEVEL: p.level = u; break;
        case RB_STUDIO_PAD_PAN: p.pan = u; break;
        case RB_STUDIO_PAD_TUNE_SEMITONES: p.tune_semitones = std::clamp(value, -24.0f, 24.0f); break;
        case RB_STUDIO_PAD_ATTACK: p.attack = u; break;
        case RB_STUDIO_PAD_DECAY: p.decay = u; break;
        case RB_STUDIO_PAD_FILTER_MODE: p.filter_mode = std::clamp(static_cast<int>(std::lround(value)), 0, 3); break;
        case RB_STUDIO_PAD_FILTER_CUTOFF: p.filter_cutoff = u; break;
        case RB_STUDIO_PAD_FILTER_RESONANCE: p.filter_res = u; break;
        case RB_STUDIO_PAD_DRIVE: p.drive = u; break;
        case RB_STUDIO_PAD_SNAPPY: p.snappy = u; break;
        case RB_STUDIO_PAD_ACCENT_AMOUNT: p.accent_amount = u; break;
        case RB_STUDIO_PAD_DELAY_SEND: p.delay_send = u; break;
        case RB_STUDIO_PAD_CHOKE_GROUP: p.choke_group = std::clamp(static_cast<int>(std::lround(value)), 0, 4); break;
        case RB_STUDIO_PAD_MUTED: p.muted = (value >= 0.5f); break;
        case RB_STUDIO_PAD_SOLOED: p.soloed = (value >= 0.5f); break;
        default: break;
    }
}

float redbird_studio_get_drum_pad_param(const RedbirdStudioEngine* engine, int track_slot, int pad, int param_id) {
    if (!valid_track(engine, track_slot) || pad < 0 || pad >= REDBIRD_STUDIO_MAX_PADS) return 0.0f;
    const auto* drums = engine->tracks[track_slot].drums.get();
    if (!drums) return 0.0f;
    const auto& p = drums->pads[pad];
    switch (param_id) {
        case RB_STUDIO_PAD_SOURCE_MODE: return static_cast<float>(p.source_mode);
        case RB_STUDIO_PAD_LEVEL: return p.level;
        case RB_STUDIO_PAD_PAN: return p.pan;
        case RB_STUDIO_PAD_TUNE_SEMITONES: return p.tune_semitones;
        case RB_STUDIO_PAD_ATTACK: return p.attack;
        case RB_STUDIO_PAD_DECAY: return p.decay;
        case RB_STUDIO_PAD_FILTER_MODE: return static_cast<float>(p.filter_mode);
        case RB_STUDIO_PAD_FILTER_CUTOFF: return p.filter_cutoff;
        case RB_STUDIO_PAD_FILTER_RESONANCE: return p.filter_res;
        case RB_STUDIO_PAD_DRIVE: return p.drive;
        case RB_STUDIO_PAD_SNAPPY: return p.snappy;
        case RB_STUDIO_PAD_ACCENT_AMOUNT: return p.accent_amount;
        case RB_STUDIO_PAD_DELAY_SEND: return p.delay_send;
        case RB_STUDIO_PAD_CHOKE_GROUP: return static_cast<float>(p.choke_group);
        case RB_STUDIO_PAD_MUTED: return p.muted ? 1.0f : 0.0f;
        case RB_STUDIO_PAD_SOLOED: return p.soloed ? 1.0f : 0.0f;
        default: return 0.0f;
    }
}

void redbird_studio_set_master_param(RedbirdStudioEngine* engine, int param_id, float value) {
    if (!engine || !std::isfinite(value)) return;
    const float u = std::clamp(value, 0.0f, 1.0f);
    switch (param_id) {
        case RB_STUDIO_MASTER_VOLUME:
            engine->master_volume = u;
            engine->master_gain = 2.0f * redbird::mixer_gain(u);
            break;
        case RB_STUDIO_MASTER_COMP_ON: engine->master_comp_on = (value >= 0.5f); break;
        case RB_STUDIO_MASTER_PEAK_PROTECTION: engine->peak_protection.set_strength(u); break;
        case RB_STUDIO_MASTER_BPM: engine->bpm = std::clamp(static_cast<double>(value), 20.0, 240.0); break;
        case RB_STUDIO_MASTER_SHUFFLE: engine->shuffle = u; break;
        case RB_STUDIO_MASTER_PCF_ENABLED: engine->pcf_enabled = (value >= 0.5f); break;
        case RB_STUDIO_MASTER_PCF_PATTERN: engine->pcf_pattern = std::clamp(static_cast<int>(std::lround(value)), 0, 54); break;
        case RB_STUDIO_MASTER_PCF_IS_BP: engine->pcf_is_bp = (value >= 0.5f); break;
        case RB_STUDIO_MASTER_PCF_FREQ: engine->pcf_freq = u; break;
        case RB_STUDIO_MASTER_PCF_Q: engine->pcf_q = u; break;
        case RB_STUDIO_MASTER_PCF_AMT: engine->pcf_amt = u; break;
        case RB_STUDIO_MASTER_PCF_DEC: engine->pcf_dec = u; break;
        case RB_STUDIO_MASTER_PCF_MODE: engine->custom_pcf.enabled = (value >= 0.5f); break;
        case RB_STUDIO_MASTER_CUSTOM_PCF_FREQ: engine->custom_pcf.frequency = u; break;
        case RB_STUDIO_MASTER_CUSTOM_PCF_Q: engine->custom_pcf.resonance = u; break;
        case RB_STUDIO_MASTER_CUSTOM_PCF_AMT: engine->custom_pcf.amount = u; break;
        case RB_STUDIO_MASTER_CUSTOM_PCF_SMOOTH: engine->custom_pcf.smoothing = u; break;
        case RB_STUDIO_MASTER_CUSTOM_PCF_MAX_OPEN: engine->custom_pcf.maximum_opening = u; break;
        case RB_STUDIO_MASTER_CUSTOM_PCF_MAX_Q: engine->custom_pcf.maximum_resonance = u; break;
        case RB_STUDIO_MASTER_CUSTOM_PCF_BP: engine->custom_pcf.bandpass = (value >= 0.5f); break;
        case RB_STUDIO_MASTER_DIST_ENABLED: engine->dist_enabled = (value >= 0.5f); break;
        case RB_STUDIO_MASTER_DIST_AMOUNT: engine->dist_amount = u; break;
        case RB_STUDIO_MASTER_DIST_SHAPE: engine->dist_shape = u; break;
        case RB_STUDIO_MASTER_DELAY_ENABLED: engine->delay_enabled = (value >= 0.5f); break;
        case RB_STUDIO_MASTER_DELAY_STEPS: engine->delay_steps = std::clamp(static_cast<int>(std::lround(value)), 1, 16); break;
        case RB_STUDIO_MASTER_DELAY_TRIPLET: engine->delay_is_triplet = (value >= 0.5f); break;
        case RB_STUDIO_MASTER_DELAY_FEEDBACK: engine->delay_feedback = u; break;
        case RB_STUDIO_MASTER_DELAY_PAN: engine->delay_pan = u; break;
        case RB_STUDIO_MASTER_COMP_ENABLED: engine->comp_enabled = (value >= 0.5f); break;
        case RB_STUDIO_MASTER_COMP_RATIO: engine->comp_ratio = u; break;
        case RB_STUDIO_MASTER_COMP_THRESHOLD: engine->comp_thres = u; break;
        case RB_STUDIO_MASTER_PCF_MASTER_ON: engine->master_pcf_on = (value >= 0.5f); break;
        case RB_STUDIO_MASTER_DIST_MASTER_ON: engine->master_dist_on = (value >= 0.5f); break;
        default: break;
    }
}

float redbird_studio_get_master_param(const RedbirdStudioEngine* engine, int param_id) {
    if (!engine) return 0.0f;
    switch (param_id) {
        case RB_STUDIO_MASTER_VOLUME: return engine->master_volume;
        case RB_STUDIO_MASTER_COMP_ON: return engine->master_comp_on ? 1.0f : 0.0f;
        case RB_STUDIO_MASTER_PEAK_PROTECTION: return engine->peak_protection.target_strength;
        case RB_STUDIO_MASTER_BPM: return static_cast<float>(engine->bpm);
        case RB_STUDIO_MASTER_SHUFFLE: return engine->shuffle;
        case RB_STUDIO_MASTER_PCF_ENABLED: return engine->pcf_enabled ? 1.0f : 0.0f;
        case RB_STUDIO_MASTER_PCF_PATTERN: return static_cast<float>(engine->pcf_pattern);
        case RB_STUDIO_MASTER_PCF_IS_BP: return engine->pcf_is_bp ? 1.0f : 0.0f;
        case RB_STUDIO_MASTER_PCF_FREQ: return engine->pcf_freq;
        case RB_STUDIO_MASTER_PCF_Q: return engine->pcf_q;
        case RB_STUDIO_MASTER_PCF_AMT: return engine->pcf_amt;
        case RB_STUDIO_MASTER_PCF_DEC: return engine->pcf_dec;
        case RB_STUDIO_MASTER_PCF_MODE: return engine->custom_pcf.enabled ? 1.0f : 0.0f;
        case RB_STUDIO_MASTER_CUSTOM_PCF_FREQ: return engine->custom_pcf.frequency;
        case RB_STUDIO_MASTER_CUSTOM_PCF_Q: return engine->custom_pcf.resonance;
        case RB_STUDIO_MASTER_CUSTOM_PCF_AMT: return engine->custom_pcf.amount;
        case RB_STUDIO_MASTER_CUSTOM_PCF_SMOOTH: return engine->custom_pcf.smoothing;
        case RB_STUDIO_MASTER_CUSTOM_PCF_MAX_OPEN: return engine->custom_pcf.maximum_opening;
        case RB_STUDIO_MASTER_CUSTOM_PCF_MAX_Q: return engine->custom_pcf.maximum_resonance;
        case RB_STUDIO_MASTER_CUSTOM_PCF_BP: return engine->custom_pcf.bandpass ? 1.0f : 0.0f;
        case RB_STUDIO_MASTER_DIST_ENABLED: return engine->dist_enabled ? 1.0f : 0.0f;
        case RB_STUDIO_MASTER_DIST_AMOUNT: return engine->dist_amount;
        case RB_STUDIO_MASTER_DIST_SHAPE: return engine->dist_shape;
        case RB_STUDIO_MASTER_DELAY_ENABLED: return engine->delay_enabled ? 1.0f : 0.0f;
        case RB_STUDIO_MASTER_DELAY_STEPS: return static_cast<float>(engine->delay_steps);
        case RB_STUDIO_MASTER_DELAY_TRIPLET: return engine->delay_is_triplet ? 1.0f : 0.0f;
        case RB_STUDIO_MASTER_DELAY_FEEDBACK: return engine->delay_feedback;
        case RB_STUDIO_MASTER_DELAY_PAN: return engine->delay_pan;
        case RB_STUDIO_MASTER_COMP_ENABLED: return engine->comp_enabled ? 1.0f : 0.0f;
        case RB_STUDIO_MASTER_COMP_RATIO: return engine->comp_ratio;
        case RB_STUDIO_MASTER_COMP_THRESHOLD: return engine->comp_thres;
        case RB_STUDIO_MASTER_PCF_MASTER_ON: return engine->master_pcf_on ? 1.0f : 0.0f;
        case RB_STUDIO_MASTER_DIST_MASTER_ON: return engine->master_dist_on ? 1.0f : 0.0f;
        default: return 0.0f;
    }
}

void redbird_studio_set_pcf_steps(RedbirdStudioEngine* engine, const float* steps, int length) {
    if (engine) engine->custom_pcf.set_steps(steps, length);
}

void redbird_studio_load_pad_sample(RedbirdStudioEngine* engine, int track_slot, int pad,
                                    const float* pcm, int num_samples, double source_sample_rate) {
    if (!valid_track(engine, track_slot)) return;
    if (auto* drums = engine->tracks[track_slot].drums.get()) {
        drums->stage_pad_sample(pad, pcm, num_samples, source_sample_rate);
    }
}

void redbird_studio_set_pad_linn_prom(RedbirdStudioEngine* engine, int track_slot, int pad,
                                      int era, int socket, int chip_index) {
    if (!valid_track(engine, track_slot)) return;
    if (auto* drums = engine->tracks[track_slot].drums.get()) {
        drums->set_pad_linn_prom(pad, era, socket, chip_index);
    }
}

void redbird_studio_reclaim_samples(RedbirdStudioEngine* engine) {
    if (!engine) return;
    for (auto& t : engine->tracks) {
        if (t.drums) t.drums->reclaim_retired_samples();
    }
}

uint64_t redbird_studio_note_on_synth(RedbirdStudioEngine* engine, int track_slot,
                                      uint8_t note, float velocity, bool accent, uint64_t legato_token) {
    if (!valid_track(engine, track_slot) || note > 127 || !std::isfinite(velocity) || velocity <= 0.0f) return 0;
    auto& t = engine->tracks[track_slot];
    if (t.kind != REDBIRD_STUDIO_TRACK_SYNTH) return 0;
    const float v = std::clamp(velocity, 0.0f, 1.0f);
    if (t.synth_engine == 0 && t.bass) {
        t.bass->note_on(note, v, accent, legato_token != 0);
        return static_cast<uint64_t>(note) + 1;
    }
    if (t.synth) {
        return t.synth->note_on_token(note, v, accent, legato_token);
    }
    return 0;
}

void redbird_studio_note_off_synth(RedbirdStudioEngine* engine, int track_slot, uint64_t token) {
    if (!valid_track(engine, track_slot) || token == 0) return;
    auto& t = engine->tracks[track_slot];
    if (t.kind != REDBIRD_STUDIO_TRACK_SYNTH) return;
    if (t.synth_engine == 0 && t.bass) {
        t.bass->note_off(static_cast<uint8_t>(token - 1));
    } else if (t.synth) {
        t.synth->note_off_token(token);
    }
}

void redbird_studio_trigger_bass(RedbirdStudioEngine* engine, int track_slot,
                                 uint8_t note, float velocity, bool accent, bool slide) {
    if (!valid_track(engine, track_slot) || note > 127 || !std::isfinite(velocity) || velocity <= 0.0f) return;
    auto& t = engine->tracks[track_slot];
    if (t.kind != REDBIRD_STUDIO_TRACK_SYNTH) return;
    const float v = std::clamp(velocity, 0.0f, 1.0f);
    if (t.synth_engine == 0 && t.bass) {
        t.bass->note_on(note, v, accent, slide);
    } else if (t.synth) {
        t.synth->note_on(note, v, accent, slide);
    }
}

void redbird_studio_note_off_bass(RedbirdStudioEngine* engine, int track_slot, uint8_t note) {
    if (!valid_track(engine, track_slot)) return;
    auto& t = engine->tracks[track_slot];
    if (t.kind != REDBIRD_STUDIO_TRACK_SYNTH) return;
    if (t.synth_engine == 0 && t.bass) {
        t.bass->note_off(note);
    } else if (t.synth) {
        t.synth->note_off(note);
    }
}

void redbird_studio_trigger_drum(RedbirdStudioEngine* engine, int track_slot, int pad,
                                 float velocity, bool accent, bool flam) {
    if (!valid_track(engine, track_slot)) return;
    auto& t = engine->tracks[track_slot];
    if (t.kind != REDBIRD_STUDIO_TRACK_DRUMS || !t.drums) return;
    t.drums->trigger(pad, velocity, accent, flam);
}

void redbird_studio_trigger_metronome(RedbirdStudioEngine* engine, bool accented_downbeat) {
    if (engine) engine->metronome.trigger(accented_downbeat);
}

void redbird_studio_all_notes_off_track(RedbirdStudioEngine* engine, int track_slot) {
    if (!valid_track(engine, track_slot)) return;
    auto& t = engine->tracks[track_slot];
    if (t.bass) t.bass->note_off(0);
    if (t.synth) {
        for (auto& voice : t.synth->pool.voices) voice.note_off();
    }
    if (t.drums) t.drums->reset();
}

void redbird_studio_all_notes_off(RedbirdStudioEngine* engine) {
    if (!engine) return;
    for (int i = 0; i < REDBIRD_STUDIO_MAX_TRACKS; ++i) {
        redbird_studio_all_notes_off_track(engine, i);
    }
}

void redbird_studio_render(RedbirdStudioEngine* engine, int num_frames, float* out_left, float* out_right) {
    if (!engine || !out_left || !out_right || num_frames <= 0) return;

    engine->scope.beginBlock();
    const int active_scope_track = engine->scope_track.load(std::memory_order_relaxed);

    // Check solo state once per render block
    bool any_solo = false;
    for (int i = 0; i < REDBIRD_STUDIO_MAX_TRACKS; ++i) {
        if (engine->tracks[i].kind != REDBIRD_STUDIO_TRACK_NONE && engine->tracks[i].soloed) {
            any_solo = true;
            break;
        }
    }

    const bool use_custom_pcf = engine->custom_pcf.enabled;

    for (int frame = 0; frame < num_frames; ++frame) {
        // Advance PCF clock
        float pcf_cutoff = engine->pcf_freq;
        float pcf_q = engine->pcf_q;
        bool pcf_bp = engine->pcf_is_bp;
        float pcf_max_open = 1.0f;

        if (engine->pcf_enabled) {
            if (use_custom_pcf) {
                engine->custom_pcf.advance(engine->bpm, engine->sample_rate);
                pcf_cutoff = engine->custom_pcf.cutoff();
                pcf_q = std::min(engine->custom_pcf.maximum_resonance, engine->custom_pcf.resonance);
                pcf_bp = engine->custom_pcf.bandpass;
                pcf_max_open = engine->custom_pcf.maximum_opening;
            } else {
                const int p = std::clamp(engine->pcf_pattern, 0, 54);
                pcf_cutoff = engine->pcf_envelope.advance(p, engine->bpm, engine->pcf_freq, engine->pcf_amt, engine->pcf_dec);
            }
        }

        float mix_l = 0.0f;
        float mix_r = 0.0f;
        float delay_in_l = 0.0f;
        float delay_in_r = 0.0f;

        for (int i = 0; i < REDBIRD_STUDIO_MAX_TRACKS; ++i) {
            auto& t = engine->tracks[i];
            if (t.kind == REDBIRD_STUDIO_TRACK_NONE) continue;

            float sig_l = 0.0f, sig_r = 0.0f;
            float pad_send_l = 0.0f, pad_send_r = 0.0f;

            if (t.kind == REDBIRD_STUDIO_TRACK_SYNTH) {
                t.filter_slope_mix += (t.filter_slope_target - t.filter_slope_mix) * engine->control_smoothing;
                t.resonance_scale += (t.resonance_scale_target - t.resonance_scale) * engine->control_smoothing;

                if (t.synth_engine == 0 && t.bass) {
                    t.bass->resonance_scale = t.resonance_scale;
                    const float mono = t.bass->render_sample();
                    sig_l = sig_r = mono;
                } else if (t.synth) {
                    t.synth->mode = t.synth_engine;
                    t.synth->set_filter_character(t.filter_slope_mix, t.resonance_scale);
                    const auto osc_char = t.drift.advance(t.character, engine->sample_clock == 0);
                    t.synth->render(sig_l, sig_r, osc_char, t.character.lfo_rate);
                }

                if (t.synth_transition > 1e-4f) {
                    sig_l = sig_l * (1.0f - t.synth_transition) + t.synth_fade_from_l * t.synth_transition;
                    sig_r = sig_r * (1.0f - t.synth_transition) + t.synth_fade_from_r * t.synth_transition;
                    t.synth_transition *= engine->synth_transition_coeff;
                } else {
                    t.synth_transition = 0.0f;
                }
                t.synth_last_l = sig_l;
                t.synth_last_r = sig_r;
            } else if (t.kind == REDBIRD_STUDIO_TRACK_DRUMS && t.drums) {
                t.drums->render_sample(sig_l, sig_r, pad_send_l, pad_send_r);
            }

            if (i == active_scope_track && engine->scope.enabled()) {
                engine->scope.push(0.5f * (sig_l + sig_r));
            }

            // Headroom scaling matching Redbird's mixer law
            sig_l *= 0.35f;
            sig_r *= 0.35f;

            // Per-track Insert Effects (Distortion -> PCF -> Compressor)
            if (engine->dist_enabled && t.dist_on && t.dist_amount > 0.001f) {
                float wl = sig_l, wr = sig_r;
                t.distortion.process(wl, wr, true, engine->dist_amount, engine->dist_shape, engine->distortion_table);
                sig_l = sig_l * (1.0f - t.dist_amount) + wl * t.dist_amount;
                sig_r = sig_r * (1.0f - t.dist_amount) + wr * t.dist_amount;
            } else {
                t.distortion.reset();
            }

            if (engine->pcf_enabled && t.pcf_on && t.pcf_amount > 0.001f) {
                const double slew = use_custom_pcf ? engine->custom_pcf.slew_seconds() : 0.003;
                t.pcf_l.set_smoothing(slew);
                t.pcf_r.set_smoothing(slew);
                const float wl = t.pcf_l.process(sig_l, pcf_cutoff, pcf_q, pcf_bp, pcf_max_open);
                const float wr = t.pcf_r.process(sig_r, pcf_cutoff, pcf_q, pcf_bp, pcf_max_open);
                sig_l = sig_l * (1.0f - t.pcf_amount) + wl * t.pcf_amount;
                sig_r = sig_r * (1.0f - t.pcf_amount) + wr * t.pcf_amount;
            } else {
                t.pcf_l.reset();
                t.pcf_r.reset();
            }

            if (engine->comp_enabled && t.comp_on && t.comp_amount > 0.001f) {
                float wl = sig_l, wr = sig_r;
                t.compressor.process(wl, wr, engine->comp_thres, engine->comp_ratio);
                sig_l = sig_l * (1.0f - t.comp_amount) + wl * t.comp_amount;
                sig_r = sig_r * (1.0f - t.comp_amount) + wr * t.comp_amount;
            } else {
                t.compressor.reset();
            }

            // Channel fader + pan
            const float pan_l = std::min(1.0f, 2.0f * (1.0f - t.pan));
            const float pan_r = std::min(1.0f, 2.0f * t.pan);
            const float ch_l = sig_l * t.volume_gain * pan_l;
            const float ch_r = sig_r * t.volume_gain * pan_r;

            const bool audible = any_solo ? t.soloed : !t.muted;
            if (audible) {
                t.peak_l = std::max(t.peak_l, std::abs(ch_l));
                t.peak_r = std::max(t.peak_r, std::abs(ch_r));
                mix_l += ch_l;
                mix_r += ch_r;
                if (engine->delay_enabled) {
                    delay_in_l += ch_l * t.delay_send_gain + pad_send_l * 0.35f * t.volume_gain;
                    delay_in_r += ch_r * t.delay_send_gain + pad_send_r * 0.35f * t.volume_gain;
                }
            }
        }

        // Master Delay return
        if (engine->delay_enabled) {
            float dl = 0.0f, dr = 0.0f;
            engine->delay.process(delay_in_l, delay_in_r, dl, dr,
                                  engine->delay_steps, engine->delay_is_triplet,
                                  engine->delay_feedback, engine->delay_pan, engine->bpm);
            mix_l += dl;
            mix_r += dr;
        } else {
            engine->delay.reset();
        }

        // Master Distortion on Main Mix
        if (engine->dist_enabled && engine->master_dist_on) {
            engine->master_distortion.process(mix_l, mix_r, true, engine->dist_amount, engine->dist_shape, engine->distortion_table);
        } else {
            engine->master_distortion.reset();
        }

        // Master PCF (Pattern Controlled Filter) on Main Mix
        if (engine->pcf_enabled && engine->master_pcf_on) {
            const double slew = use_custom_pcf ? engine->custom_pcf.slew_seconds() : 0.003;
            engine->master_pcf_l.set_smoothing(slew);
            engine->master_pcf_r.set_smoothing(slew);
            mix_l = engine->master_pcf_l.process(mix_l, pcf_cutoff, pcf_q, pcf_bp, pcf_max_open);
            mix_r = engine->master_pcf_r.process(mix_r, pcf_cutoff, pcf_q, pcf_bp, pcf_max_open);
        } else {
            engine->master_pcf_l.reset();
            engine->master_pcf_r.reset();
        }

        // Master Compressor
        if (engine->comp_enabled && engine->master_comp_on) {
            engine->master_compressor.process(mix_l, mix_r, engine->comp_thres, engine->comp_ratio);
        } else {
            engine->master_compressor.reset();
        }

        // Master gain, Metronome, Peak Protection & warm safety saturation
        mix_l *= engine->master_gain;
        mix_r *= engine->master_gain;

        const float click = engine->metronome.render();
        mix_l += click;
        mix_r += click;

        engine->peak_protection.process(&mix_l, &mix_r);
        mix_l = redbird::fast_tanh(mix_l);
        mix_r = redbird::fast_tanh(mix_r);

        out_left[frame] = mix_l;
        out_right[frame] = mix_r;

        engine->peak_left = std::max(engine->peak_left, std::abs(mix_l));
        engine->peak_right = std::max(engine->peak_right, std::abs(mix_r));
        ++engine->sample_clock;
    }
}

void redbird_studio_get_master_peaks(RedbirdStudioEngine* engine, float* out_peak_l, float* out_peak_r) {
    if (!engine) return;
    if (out_peak_l) *out_peak_l = engine->peak_left;
    if (out_peak_r) *out_peak_r = engine->peak_right;
    engine->peak_left = 0.0f;
    engine->peak_right = 0.0f;
}

void redbird_studio_get_track_peaks(RedbirdStudioEngine* engine, int track_slot, float* out_peak_l, float* out_peak_r) {
    if (!valid_track(engine, track_slot)) return;
    auto& t = engine->tracks[track_slot];
    if (out_peak_l) *out_peak_l = t.peak_l;
    if (out_peak_r) *out_peak_r = t.peak_r;
    t.peak_l = 0.0f;
    t.peak_r = 0.0f;
}

void redbird_studio_set_scope_track(RedbirdStudioEngine* engine, int track_slot) {
    if (!engine) return;
    const int clamped = (track_slot >= 0 && track_slot < REDBIRD_STUDIO_MAX_TRACKS) ? track_slot : -1;
    engine->scope_track.store(clamped, std::memory_order_relaxed);
    engine->scope.setEnabled(clamped >= 0);
}

bool redbird_studio_copy_scope(RedbirdStudioEngine* engine, RedbirdScopeFrame* destination) {
    if (!engine || !destination) return false;
    return engine->scope.copy(destination);
}

} // extern "C"
