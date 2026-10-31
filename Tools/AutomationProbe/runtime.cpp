#include "RedbirdAutomation.h"
#include <cassert>
#include <vector>
#include <thread>
#include <atomic>
static void basicCapture() {
  auto *r = redbird_automation_create();
  redbird_automation_configure(r, 31, 1, 1);
  redbird_automation_begin_segment(r, 0, true);
  redbird_automation_manual(r, 0, 0, .4f);
  redbird_automation_finish(r, 1);
  redbird_automation_complete_segment(r, 1, false);
  RedbirdAutomationEvent e[8];
  auto n = redbird_automation_drain(r, e, 8, UINT64_MAX);
  assert(n == 3);
  assert(e[0].kind == 0 && e[1].kind == 1 && e[2].kind == 2);
  assert(e[1].beat == 0 && e[1].baseValue == 0 && e[1].value == .4f);
  redbird_automation_destroy(r);
}
static void denseSeekAndLatch() {
  auto *r = redbird_automation_create();
  redbird_automation_configure(r, 31, 3, 1);
  uint64_t ack[5]{};
  auto *b = redbird_automation_bank_create(1, 1, ack);
  std::vector<double> beat(262144);
  std::vector<float> val(262144);
  for (unsigned i = 0; i < beat.size(); i++) {
    beat[i] = double(i) / 262144;
    val[i] = float(i) / 262144;
  }
  assert(redbird_automation_bank_lane(b, 0, 0, .1f, beat.data(), val.data(),
                                      262144));
  assert(
      !redbird_automation_bank_lane(b, 1, 1, .1f, beat.data(), val.data(), 1));
  assert(redbird_automation_publish(r, b));
  redbird_automation_begin_segment(r, .5, true);
  uint32_t p[256];
  float v[256];
  auto n = redbird_automation_due(r, .5, p, v);
  assert(n == 1 && v[0] == .5f);
  redbird_automation_manual(r, 0, 0, .8f);
  redbird_automation_manual(r, 1, 1, .3f);
  assert(redbird_automation_due(r, .75, p, v) == 0);
  redbird_automation_configure(r, 31, 1, 1);
  redbird_automation_begin_segment(r, .75, true);
  RedbirdAutomationEvent e[16];
  n = redbird_automation_drain(r, e, 16, UINT64_MAX);
  assert(n == 5 && e[4].owner == 1 && e[4].kind == 2);
  ack[1] = e[4].takeID;
  auto *next = redbird_automation_bank_create(1, 2, ack);
  assert(redbird_automation_publish(r, next));
  redbird_automation_begin_segment(r, .75, true);
  redbird_automation_complete_segment(r, .75, true);
  RedbirdAutomationStatus s{};
  assert(redbird_automation_status(r, &s));
  assert(s.activeMask == 1 && s.pendingMask == 0 &&
         (s.latchedParameterBits[0] & 1));
  redbird_automation_finish(r, 1);
  redbird_automation_collect(r);
  redbird_automation_destroy(r);
}
static void overflowTerminals() {
  auto *r = redbird_automation_create();
  redbird_automation_configure(r, 31, 31, 1);
  redbird_automation_begin_segment(r, 0, true);
  for (unsigned p = 0; p < 5; p++)
    redbird_automation_manual(r, p, p, .2f);
  for (unsigned i = 0; i < 5000; i++)
    redbird_automation_manual(r, 0, 0, i % 2 ? .3f : .4f);
  redbird_automation_complete_segment(r, 1, true);
  RedbirdAutomationEvent e[4096];
  auto n = redbird_automation_drain(r, e, 4096, UINT64_MAX);
  assert(n <= 4096);
  unsigned ends = 0, overflows = 0;
  for (unsigned i = 0; i < n; i++) {
    ends += e[i].kind == 2;
    overflows += e[i].kind == 3;
  }
  assert(ends == 5 && overflows == 1);
  RedbirdAutomationStatus s{};
  assert(redbird_automation_status(r, &s));
  assert(s.armedMask == 0 && s.activeMask == 0 && s.pendingMask == 31 &&
         s.overflowCount == 1);
  redbird_automation_begin_segment(r, 1, true);
  assert(redbird_automation_armed(r) == 0);
  redbird_automation_destroy(r);
}
static void manualChangesAndFreshRestart() {
  auto *r = redbird_automation_create();
  uint64_t ack[5]{};
  double beats[]{0, 1}; float values[]{.4f, .6f};
  redbird_automation_configure(r, 1, 0, 1);
  auto *bank = redbird_automation_bank_create(1, 1, ack);
  assert(redbird_automation_bank_lane(bank, 0, 0, .2f, beats, values, 2));
  assert(redbird_automation_publish(r, bank));
  redbird_automation_begin_segment(r, 0, true);
  uint32_t p[256]; float v[256];
  assert(redbird_automation_due(r, 0, p, v) == 1);
  redbird_automation_manual(r, 0, 0, .5f);
  assert(redbird_automation_due(r, .25, p, v) == 0);
  assert(redbird_automation_due(r, 1, p, v) == 1 && v[0] == .6f);
  redbird_automation_finish(r, 1);
  redbird_automation_configure(r, 1, 1, 1);
  redbird_automation_begin_segment(r, 1, false);
  redbird_automation_begin_segment(r, 0, true);
  assert(redbird_automation_armed(r) == 1);
  redbird_automation_destroy(r);
}
static void concurrentGenerationHandoff() {
  auto *r = redbird_automation_create();
  std::atomic<bool> done{false};
  std::thread audio([&] {
    while (!done.load()) {
      redbird_automation_begin_segment(r, 0, false);
      redbird_automation_complete_segment(r, 0, false);
    }
  });
  uint64_t ack[5]{};
  for (uint64_t generation = 1; generation <= 2000; ++generation) {
    redbird_automation_configure(r, 1, 0, generation);
    auto *bank = redbird_automation_bank_create(generation, generation, ack);
    assert(redbird_automation_publish(r, bank));
    if (generation % 32 == 0) redbird_automation_collect(r);
  }
  RedbirdAutomationStatus status{};
  bool adopted = false;
  for (unsigned retry = 0; retry < 1000000; ++retry) {
    if (redbird_automation_status(r, &status) && status.generation == 2000 && status.adoptedRevision == 2000) { adopted = true; break; }
    std::this_thread::yield();
  }
  done.store(true); audio.join();
  assert(adopted);
  redbird_automation_collect(r);
  redbird_automation_destroy(r);
}
int main() {
  manualChangesAndFreshRestart();
  concurrentGenerationHandoff();
  basicCapture();
  denseSeekAndLatch();
  overflowTerminals();
}
