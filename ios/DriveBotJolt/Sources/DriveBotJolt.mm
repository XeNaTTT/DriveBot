#include <Jolt/Jolt.h>
#include <mutex>
#include "RallyTires.h"
#include "RallyChassis.h"
#ifndef ENABLE_ARCADE_DRIFT
#define ENABLE_ARCADE_DRIFT 1
#endif
#include "RallyStunts.h"
#include "RallyScanEdge.h"
#import "DriveBotJolt.h"
#import <os/log.h>
#include <Jolt/RegisterTypes.h>
#include <Jolt/Core/Factory.h>
#include <Jolt/Core/TempAllocator.h>
#include <Jolt/Core/JobSystemThreadPool.h>
#include <Jolt/Physics/PhysicsSystem.h>
#include <Jolt/Physics/PhysicsSettings.h>
#include <Jolt/Physics/Body/BodyCreationSettings.h>
#include <Jolt/Physics/Collision/Shape/BoxShape.h>
#include <Jolt/Physics/Collision/Shape/MeshShape.h>
#include <Jolt/Physics/Collision/Shape/OffsetCenterOfMassShape.h>
#include <Jolt/Physics/Vehicle/VehicleConstraint.h>
#include <Jolt/Physics/Vehicle/WheeledVehicleController.h>
#include <Jolt/Physics/Collision/ContactListener.h>
#include <atomic>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <unordered_map>

using namespace JPH;
namespace {
namespace Layers { static constexpr ObjectLayer STATIC = 0, MOVING = 1; }
NSString *const DBJoltErrorDomain = @"de.drivebot.jolt";

// One fixed slot per chassis. No allocation or scene access on contact worker threads.
class ChassisImpacts final : public ContactListener {
 public:
  std::atomic<uint32_t> player{BodyID::cInvalidBodyID};
  std::atomic<bool> playerBlocked{false};
  std::mutex lock;
  float speed = 0;
  simd_float3 point{};
  BodyID other;
  bool initiated = false;
  struct Support {
    std::atomic<uint32_t> chassis{BodyID::cInvalidBodyID};
    std::atomic<uint32_t> surface{BodyID::cInvalidBodyID};
  } supports[9];
  struct Hit { float speed = 0; simd_float3 point{}; };
  Hit hits[9];
  void recordSupport(const Body &a, const Body &b, const ContactManifold &m) {
    const bool above = m.mWorldSpaceNormal.GetY() > .65f;
    if (!above && m.mWorldSpaceNormal.GetY() >= -.65f) {
      const auto id = player.load();
      if (a.GetID().GetIndexAndSequenceNumber() == id || b.GetID().GetIndexAndSequenceNumber() == id)
        playerBlocked.store(true);
      return;
    }
    const Body &base = above ? a : b, &top = above ? b : a;
    if (!base.IsStatic()) return;
    for (auto &slot : supports)
      if (slot.chassis.load() == top.GetID().GetIndexAndSequenceNumber())
        slot.surface.store(base.GetID().GetIndexAndSequenceNumber());
  }
  void OnContactPersisted(const Body &a, const Body &b, const ContactManifold &m, ContactSettings &) override {
    recordSupport(a,b,m);
  }
  void OnContactAdded(const Body &a, const Body &b, const ContactManifold &m, ContactSettings &) override {
    recordSupport(a,b,m);
    const auto id = player.load();

    const bool vertical = std::abs(m.mWorldSpaceNormal.GetY()) > .65f;
    if (m.mRelativeContactPointsOn1.empty()) return;
    const auto contact = m.GetWorldSpaceContactPointOn1(0);
    if (!std::isfinite(contact.GetX()) || !std::isfinite(contact.GetY()) || !std::isfinite(contact.GetZ())) return;
    const float closing = (a.GetPointVelocity(contact)-b.GetPointVelocity(contact)).Dot(m.mWorldSpaceNormal);
    if (!std::isfinite(closing) || closing <= (vertical ? .72f : .045f)) return;
    std::lock_guard<std::mutex> guard(lock);
    for (int i=1;i<9;++i) {
      auto body = supports[i].chassis.load();
      if ((body == a.GetID().GetIndexAndSequenceNumber() || body == b.GetID().GetIndexAndSequenceNumber()) &&
          closing > hits[i].speed)
        hits[i] = {closing,simd_make_float3(contact.GetX(),contact.GetY(),contact.GetZ())};
    }
    if (vertical && (a.IsStatic() || b.IsStatic())) return; // player lands via Flight
    if (a.GetID().GetIndexAndSequenceNumber()!=id && b.GetID().GetIndexAndSequenceNumber()!=id) return;
    if (closing <= speed) return;
    speed = closing;
    point = simd_make_float3(contact.GetX(), contact.GetY(), contact.GetZ());
    other = a.GetID().GetIndexAndSequenceNumber() == id ? b.GetID() : a.GetID();
    const bool first = other == b.GetID();
    const Vec3 normal = first ? m.mWorldSpaceNormal : -m.mWorldSpaceNormal;
    const float own = (first ? a : b).GetPointVelocity(contact).Dot(normal);
    const float incoming = -(first ? b : a).GetPointVelocity(contact).Dot(normal);
    initiated = own > .16f && own > incoming + .035f;
  }
};

class PairFilter final : public ObjectLayerPairFilter {
 public: bool ShouldCollide(ObjectLayer a, ObjectLayer b) const override {
   return a == Layers::MOVING || b == Layers::MOVING;
 }
};
class BroadLayer final : public BroadPhaseLayerInterface {
  BroadPhaseLayer layers[2] = {BroadPhaseLayer(0), BroadPhaseLayer(1)};
 public:
  uint GetNumBroadPhaseLayers() const override { return 2; }
  BroadPhaseLayer GetBroadPhaseLayer(ObjectLayer layer) const override { return layers[layer]; }
#if defined(JPH_EXTERNAL_PROFILE) || defined(JPH_PROFILE_ENABLED)
  const char *GetBroadPhaseLayerName(BroadPhaseLayer layer) const override {
    return layer == layers[0] ? "Static" : "Moving";
  }
#endif
};
class ObjectBroadFilter final : public ObjectVsBroadPhaseLayerFilter {
 public: bool ShouldCollide(ObjectLayer layer, BroadPhaseLayer broad) const override {
   return layer == Layers::MOVING || broad == BroadPhaseLayer(1);
 }
};
static simd_float4x4 Matrix(RMat44 matrix) {
  const Vec3 x = matrix.GetAxisX(), y = matrix.GetAxisY(), z = matrix.GetAxisZ();
  const RVec3 p = matrix.GetTranslation();
  simd_float4x4 output;
  output.columns[0] = simd_make_float4(x.GetX(), x.GetY(), x.GetZ(), 0);
  output.columns[1] = simd_make_float4(y.GetX(), y.GetY(), y.GetZ(), 0);
  output.columns[2] = simd_make_float4(z.GetX(), z.GetY(), z.GetZ(), 0);
  output.columns[3] = simd_make_float4((float)p.GetX(), (float)p.GetY(), (float)p.GetZ(), 1);
  return output;
}
static bool IsFinite(simd_float3 value) {
  return std::isfinite(value.x) && std::isfinite(value.y) && std::isfinite(value.z);
}
static bool IsFinite(Vec3Arg value) {
  return std::isfinite(value.GetX()) && std::isfinite(value.GetY()) &&
         std::isfinite(value.GetZ());
}
static bool IsFiniteMatrix(const simd_float4x4 &matrix) {
  for (int column = 0; column < 4; ++column)
    for (int row = 0; row < 4; ++row)
      if (!std::isfinite(matrix.columns[column][row])) return false;
  return true;
}
static bool IsValidRigidTransform(const simd_float4x4 &matrix) {
  if (!IsFiniteMatrix(matrix)) return false;
  const simd_float3 x = simd_make_float3(matrix.columns[0]);
  const simd_float3 y = simd_make_float3(matrix.columns[1]);
  const simd_float3 z = simd_make_float3(matrix.columns[2]);
  constexpr float tolerance = 0.02f;
  return std::abs(simd_length(x) - 1.f) < tolerance &&
         std::abs(simd_length(y) - 1.f) < tolerance &&
         std::abs(simd_length(z) - 1.f) < tolerance &&
         std::abs(simd_dot(x, y)) < tolerance &&
         std::abs(simd_dot(x, z)) < tolerance &&
         std::abs(simd_dot(y, z)) < tolerance &&
         simd_dot(simd_cross(x, y), z) > 0.98f &&
         std::abs(matrix.columns[3].w - 1.f) < tolerance;
}
static DBJoltTransform *TransformValue(RMat44 matrix, NSInteger wheelIndex) {
  const simd_float4x4 checked = Matrix(matrix);
  if (!IsValidRigidTransform(checked)) return nil;
  const RVec3 position = matrix.GetTranslation();
  const Quat rotation = matrix.GetQuaternion().Normalized();
  if (!std::isfinite((double)position.GetX()) || !std::isfinite((double)position.GetY()) ||
      !std::isfinite((double)position.GetZ()) || !std::isfinite(rotation.GetX()) ||
      !std::isfinite(rotation.GetY()) || !std::isfinite(rotation.GetZ()) ||
      !std::isfinite(rotation.GetW())) return nil;
  DBJoltTransform *value = [DBJoltTransform new];
  value.wheelIndex = wheelIndex;
  value.positionX = (float)position.GetX(); value.positionY = (float)position.GetY();
  value.positionZ = (float)position.GetZ(); value.rotationX = rotation.GetX();
  value.rotationY = rotation.GetY(); value.rotationZ = rotation.GetZ();
  value.rotationW = rotation.GetW();
  return value;
}
static void SetError(NSError **error, NSInteger code, NSString *message) {
  if (error) *error = [NSError errorWithDomain:DBJoltErrorDomain code:code
    userInfo:@{NSLocalizedDescriptionKey: message}];
}
using RallyChassis::Profile;
static Profile ProfileNamed(NSString *name) {
  return RallyChassis::profileFor(name.UTF8String ?: "");
}
static BOOL CreateRallyVehicle(PhysicsSystem *physics, simd_float3 p, float heading, NSString *name,
                              BodyID &car, Ref<VehicleConstraint> &vehicle, NSError **error, bool player = false,
                              std::shared_ptr<std::atomic<float>> rearGrip = {}) {
  int result = RallyChassis::create(physics, Vec3(p.x,p.y,p.z), heading, name.UTF8String ?: "",
                                    car, vehicle, Layers::MOVING, player, rearGrip);
  if (result) SetError(error,result,@"Jolt konnte Fahrzeug oder Radaufhängung nicht erstellen.");
  return result == 0;
}

struct RaceOpponent { Vec3 half; BodyID body; Ref<VehicleConstraint> constraint; float mass, turn, drive; int slot; int stunned = 0; };
static void DestroyOpponent(PhysicsSystem *world, RaceOpponent &racer) {
  world->RemoveStepListener(racer.constraint);
  world->RemoveConstraint(racer.constraint);
  racer.constraint = nullptr;
  auto &bodies = world->GetBodyInterface();
  bodies.RemoveBody(racer.body);
  bodies.DestroyBody(racer.body);
}
}

@implementation DBJoltTransform
@end

@implementation DBJoltVehicleState
- (instancetype)init {
  if ((self = [super init])) {
    _wheels = @[];
    _opponents = @{};
    _success = NO;
    _operation = @"not-started";
    _expectedWheelCount = 4;
  }
  return self;
}
@end

@interface DBJoltWorld () {
  PhysicsSystem *_physics;
  TempAllocatorImpl *_temp;
  JobSystemThreadPool *_jobs;
  BroadLayer *_broad;
  PairFilter *_pairs;
  ObjectBroadFilter *_objectBroad;
  BodyID _car;
  Ref<VehicleConstraint> _vehicle;
  std::unordered_map<std::string, BodyID> _meshes;
  std::unordered_map<std::string, RaceOpponent> _opponents;
  std::unordered_map<std::string, BodyID> _movingActors;
  float _throttle, _brake, _steering;
  bool _handbrake;
  RallyTires::ArcadeDrift _drift;
  std::shared_ptr<std::atomic<float>> _rearGrip;
  RallyTires::ServiceBrake _serviceBrake;
  double _accumulator;
  BOOL _paused;
  float _baseTorque, _vehicleMass, _baseFinalDrive, _normalSpeedLimit;
  float _launchSeconds, _driveDemand;
  BOOL _boostEnabled;
  BOOL _wingsInstalled;
  RallyTires::Rocking _rocking;
  RallyTires::Flight _flight;
  ChassisImpacts _impacts;
  NSUInteger _floorCount, _actorCount;
  NSInteger _simulationStep;
  NSUInteger _stuntGeneration;
  RallyStunts::Engine _stunts;
  Vec3 _stuntHalf;
  bool _stuntBike;
}
- (void)drive:(NSUUID *)identifier from:(simd_float3)spawn heading:(float)heading
      profile:(NSString *)profile throttle:(float)throttle steering:(float)steering brake:(float)brake traffic:(BOOL)traffic;
@end

@implementation DBStuntEvent
@end

@implementation DBJoltWorld
- (void)useStuntGeneration:(NSUInteger)generation {
  if (_stuntGeneration != generation) {
    _stuntGeneration = generation;
    _stunts = {};
  }
}
- (instancetype)init {
  if ((self = [super init])) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
#ifdef JPH_ENABLE_ASSERTS
      AssertFailed = [](const char *expression, const char *message, const char *file, uint line) {
        os_log_fault(OS_LOG_DEFAULT, "DriveBotJolt %{public}s:%u %{public}s %{public}s",
                     file, line, expression, message ? message : "");
        return true;
      };
#endif
      RegisterDefaultAllocator();
      Factory::sInstance = new Factory;
      RegisterTypes();
    });
    _temp = new TempAllocatorImpl(8 * 1024 * 1024);
    _jobs = new JobSystemThreadPool(cMaxPhysicsJobs, cMaxPhysicsBarriers, 2);
    _broad = new BroadLayer;
    _pairs = new PairFilter;
    _objectBroad = new ObjectBroadFilter;
    _physics = new PhysicsSystem;
    _physics->Init(4096, 0, 4096, 4096, *_broad, *_objectBroad, *_pairs);
    _physics->SetContactListener(&_impacts);
    PhysicsSettings settings = _physics->GetPhysicsSettings();
    // Default penetration slop (20 mm) exceeds the 7 mm chassis height.
    settings.mPenetrationSlop = .0005f;
    settings.mSpeculativeContactDistance = .002f;
    _physics->SetPhysicsSettings(settings);
    _physics->SetGravity(Vec3(0, -9.81f, 0));
    _paused = YES;
  }
  return self;
}
- (void)dealloc {
  if (_physics) {
    for (auto &racer : _opponents) DestroyOpponent(_physics,racer.second);
    _opponents.clear();
    [self removeVehicle];
    BodyInterface &bodies = _physics->GetBodyInterface();
    for (const auto &entry : _meshes) {
      bodies.RemoveBody(entry.second);
      bodies.DestroyBody(entry.second);
    }
    _meshes.clear();
  }
  delete _physics; delete _jobs; delete _temp;
  delete _objectBroad; delete _pairs; delete _broad;
}
+ (float)normalSpeedForProfile:(NSString *)profile {
  return ProfileNamed(profile).normalSpeed();
}
- (BOOL)isReady { return _vehicle != nullptr && !_car.IsInvalid(); }
- (BOOL)isOperational {
  return Factory::sInstance != nullptr && _temp != nullptr && _jobs != nullptr &&
         _broad != nullptr && _pairs != nullptr && _objectBroad != nullptr &&
         _physics != nullptr;
}
- (void)removeVehicle {
  _handbrake = false;
  _drift = {};
  _flight = {};
  _rocking = {};
  _serviceBrake = {};
  _driveDemand = 0;
  _paused = YES;
  [self setThrottle:0 brake:0 steering:0];
  if (!_vehicle) return;
  _physics->RemoveStepListener(_vehicle);
  _physics->RemoveConstraint(_vehicle);
  _vehicle = nullptr;
  _impacts.player.store(BodyID::cInvalidBodyID);
  _impacts.supports[0].chassis.store(BodyID::cInvalidBodyID);
  _impacts.supports[0].surface.store(BodyID::cInvalidBodyID);
  if (!_car.IsInvalid()) {
    BodyInterface &bodies = _physics->GetBodyInterface();
    bodies.RemoveBody(_car);
    bodies.DestroyBody(_car);
  }
  _car = BodyID();
  _accumulator = 0;
  _simulationStep = 0;
}
- (BOOL)prepareVehicleAt:(simd_float3)p heading:(float)heading profile:(NSString *)name
                   error:(NSError **)error {
  [self removeVehicle];
  if (![self isOperational]) {
    SetError(error, 1, @"Die Jolt-Welt ist nicht vollständig initialisiert.");
    return NO;
  }
  if (!IsFinite(p) || !std::isfinite(heading)) {
    SetError(error, 1, @"Die Platzierungstransformation ist nicht endlich.");
    return NO;
  }
  _rearGrip = std::make_shared<std::atomic<float>>(1.f);
  if (!CreateRallyVehicle(_physics, p, heading, name, _car, _vehicle, error, true, _rearGrip)) return NO;
  _impacts.supports[0].surface.store(BodyID::cInvalidBodyID);
  _impacts.supports[0].chassis.store(_car.GetIndexAndSequenceNumber());
  _impacts.player.store(_car.GetIndexAndSequenceNumber());
  const Profile profile = ProfileNamed(name);
  auto *controller = static_cast<WheeledVehicleController *>(_vehicle->GetController());
  _baseFinalDrive = controller->GetDifferentials()[0].mDifferentialRatio;
  _stunts = {};
  _stuntBike = [name isEqualToString:@"motorcycle"];
  _stuntHalf = RallyChassis::halfSize(profile,_stuntBike);
  _normalSpeedLimit = profile.normalSpeed();
  _launchSeconds = profile.launchSeconds;
  _driveDemand = 0;
  _boostEnabled = NO;
  _vehicleMass = profile.mass;
  _wingsInstalled = NO;
  _baseTorque = controller->GetEngine().mMaxTorque;
  _impacts.speed = 0; _accumulator = 0; _paused = YES;
  return YES;
}
- (void)setThrottle:(float)t brake:(float)b steering:(float)s {
  _throttle = std::isfinite(t) ? std::clamp(t, -1.f, 1.f) : 0.f;
  _brake = std::isfinite(b) ? std::clamp(b, 0.f, 1.f) : 0.f;
  _steering = std::isfinite(s) ? std::clamp(s, -1.f, 1.f) : 0.f;
  if (_brake > 0.f) _throttle = 0.f;
  if ([self isReady] && (_throttle != 0.f || _brake > 0.f || _steering != 0.f))
    _physics->GetBodyInterface().ActivateBody(_car);
}
- (void)setWingsInstalled:(BOOL)installed { _wingsInstalled = installed; }
- (void)setBoostEnabled:(BOOL)enabled {
  if (!_vehicle) return;
  auto *controller = static_cast<WheeledVehicleController *>(_vehicle->GetController());
  _boostEnabled = enabled;
  controller->GetDifferentials()[0].mDifferentialRatio = _baseFinalDrive * (enabled ? .8f : 1.f);
  controller->GetEngine().mMaxTorque = _baseTorque * (enabled ? 1.6f : 1.f);
  controller->GetEngine().mMaxRPM = enabled ? 9000.f : 6000.f;
}
- (void)setHandbrakeEnabled:(BOOL)enabled { _handbrake = enabled; }
- (void)setPaused:(BOOL)paused {
  if (paused) { _handbrake = false; _drift = {}; }
  _paused = paused;
  if (paused) { _driveDemand = 0; _serviceBrake = {}; _accumulator = 0; [self setThrottle:0 brake:0 steering:0]; }
}
- (void)replaceStaticMesh:(NSUUID *)identifier vertices:(NSData *)vertexData
                  indices:(NSData *)indexData {
  if (vertexData.length == 0 || indexData.length == 0 ||
      vertexData.length % sizeof(simd_float3) != 0 || indexData.length % (3 * sizeof(uint32_t)) != 0) return;
  const auto *vertexBytes = static_cast<const uint8_t *>(vertexData.bytes);
  const auto *indexBytes = static_cast<const uint8_t *>(indexData.bytes);
  const NSUInteger vertexCount = vertexData.length / sizeof(simd_float3);
  VertexList vertices; vertices.reserve(vertexCount);
  for (NSUInteger index = 0; index < vertexCount; ++index) {
    simd_float3 point;
    std::memcpy(&point, vertexBytes + index * sizeof(point), sizeof(point));
    if (!IsFinite(point) || std::max({std::abs(point.x), std::abs(point.y), std::abs(point.z)}) > 1000.f) return;
    vertices.push_back(Float3(point.x, point.y, point.z));
  }
  IndexedTriangleList triangles;
  for (NSUInteger index = 0; index + 2 < indexData.length / sizeof(uint32_t); index += 3) {
    uint32_t face[3];
    std::memcpy(face, indexBytes + index * sizeof(uint32_t), sizeof(face));
    if (face[0] >= vertexCount || face[1] >= vertexCount || face[2] >= vertexCount) return;
    auto point = [&](uint32_t i) {
      const auto &v = vertices[i];
      return Vec3(v.x,v.y,v.z);
    };
    const Vec3 a = point(face[0]);
    if ((point(face[1])-a).Cross(point(face[2])-a).LengthSq() <= 1.e-16f) continue;
    triangles.push_back(IndexedTriangle(face[0], face[1], face[2]));
  }
  if (triangles.empty()) return;
  auto result = MeshShapeSettings(vertices, triangles).Create();
  if (result.HasError()) return;
  const std::string key(identifier.UUIDString.UTF8String);
  auto &bodies = _physics->GetBodyInterface();
  const auto existing = _meshes.find(key);
  if (existing != _meshes.end()) {
    bodies.SetShape(existing->second, result.Get(), false, EActivation::DontActivate);
    return;
  }
  BodyCreationSettings body(result.Get(), RVec3::sZero(), Quat::sIdentity(),
                            EMotionType::Static, Layers::STATIC);
  Body *created = _physics->GetBodyInterface().CreateBody(body);
  if (!created) return;
  bodies.AddBody(created->GetID(), EActivation::DontActivate);
  _meshes[key] = created->GetID();
}
- (void)replaceFloorAt:(simd_float3)center extent:(simd_float2)extent
               heading:(float)heading identifier:(NSUUID *)identifier {
  if (!IsFinite(center) || !std::isfinite(heading) ||
      !std::isfinite(extent.x) || !std::isfinite(extent.y) ||
      extent.x < .02f || extent.y < .02f) return;
  constexpr float halfThickness = .025f;
  const RefConst<Shape> shape = new BoxShape(Vec3(extent.x / 2, halfThickness, extent.y / 2), .001f);
  const RVec3 position(center.x, center.y - halfThickness, center.z);
  const Quat rotation = Quat::sRotation(Vec3::sAxisY(), heading);
  const std::string key(identifier.UUIDString.UTF8String);
  auto &bodies = _physics->GetBodyInterface();
  const auto existing = _meshes.find(key);
  if (existing != _meshes.end()) {
    bodies.SetShape(existing->second, shape, false, EActivation::DontActivate);
    bodies.SetPositionAndRotationWhenChanged(existing->second, position, rotation, EActivation::DontActivate);
    return;
  }
  BodyCreationSettings body(shape, position, rotation, EMotionType::Static, Layers::STATIC);
  Body *created = bodies.CreateBody(body);
  if (!created) return;
  bodies.AddBody(created->GetID(), EActivation::DontActivate);
  _meshes[key] = created->GetID();
  ++_floorCount;
}
- (void)updateActor:(NSUUID *)identifier center:(simd_float3)center halfSize:(simd_float3)halfSize heading:(float)heading {
  if (!IsFinite(center) || !IsFinite(halfSize) || !std::isfinite(heading) ||
      std::min({halfSize.x, halfSize.y, halfSize.z}) <= .0001f) return;
  auto &bodies = _physics->GetBodyInterface();
  std::string key(identifier.UUIDString.UTF8String);
  if (_opponents.count(key)) return;
  RVec3 position(center.x, center.y, center.z);
  Quat rotation = Quat::sRotation(Vec3::sAxisY(), heading);
  auto found = _meshes.find(key);
  if (found != _meshes.end()) {
    if (_paused) {
      bodies.SetLinearAndAngularVelocity(found->second, Vec3::sZero(), Vec3::sZero());
      _movingActors.erase(key);
      bodies.SetPositionAndRotation(found->second, position, rotation, EActivation::DontActivate);
    } else {
      bodies.MoveKinematic(found->second, position, rotation, 1.f / 60.f);
      _movingActors[key] = found->second;
    }
    return;
  }
  RefConst<Shape> shape = new BoxShape(Vec3(halfSize.x, halfSize.y, halfSize.z), .0001f);
  BodyCreationSettings settings(shape, position, rotation, EMotionType::Kinematic, Layers::STATIC);
  BodyID id = bodies.CreateAndAddBody(settings, EActivation::DontActivate);
  if (!id.IsInvalid()) { _meshes[key] = id; ++_actorCount; }
}

- (DBJoltTransform *)actorPose:(NSUUID *)identifier {
  const auto found = _meshes.find(identifier.UUIDString.UTF8String);
  if (found == _meshes.end()) return nil;
  return TransformValue(_physics->GetBodyInterface().GetWorldTransform(found->second), -1);
}
- (void)driveOpponent:(NSUUID *)identifier from:(simd_float3)spawn heading:(float)heading
               profile:(NSString *)profile throttle:(float)throttle steering:(float)steering brake:(float)brake {
  [self drive:identifier from:spawn heading:heading profile:profile throttle:throttle steering:steering brake:brake traffic:NO];
}

- (void)driveTraffic:(NSUUID *)identifier at:(simd_float3)p rotation:(simd_float4)q
            velocity:(simd_float3)v spin:(simd_float3)w profile:(NSString *)profile input:(simd_float3)input {
  const std::string key(identifier.UUIDString.UTF8String);
  const bool fresh = !_opponents.count(key);
  if (!IsFinite(p) || !IsFinite(v) || !IsFinite(w) || !std::isfinite(simd_length(q)) ||
      std::abs(simd_length(q)-1.f) > .01f || !IsFinite(input)) return;
  if (fresh && _meshes.count(key)) [self removeStaticMesh:identifier];
  [self drive:identifier from:p heading:0 profile:profile throttle:input.x steering:input.y brake:input.z traffic:YES];
  auto it = _opponents.find(key);
  if (fresh && it != _opponents.end()) {
    auto &bi = _physics->GetBodyInterface();
    bi.SetPositionAndRotation(it->second.body,RVec3(p.x,p.y,p.z),Quat(q.x,q.y,q.z,q.w).Normalized(),EActivation::Activate);
    bi.SetLinearAndAngularVelocity(it->second.body,Vec3(v.x,v.y,v.z),Vec3(w.x,w.y,w.z));
  }
}

- (void)drive:(NSUUID *)identifier from:(simd_float3)spawn heading:(float)heading
      profile:(NSString *)profile throttle:(float)throttle steering:(float)steering brake:(float)brake traffic:(BOOL)traffic {
  if (!IsFinite(spawn) || !std::isfinite(heading)) return;
  const std::string key(identifier.UUIDString.UTF8String);
  auto it = _opponents.find(key);
  if (it == _opponents.end()) {
    if (_opponents.size() >= 8) return;
    RaceOpponent racer{};
    const auto tuning = ProfileNamed(profile);
    racer.mass = tuning.mass;
    racer.half = RallyChassis::halfSize(tuning,[profile isEqualToString:@"motorcycle"]);
    racer.slot = traffic ? 5 : 1;
    while (std::any_of(_opponents.begin(), _opponents.end(), [&](const auto &entry) {
      return entry.second.slot == racer.slot;
    })) ++racer.slot;
    if (racer.slot > (traffic ? 8 : 4)) return;
    _impacts.hits[racer.slot] = {};
    if (!CreateRallyVehicle(_physics, spawn, heading, profile, racer.body, racer.constraint, nullptr)) return;
    _impacts.supports[racer.slot].surface.store(BodyID::cInvalidBodyID);
    _impacts.supports[racer.slot].chassis.store(racer.body.GetIndexAndSequenceNumber());
    it = _opponents.emplace(key, racer).first;
  }
  auto *controller = static_cast<WheeledVehicleController *>(it->second.constraint->GetController());
  const float drive = std::isfinite(throttle) ? std::clamp(throttle,-1.f,1.f) : 0.f;
  const float turn = std::isfinite(steering) ? std::clamp(steering,-1.f,1.f) : 0.f;
  const float stop = std::isfinite(brake) ? std::clamp(brake,0.f,1.f) : 1.f;
  it->second.turn = turn; it->second.drive = drive;
  if (it->second.stunned > 0) { controller->SetDriverInput(0,0,0,0); return; }
  controller->SetDriverInput(drive,turn,stop,0);
  if (drive != 0) _physics->GetBodyInterface().ActivateBody(it->second.body);
}
- (void)removeStaticMesh:(NSUUID *)identifier {
  auto racer = _opponents.find(identifier.UUIDString.UTF8String);
  if (racer != _opponents.end()) {
    auto &support = _impacts.supports[racer->second.slot];
    support.chassis.store(BodyID::cInvalidBodyID);
    support.surface.store(BodyID::cInvalidBodyID);
    DestroyOpponent(_physics,racer->second);
    _opponents.erase(racer);
    return;
  }
  auto iterator = _meshes.find(identifier.UUIDString.UTF8String);
  if (iterator == _meshes.end()) return;
  BodyInterface &bodies = _physics->GetBodyInterface();
  if (bodies.GetMotionType(iterator->second) == EMotionType::Kinematic) --_actorCount;
  else if (bodies.GetShape(iterator->second)->GetSubType() == EShapeSubType::Box) --_floorCount;
  bodies.RemoveBody(iterator->second); bodies.DestroyBody(iterator->second);
  _movingActors.erase(iterator->first);
  _meshes.erase(iterator);
}
- (DBJoltVehicleState *)step:(double)elapsed {
  static constexpr NSInteger kInvalidWorld = 10;
  static constexpr NSInteger kInvalidVehicle = 11;
  static constexpr NSInteger kUpdateFailed = 12;
  static constexpr NSInteger kInvalidTransform = 13;
  static constexpr NSInteger kBridgeFailed = 14;
  __block NSString *operation = @"step.validate-world";
  bool scanEdge = false;
  __block double integratedStep = 0;
  __block NSInteger outputWheelCount = 0;
  __block BOOL transformsFinite = YES;
  DBJoltVehicleState *(^failure)(NSInteger, NSString *) =
    ^DBJoltVehicleState *(NSInteger code, NSString *message) {
      _paused = YES;
      [self setThrottle:0 brake:0 steering:0];
      DBJoltVehicleState *state = [DBJoltVehicleState new];
      state.errorCode = code;
      state.errorMessage = message;
      state.operation = operation;
      state.simulationStep = _simulationStep;
      state.timeStep = integratedStep;
      state.outputWheelCount = outputWheelCount;
      state.transformsFinite = transformsFinite;
      NSLog(@"DriveBot Jolt step failed (%ld): %@", (long)code, message);
      return state;
    };
  @try {
  if (![self isOperational])
    return failure(kInvalidWorld, @"Die Jolt-Welt ist nicht vollständig initialisiert.");
  operation = @"step.validate-vehicle";
  if (![self isReady] || _vehicle->GetController() == nullptr ||
      _vehicle->GetWheels().size() != 4)
    return failure(kInvalidVehicle, @"Fahrzeug, Controller oder vier Räder fehlen.");

  {
    BodyLockRead initialBodyLock(_physics->GetBodyLockInterface(), _car);
    if (!initialBodyLock.Succeeded())
      return failure(kInvalidVehicle, @"Der Fahrzeugkörper existiert nicht mehr.");
  }
  RallyStunts::Output report;
  if (_paused || !std::isfinite(elapsed) || elapsed < 0 || elapsed > .10) {
    _stunts = {};
    report.interrupted = true;
  }
  float landing = 0, slip = 0;
  if (!_paused && std::isfinite(elapsed) && elapsed > 0) {
    operation = @"step.jolt-update";
    constexpr double timeStep = 1.0 / 60.0;
    _accumulator = std::min(4*timeStep, _accumulator + elapsed);
    int count = 0;
    while (_accumulator >= timeStep && count++ < 4) {
      auto *controller = static_cast<WheeledVehicleController *>(_vehicle->GetController());
      const auto &bodyInterface = _physics->GetBodyInterface();
      const Vec3 linear = bodyInterface.GetLinearVelocity(_car);
      operation = @"step.validate-kinematics";
      const auto pose = Matrix(bodyInterface.GetWorldTransform(_car));
      transformsFinite = IsFiniteMatrix(pose);
      if (!IsValidRigidTransform(pose) || !IsFinite(linear) || !IsFinite(bodyInterface.GetAngularVelocity(_car)) ||
          !IsFinite(bodyInterface.GetPosition(_car)) ||
          !std::isfinite(controller->GetEngine().GetCurrentRPM()))
        return failure(kInvalidTransform, @"Ungültiger Zustand vor der Bewegungsintegration.");
      operation = @"step.validate-suspension";
      for (const Wheel *wheel : _vehicle->GetWheels())
        if (!wheel || !std::isfinite(wheel->GetSuspensionLength()) || !std::isfinite(wheel->GetAngularVelocity()))
          return failure(kInvalidTransform, @"Ungültige Raddrehzahl vor der Bewegungsintegration.");
      const float speed = linear.Length();
      const float steeringLimit = std::max(.45f, 1.f - speed / 2.f);
      const auto driftRotation = bodyInterface.GetRotation(_car);
      const Vec3 localVelocity = driftRotation.Conjugated() * linear;
      const auto &tires = _vehicle->GetWheels();
      const bool onRoad = (driftRotation * Vec3::sAxisY()).GetY() > .65f &&
          (tires[0]->HasContact() || tires[1]->HasContact()) &&
          (tires[2]->HasContact() || tires[3]->HasContact());
      const float gripScale = _drift.tick(ENABLE_ARCADE_DRIFT && _handbrake,
          _throttle, _brake, _steering, localVelocity.GetZ(), localVelocity.GetX(),
          onRoad, _impacts.speed > .04f);
      _rearGrip->store(gripScale);
      const float multiplier = _drift.multiplier(_boostEnabled);
      controller->GetEngine().mMaxRPM = 6000.f * multiplier;
      controller->GetEngine().mMaxTorque = _baseTorque *
          (_boostEnabled ? 1.6f : 1.f + 1.5f * (multiplier - 1.f));
      float drive = _throttle;
      // Slew positive pedal demand at the fixed solver rate. Release, braking
      // and reversing stay immediate. Never clamp the chassis velocity on impact.
      if (drive > 0) {
        const float rise = (_boostEnabled ? 2.f : 1.f) * float(timeStep) / _launchSeconds;
        _driveDemand = std::min(drive, _driveDemand + rise);
        const float limit = _normalSpeedLimit * multiplier;
        const float remaining = limit - std::hypot(linear.GetX(), linear.GetZ());
        drive = _driveDemand * std::clamp(remaining / .04f, 0.f, 1.f);
      } else {
        _driveDemand = 0;
      }
      float brake = _serviceBrake.step(_brake, _throttle, (float)timeStep);
      const RVec3 before = bodyInterface.GetPosition(_car);
      if (onRoad && RallyScanEdge::stop(tires,linear,driftRotation * Vec3::sAxisZ(),
          _throttle,float(timeStep),[&](RVec3Arg p) {
            return RallyScanEdge::supported(_physics->GetNarrowPhaseQuery(),p,Layers::STATIC);
          })) {
        scanEdge = true;
        drive = 0;
        brake = 1;
        _driveDemand = 0;
        _drift = {};
        _physics->GetBodyInterface().SetLinearVelocity(_car,Vec3(0,linear.GetY(),0));
      }
      controller->SetDriverInput(drive, _steering * steeringLimit, brake, (!ENABLE_ARCADE_DRIFT && _handbrake) ? 1.f : 0.f);
      if (_throttle != 0 || _steering != 0 || _brake != 0 || _handbrake)
        _physics->GetBodyInterface().ActivateBody(_car);
      if (_wingsInstalled && _simulationStep > 0) {
        const auto &wheels = _vehicle->GetWheels();
        bool airborne = std::none_of(wheels.begin(), wheels.end(),
          [](const Wheel *wheel) { return wheel->HasContact(); });
        if (airborne && (bodyInterface.GetRotation(_car) * Vec3::sAxisY()).GetY() > .38f) {
          auto &bodies = _physics->GetBodyInterface();
          const Vec3 velocity = bodies.GetLinearVelocity(_car);
          if (velocity.GetY() < 0)
            bodies.AddForce(_car, Vec3(0, _vehicleMass * 9.81f * .55f, 0));
          const Vec3 spin = bodies.GetAngularVelocity(_car);
          bodies.SetAngularVelocity(_car, Vec3(spin.GetX() * .92f,
            spin.GetY() * .95f + _steering * .035f, spin.GetZ() * .92f));
        }
      }
      bool assisted = false;
      auto recover = [&](BodyID body, int slot, float mass, float turn, float drive, bool npc) {
        auto &bi = _physics->GetBodyInterface();
        const Quat rotation = bi.GetRotation(body);
        if ((rotation * Vec3::sAxisY()).GetY() > .38f || bi.GetLinearVelocity(body).LengthSq() > .0064f) return;
        const BodyID floor(_impacts.supports[slot].surface.load());
        if (floor.IsInvalid() || !_physics->WereBodiesInContact(body,floor)) return;
        const Vec3 axis = rotation * Vec3::sAxisZ();
        if (npc) {
          turn = (rotation * Vec3::sAxisX()).GetY() > 0 ? -1.f : 1.f;
          drive = .5f;
        }
        const float torque = RallyTires::recoveryTorque((rotation * Vec3::sAxisY()).GetY(),true,
          bi.GetLinearVelocity(body).LengthSq(),turn,drive,bi.GetAngularVelocity(body).Dot(axis),mass);
        if (!npc && torque != 0) assisted = true;
        if (torque != 0) bi.AddTorque(body,axis * torque);
      };
      const float assist = _rocking.sample(_steering,_throttle,pose.columns[1].y,float(timeStep));
      recover(_car,0,_vehicleMass,_steering,assist,false);
      for (const auto &entry : _opponents) {
        const auto &r = entry.second;
        recover(r.body,r.slot,r.mass,r.turn,r.drive,true);
      }
      _impacts.playerBlocked.store(false);
      for (auto &slot : _impacts.supports) slot.surface.store(BodyID::cInvalidBodyID);
      operation = @"step.jolt-update";
      integratedStep = timeStep;
      const EPhysicsUpdateError updateError = _physics->Update((float)timeStep, RallyChassis::collisionSteps, _temp, _jobs);
      if (updateError != EPhysicsUpdateError::None)
        return failure(kUpdateFailed, [NSString stringWithFormat:
          @"Jolt Update meldete EPhysicsUpdateError=%u.", (unsigned)updateError]);
      auto &bodies = _physics->GetBodyInterface();
      for (auto &entry : _opponents) {
        auto &r = entry.second;
        if (_impacts.hits[r.slot].speed > .24f) r.stunned = 30;
        if (r.stunned > 0) {
          --r.stunned;
          static_cast<WheeledVehicleController *>(r.constraint->GetController())->SetDriverInput(0,0,0,0);
        }
      }
      const Vec3 v = bodies.GetLinearVelocity(_car);
      const auto &wheels = _vehicle->GetWheels();
      const int contacts = (int)std::count_if(wheels.begin(), wheels.end(),
        [](const Wheel *wheel) { return wheel && wheel->HasContact(); });
      const float up = (bodies.GetRotation(_car) * Vec3::sAxisY()).GetY();
      if (_impacts.playerBlocked.load() || _impacts.speed > .04f || contacts < 2) _drift = {};
      const bool support = _impacts.supports[0].surface.load() != BodyID::cInvalidBodyID;
      const float touch = _flight.advance(contacts,support,up,bodies.GetPosition(_car).GetY(),linear.GetY());
      landing = std::max(landing,touch);
      if (_flight.phase == RallyTires::Phase::Lost) {
        operation = @"step.outside-world";
        return failure(kInvalidTransform, @"Fahrzeug weit unterhalb des Spielbereichs.");
      }
      bool grade = false;
      for (auto *wheel : wheels) {
        if (wheel->HasContact() && wheel->GetContactNormal().GetY() < .998f) grade = true;
      }
      float tickSlip = 0;
      if (contacts >= 2 && up > .6f && v.LengthSq() > .025f) {
        const Vec3 local = bodies.GetRotation(_car).Conjugated() * v;
        float angle = 0;
        for (auto *wheel : wheels) if (wheel->HasContact()) {
          float lateral = static_cast<const WheelWV *>(wheel)->mLateralSlip;
          if (std::isfinite(lateral)) angle = std::max(angle,std::abs(lateral));
        }
        tickSlip = std::min(angle,std::abs(local.GetX()) / std::max(.1f,v.Length()));
        slip = std::max(slip,tickSlip);
      }
      const bool held = _serviceBrake.holding;
      if (grade && _brake <= 0) _serviceBrake.holding = false;
      if ((!grade || _brake > 0) && _serviceBrake.settle(std::hypot(v.GetX(), v.GetZ()), v.GetY(), up, contacts, _throttle)) {
        // Preserve suspension motion and collision corrections. Only cancel
        // sub-millimetre horizontal drift on consecutive resting steps.
        const RVec3 after = bodies.GetPosition(_car);
        if (held && IsFinite(after) && std::hypot(after.GetX()-before.GetX(), after.GetZ()-before.GetZ()) < .00031f &&
            (before.GetX() != after.GetX() || before.GetZ() != after.GetZ()))
          bodies.SetPosition(_car, RVec3(before.GetX(),after.GetY(),before.GetZ()), EActivation::DontActivate);
        if (v.GetX() != 0 || v.GetZ() != 0)
          bodies.SetLinearVelocity(_car, Vec3(0,v.GetY(),0));
      }
      if (_stuntGeneration && !report.interrupted) {
        RallyStunts::Sample s;
        auto sample = [&](RallyStunts::Neighbor &n,BodyID id,Vec3 half) {
          n.id = id.GetIndexAndSequenceNumber();
          n.p = bodies.GetPosition(id); n.q = bodies.GetRotation(id);
          n.v = bodies.GetLinearVelocity(id); n.half = half;
        };
        sample(s,_car,_stuntHalf);
        s.omega = bodies.GetAngularVelocity(_car);
        Vec3 normal = Vec3::sZero();
        for (unsigned i=0;i<4;++i) if (wheels[i]->HasContact()) {
          s.mask |= 1u<<i;
          normal += wheels[i]->GetContactNormal();
        }
        s.normal = normal.NormalizedOr(Vec3::sAxisY());
        s.supported = support; s.assist = assisted; s.bike = _stuntBike;
        s.landing = touch; s.impact = _impacts.speed; s.slip = tickSlip;
        s.nos = _boostEnabled; s.limit = _normalSpeedLimit; s.gas = _throttle;
        for (const auto &entry : _opponents) {
          const auto &r = entry.second;
          auto &n = s.others[s.count++];
          sample(n,r.body,r.half);
          n.contact = _physics->WereBodiesInContact(_car,r.body) || (_impacts.other == r.body && _impacts.speed > 0);
        }
        s.arcadeSlide = _drift.sliding;
        _stunts.tick(s,report);
      }
      // A target velocity from MoveKinematic is valid for exactly one fixed step.
      for (const auto &actor : _movingActors)
        _physics->GetBodyInterface().SetLinearAndAngularVelocity(actor.second, Vec3::sZero(), Vec3::sZero());
      _movingActors.clear();
      _accumulator -= timeStep;
      _simulationStep += 1;
    }
  }
  BodyInterface &bodies = _physics->GetBodyInterface();
  const RMat44 transform = bodies.GetWorldTransform(_car);
  const Vec3 velocity = bodies.GetLinearVelocity(_car);
  const simd_float4x4 chassisMatrix = Matrix(transform);
  operation = @"step.validate-chassis";
  if (!IsValidRigidTransform(chassisMatrix) || !IsFinite(velocity)) {
    transformsFinite = IsFiniteMatrix(chassisMatrix) && IsFinite(velocity);
    return failure(kInvalidTransform, @"Fahrzeugtransformation oder Geschwindigkeit ist ungültig.");
  }
  DBJoltVehicleState *state = [DBJoltVehicleState new];
  state.operation = @"step.encode-state";
  state.simulationStep = _simulationStep;
  state.timeStep = integratedStep;
  state.transformsFinite = YES;
  state.chassis = TransformValue(transform, -1);
  if (state.chassis == nil)
    return failure(kBridgeFailed, @"Chassis konnte nicht in skalare Bridge-Werte konvertiert werden.");
  state.landingSpeed = landing;
  state.lateralSlip = slip;
  state.motionPhase = int(_flight.phase);
  state.engineLimitRPM = static_cast<WheeledVehicleController *>(_vehicle->GetController())->GetEngine().mMaxRPM;
  state.speedMetersPerSecond = std::hypot(velocity.GetX(), velocity.GetZ());
  state.appliedThrottle = _throttle;
  state.driftLevel = _drift.level();
  state.turboLevel = _drift.turbo;
  state.driftSliding = _drift.sliding;
  state.scanEdge = scanEdge;
  state.appliedBrake = _serviceBrake.pressure;
  state.standstillHeld = _serviceBrake.holding;
  const float steeringLimit = std::max(.45f, 1.f - state.speedMetersPerSecond / 2.f);
  state.appliedSteering = _steering * steeringLimit;
  state.vehicleCount = 1 + _opponents.size();
  state.floorCount = _floorCount; state.actorCount = _actorCount;
  state.bodyCount = _physics->GetNumBodies();
  // Update has joined all worker callbacks. Consume one strongest contact per batch.
  state.impactSpeed = _impacts.speed;
  state.collided = _impacts.speed > 0;
  if (state.collided) {
    state.playerInitiated = _impacts.initiated;
    for (const auto &item : _opponents) {
      if (item.second.body == _impacts.other)
        state.impactCollider = [NSString stringWithUTF8String:item.first.c_str()];
    }
    state.impactPoint = _impacts.point;
    state.metalImpact = std::any_of(_opponents.begin(),_opponents.end(),[&](const auto &entry) {
      return entry.second.body == _impacts.other;
    });
    for (const auto &entry : _meshes) {
      if (entry.second != _impacts.other) continue;
      state.impactCollider = [NSString stringWithUTF8String:entry.first.c_str()];
      break;
    }
    _impacts.speed = 0;
  }
  NSMutableArray<DBJoltTransform *> *wheelTransforms = [NSMutableArray arrayWithCapacity:4];
  if (wheelTransforms == nil)
    return failure(kBridgeFailed, @"Der Ergebniscontainer für Räder konnte nicht erstellt werden.");
  const auto &wheels = _vehicle->GetWheels();
  if (wheels.size() != 4)
    return failure(kInvalidVehicle, @"Jolt liefert nicht genau vier Räder.");
  for (uint index = 0; index < 4; ++index) {
    operation = [NSString stringWithFormat:@"step.encode-wheel-%u", index];
    if (wheels[index] == nullptr)
      return failure(kInvalidVehicle, [NSString stringWithFormat:@"Jolt-Rad %u fehlt.", index]);
    const RMat44 wheelMatrix =
      _vehicle->GetWheelWorldTransform(index, Vec3::sAxisY(), Vec3::sAxisX());
    DBJoltTransform *value = TransformValue(wheelMatrix, index);
    if (value == nil) {
      transformsFinite = IsFiniteMatrix(Matrix(wheelMatrix));
      return failure(kInvalidTransform,
        [NSString stringWithFormat:@"Transformation von Jolt-Rad %u ist ungültig.", index]);
    }
    [wheelTransforms addObject:value];
    if (wheels[index]->HasContact() && wheels[index]->GetContactNormal().GetY() > .5f) {
      const auto contact = wheels[index]->GetContactPosition();
      value.contactPoint = simd_make_float3(contact.GetX(), contact.GetY(), contact.GetZ());
      if (!IsFinite(value.contactPoint)) return failure(kInvalidTransform, @"Ungültiger Radkontakt");
      value.grounded = YES;
      state.supportHeight += contact.GetY();
      state.groundedWheelCount += 1;
    }
    outputWheelCount = wheelTransforms.count;
  }
  if (state.groundedWheelCount) state.supportHeight /= state.groundedWheelCount;
  NSMutableDictionary *opponents = [NSMutableDictionary dictionaryWithCapacity:_opponents.size()];
  for (const auto &entry : _opponents) {
    DBJoltTransform *pose = TransformValue(bodies.GetWorldTransform(entry.second.body), -1);
    const Vec3 velocity = bodies.GetLinearVelocity(entry.second.body);
    const Vec3 spin = bodies.GetAngularVelocity(entry.second.body);
    if (!pose || !IsFinite(velocity) || !IsFinite(spin)) {
      operation = [@"step.encode-opponent/" stringByAppendingString:
        [NSString stringWithUTF8String:entry.first.c_str()]];
      transformsFinite = IsFiniteMatrix(Matrix(bodies.GetWorldTransform(entry.second.body))) && IsFinite(velocity);
      return failure(kInvalidTransform, @"Ungültiger Zustand eines Renngegners.");
    }
    const auto &vehicle = entry.second.constraint;
    NSMutableArray *axles = [NSMutableArray arrayWithCapacity:4];
    for (uint i = 0; i < 4; ++i) {
      auto wheel = TransformValue(vehicle->GetWheelWorldTransform(i,Vec3::sAxisY(),Vec3::sAxisX()),i);
      if (!wheel) { [axles removeAllObjects]; break; }
      [axles addObject:wheel];
    }
    pose.axles = axles;
    pose.velocity = simd_make_float3(velocity.GetX(),velocity.GetY(),velocity.GetZ());
    pose.spin = simd_make_float3(spin.GetX(),spin.GetY(),spin.GetZ());
    auto &hit = _impacts.hits[entry.second.slot];
    pose.contactSpeed = hit.speed; pose.contactPoint = hit.point;
    hit = {};
    pose.speed = std::hypot(velocity.GetX(),velocity.GetZ());
    opponents[[NSString stringWithUTF8String:entry.first.c_str()]] = pose;
  }
  state.opponents = opponents;
  state.wheels = wheelTransforms;
  state.outputWheelCount = wheelTransforms.count;
  if (_stuntGeneration) {
    state.stuntInterrupted = report.interrupted;
    state.stuntDistance = report.distance; state.stuntPeak = report.peak;
    state.stuntTotal = report.total; state.stuntChain = report.chain;
    state.bankedFactor = report.bankedFactor;
    state.stuntFactor = report.factor; state.stuntRemaining = report.remaining;
    state.stuntProgress = report.progress;
    if (report.active) state.stuntActive = [NSString stringWithUTF8String:report.active];
    if (report.count) {
      NSMutableArray *batch = [NSMutableArray arrayWithCapacity:report.count];
      for (unsigned i=0;i<report.count;++i) {
        const auto &e=report.events[i];
        if (std::string_view(e.kind)=="fast") continue; // Record via stuntPeak only.
        DBStuntEvent *event = [DBStuntEvent new];
        event.kind = [NSString stringWithUTF8String:e.kind];
        event.value = e.value; event.points = e.points;
        [batch addObject:event];
      }
      state.stuntEvents = batch;
    }
  }
  state.success = YES;
  return state;
  } @catch (NSException *exception) {
    NSString *reason = exception.reason ?: @"Unbekannte Objective-C-Bridge-Exception.";
    return failure(kBridgeFailed,
      [NSString stringWithFormat:@"Objective-C-Bridge fehlgeschlagen: %@", reason]);
  }
}
@end
