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
  printf("%d pursuit checks passed\n",checks);
}
