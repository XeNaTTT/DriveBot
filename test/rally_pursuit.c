#include "../ios/Runner/RallyPursuit.h"
#include <stdio.h>
#include <stdlib.h>
static int checks;
#define CHECK(x) do { ++checks; if(!(x)) { fprintf(stderr,"Failed line %d: %s\n",__LINE__,#x); exit(1); } } while(0)
int main(void) {
  RRWanted w={0};
  RRLocation p={0};
  CHECK(!rrTrafficImpact(&w,1,p,.05,true,false,false));
  CHECK(!rrTrafficImpact(&w,2,p,.8,false,true,false));
  CHECK(rrOffend(&w,RRTheft,3,p) && w.level==1);
  CHECK(!rrOffend(&w,RRTheft,3,p) && w.points==100);
  for(int i=0;i<5;i++){
    CHECK(rrWantedLevel(rrThresholds[i])==i+1);
    CHECK(rrWantedLevel(rrThresholds[i]-1)==i);
  }
  CHECK(rrPoliceBudget(5,150,false)==4 && rrPoliceBudget(5,150,true)==2);
  CHECK(rrPoliceBudget(5,15,false)==1);
  rrPursue(&w,.07,true,false,p,p,32,false,.3);
  RRLocation hidden={1,0,1};
  for(int i=0;i<30;i++) rrPursue(&w,.07,false,false,hidden,p,64,true,0);
  CHECK(w.phase==RRSearch && w.vehicle==32 && !w.walking && w.known.x==0);
  rrPursue(&w,.07,true,false,hidden,p,64,true,0);
  CHECK(w.phase==RRPursuit && w.walking && w.vehicle==64 && rrSearchProgress(w)==0);
  w.paused=true;
  double before=w.time;
  rrPursue(&w,.07,true,true,p,p,0,false,0);
  CHECK(w.time==before && !rrOffend(&w,RRShot,55,p));
  w.paused=false;
  for(int i=0;i<90;i++) rrPursue(&w,.07,false,false,p,p,0,false,0);
  CHECK(!w.points && w.phase==RREscaped && w.reward>0);
  CHECK(!rrPathFits(.05,.2,.03,.02,.08));
  CHECK(rrPathFits(.01,.025,.02,.02,.08) && !rrPathFits(0,.025,.032,.02,.08));
  CHECK(!rrSafeSpawn(.02,1,true,2) && !rrSafeSpawn(.8,1,false,1));
  CHECK(rrBrakeTarget(.06,.6,0,true)==0 && rrBrakeTarget(.06,.6,0,false)>0);
  RRStuck stuck={0};
  for(int i=0;i<14;i++) rrUnstick(&stuck,.067,true,0);
  CHECK(rrUnstick(&stuck,.067,true,0)<0 && stuck.failures==1);
  RRLocation wall={.3,-1,-1},top={.4,1,1},goal={.6,0,0};
  CHECK(rrSight(.6,.9,false,false) && !rrSight(.6,-1,false,false));
  CHECK(!rrSight(.6,1,rrBlock(p,goal,wall,top)<1,false));
  CHECK(!rrSight(.6,1,rrBlock(p,goal,wall,top)<1,true));
  CHECK(rrBlock(p,goal,(RRLocation){.2,-1,.1},top)>1);
  CHECK(!rrRoadblock(4,.6,true,false,false) && !rrRoadblock(3,.6,true,true,true));
  CHECK(rrRoadblock(3,.6,true,true,false) && !rrRoadblock(2,.6,true,true,false));
  rrOffend(&w,RRTheft,278,p);
  for(int i=0;i<20;i++) rrPursue(&w,.067,true,true,p,p,1,false,.01);
  CHECK(w.stop>1 && w.phase==RRPursuit);
  rrPursue(&w,.067,true,true,p,p,1,false,.18);
  CHECK(w.stop==0 && w.points==150);
  for(int i=0;i<46;i++) rrPursue(&w,.067,true,true,p,p,1,false,.01);
  CHECK(w.phase==RRBusted && w.points==0);
  CHECK(!rrFlightRoom(.12,false,true) && !rrFlightRoom(.4,true,true));
  CHECK(rrFlightRoom(.4,false,true) && !rrFlightRoom(.4,false,false));
  CHECK(rrBeamRange(.7,.5,.3)==.3f && rrBeamRange(.7,.22,.4)==.22f);
  RRWanted switcher={0};
  rrOffend(&switcher,RRTheft,1,p);
  rrPursue(&switcher,.06,true,false,p,p,23,false,.2);
  rrPursue(&switcher,.06,false,false,hidden,p,0,true,0);
  CHECK(switcher.vehicle==23 && !switcher.walking);
  rrPursue(&switcher,.06,true,false,hidden,p,0,true,0);
  CHECK(switcher.walking && switcher.known.x==1);
  rrPursue(&switcher,.06,false,false,p,p,44,false,.2);
  CHECK(switcher.walking && switcher.vehicle==0 && switcher.known.x==1);
  for(int n=0;n<100;n++) {
    rrOffend(&switcher,RRTheft,1000+n,p);
    rrPursue(&switcher,.07,true,false,p,p,23,false,.2);
    for(int i=0;i<100;i++) rrPursue(&switcher,.07,false,false,hidden,p,64,true,0);
    CHECK(switcher.level==0 && switcher.cursor<32);
    if(n==0) CHECK(switcher.reward==100);
    if(n==1) CHECK(!switcher.reward);
  }
  printf("%d pursuit checks passed\n",checks);
}
