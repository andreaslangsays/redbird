#ifndef REDBIRD_AUTOMATION_H
#define REDBIRD_AUTOMATION_H
#include <stdbool.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct RedbirdAutomation RedbirdAutomation;
typedef struct RedbirdAutomationBank RedbirdAutomationBank;
typedef struct RedbirdAutomationEvent {
  uint64_t sequence, generation, takeID, blockSequence;
  double beat;
  float value, baseValue;
  uint32_t parameter;
  uint8_t kind, owner, reason;
} RedbirdAutomationEvent;
typedef struct RedbirdAutomationStatus {
  uint64_t generation, adoptedRevision, completedBlockSequence,
      appliedConfigurationRevision;
  double beat;
  uint8_t playingSong, armedMask, activeMask, pendingMask;
  uint64_t overflowCount;
  float currentValues[256];
  uint64_t latchedParameterBits[4];
} RedbirdAutomationStatus;
RedbirdAutomation *redbird_automation_create(void);
void redbird_automation_destroy(RedbirdAutomation *);
RedbirdAutomationBank *
redbird_automation_bank_create(uint64_t generation, uint64_t revision,
                               const uint64_t *acknowledgements);
bool redbird_automation_bank_lane(RedbirdAutomationBank *, uint32_t parameter,
                                  uint8_t owner, float base,
                                  const double *beats, const float *values,
                                  uint32_t count);
void redbird_automation_bank_destroy(RedbirdAutomationBank *);
bool redbird_automation_publish(RedbirdAutomation *, RedbirdAutomationBank *);
void redbird_automation_collect(RedbirdAutomation *);
void redbird_automation_configure(RedbirdAutomation *, uint8_t enabled,
                                  uint8_t armed, uint64_t generation);
uint64_t redbird_automation_configuration_revision(RedbirdAutomation *);
void redbird_automation_begin_segment(RedbirdAutomation *, double beat,
                                      bool playingSong);
void redbird_automation_complete_segment(RedbirdAutomation *, double beat,
                                         bool playingSong);
void redbird_automation_manual(RedbirdAutomation *, uint32_t parameter,
                               uint8_t owner, float value);
void redbird_automation_value(RedbirdAutomation *, uint32_t parameter,
                              float value);
void redbird_automation_finish(RedbirdAutomation *, uint8_t reason);
/* Returns at most one latest due value per lane, including chase after
 * discontinuity. */
uint32_t redbird_automation_due(RedbirdAutomation *, double beat,
                                uint32_t *parameters, float *values);
double redbird_automation_next_beat(RedbirdAutomation *, double beat);
uint8_t redbird_automation_armed(RedbirdAutomation *);
uint32_t redbird_automation_drain(RedbirdAutomation *, RedbirdAutomationEvent *,
                                  uint32_t capacity, uint64_t through);
bool redbird_automation_status(RedbirdAutomation *, RedbirdAutomationStatus *);
#ifdef __cplusplus
}
#endif
#endif
