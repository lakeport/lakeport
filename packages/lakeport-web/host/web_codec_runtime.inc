/* Included in lakeport_runtime.c: registry ownership is deliberately private.
 *
 * Concurrency & borrowing contract:
 *  - Every lp_codec_* export pins its Instance via lp_acquire() and serializes
 *    all codec and input_buf reads/mutations under s->lock before releasing
 *    s->lock and calling lp_unpin() (never nesting g_registry_lock and s->lock).
 *  - Observing s->busy under s->lock retires the instance via lp_reentered_locked(s)
 *    and destroys s->codec, matching lp_web_* and core runtime reentry semantics.
 *  - lp_codec_ptr(h, nonce) returns an UNLEASED borrowed address into c->output.data
 *    after releasing s->lock and its pin. It does NOT survive concurrent reset,
 *    publish (lp_codec_data / lp_codec_raw / lp_codec_span), retirement, lp_dispose,
 *    or lp_release on the same handle; callers dereferencing the pointer must
 *    externally serialize access to handle h (as threadless Wasm callers do). */
typedef struct { const void *p; uint32_t kind, arena; } CodecNode;
typedef struct CodecOwner { uint32_t kind; union { LpRawFrame raw; LpDataPayload data; } v; struct CodecOwner *next; } CodecOwner;
struct RuntimeCodec {
 LpWebValues *values; CodecNode *nodes; uint32_t count, base;
 CodecOwner *owners; LpRawFrame frame; LpByteBuf output; uint32_t nonce;
};
typedef struct { Instance *s; struct RuntimeCodec *c; } CodecGuard;

static void codec_clear(struct RuntimeCodec *c) {
 if (!c) return;
 lp_web_values_free(c->values); c->values = NULL;
 while (c->owners) {
  CodecOwner *o = c->owners; c->owners = o->next;
  if (o->kind == 3) lp_raw_frame_free(&o->v.raw); else lp_data_payload_free(&o->v.data);
  free(o);
 }
 for (size_t i = 0; i < c->frame.record_count; i++) {
  free(c->frame.records[i].numbers);
  for (size_t j = 0; j < c->frame.records[i].text_count; j++) free(c->frame.records[i].texts[j].str);
  free(c->frame.records[i].texts);
 }
 free(c->frame.records); memset(&c->frame, 0, sizeof(c->frame));
 free(c->nodes); c->nodes = NULL; c->base += c->count; c->count = 0;
 lp_buf_free(&c->output);
}
static void codec_destroy(struct RuntimeCodec *c) { codec_clear(c); free(c); }

static CodecGuard codec_enter(uint32_t h, int create_codec) {
 CodecGuard g = {NULL, NULL};
 Instance *s = lp_acquire(h);
 if (!s) return g;
 lp_mutex_lock(&s->lock);
 if (s->unlinking) { lp_mutex_unlock(&s->lock); lp_unpin(s); return g; }
 if (lp_atomic_load_int(&s->busy)) { (void)lp_reentered_locked(s); lp_mutex_unlock(&s->lock); lp_unpin(s); return g; }
 if (s->lifecycle != LP_UNINIT && s->lifecycle != LP_READY) { lp_mutex_unlock(&s->lock); lp_unpin(s); return g; }
 if (!s->codec) {
  if (!create_codec) { lp_mutex_unlock(&s->lock); lp_unpin(s); return g; }
  s->codec = calloc(1, sizeof(*s->codec));
  if (!s->codec) { lp_mutex_unlock(&s->lock); lp_unpin(s); return g; }
 }
 g.s = s;
 g.c = s->codec;
 return g;
}
static void codec_leave(CodecGuard *g) {
 if (!g || !g->s) return;
 Instance *s = g->s;
 g->s = NULL;
 g->c = NULL;
 lp_mutex_unlock(&s->lock);
 lp_unpin(s);
}
static const uint8_t *codec_input_locked(const Instance *s, uint32_t off, uint32_t len) {
 if (!s || off > s->input_cap || len > s->input_cap - off) return NULL;
 return s->input_buf ? s->input_buf + off : (len ? NULL : (const uint8_t *)"");
}
static CodecNode *codec_node(struct RuntimeCodec *c, uint32_t id, uint32_t kind) {
 if (!c || id <= c->base || id - c->base > c->count) return NULL;
 CodecNode *n = &c->nodes[id - c->base - 1];
 return !kind || n->kind == kind ? n : NULL;
}
static uint32_t codec_add(struct RuntimeCodec *c, const void *p, uint32_t kind, uint32_t arena) {
 if (!p || c->count == UINT32_MAX - c->base) return 0;
 size_t next_count = (size_t)c->count + 1u;
 if (next_count > SIZE_MAX / sizeof(CodecNode)) return 0;
 CodecNode *n = realloc(c->nodes, next_count * sizeof(*n));
 if (!n) return 0;
 c->nodes = n;
 n[c->count++] = (CodecNode){p, kind, arena};
 return c->base + c->count;
}
static uint32_t codec_child(struct RuntimeCodec *c, const void *p, uint32_t kind) {
 if (!p) return 0;
 for (uint32_t i = 0; i < c->count; i++) if (c->nodes[i].p == p && c->nodes[i].kind == kind) return c->base + i + 1;
 return codec_add(c, p, kind, 0);
}
static uint32_t codec_arena(struct RuntimeCodec *c, uint32_t id, uint32_t kind) {
 CodecNode *n = codec_node(c, id, kind);
 return n ? n->arena : 0;
}
static int codec_values(struct RuntimeCodec *c) {
 if (!c) return 0;
 if (!c->values) c->values = lp_web_values_new();
 return c->values != NULL;
}
static uint32_t codec_publish(struct RuntimeCodec *c, LpByteBuf *b) {
 if (!c || c->nonce == UINT32_MAX) { lp_buf_free(b); return 0; }
 lp_buf_free(&c->output);
 c->output = *b;
 memset(b, 0, sizeof(*b));
 return ++c->nonce;
}
static LpRawRecord *codec_last(struct RuntimeCodec *c) {
 return c && c->frame.record_count ? &c->frame.records[c->frame.record_count - 1] : NULL;
}

LP_EXPORT uint32_t lp_codec_reset(uint32_t h) {
 CodecGuard g = codec_enter(h, 1);
 if (!g.c) return 0;
 uint32_t out = 0;
 if (g.c->nonce != UINT32_MAX) { codec_clear(g.c); out = ++g.c->nonce; }
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_code(uint32_t h, uint32_t tag, uint32_t a, uint32_t b, uint32_t off, uint32_t len) {
 CodecGuard g = codec_enter(h, 1);
 if (!g.c) return 0;
 uint32_t out = 0;
 const uint8_t *p = codec_input_locked(g.s, off, len);
 uint32_t aa = a ? codec_arena(g.c, a, 1) : 0;
 uint32_t bb = b ? codec_arena(g.c, b, 1) : 0;
 if (codec_values(g.c) && p && (!a || aa) && (!b || bb)) {
  uint32_t id = lp_web_values_code(g.c->values, tag, aa, bb, p, len);
  out = codec_add(g.c, lp_web_values_get_code(g.c->values, id), 1, id);
 }
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_term(uint32_t h, uint32_t tag, uint32_t a, uint32_t b, uint32_t off, uint32_t len, uint32_t off2, uint32_t len2) {
 CodecGuard g = codec_enter(h, 1);
 if (!g.c) return 0;
 uint32_t out = 0;
 const uint8_t *p = codec_input_locked(g.s, off, len);
 const uint8_t *q = codec_input_locked(g.s, off2, len2);
 uint32_t aa = a ? codec_arena(g.c, a, 2) : 0;
 uint32_t bb = b ? codec_arena(g.c, b, 2) : 0;
 if (codec_values(g.c) && p && q && (!a || aa) && (!b || bb)) {
  uint32_t id = lp_web_values_term(g.c->values, tag, aa, bb, 0, p, len, q, len2);
  out = codec_add(g.c, lp_web_values_get_term(g.c->values, id), 2, id);
 }
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_handle(uint32_t h, uint32_t code, uint32_t off, uint32_t len) {
 CodecGuard g = codec_enter(h, 1);
 if (!g.c) return 0;
 uint32_t out = 0;
 const uint8_t *p = codec_input_locked(g.s, off, len);
 uint32_t ac = codec_arena(g.c, code, 1);
 if (codec_values(g.c) && p && len == 102 && ac) {
  const uint8_t *ps[6]; size_t ns[6]; int ok = 1;
  for (unsigned i = 0; i < 6 && ok; i++) {
   ps[i] = p + 16 * i; ns[i] = p[96 + i];
   if (ns[i] > 16) ok = 0;
   for (size_t j = ns[i]; j < 16 && ok; j++) if (ps[i][j]) ok = 0;
  }
  if (ok) {
   uint32_t id = lp_web_values_handle(g.c->values, ac, ps, ns);
   out = codec_add(g.c, lp_web_values_get_term(g.c->values, id), 2, id);
  }
 }
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_data(uint32_t h, uint32_t code, uint32_t term, uint32_t off, uint32_t len) {
 CodecGuard g = codec_enter(h, 0);
 if (!g.c) return 0;
 uint32_t out = 0;
 const uint8_t *p = codec_input_locked(g.s, off, len);
 CodecNode *a = codec_node(g.c, code, 1);
 CodecNode *b = codec_node(g.c, term, 2);
 if (p && a && b && len <= 16 && (!len || p[len - 1])) {
  LpDataPayload v = {0};
  v.code = (LpDataCode *)a->p; v.term = (LpDataTerm *)b->p; v.module_epoch_len = (uint8_t)len;
  if (len) memcpy(v.module_epoch_le, p, len);
  LpByteBuf buf = {0};
  if (lp_data_encode(&v, &buf, NULL, 0)) out = codec_publish(g.c, &buf);
  else lp_buf_free(&buf);
 }
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_frame(uint32_t h, uint32_t schema) {
 CodecGuard g = codec_enter(h, 1);
 if (!g.c) return 0;
 uint32_t out = 0;
 if (!g.c->frame.record_count) { g.c->frame.schema_version = schema; out = 1; }
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_record(uint32_t h, uint32_t tag, uint32_t payload) {
 CodecGuard g = codec_enter(h, 1);
 if (!g.c) return 0;
 uint32_t out = 0;
 CodecNode *n = codec_node(g.c, payload, 2);
 if ((!payload || n) && g.c->frame.record_count < LP_RAW_MAX_BYTES / 16) {
  size_t k = g.c->frame.record_count;
  LpRawRecord *r = realloc(g.c->frame.records, (k + 1) * sizeof(*r));
  if (r) {
   g.c->frame.records = r;
   r[k] = (LpRawRecord){.tag = tag, .payload = n ? (LpDataTerm *)n->p : NULL};
   g.c->frame.record_count++;
   out = 1;
  }
 }
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_number(uint32_t h, uint32_t value) {
 CodecGuard g = codec_enter(h, 0);
 if (!g.c) return 0;
 uint32_t out = 0;
 LpRawRecord *r = codec_last(g.c);
 if (r && r->num_count < LP_RAW_MAX_BYTES / 4) {
  uint32_t *p = realloc(r->numbers, (r->num_count + 1) * sizeof(*p));
  if (p) { r->numbers = p; p[r->num_count++] = value; out = 1; }
 }
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_text(uint32_t h, uint32_t off, uint32_t len) {
 CodecGuard g = codec_enter(h, 0);
 if (!g.c) return 0;
 uint32_t out = 0;
 LpRawRecord *r = codec_last(g.c);
 const uint8_t *p = codec_input_locked(g.s, off, len);
 if (r && p && lp_utf8_valid(p, len) && r->text_count < LP_RAW_MAX_BYTES / 4) {
  char *s = malloc((size_t)len + 1);
  if (s) {
   if (len) memcpy(s, p, len);
   s[len] = 0;
   LpSpanStr *t = realloc(r->texts, (r->text_count + 1) * sizeof(*t));
   if (t) { r->texts = t; t[r->text_count++] = (LpSpanStr){s, len}; out = 1; }
   else free(s);
  }
 }
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_raw(uint32_t h) {
 CodecGuard g = codec_enter(h, 1);
 if (!g.c) return 0;
 uint32_t out = 0;
 LpByteBuf buf = {0};
 if (lp_raw_encode(g.c->frame.schema_version, g.c->frame.records, g.c->frame.record_count, &buf))
  out = codec_publish(g.c, &buf);
 else lp_buf_free(&buf);
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_decode(uint32_t h, uint32_t kind, uint32_t len) {
 CodecGuard g = codec_enter(h, 1);
 if (!g.c) return 0;
 uint32_t out = 0;
 const uint8_t *p = codec_input_locked(g.s, 0, len);
 if (p && kind <= 1) {
  CodecOwner *o = calloc(1, sizeof(*o));
  if (o) {
   o->kind = kind ? 5 : 3;
   bool ok = kind ? lp_web_codec_decode_data(p, len, &o->v.data, NULL, 0)
                  : lp_web_codec_decode_raw(p, len, &o->v.raw, NULL, 0);
   if (ok) {
    uint32_t id = codec_add(g.c, kind ? (void *)&o->v.data : (void *)&o->v.raw, o->kind, 0);
    if (id) { o->next = g.c->owners; g.c->owners = o; out = id; }
    else { if (kind) lp_data_payload_free(&o->v.data); else lp_raw_frame_free(&o->v.raw); free(o); }
   } else free(o);
  }
 }
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_get(uint32_t h, uint32_t id, uint32_t field, uint32_t index) {
 CodecGuard g = codec_enter(h, 0);
 if (!g.c) return 0;
 uint32_t out = 0;
 CodecNode *n = codec_node(g.c, id, 0);
 if (n) {
  uint32_t kind = n->kind; const void *p = n->p;
  if (!field) out = kind;
  else if (kind == 1) {
   const LpDataCode *v = p;
   if (field == 1) out = v->tag;
   else if (field == 2) out = codec_child(g.c, v->a, 1);
   else if (field == 3) out = codec_child(g.c, v->b, 1);
  } else if (kind == 2) {
   const LpDataTerm *v = p;
   if (field == 1) out = v->tag;
   else if (field == 2) out = codec_child(g.c, v->a, 2);
   else if (field == 3) out = codec_child(g.c, v->b, 2);
   else if (field == 4) out = codec_child(g.c, v->h_code, 1);
  } else if (kind == 3) {
   const LpRawFrame *v = p;
   if (field == 1) out = v->schema_version;
   else if (field == 6) out = (uint32_t)v->record_count;
   else if (field == 2 && index < v->record_count) out = codec_child(g.c, &v->records[index], 4);
  } else if (kind == 4) {
   const LpRawRecord *v = p;
   if (field == 1) out = v->tag;
   else if (field == 4) out = codec_child(g.c, v->payload, 2);
   else if (field == 5 && index < v->num_count) out = v->numbers[index];
   else if (field == 6) out = (uint32_t)v->num_count;
   else if (field == 7) out = (uint32_t)v->text_count;
  } else if (kind == 5) {
   const LpDataPayload *v = p;
   if (field == 2) out = codec_child(g.c, v->code, 1);
   else if (field == 3) out = codec_child(g.c, v->term, 2);
  }
 }
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_span(uint32_t h, uint32_t id, uint32_t field, uint32_t index) {
 CodecGuard g = codec_enter(h, 0);
 if (!g.c) return 0;
 uint32_t out = 0;
 CodecNode *n = codec_node(g.c, id, 0);
 if (n) {
  const uint8_t *p = NULL; size_t len = 0; bool valid = false;
  if (n->kind == 1 && field == 0) {
   const LpDataCode *v = n->p;
   p = v->named_bytes ? v->named_bytes : v->named_le;
   len = v->named_bytes ? v->named_bytes_len : v->named_len;
   valid = true;
  } else if (n->kind == 2) {
   const LpDataTerm *v = n->p;
   if (field == 0) { p = v->nat_le; len = v->nat_len; valid = true; }
   else if (field == 1) { p = v->nat2_le; len = v->nat2_len; valid = true; }
   else if (field == 2) { p = v->blob; len = v->blob_len; valid = true; }
   else if (field == 3 && index < 6 && v->tag == LP_TERM_HANDLE) {
    p = v->h_nats[index]; len = v->h_lens[index]; valid = true;
   }
  } else if (n->kind == 4 && field == 0) {
   const LpRawRecord *v = n->p;
   if (index < v->text_count) { p = (const uint8_t *)v->texts[index].str; len = v->texts[index].len; valid = true; }
  } else if (n->kind == 5 && field == 0) {
   const LpDataPayload *v = n->p;
   p = v->module_epoch_le; len = v->module_epoch_len; valid = true;
  }
  if (valid) {
   LpByteBuf b = {0};
   if (lp_buf_push_bytes(&b, p, len)) out = codec_publish(g.c, &b);
   else lp_buf_free(&b);
  }
 }
 codec_leave(&g);
 return out;
}
LP_EXPORT uintptr_t lp_codec_ptr(uint32_t h, uint32_t nonce) {
 CodecGuard g = codec_enter(h, 0);
 if (!g.c) return 0;
 uintptr_t out = (nonce && nonce == g.c->nonce) ? (uintptr_t)g.c->output.data : 0;
 codec_leave(&g);
 return out;
}
LP_EXPORT uint32_t lp_codec_len(uint32_t h, uint32_t nonce) {
 CodecGuard g = codec_enter(h, 0);
 if (!g.c) return 0;
 uint32_t out = (nonce && nonce == g.c->nonce) ? (uint32_t)g.c->output.len : 0;
 codec_leave(&g);
 return out;
}
