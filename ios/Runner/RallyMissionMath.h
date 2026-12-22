#pragma once
#include <math.h>
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Pure C11 deterministic helpers for the Phase 5 mission & open-world event system.
// No UIKit, ARKit, wall-clock or heap allocations.

typedef enum {
  RRMissionAvailable = 0,
  RRMissionOffered   = 1,
  RRMissionAccepted  = 2,
  RRMissionActive    = 3,
  RRMissionPaused    = 4,
  RRMissionCompleted = 5,
  RRMissionFailed    = 6,
  RRMissionCancelled = 7
} RRMissionLifecycle;

static inline bool rrMissionTransitionAllowed(int fromState, int toState) {
  if (fromState == toState) return false;
  switch (fromState) {
    case RRMissionAvailable:
      return toState == RRMissionOffered || toState == RRMissionCancelled;
    case RRMissionOffered:
      return toState == RRMissionAccepted || toState == RRMissionAvailable || toState == RRMissionCancelled;
    case RRMissionAccepted:
      return toState == RRMissionActive || toState == RRMissionPaused || toState == RRMissionCancelled;
    case RRMissionActive:
      return toState == RRMissionPaused || toState == RRMissionCompleted ||
             toState == RRMissionFailed || toState == RRMissionCancelled;
    case RRMissionPaused:
      return toState == RRMissionActive || toState == RRMissionFailed || toState == RRMissionCancelled;
    case RRMissionCompleted:
      return false;
    case RRMissionFailed:
      return toState == RRMissionAccepted || toState == RRMissionAvailable || toState == RRMissionCancelled;
    case RRMissionCancelled:
      return toState == RRMissionAvailable;
    default:
      return false;
  }
}

static inline float rrMissionDifficultyScale(int difficulty) {
  switch (difficulty) {
    case 1: return 1.35f; // Easy: generous time budget
    case 2: return 1.05f; // Medium: balanced
    case 3: return 0.85f; // Hard: tight
    default: return 1.05f;
  }
}

// Compute a realistic time limit (seconds) on miniature AR scale from a verified drivable path.
// Accounts for launch/acceleration overhead, turns, obstacles and difficulty tier.
static inline double rrMissionTimeLimit(float pathMetres, float vehicleTopSpeed,
                                        int turns, int obstacles, int difficulty) {
  if (!isfinite(pathMetres) || pathMetres < 0.0f) return 0.0;
  float safeSpeed = (isfinite(vehicleTopSpeed) && vehicleTopSpeed > 0.05f) ? vehicleTopSpeed : 0.35f;
  float cruise = safeSpeed * 0.62f;
  if (cruise < 0.06f) cruise = 0.06f;
  int clampedTurns = turns < 0 ? 0 : (turns > 24 ? 24 : turns);
  int clampedObstacles = obstacles < 0 ? 0 : (obstacles > 24 ? 24 : obstacles);

  double travel = (double)pathMetres / (double)cruise;
  double launchOverhead = 6.0;
  double turnPenalty = (double)clampedTurns * 2.2;
  double obstaclePenalty = (double)clampedObstacles * 1.4;
  double raw = (travel + launchOverhead + turnPenalty + obstaclePenalty) * (double)rrMissionDifficultyScale(difficulty);
  if (raw < 18.0) raw = 18.0;
  if (raw > 240.0) raw = 240.0;
  return raw;
}

// Anti-cheat motion plausibility check: rejects NaN, teleport jumps and excessive speed spikes.
static inline bool rrMissionStepPlausible(float displacement, double dt, float maxSpeed) {
  if (!isfinite(displacement) || displacement < 0.0f) return false;
  if (!isfinite(dt) || dt < 0.0 || dt > 1.0) return false;
  if (!isfinite(maxSpeed) || maxSpeed <= 0.0f) return false;
  if (dt == 0.0) return displacement <= 0.008f;
  float allowed = (float)(maxSpeed * dt * 2.25) + 0.06f;
  if (allowed > 0.45f) allowed = 0.45f;
  return displacement <= allowed;
}

// Progression levels per mission giver: L1=0, L2=3, L3=8, L4=15, L5=25 completed missions.
static inline int rrMissionGiverLevel(int completed) {
  if (completed >= 25) return 5;
  if (completed >= 15) return 4;
  if (completed >= 8)  return 3;
  if (completed >= 3)  return 2;
  return 1;
}

// Bounded 64-entry ring buffer preventing duplicate reward payouts.
enum { RRMissionRewardLedgerCapacity = 64 };

typedef struct {
  uint64_t keys[RRMissionRewardLedgerCapacity];
  int count;
  int cursor;
} RRMissionRewardLedger;

static inline bool rrMissionRewardContains(const RRMissionRewardLedger *ledger, uint64_t key) {
  if (!ledger || key == 0) return false;
  int limit = ledger->count < RRMissionRewardLedgerCapacity ? ledger->count : RRMissionRewardLedgerCapacity;
  for (int i = 0; i < limit; ++i) {
    if (ledger->keys[i] == key) return true;
  }
  return false;
}

static inline bool rrMissionRewardClaim(RRMissionRewardLedger *ledger, uint64_t key) {
  if (!ledger || key == 0) return false;
  if (rrMissionRewardContains(ledger, key)) return false;
  ledger->keys[ledger->cursor] = key;
  ledger->cursor = (ledger->cursor + 1) % RRMissionRewardLedgerCapacity;
  if (ledger->count < RRMissionRewardLedgerCapacity) {
    ledger->count += 1;
  }
  return true;
}

static inline bool rrWorldEventAllowed(double activePlayTime, double nextAllowedTime,
                                       bool hasActiveMission, bool raceActive,
                                       int wantedStars, bool visitingBuilding,
                                       bool hasActiveEvent) {
  if (!isfinite(activePlayTime) || !isfinite(nextAllowedTime)) return false;
  if (hasActiveMission || raceActive || wantedStars > 0 || visitingBuilding || hasActiveEvent) {
    return false;
  }
  return activePlayTime >= nextAllowedTime;
}

#ifdef __cplusplus
}
#endif
