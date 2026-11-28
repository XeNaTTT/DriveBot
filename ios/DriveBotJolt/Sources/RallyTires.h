#pragma once
#include <algorithm>
#include <cmath>

namespace RallyTires {
inline float lateralFactor(float speedSquared, float steering, float wheelbase, float longitudinalSlip,
                           float sideSlip, bool rear) {
  const float acceleration = speedSquared * std::abs(std::tan(steering)) / wheelbase;
  const float demand = std::min(1.f, acceleration / 4.f);
  const float combined = std::min(1.f, longitudinalSlip) * .16f;
  const float slide = std::min(1.f, sideSlip / .40f) * (rear ? .19f : .12f);
  return 1.f - demand * (.15f + combined + slide);
}

inline float recoveryTorque(float up, bool supported, float speedSquared, float steering,
                            float drive, float rollRate, float mass) {
  if (up > .38f || !supported || speedSquared > .0064f ||
      std::abs(steering) < .18f || std::abs(drive) < .10f) return 0.f;
  return mass * std::clamp(steering * .16f - rollRate * .007f, -.18f, .18f);
}
}
