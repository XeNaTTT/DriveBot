#pragma once
#include <math.h>
#include <stdbool.h>
#include <time.h>

static inline double rrProcessCPUSeconds(void) {
    clock_t value = clock();
    return value == (clock_t)-1 ? NAN : (double)value / CLOCKS_PER_SEC;
}

// No backlog: one decision per due tick, elapsed control time bounded after a stall.
typedef struct { double nextHUD, nextDecision, lastDecision; } RRGameLoop;
typedef struct { bool hud, decide; double decisionDelta; } RRFramePlan;
static inline RRFramePlan rrPlanFrame(RRGameLoop *loop, double time) {
    RRFramePlan plan = {false, false, 0};
    if (!isfinite(time) || time < 0) return plan;
    if (time < loop->lastDecision) *loop = (RRGameLoop){0};
    if (time + 1e-7 >= loop->nextHUD) {
        plan.hud = true;
        loop->nextHUD = time + 0.1;
    }
    if (time + 1e-7 >= loop->nextDecision) {
        plan.decide = true;
        plan.decisionDelta = loop->nextDecision > 0 ? fmin(time-loop->lastDecision, 0.08) : 0;
        loop->lastDecision = time;
        loop->nextDecision = time + 1.0/15.0;
    }
    return plan;
}
