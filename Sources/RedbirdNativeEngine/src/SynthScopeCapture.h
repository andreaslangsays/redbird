#pragma once
#include "RedbirdNativeEngine.h"
#include <atomic>
#include <algorithm>
#include <cmath>
#include <limits>

namespace redbird {
// Single audio producer. copy() consumers may be concurrent, although the host
// serializes UI access. Atomic exchange grants exclusive ownership of pending;
// a consumer releases its slot only AFTER copying. No reader ever accesses the
// producer's working slot, and generation checks never protect float accesses.
class SynthScopeCapture {
    static_assert(std::atomic<int>::is_always_lock_free);
    static_assert(std::atomic<bool>::is_always_lock_free);
    static_assert(std::atomic<uint64_t>::is_always_lock_free);
    RedbirdScopeFrame frames_[3]{};
    std::atomic<int> pending_{-1};
    std::atomic<bool> free_[3]{{false}, {true}, {true}};
    // Bit 0: enabled; upper bits: generation. Both host toggles and audio resets
    // change the same word so concurrent invalidations cannot overwrite one another.
    std::atomic<uint64_t> control_{2};
    uint64_t observedControl_ = 2;
    int writing_ = 0;
    unsigned bucket_ = 0, remaining_ = 2, windowSamples_ = 384;
    float minimum_ = std::numeric_limits<float>::infinity();
    float maximum_ = -std::numeric_limits<float>::infinity();
    float prevSample_ = 0;
    bool triggered_ = false;
    unsigned triggerHoldoff_ = 0;
    bool enabled_ = false;
    double sampleRate_ = 48000;

    void clearWindow() noexcept {
        bucket_ = 0;
        triggered_ = false; triggerHoldoff_ = 0;
        remaining_ = (windowSamples_ + 255) / 256;
        minimum_ = std::numeric_limits<float>::infinity();
        maximum_ = -std::numeric_limits<float>::infinity();
    }
    int acquireFree() noexcept {
        for(int i=0;i<3;++i) {
            bool expected=true;
            if(free_[i].compare_exchange_strong(expected,false,std::memory_order_acquire,
                                               std::memory_order_relaxed)) return i;
        }
        return -1;
    }
public:
    // Preparation only; sample rate is immutable while callbacks run.
    void prepare(double rate) noexcept {
        sampleRate_=rate;
        windowSamples_=std::max(256u, static_cast<unsigned>(std::round(rate*.008)));
        prevSample_=0;
        clearWindow();
    }
    void setEnabled(bool enabled) noexcept {
        auto old=control_.load(std::memory_order_relaxed);
        while(bool(old&1)!=enabled) {
            const auto next=((old&~uint64_t(1))+2)|uint64_t(enabled);
            if(control_.compare_exchange_weak(old,next,std::memory_order_release,
                                              std::memory_order_relaxed)) return;
        }
    }
    // AUDIO ONLY. Invalidation never touches a consumer-owned frame.
    void reset() noexcept {
        control_.fetch_add(2,std::memory_order_acq_rel);
        beginBlock();
    }
    // Once per contiguous render span (or once for the single-sample API).
    void beginBlock() noexcept {
        const auto current=control_.load(std::memory_order_acquire);
        if(current==observedControl_) return;
        observedControl_=current; enabled_=bool(current&1);
        clearWindow();
        prevSample_=0;
        const int abandoned=pending_.exchange(-1,std::memory_order_acq_rel);
        if(abandoned>=0) free_[abandoned].store(true,std::memory_order_release);
    }
    bool enabled() const noexcept { return enabled_; }
    void push(float value) noexcept { pushSamples(&value, 1); }
    void pushSamples(const float* values, unsigned count) noexcept {
        if(!enabled_) return;
        while(count) {
            // Bounded ownership search; unavailable frames drop display work.
            if(writing_<0) { writing_=acquireFree(); if(writing_<0)return; }
            // Wait for a rising crossing, bounded to one display window so
            // silence and DC still publish. Keep the crossing sample itself.
            if(!triggered_) {
                const float current=*values;
                triggered_=(prevSample_<=0 && current>0) || ++triggerHoldoff_>=windowSamples_;
                prevSample_=current;
                if(!triggered_) { ++values; --count; continue; }
            }
            const auto take=std::min(count,remaining_);
            float low=minimum_, high=maximum_;
            for(unsigned i=0;i<take;++i) {
                low=std::min(low,values[i]); high=std::max(high,values[i]);
            }
            prevSample_=values[take-1];
            minimum_=low; maximum_=high;
            values+=take; count-=take; remaining_-=take;
            if(remaining_) return;
            auto& f=frames_[writing_];
            f.minimum[bucket_]=low; f.maximum[bucket_]=high;
            ++bucket_;
            if(bucket_ != 256) {
                remaining_=((bucket_+1)*windowSamples_+255)/256-(bucket_*windowSamples_+255)/256;
                minimum_=std::numeric_limits<float>::infinity();
                maximum_=-std::numeric_limits<float>::infinity();
                continue;
            }
            f.generation=observedControl_>>1; f.bucketCount=256;
            f.durationSeconds=double(windowSamples_)/sampleRate_;
            // Publication transfers exclusive ownership of the completed frame.
            const int abandoned=pending_.exchange(writing_,std::memory_order_acq_rel);
            writing_=abandoned>=0 ? abandoned : acquireFree();
            clearWindow();
        }
    }
    bool copy(RedbirdScopeFrame* destination) noexcept {
        if(!destination)return false;
        const int claimed=pending_.exchange(-1,std::memory_order_acq_rel);
        bool copied=false;
        if(claimed>=0) {
            *destination=frames_[claimed];
            free_[claimed].store(true,std::memory_order_release);
            copied=true;
        }
        // Linearization point for invalidation: if reset/toggle raced the copy,
        // reject it. A subsequent reset is visible at the next UI poll.
        const auto current=control_.load(std::memory_order_acquire);
        if(copied && (current&1) && destination->generation==(current>>1)) return true;
        destination->generation=current>>1; destination->bucketCount=0;
        destination->durationSeconds=0;
        return false;
    }
};
static_assert(2*sizeof(SynthScopeCapture)+2*sizeof(RedbirdScopeFrame)+2*128*sizeof(float)<=24576,
              "two captures, two UI targets and render scratch must fit 24 KiB");
} // namespace redbird
