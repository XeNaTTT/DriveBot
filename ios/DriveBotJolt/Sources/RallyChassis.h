#pragma once
#include <algorithm>
#include <atomic>
#include <memory>
#include <Jolt/Jolt.h>
#include <Jolt/Physics/PhysicsSystem.h>
#include <Jolt/Physics/Body/BodyCreationSettings.h>
#include <Jolt/Physics/Collision/Shape/BoxShape.h>
#include <Jolt/Physics/Collision/Shape/OffsetCenterOfMassShape.h>
#include <Jolt/Physics/Vehicle/VehicleConstraint.h>
#include <Jolt/Physics/Vehicle/WheeledVehicleController.h>
#include <string_view>
#include "RallyTires.h"

namespace RallyChassis {
using namespace JPH;
inline constexpr int collisionSteps = 2;
struct Profile {
  float mass, torque, steer, clearance, suspension, frequency, damping;
  float pace, launchSeconds; // unscaled m/s and full-throttle rise time
  float length,centerY,grip,brakeScale,drift;
  float normalSpeed() const { return .75f * pace; }
};
inline Profile profileFor(std::string_view name) {
  // SI values for a 50 mm car. Suspension retains millimetres of travel so it
  // stays above Jolt's numerical tolerances rather than being visually scaled
  // from the former 300 mm setup.
  const std::string text(name);
  const auto separator = text.find('|');
  const std::string_view base = separator == std::string::npos
    ? std::string_view(text) : std::string_view(text.data(), separator);
  const std::string_view tuning = separator == std::string::npos
    ? std::string_view{} : std::string_view(text.data() + separator + 1);
  Profile profile;
  if (base == "motorcycle") profile = {.050f,.009f,34,.0014f,.0047f,5.1f,.78f,1.30f,.14f,.034f,-.0012f,1.08f,1.f,.8f};
  else if (base == "convertible") profile = {.054f, .0086f, 34, .0014f,.0047f,5.1f,.78f,1.18f,.18f,.035f,-.0013f,1.f,1.f,1.18f};
  else if (base == "sedan") profile = {.066f,.0077f,30,.0015f,.0050f,4.8f,.76f,.97f,.38f,.039f,-.0006f,1.f,.96f,1.f};
  else if (base == "pickup") profile = {.090f,.0081f,26,.0020f,.0060f,4.3f,.75f,.86f,.62f,.043f,.0009f,1.04f,.9f,.93f};
  else if (base == "sport") profile = {.105f,.010f,30,.0016f,.0057f,4.4f,.76f,1.20f,.46f,.050f,.002f,1.01f,.78f,.94f};
  else if (base == "offroad") profile = {.095f, .008f, 26, .0020f, .0065f, 4.2f, .75f,.88f,.76f,.050f,.0015f,1.12f,.9f,.85f};
  else profile = {.085f, .0085f, 28, .0018f, .0055f, 4.6f, .76f,1.04f,.24f,.050f,.0005f,1.f,.95f,1.f};

  if (tuning.find("engine=1") != std::string_view::npos) profile.torque *= 1.10f;
  if (tuning.find("engine=2") != std::string_view::npos) profile.torque *= 1.20f;
  if (tuning.find("engine=3") != std::string_view::npos) profile.torque *= 1.35f;
  if (tuning.find("turbo") != std::string_view::npos) profile.torque *= 1.08f;
  if (tuning.find("sport-suspension") != std::string_view::npos) {
    profile.clearance *= .85f; profile.suspension *= .78f;
    profile.centerY *= .75f; profile.grip *= 1.06f;
  } else if (tuning.find("rally-suspension") != std::string_view::npos) {
    profile.suspension *= 1.30f; profile.frequency *= .90f;
  } else if (tuning.find("offroad-suspension") != std::string_view::npos) {
    profile.clearance *= 1.25f; profile.suspension *= 1.45f;
    profile.grip *= .96f;
  }
  if (tuning.find("sport-tires") != std::string_view::npos) profile.grip *= 1.12f;
  if (tuning.find("drift-tires") != std::string_view::npos) profile.drift *= 1.35f;
  if (tuning.find("offroad-tires") != std::string_view::npos) profile.grip *= 1.05f;
  profile.torque = std::min(profile.torque, .014f);
  profile.pace *= 0.5f;
  profile.pace = std::min(profile.pace, 0.725f);
  return profile;
}
inline Vec3 halfSize(const Profile &profile,bool bike) {
  return Vec3(profile.length*(bike ? .15f : .23f),.0035f,profile.length*.46f);
}
inline int create(PhysicsSystem *_physics, Vec3 p, float heading, std::string_view name,
                              BodyID &_car, Ref<VehicleConstraint> &_vehicle, ObjectLayer moving, bool player = false,
                              std::shared_ptr<std::atomic<float>> rearGrip = {}) {
  const Profile profile = profileFor(name);
  // ARKit and Jolt both use metres and +Y up, with the car's longitudinal axis
  // on Z. Visible length is 0.050 m; the simpler collider is 0.046 m long.
  const bool bike = name == "motorcycle";
  const float length = profile.length;
  const Vec3 half = halfSize(profile,bike);
  const float halfWidth=half.GetX(), halfHeight=half.GetY(), halfLength=half.GetZ();
  const float radius = length * .09f, axleOffset = length * .33f;
  auto shapeResult = OffsetCenterOfMassShapeSettings(
    Vec3(0, profile.centerY, 0), new BoxShape(Vec3(halfWidth, halfHeight, halfLength), .001f)).Create();
  if (shapeResult.HasError()) {
    return 2;
  }
  BodyCreationSettings body(shapeResult.Get(), RVec3(p.GetX(), p.GetY() + .011f, p.GetZ()),
    Quat::sRotation(Vec3::sAxisY(), heading), EMotionType::Dynamic, moving);
  body.mOverrideMassProperties = EOverrideMassProperties::CalculateInertia;
  body.mMotionQuality = EMotionQuality::LinearCast;
  body.mLinearDamping = .035f;
  body.mAngularDamping = .04f;
  body.mFriction = .62f;
  body.mRestitution = .13f;
  body.mMassPropertiesOverride.mMass = profile.mass;
  // The simplified low collision box omits roof, engine and axle masses.
  // Increase pitch inertia only. Leave yaw and rollover response unconstrained.
  auto mass = body.GetMassProperties();
  mass.mInertia(0,0) *= 5.f;
  body.mMassPropertiesOverride = mass;
  body.mOverrideMassProperties = EOverrideMassProperties::MassAndInertiaProvided;
  BodyInterface &bodies = _physics->GetBodyInterface();
  Body *createdBody = bodies.CreateBody(body);
  if (createdBody == nullptr) {
    return 3;
  }
  _car = createdBody->GetID();
  bodies.AddBody(_car, EActivation::Activate);

  VehicleConstraintSettings settings;
  settings.mMaxPitchRollAngle = JPH_PI;
  const Vec3 positions[] = {
    {halfWidth, -halfHeight, axleOffset}, {-halfWidth, -halfHeight, axleOffset},
    {halfWidth, -halfHeight, -axleOffset}, {-halfWidth, -halfHeight, -axleOffset}};
  for (int index = 0; index < 4; ++index) {
    auto *wheel = new WheelSettingsWV;
    wheel->mPosition = positions[index]; wheel->mRadius = radius; wheel->mWidth = bike ? .003f : .018f;
    // Approximate each miniature wheel as a 5 g solid cylinder.
    wheel->mInertia = .5f * .005f * radius * radius;
    wheel->mSuspensionMinLength = profile.clearance;
    wheel->mSuspensionMaxLength = profile.suspension;
    wheel->mSuspensionSpring.mFrequency = profile.frequency;
    wheel->mSuspensionSpring.mDamping = profile.damping;
    wheel->mMaxSteerAngle = index < 2 ? DegreesToRadians(profile.steer) : 0;
    wheel->mMaxBrakeTorque = player ? RallyTires::serviceTorque(profile.mass, radius)*profile.brakeScale :
                             name == "pickup" ? .020f :
                             name == "convertible" ? .014f : .018f;
    wheel->mMaxHandBrakeTorque = index >= 2 ? .022f : 0;
    settings.mWheels.push_back(wheel);
  }
  auto *controller = new WheeledVehicleControllerSettings;
  controller->mEngine.mMaxTorque = profile.torque * .056f;
  // Full-size engine inertia and clutch strength are disproportionate at 50 mm.
  controller->mEngine.mInertia = .000000105f;
  controller->mTransmission.mClutchStrength = .000012f;
  // A single short shift into drive avoids half-second gaps at miniature speeds.
  controller->mTransmission.mGearRatios = { 1.f };
  controller->mTransmission.mSwitchTime = .04f;
  controller->mTransmission.mClutchReleaseTime = .08f;
  controller->mTransmission.mSwitchLatency = .08f;
  controller->mEngine.mMinRPM = 200; controller->mEngine.mMaxRPM = 6000;
  controller->mTransmission.mShiftUpRPM = 4500;
  controller->mDifferentials.resize(1);
  controller->mDifferentials[0].mDifferentialRatio = 608.f * radius / profile.normalSpeed();
  controller->mDifferentials[0].mLeftWheel = 2;
  controller->mDifferentials[0].mRightWheel = 3;
  settings.mController = controller;
  if (settings.mWheels.size() != 4 || settings.mController == nullptr) {
    bodies.RemoveBody(_car); bodies.DestroyBody(_car); _car = BodyID();
    return 5;
  }

  {
    BodyLockWrite lock(_physics->GetBodyLockInterface(), _car);
    if (lock.Succeeded()) {
      _vehicle = new VehicleConstraint(lock.GetBody(), settings);
    }
  }
  if (_vehicle == nullptr || _vehicle->GetController() == nullptr ||
      _vehicle->GetWheels().size() != 4) {
    _vehicle = nullptr;
    bodies.RemoveBody(_car); bodies.DestroyBody(_car); _car = BodyID();
    return 4;
  }
  const float grip = profile.grip;
  static_cast<WheeledVehicleController *>(_vehicle->GetController())->SetTireMaxImpulseCallback(
    [rearGrip, grip, profile, constraint = _vehicle.GetPtr(), wheelbase = axleOffset * 2](uint wheel, float &forward, float &side, float load, float muForward, float muSide,
           float longitudinalSlip, float sideSlip, float) {
      if (!(std::isfinite(load) && load >= 0 && std::isfinite(muForward) && std::isfinite(muSide))) {
        forward = side = 0; return;
      }
      if (!std::isfinite(longitudinalSlip) || !std::isfinite(sideSlip)) { forward = side = 0; return; }
      forward = load * std::max(0.f,muForward);
      // Contact velocity and steered wheel direction determine slip in Jolt.
      const float speedSquared = constraint->GetVehicleBody()->GetLinearVelocity().LengthSq();
      const float steer = constraint->GetWheels()[0]->GetSteerAngle();
      side = load * muSide * grip * RallyTires::lateralFactor(speedSquared,steer,wheelbase,
        longitudinalSlip,sideSlip,wheel >= 2,profile.drift,load*(240.f*collisionSteps)/(profile.mass*9.81f));
      if (wheel >= 2 && rearGrip) side *= rearGrip->load();
    });
  _vehicle->SetVehicleCollisionTester(
    new VehicleCollisionTesterCastSphere(moving, .002f));
  _physics->AddConstraint(_vehicle);
  _physics->AddStepListener(_vehicle);
  return 0;
}

} // namespace RallyChassis
