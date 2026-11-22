#include "../../../lakeport-host/native/event_value.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    int64_t out=17;
    assert(lp_event_milli(0,&out) && out==0);
    assert(lp_event_milli(-1.5,&out) && out==-1500);
    assert(lp_event_milli(0.0625,&out) && out==63);
    assert(lp_event_milli(-0.0625,&out) && out==-62);
    out=17;
    assert(!lp_event_milli(NAN,&out) && out==17);
    assert(!lp_event_milli(INFINITY,&out) && out==17);
    assert(!lp_event_milli(-INFINITY,&out) && out==17);
    assert(!lp_event_milli(0x1p63/1000.0,&out) && out==17);
    assert(!lp_event_milli(1e100,&out) && out==17);
    assert(!lp_event_milli(0,NULL));
    puts("event logical-pixel admission: PASS");
}
