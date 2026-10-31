#include "RedbirdSongTimeline.h"
#include <algorithm>
#include <cmath>
#include <limits>
#include <new>

namespace {
constexpr int unitCount = 4, blockCapacity = 256;
constexpr uint32_t hashMask = 2047u;
constexpr double maxBeat = 65536;
struct Block {
    uint32_t id = 0, pattern = 0;
    double start = 0, end = 0;
};
}

struct RedbirdSongTimeline {
    Block blocks[unitCount][blockCapacity]{};
    int counts[unitCount]{};
    // Fixed-capacity open-addressed ID table keeps publication duplicate checks
    // and arbitrary ID replacements O(1) without heap allocation or array shifts.
    uint32_t slotGen[hashMask + 1]{};
    uint32_t slotKey[hashMask + 1]{};
    uint32_t idGen = 1;
    double position = 0, duration = 0;
    bool enabled = false, loop = false;
    mutable int cachedNext[unitCount]{};
    mutable bool cachedActive[unitCount]{};
    mutable double cachedStart = 1.0, cachedEnd = 0.0;
};

namespace {
inline uint32_t hashID(uint32_t id) {
    return (id * 2654435761u) & hashMask;
}
inline void invalidateCache(RedbirdSongTimeline* t) {
    t->cachedStart = 1.0;
    t->cachedEnd = 0.0;
}
bool containsID(const RedbirdSongTimeline* t, uint32_t id) {
    uint32_t slot = hashID(id);
    while (t->slotGen[slot] == t->idGen) {
        if (t->slotKey[slot] == id) return true;
        slot = (slot + 1u) & hashMask;
    }
    return false;
}
void insertID(RedbirdSongTimeline* t, uint32_t id) {
    uint32_t slot = hashID(id);
    while (t->slotGen[slot] == t->idGen) {
        slot = (slot + 1u) & hashMask;
    }
    t->slotGen[slot] = t->idGen;
    t->slotKey[slot] = id;
}
void removeID(RedbirdSongTimeline* t, uint32_t id) {
    uint32_t i = hashID(id);
    while (t->slotGen[i] == t->idGen && t->slotKey[i] != id) {
        i = (i + 1u) & hashMask;
    }
    if (t->slotGen[i] != t->idGen) return;
    uint32_t j = i;
    while (true) {
        j = (j + 1u) & hashMask;
        if (t->slotGen[j] != t->idGen) break;
        const uint32_t k = hashID(t->slotKey[j]);
        if ((i <= j) ? (k <= i || k > j) : (k <= i && k > j)) {
            t->slotKey[i] = t->slotKey[j];
            i = j;
        }
    }
    t->slotGen[i] = 0;
}
// First block starting strictly after position. Its predecessor, if any, is
// the sole possible active block because publication rejects all overlaps.
int upperBound(const RedbirdSongTimeline* t, int unit) {
    const int count = t->counts[unit];
    const double pos = t->position;
    const Block* b = t->blocks[unit];
    const int hint = t->cachedNext[unit];
    if (hint >= 0 && hint <= count) {
        if ((hint == 0 || b[hint - 1].start <= pos) && (hint == count || b[hint].start > pos)) return hint;
        if (hint < count && b[hint].start <= pos && (hint + 1 == count || b[hint + 1].start > pos)) return hint + 1;
    }
    int first = 0, last = count;
    while (first < last) {
        const int middle = first + (last - first) / 2;
        if (b[middle].start <= pos) first = middle + 1;
        else last = middle;
    }
    return first;
}
void rebuildCache(const RedbirdSongTimeline* t) {
    const double pos = t->position;
    double floorBeat = 0.0;
    double ceilingBeat = t->duration;
    for (int unit = 0; unit < unitCount; ++unit) {
        const int next = upperBound(t, unit);
        t->cachedNext[unit] = next;
        if (next < t->counts[unit]) {
            ceilingBeat = std::min(ceilingBeat, t->blocks[unit][next].start);
        }
        if (next > 0) {
            const Block& prev = t->blocks[unit][next - 1];
            if (prev.end > pos) {
                t->cachedActive[unit] = true;
                floorBeat = std::max(floorBeat, prev.start);
                ceilingBeat = std::min(ceilingBeat, prev.end);
            } else {
                t->cachedActive[unit] = false;
                floorBeat = std::max(floorBeat, prev.end);
            }
        } else {
            t->cachedActive[unit] = false;
        }
    }
    t->cachedStart = floorBeat;
    t->cachedEnd = ceilingBeat;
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
        if (++t->idGen == 0) {
            std::fill(std::begin(t->slotGen), std::end(t->slotGen), 0u);
            t->idGen = 1;
        }
        for (int& n : t->cachedNext) n = 0;
        invalidateCache(t);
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
        if (containsID(t, id)) return false;
        if (oldID != 0) removeID(t, oldID);
        insertID(t, id);
    }
    t->blocks[unit][index] = {id, pattern, start, end};
    if (index == t->counts[unit]) ++t->counts[unit];
    invalidateCache(t);
    return true;
}
void redbird_song_configure(RedbirdSongTimeline* t, bool enabled, bool loop, double duration) {
    if (!t || !std::isfinite(duration) || duration < 0 || duration > maxBeat) return;
    t->enabled = enabled;
    t->loop = loop;
    t->duration = duration;
    t->position = std::min(t->position, duration);
    invalidateCache(t);
}
void redbird_song_seek(RedbirdSongTimeline* t, double beat) {
    if (t && std::isfinite(beat)) t->position = std::clamp(beat, 0.0, t->duration);
}
void redbird_song_advance(RedbirdSongTimeline* t, double beats) {
    if (!t || !t->enabled || !std::isfinite(beats) || beats <= 0 || t->duration <= 0) return;
    if (t->loop) {
        if (beats < t->duration && t->position + beats < t->duration) {
            t->position += beats;
        } else {
            // Reduce before adding so DBL_MAX deltas cannot overflow.
            t->position = std::fmod(t->position + std::fmod(beats, t->duration), t->duration);
        }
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
    if (!(t->position >= t->cachedStart && t->position < t->cachedEnd)) rebuildCache(t);
    if (!t->cachedActive[unit]) return {};
    const Block& block = t->blocks[unit][t->cachedNext[unit] - 1];
    return {block.id, block.pattern, 1, t->position - block.start, block.start, block.end};
}
double redbird_song_next_boundary(const RedbirdSongTimeline* t) {
    if (!t || !t->enabled || ended(t)) return std::numeric_limits<double>::infinity();
    if (!(t->position >= t->cachedStart && t->position < t->cachedEnd)) rebuildCache(t);
    return t->cachedEnd;
}
}
