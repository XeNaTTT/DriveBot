#include "../ios/DriveBotJolt/Sources/RallyScanEdge.h"
using namespace JPH;
struct Tire {
  float z;
  bool HasContact() const { return true; }
  RVec3 GetContactPosition() const { return RVec3(0,0,z); }
};
int main(){
  Tire front{.02f},back{-.02f};
  Tire *wheels[]={&front,&front,&back,&back};
  auto check=[&](float v,float pedal,float edge,float lift=0.f){
    return RallyScanEdge::stop(wheels,Vec3(0,lift,v),Vec3::sAxisZ(),pedal,1.f/60,
      [&](RVec3Arg p){return p.GetZ()<edge;});
  };
  if(!check(.55f,1,.04f) || !check(0,1,.024f)) return 1;
  if(check(0,-1,.024f) || check(.55f,1,.1f) || check(.5f,1,.03f,.25f)) return 2;
  return 0;
}
