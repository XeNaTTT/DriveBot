#pragma once
#include <stdbool.h>
#include <math.h>
static inline bool rrUnlocked(bool permanent, long long score) { return permanent || score >= 10000; }
static inline bool rrPass(float x,float z,float X,float Z,float dy,double dt) {
  if (!(dt>0 && dt<0.16 && fabsf(dy)<0.055f && hypotf(X-x,Z-z)<0.12f)) return false;
  if (!((z<0 && Z>=0)||(z>0 && Z<=0))) return false;
  return fabsf(x+(X-x)*(-z/(Z-z)))<0.068f;
}
static inline bool rrTaxiStop(bool driving,bool passenger,float distance,float radius,float speed,float limit) {
  return driving && passenger && distance>=0 && distance<=radius && fabsf(speed)<=limit;
}
