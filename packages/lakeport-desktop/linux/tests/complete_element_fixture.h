#ifndef LAKEPORT_COMPLETE_ELEMENT_FIXTURE_H
#define LAKEPORT_COMPLETE_ELEMENT_FIXTURE_H
#include "../../../lakeport-host/native/element_value.h"
#include <assert.h>
#include <stdlib.h>
#include <string.h>
static inline LpDataTerm *node(LpTermTag k) {
  LpDataTerm *t = calloc(1, sizeof(*t));
  assert(t);
  t->tag = k;
  return t;
}
static inline void mag(uint64_t n, uint8_t **p, size_t *l) {
  *p = calloc(8, 1);
  assert(*p);
  while (n) {
    (*p)[(*l)++] = n & 255;
    n >>= 8;
  }
}
static inline LpDataTerm *nat(uint64_t n) {
  LpDataTerm *t = node(LP_TERM_NAT);
  mag(n, &t->nat_le, &t->nat_len);
  return t;
}
static inline LpDataTerm *unit(void) { return node(LP_TERM_UNIT); }
static inline LpDataTerm *pair(LpDataTerm *a, LpDataTerm *b) {
  LpDataTerm *t = node(LP_TERM_PAIR);
  t->a = a;
  t->b = b;
  return t;
}
static inline LpDataTerm *ct(unsigned f, unsigned k, LpDataTerm *a) {
  LpDataTerm *t = node(LP_TERM_CTOR);
  mag(f, &t->nat_le, &t->nat_len);
  mag(k, &t->nat2_le, &t->nat2_len);
  t->a = a;
  return t;
}
static inline LpDataTerm *strn(const void *p, size_t n) {
  LpDataTerm *t = node(LP_TERM_STRING);
  t->blob = malloc(n + 1);
  assert(t->blob);
  memcpy(t->blob, p, n);
  t->blob_len = n;
  return t;
}
static inline LpDataTerm *s(const char *p) { return strn(p, strlen(p)); }
static inline LpDataTerm *some(LpDataTerm *a) {
  LpDataTerm *t = node(LP_TERM_SOME);
  t->a = a;
  return t;
}
static inline LpDataTerm *none(void) { return node(LP_TERM_NONE); }
static inline LpDataTerm *r(LpDataTerm **x, size_t n) {
  LpDataTerm *t = unit();
  while (n)
    t = pair(x[--n], t);
  return t;
}
#define R(...)                                                                 \
  r((LpDataTerm *[]){__VA_ARGS__},                                             \
    sizeof((LpDataTerm *[]){__VA_ARGS__}) / sizeof(LpDataTerm *))
static inline LpDataTerm *seq(LpDataTerm **x, size_t n) {
  if (!n)
    return ct(1, 0, unit());
  if (n == 1)
    return ct(1, 1, x[0]);
  return ct(1, 2, pair(seq(x, n / 2), seq(x + n / 2, n - n / 2)));
}
static inline LpDataTerm *empty(void) { return seq(NULL, 0); }
static inline void tf(LpDataTerm *t) {
  if (!t)
    return;
  tf(t->a);
  tf(t->b);
  free(t->nat_le);
  free(t->nat2_le);
  free(t->blob);
  free(t);
}
static inline LpDataTerm *nv(unsigned k, LpDataTerm *p) {
  return ct(0, k, k ? R(p) : unit());
}
static inline LpDataTerm *props(LpDataTerm *content, LpDataTerm *drag) {
  return ct(4, 0,
            R(content, s("label"), node(LP_TERM_BOOL_TRUE), empty(), none(),
              none(), R(s("class"), empty(), empty()), drag, none()));
}
static inline LpDataTerm *input(void) {
  return ct(3, 2,
            R(s("committed"), unit(), some(s("")),
              strn("\0\xf0\x9f\x98\x80", 5), nat(1)));
}

#endif
