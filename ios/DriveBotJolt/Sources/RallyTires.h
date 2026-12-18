#pragma once
#include <algorithm>
#include <cmath>

namespace RallyTires {
// SI units. Size the four service brakes for the miniature chassis and wheels.
inline float serviceTorque(float mass, float radius) {
  return (mass + .010f) * radius * 3.8f / 4.f;
}

struct ServiceBrake {
  float pressure = 0;
  bool holding = false;

  float step(float request, float throttle, float dt) {
    if (throttle != 0) holding = false;
    pressure = std::min(request, pressure + dt / .22f);
    return holding ? 1.f : pressure;
  }

  bool settle(float horizontal, float vertical, float up, int contacts, float throttle) {
    // Hysteresis keeps suspension jitter from releasing a stop. A collision,
    // a jump or either drive direction must still be able to move the car.
    const float limit = holding ? .018f : (pressure > 0 ? .010f : .004f);
    holding = throttle == 0 && contacts >= 3 && up > .90f &&
              std::abs(vertical) < .035f && horizontal <= limit;
    return holding;
  }
};

inline float lateralFactor(float speedSquared, float steering, float wheelbase, float longitudinalSlip,
                           float sideSlip, bool rear) {
  if (!std::isfinite(wheelbase) || wheelbase <= 0 || !std::isfinite(speedSquared) ||
      !std::isfinite(steering) || !std::isfinite(longitudinalSlip) || !std::isfinite(sideSlip)) return 1.f;
  const float acceleration = speedSquared * std::abs(std::tan(steering)) / wheelbase;
  const float demand = std::min(1.f, acceleration / 4.f);
  const float combined = std::clamp(longitudinalSlip, 0.f, 1.f) * .16f;
  const float slide = std::clamp(sideSlip / .40f, 0.f, 1.f) * (rear ? .19f : .12f);
  return 1.f - demand * (.15f + combined + slide);
}

inline float recoveryTorque(float up, bool supported, float speedSquared, float steering,
                            float drive, float rollRate, float mass) {
  if (!std::isfinite(up) || !std::isfinite(speedSquared) || !std::isfinite(steering) ||
      !std::isfinite(drive) || !std::isfinite(rollRate) || !std::isfinite(mass) || mass <= 0 || up > .38f || !supported || speedSquared > .0064f ||
      std::abs(steering) < .18f || std::abs(drive) < .10f) return 0.f;
  return mass * std::clamp(steering * .16f - rollRate * .007f, -.18f, .18f);
}
}
