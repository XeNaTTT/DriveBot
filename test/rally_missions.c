#include "../ios/Runner/RallyMissionMath.h"
#include <stdio.h>
#include <stdlib.h>

static int checks;
#define CHECK(x) do { ++checks; if (!(x)) { fprintf(stderr, "Failed line %d: %s\n", __LINE__, #x); exit(1); } } while (0)

int main(void) {
  // Lifecycle state machine checks
  CHECK(rrMissionTransitionAllowed(RRMissionAvailable, RRMissionOffered));
  CHECK(rrMissionTransitionAllowed(RRMissionOffered, RRMissionAccepted));
  CHECK(rrMissionTransitionAllowed(RRMissionAccepted, RRMissionActive));
  CHECK(rrMissionTransitionAllowed(RRMissionActive, RRMissionPaused));
  CHECK(rrMissionTransitionAllowed(RRMissionPaused, RRMissionActive));
  CHECK(rrMissionTransitionAllowed(RRMissionActive, RRMissionCompleted));
  CHECK(rrMissionTransitionAllowed(RRMissionActive, RRMissionFailed));
  CHECK(rrMissionTransitionAllowed(RRMissionFailed, RRMissionAccepted));
  CHECK(!rrMissionTransitionAllowed(RRMissionCompleted, RRMissionActive));
  CHECK(!rrMissionTransitionAllowed(RRMissionOffered, RRMissionCompleted));
  CHECK(!rrMissionTransitionAllowed(RRMissionActive, RRMissionActive));

  // Time limit scaling from drivable path
  // Short routes hit the minimum for both medium and hard.
  CHECK(rrMissionTimeLimit(0.8f, 0.44f, 2, 1, 2) == 18.0);
  CHECK(rrMissionTimeLimit(0.8f, 0.44f, 2, 1, 3) == 18.0);
  double easy = rrMissionTimeLimit(4.0f, 0.44f, 2, 1, 1);
  double medium = rrMissionTimeLimit(4.0f, 0.44f, 2, 1, 2);
  double hard = rrMissionTimeLimit(4.0f, 0.44f, 2, 1, 3);
  CHECK(easy > medium && medium > hard);
  CHECK(rrMissionTimeLimit(0.05f, 0.5f, 0, 0, 3) >= 18.0);
  CHECK(rrMissionTimeLimit(50.0f, 0.1f, 20, 20, 1) <= 240.0);
  CHECK(rrMissionTimeLimit(NAN, 0.4f, 0, 0, 1) == 0.0);

  // Anti-cheat motion plausibility
  CHECK(rrMissionStepPlausible(0.02f, 0.05, 0.8f));
  CHECK(!rrMissionStepPlausible(1.2f, 0.05, 0.8f));
  CHECK(!rrMissionStepPlausible(NAN, 0.05, 0.8f));
  CHECK(!rrMissionStepPlausible(0.05f, 0.0, 0.8f));

  // Giver progression levels
  CHECK(rrMissionGiverLevel(0) == 1);
  CHECK(rrMissionGiverLevel(2) == 1);
  CHECK(rrMissionGiverLevel(3) == 2);
  CHECK(rrMissionGiverLevel(8) == 3);
  CHECK(rrMissionGiverLevel(15) == 4);
  CHECK(rrMissionGiverLevel(25) == 5);
  CHECK(rrMissionGiverLevel(99) == 5);

  // Bounded once-only reward ledger (200 repeat cycles)
  RRMissionRewardLedger ledger = {0};
  CHECK(rrMissionRewardClaim(&ledger, 42));
  CHECK(!rrMissionRewardClaim(&ledger, 42));
  CHECK(!rrMissionRewardClaim(&ledger, 0));
  for (uint64_t i = 100; i < 300; ++i) {
    CHECK(rrMissionRewardClaim(&ledger, i));
  }
  CHECK(ledger.count == RRMissionRewardLedgerCapacity);

  // World event suppression
  CHECK(rrWorldEventAllowed(120.0, 90.0, false, false, 0, false, false));
  CHECK(!rrWorldEventAllowed(60.0, 90.0, false, false, 0, false, false));
  CHECK(!rrWorldEventAllowed(120.0, 90.0, true, false, 0, false, false));
  CHECK(!rrWorldEventAllowed(120.0, 90.0, false, true, 0, false, false));
  CHECK(!rrWorldEventAllowed(120.0, 90.0, false, false, 2, false, false));
  CHECK(!rrWorldEventAllowed(120.0, 90.0, false, false, 0, true, false));
  CHECK(!rrWorldEventAllowed(120.0, 90.0, false, false, 0, false, true));

  printf("%d mission checks passed\n", checks);
  return 0;
}
