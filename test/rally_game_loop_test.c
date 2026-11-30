#include "../ios/Runner/RallyGameLoop.h"
#include <assert.h>

int main(void) {
    RRGameLoop clock = {0};
    unsigned decisions = 0, hud = 0;
    for (unsigned frame = 0; frame < 60 * 3600; ++frame) {
        RRFramePlan plan = rrPlanFrame(&clock, frame / 60.0);
        decisions += plan.decide;
        hud += plan.hud;
        assert(plan.decisionDelta >= 0 && plan.decisionDelta <= .08);
    }
    assert(decisions == 15 * 3600 && hud == 10 * 3600);
    assert(!rrPlanFrame(&clock, NAN).decide);
    assert(rrPlanFrame(&clock, 9999).decisionDelta == .08);
    assert(!rrPlanFrame(&clock, 9999).decide);
    assert(rrPlanFrame(&clock, 0).decisionDelta == 0);
}
