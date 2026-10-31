#ifndef REDBIRD_REALTIME_SUPPORT_H
#define REDBIRD_REALTIME_SUPPORT_H
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#define RT_QUEUE_CAPACITY 1024
#define RT_SNAPSHOT_SLOTS 8

typedef struct { uint32_t kind, parameter, unit, reserved; float value; uint32_t padding; uint64_t integer, generation, revision; float mixer[12]; } RTCommand;
typedef struct { int16_t note; uint8_t flags; uint8_t hits[12]; uint8_t reserved; } RTStep;
typedef struct { uint64_t revision; uint32_t length, triplet; RTStep steps[64]; uint32_t synthEngine, freeMode; double durationBeats; } RTPattern;
/* IDs identify notes within a pattern; 0 means no legato predecessor.
   Flags: bit 0 accent, bit 1 predecessor is from the previous loop. Other bits 0.
   Host sorts converted float start/end times, then noteID. No callback sorting. */
#define RT_SYNTH_NOTE_CAPACITY 128
typedef struct {
    uint32_t noteID, legatoFromID;
    float startBeat, durationBeats, velocity;
    uint8_t note, flags; /* 1 accent, 2 preceding-loop legato, 4 transfer at end */
    uint16_t reserved;
} RTSynthNote;
typedef struct RTNoteStorage RTNoteStorage;
RTNoteStorage *rt_notes_create(const RTSynthNote *, const uint32_t *, uint32_t count);
void rt_notes_retain(const RTNoteStorage *);
/* Audio-safe release: destruction happens only in HOST collect. */
void rt_notes_release(const RTNoteStorage *);
void rt_notes_collect(void);
bool rt_notes_valid_for(const RTNoteStorage *, uint32_t count, double end);
typedef struct {
    uint32_t hasFreeNotes, noteCount;
    RTSynthNote notes[RT_SYNTH_NOTE_CAPACITY];
    uint8_t endOrder[RT_SYNTH_NOTE_CAPACITY];
    const RTNoteStorage *extended;
} RTSynthPattern;
RTSynthNote rt_synth_note(const RTSynthPattern *, uint32_t index);
uint32_t rt_synth_end_index(const RTSynthPattern *, uint32_t index);
bool rt_synth_find_note(const RTSynthPattern *, uint32_t id, RTSynthNote *out);
typedef struct { uint32_t length; float values[64]; } RTPCFPattern;
#define RT_SONG_TRACK_COUNT 4
#define RT_SONG_BLOCK_CAPACITY 256
typedef struct { uint32_t id, pattern; double startBeat, durationBeats; } RTSongBlock;
typedef struct {
    uint64_t revision;
    uint32_t enabled, loop, counts[RT_SONG_TRACK_COUNT];
    double durationBeats;
    RTSongBlock blocks[RT_SONG_TRACK_COUNT][RT_SONG_BLOCK_CAPACITY];
} RTSongArrangement;
typedef struct { RTPCFPattern pcf; uint64_t revision; uint32_t selected[4]; RTPattern patterns[128]; RTSynthPattern synthPatterns[64]; uint32_t ownsNotes; RTSongArrangement song; } RTRackSnapshot;
typedef struct { uint64_t revision, generation, sampleClock, step, playing, queueDepth, errors; float peakL, peakR; uint64_t rackRevision; double samplesPerStep; uint64_t pcfMask, compMask;
    uint64_t unitSteps[4], activePatterns[4], previousSteps[4], previousPatterns[4];
    uint64_t lastTickClock, blockStartClock, blockHostTime, previousWasPlaying, hasTriggered; double sampleRate;
    uint64_t synthEngineOne, synthEngineTwo;
    double synthBeatOne, synthBeatTwo;
    double synthLoopStartOne, synthLoopStartTwo;
    double synthLoopDurationOne, synthLoopDurationTwo;
    double recordingSeconds; uint64_t recordingLimitReached; double pcfPhase;
    double songPositionBeat; uint64_t songModeEnabled;
} RTTelemetry;
typedef struct RTMailbox RTMailbox;

/* Host-side construction; rejected edits leave the payload unchanged. Clear
   retains revision so the producer can assign one coherent new revision. */
void rt_song_clear(RTRackSnapshot *);
bool rt_song_set_block(RTRackSnapshot *, uint32_t unit, uint32_t index, uint32_t id, uint32_t pattern, double startBeat, double durationBeats);
RTSongBlock rt_song_block(const RTRackSnapshot *, uint32_t unit, uint32_t index);
uint32_t rt_song_count(const RTRackSnapshot *, uint32_t unit);
void rt_song_configure(RTRackSnapshot *, uint32_t enabled, uint32_t loop, double durationBeats);


/* Exactly one producer (UI) and one consumer (audio). Construct/destroy only
   when the callback is stopped. Queue slots transfer ownership by release/acquire
   indices. Payloads contain no references. Never spin or wait in the consumer.
   Publish fills a FREE snapshot, then exchanges pending. Claim removes pending;
   producer may reclaim only superseded pending slots, never a claimed slot.
   Consumer copies into its own storage before releasing the token. Tokens include
   a sequence so stale acknowledgements cannot release a reused slot.
   Telemetry fields themselves are atomic (no racy plain-data seqlock). The reader
   makes one bounded attempt and retains its previous value on a version conflict. */
RTMailbox *rt_mailbox_create(void);
void rt_mailbox_destroy(RTMailbox *);
bool rt_mailbox_lock_free(const RTMailbox *);
bool rt_submit(RTMailbox *, RTCommand);
bool rt_pop(RTMailbox *, RTCommand *);
uint64_t rt_queue_depth(const RTMailbox *);
uint64_t rt_generation(const RTMailbox *);
uint64_t rt_request_stop(RTMailbox *);
uint64_t rt_publish_snapshot(RTMailbox *, const RTRackSnapshot *);
const RTRackSnapshot *rt_claim_snapshot(RTMailbox *, uint64_t *token);
void rt_release_snapshot(RTMailbox *, uint64_t token);
/* HOST factory initializes a valid silent legacy rack in the caller's return storage. */
void rt_init_empty_rack(RTRackSnapshot *out);
RTRackSnapshot rt_empty_rack(void);
RTPattern rt_empty_pattern(void);
RTSynthPattern rt_empty_synth_pattern(void);
void rt_copy_rack(RTRackSnapshot *destination, const RTRackSnapshot *source);
void rt_set_selected(RTRackSnapshot *, uint32_t unit, uint32_t slot);
uint32_t rt_selected(const RTRackSnapshot *, uint32_t unit);
void rt_set_pattern(RTRackSnapshot *, uint32_t unit, uint32_t slot, const RTPattern *);
const RTPattern *rt_pattern(const RTRackSnapshot *, uint32_t unit, uint32_t slot);
/* Only units 0/1, slots 0...31. Invalid pointers/bounds are safe no-ops/NULL. */
const RTSynthPattern *rt_synth_pattern(const RTRackSnapshot *, uint32_t unit, uint32_t slot);
void rt_set_synth_pattern(RTRackSnapshot *, uint32_t unit, uint32_t slot, const RTSynthPattern *);
uint64_t rt_pattern_revision(const RTRackSnapshot *, uint32_t unit, uint32_t slot);
static inline uint64_t rt_rack_revision(const RTRackSnapshot *r) { return r ? r->revision : 0; }
static inline uint64_t rt_song_revision(const RTRackSnapshot *r) { return r ? r->song.revision : 0; }
static inline double rt_song_duration(const RTRackSnapshot *r) { return r ? r->song.durationBeats : 0; }
static inline uint32_t rt_song_enabled(const RTRackSnapshot *r) { return r ? r->song.enabled : 0; }
static inline uint32_t rt_song_loop(const RTRackSnapshot *r) { return r ? r->song.loop : 0; }
static inline uint64_t rt_pattern_rev(const RTPattern *p) { return p ? p->revision : 0; }
static inline uint32_t rt_pattern_length(const RTPattern *p) { return p ? p->length : 0; }
static inline uint32_t rt_pattern_triplet(const RTPattern *p) { return p ? p->triplet : 0; }
static inline uint32_t rt_pattern_free_mode(const RTPattern *p) { return p ? p->freeMode : 0; }
static inline double rt_pattern_duration_beats(const RTPattern *p) { return p ? p->durationBeats : 0; }
static inline uint32_t rt_synth_has_free_notes(const RTSynthPattern *p) { return p ? p->hasFreeNotes : 0; }
static inline uint32_t rt_synth_note_count(const RTSynthPattern *p) { return p ? p->noteCount : 0; }
static inline const RTNoteStorage *rt_synth_extended(const RTSynthPattern *p) { return p ? p->extended : NULL; }
void rt_synth_copy_pattern(RTSynthPattern *dst, const RTSynthPattern *src);
/* Stored 0 = unbound, 1...6 = engine raw value + 1. Accessors use -1 for unbound. */
void rt_set_pattern_engine(RTPattern *, int32_t engine);
int32_t rt_pattern_engine(const RTPattern *);
void rt_set_gate(RTPattern *p, uint32_t step, uint8_t gate);
void rt_set_step(RTPattern *, uint32_t step, int16_t note, uint8_t flags);
void rt_set_hit(RTPattern *, uint32_t instrument, uint32_t step, uint8_t hit);
RTStep rt_step(const RTPattern *, uint32_t step);
uint8_t rt_hit(const RTPattern *, uint32_t instrument, uint32_t step);
void rt_set_unit_telemetry(RTTelemetry *, uint32_t unit, uint64_t step, uint64_t pattern, uint64_t previousStep, uint64_t previousPattern);
uint64_t rt_unit_step(const RTTelemetry *, uint32_t unit, bool previous);
uint64_t rt_unit_pattern(const RTTelemetry *, uint32_t unit, bool previous);
void rt_write_telemetry(RTMailbox *, const RTTelemetry *);
bool rt_read_telemetry(const RTMailbox *, RTTelemetry *);
/* Callback gate: close before stopping AVAudioEngine, then wait on HOST only.
   A closed gate must not touch the renderer. Context itself outlives source node. */
bool rt_callback_enter(RTMailbox *);
void rt_callback_leave(RTMailbox *);
void rt_callback_close(RTMailbox *);
uint64_t rt_callback_count(const RTMailbox *);
/* AU multi-producer scalar controls; distinct from the SPSC command queue. */
typedef struct RTAUControls RTAUControls;
RTAUControls *rt_au_controls_create(void);
void rt_au_controls_destroy(RTAUControls *);
void rt_au_store(RTAUControls *, uint32_t index, float value, bool dirty);
float rt_au_load(const RTAUControls *, uint32_t index);
/* Render feedback: one CAS; never replaces a pending producer control. mixerIndex -1 for scalar, 0...11 amounts, 12 mode. */
bool rt_au_feedback(RTAUControls *, uint32_t index, float value, int32_t mixerIndex);
bool rt_au_take(RTAUControls *, uint32_t index, float *value);
void rt_au_route_store(RTAUControls *, uint32_t route);
uint32_t rt_au_route_load(const RTAUControls *);
/* Monitor-only state, intentionally outside persisted AU parameters. */
void rt_au_solo_store(RTAUControls *, uint32_t mask);
uint32_t rt_au_solo_load(const RTAUControls *);
void rt_callback_open(RTMailbox *);
void rt_set_pcf_pattern(RTRackSnapshot *, const float *, uint32_t length);
const float *rt_pcf_values(const RTRackSnapshot *);
uint32_t rt_pcf_length(const RTRackSnapshot *);
RTRackSnapshot *rt_rack_create(void);
void rt_rack_destroy(RTRackSnapshot *);
/* Coherent fixed-size AU mixer publication; render attempts once and never spins. */
void rt_au_mixer_publish(RTAUControls *, const float values[12], uint32_t enabled);
bool rt_au_mixer_take(const RTAUControls *, float values[12], uint32_t *enabled, uint64_t *revision);
void rt_au_mixer_automate(RTAUControls *, uint32_t index, bool legacyUpgrade);
uint32_t rt_au_mixer_pending(const RTAUControls *);
uint32_t rt_au_mixer_take_automation(RTAUControls *);
bool rt_au_mixer_derive(RTAUControls *, uint32_t index, float value, uint64_t revision);
bool rt_au_mixer_derived(const RTAUControls *, uint32_t index, float *value);
#endif
