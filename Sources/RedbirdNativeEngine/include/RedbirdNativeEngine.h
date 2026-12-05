#ifndef REDBIRD_NATIVE_ENGINE_H
#define REDBIRD_NATIVE_ENGINE_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include "RedbirdSongTimeline.h"
#include "RedbirdAutomation.h"
#include "RedbirdStudioEngine.h"


#ifdef __cplusplus
extern "C" {
#endif

typedef struct RedbirdNativeEngine RedbirdNativeEngine;

/* Fixed scope envelope. copy consumes at most one published frame. With no valid
 * frame it returns false, bucketCount=0, and the current generation. Only units
 * 0/1 are accepted. set/copy may run concurrently with the sole audio producer;
 * the owner must keep engine alive through each call. */
typedef struct RedbirdScopeFrame {
    uint64_t generation;
    uint32_t bucketCount;
    double durationSeconds;
    float minimum[256];
    float maximum[256];
} RedbirdScopeFrame;
void redbird_engine_set_scope_enabled(RedbirdNativeEngine* engine, int unit, bool enabled);
bool redbird_engine_copy_scope(RedbirdNativeEngine* engine, int unit, RedbirdScopeFrame* destination);

/* Engine lifecycle */
RedbirdNativeEngine* redbird_engine_create(double sample_rate, int max_frames);
void redbird_engine_set_pcf_steps(RedbirdNativeEngine*, const float*, int length);
double redbird_engine_pcf_phase(const RedbirdNativeEngine*);
/* Pure PCF control model shared with the off-audio-thread movement preview. */
typedef struct RedbirdPCFEnvelopeShape {
    double baseOpening, triggerAmount, attackSeconds, decaySeconds;
} RedbirdPCFEnvelopeShape;
RedbirdPCFEnvelopeShape redbird_pcf_envelope_shape(uint8_t encoded, float frequency, float amount, float decay);
int redbird_engine_latency_frames(const RedbirdNativeEngine* engine);
void redbird_engine_destroy(RedbirdNativeEngine* engine);
void redbird_engine_reset(RedbirdNativeEngine* engine);
/* On a separate offline render owner, hydrate restored controls before rendering. */
void redbird_engine_settle_offline_controls(RedbirdNativeEngine* engine);

/* Parameter controls (using DSPParameter IDs matching Redbird 0x1000..0x6001).
 * Extended channel mixer: 0x7400 selects legacy (0, default) or independent
 * channel FX (1). 0x7410 + unit*0x10 + effect stores a normalized amount,
 * unit=0..3 (Synth1/Synth2/808/909), effect=0 DIST, 1 PCF, 2 COMP.
 * Amount defaults are 1; getters return targets, independent of power/bypass.
 * Writing any amount activates channel FX for host automation. To restore an
 * entire configuration atomically, the sole render-state owner writes all 12
 * amounts followed by the final mode before processing another audio sample.
 * These setters are owner-thread operations; use the app's existing lock-free
 * command queue for communication with the render owner. */
void redbird_engine_set_parameter(RedbirdNativeEngine* engine, uint32_t param_id, float value);
float redbird_engine_get_parameter(RedbirdNativeEngine* engine, uint32_t param_id);

/* Sample management for TR-808 & TR-909 (IDs 1000 to 1045) */
void redbird_engine_load_sample(RedbirdNativeEngine* engine, int sample_id, const float* data, int num_samples, double source_sample_rate);

/* Lock-free live sample-bank hot-swapping for TR-808 (unit 2) & TR-909 (unit 3).
 * Build and populate RedbirdSampleBank completely off the audio thread, then
 * hand ownership to redbird_engine_swap_drum_samples on the host thread while
 * audio keeps playing. Passing unit=2 swaps 808, unit=3 swaps 909. */
typedef struct RedbirdSampleBank RedbirdSampleBank;
RedbirdSampleBank* redbird_sample_bank_create(void);
void redbird_sample_bank_set(RedbirdSampleBank* bank, int sample_id, const float* data, int num_samples, double source_sample_rate);
void redbird_sample_bank_destroy(RedbirdSampleBank* bank);
bool redbird_engine_swap_drum_samples(RedbirdNativeEngine* engine, int unit, RedbirdSampleBank* bank);
void redbird_engine_reclaim_drum_samples(RedbirdNativeEngine* engine);

/* Instrument triggers */
// Units 0/1, MIDI notes 0...127, finite velocity (0,1]. Modern modes only.
// Tokens remain unique across both units for the engine lifetime, including reset.
// A still-active legato token preserves its voice/envelope, even after same-sample Off.
uint64_t redbird_engine_note_on_synth(RedbirdNativeEngine* engine, int unit, uint8_t note, float velocity, bool accent, uint64_t legatoToken);
void redbird_engine_note_off_synth(RedbirdNativeEngine* engine, int unit, uint64_t token);
uint64_t redbird_engine_legacy_synth_token(const RedbirdNativeEngine* engine, int unit);

void redbird_engine_trigger_bass(RedbirdNativeEngine* engine, int unit, uint8_t note, float velocity, bool accent, bool slide);
void redbird_engine_pause_slide_bass(RedbirdNativeEngine* engine, int unit, uint8_t note);
void redbird_engine_note_off_bass(RedbirdNativeEngine* engine, int unit, uint8_t note);
void redbird_engine_trigger_drum(RedbirdNativeEngine* engine, int unit, int instrument, float velocity, float tune, float decay, float tone, bool variant, float snappy);
void redbird_engine_drum_step(RedbirdNativeEngine* engine, int unit, const uint8_t* row, bool flam);
void redbird_engine_choke_hi_hats(RedbirdNativeEngine* engine, int unit);

void redbird_engine_all_notes_off_unit(RedbirdNativeEngine* engine, int unit);
void redbird_engine_all_notes_off(RedbirdNativeEngine* engine);

/* Audio rendering (interleaved or split stereo) */
#define REDBIRD_AU_BUS_COUNT 13
void redbird_engine_render(RedbirdNativeEngine* engine, int num_frames, float* out_left, float* out_right);
void redbird_engine_render_multibus(
    RedbirdNativeEngine* engine,
    int num_frames,
    float* const* out_left_busses,
    float* const* out_right_busses,
    uint32_t active_sub_bus_mask
);
void redbird_engine_process_sample(RedbirdNativeEngine* engine, float* out_left, float* out_right);

/* Original control mappings. Raw controller codes are 0..127. */
int32_t redbird_control_bass_transpose(int code);
uint16_t redbird_control_pitch_step(int unit, int code);
float redbird_control_level_gain(float normalized);
/* Mixer channel/send gain, distinct from per-instrument drum Level. */
float redbird_control_mixer_gain(float normalized);
/* Original pattern-hit dynamics, separate from linear live-MIDI velocity.
   unit2: 808; unit3: 909. step1: low, step2: high, step3: flam.
   flam_repeat selects the delayed second strike. No allocation or state. */
float redbird_control_drum_step_gain(int unit, int step, bool accent, float accent_level, bool flam_repeat);

/* Encoded PCF source data; invalid indices return zero. */
uint8_t redbird_pcf_period(int pattern);
uint8_t redbird_pcf_grid(int pattern);
uint8_t redbird_pcf_cell(int pattern, int step);

/* Peak monitoring */
void redbird_engine_get_peaks(RedbirdNativeEngine* engine, float* out_peak_l, float* out_peak_r);

/* LinnDrum / LM-1 / Linn 9000 PROM & Kit catalog (Drum 2 extended engine, 0x7500..0x7539).
 * All pointers returned by chip/kit info functions have static lifetime. */
int redbird_linn_chip_count(void);
bool redbird_linn_chip_info(int index, const char** id, const char** name, const char** line2, int* group, int* kitIndex, uint32_t* fitsMask);
int redbird_linn_chip_index_by_id(const char* id);
int redbird_linn_kit_count(void);
bool redbird_linn_kit_info(int kitIndex, const char** id, const char** name, const char** tag, bool* isGenre);
int redbird_linn_kit_chip_for_socket(int kitIndex, int socket);
int redbird_linn_factory_chip_for_socket(int era, int socket);
uint32_t redbird_linn_socket_accept_mask(int socket);
void redbird_linn_preburn_chip(int era, int socket, int chipIndex);
void redbird_linn_preburn_kit(int era, int kitIndex);

#ifdef __cplusplus
}
#endif

#endif /* REDBIRD_NATIVE_ENGINE_H */
