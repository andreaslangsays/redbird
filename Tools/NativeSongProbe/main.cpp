#include "RedbirdSongTimeline.h"
#include <cassert>
#include <algorithm>
#include <ctime>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <limits>
#include <new>
#if defined(__APPLE__)
#include <malloc/malloc.h>
// dyld interposing records are supported on macOS even when the SDK omits
// Apple's convenience header.
#define DYLD_INTERPOSE(replacement, replacee) \
    __attribute__((used)) static const struct { const void* replacement; const void* replacee; } \
    interpose_##replacee __attribute__((section("__DATA,__interpose"))) = \
        {reinterpret_cast<const void*>(replacement), reinterpret_cast<const void*>(replacee)};
#endif

#if defined(REDBIRD_SONG_HEAP_GUARD)
thread_local bool guarded = false;
thread_local unsigned long allocations = 0, frees = 0;
extern "C" void rb_guard_active(int32_t enabled) { guarded = enabled != 0; }
extern "C" uint64_t rb_guard_count(int32_t kind) { return kind == 0 ? allocations : frees; }
void* operator new(std::size_t n) { if (guarded) ++allocations; if (auto p = std::malloc(n)) return p; throw std::bad_alloc(); }
void* operator new[](std::size_t n) { return ::operator new(n); }
void operator delete(void* p) noexcept { if (guarded && p) ++frees; std::free(p); }
void operator delete[](void* p) noexcept { ::operator delete(p); }
void operator delete(void* p, std::size_t) noexcept { ::operator delete(p); }
void operator delete[](void* p, std::size_t) noexcept { ::operator delete(p); }
#if defined(__APPLE__)
// Also catch direct C heap calls made by the timeline, independently of new/delete.
static void* checkedMalloc(size_t n) { if (guarded) ++allocations; return malloc_zone_malloc(malloc_default_zone(), n); }
static void checkedFree(void* p) { if (guarded && p) ++frees; malloc_zone_free(malloc_default_zone(), p); }
static void* checkedCalloc(size_t n, size_t size) { if (guarded) ++allocations; return malloc_zone_calloc(malloc_default_zone(), n, size); }
static void* checkedRealloc(void* p, size_t n) { if (guarded) { ++allocations; if(p) ++frees; } return malloc_zone_realloc(malloc_default_zone(), p, n); }
// Swift's allocator can call zone APIs directly, bypassing malloc/free symbols.
static void* checkedZoneMalloc(malloc_zone_t* zone, size_t n) { if (guarded) ++allocations; return zone->malloc(zone, n); }
static void checkedZoneFree(malloc_zone_t* zone, void* p) { if (guarded && p) ++frees; zone->free(zone, p); }
static void* checkedZoneCalloc(malloc_zone_t* zone, size_t n, size_t size) { if (guarded) ++allocations; return zone->calloc(zone, n, size); }
static void* checkedZoneRealloc(malloc_zone_t* zone, void* p, size_t n) { if (guarded) { ++allocations; if (p) ++frees; } return zone->realloc(zone, p, n); }
static void* checkedZoneMemalign(malloc_zone_t* zone, size_t alignment, size_t n) { if (guarded) ++allocations; return zone->memalign(zone, alignment, n); }
DYLD_INTERPOSE(checkedZoneMalloc, malloc_zone_malloc)
DYLD_INTERPOSE(checkedZoneFree, malloc_zone_free)
DYLD_INTERPOSE(checkedZoneCalloc, malloc_zone_calloc)
DYLD_INTERPOSE(checkedZoneRealloc, malloc_zone_realloc)
DYLD_INTERPOSE(checkedZoneMemalign, malloc_zone_memalign)
DYLD_INTERPOSE(checkedMalloc, malloc)
DYLD_INTERPOSE(checkedFree, free)
DYLD_INTERPOSE(checkedCalloc, calloc)
DYLD_INTERPOSE(checkedRealloc, realloc)
#endif
#else
extern thread_local bool guarded;
extern thread_local unsigned long allocations, frees;
static void near(double actual, double expected) { assert(std::abs(actual - expected) < 1e-10); }
static void state(RedbirdSongTimeline* t, int unit, uint32_t id, double local) {
    auto s = redbird_song_unit_state(t, unit);
    assert(s.id == id && s.active == (id != 0));
    near(s.localBeat, local);
}
int main() {
    auto t = redbird_song_create(); assert(t);
    assert(!redbird_song_enabled(t) && redbird_song_ended(t));
    assert(std::isinf(redbird_song_next_boundary(t)));
    assert(redbird_song_set_block(t, 0, 0, 1, 2, 1, 2));
    assert(redbird_song_set_block(t, 0, 1, 2, 3, 3, 1));
    assert(redbird_song_set_block(t, 1, 0, 3, 31, 0, 1.0/3));
    redbird_song_configure(t, true, false, 5);
    state(t, 0, 0, 0); state(t, 1, 3, 0);
    near(redbird_song_next_boundary(t), 1.0/3);
    redbird_song_seek(t, 1); state(t, 0, 1, 0);
    auto s = redbird_song_unit_state(t, 0); assert(s.pattern == 2); near(s.blockStart, 1); near(s.blockEnd, 3);
    redbird_song_advance(t, 1.5); state(t, 0, 1, 1.5); near(redbird_song_next_boundary(t), 3);
    redbird_song_advance(t, 0.5); state(t, 0, 2, 0); // touching intervals use right block
    redbird_song_advance(t, 1); state(t, 0, 0, 0); near(redbird_song_next_boundary(t), 5);
    redbird_song_advance(t, 100); near(redbird_song_position(t), 5); assert(redbird_song_ended(t));
    assert(std::isinf(redbird_song_next_boundary(t)));
    redbird_song_seek(t, 2); assert(!redbird_song_ended(t)); state(t, 0, 1, 1);
    redbird_song_configure(t, true, true, 5); near(redbird_song_position(t), 2);
    redbird_song_advance(t, 14); near(redbird_song_position(t), 1); state(t, 0, 1, 0);
    redbird_song_seek(t, -1); near(redbird_song_position(t), 0);
    redbird_song_advance(t, 48000.0/48000 * 120/60); near(redbird_song_position(t), 2);
    redbird_song_advance(t, 48000.0/48000 * 60/60); near(redbird_song_position(t), 3);
    redbird_song_seek(t, 1.0/6); state(t, 1, 3, 1.0/6);
    redbird_song_advance(t, 1.0/6); state(t, 1, 0, 0);
    redbird_song_seek(t, 4); redbird_song_configure(t, true, false, 2); near(redbird_song_position(t), 2); assert(redbird_song_ended(t));
    redbird_song_configure(t, false, false, 5); state(t, 0, 0, 0); assert(std::isinf(redbird_song_next_boundary(t)));
    redbird_song_configure(t, true, false, 5);
    const double nan = std::numeric_limits<double>::quiet_NaN(), inf = std::numeric_limits<double>::infinity();
    redbird_song_seek(t, nan); near(redbird_song_position(t), 2);
    redbird_song_advance(t, nan); redbird_song_advance(t, inf); redbird_song_advance(t, -1); near(redbird_song_position(t), 2);
    redbird_song_configure(t, true, false, nan); near(redbird_song_position(t), 2);
    assert(!redbird_song_set_block(t, -1, 0, 4, 0, 0, 1));
    assert(!redbird_song_set_block(t, 4, 0, 4, 0, 0, 1));
    assert(!redbird_song_set_block(t, 2, 1, 4, 0, 0, 1));
    assert(!redbird_song_set_block(t, 2, 0, 0, 0, 0, 1));
    assert(!redbird_song_set_block(t, 2, 0, 1, 0, 0, 1)); // duplicate across units
    assert(!redbird_song_set_block(t, 2, 0, 4, 32, 0, 1));
    assert(!redbird_song_set_block(t, 2, 0, 4, 0, nan, 1));
    assert(!redbird_song_set_block(t, 2, 0, 4, 0, 0, inf));
    assert(!redbird_song_set_block(t, 2, 0, 4, 0, -1, 1));
    assert(!redbird_song_set_block(t, 2, 0, 4, 0, 0, 0));
    assert(!redbird_song_set_block(t, 2, 0, 4, 0, 65536, 1));
    assert(!redbird_song_set_block(t, 2, 0, 4, 0, 32768, 1e-20)); // positive but collapsed in Double
    assert(!redbird_song_set_block(t, 0, 1, 2, 3, 2, 1)); // overlap predecessor
    assert(!redbird_song_set_block(t, 0, 0, 1, 2, 1, 3)); // overlap successor
    redbird_song_seek(t, 3); state(t, 0, 2, 0); // rejected edits preserve old block
    assert(redbird_song_set_block(t, 0, 1, 10, 3, 3, 1)); // replace an ID
    assert(redbird_song_set_block(t, 2, 0, 2, 0, 0, 1)); // replaced ID becomes reusable
    assert(!redbird_song_set_block(t, 3, 0, 10, 0, 0, 1)); // replacement remains globally unique
    redbird_song_clear_blocks(t); redbird_song_configure(t, true, true, 0);
    assert(redbird_song_ended(t)); state(t, 0, 0, 0);
    redbird_song_advance(t, 100); near(redbird_song_position(t), 0);
    assert(std::isinf(redbird_song_next_boundary(t)));
    assert(redbird_song_set_block(t, 0, 0, 1, 0, 65535, 1));
    redbird_song_clear_blocks(t);
    // Deliberately unsorted IDs; remove first/last from the sorted global index.
    assert(redbird_song_set_block(t, 0, 0, 400, 0, 0, 1));
    assert(redbird_song_set_block(t, 0, 1, 1, 0, 1, 1));
    assert(redbird_song_set_block(t, 0, 2, 200, 0, 2, 1));
    assert(redbird_song_set_block(t, 0, 3, UINT32_MAX, 0, 3, 1));
    assert(redbird_song_set_block(t, 1, 0, 99, 0, 0, 1));
    assert(redbird_song_set_block(t, 0, 1, 77, 0, 1, 1));
    assert(redbird_song_set_block(t, 2, 0, 1, 0, 0, 1));
    assert(redbird_song_set_block(t, 0, 3, 88, 0, 3, 1));
    assert(redbird_song_set_block(t, 2, 1, UINT32_MAX, 0, 1, 1));
    assert(redbird_song_set_block(t, 0, 0, 400, 31, 0, 1));
    assert(!redbird_song_set_block(t, 0, 0, 500, 0, -1, 1));
    assert(redbird_song_set_block(t, 3, 0, 500, 0, 0, 1));
    assert(!redbird_song_set_block(t, 3, 0, 99, 0, 0, 1));
    assert(!redbird_song_set_block(t, 3, 1, 500, 0, 1, 1));
    redbird_song_configure(t, true, false, 5); redbird_song_seek(t, 0);
    state(t, 3, 500, 0); assert(redbird_song_unit_state(t, 0).pattern == 31);
    redbird_song_clear_blocks(t);
    // Compare 4,000 arbitrary replacements against an independent uniqueness scan.
    uint32_t expectedIDs[1024]{};
    for (int u = 0; u < 4; ++u) for (int i = 0; i < 256; ++i) {
        expectedIDs[u*256+i] = 1024-u*256-i;
        assert(redbird_song_set_block(t, u, i, expectedIDs[u*256+i], 0, i*2, 1));
    }
    uint32_t random = 0x12345678;
    int acceptedReplacements = 0, rejectedReplacements = 0;
    for (int turn = 0; turn < 4000; ++turn) {
        random = random * 1664525u + 1013904223u;
        int slot = int((random >> 16) % 1024);
        random = random * 1664525u + 1013904223u;
        uint32_t id = 1 + (random >> 12) % 4096;
        bool duplicate = false;
        for (int other = 0; other < 1024; ++other) if (other != slot && expectedIDs[other] == id) duplicate = true;
        bool accepted = redbird_song_set_block(t, slot/256, slot%256, id, 0, (slot%256)*2, 1);
        assert(accepted == !duplicate);
        if (accepted) { expectedIDs[slot] = id; ++acceptedReplacements; }
        else ++rejectedReplacements;
        redbird_song_configure(t, true, false, 512); redbird_song_seek(t, (slot%256)*2);
        assert(redbird_song_unit_state(t, slot/256).id == expectedIDs[slot]);
    }
    assert(acceptedReplacements > 1000 && rejectedReplacements > 100);
    redbird_song_clear_blocks(t);
    for(int unit=0; unit<4; ++unit) for(int i=0; i<256; ++i)
        assert(redbird_song_set_block(t, unit, i, 1+unit*256+i, i%32, i*2, 1));
    assert(!redbird_song_set_block(t, 0, 256, 2000, 0, 512, 1));
    redbird_song_configure(t, true, true, 512);
    // Snapshot adoption must leave most of a 96-kHz/64-frame callback for DSP.
    // Thread CPU time measures work independently of scheduler descheduling.
    auto threadMilliseconds = [] {
        timespec time{}; clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time);
        return time.tv_sec * 1000.0 + time.tv_nsec / 1000000.0;
    };
    (void)threadMilliseconds();
    double reloadCPU[128]{};
    guarded = true;
    for (int repeat = 0; repeat < 128; ++repeat) {
        const double before = threadMilliseconds();
        redbird_song_clear_blocks(t);
        for(int unit=0; unit<4; ++unit) for(int i=0; i<256; ++i)
            assert(redbird_song_set_block(t, unit, i, repeat % 2 == 0 ? 1024-unit*256-i : 1+unit*256+i, i%32, i*2, 1));
        redbird_song_configure(t, true, true, 512);
        reloadCPU[repeat] = threadMilliseconds() - before;
    }
    guarded = false;
    std::sort(reloadCPU, reloadCPU + 128);
    std::fprintf(stderr, "Song 1024-block reload thread CPU: median %.3f, p99 %.3f ms; budget %.3f ms\n", reloadCPU[64], reloadCPU[126], (64.0 / 96000 * 1000) / 4);
    // Sanitizer instrumentation is for memory correctness, not CPU budgeting.
#if !__has_feature(address_sanitizer) && !__has_feature(undefined_behavior_sanitizer)
    assert(reloadCPU[126] < (64.0 / 96000 * 1000) / 4);
#endif
    redbird_song_seek(t, 0);
    // Warm libc's math/time machinery before entering the render-equivalent guard.
    redbird_song_advance(t, 512.125); redbird_song_seek(t, 0);
    auto start = std::chrono::steady_clock::now();
    guarded = true;
    double checksum=0;
    for(int i=0; i<1000000; ++i) {
        for(int unit=0; unit<4; ++unit) checksum += redbird_song_unit_state(t, unit).id;
        checksum += redbird_song_next_boundary(t);
        redbird_song_advance(t, 1.0/48);
        if(i%1000 == 0) {
            redbird_song_seek(t, (i%512));
            redbird_song_configure(t, true, true, 512);
            assert(redbird_song_set_block(t, 0, 0, 1, 0, 0, 1));
        }
    }
    redbird_song_clear_blocks(t); // publication reload is also fixed-capacity
    guarded = false;
    auto ns=std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now()-start).count();
    assert(allocations == 0 && frees == 0 && checksum > 0);
    std::printf("Song timeline PASS: 4x256, 1M iterations, %.1f ns/iteration; guarded allocations=%lu frees=%lu; checksum=%.0f\n", ns/1000000.0, allocations, frees, checksum);
    redbird_song_destroy(t);
}

#endif // REDBIRD_SONG_HEAP_GUARD
