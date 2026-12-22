#pragma once
#include <algorithm>
#include <cmath>

namespace RallyTires {
// SI units. Size the four service brakes for the miniature chassis and wheels.
inline float serviceTorque(float mass, float radius) {
  return (mass + .010f) * radius * 3.8f / 4.f;
}

enum class Phase { Ground, Gap, Jump, Fall, Landing, Tipped, Lost };
struct Flight {
  int ticks = 0;
  bool launched = false;
  float start = 0;
  Phase phase = Phase::Ground;
  float advance(int wheels, bool supported, float up, float y, float vertical) {
    if (wheels || supported) {
      const bool landed = ticks >= 3;
      phase = up < .38f ? Phase::Tipped : landed ? Phase::Landing : Phase::Ground;
      ticks = 0;
      launched = false;
      return landed ? std::max(0.f,-vertical) : 0.f;
    }
    if (!ticks) start = y;
    ++ticks;
    launched |= vertical > .045f;
    if (ticks > 180 && start-y > 20.f && vertical < -10.f) phase = Phase::Lost;
    else if (ticks < 3) phase = Phase::Gap;
    else phase = launched && y > start-.05f ? Phase::Jump : Phase::Fall;
    return 0;
  }
};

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
                           float sideSlip, bool rear, float profile = 1.f, float loadRatio = 1.f) {
  if (!std::isfinite(profile) || !std::isfinite(loadRatio) || !std::isfinite(wheelbase) || wheelbase <= 0 || !std::isfinite(speedSquared) ||
      !std::isfinite(steering) || !std::isfinite(longitudinalSlip) || !std::isfinite(sideSlip)) return 1.f;
  const float acceleration = speedSquared * std::abs(std::tan(steering)) / wheelbase;
  const float x = std::clamp(acceleration / 5.f,0.f,1.f);
  const float demand = x*x*(3.f-2.f*x);
  const float combined = std::clamp(std::abs(longitudinalSlip),0.f,1.f);
  const float slide = std::clamp(std::abs(sideSlip)/.42f,0.f,1.f);
  const float unloaded = std::clamp(1.f-loadRatio,0.f,1.f);
  const float cost = rear ? profile*(.33f+.20f*combined+.15f*slide+.065f*unloaded)
                          : -.10f+.05f*combined+.08f*slide;
  return std::clamp(1.f-demand*cost,.21f,1.10f);
}

struct Rocking {
  float last = 0, window = 0, pulse = 0;
  float sample(float turn,float drive,float up,float dt) {
    if (up > .38f || dt <= 0) { last = window = pulse = 0; return drive; }
    pulse = std::max(0.f,pulse-dt);
    window = std::max(0.f,window-dt);
    if (std::abs(turn) > .35f) {
      if (window > 0 && last*turn < 0) { pulse = .16f; }
      if (turn*last <= 0 || window == 0) window = .65f;
      last = turn;
    }
    return pulse > 0 ? .5f : drive;
  }
};

inline float recoveryTorque(float up, bool supported, float speedSquared, float steering,
                            float drive, float rollRate, float mass) {
  if (!std::isfinite(up) || !std::isfinite(speedSquared) || !std::isfinite(steering) ||
      !std::isfinite(drive) || !std::isfinite(rollRate) || !std::isfinite(mass) || mass <= 0 || up > .38f || !supported || speedSquared > .0064f ||
      std::abs(steering) < .18f || std::abs(drive) < .10f) return 0.f;
  return mass * std::clamp(steering * .16f - rollRate * .007f, -.18f, .18f);
}
}
