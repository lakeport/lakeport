#include "../../../lakeport-host/native/element_value.h"
#include "complete_element_fixture.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static void success(bool (*fn)(LpElementDecodeContext *, const LpDataTerm *,
                               LpElementValue **),
                    LpDataTerm *t) {
  LpElementDecodeContext c = {0};
  LpElementValue *v = NULL;
  assert(fn(&c, t, &v));
  LpElementValue *copy = NULL;
  assert(lp_element_value_clone(&c, v, &copy));
  lp_element_value_free(copy);
  lp_element_value_free(v);
  tf(t);
}
static void fail(bool (*fn)(LpElementDecodeContext *, const LpDataTerm *,
                            LpElementValue **),
                 LpDataTerm *t) {
  LpElementDecodeContext c = {0};
  LpElementValue *v = NULL;
  assert(!fn(&c, t, &v));
  assert(!v);
  tf(t);
}
static void mutations(LpDataTerm *root, LpDataTerm *t, LpElementValue *prior) {
  if (!t)
    return;
  LpTermTag saved = t->tag;
  t->tag = LP_TERM_HANDLE;
  LpElementDecodeContext c = {0};
  LpElementValue *out = prior;
  assert(!lp_element_props_decode(&c, root, &out));
  assert(out == prior);
  t->tag = saved;
  mutations(root, t->a, prior);
  mutations(root, t->b, prior);
}
static void injection(LpDataTerm *t) {
  LpElementDecodeContext c = {0};
  LpElementValue *v = NULL;
  assert(lp_element_props_decode(&c, t, &v));
  size_t n = c.attempts;
  mutations(t, t, v);
  for (size_t i = 1; i <= n; i++) {
    LpElementDecodeContext q = {.fail_at = i};
    LpElementValue *out = v;
    assert(!lp_element_props_decode(&q, t, &out));
    assert(out == v);
    assert(q.attempts == i);
  }
  LpElementDecodeContext q = {0};
  LpElementValue *copy = NULL;
  assert(lp_element_value_clone(&q, v, &copy));
  size_t clones = q.attempts;
  lp_element_value_free(copy);
  copy = NULL;
  for (size_t i = 1; i <= clones; i++) {
    LpElementDecodeContext a = {.fail_at = i};
    LpElementDecodeContext seed = {0};
    LpElementValue *out = NULL;
    assert(lp_element_value_clone(&seed, v, &out));
    LpElementValue *prior = out;
    assert(!lp_element_value_clone(&a, v, &out));
    assert(out == prior);
    assert(a.attempts == i);
    lp_element_value_free(out);
  }
  printf("allocation sweep: decode=%zu clone=%zu\n", n, clones);
  lp_element_value_free(v);
  tf(t);
}
static LpDataTerm *specimen(void) {
  LpDataTerm *ps[] = {
      pair(s("duplicate"), nv(3, s("a"))),
      pair(s("duplicate"),
           nv(4, seq((LpDataTerm *[]){nv(1, node(LP_TERM_BOOL_TRUE)),
                                      nv(2, node(LP_TERM_INT_NEG_M1))},
                     2)))}; /* fix signed integer below */
  return props(ct(3, 5, R(s("Widget"), seq(ps, 2))), some(nat(UINT32_MAX)));
}
int main(void) {
  /* Dimensions are optional strings, including expressions and empty values.
   * A numeric dimension is a shape error, not an implicit conversion. */
  {
    LpDataTerm *t =
        props(ct(3, 3,
                 R(s("src"), s("alt"), nat(0), some(s("calc(100% - 2px)")),
                   some(s("")), nat(0), nat(0))),
              none());
    LpElementDecodeContext context = {0};
    LpElementValue *decoded = NULL;
    assert(lp_element_props_decode(&context, t, &decoded));
    LpElementContentKind kind;
    assert(lp_element_props_kind(decoded, &kind) && kind == LP_CONTENT_IMAGE);
    const LpElementValue *image =
        lp_element_value_at(lp_element_value_at(decoded, 0), 1);
    LpElementString width, height;
    assert(lp_element_value_string(lp_element_value_at(image, 3), &width));
    assert(width.length == strlen("calc(100% - 2px)"));
    assert(!memcmp(width.data, "calc(100% - 2px)", width.length));
    assert(lp_element_value_string(lp_element_value_at(image, 4), &height));
    assert(height.length == 0);
    assert(!lp_element_props_allows_children(decoded));
    lp_element_value_free(decoded);
    tf(t);
    fail(lp_element_props_decode,
         props(ct(3, 3,
                  R(s("src"), s("alt"), nat(0), some(nat(24)), none(), nat(0),
                    nat(0))),
               none()));
  }
  for (size_t n = 65534; n <= 65536; n++) {
    char *p = malloc(n);
    memset(p, 'x', n);
    p[10] = 0;
    p[n - 4] = (char)0xf0;
    p[n - 3] = (char)0x9f;
    p[n - 2] = (char)0x98;
    p[n - 1] = (char)0x80;
    LpDataTerm *t = props(ct(3, 6, pair(nat(4), strn(p, n))), none());
    LpElementDecodeContext c = {0};
    LpElementValue *v = NULL;
    assert(lp_element_props_decode(&c, t, &v));
    assert(v->as.vector.items[0]->as.vector.items[2]->as.span.len == n);
    assert(
        !memcmp(v->as.vector.items[0]->as.vector.items[2]->as.span.ptr, p, n));
    lp_element_value_free(v);
    tf(t);
    free(p);
  }
  for (unsigned k = 0; k < 7; k++) {
    LpDataTerm *x =
        k == 0   ? ct(3, 0, nat(11))
        : k == 1 ? ct(3, 1, unit())
        : k == 2 ? input()
        : k == 3 ? ct(3, 3,
                      R(s("src"), s("alt"), nat(4), some(s("calc(100% - 2px)")),
                        some(s("24rem")), nat(1), nat(2)))
        : k == 4
            ? ct(3, 4,
                 R(nat(13), seq((LpDataTerm *[]){pair(nat(36), s("v"))}, 1)))
        : k == 5 ? ct(3, 5, R(s("View"), empty()))
                 : ct(3, 6, pair(nat(4), s("text")));
    success(lp_element_props_decode, props(x, none()));
  }
  uint64_t ids[] = {0, UINT32_MAX, UINT64_C(4294967296), UINT64_C(4294967303)};
  for (size_t i = 0; i < 4; i++) {
    LpDataTerm *t = props(input(), some(nat(ids[i])));
    if (i < 2)
      success(lp_element_props_decode, t);
    else
      fail(lp_element_props_decode, t);
  }
  for (int obj = 0; obj < 2; obj++) {
    size_t n = 10001;
    LpDataTerm **x = calloc(n, sizeof(*x));
    for (size_t i = 0; i < n; i++)
      x[i] = obj ? pair(s("dup"), nv(3, s("v"))) : nv(0, NULL);
    LpDataTerm *t = nv(obj ? 5 : 4, seq(x, n));
    free(x);
    LpElementDecodeContext c = {0};
    LpElementValue *v = NULL;
    assert(lp_element_native_decode(&c, t, &v));
    assert(v->as.vector.items[1]->as.vector.count == n);
    lp_element_value_free(v);
    tf(t);
  }
  /* Balanced canonical shape and deterministic midpoint, not merely flattening.
   */
  fail(lp_element_native_decode,
       nv(4, ct(1, 2, pair(empty(), seq((LpDataTerm *[]){nv(0, NULL)}, 1)))));
  LpDataTerm *a[] = {nv(0, NULL), nv(0, NULL), nv(0, NULL)};
  fail(lp_element_native_decode,
       nv(4, ct(1, 2, pair(seq(a, 2), seq(a + 2, 1)))));
  fail(lp_element_native_decode, nv(4, ct(1, 3, unit())));
  fail(lp_element_native_decode, ct(0, 6, unit()));
  fail(lp_element_props_decode, props(ct(3, 0, nat(12)), none()));
  fail(lp_element_props_decode,
       props(ct(3, 2, R(s("v"), unit(), none(), s("p"), nat(2))), none()));
  LpDataTerm *t = props(input(), none());
  LpDataTerm *binding[] = {R(nat(0), unit()), R(nat(0), unit())};
  LpDataTerm *q = t->a;
  for (int i = 0; i < 3; i++)
    q = q->b;
  tf(q->a);
  q->a = seq(binding, 2);
  fail(lp_element_props_decode, t);
  /* exact record arity */ t = props(input(), none());
  q = t->a;
  while (q->b->tag == LP_TERM_PAIR)
    q = q->b;
  tf(q->b);
  q->b = pair(unit(), unit());
  fail(lp_element_props_decode, t);
  /* True nesting crosses physical 512; within-depth recursive specimen passes.
   */
  for (unsigned depth = 170; depth <= 171; depth++) {
    t = nv(0, NULL);
    for (unsigned i = 0; i < depth; i++)
      t = nv(4, seq(&t, 1));
    if (depth == 170)
      success(lp_element_native_decode, t);
    else
      fail(lp_element_native_decode, t);
  }
  /* arbitrary precision, 257-byte signed negative magnitude */ t =
      node(LP_TERM_INT_NEG_M1);
  t->nat_len = 257;
  t->nat_le = malloc(257);
  memset(t->nat_le, 255, 257);
  success(lp_element_native_decode, nv(2, t));
  /* all event branches, touch contacts via balanced Sequence */
  for (unsigned k = 0; k <= 16; k++) {
    LpDataTerm *p;
    if (k == 0 || k == 7 || k == 8)
      p = unit();
    else if (k <= 4 || (k >= 10 && k <= 13)) {
      LpDataTerm *pointer =
          R(nat(1), node(LP_TERM_INT_NONNEG), node(LP_TERM_INT_NEG_M1), nat(2),
            nat(3),
            R(node(LP_TERM_BOOL_TRUE), node(LP_TERM_BOOL_FALSE),
              node(LP_TERM_BOOL_TRUE), node(LP_TERM_BOOL_FALSE)));
      p = k <= 4 ? pointer : seq(&pointer, 1);
    } else if (k <= 6)
      p = R(s("key"), s("code"), node(LP_TERM_BOOL_FALSE),
            R(node(LP_TERM_BOOL_FALSE), node(LP_TERM_BOOL_FALSE),
              node(LP_TERM_BOOL_FALSE), node(LP_TERM_BOOL_FALSE)));
    else if (k == 9)
      p = R(node(LP_TERM_INT_NONNEG), node(LP_TERM_INT_NONNEG),
            node(LP_TERM_INT_NONNEG), node(LP_TERM_INT_NONNEG));
    else
      p = R(node(LP_TERM_INT_NONNEG), node(LP_TERM_INT_NONNEG),
            node(LP_TERM_INT_NONNEG), node(LP_TERM_INT_NONNEG), nat(1000));
    success(lp_element_event_decode, ct(2, k, p));
  }
  fail(lp_element_event_decode, ct(2, 17, unit()));
  LpElementDecodeContext c = {0};
  LpElementValue *old = NULL, *next = NULL, *w = NULL;
  t = props(input(), none());
  assert(lp_element_props_decode(&c, t, &old));
  tf(t);
  t = props(input(), none());
  assert(lp_element_props_decode(&c, t, &next));
  tf(t);
  t = ct(5, 1, s("committed"));
  assert(lp_element_policy_decode(&c, t, &w));
  assert(lp_element_update_validate(&c, old, next, w, true));
  assert(!lp_element_update_validate(&c, old, next, w, false));
  tf(t);
  t = ct(5, 1, s("wrong"));
  assert(lp_element_policy_decode(&c, t, &w));
  assert(!lp_element_update_validate(&c, old, next, w, true));
  tf(t);
  t = ct(5, 0, unit());
  assert(lp_element_policy_decode(&c, t, &w));
  assert(lp_element_update_validate(&c, old, next, w, true));
  tf(t);
  t = props(ct(3, 1, unit()), none());
  assert(lp_element_props_decode(&c, t, &next));
  tf(t);
  assert(!lp_element_update_validate(&c, old, next, w, true));
  lp_element_value_free(old);
  lp_element_value_free(next);
  lp_element_value_free(w);
  /* Preserve legal for noninput; write illegal even with matching text. */
  c = (LpElementDecodeContext){0};
  old = next = w = NULL;
  t = props(ct(3, 6, pair(nat(0), s("committed"))), none());
  assert(lp_element_props_decode(&c, t, &old));
  assert(lp_element_props_decode(&c, t, &next));
  tf(t);
  t = ct(5, 1, s("committed"));
  assert(lp_element_policy_decode(&c, t, &w));
  assert(!lp_element_update_validate(&c, old, next, w, true));
  tf(t);
  t = ct(5, 0, unit());
  assert(lp_element_policy_decode(&c, t, &w));
  assert(lp_element_update_validate(&c, old, next, w, true));
  tf(t);
  lp_element_value_free(old);
  lp_element_value_free(next);
  lp_element_value_free(w);
  /* None versus present empty stays discriminated. */
  old = NULL;
  t = props(input(), none());
  assert(lp_element_props_decode(&c, t, &old));
  assert(old->as.vector.items[0]->as.vector.items[2]->kind ==
         LP_ELEMENT_STRING);
  assert(old->as.vector.items[0]->as.vector.items[2]->as.span.len == 0);
  assert(old->as.vector.items[4]->kind == LP_ELEMENT_NONE);
  lp_element_value_free(old);
  tf(t);
  fail(lp_element_props_decode, props(ct(3, 4, R(nat(14), empty())), none()));
  fail(lp_element_policy_decode, ct(5, 2, unit()));
  fail(lp_element_policy_decode, ct(5, 0, s("")));
  fail(lp_element_props_decode, props(ct(1, 1, unit()), none()));
  /* Rich input exercises all optional/presentation allocations. */
  t = props(input(), some(nat(0)));
  q = t->a;
  for (int i = 0; i < 4; i++)
    q = q->b;
  tf(q->a);
  q->a = some(R(strn("a\0b", 3), node(LP_TERM_BOOL_TRUE)));
  q = q->b;
  tf(q->a);
  q->a = some(R(s("flip"), nat(UINT64_MAX), nat(4)));
  q = q->b;
  tf(q->a);
  LpDataTerm *sp[] = {pair(s("--x"), s("1")), pair(s("--x"), s("2"))};
  q->a = R(s("class"), seq(sp, 2),
           seq((LpDataTerm *[]){pair(s("data"), s(""))}, 1));
  injection(t);
  injection(specimen());
  puts("PASS canonical complete element discrimination corpus");
  return 0;
}
