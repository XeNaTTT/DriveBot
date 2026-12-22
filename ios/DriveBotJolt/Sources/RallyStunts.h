#pragma once
#include <Jolt/Jolt.h>
#include <Jolt/Math/Quat.h>
#include <array>
#include <algorithm>
#include <cmath>

// Read-only observer. All samples use metres, seconds, +Z forward and +Y up.
namespace RallyStunts {
using JPH::Vec3;
using JPH::Quat;
constexpr float hz=60, pi=3.14159265f;
struct Configuration {
  int warmup=18, air=12, big=30, mega=60, confirm=6, drift=21, stable=6, two=21, window=180;
  float launch=.12f, travel=.05f, height=.012f, minSpeed=.16f, angle=15*pi/180, slip=.055f;
  float crash=.49f, hardLanding=1.65f, perfect=1.05f, alignment=.95f, spin=2.4f;
  float passGap=.016f, relative=.23f, npcSpeed=.035f, top=.94f, rearm=.55f;
  int airtime=100,bigAir=250,megaAir=500,donut=150,flip=500,roll=600,doubleFlip=1200;
  int spins[4]={150,300,500,800};
  int near=200,clean=250,fast=50;
  float distanceRate=540,heightRate=3100,driftRate=640,twoRate=700;
  int jumpCap=1000,heightCap=750,driftCap=1000,twoCap=500;
  float increment=.5f, maxFactor=5;
};
struct Neighbor {
  unsigned id=0;
  Vec3 p=Vec3::sZero(), v=Vec3::sZero(), half=Vec3::sZero();
  Quat q=Quat::sIdentity();
  bool contact=false;
};
struct Sample : Neighbor {
  Vec3 omega=Vec3::sZero(),normal=Vec3::sAxisY();
  unsigned mask=0;
  float slip=0,impact=0,landing=0,limit=1,gas=0;
  bool supported=false,assist=false,nos=false,bike=false;
  std::array<Neighbor,8> others{};
  unsigned count=0;
};
struct Event { const char *kind; float value; int points; };
struct Output {
  std::array<Event,24> events{};
  unsigned count=0;
  float distance=0, peak=0, progress=0, factor=1, remaining=0;
  int total=0, chain=0;
  const char *active=nullptr;
  bool interrupted=false;
  void emit(const char *kind,float value=0,int points=0) {
    if (count<events.size()) events[count++]={kind,value,points};
  }
};
struct Engine {
  Configuration cfg;
  void tick(const Sample &,Output &) {}
};
}
