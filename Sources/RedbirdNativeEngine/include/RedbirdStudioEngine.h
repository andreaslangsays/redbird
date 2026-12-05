#ifndef REDBIRD_STUDIO_ENGINE_H
#define REDBIRD_STUDIO_ENGINE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define REDBIRD_STUDIO_MAX_TRACKS 32
#define REDBIRD_STUDIO_MAX_PADS 16

typedef struct RedbirdStudioEngine RedbirdStudioEngine;
struct RedbirdScopeFrame;

enum RedbirdStudioTrackKind {
    REDBIRD_STUDIO_TRACK_NONE = 0,
    REDBIRD_STUDIO_TRACK_SYNTH = 1,
    REDBIRD_STUDIO_TRACK_DRUMS = 2
};

enum RedbirdStudioTrackParam {
    // Synth controls
    RB_STUDIO_PARAM_ENGINE = 0,          // 0=303, 1=Mini3, 2=Juno, 3=Supersaw, 4=FM2, 5=Wavetable
    RB_STUDIO_PARAM_WAVEFORM = 1,        // 0=Saw, 1=Square (TB-303)
    RB_STUDIO_PARAM_TUNE = 2,
    RB_STUDIO_PARAM_CUTOFF = 3,
    RB_STUDIO_PARAM_RESONANCE = 4,
    RB_STUDIO_PARAM_ENV_MOD = 5,
    RB_STUDIO_PARAM_DECAY = 6,
    RB_STUDIO_PARAM_ACCENT = 7,          // Accent on TB-303, Level on Modern engines
    RB_STUDIO_PARAM_ATTACK = 8,
    RB_STUDIO_PARAM_SUSTAIN = 9,
    RB_STUDIO_PARAM_RELEASE = 10,
    RB_STUDIO_PARAM_SHAPE = 11,
    RB_STUDIO_PARAM_SPREAD = 12,
    RB_STUDIO_PARAM_MOTION = 13,
    // Per-track synth character & filter
    RB_STUDIO_PARAM_FILTER_SLOPE = 14,   // 12 or 24
    RB_STUDIO_PARAM_RESO_SCALE = 15,     // 0..1.5
    RB_STUDIO_PARAM_WAVE_SKEW = 16,      // -1..1
    RB_STUDIO_PARAM_ANALOG_DRIFT = 17,   // 0..1
    RB_STUDIO_PARAM_FILTER_AFTER_VCA = 18, // 0/1
    RB_STUDIO_PARAM_LFO_RATE = 19,       // 0.25..4
    // Drum machine globals
    RB_STUDIO_PARAM_DRUM_ACCENT_DEPTH = 20,
    RB_STUDIO_PARAM_DRUM_FLAM_TIME = 21,
    // Track mixer & inserts
    RB_STUDIO_PARAM_VOLUME = 30,
    RB_STUDIO_PARAM_PAN = 31,
    RB_STUDIO_PARAM_MUTED = 32,
    RB_STUDIO_PARAM_SOLOED = 33,
    RB_STUDIO_PARAM_DELAY_SEND = 34,
    RB_STUDIO_PARAM_DIST_ON = 35,
    RB_STUDIO_PARAM_DIST_AMOUNT = 36,
    RB_STUDIO_PARAM_PCF_ON = 37,
    RB_STUDIO_PARAM_PCF_AMOUNT = 38,
    RB_STUDIO_PARAM_COMP_ON = 39,
    RB_STUDIO_PARAM_COMP_AMOUNT = 40
};

enum RedbirdStudioPadParam {
    RB_STUDIO_PAD_SOURCE_MODE = 0,       // 0=Sample, 1=LinnPROM
    RB_STUDIO_PAD_LEVEL = 1,
    RB_STUDIO_PAD_PAN = 2,
    RB_STUDIO_PAD_TUNE_SEMITONES = 3,    // -24..+24
    RB_STUDIO_PAD_ATTACK = 4,
    RB_STUDIO_PAD_DECAY = 5,
    RB_STUDIO_PAD_FILTER_MODE = 6,       // 0=Off, 1=LP, 2=HP, 3=BP
    RB_STUDIO_PAD_FILTER_CUTOFF = 7,
    RB_STUDIO_PAD_FILTER_RESONANCE = 8,
    RB_STUDIO_PAD_DRIVE = 9,
    RB_STUDIO_PAD_SNAPPY = 10,
    RB_STUDIO_PAD_ACCENT_AMOUNT = 11,
    RB_STUDIO_PAD_DELAY_SEND = 12,
    RB_STUDIO_PAD_CHOKE_GROUP = 13,      // 0..4
    RB_STUDIO_PAD_MUTED = 14,
    RB_STUDIO_PAD_SOLOED = 15
};

enum RedbirdStudioMasterParam {
    RB_STUDIO_MASTER_VOLUME = 0,
    RB_STUDIO_MASTER_COMP_ON = 1,
    RB_STUDIO_MASTER_PEAK_PROTECTION = 2,
    RB_STUDIO_MASTER_BPM = 3,
    RB_STUDIO_MASTER_SHUFFLE = 4,
    // PCF
    RB_STUDIO_MASTER_PCF_ENABLED = 10,
    RB_STUDIO_MASTER_PCF_PATTERN = 11,
    RB_STUDIO_MASTER_PCF_IS_BP = 12,
    RB_STUDIO_MASTER_PCF_FREQ = 13,
    RB_STUDIO_MASTER_PCF_Q = 14,
    RB_STUDIO_MASTER_PCF_AMT = 15,
    RB_STUDIO_MASTER_PCF_DEC = 16,
    RB_STUDIO_MASTER_PCF_MODE = 17,      // 0=Classic, 1=Custom
    RB_STUDIO_MASTER_CUSTOM_PCF_FREQ = 18,
    RB_STUDIO_MASTER_CUSTOM_PCF_Q = 19,
    RB_STUDIO_MASTER_CUSTOM_PCF_AMT = 20,
    RB_STUDIO_MASTER_CUSTOM_PCF_SMOOTH = 21,
    RB_STUDIO_MASTER_CUSTOM_PCF_MAX_OPEN = 22,
    RB_STUDIO_MASTER_CUSTOM_PCF_MAX_Q = 23,
    RB_STUDIO_MASTER_CUSTOM_PCF_BP = 24,
    // Distortion
    RB_STUDIO_MASTER_DIST_ENABLED = 30,
    RB_STUDIO_MASTER_DIST_AMOUNT = 31,
    RB_STUDIO_MASTER_DIST_SHAPE = 32,
    // Delay
    RB_STUDIO_MASTER_DELAY_ENABLED = 40,
    RB_STUDIO_MASTER_DELAY_STEPS = 41,
    RB_STUDIO_MASTER_DELAY_TRIPLET = 42,
    RB_STUDIO_MASTER_DELAY_FEEDBACK = 43,
    RB_STUDIO_MASTER_DELAY_PAN = 44,
    // Compressor
    RB_STUDIO_MASTER_COMP_ENABLED = 50,
    RB_STUDIO_MASTER_COMP_RATIO = 51,
    RB_STUDIO_MASTER_COMP_THRESHOLD = 52,
    // Main Mix Master Bus Inserts (PCF & Distortion)
    RB_STUDIO_MASTER_PCF_MASTER_ON = 53,
    RB_STUDIO_MASTER_DIST_MASTER_ON = 54
};

// Lifecycle
RedbirdStudioEngine* redbird_studio_create(double sample_rate, int max_frames);
void redbird_studio_destroy(RedbirdStudioEngine* engine);
void redbird_studio_reset(RedbirdStudioEngine* engine);

// Track slot allocation (0..REDBIRD_STUDIO_MAX_TRACKS-1)
bool redbird_studio_configure_track(RedbirdStudioEngine* engine, int track_slot, int track_kind);
void redbird_studio_clear_all_tracks(RedbirdStudioEngine* engine);

// Parameters
void redbird_studio_set_track_param(RedbirdStudioEngine* engine, int track_slot, int param_id, float value);
float redbird_studio_get_track_param(const RedbirdStudioEngine* engine, int track_slot, int param_id);
void redbird_studio_set_drum_pad_param(RedbirdStudioEngine* engine, int track_slot, int pad, int param_id, float value);
float redbird_studio_get_drum_pad_param(const RedbirdStudioEngine* engine, int track_slot, int pad, int param_id);
void redbird_studio_set_master_param(RedbirdStudioEngine* engine, int param_id, float value);
float redbird_studio_get_master_param(const RedbirdStudioEngine* engine, int param_id);
void redbird_studio_set_pcf_steps(RedbirdStudioEngine* engine, const float* steps, int length);

// Drum pad sample / PROM assignment (host thread safe, lock-free adoption)
void redbird_studio_load_pad_sample(RedbirdStudioEngine* engine, int track_slot, int pad,
                                    const float* pcm, int num_samples, double source_sample_rate);
void redbird_studio_set_pad_linn_prom(RedbirdStudioEngine* engine, int track_slot, int pad,
                                      int era, int socket, int chip_index);
void redbird_studio_reclaim_samples(RedbirdStudioEngine* engine);

// Instrument triggers (render owner thread)
uint64_t redbird_studio_note_on_synth(RedbirdStudioEngine* engine, int track_slot,
                                      uint8_t note, float velocity, bool accent, uint64_t legato_token);
void redbird_studio_note_off_synth(RedbirdStudioEngine* engine, int track_slot, uint64_t token);
void redbird_studio_trigger_bass(RedbirdStudioEngine* engine, int track_slot,
                                 uint8_t note, float velocity, bool accent, bool slide);
void redbird_studio_note_off_bass(RedbirdStudioEngine* engine, int track_slot, uint8_t note);
void redbird_studio_trigger_drum(RedbirdStudioEngine* engine, int track_slot, int pad,
                                 float velocity, bool accent, bool flam);
void redbird_studio_trigger_metronome(RedbirdStudioEngine* engine, bool accented_downbeat);
void redbird_studio_all_notes_off_track(RedbirdStudioEngine* engine, int track_slot);
void redbird_studio_all_notes_off(RedbirdStudioEngine* engine);

// Rendering & metering
void redbird_studio_render(RedbirdStudioEngine* engine, int num_frames, float* out_left, float* out_right);
void redbird_studio_get_master_peaks(RedbirdStudioEngine* engine, float* out_peak_l, float* out_peak_r);
void redbird_studio_get_track_peaks(RedbirdStudioEngine* engine, int track_slot, float* out_peak_l, float* out_peak_r);

// Live oscilloscope capture for currently selected track (-1 disables)
void redbird_studio_set_scope_track(RedbirdStudioEngine* engine, int track_slot);
bool redbird_studio_copy_scope(RedbirdStudioEngine* engine, struct RedbirdScopeFrame* destination);

#ifdef __cplusplus
}
#endif

#endif /* REDBIRD_STUDIO_ENGINE_H */
