#include "RedbirdSongTimeline.h"
#include <algorithm>
#include <cmath>
#include <limits>
#include <new>

namespace {
constexpr int unitCount = 4, blockCapacity = 256;
constexpr double maxBeat = 65536;
struct Block {
    uint32_t id = 0, pattern = 0;
    double start = 0, end = 0;
};
}

struct RedbirdSongTimeline {
    Block blocks[unitCount][blockCapacity]{};
    int counts[unitCount]{};
    // Sorted fixed-capacity ID index keeps publication duplicate checks bounded
    // by binary lookup, instead of rescanning every previously loaded block.
    uint32_t ids[unitCount * blockCapacity]{};
    int idCount = 0;
    double position = 0, duration = 0;
    bool enabled = false, loop = false;
};

namespace {
// First block starting strictly after position. Its predecessor, if any, is
// the sole possible active block because publication rejects all overlaps.
int upperBound(const RedbirdSongTimeline* t, int unit) {
    int first = 0, last = t->counts[unit];
    while (first < last) {
        const int middle = first + (last - first) / 2;
        if (t->blocks[unit][middle].start <= t->position) first = middle + 1;
        else last = middle;
    }
    return first;
}
bool ended(const RedbirdSongTimeline* t) {
    return !t || t->duration <= 0 || t->position >= t->duration;
}
}

extern "C" {
RedbirdSongTimeline* redbird_song_create(void) { return new (std::nothrow) RedbirdSongTimeline; }
void redbird_song_destroy(RedbirdSongTimeline* t) { delete t; }
void redbird_song_clear_blocks(RedbirdSongTimeline* t) {
    if (t) {
        for (int& count : t->counts) count = 0;
        t->idCount = 0;
    }
}
bool redbird_song_set_block(RedbirdSongTimeline* t, int unit, int index,
                            uint32_t id, uint32_t pattern, double start, double duration) {
    if (!t || unit < 0 || unit >= unitCount || index < 0 || index >= blockCapacity
        || index > t->counts[unit] || id == 0 || pattern >= 32
        || !std::isfinite(start) || !std::isfinite(duration)
        || start < 0 || duration <= 0 || start > maxBeat || duration > maxBeat - start) return false;
    const double end = start + duration;
    // A positive mathematical duration must also produce a representable range.
    if (end <= start) return false;
    if (index > 0 && t->blocks[unit][index - 1].end > start) return false;
    if (index + 1 < t->counts[unit] && end > t->blocks[unit][index + 1].start) return false;
    const uint32_t oldID = index < t->counts[unit] ? t->blocks[unit][index].id : 0;
    if (oldID != id) {
        uint32_t* insertion = std::lower_bound(t->ids, t->ids + t->idCount, id);
        if (insertion != t->ids + t->idCount && *insertion == id) return false;
        if (oldID != 0) {
            uint32_t* previous = std::lower_bound(t->ids, t->ids + t->idCount, oldID);
            std::move(previous + 1, t->ids + t->idCount, previous);
            --t->idCount;
            insertion = std::lower_bound(t->ids, t->ids + t->idCount, id);
        }
        std::move_backward(insertion, t->ids + t->idCount, t->ids + t->idCount + 1);
        *insertion = id;
        ++t->idCount;
    }
    t->blocks[unit][index] = {id, pattern, start, end};
    if (index == t->counts[unit]) ++t->counts[unit];
    return true;
}
void redbird_song_configure(RedbirdSongTimeline* t, bool enabled, bool loop, double duration) {
    if (!t || !std::isfinite(duration) || duration < 0 || duration > maxBeat) return;
    t->enabled = enabled;
    t->loop = loop;
    t->duration = duration;
    t->position = std::min(t->position, duration);
}
void redbird_song_seek(RedbirdSongTimeline* t, double beat) {
    if (t && std::isfinite(beat)) t->position = std::clamp(beat, 0.0, t->duration);
}
void redbird_song_advance(RedbirdSongTimeline* t, double beats) {
    if (!t || !t->enabled || !std::isfinite(beats) || beats <= 0 || t->duration <= 0) return;
    if (t->loop) {
        // Reduce before adding so DBL_MAX deltas cannot overflow.
        t->position = std::fmod(t->position + std::fmod(beats, t->duration), t->duration);
    } else {
        const double remaining = t->duration - t->position;
        t->position = beats >= remaining ? t->duration : t->position + beats;
    }
}
double redbird_song_position(const RedbirdSongTimeline* t) { return t ? t->position : 0; }
bool redbird_song_ended(const RedbirdSongTimeline* t) { return ended(t); }
bool redbird_song_enabled(const RedbirdSongTimeline* t) { return t && t->enabled; }
RedbirdSongUnitState redbird_song_unit_state(const RedbirdSongTimeline* t, int unit) {
    if (!t || !t->enabled || ended(t) || unit < 0 || unit >= unitCount) return {};
    const int next = upperBound(t, unit);
    if (next == 0) return {};
    const Block& block = t->blocks[unit][next - 1];
    if (t->position >= block.end) return {};
    return {block.id, block.pattern, 1, t->position - block.start, block.start, block.end};
}
double redbird_song_next_boundary(const RedbirdSongTimeline* t) {
    if (!t || !t->enabled || ended(t)) return std::numeric_limits<double>::infinity();
    double boundary = t->duration;
    for (int unit = 0; unit < unitCount; ++unit) {
        const int next = upperBound(t, unit);
        if (next < t->counts[unit]) boundary = std::min(boundary, t->blocks[unit][next].start);
        if (next > 0 && t->blocks[unit][next - 1].end > t->position)
            boundary = std::min(boundary, t->blocks[unit][next - 1].end);
    }
    return boundary;
}
}
