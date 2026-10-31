#include "RedbirdAutomation.h"
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstring>
#include <limits>
#include <vector>
struct Lane {
  uint32_t parameter;
  uint8_t owner;
  float base;
  std::vector<double> beats;
  std::vector<float> values;
};
struct RedbirdAutomationBank {
  uint64_t generation, revision;
  uint64_t ack[5];
  std::vector<Lane> lanes;
  std::atomic<unsigned> refs{0};
  uint32_t points = 0;
};
struct RedbirdAutomation {
  std::atomic<RedbirdAutomationBank *> pending{nullptr};
  RedbirdAutomationBank *active = nullptr;
  std::vector<RedbirdAutomationBank *> owned;
  std::atomic<uint64_t> configSeq{0}, configGeneration{0};
  std::atomic<unsigned> configMask{0};
  uint64_t appliedConfig = UINT64_MAX;
  uint8_t owners[256]{};
  uint64_t generation = 0, revision = 0, block = 1, sequence = 0, nextTake = 0,
           overflow = 0;
  uint8_t enabled = 0, armed = 0, activeMask = 0, pendingMask = 0;
  bool playing = false, chase = true;
  double beat = 0, lastBeat = -1;
  uint64_t take[5]{}, latched[4]{};
  uint32_t appliedPoint[256]{};
  float current[256]{};
  RedbirdAutomationEvent events[4096]{};
  std::atomic<uint32_t> write{0}, read{0};
  std::atomic<uint64_t> statusSeq{0};
  std::atomic<uint64_t>
      statusWords[(sizeof(RedbirdAutomationStatus) + 7) / 8]{};
};
static void emit(RedbirdAutomation *r, uint8_t kind, uint8_t owner,
                 uint32_t parameter, float value, float base, uint8_t reason) {
  auto w = r->write.load(std::memory_order_relaxed);
  r->events[w % 4096] = {
      ++r->sequence, r->generation, r->take[owner], r->block, r->beat, value,
      base,          parameter,     kind,           owner,    reason};
  r->write.store(w + 1, std::memory_order_release);
}
static void finishOwner(RedbirdAutomation *r, int o, uint8_t reason) {
  if (r->activeMask & (1 << o)) {
    emit(r, 2, o, 0, 0, 0, reason);
    r->activeMask &= ~(1 << o);
    r->pendingMask |= 1 << o;
  }
}
RedbirdAutomation *redbird_automation_create() { return new RedbirdAutomation; }
void redbird_automation_destroy(RedbirdAutomation *r) {
  for (auto *b : r->owned)
    delete b;
  delete r;
}
RedbirdAutomationBank *redbird_automation_bank_create(uint64_t g, uint64_t v,
                                                      const uint64_t *a) {
  auto *b = new RedbirdAutomationBank;
  b->generation = g;
  b->revision = v;
  std::copy(a, a + 5, b->ack);
  return b;
}
bool redbird_automation_bank_lane(RedbirdAutomationBank *b, uint32_t p,
                                  uint8_t o, float base, const double *beats,
                                  const float *values, uint32_t n) {
  if (p >= 256 || o >= 5 || b->lanes.size() >= 256 || b->points + n > 262144 ||
      !std::isfinite(base))
    return false;
  for (auto &l : b->lanes)
    if (l.parameter == p)
      return false;
  for (unsigned i = 0; i < n; i++)
    if (!std::isfinite(beats[i]) || beats[i] < 0 || !std::isfinite(values[i]) ||
        (i && beats[i] < beats[i - 1]))
      return false;
  Lane l{p, o, base, {}, {}};
  if (n) {
    l.beats.assign(beats, beats + n);
    l.values.assign(values, values + n);
  }
  b->lanes.push_back(std::move(l));
  b->points += n;
  return true;
}
void redbird_automation_bank_destroy(RedbirdAutomationBank *b) { delete b; }
bool redbird_automation_publish(RedbirdAutomation *r,
                                RedbirdAutomationBank *b) {
  if (b->generation != r->configGeneration.load(std::memory_order_acquire))
    return false;
  r->owned.push_back(b);
  b->refs.store(1);
  if (auto *old = r->pending.exchange(b, std::memory_order_acq_rel))
    old->refs.fetch_sub(1, std::memory_order_release);
  return true;
}
void redbird_automation_collect(RedbirdAutomation *r) {
  r->owned.erase(std::remove_if(r->owned.begin(), r->owned.end(),
                                [](auto *b) {
                                  if (b->refs.load(std::memory_order_acquire) ==
                                      0) {
                                    delete b;
                                    return true;
                                  }
                                  return false;
                                }),
                 r->owned.end());
}
void redbird_automation_configure(RedbirdAutomation *r, uint8_t e, uint8_t a,
                                  uint64_t g) {
  r->configSeq.fetch_add(1);
  r->configGeneration.store(g);
  r->configMask.store((e & 31) | ((a & 31) << 8));
  r->configSeq.fetch_add(1, std::memory_order_release);
}
uint64_t redbird_automation_configuration_revision(RedbirdAutomation *r) {
  return r->configSeq.load(std::memory_order_acquire);
}
void redbird_automation_finish(RedbirdAutomation *r, uint8_t reason) {
  for (int o = 0; o < 5; o++)
    finishOwner(r, o, reason);
  r->armed = 0;
  // Stop/seek/end closes the outgoing transport before a fresh arm is adopted.
  // Overflow closes capture only; Song playback continues.
  if (reason == 1 || reason == 2 || reason == 4)
    r->playing = false;
}
void redbird_automation_begin_segment(RedbirdAutomation *r, double beat,
                                      bool playing) {
  r->beat = beat;
  auto s = r->configSeq.load(std::memory_order_acquire);
  auto g = r->configGeneration.load();
  auto m = r->configMask.load();
  if (s != r->appliedConfig && !(s & 1) &&
      s == r->configSeq.load(std::memory_order_acquire)) {
    r->appliedConfig = s;
    if (g != r->generation) {
      redbird_automation_finish(r, 4);
      r->generation = g;
      if (r->active) {
        r->active->refs.fetch_sub(1, std::memory_order_release);
        r->active = nullptr;
      }
      r->revision = 0;
      r->lastBeat = beat;
      r->pendingMask = 0;
      std::fill(r->latched, r->latched + 4, 0);
      r->chase = true;
    }
    auto armed = uint8_t(m >> 8);
    for (int o = 0; o < 5; o++)
      if ((r->armed & (1 << o)) && !(armed & (1 << o)))
        finishOwner(r, o, 0);
    if (r->enabled != (m & 31))
      r->chase = true;
    r->enabled = m & 31;
    r->armed = armed;
  }
  if (auto *b = r->pending.exchange(nullptr, std::memory_order_acq_rel)) {
    if (b->generation == r->generation) {
      if (r->active)
        r->active->refs.fetch_sub(1, std::memory_order_release);
      r->active = b;
      r->revision = b->revision;
      r->chase = true;
      for (int o = 0; o < 5; o++)
        if ((r->pendingMask & (1 << o)) && b->ack[o] == r->take[o]) {
          r->pendingMask &= ~(1 << o);
          for (unsigned p = 0; p < 256; p++)
            if (r->owners[p] == o)
              r->latched[p / 64] &= ~(uint64_t(1) << (p % 64));
        }
    } else if (b->generation > r->generation) {
      // Host may configure+publish after this segment read its configuration.
      // Keep the future bank pending for the next segment. If a newer
      // publication already won the mailbox, that newer bank supersedes this
      // one safely.
      RedbirdAutomationBank *empty = nullptr;
      if (!r->pending.compare_exchange_strong(empty, b,
                                              std::memory_order_acq_rel))
        b->refs.fetch_sub(1, std::memory_order_release);
    } else {
      b->refs.fetch_sub(1, std::memory_order_release);
    }
  }
  if (r->playing && !playing)
    redbird_automation_finish(r, 1);
  if (beat < r->lastBeat) {
    // Stopped→Play may legitimately restart an ended Song at zero with fresh
    // arms.
    if (r->playing && playing)
      redbird_automation_finish(r, 4);
    r->chase = true;
  }
  if (playing && !r->playing)
    r->chase = true;
  r->playing = playing;
}
void redbird_automation_value(RedbirdAutomation *r, uint32_t p, float v) {
  if (p < 256)
    r->current[p] = v;
}
void redbird_automation_manual(RedbirdAutomation *r, uint32_t p, uint8_t o,
                               float v) {
  if (p >= 256 || o >= 5 || v == r->current[p])
    return;
  float base = r->current[p];
  if (r->playing && (r->armed & (1 << o)) && !(r->pendingMask & (1 << o))) {
    auto used = r->write.load(std::memory_order_relaxed) -
                r->read.load(std::memory_order_acquire);
    if (used >= 4090 - 1) {
      ++r->overflow;
      emit(r, 3, o, p, v, base, 3);
      redbird_automation_finish(r, 3);
    } else {
      if (!(r->activeMask & (1 << o))) {
        r->take[o] = ++r->nextTake;
        r->activeMask |= 1 << o;
        emit(r, 0, o, p, v, base, 0);
      }
      r->owners[p] = o;
      r->latched[p / 64] |= uint64_t(1) << (p % 64);
      emit(r, 1, o, p, v, base, 0);
    }
  }
  r->current[p] = v;
}
uint32_t redbird_automation_due(RedbirdAutomation *r, double beat, uint32_t *p,
                                float *v) {
  uint32_t n = 0;
  if (r->playing && r->active)
    for (auto &l : r->active->lanes) {
      if (!(r->enabled & (1 << l.owner)) ||
          (r->latched[l.parameter / 64] & (uint64_t(1) << (l.parameter % 64))))
        continue;
      auto it = std::upper_bound(l.beats.begin(), l.beats.end(), beat);
      float value = it == l.beats.begin()
                        ? l.base
                        : l.values[size_t(it - l.beats.begin() - 1)];
      const auto point = uint32_t(it - l.beats.begin());
      // Manual changes between stored points remain audible until the next
      // point. Tracking the point cursor also prevents held exclusive routes
      // fighting.
      if (r->chase || point != r->appliedPoint[l.parameter]) {
        r->appliedPoint[l.parameter] = point;
        p[n] = l.parameter;
        v[n++] = value;
        r->current[l.parameter] = value;
      }
    }
  r->chase = false;
  r->lastBeat = beat;
  return n;
}
double redbird_automation_next_beat(RedbirdAutomation *r, double beat) {
  double next = std::numeric_limits<double>::infinity();
  if (r->playing && r->active)
    for (auto &l : r->active->lanes)
      if ((r->enabled & (1 << l.owner)) &&
          !(r->latched[l.parameter / 64] &
            (uint64_t(1) << (l.parameter % 64)))) {
        auto i = std::upper_bound(l.beats.begin(), l.beats.end(), beat);
        if (i != l.beats.end())
          next = std::min(next, *i);
      }
  return next;
}
uint8_t redbird_automation_armed(RedbirdAutomation *r) { return r->armed; }
uint32_t redbird_automation_drain(RedbirdAutomation *r,
                                  RedbirdAutomationEvent *out, uint32_t cap,
                                  uint64_t through) {
  auto rd = r->read.load(std::memory_order_relaxed),
       w = r->write.load(std::memory_order_acquire);
  uint32_t n = 0;
  while (rd != w && n < cap) {
    auto &e = r->events[rd % 4096];
    if (e.blockSequence > through)
      break;
    out[n++] = e;
    ++rd;
  }
  r->read.store(rd, std::memory_order_release);
  return n;
}
void redbird_automation_complete_segment(RedbirdAutomation *r, double beat,
                                         bool playing) {
  r->beat = beat;
  RedbirdAutomationStatus s{};
  s.appliedConfigurationRevision = r->appliedConfig;
  s.generation = r->generation;
  s.adoptedRevision = r->revision;
  s.completedBlockSequence = r->block++;
  s.beat = beat;
  s.playingSong = playing;
  s.armedMask = r->armed;
  s.activeMask = r->activeMask;
  s.pendingMask = r->pendingMask;
  s.overflowCount = r->overflow;
  std::copy(r->current, r->current + 256, s.currentValues);
  std::copy(r->latched, r->latched + 4, s.latchedParameterBits);
  uint64_t words[(sizeof(s) + 7) / 8]{};
  std::memcpy(words, &s, sizeof(s));
  r->statusSeq.fetch_add(1, std::memory_order_acq_rel);
  for (size_t i = 0; i < sizeof(words) / 8; i++)
    r->statusWords[i].store(words[i], std::memory_order_relaxed);
  r->statusSeq.fetch_add(1, std::memory_order_release);
}
bool redbird_automation_status(RedbirdAutomation *r,
                               RedbirdAutomationStatus *out) {
  uint64_t words[(sizeof(*out) + 7) / 8];
  for (int retry = 0; retry < 3; retry++) {
    auto s = r->statusSeq.load(std::memory_order_acquire);
    if (s & 1)
      continue;
    for (size_t i = 0; i < sizeof(words) / 8; i++)
      words[i] = r->statusWords[i].load(std::memory_order_relaxed);
    // Keep the payload reads before sequence validation on weakly ordered CPUs.
    std::atomic_thread_fence(std::memory_order_acquire);
    if (s == r->statusSeq.load(std::memory_order_acquire)) {
      std::memcpy(out, words, sizeof(*out));
      return s != 0;
    }
  }
  return false;
}
