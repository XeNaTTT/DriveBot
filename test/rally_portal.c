#include "../ios/Runner/RallyPortalMath.h"
#include <assert.h>
int main(void) {
  assert(!rrUnlocked(false,9999));
  assert(rrUnlocked(false,10000) && rrUnlocked(true,0));
  assert(rrPass(0,-.02,0,.01,.01,.02));
  assert(!rrPass(.09,-.02,.09,.01,.01,.02));
  assert(!rrPass(0,-.5,0,.5,.01,.02));
  assert(!rrPass(0,-.01,0,.01,.01,2));
  assert(rrTaxiStop(true,true,.02,.06,.01,.015));
  assert(!rrTaxiStop(true,false,.02,.06,.01,.015));
  assert(!rrTaxiStop(true,true,.08,.06,.01,.015));
  assert(!rrTaxiStop(true,true,.02,.06,.2,.015));
  assert(!rrTaxiStop(false,true,.02,.06,.01,.015));
}
