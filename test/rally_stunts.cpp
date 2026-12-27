#include "../ios/DriveBotJolt/Sources/RallyStunts.h"
#include <cstdio>
#include <cstdlib>
using namespace RallyStunts;
static int checks;
void expect(bool ok,const char *label) {
  ++checks;
  if (!ok) {std::printf("FAIL %s\n",label);std::exit(1);}
}
struct Run {
  Engine engine;
  Sample s;
  Output frame;
  std::array<Event,64> log{};
  unsigned count=0;
  Run() {
    s.p=Vec3::sZero();s.v=Vec3(0,0,.4f);s.mask=15;
    s.half=Vec3(.012f,.004f,.023f);ticks(20);
  }
  void ticks(int n) {
    for(int i=0;i<n;++i) {
      frame={};s.p+=s.v/hz;
      engine.tick(s,frame);
      for(unsigned j=0;j<frame.count && count<log.size();++j) log[count++]=frame.events[j];
    }
  }
  int number(std::string_view k) const {
    int n=0;for(unsigned i=0;i<count;++i) if(log[i].kind==k) ++n;
    return n;
  }
  Event event(std::string_view k) const {
    for(unsigned i=0;i<count;++i) if(log[i].kind==k) return log[i];
    return {"",0,0};
  }
  void launch(int n=30,Vec3 axis=Vec3::sAxisX(),float turns=0) {
    s.mask=0;
    for(int i=1;i<=n;++i) {
      s.q=Quat::sRotation(axis,2*pi*turns*i/n);s.omega=axis*(2*pi*turns*hz/n);
      s.v=Vec3(0,(n+1-2*i)*.045f,.4f);
      ticks(1);
    }
  }
  void land() {s.mask=15;s.v=Vec3(0,0,.4f);s.omega=Vec3::sZero();ticks(6);}
  void drift() {
    s.arcadeSlide=true;s.v=Vec3(.05f,0,.4f);ticks(32);
    s.arcadeSlide=false;s.v=Vec3(0,0,.4f);ticks(8);
  }
  void fast() {s.gas=1;s.v=Vec3(0,0,1);ticks(1);}
  void pass(bool contact=false) {
    s.count=1;auto &n=s.others[0];n.id=7;n.v=Vec3(0,0,-.25f);n.half=s.half;
    n.p=s.p+Vec3(.03f,0,.14f);
    for(int i=0;i<34;++i) {
      n.p+=n.v/hz;n.contact=contact && i==12;ticks(1);
    }
  }
};
int main() {
  Run normal;normal.ticks(300);expect(!normal.count,"normal");
  Run bump;bump.launch(4);bump.land();expect(!bump.count,"bump");
  Run air;air.launch(24);expect(!air.count,"wait for landing");air.land();
  expect(air.number("air")==1,"airtime");
  expect(std::abs(air.event("air").value-.4f)<.001f,"seconds");
  expect(std::abs(air.event("long").value-25*.4f/60)<.001f,"horizontal distance");
  expect(air.event("high").value>.05f,"peak");
  Run slope;slope.s.v=Vec3(0,.15f,.4f);slope.ticks(300);expect(!slope.count,"incline");
  Run slide;slide.s.v=Vec3(.22f,0,.4f);slide.s.slip=.33f;slide.ticks(32);
  slide.s.slip=0;slide.s.v=Vec3(0,0,.4f);slide.ticks(90);expect(slide.number("drift")==1,"drift once after control");
  Run curve;
  for(int i=0;i<80;i++) {
    curve.s.q=Quat::sRotation(Vec3::sAxisY(),i*.035f);
    curve.s.v=curve.s.q*Vec3(0,0,.45f);curve.ticks(1);
  }
  expect(!curve.count,"normal corner");
  Run flip;flip.launch(30,Vec3::sAxisX(),-1);flip.land();expect(flip.number("back")==1,"backflip");
  Run twice;twice.launch(40,Vec3::sAxisX(),2);twice.land();
  expect(twice.event("front").points==1200 && twice.number("front")==1,"double");
  Run wrap;wrap.s.mask=0;
  for(int i=0;i<24;i++) {wrap.s.q=Quat::sRotation(Vec3::sAxisY(),i%2?.01f:2*pi-.01f);wrap.ticks(1);}
  wrap.land();expect(!wrap.number("spin") && !wrap.number("roll"),"quaternion sign and wrap");
  Run roll;roll.launch(42,Vec3::sAxisZ(),2);roll.land();expect(roll.event("roll").value==2,"double barrel");
  for(int i=1;i<=4;++i) {
    Run spin;spin.launch(36,Vec3::sAxisY(),.5f*i);spin.land();
    expect(spin.number("spin")==1 && spin.event("spin").value==180*i,"highest yaw tier only");
  }
  Run side;side.s.mask=10;side.ticks(35);side.s.mask=15;side.ticks(20);expect(side.number("two")==1,"two wheels");
  Run bike;bike.s.bike=true;bike.s.mask=5;bike.ticks(35);bike.land();expect(!bike.count,"bike exclusion");
  Run pass;pass.pass();expect(pass.number("near")==1,"one pass");
  Run hit;hit.pass(true);expect(!hit.number("near"),"contact exclusion");
  expect(air.frame.chain==4 && air.frame.factor==2.5f,"combo");
  int sum=0;for(unsigned i=0;i<air.count;++i) sum+=air.log[i].points;
  expect(air.frame.total==int(std::round(sum*2.5f)),"multiplier");
  air.ticks(179);expect(!air.number("bank"),"three seconds");air.launch(30);
  expect(!air.number("bank"),"air freezes chain");air.land();air.ticks(180);
  expect(air.number("perfect")==2 && air.number("bank")==1 && air.frame.chain==0,"bank once");
  Run crash;crash.drift();crash.s.impact=.09f;crash.ticks(1);expect(crash.frame.chain==1,"light tap");
  crash.s.impact=.72f;crash.ticks(5);expect(crash.number("crash")==1 && !crash.frame.chain,"crash");
  Run failed;failed.drift();failed.launch(24,Vec3::sAxisZ(),.5f);failed.s.supported=true;failed.ticks(1);
  expect(failed.number("crash")==1 && !failed.number("air"),"roof landing");
  Run reset;reset.launch();reset.engine={};reset.land();expect(!reset.count,"reset");
  Run lost;lost.launch();lost.s.p=Vec3(30,0,0);lost.ticks(1);expect(lost.frame.interrupted && !lost.count,"teleport");
  Run swap;swap.launch();swap.engine={};swap.s.id=18;swap.land();expect(!swap.count,"switch");
  Run assist;assist.launch();assist.s.assist=true;assist.land();expect(!assist.count,"righting");
  Run invalid;invalid.s.v=Vec3(NAN,0,0);invalid.ticks(1);expect(invalid.frame.interrupted,"NaN");
  Run fast;fast.fast();fast.ticks(400);expect(fast.number("fast")==1,"held throttle");
  Run donuts;donuts.s.slip=.4f;donuts.s.omega=Vec3(0,pi,0);
  for(int i=1;i<=240;++i) {
    donuts.s.q=Quat::sRotation(Vec3::sAxisY(),2*pi*i/120);
    donuts.s.v=donuts.s.q*Vec3(.25f,0,.30f);donuts.ticks(1);
  }
  expect(donuts.number("donut")==2 && donuts.log[0].points>donuts.log[1].points,"donuts");
  Run stationary;stationary.s.v=Vec3::sZero();stationary.s.slip=1;stationary.ticks(600);expect(!stationary.count,"stationary");
  Run gap;gap.s.mask=0;gap.ticks(15);gap.land();expect(!gap.count,"missing flat mesh");
  Run full;full.launch(60);full.s.landing=2.9f;full.land();
  expect(full.number("mega")==1 && !full.number("perfect"),"long firm landing");
  Run change;change.launch();change.s.id++;change.land();expect(!change.count,"different chassis id");
  expect(fast.frame.chain==0 && !fast.number("bank"),"speed does not start a combo");
  Run arcade;arcade.drift();arcade.fast();arcade.drift();
  expect(arcade.number("drift")==2 && arcade.frame.chain==2 && arcade.frame.factor==1.5f,"two slides, no speed multiplier");
  Run stack;stack.drift();stack.s.mask=0;stack.launch(30,Vec3::sAxisZ(),1);stack.land();
  stack.launch(30,Vec3::sAxisZ(),1);stack.land();
  expect(stack.frame.chain>=9 && stack.frame.factor==5,"multiplier cap");
  stack.ticks(180);expect(stack.frame.bankedFactor==5,"committed factor");
  Run tracked;tracked.drift();tracked.launch();tracked.engine={};tracked.land();tracked.ticks(200);
  expect(!tracked.number("bank") && !tracked.number("crash"),"tracking invalidation");
  Run nos;nos.s.nos=true;nos.fast();expect(!nos.count,"higher boost threshold");
  nos.s.v=Vec3(0,0,1.45f);nos.ticks(60);expect(nos.number("fast")==1,"boost target once");
  normal.ticks(216000);expect(!normal.count && sizeof(Engine)<4096 && sizeof(Output)<1024,"bounded hour");
  std::printf("%d checks passed, engine %zu bytes, output %zu bytes\n",checks,sizeof(Engine),sizeof(Output));
}
