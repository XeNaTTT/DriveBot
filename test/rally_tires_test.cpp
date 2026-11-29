#include "../ios/DriveBotJolt/Sources/RallyTires.h"
#include <cassert>

int main() {
  using namespace RallyTires;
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
}
