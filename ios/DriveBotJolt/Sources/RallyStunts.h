#pragma once
#include <Jolt/Jolt.h>
#include <Jolt/Math/Quat.h>
#include <array>
#include <algorithm>
#include <cmath>
#include <string_view>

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
  int near=200,clean=250,fast=0;
  float distanceRate=540,heightRate=3100,driftRate=640,twoRate=700;
  int jumpCap=1000,heightCap=750,driftCap=1000,twoCap=500;
  float maxSpeed=8, maxSpin=100, stepSlack=.009f, maxDeltaV=3.5f;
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
  bool supported=false,assist=false,nos=false,bike=false,arcadeSlide=false;
  std::array<Neighbor,8> others{};
  unsigned count=0;
};
struct Event { const char *kind; float value; int points; };
struct Output {
  std::array<Event,24> events{};
  unsigned count=0;
  float distance=0, peak=0, progress=0, factor=1, remaining=0;
  int total=0, chain=0;
  float bankedFactor=0;
  const char *active=nullptr;
  bool interrupted=false;
  void emit(const char *kind,float value=0,int points=0) {
    if (count<events.size()) events[count++]={kind,value,points};
  }
};
inline float horizontal(Vec3 v) { return std::hypot(v.GetX(),v.GetZ()); }
inline int bits(unsigned m) { return int(m&1)+int((m>>1)&1)+int((m>>2)&1)+int((m>>3)&1); }
struct Rotation {
  float current=0,best=0;
  void add(float delta) {
    if (delta*current<0 && std::abs(delta)>.012f) current=0;
    current+=delta;
    if (std::abs(current)>std::abs(best)) best=current;
  }
  int turns(float unit=2*pi) const { return int((std::abs(best)+.001f)/unit); }
};
struct Flight {
  Vec3 start=Vec3::sZero(),end=Vec3::sZero();
  int ticks=0,settled=0,wait=0;
  float high=0;
  bool precise=true,launched=false;
  Rotation pitch,roll,yaw;
  void rotate(Quat from,const Sample &s) {
    // Shortest quaternion arc. Angular velocity rejects transform-only corrections.
    Quat d=s.q*from.Conjugated();
    Vec3 xyz=d.GetXYZ();
    float n=xyz.Length();
    if (n<1.e-6f) return;
    Vec3 axis=xyz*((d.GetW()<0 ? -1.f : 1.f)/n);
    float angle=2*std::atan2(n,std::abs(d.GetW()));
    if (s.omega.Dot(axis)<angle*hz*.35f) return;
    Vec3 local=from.Conjugated()*axis;
    float x=local.GetX(), z=local.GetZ(), y=axis.GetY();
    // Assign each increment to one axis only, even when inverted.
    if (std::abs(y)>std::max(std::abs(x),std::abs(z))) yaw.add(y*angle);
    else if (std::abs(x)>std::abs(z)) pitch.add(x*angle);
    else roll.add(z*angle);
  }
  void finish(const Configuration &c,Output &out) const {
    if (ticks<c.air) return;
    out.emit(ticks>=c.mega?"mega":ticks>=c.big?"big":"air",ticks/hz);
    float length=horizontal(end-start);
    if (length>=c.travel) out.emit("long",length);
    if (high>=c.height) out.emit("high",high);
    if (pitch.turns()) out.emit(pitch.best>0?"front":"back",float(pitch.turns()));
    if (roll.turns()) out.emit("roll",float(roll.turns()));
    if (yaw.turns(pi)) out.emit("spin",float(std::min(4,yaw.turns(pi))*180));
    if (precise) out.emit("perfect");
  }
};
struct Encounter {
  unsigned id=0;
  bool used=false,close=false,blocked=false;
  int idle=0;
  Vec3 approach=Vec3::sZero();
};
struct Passing {
  std::array<Encounter,8> entries{};
  // Project the actual oriented collision boxes, including roll and pitch.
  static float radius(const Neighbor &n,Vec3 axis) {
    return (n.q.Conjugated()*axis).Abs().Dot(n.half);
  }
  static float clearance(const Sample &s,const Neighbor &n,Vec3 diff) {
    float gap=-1;
    for (Vec3 axis:{s.q*Vec3::sAxisX(),s.q*Vec3::sAxisZ(),n.q*Vec3::sAxisX(),n.q*Vec3::sAxisZ()})
      gap=std::max(gap,std::abs(diff.Dot(axis))-radius(n,axis)-radius(s,axis));
    return gap;
  }
  void update(const Sample &s,const Configuration &c,Output &out) {
    for(auto &e:entries) if(e.used && ++e.idle>2) e={};
    for(unsigned i=0;i<s.count;++i) {
      const auto &n=s.others[i];
      Vec3 d=n.p-s.p,v=s.v-n.v;
      if (!std::isfinite(d.LengthSq()+v.LengthSq()+n.q.LengthSq()) ||
          !n.q.IsNormalized() || d.LengthSq()>.18f*.18f) continue;
      Encounter *slot=nullptr;
      for(auto &e:entries) if(e.used && e.id==n.id) slot=&e;
      if(!slot) for(auto &e:entries) if(!e.used) {slot=&e;e.id=n.id;e.used=true;break;}
      if(!slot) continue;
      auto &e=*slot; e.idle=0;
      if(n.contact || s.impact>0) e.blocked=true;
      if(e.blocked || horizontal(n.v)<c.npcSpeed || horizontal(v)<c.relative ||
         horizontal(s.v)<c.minSpeed || std::abs(d.GetY())>.009f) continue;
      if(!e.close && d.Dot(v)>0) e.approach=v.Normalized();
      float gap=clearance(s,n,d);
      if(gap<=0) e.blocked=true;
      if(gap>0 && gap<c.passGap && e.approach.LengthSq()>.9f) e.close=true;
      if(!e.blocked && e.close && d.Dot(e.approach)<-.05f && d.Dot(v)<0 && gap>c.passGap) {
        out.emit("near"); e.blocked=true;
      }
    }
  }
};
struct Ground {
  float driftLength=0,angleSum=0,speedSum=0,twoLength=0,circle=0;
  int drifting=0,quiet=0,two=0,donuts=0;
  unsigned side=0;
  bool fast=false;
  Passing passing;
  void update(const Sample &s,const Neighbor &prev,float speed,float moved,const Configuration &c,Output &out) {
    if(speed<c.rearm*s.limit) fast=false;
    if(!fast && speed>=c.top*s.limit*(s.nos?1.5f:1.f) && s.gas>.7f && bits(s.mask)>=3) {
      out.emit("fast",speed); fast=true;
    }
    bool leaning=!s.bike && (s.mask==5 || s.mask==10) && speed>=c.minSpeed && moved>.0005f;
    if(!leaning || side!=s.mask) {
      if(two>=c.two) out.emit("two",twoLength,two);
      two=0; twoLength=0;
    }
    if(leaning) { side=s.mask; ++two; twoLength+=moved; }
    Vec3 local=s.q.Conjugated()*s.v;
    float a=std::atan2(std::abs(local.GetX()),std::abs(local.GetZ()));
    bool slide=bits(s.mask)>=2 && speed>=c.minSpeed && moved>.0008f && ((a>=c.angle && s.slip>=c.slip) || s.arcadeSlide);
    if(slide) {
      ++drifting; quiet=0; driftLength+=moved; angleSum+=a; speedSum+=speed;
      float yaw=(s.q*prev.q.Conjugated()).GetRotationAngle(Vec3::sAxisY());
      if(yaw*s.omega.GetY()>0 && std::abs(yaw)<.85f) {
        if(circle*yaw<0 && std::abs(yaw)>.02f) circle=0;
        circle+=yaw;
      }
      if(std::abs(circle)>=2*pi-.001f && drifting>=c.drift) {
        out.emit("donut",float(++donuts)); circle-=std::copysign(2*pi,circle);
      }
    } else if(drifting && ++quiet>=c.stable) {
      if(!donuts && drifting>=c.drift && a<c.angle && speed>.055f && bits(s.mask)>=3) {
        int quality=int(100*(angleSum+speedSum)/drifting+drifting);
        out.emit("drift",driftLength,quality);
      }
      drifting=quiet=donuts=0; circle=driftLength=angleSum=speedSum=0;
    }
    if(drifting>=c.drift) {out.active="drift";out.progress=driftLength;}
    else if(two>=c.two) {out.active="two";out.progress=twoLength;}
    passing.update(s,c,out);
  }
};
struct Detector {
  Neighbor prev;
  unsigned previousMask=0;
  bool initialized=false,armed=false,airborne=false;
  int steady=0;
  Flight flight;
  Ground ground;
  bool update(const Sample &s,const Configuration &c,Output &out) {
    out.active=nullptr;out.progress=0;
    if(!std::isfinite(s.p.LengthSq()+s.v.LengthSq()+s.q.LengthSq()+s.omega.LengthSq()+s.normal.LengthSq()+
                      s.slip+s.gas+s.impact+s.landing+s.limit) || !s.q.IsNormalized() || s.assist ||
       s.mask>15 || s.count>8 || s.limit<=0 || s.v.LengthSq()>c.maxSpeed*c.maxSpeed || s.omega.LengthSq()>c.maxSpin*c.maxSpin) {
      out.interrupted=true;return false;
    }
    Vec3 step=s.p-prev.p;
    float moved=horizontal(step), speed=horizontal(s.v),up=(s.q*Vec3::sAxisY()).GetY();
    bool stable=bits(s.mask)>=3 && up>.65f;
    if(initialized && (s.id!=prev.id || step.Length()>c.stepSlack+std::max(prev.v.Length(),s.v.Length())/hz ||
        std::abs(prev.q.Dot(s.q))<.75f || ((s.v-prev.v).Length()>c.maxDeltaV && !s.mask && !s.supported))) {
      out.interrupted=true;return false;
    }
    Neighbor last=prev;
    unsigned lastMask=previousMask;
    prev=s;previousMask=s.mask;initialized=true;
    if(!armed) {
      steady=stable?steady+1:0;
      armed=steady>=c.warmup;
      return false;
    }
    if(s.impact>=c.crash || (up<.35f && (s.supported || s.mask)) || (s.landing>c.hardLanding && up<.55f)) {
      if(airborne && flight.ticks>=c.air) out.emit("failed");
      else out.emit("crash");
      *this={};return false;
    }
    if(moved>.00008f && speed>.008f) out.distance+=step.Length();
    out.peak=std::max(out.peak,speed);
    if(!airborne && !s.mask && !s.supported) {
      if(!lastMask || (last.v.GetY()<c.launch && horizontal(last.v)<c.minSpeed)) {
        armed=false; steady=0;ground={};return false;
      }
      airborne=true;flight={};flight.start=last.p;flight.launched=last.v.GetY()>=c.launch;
      bool latch=ground.fast;ground={};ground.fast=latch;
    }
    if(airborne) {
      auto &f=flight;
      if(!s.mask && !s.supported && !f.wait) {
        ++f.ticks;
        f.launched |= s.v.GetY()>=c.launch;
        f.high=std::max(f.high,s.p.GetY()-f.start.GetY());
        f.rotate(last.q,s);
        if(f.ticks>=c.air) {
          out.active=f.ticks>=c.mega?"mega":f.ticks>=c.big?"big":"air";
          out.progress=f.ticks/hz;
        }
        if(f.ticks>360) out.interrupted=true;
        return true;
      }
      if(!f.wait) {
        f.end=s.p;
        // A missing flat mesh patch is not a launch. Descending ledges require
        // real horizontal travel and a lower landing surface.
        if(f.ticks>=c.air && !f.launched &&
           (f.end.GetY()>f.start.GetY()-.02f || horizontal(f.end-f.start)<c.travel)) {
          out.interrupted=true;return false;
        }
      }
      ++f.wait;
      f.settled=stable?f.settled+1:0;
      f.precise &= s.landing<=c.perfect && s.impact<.12f && speed>.07f &&
                   s.omega.Length()<c.spin && (s.q*Vec3::sAxisY()).Dot(s.normal)>=c.alignment;
      if(f.settled>=c.confirm) { f.finish(c,out); airborne=false; }
      else if(f.wait>=45) {out.emit("failed");*this={};}
      return true;
    }
    if(up>.48f && bits(s.mask)>=2) ground.update(s,last,speed,moved,c,out);
    else { bool latch=ground.fast;ground={};ground.fast=latch; }
    return ground.drifting>0;
  }
};
struct Scoring {
  static int score(const Event &e,const Configuration &c) {
    std::string_view k=e.kind;
    if(k=="air" || k=="big" || k=="mega") {
      int base=k=="mega"?c.megaAir:k=="big"?c.bigAir:c.airtime;
      int start=k=="mega"?c.mega:k=="big"?c.big:c.air;
      return base+std::max(0,int((e.value-start/hz)*150));
    }
    if(k=="long") return std::clamp(int(e.value*c.distanceRate),100,c.jumpCap);
    if(k=="high") return std::clamp(int(e.value*c.heightRate),100,c.heightCap);
    if(k=="drift") return std::clamp(int(e.value*c.driftRate)+e.points,50,c.driftCap);
    if(k=="two") return std::clamp(int(e.value*c.twoRate)+e.points,100,c.twoCap);
    if(k=="donut") return std::max(15,int(c.donut/e.value));
    if(k=="near") return c.near;
    if(k=="fast") return c.fast;
    if(k=="perfect") return c.clean;
    if(k=="spin") return c.spins[std::clamp(int(e.value/180)-1,0,3)];
    if(k=="roll" || k=="back" || k=="front")
      return e.value>=2 ? c.doubleFlip+int(e.value-2)*c.flip : k=="roll"?c.roll:c.flip;
    return 0;
  }
};
struct Combo {
  int chain=0,base=0,left=0;
  float factor(const Configuration &c) const {
    return std::min(c.maxFactor,1+std::max(0,chain-1)*c.increment);
  }
  int total(const Configuration &c) const {return int(std::round(base*factor(c)));}
  void apply(unsigned first,bool busy,const Configuration &c,Output &out) {
    bool scored=false;
    for(unsigned i=first;i<out.count;++i) {
      auto &e=out.events[i];
      if(std::string_view(e.kind)=="failed") {
        e.kind="crash";
        *this={};break;
      }
      if(std::string_view(e.kind)=="crash") {
        out.count=i+(chain>0);
        *this={};break;
      }
      e.points=Scoring::score(e,c);
      if(e.points>0) {
        scored=true;
        chain=std::min(1000000,chain+1);
        base=std::min(100000000,base+e.points);
        left=c.window;
      }
    }
    if(chain && !busy && !scored && --left<=0) {
      out.emit("bank",float(chain),total(c));
      out.bankedFactor=factor(c);
      *this={};
    }
    out.remaining=float(left)/c.window;out.total=total(c);out.chain=chain;out.factor=factor(c);
  }
};
struct Engine {
  Configuration cfg;
  Detector detector;
  Combo combo;
  void tick(const Sample &s,Output &out) {
    unsigned first=out.count;
    bool busy=detector.update(s,cfg,out);
    if(out.interrupted) {
      detector={};combo={};out={};out.interrupted=true;
      return;
    }
    combo.apply(first,busy,cfg,out);
  }
};
}
