#ifndef LAKEPORT_NATIVE_RUNTIME_FIXTURE_H
#define LAKEPORT_NATIVE_RUNTIME_FIXTURE_H
#include <stddef.h>
#include <stdint.h>
/* Test-only current C codec/mirror, not an application decision model. */
typedef struct LpaiRuntimeFixture LpaiRuntimeFixture;
LpaiRuntimeFixture *lpai_fixture_new(uint32_t reload);
void lpai_fixture_free(LpaiRuntimeFixture *);
/* Actions: initialize0, ack1, actual typed click2, drain3, stale-epoch drain4. */
const uint8_t *lpai_fixture_request(LpaiRuntimeFixture *,uint32_t action,size_t *length);
int lpai_fixture_accept(LpaiRuntimeFixture *,int32_t status,const uint8_t *,size_t,const uint8_t *,size_t);
uint32_t lpai_fixture_phase(const LpaiRuntimeFixture *);
int lpai_fixture_count_is(const LpaiRuntimeFixture *,const char *);
const char *lpai_fixture_error(const LpaiRuntimeFixture *);
#endif
