#include "../ios/DriveBotJolt/Sources/RallyTires.h"
#include <cassert>

int main() {
  using namespace RallyTires;
  for (int sign : {-1,1}) for (int level : {1,2,3}) {
    ArcadeDrift d;
    float grip = 1;
    for (int i=0;i<ArcadeDrift::chargeTicks[level-1];++i) {
      assert(d.level()<level);
      grip=d.tick(true,1,0,(i%2 ? -.4f : .4f)*sign,.55f,.08f*sign,true,false);
    }
    assert(d.level()==level && grip<.6f);
    float release=d.tick(false,1,0,0,.55f,0,true,false);
    assert(release>grip && release<1 && d.turbo==level);
    assert(d.multiplier(true)==1.5f && d.multiplier(false)==1+level*.1f);
    int ticks=0;
    while(d.turbo && ++ticks<200) d.tick(false,1,0,0,.55f,0,true,false);
    assert(ticks==ArcadeDrift::duration[level] && d.blend==0);
  }
  for(int scenario=0;scenario<7;++scenario) {
    ArcadeDrift d;
    for(int i=0;i<45;++i) d.tick(true,1,0,.6f,.5f,.09f,true,false);
    for(int i=0;i<180;++i)
      d.tick(true,scenario==0?-1:1,scenario==1?1:0,.6f,
             scenario==2?0.f:scenario==3?-.5f:.5f,scenario==4?0.f:.1f,
             scenario!=5,scenario==6);
    d.tick(false,1,0,0,.5f,0,true,false);
    assert(!d.turbo && !d.charge);
  }
  ServiceBrake pedal;
  constexpr float dt = 1.f/60;
  assert(serviceTorque(.085f,.0045f) < .001f);
  assert(!pedal.settle(.009f,0,1,4,0));
  for (int step=1; step<=14; ++step) {
    float pressure = pedal.step(1,0,dt);
    assert(std::abs(pressure-std::min(1.f,step*dt/.22f)) < .00001f);
  }
  assert(pedal.settle(.009f,0,1,4,0));
  for (int i=0; i<120; ++i) {
    assert(pedal.step(0,0,dt)==1);
    assert(pedal.settle(.001f,0,1,4,0));
  }
  assert(pedal.step(0,-1,dt)==0 && !pedal.holding);
  assert(!pedal.settle(0,0,1,4,-1));
  assert(!pedal.settle(0,0,1,0,0));
  assert(!pedal.settle(0,0,-1,4,0));
  assert(!pedal.settle(0,.1f,1,4,0));
  assert(pedal.settle(.003f,0,1,4,0));
  assert(!pedal.settle(.04f,0,1,4,0));
  const auto grip = [](float speed, float angle, float slip, bool rear) {
    return lateralFactor(speed * speed, angle, .033f, slip, .25f, rear);
  };
  assert(lateralFactor(1,1,0,1,1,true) == 1.f);
  assert(lateralFactor(NAN,1,.03f,1,1,true) == 1.f);
  assert(recoveryTorque(0,true,0,1,1,INFINITY,.085f) == 0.f);
  assert(grip(.03f,.4f,0,true) > .99f);
  assert(grip(.35f,.4f,0,true) < grip(.12f,.4f,0,true));
  assert(grip(.35f,.4f,1,true) < grip(.35f,.4f,0,true));
  assert(grip(.35f,.4f,1,true) < grip(.35f,.4f,1,false));
  assert(grip(.35f,0,0,true) == 1);
  for (float up : {-1.f,0.f}) {
    assert(recoveryTorque(up,true,0,-1,-1,0,.085f) < 0);
    assert(recoveryTorque(up,true,0,1,1,0,.085f) > 0);
    assert(recoveryTorque(up,false,0,1,1,0,.085f) == 0);
    assert(recoveryTorque(up,true,.04f,1,1,0,.085f) == 0);
    assert(recoveryTorque(up,true,0,0,1,0,.085f) == 0);
    assert(recoveryTorque(up,true,0,1,0,0,.085f) == 0);
  }
  assert(recoveryTorque(1,true,0,1,1,0,.085f) == 0);
  Rocking rocking;
  assert(rocking.sample(1,0,0,.016f)==0);
  assert(rocking.sample(-1,0,0,.016f)>0);
  assert(rocking.sample(-1,0,1,.016f)==0);
  assert(rocking.sample(1,0,0,.016f)==0);
  Flight jump;
  for (int i=0;i<8;++i) jump.advance(0,false,1,.04f,.4f);
  assert(jump.phase == Phase::Jump);
  assert(jump.advance(3,false,1,0,-.9f) == .9f);
  assert(jump.phase == Phase::Landing);
  assert(jump.advance(4,false,1,0,-.9f)==0);
  jump.advance(0,true,-1,.01f,0);
  assert(jump.phase == Phase::Tipped);
  for(int i=0;i<200;++i) jump.advance(0,false,1,-.2f*i,-12);
  assert(jump.phase == Phase::Lost);
}
