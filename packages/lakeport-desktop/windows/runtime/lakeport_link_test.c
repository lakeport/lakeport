/* Link with the selected compiler-emitted production root and ABI5 runtime. */
#include "lakeport.h"
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
int main(void) {
    assert(lp_glue_abi()==5 && lp_wire_schema()==3);
    assert(lp_ptr_bytes()==sizeof(uintptr_t));
    uint32_t a=lp_open(), b=lp_open();
    assert(a && b && a!=b);
    assert(lp_reserve(a,131072,262144,262144)==LP_OK);
    assert(lp_reserve(b,131072,262144,262144)==LP_OK);
    assert(lp_in_buf(a) && lp_in_buf(b) && lp_in_buf(a)!=lp_in_buf(b));
    assert(lp_init(a)==LP_OK && lp_init(b)==LP_OK);
    assert(lp_dispose(a)==LP_OK);
    assert(lp_lifecycle(b)==LP_READY);
    assert(lp_dispose(b)==LP_OK);
    assert(lp_release(a)==LP_OK && lp_release(b)==LP_OK);
    puts("PASS ABI5 production-root instance lifecycle");
    return 0;
}
