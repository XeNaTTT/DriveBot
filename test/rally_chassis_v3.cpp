// Portable regression track. Same chassis constructor and direct broad phase as the iOS pod.
#include "../ios/DriveBotJolt/Sources/RallyChassis.h"
#include <Jolt/RegisterTypes.h>
#include <Jolt/Core/Factory.h>
#include <Jolt/Core/TempAllocator.h>
#include <Jolt/Core/JobSystemSingleThreaded.h>
#include <cstdio>
#include <chrono>
#include <cstdlib>
#include <vector>
using namespace JPH;
namespace Layers { constexpr ObjectLayer STATIC = 0, MOVING = 1; }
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

static int failures = 0;
static void check(bool result,const char *label) {
  printf("%s %s\n",result ? "PASS" : "FAIL",label);
  if (!result) ++failures;
}

struct Track {
  PairFilter pairs;
  BroadLayer broad;
  ObjectBroadFilter objects;
  TempAllocatorImpl temp{8*1024*1024};
  JobSystemSingleThreaded jobs{cMaxPhysicsJobs};
  PhysicsSystem world;
  BodyInterface &b;
  struct Car { BodyID id; Ref<VehicleConstraint> constraint; };
  std::vector<Car> cars;
  std::vector<BodyID> shapes;
  Track(): b(world.GetBodyInterface()) {
    world.Init(256,0,512,512,broad,objects,pairs);
    auto settings = world.GetPhysicsSettings();
    settings.mPenetrationSlop=.0005f;
    settings.mSpeculativeContactDistance=.002f;
    world.SetPhysicsSettings(settings);
    world.SetGravity(Vec3(0,-9.81f,0));
  }
  void box(Vec3 center,Vec3 half,float angle=0) {
    BodyCreationSettings cfg(new BoxShape(half,.0001f),center,Quat::sRotation(Vec3::sAxisX(),angle),EMotionType::Static,0);
    shapes.push_back(b.CreateAndAddBody(cfg,EActivation::DontActivate));
  }
  void floor() { box(Vec3(0,-.025f,0),Vec3(5,.025f,5)); }
  BodyID spawn(float x,float z,const char *profile="convertible",float yaw=0,float y=0,
               std::shared_ptr<std::atomic<float>> grip = {}) {
    Car c;
    if (RallyChassis::create(&world,Vec3(x,y,z),yaw,profile,c.id,c.constraint,1,true,grip)) std::abort();
    cars.push_back(c);
    return c.id;
  }
  void step(int n=1) {
    while(n-->0) {
      if(world.Update(1.f/60,RallyChassis::collisionSteps,&temp,&jobs)!=EPhysicsUpdateError::None) std::abort();
      for(auto &c:cars) if(!std::isfinite(b.GetPosition(c.id).LengthSq()) ||
        !std::isfinite(b.GetAngularVelocity(c.id).LengthSq()) || c.constraint->GetWheels().size()!=4) std::abort();
    }
  }
  int wheels() {
    int count=0;
    for(auto *w:cars.front().constraint->GetWheels()) count+=w->HasContact();
    return count;
  }
  void clear() {
    for(auto &c:cars) {
      world.RemoveStepListener(c.constraint); world.RemoveConstraint(c.constraint);
      c.constraint=nullptr;
      b.RemoveBody(c.id); b.DestroyBody(c.id);
    }
    cars.clear();
    for(auto id:shapes) { b.RemoveBody(id); b.DestroyBody(id); }
    shapes.clear();
  }
  ~Track(){ clear(); }
};

static void run(Track &t) {
  auto &b=t.b;
  auto vz=[&](BodyID id){return b.GetLinearVelocity(id).GetZ();};
  auto z=[&](BodyID id){return b.GetPosition(id).GetZ();};
  t.floor();
  auto a=t.spawn(0,-.03f), c=t.spawn(0,.03f,"convertible",JPH_PI);
  t.step(25);
  b.SetLinearVelocity(a,Vec3(0,0,.62f)); b.SetLinearVelocity(c,Vec3(0,0,-.62f));
  t.step(3);
  check(vz(a)<.3f && vz(c)>-.3f && z(a)<z(c),"head-on slowdown");
  for(float speed:{.36f,.84f,1.10f,1.35f}) {
    t.clear();t.floor();
    a=t.spawn(0,-.041f);c=t.spawn(0,.041f,"convertible",JPH_PI);
    t.step(25);
    b.SetLinearVelocity(a,Vec3(0,0,speed)); b.SetLinearVelocity(c,Vec3(0,0,-speed));
    t.step(10);
    check(z(a)<z(c) && vz(a)<.3f && vz(c)>-.3f,"oncoming cars stay ordered");
  }
  t.clear();t.floor();
  a=t.spawn(.009f,-.044f); c=t.spawn(0,0,"sedan",JPH_PI/2);
  t.step(20); b.SetLinearVelocity(a,Vec3(0,0,.74f));t.step(3);
  check(vz(c)>.015f && std::abs(b.GetAngularVelocity(c).GetY())>.03f,"offset side impact with yaw");
  t.clear();t.floor();
  a=t.spawn(0,-.05f,"sport"); c=t.spawn(0,0);
  auto tail=t.spawn(0,.046f);
  t.step(20); b.SetLinearVelocity(a,Vec3(0,0,.85f)); t.step(2);
  check(vz(c)>.05f,"rear-end push");
  const float light=vz(c);
  t.step(5);
  check(z(tail)>.047f,"three-car chain");
  t.clear();t.floor();
  a=t.spawn(0,-.05f);c=t.spawn(0,0,"sport");
  t.step(20); b.SetLinearVelocity(a,Vec3(0,0,.85f)); t.step(2);
  check(light>vz(c) && vz(c)>0,"mass asymmetry");
  t.clear();t.floor();
  t.box(Vec3(0,.06f,.12f),Vec3(.2f,.06f,.003f));
  a=t.spawn(0,0,"sport");t.step(20);
  b.SetLinearVelocity(a,Vec3(0,0,1.35f));t.step(30);
  check(z(a)<.12f,"maximum NOS wall containment");
  t.clear();t.floor();
  t.box(Vec3(0,.06f,.12f),Vec3(.2f,.06f,.003f));
  a=t.spawn(0,0,"motorcycle");t.step(20);
  b.SetLinearVelocity(a,Vec3(0,0,1.65f));
  for (int i=0;i<30;++i) {
    t.step();
    if(z(a)>=.12f) {check(false,"motorcycle crossed wall");return;}
  }
  check(true,"wall above fastest measured boost speed");
  t.clear();t.floor();
  for(float x:{-.035f,.035f}) t.box(Vec3(x,.05f,0),Vec3(.009f,.05f,.009f));
  a=t.spawn(0,-.08f);t.step(20);b.SetLinearVelocity(a,Vec3(0,0,.75f)); t.step(24);
  check(z(a)>.03f,"gap between two posts");
  t.clear();
  t.box(Vec3(0,0,0),Vec3(.3f,.006f,.45f),-.16f);
  a=t.spawn(0,0,"offroad",0,.01f);t.step(30);
  check(z(a)<-.015f,"gravity down grade");
  t.clear(); t.floor();
  t.box(Vec3(0,.013f,0),Vec3(.14f,.004f,.10f),-.17f);
  a=t.spawn(0,-.15f,"offroad"); t.step(24); b.SetLinearVelocity(a,Vec3(0,0,1.1f));
  bool climbed=false,air=false,landed=false;
  for(int i=0;i<60;++i) {
    t.step();const auto p=b.GetPosition(a);
    climbed |= p.GetY()>.024f && p.GetZ()>.02f;
    air |= climbed && t.wheels()==0 && p.GetY()>.02f;
    landed |= air && p.GetY()<.016f && t.wheels()>=2;
  }
  check(climbed,"unclassified ramp ascent"); check(air,"unassisted launch");check(landed,"landing");
  for (float speed:{.06f,.82f}) {
    t.clear();t.floor();
    a=t.spawn(0,0); t.step(24);
    b.SetLinearVelocity(a,Vec3(0,0,speed));
    auto *driver=static_cast<WheeledVehicleController *>(t.cars[0].constraint->GetController());
    float lateral=0;
    for(int i=0;i<12;++i){
      driver->SetDriverInput(speed>.1f?.65f:.04f,.65f,0,0);
      t.step();
      float slide=std::abs((b.GetRotation(a).Conjugated()*b.GetLinearVelocity(a)).GetX());
      lateral=std::max(lateral,slide);
    }
    printf("speed %.2f peak body lateral %.4f\n",speed,lateral);
    check(speed>.1f ? lateral>.08f : lateral<.06f,"lateral response");
  }
  t.clear();t.floor();
  a=t.spawn(0,0,"offroad");
  b.SetRotation(a,Quat::sRotation(Vec3::sAxisZ(),JPH_PI),EActivation::Activate);
  t.step(25);
  bool tipped=false,righted=false;
  for(int i=0;i<180;++i) {
    auto rotation=b.GetRotation(a);
    auto axis=rotation*Vec3::sAxisZ();
    float up=(rotation*Vec3::sAxisY()).GetY();
    tipped |= up<-.8f;
    float torque=RallyTires::recoveryTorque(up,t.world.WereBodiesInContact(a,t.shapes[0]),
      b.GetLinearVelocity(a).LengthSq(),1,1,b.GetAngularVelocity(a).Dot(axis),.095f);
    if(torque!=0)b.AddTorque(a,axis*torque);
    t.step(); righted |= up>.9f && t.wheels()>=2;
  }
  check(tipped && righted,"physical roll recovery");
  t.clear();
  for(auto model:{"compact","sport","offroad","convertible","sedan","pickup","motorcycle"}) {
    t.floor();a=t.spawn(0,0,model);
    t.step(25);
    auto *drive=static_cast<WheeledVehicleController *>(t.cars[0].constraint->GetController());
    const auto tune=RallyChassis::profileFor(model);
    float peak=0;
    for(int i=1;i<=120;++i){
      auto speed=std::abs(vz(a));
      const auto gas=std::min(1.f,i/(60*tune.launchSeconds))*std::clamp((tune.normalSpeed()-speed)/.04f,0.f,1.f);
      drive->SetDriverInput(gas,0,0,0);b.ActivateBody(a);t.step();
      peak=std::max(peak,vz(a));
    }
    check(std::abs(peak-tune.normalSpeed())<.04f,"normal speed");
    drive->GetEngine().mMaxTorque*=1.6f;
    drive->GetEngine().mMaxRPM=9000;
    drive->GetDifferentials()[0].mDifferentialRatio*=.8f;
    float boost=0;
    for(int i=0;i<45;++i){
      auto gas=std::clamp((1.5f*tune.normalSpeed()-std::abs(vz(a)))/.04f,0.f,1.f);
      drive->SetDriverInput(gas,0,0,0); b.ActivateBody(a);t.step();
      boost=std::max(boost,vz(a));
    }
    printf("%s peak %.3f target %.3f boosted %.3f\n",model,peak,tune.normalSpeed(),boost);
    check(boost>peak+.1f,"NOS acceleration");
    t.clear();
  }
  for(float turn : {-.28f,.28f}) {
    t.floor();
    auto grip=std::make_shared<std::atomic<float>>(1.f);
    a=t.spawn(0,0,"compact",0,0,grip);
    auto *driver=static_cast<WheeledVehicleController *>(t.cars[0].constraint->GetController());
    t.step(25);
    RallyTires::ArcadeDrift drift;
    const float limit=RallyChassis::profileFor("compact").normalSpeed();
    float initial=0;
    for(int i=0;i<180;++i) {
      auto velocity=b.GetLinearVelocity(a);
      auto local=b.GetRotation(a).Conjugated()*velocity;
      float speed=std::hypot(velocity.GetX(),velocity.GetZ());
      if(i==60) initial=speed;
      grip->store(drift.tick(i>=60,1,0,turn,local.GetZ(),local.GetX(),t.wheels()>=2,false));
      driver->SetDriverInput(std::clamp((limit-speed)/.04f,0.f,1.f),
                             i>=60 ? turn*std::max(.45f,1-speed/2) : 0,0,0);
      b.ActivateBody(a);
      t.step();
    }
    auto v=b.GetLinearVelocity(a);
    check(initial>.16f && std::hypot(v.GetX(),v.GetZ())>=initial*.75f,"drift retains speed");
    t.clear();
  }
  t.floor();a=t.spawn(0,0,"compact");
  auto *controller=static_cast<WheeledVehicleController *>(t.cars[0].constraint->GetController());
  t.step(60);
  const auto compact=RallyChassis::profileFor("compact");
  for(int i=1;i<=36;++i) {
    auto speed = std::abs(vz(a));
    const auto pedal=std::min(1.f,i/(60*compact.launchSeconds))*std::clamp((compact.normalSpeed()-speed)/.04f,0.f,1.f);
    controller->SetDriverInput(pedal,0,0,0); b.ActivateBody(a);t.step();
  }
  float powered=vz(a);
  controller->SetDriverInput(0,0,0,0);t.step(12);
  float released=vz(a);
  t.step(48);
  printf("compact powered %.4f, released %.4f, coast %.4f\n",powered,released,vz(a));
  check(vz(a)>.01f && vz(a)<powered && vz(a)<released,"coast");
  RallyTires::ServiceBrake pedal;
  for(int i=0;i<60;++i){
    controller->SetDriverInput(0,0,pedal.step(1,0,1.f/60),0); t.step();
    auto v=b.GetLinearVelocity(a);
    if(pedal.settle(std::hypot(v.GetX(),v.GetZ()),v.GetY(),(b.GetRotation(a)*Vec3::sAxisY()).GetY(),t.wheels(),0))
      b.SetLinearVelocity(a,Vec3(0,v.GetY(),0));
  }
  check(pedal.holding && vz(a)==0,"smooth stop and hold");
  t.clear();
  for(int n=0;n<12;++n) {
    t.floor();t.spawn(0,0,n%2?"motorcycle":"compact");
    for(int lane:{-2,-1,1,2}) t.spawn(.055f*lane,0,"sedan");
    t.step(20);
    for(auto &car:t.cars) static_cast<WheeledVehicleController *>(car.constraint->GetController())->SetDriverInput(.55f,0,0,0);
    t.step(30);
    for(auto &car:t.cars) if(z(car.id)<.005f) {check(false,"grid drive");return;}
    t.clear();
    if(t.world.GetNumBodies()!=0 || !t.world.GetConstraints().empty()) std::abort();
  }
  check(true,"12 restart cycles, vehicle change, four opponents and zero residual constraints");
  t.floor();
  for(int i=-4;i<=4;++i)t.spawn(float(i)*.055f,0,"compact");
  auto start=std::chrono::steady_clock::now();
  for(int i=0;i<600;++i) {
    for(auto &car:t.cars) b.ActivateBody(car.id);
    t.step();
  }
  double ms=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-start).count();
  printf("9 awake vehicles, 600 steps, %.3f ms/step (host, single-thread, flat)\n",ms/600);
  check(t.world.GetNumBodies()==10 && t.world.GetConstraints().size()==9,"nine vehicles within budget");
  t.clear();
}
int main() {
  RegisterDefaultAllocator(); Factory::sInstance=new Factory;RegisterTypes();
  auto *track=new Track; run(*track);delete track;
  UnregisterTypes();delete Factory::sInstance;Factory::sInstance=nullptr;
  return failures ? 1 : 0;
}
