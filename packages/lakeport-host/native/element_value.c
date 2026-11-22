/* Canonical schema-3 semantic projection. Owns exact spans and ordered DTOs;
 * all failed decoding/cloning leaves the caller's prior owned value intact. */
#include "element_value.h"
#include <limits.h>
#include <stdlib.h>
#include <string.h>

const LpElementValue *lp_element_value_at(const LpElementValue *v,
                                          size_t index) {
  return v && v->kind == LP_ELEMENT_VECTOR && index < v->as.vector.count
             ? v->as.vector.items[index]
             : NULL;
}

bool lp_element_value_string(const LpElementValue *v, LpElementString *out) {
  if (!v || !out || v->kind != LP_ELEMENT_STRING)
    return false;
  *out = (LpElementString){v->as.span.ptr, v->as.span.len};
  return true;
}

bool lp_element_value_tag(const LpElementValue *v, uint32_t *out) {
  if (!v || !out || v->kind != LP_ELEMENT_TAG)
    return false;
  *out = v->as.tag;
  return true;
}

bool lp_element_string_equals(LpElementString a, LpElementString b) {
  return a.length == b.length &&
         (!a.length || !memcmp(a.data, b.data, a.length));
}

bool lp_element_props_kind(const LpElementValue *props,
                           LpElementContentKind *out) {
  uint32_t tag;
  if (!out ||
      !lp_element_value_tag(
          lp_element_value_at(lp_element_value_at(props, 0), 0), &tag) ||
      tag > LP_CONTENT_HR)
    return false;
  *out = (LpElementContentKind)tag;
  return true;
}

bool lp_element_props_subscribed(const LpElementValue *props, uint32_t kind) {
  const LpElementValue *events = lp_element_value_at(props, 3);
  if (kind > 26 || !events || events->kind != LP_ELEMENT_VECTOR)
    return false;
  for (size_t i = 0; i < events->as.vector.count; ++i) {
    uint32_t actual;
    if (lp_element_value_tag(lp_element_value_at(events, i), &actual) &&
        actual == kind)
      return true;
  }
  return false;
}

bool lp_element_props_allows_children(const LpElementValue *props) {
  LpElementContentKind kind;
  return lp_element_props_kind(props, &kind) && kind != LP_CONTENT_INPUT &&
         kind != LP_CONTENT_IMAGE && kind != LP_CONTENT_TEXT &&
         kind != LP_CONTENT_HR;
}

const LpElementValue *lp_element_props_a11y(const LpElementValue *props) {
  return lp_element_value_at(props, 9);
}

bool lp_element_router_title(const LpElementValue *props, LpElementString *out) {
  const LpElementValue *router = lp_element_value_at(props, 4);
  if (!router || router->kind != LP_ELEMENT_VECTOR)
    return false;
  return lp_element_value_string(lp_element_value_at(router, 2), out);
}

static void *element_alloc(LpElementDecodeContext *c, size_t n, size_t s) {
  if (s && n > SIZE_MAX / s) {
    c->error = "allocation overflow";
    return NULL;
  }
  c->attempts++;
  if (c->fail_at == c->attempts) {
    c->error = "allocation failure";
    return NULL;
  }
  void *p = calloc(n ? n : 1, s ? s : 1);
  if (!p)
    c->error = "allocation failure";
  return p;
}
void lp_element_value_free(LpElementValue *v) {
  if (!v)
    return;
  if (v->kind == LP_ELEMENT_VECTOR) {
    for (size_t i = 0; i < v->as.vector.count; i++)
      lp_element_value_free(v->as.vector.items[i]);
    free(v->as.vector.items);
  } else if (v->kind == LP_ELEMENT_STRING || v->kind == LP_ELEMENT_INTEGER)
    free(v->as.span.ptr);
  free(v);
}
static LpElementValue *element_val(LpElementDecodeContext *c,
                                   LpElementValueKind k) {
  LpElementValue *v = element_alloc(c, 1, sizeof(*v));
  if (v)
    v->kind = k;
  return v;
}
static LpElementValue *element_vec(LpElementDecodeContext *c, size_t n) {
  LpElementValue *v = element_val(c, LP_ELEMENT_VECTOR);
  if (v) {
    v->as.vector.items = element_alloc(c, n, sizeof(LpElementValue *));
    if (!v->as.vector.items) {
      lp_element_value_free(v);
      return NULL;
    }
    v->as.vector.count = n;
  }
  return v;
}
static LpElementValue *element_tag(LpElementDecodeContext *c, unsigned n) {
  LpElementValue *v = element_val(c, LP_ELEMENT_TAG);
  if (v)
    v->as.tag = n;
  return v;
}
static LpElementValue *element_span(LpElementDecodeContext *c,
                                    LpElementValueKind k, const void *p,
                                    size_t n, bool neg) {
  if (n == SIZE_MAX || (!p && n))
    return NULL;
  LpElementValue *v = element_val(c, k);
  if (v) {
    v->as.span.ptr = element_alloc(c, n + 1, 1);
    if (!v->as.span.ptr) {
      lp_element_value_free(v);
      return NULL;
    }
    if (n)
      memcpy(v->as.span.ptr, p, n);
    v->as.span.len = n;
    v->as.span.negative = neg;
  }
  return v;
}
static bool element_magnitude(const uint8_t *p, size_t n) {
  return (!n || p) && (!n || p[n - 1] != 0);
}
static bool element_small(const uint8_t *p, size_t n, uint32_t *out) {
  if (n > 4 || !element_magnitude(p, n))
    return false;
  *out = 0;
  for (size_t i = 0; i < n; i++)
    *out |= (uint32_t)p[i] << (8 * i);
  return true;
}
static bool element_ctor(const LpDataTerm *t, unsigned f, unsigned *k) {
  uint32_t a, b;
  if (!t || t->tag != LP_TERM_CTOR ||
      !element_small(t->nat_le, t->nat_len, &a) || a != f ||
      !element_small(t->nat2_le, t->nat2_len, &b))
    return false;
  *k = b;
  return true;
}
static bool element_utf8(const unsigned char *p, size_t n) {
  for (size_t i = 0; i < n;) {
    unsigned a = p[i++], v, need, min;
    if (a < 128)
      continue;
    if (a >= 194 && a <= 223) {
      need = 1;
      v = a & 31;
      min = 128;
    } else if (a >= 224 && a <= 239) {
      need = 2;
      v = a & 15;
      min = 2048;
    } else if (a >= 240 && a <= 244) {
      need = 3;
      v = a & 7;
      min = 65536;
    } else
      return false;
    if (need > n - i)
      return false;
    while (need--) {
      a = p[i++];
      if ((a & 192) != 128)
        return false;
      v = v * 64 + (a & 63);
    }
    if (v < min || v > 0x10ffff || (v >= 0xd800 && v <= 0xdfff))
      return false;
  }
  return true;
}
/* Exact encoded Term byte count, root consumes one of 512 depth units.
 * Only semantic primitives used by this contract admitted. Reject stray fields
 * so hand-built input cannot hide unvalidated subtrees. */
static bool element_physical(LpElementDecodeContext *c, const LpDataTerm *t,
                             unsigned d, size_t *bytes) {
  if (!t || !d) {
    c->error = "physical depth exceeds 512";
    return false;
  }
  size_t n = 1;
  bool a = false, b = false;
  switch (t->tag) {
  case LP_TERM_UNIT:
  case LP_TERM_BOOL_FALSE:
  case LP_TERM_BOOL_TRUE:
  case LP_TERM_NONE:
    break;
  case LP_TERM_NAT:
  case LP_TERM_INT_NONNEG:
  case LP_TERM_INT_NEG_M1:
    if (!element_magnitude(t->nat_le, t->nat_len) ||
        t->nat_len > LP_RAW_MAX_BYTES - 5)
      return false;
    n += 4 + t->nat_len;
    break;
  case LP_TERM_STRING:
    if (t->blob_len > LP_RAW_MAX_BYTES - 5 || (!t->blob && t->blob_len) ||
        !element_utf8(t->blob, t->blob_len))
      return false;
    n += 4 + t->blob_len;
    break;
  case LP_TERM_PAIR:
    a = b = true;
    break;
  case LP_TERM_SOME:
    a = true;
    break;
  case LP_TERM_CTOR:
    if (!element_magnitude(t->nat_le, t->nat_len) ||
        !element_magnitude(t->nat2_le, t->nat2_len) ||
        t->nat_len > LP_RAW_MAX_BYTES - 9 ||
        t->nat2_len > LP_RAW_MAX_BYTES - 9 - t->nat_len)
      return false;
    n += 8 + t->nat_len + t->nat2_len;
    a = true;
    break;
  default:
    return false;
  }
  if ((!a && t->a) || (!b && t->b))
    return false;
  size_t x;
  if (a) {
    if (!element_physical(c, t->a, d - 1, &x) || x > LP_RAW_MAX_BYTES - n)
      return false;
    n += x;
  }
  if (b) {
    if (!element_physical(c, t->b, d - 1, &x) || x > LP_RAW_MAX_BYTES - n)
      return false;
    n += x;
  }
  *bytes = n;
  return true;
}
static LpElementValue *element_decode(LpElementDecodeContext *,
                                      const LpDataTerm *, char);
static LpElementValue *element_fields(LpElementDecodeContext *c,
                                      const LpDataTerm *t, const char *s,
                                      bool pair) {
  size_t n = strlen(s);
  LpElementValue *v = element_vec(c, n);
  if (!v)
    return NULL;
  for (size_t i = 0; i < n; i++) {
    const LpDataTerm *x;
    if (pair && i == n - 1)
      x = t;
    else {
      if (!t || t->tag != LP_TERM_PAIR)
        goto bad;
      x = t->a;
      t = t->b;
    }
    v->as.vector.items[i] = element_decode(c, x, s[i]);
    if (!v->as.vector.items[i])
      goto bad;
  }
  if (!pair && (!t || t->tag != LP_TERM_UNIT))
    goto bad;
  return v;
bad:
  lp_element_value_free(v);
  return NULL;
}
static bool element_countseq(const LpDataTerm *t, size_t *n) {
  unsigned k;
  if (!element_ctor(t, 1, &k))
    return false;
  if (k == 0) {
    *n = 0;
    return t->a && t->a->tag == LP_TERM_UNIT;
  }
  if (k == 1) {
    *n = 1;
    return true;
  }
  if (k != 2 || !t->a || t->a->tag != LP_TERM_PAIR)
    return false;
  size_t l, r;
  if (!element_countseq(t->a->a, &l) || !element_countseq(t->a->b, &r) || !l ||
      !r || l > SIZE_MAX - r || l != (l + r) / 2)
    return false;
  *n = l + r;
  return true;
}
static bool element_fillseq(LpElementDecodeContext *c, const LpDataTerm *t,
                            char k, LpElementValue *v, size_t *i) {
  unsigned z;
  if (!element_ctor(t, 1, &z))
    return false;
  if (z == 0)
    return true;
  if (z == 2)
    return element_fillseq(c, t->a->a, k, v, i) &&
           element_fillseq(c, t->a->b, k, v, i);
  LpElementValue *x = NULL;
  if (k == 'B') {
    LpElementValue *p = element_fields(c, t->a, "eu", false);
    if (!p)
      return false;
    x = p->as.vector.items[0];
    p->as.vector.items[0] = NULL;
    lp_element_value_free(p);
    for (size_t j = 0; j < *i; j++)
      if (v->as.vector.items[j]->as.tag == x->as.tag) {
        lp_element_value_free(x);
        return false;
      }
  } else if (k == 'P' || k == 'A' || k == 'S')
    x = element_fields(c, t->a, k == 'P' ? "sV" : k == 'A' ? "as" : "ss", true);
  else if (k == '6')
    x = element_fields(c, t->a, "e7", false);
  else
    x = element_decode(c, t->a, k == 'N' ? 'V' : 'p');
  if (!x)
    return false;
  v->as.vector.items[(*i)++] = x;
  return true;
}
static LpElementValue *element_seq(LpElementDecodeContext *c,
                                   const LpDataTerm *t, char k) {
  size_t n, i = 0;
  if (!element_countseq(t, &n))
    return NULL;
  LpElementValue *v = element_vec(c, n);
  if (v && !element_fillseq(c, t, k, v, &i)) {
    lp_element_value_free(v);
    return NULL;
  }
  return v;
}
static LpElementValue *element_headed(LpElementDecodeContext *c, unsigned k,
                                      LpElementValue *p) {
  if (!p)
    return NULL;
  LpElementValue *v = element_vec(c, p->as.vector.count + 1);
  if (v) {
    v->as.vector.items[0] = element_tag(c, k);
    if (!v->as.vector.items[0]) {
      lp_element_value_free(v);
      v = NULL;
    } else
      for (size_t i = 0; i < p->as.vector.count; i++) {
        v->as.vector.items[i + 1] = p->as.vector.items[i];
        p->as.vector.items[i] = NULL;
      }
  }
  lp_element_value_free(p);
  return v;
}
static LpElementValue *element_fields_tail(LpElementDecodeContext *c,
                                           const LpDataTerm *t, const char *s,
                                           const LpDataTerm **tail) {
  size_t n = strlen(s);
  LpElementValue *v = element_vec(c, n + 1);
  if (!v)
    return NULL;
  for (size_t i = 0; i < n; i++) {
    if (!t || t->tag != LP_TERM_PAIR)
      goto bad;
    v->as.vector.items[i] = element_decode(c, t->a, s[i]);
    if (!v->as.vector.items[i])
      goto bad;
    t = t->b;
  }
  *tail = t;
  return v;
bad:
  lp_element_value_free(v);
  return NULL;
}
static LpElementValue *decode_input_rich_text(LpElementDecodeContext *c,
                                              const LpDataTerm *t) {
  LpElementValue *v = element_fields(c, t, "ww145b", false);
  if (!v)
    return NULL;
  LpElementValue **it = v->as.vector.items;
  if (it[0]->kind == LP_ELEMENT_NONE && it[1]->kind == LP_ELEMENT_NONE &&
      it[2]->as.tag == 2 && it[3]->kind == LP_ELEMENT_NONE &&
      it[4]->kind == LP_ELEMENT_NONE && !it[5]->as.boolean) {
    lp_element_value_free(v);
    return NULL;
  }
  return v;
}
static LpElementValue *decode_props_extras(LpElementDecodeContext *c,
                                           const LpDataTerm *t) {
  LpElementValue *v = element_fields(c, t, "689", false);
  if (!v)
    return NULL;
  LpElementValue **it = v->as.vector.items;
  if (it[0]->as.vector.count == 0 && it[1]->kind == LP_ELEMENT_NONE &&
      it[2]->kind == LP_ELEMENT_NONE) {
    lp_element_value_free(v);
    return NULL;
  }
  return v;
}
static LpElementValue *decode_input_extras_opt(LpElementDecodeContext *c,
                                               const LpDataTerm *t) {
  if (!t)
    return NULL;
  if (t->tag == LP_TERM_NONE)
    return element_val(c, LP_ELEMENT_NONE);
  if (t->tag != LP_TERM_SOME)
    return NULL;
  const LpDataTerm *tail = NULL;
  LpElementValue *v = element_fields_tail(c, t->a, "qbbooobbooo", &tail);
  if (!v)
    return NULL;
  LpElementValue **it = v->as.vector.items;
  if (tail && tail->tag == LP_TERM_UNIT) {
    v->as.vector.count = 11;
    if (it[0]->as.tag == 0 && !it[1]->as.boolean && !it[2]->as.boolean &&
        it[3]->kind == LP_ELEMENT_NONE && it[4]->kind == LP_ELEMENT_NONE &&
        it[5]->kind == LP_ELEMENT_NONE && !it[6]->as.boolean &&
        !it[7]->as.boolean && it[8]->kind == LP_ELEMENT_NONE &&
        it[9]->kind == LP_ELEMENT_NONE && it[10]->kind == LP_ELEMENT_NONE) {
      lp_element_value_free(v);
      return NULL;
    }
    return v;
  }
  if (tail && tail->tag == LP_TERM_PAIR && tail->b &&
      tail->b->tag == LP_TERM_UNIT) {
    v->as.vector.items[11] = decode_input_rich_text(c, tail->a);
    if (!v->as.vector.items[11]) {
      lp_element_value_free(v);
      return NULL;
    }
    return v;
  }
  lp_element_value_free(v);
  return NULL;
}
static LpElementValue *decode_a11y_opt(LpElementDecodeContext *c,
                                       const LpDataTerm *t) {
  if (!t)
    return NULL;
  if (t->tag == LP_TERM_NONE)
    return element_val(c, LP_ELEMENT_NONE);
  if (t->tag != LP_TERM_SOME)
    return NULL;
  LpElementValue *v = element_fields(c, t->a, "oYQoooOOZZOOUOoXF", false);
  if (!v)
    return NULL;
  bool all_none = true;
  for (size_t i = 0; i < 17; i++)
    if (v->as.vector.items[i]->kind != LP_ELEMENT_NONE) {
      all_none = false;
      break;
    }
  if (all_none) {
    lp_element_value_free(v);
    return NULL;
  }
  return v;
}
static LpElementValue *element_decode(LpElementDecodeContext *c,
                                      const LpDataTerm *t, char k) {
  if (!t)
    return NULL;
  uint32_t n;
  unsigned z;
  if (k == 's')
    return t->tag == LP_TERM_STRING
               ? element_span(c, LP_ELEMENT_STRING, t->blob, t->blob_len, false)
               : NULL;
  if (k == 'u')
    return t->tag == LP_TERM_UNIT ? element_val(c, LP_ELEMENT_UNIT) : NULL;
  if (k == 'b') {
    if (t->tag != LP_TERM_BOOL_FALSE && t->tag != LP_TERM_BOOL_TRUE)
      return NULL;
    LpElementValue *v = element_val(c, LP_ELEMENT_BOOL);
    if (v)
      v->as.boolean = t->tag == LP_TERM_BOOL_TRUE;
    return v;
  }
  if (k == 'i' || k == 'n') {
    if (k == 'n'
            ? t->tag != LP_TERM_NAT
            : (t->tag != LP_TERM_INT_NONNEG && t->tag != LP_TERM_INT_NEG_M1))
      return NULL;
    return element_span(c, LP_ELEMENT_INTEGER, t->nat_le, t->nat_len,
                        t->tag == LP_TERM_INT_NEG_M1);
  }
  const char *enums = "etmfldgazqLyvxk123";
  const unsigned bounds[] = {26, 9, 1, 4, 1, 2, 30, 67, 4,
                             11, 3, 66, 2, 6, 2, 2, 7, 2};
  const char *e = strchr(enums, k);
  if (e) {
    if (t->tag != LP_TERM_NAT || !element_small(t->nat_le, t->nat_len, &n) ||
        n > bounds[e - enums])
      return NULL;
    return element_tag(c, n);
  }
  if (k == 'j') {
    if (t->tag != LP_TERM_NAT || !element_small(t->nat_le, t->nat_len, &n) ||
        n > 29)
      return NULL;
    return element_tag(c, n);
  }
  if (k == 'o' || k == 'w' || k == 'r' || k == 'h' || k == 'D' || k == 'O' ||
      k == 'Q' || k == 'Y' || k == 'U' || k == 'X' || k == 'Z' || k == 'F' ||
      k == '4' || k == '5' || k == '8' || k == '9') {
    if (t->tag == LP_TERM_NONE)
      return element_val(c, LP_ELEMENT_NONE);
    if (t->tag != LP_TERM_SOME)
      return NULL;
    if (k == 'o')
      return element_decode(c, t->a, 's');
    if (k == 'O')
      return element_decode(c, t->a, 'b');
    if (k == 'Q')
      return element_decode(c, t->a, 'i');
    if (k == 'Y')
      return element_decode(c, t->a, 'y');
    if (k == 'U')
      return element_decode(c, t->a, 'v');
    if (k == 'X')
      return element_decode(c, t->a, 'x');
    if (k == 'Z')
      return element_decode(c, t->a, 'k');
    if (k == '4')
      return element_fields(c, t->a, "nn1", false);
    if (k == '5')
      return element_fields(c, t->a, "bsnn", false);
    if (k == '8')
      return element_fields(c, t->a, "ns", false);
    if (k == '9')
      return element_fields(c, t->a, "sww", false);
    if (k == 'F') {
      if (!element_ctor(t->a, 6, &z) || z > 1)
        return NULL;
      LpElementValue *v = element_vec(c, 1);
      if (v && !(v->as.vector.items[0] = element_decode(c, t->a->a, 's'))) {
        lp_element_value_free(v);
        v = NULL;
      }
      return element_headed(c, z, v);
    }
    if (k == 'w')
      return element_decode(c, t->a, 'n');
    if (k == 'D') {
      if (t->a->tag != LP_TERM_NAT ||
          !element_small(t->a->nat_le, t->a->nat_len, &n))
        return NULL;
      return element_tag(c, n);
    }
    if (k == 'r') {
      const LpDataTerm *tail = NULL;
      LpElementValue *v = element_fields_tail(c, t->a, "sb", &tail);
      if (!v)
        return NULL;
      if (tail && tail->tag == LP_TERM_UNIT)
        v->as.vector.items[2] = element_val(c, LP_ELEMENT_NONE);
      else if (tail && tail->tag == LP_TERM_PAIR && tail->b &&
               tail->b->tag == LP_TERM_UNIT)
        v->as.vector.items[2] = element_decode(c, tail->a, 'o');
      else {
        lp_element_value_free(v);
        return NULL;
      }
      if (!v->as.vector.items[2]) {
        lp_element_value_free(v);
        return NULL;
      }
      return v;
    }
    return element_fields(c, t->a, "snz", false);
  }
  if (strchr("BAPSNT6", k))
    return element_seq(c, t, k);
  if (k == 'M')
    return element_fields(c, t, "bbbb", false);
  if (k == 'p')
    return element_fields(c, t, "niinnM", false);
  if (k == 'H')
    return element_fields(c, t, "iiiiinM", false);
  if (k == 'J')
    return element_fields(c, t, "2sww5b", false);
  if (k == '7')
    return element_fields(c, t, "3bbb", false);
  if (k == 'K')
    return element_fields(c, t, "ssbM", false);
  if (k == 'G')
    return element_fields(c, t, "iiiin", false);
  if (k == 'I')
    return element_fields(c, t, "iiii", false);
  if (k == 'R')
    return element_fields(c, t, "sSS", false);
  if (k == 'V') {
    if (!element_ctor(t, 0, &z) || z > 5)
      return NULL;
    const char *sh[] = {"", "b", "i", "s", "N", "P"};
    return element_headed(c, z, element_fields(c, t->a, sh[z], false));
  }
  if (k == 'c') {
    if (!element_ctor(t, 3, &z) || z > 14)
      return NULL;
    if (z == 0) {
      LpElementValue *v = element_vec(c, 1);
      if (v && !(v->as.vector.items[0] = element_decode(c, t->a, 'j'))) {
        lp_element_value_free(v);
        v = NULL;
      }
      return element_headed(c, z, v);
    }
    if (z == 6)
      return element_headed(c, z, element_fields(c, t->a, "ts", true));
    if (z == 2) {
      const LpDataTerm *tail = NULL;
      LpElementValue *p = element_fields_tail(c, t->a, "suosm", &tail);
      if (!p)
        return NULL;
      LpElementValue *extras = NULL;
      if (tail && tail->tag == LP_TERM_UNIT)
        extras = element_val(c, LP_ELEMENT_NONE);
      else if (tail && tail->tag == LP_TERM_PAIR && tail->b &&
               tail->b->tag == LP_TERM_UNIT)
        extras = decode_input_extras_opt(c, tail->a);
      if (!extras) {
        lp_element_value_free(p);
        return NULL;
      }
      lp_element_value_free(p->as.vector.items[1]);
      for (size_t i = 1; i < 4; i++)
        p->as.vector.items[i] = p->as.vector.items[i + 1];
      p->as.vector.items[4] = extras;
      p->as.vector.items[5] = NULL;
      p->as.vector.count = 5;
      return element_headed(c, z, p);
    }
    if (z == 1 || z == 14)
      return element_headed(c, z, element_fields(c, t->a, "", false));
    const char *fmt = z == 3    ? "ssfoold"
                      : z == 4  ? "gA"
                      : z == 5  ? "sP"
                      : z == 7  ? "sLo"
                      : z == 8  ? "sobboo"
                      : z == 9  ? "sbb"
                      : z == 10 ? "sb"
                      : z == 11 ? "o"
                      : z == 12 ? "bO"
                                : "bb";
    LpElementValue *p = element_fields(c, t->a, fmt, false);
    if (!p)
      return NULL;
    LpElementValue *v = element_vec(c, 1);
    if (!v) {
      lp_element_value_free(p);
      return NULL;
    }
    v->as.vector.items[0] = p;
    return element_headed(c, z, v);
  }
  if (k == 'E') {
    if (!element_ctor(t, 2, &z) || z > 26)
      return NULL;
    char a = z == 0 || z == 7 || z == 8 || z == 18 || z == 19          ? 'u'
             : z <= 4 || z == 20 || z == 21 || z == 23 || z == 24 || z == 25
                                                                        ? 'p'
             : z <= 6                                                   ? 'K'
             : z == 9                                                   ? 'I'
             : z <= 13                                                  ? 'T'
             : z <= 16                                                  ? 'G'
             : z == 17                                                  ? 's'
             : z == 22                                                  ? 'H'
                                                                        : 'J';
    LpElementValue *v = element_vec(c, 1);
    if (v && !(v->as.vector.items[0] = element_decode(c, t->a, a))) {
      lp_element_value_free(v);
      v = NULL;
    }
    return element_headed(c, z, v);
  }
  if (k == 'W') {
    if (!element_ctor(t, 5, &z) || z > 1)
      return NULL;
    if (!z)
      return element_headed(c, 0, element_fields(c, t->a, "", false));
    LpElementValue *v = element_vec(c, 1);
    if (v && !(v->as.vector.items[0] = element_decode(c, t->a, 's'))) {
      lp_element_value_free(v);
      v = NULL;
    }
    return element_headed(c, 1, v);
  }
  if (k == 'C') {
    if (!element_ctor(t, 4, &z) || z)
      return NULL;
    const LpDataTerm *tail = NULL;
    LpElementValue *v = element_fields_tail(c, t->a, "csbBrhRDD", &tail);
    if (!v)
      return NULL;
    if (tail && tail->tag == LP_TERM_UNIT) {
      v->as.vector.items[9] = element_val(c, LP_ELEMENT_NONE);
      if (!v->as.vector.items[9]) {
        lp_element_value_free(v);
        return NULL;
      }
      return v;
    }
    if (tail && tail->tag == LP_TERM_PAIR && tail->b &&
        tail->b->tag == LP_TERM_UNIT) {
      v->as.vector.items[9] = decode_a11y_opt(c, tail->a);
      if (!v->as.vector.items[9]) {
        lp_element_value_free(v);
        return NULL;
      }
      return v;
    }
    if (tail && tail->tag == LP_TERM_PAIR && tail->b &&
        tail->b->tag == LP_TERM_PAIR && tail->b->b &&
        tail->b->b->tag == LP_TERM_UNIT) {
      LpElementValue *a11y = decode_a11y_opt(c, tail->a);
      if (!a11y) {
        lp_element_value_free(v);
        return NULL;
      }
      LpElementValue *extras = decode_props_extras(c, tail->b->a);
      if (!extras) {
        lp_element_value_free(a11y);
        lp_element_value_free(v);
        return NULL;
      }
      LpElementValue *ext = element_vec(c, 11);
      if (!ext) {
        lp_element_value_free(a11y);
        lp_element_value_free(extras);
        lp_element_value_free(v);
        return NULL;
      }
      for (size_t i = 0; i < 9; i++) {
        ext->as.vector.items[i] = v->as.vector.items[i];
        v->as.vector.items[i] = NULL;
      }
      ext->as.vector.items[9] = a11y;
      ext->as.vector.items[10] = extras;
      lp_element_value_free(v);
      return ext;
    }
    lp_element_value_free(v);
    return NULL;
  }
  return NULL;
}
static bool element_run(LpElementDecodeContext *c, const LpDataTerm *t, char k,
                        LpElementValue **out) {
  c->error = NULL;
  size_t bytes;
  if (!out || !element_physical(c, t, 512, &bytes)) {
    if (!c->error)
      c->error = "invalid physical Term or byte limit";
    return false;
  }
  LpElementValue *v = element_decode(c, t, k);
  if (!v) {
    if (!c->error)
      c->error = "invalid schema or noncanonical sequence";
    return false;
  }
  lp_element_value_free(*out);
  *out = v;
  return true;
}
bool lp_element_props_decode(LpElementDecodeContext *c, const LpDataTerm *t,
                             LpElementValue **o) {
  return element_run(c, t, 'C', o);
}
bool lp_element_native_decode(LpElementDecodeContext *c, const LpDataTerm *t,
                              LpElementValue **o) {
  return element_run(c, t, 'V', o);
}
bool lp_element_event_decode(LpElementDecodeContext *c, const LpDataTerm *t,
                             LpElementValue **o) {
  return element_run(c, t, 'E', o);
}
bool lp_element_policy_decode(LpElementDecodeContext *c, const LpDataTerm *t,
                              LpElementValue **o) {
  return element_run(c, t, 'W', o);
}
static LpElementValue *element_clone(LpElementDecodeContext *c,
                                     const LpElementValue *s) {
  if (!s)
    return NULL;
  if (s->kind == LP_ELEMENT_STRING || s->kind == LP_ELEMENT_INTEGER)
    return element_span(c, s->kind, s->as.span.ptr, s->as.span.len,
                        s->as.span.negative);
  LpElementValue *v = s->kind == LP_ELEMENT_VECTOR
                          ? element_vec(c, s->as.vector.count)
                          : element_val(c, s->kind);
  if (!v)
    return NULL;
  if (s->kind == LP_ELEMENT_VECTOR) {
    for (size_t i = 0; i < s->as.vector.count; i++)
      if (!(v->as.vector.items[i] = element_clone(c, s->as.vector.items[i]))) {
        lp_element_value_free(v);
        return NULL;
      }
  } else
    v->as = s->as;
  return v;
}
bool lp_element_value_clone(LpElementDecodeContext *c, const LpElementValue *s,
                            LpElementValue **out) {
  c->error = NULL;
  if (!out || s == *out) {
    c->error = "clone alias";
    return false;
  }
  LpElementValue *v = element_clone(c, s);
  if (!v)
    return false;
  lp_element_value_free(*out);
  *out = v;
  return true;
}
static bool element_equal(const LpElementValue *a, const LpElementValue *b) {
  if (a->kind != b->kind)
    return false;
  if (a->kind == LP_ELEMENT_STRING || a->kind == LP_ELEMENT_INTEGER)
    return a->as.span.len == b->as.span.len &&
           a->as.span.negative == b->as.span.negative &&
           !memcmp(a->as.span.ptr, b->as.span.ptr, a->as.span.len);
  if (a->kind == LP_ELEMENT_TAG)
    return a->as.tag == b->as.tag;
  if (a->kind == LP_ELEMENT_BOOL)
    return a->as.boolean == b->as.boolean;
  if (a->kind == LP_ELEMENT_VECTOR) {
    if (a->as.vector.count != b->as.vector.count)
      return false;
    for (size_t i = 0; i < a->as.vector.count; i++)
      if (!element_equal(a->as.vector.items[i], b->as.vector.items[i]))
        return false;
  }
  return true;
}
#define AT(v, i) ((v)->as.vector.items[i])
bool lp_element_update_validate(LpElementDecodeContext *c,
                                const LpElementValue *old,
                                const LpElementValue *next,
                                const LpElementValue *w, bool exists) {
  c->error = "missing node, incompatible mount, or invalid write witness";
  if (!exists || !old || !next || !w)
    return false;
  const LpElementValue *a = AT(old, 0), *b = AT(next, 0);
  unsigned k = AT(a, 0)->as.tag;
  if (k != AT(b, 0)->as.tag)
    return false;
  if ((k == 0 || k == 6) && !element_equal(AT(a, 1), AT(b, 1)))
    return false;
  if (k == 2 && !element_equal(AT(a, 4), AT(b, 4)))
    return false;
  if ((k == 4 || k == 5) && !element_equal(AT(AT(a, 1), 0), AT(AT(b, 1), 0)))
    return false;
  if (AT(w, 0)->as.tag && (k != 2 || !element_equal(AT(w, 1), AT(b, 1))))
    return false;
  c->error = NULL;
  return true;
}
