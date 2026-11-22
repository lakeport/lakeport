#ifndef LP_EFFECT_REQ_TEST_ALLOC_H
#define LP_EFFECT_REQ_TEST_ALLOC_H
#include <stddef.h>
#include <stdlib.h>
#ifdef __cplusplus
extern "C" {
#endif
void *lp_span_test_malloc(size_t n);
void *lp_span_test_calloc(size_t n, size_t s);
void *lp_span_test_realloc(void *p, size_t n);
void lp_span_test_free(void *p);
#ifdef __cplusplus
}
#endif
#ifdef LP_EFFECT_TEST_ALLOC_OVERRIDE
#define malloc lp_span_test_malloc
#define calloc lp_span_test_calloc
#define realloc lp_span_test_realloc
#define free lp_span_test_free
#endif
#endif
