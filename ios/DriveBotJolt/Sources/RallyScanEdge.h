#pragma once
#include <Jolt/Jolt.h>
#include <Jolt/Physics/Collision/CastResult.h>
#include <Jolt/Physics/Collision/RayCast.h>
#include <Jolt/Physics/Collision/NarrowPhaseQuery.h>
#include <cmath>

namespace RallyScanEdge {
using namespace JPH;
inline bool supported(const NarrowPhaseQuery &world, RVec3Arg p, ObjectLayer layer) {
  RayCastResult hit;
  const RRayCast ray(p + Vec3(0,.026f,0),Vec3(0,-.058f,0));
  return world.CastRay(ray,hit,{},SpecifiedObjectLayerFilter(layer));
}

// Project the leading axle against actual resident geometry, including LiDAR
// triangles and ramps. Never extend the world over an unseen drop.
template<class Wheels, class Probe>
bool stop(const Wheels &wheels, Vec3Arg velocity, Vec3Arg forward, float pedal, float dt, Probe probe) {
  if (std::abs(velocity.GetY())>.09f || std::abs(forward.GetY())>.12f) return false;
  Vec3 travel(velocity.GetX(),0,velocity.GetZ());
  const float speed=travel.Length();
  if (speed<.025f) {
    if (std::abs(pedal)<.05f) return false;
    travel=forward*(pedal<0 ? -1.f : 1.f);
  } else travel/=speed;
  const int first=travel.Dot(forward)<0 ? 2 : 0;
  const float reach=.009f+speed*dt*1.6f;
  for (int i=first;i<first+2;++i) {
    if (!wheels[i]->HasContact()) continue;
    const auto p=wheels[i]->GetContactPosition();
    if (!std::isfinite(p.GetX()) || !std::isfinite(p.GetY()) || !std::isfinite(p.GetZ())) continue;
    if (!probe(p+travel*reach)) return true;
  }
  return false;
}
}
