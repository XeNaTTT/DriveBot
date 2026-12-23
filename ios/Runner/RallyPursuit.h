#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <math.h>

// Simulation seconds only. No wall clock, UIKit or AR state in the director.
typedef struct { float x,y,z; } RRLocation;
enum { RRPatrol, RRPursuit, RRInvestigate, RRSearch, RREscaped, RRBusted };
enum { RRTheft, RRCrash, RRRam, RRPoliceHit, RRDestroyed, RRShot, RRBarrier, RREvasion };
static const int rrOffences[]={100,40,50,100,150,80,100,50};
static const int rrThresholds[]={100,250,450,700,1000};
static const double rrSearchTimes[]={0,6,10,15,20,25};
typedef struct {
  int points,level,highest,phase,reward;
  double time,lastSeen,began,stop,until,nextReward,nextEvasion,lastRam;
  RRLocation known,velocity;
  uint64_t vehicle,seenEvents[32];
  int cursor;
  bool walking,paused,witnessed;
} RRWanted;

static inline int rrWantedLevel(int points) {
  int n=0;
  while(n<5 && points>=rrThresholds[n]) ++n;
  return n;
}
static inline bool rrOffend(RRWanted *w,int kind,uint64_t event,RRLocation place) {
  if(w->paused || kind<0 || kind>7 || !event || w->phase==RRBusted ||
     !isfinite(place.x+place.y+place.z)) return false;
  for(int i=0;i<32;++i) if(w->seenEvents[i]==event) return false;
  w->seenEvents[w->cursor++ % 32]=event;
  w->cursor%=32;
  if(!w->level && w->points+rrOffences[kind]>=rrThresholds[0]) {
    w->known=place; w->velocity=(RRLocation){0}; w->vehicle=0; w->walking=false;
    w->witnessed=false; w->lastSeen=w->began=w->time;
    w->phase=RRInvestigate; w->reward=0;
  }
  w->points=(int)fmin(1200,w->points+rrOffences[kind]);
  w->level=rrWantedLevel(w->points);
  if(w->level>w->highest) w->highest=w->level;
  return true;
}
static inline bool rrTrafficImpact(RRWanted *w,uint64_t event,RRLocation p,
                                   float speed,bool responsible,bool police,bool barrier) {
  if(!isfinite(speed) || !responsible || speed<.24f || w->paused) return false;
  int kind=police ? (barrier ? RRBarrier : RRPoliceHit) :
    (w->lastRam>0 && w->time-w->lastRam<7 ? RRRam : RRCrash);
  if(!rrOffend(w,kind,event,p)) return false;
  if(!police) w->lastRam=w->time;
  return true;
}
static inline int rrPoliceBudget(int level,int cells,bool pressure) {
  int capacity=cells<6 ? 0 : cells<32 ? 1 : cells<72 ? 2 : cells<136 ? 3 : 4;
  return (int)fmin(fmin(pressure ? 2 : 4,capacity),level);
}

static inline bool rrFlightRoom(float clearance,bool swept,bool knownFloor) {
  return isfinite(clearance) && clearance>.20f && !swept && knownFloor;
}
static inline float rrBeamRange(float limit,float real,float virtualHit) {
  return fmaxf(0,fminf(limit,fminf(real,virtualHit)));
}

static inline bool rrRoadblock(int level,float approach,bool broad,bool bypass,bool entrance) {
  return level>=3 && approach>.34f && broad && bypass && !entrance;
}

static inline bool rrSight(float distance,float cosine,bool obstructed,bool airborne) {
  return !obstructed && isfinite(distance) && distance>0 && distance<(airborne ? .94f : .76f)
    && (distance<.115f || cosine>(airborne ? .54f : .30f));
}
// First intersection parameter on a finite segment. Return >1 for a miss.
static inline float rrBlock(RRLocation a,RRLocation b,RRLocation lo,RRLocation hi) {
  float start=0,end=1;
  float origin[]={a.x,a.y,a.z}, delta[]={b.x-a.x,b.y-a.y,b.z-a.z};
  float low[]={lo.x,lo.y,lo.z}, high[]={hi.x,hi.y,hi.z};
  for(int i=0;i<3;i++) {
    if(fabsf(delta[i])<1e-7f) {
      if(origin[i]<low[i] || origin[i]>high[i]) return 2;
    } else {
      float u=(low[i]-origin[i])/delta[i],v=(high[i]-origin[i])/delta[i];
      start=fmaxf(start,fminf(u,v));end=fminf(end,fmaxf(u,v));
      if(start>end) return 2;
    }
  }
  return start;
}

static inline bool rrPathFits(float rise,float headroom,float height,float width,float gap) {
  return fabsf(rise)<=.022f && headroom>height && gap>=width+.004f;
}
static inline bool rrSafeSpawn(float player,float nearest,bool confirmed,int stars) {
  return confirmed && player> (stars ? .225f : .36f) && nearest>.083f;
}
typedef struct { double stalled,reverse; int failures; } RRStuck;
static inline int rrUnstick(RRStuck *s,double dt,bool demanding,float speed) {
  if(s->reverse>0) { s->reverse-=dt; return -1; }
  s->stalled=demanding && speed<.018f ? s->stalled+dt : 0;
  if(speed>.12f) s->failures=0;
  if(s->stalled>.82) {
    s->stalled=0; s->reverse=.52;
    s->failures=(s->failures%4)+1;
    return 0;
  }
  return 1;
}
static inline float rrBrakeTarget(float distance,float maxSpeed,float angle,bool pedestrian) {
  float margin=pedestrian ? .067f : .037f;
  return fminf(maxSpeed/(1+1.35f*fabsf(angle)),sqrtf(fmaxf(0,(distance-margin)*1.25f)));
}

static inline double rrSearchProgress(RRWanted w) {
  return w.level ? fmin(1,(w.time-w.lastSeen)/rrSearchTimes[w.level]) : 0;
}
static inline void rrEndPursuit(RRWanted *w,int result) {
  double duration=w->time-w->began;
  w->reward=0;
  if(result==RREscaped && w->witnessed && w->time>=w->nextReward) {
    w->reward=100*w->highest+25*(int)fmin(10,duration/10);
    w->nextReward=w->time+45;
  }
  w->phase=result; w->until=w->time+2;
  w->points=w->level=w->highest=0;
  w->stop=w->lastRam=0;
}
// A sighting belongs to a police observer. Hidden target inputs never refresh memory.
static inline void rrPursue(RRWanted *w,double dt,bool visible,bool close,
  RRLocation p,RRLocation velocity,uint64_t vehicle,bool walking,float speed) {
  if(w->paused || !isfinite(dt) || dt<=0 || dt>.1) return;
  w->time+=dt;
  if(!w->level) {
    if(w->time>=w->until) w->phase=RRPatrol;
    return;
  }
  if(visible && isfinite(p.x+p.y+p.z+velocity.x+velocity.y+velocity.z)) {
    w->lastSeen=w->time; w->known=p; w->velocity=velocity;
    w->vehicle=vehicle; w->walking=walking; w->witnessed=true; w->phase=RRPursuit;
    float arrestSpeed = walking ? .055f : .027f;
    if(close && isfinite(speed) && speed<arrestSpeed) {
      w->stop+=dt;
      if(w->stop>=3) rrEndPursuit(w,RRBusted);
    } else {
      if(w->stop>1.3 && speed>.09f && w->time>w->nextEvasion) {
        w->points+=rrOffences[RREvasion]; w->level=rrWantedLevel(w->points);
        w->highest=w->level; w->nextEvasion=w->time+12;
      }
      w->stop=0;
    }
  } else {
    w->stop=0;
    double lost=w->time-w->lastSeen;
    if(lost>.35) w->phase=lost<1.6 ? RRInvestigate : RRSearch;
    if(lost>=rrSearchTimes[w->level]) rrEndPursuit(w,RREscaped);
  }
}
