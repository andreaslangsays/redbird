#ifndef REDBIRD_SONG_TIMELINE_H
#define REDBIRD_SONG_TIMELINE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct RedbirdSongTimeline RedbirdSongTimeline;
typedef struct RedbirdSongUnitState {
    uint32_t id, pattern, active;
    double localBeat, blockStart, blockEnd;
} RedbirdSongUnitState;

/* Single render-owner object: create/destroy only during prepare/teardown.
 * Every other operation uses fixed storage, without allocation, locks or spins.
 * Callers publish coherent updates on the owner before querying/rendering. */
RedbirdSongTimeline* redbird_song_create(void);
void redbird_song_destroy(RedbirdSongTimeline* timeline);
void redbird_song_clear_blocks(RedbirdSongTimeline* timeline);
/* Four units, 256 sorted nonoverlapping blocks each; patterns 0...31.
 * index may replace an existing block or append exactly at count. IDs must be
 * nonzero and globally unique. Invalid edits return false without mutation.
 * Finite [start,start+duration] lies in [0,65536], with positive duration. */
bool redbird_song_set_block(RedbirdSongTimeline* timeline, int unit, int index,
                            uint32_t id, uint32_t pattern, double start, double duration);
/* Invalid duration leaves configuration unchanged. Position is retained and
 * clamped to [0,durationBeats]. Blocks may be loaded before configuration. */
void redbird_song_configure(RedbirdSongTimeline* timeline, bool enabled, bool loop, double durationBeats);
/* Finite seeks clamp to [0,duration]. Nonfinite seeks are ignored. */
void redbird_song_seek(RedbirdSongTimeline* timeline, double beat);
/* Finite nonnegative deltas only; disabled timelines do not advance.
 * Looping wraps in bounded time even for very large deltas. */
void redbird_song_advance(RedbirdSongTimeline* timeline, double beats);
double redbird_song_position(const RedbirdSongTimeline* timeline);
bool redbird_song_ended(const RedbirdSongTimeline* timeline);
bool redbird_song_enabled(const RedbirdSongTimeline* timeline);
/* Active intervals are [start,end). Inactive/invalid units return all zero.
 * An explicit seek to duration is ended, including in loop mode; the next
 * positive advance wraps a looping timeline back into its active interval. */
RedbirdSongUnitState redbird_song_unit_state(const RedbirdSongTimeline* timeline, int unit);
/* Earliest strictly future block start/end or global end, as absolute beat.
 * Disabled/ended/empty-duration timelines return positive infinity. */
double redbird_song_next_boundary(const RedbirdSongTimeline* timeline);

#ifdef __cplusplus
}
#endif
#endif
