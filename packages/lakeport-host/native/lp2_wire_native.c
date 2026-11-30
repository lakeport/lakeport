/*
 * Lakeport Desktop (Linux C11) — Wire2 schema3, DataCodec, and transactional
 * ViewMirror
 */
#if !defined(__APPLE__) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif
#include "lp2_wire_native.h"

#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if defined(__STDC_VERSION__) && __STDC_VERSION__ >= 201112L && !defined(__STDC_NO_ATOMICS__) && !defined(__wasm__)
#include <stdatomic.h>
static atomic_uint_fast64_t g_lp_mirror_rev_seq = 1;
static uint64_t mirror_next_revision(void) {
  return (uint64_t)atomic_fetch_add_explicit(&g_lp_mirror_rev_seq, 1, memory_order_relaxed);
}
#else
static uint64_t g_lp_mirror_rev_seq = 1;
static uint64_t mirror_next_revision(void) { return g_lp_mirror_rev_seq++; }
#endif
#ifdef LP_WIRE_TEST_HOOKS
/* Fault injection is absent from production; every shared decoder/mirror
 * allocation below participates, including derived CSS cache preparation. */
static size_t wire_alloc_attempts, wire_alloc_failure;
void lp_wire_test_fail_allocation(size_t at) {
  wire_alloc_attempts = 0;
  wire_alloc_failure = at;
}
size_t lp_wire_test_allocation_attempts(void) { return wire_alloc_attempts; }
static bool wire_allocation_fails(void) {
  return ++wire_alloc_attempts == wire_alloc_failure;
}
static void *wire_test_malloc(size_t size) {
  return wire_allocation_fails() ? NULL : malloc(size);
}
static void *wire_test_calloc(size_t count, size_t size) {
  return wire_allocation_fails() ? NULL : calloc(count, size);
}
static void *wire_test_realloc(void *old, size_t size) {
  return wire_allocation_fails() ? NULL : realloc(old, size);
}
#define malloc wire_test_malloc
#define calloc wire_test_calloc
#define realloc wire_test_realloc
#endif
#include "element_value.c"
#include "semantic_props.c"

static void free_term(LpDataTerm *t);
static LpDataTerm *read_term(const uint8_t *, size_t, size_t *, uint32_t,
                             size_t);
static bool write_term(LpByteBuf *, const LpDataTerm *);
/* ---- Internal Helpers
 * ------------------------------------------------------------------------ */
static void set_err(char *err, size_t cap, const char *fmt, ...) {
  if (!err || cap == 0)
    return;
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(err, cap, fmt, ap);
  va_end(ap);
}

static inline uint32_t rd_u32(const uint8_t *p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
         ((uint32_t)p[3] << 24);
}

static char *dup_span(const uint8_t *s, size_t n) {
  if (n == SIZE_MAX || (!s && n))
    return NULL;
  char *out = (char *)malloc(n + 1);
  if (!out)
    return NULL;
  if (n > 0)
    memcpy(out, s, n);
  out[n] = '\0';
  return out;
}

/* ---- Byte Buffer
 * -----------------------------------------------------------------------------
 */
void lp_buf_init(LpByteBuf *b) {
  b->data = NULL;
  b->len = 0;
  b->cap = 0;
}

void lp_buf_free(LpByteBuf *b) {
  free(b->data);
  b->data = NULL;
  b->len = 0;
  b->cap = 0;
}

bool lp_buf_reserve(LpByteBuf *b, size_t extra) {
  if (extra > SIZE_MAX - b->len)
    return false;
  size_t need = b->len + extra;
  if (need <= b->cap)
    return true;
  size_t ncap = b->cap ? b->cap : 64;
  while (ncap < need) {
    if (ncap > SIZE_MAX / 2) {
      ncap = need;
      break;
    }
    ncap *= 2;
  }
  uint8_t *nd = (uint8_t *)realloc(b->data, ncap);
  if (!nd)
    return false;
  b->data = nd;
  b->cap = ncap;
  return true;
}

bool lp_buf_push_u8(LpByteBuf *b, uint8_t v) {
  if (!lp_buf_reserve(b, 1))
    return false;
  b->data[b->len++] = v;
  return true;
}

bool lp_buf_push_u16(LpByteBuf *b, uint16_t v) {
  if (!lp_buf_reserve(b, 2))
    return false;
  b->data[b->len++] = (uint8_t)(v & 0xFFu);
  b->data[b->len++] = (uint8_t)((v >> 8) & 0xFFu);
  return true;
}

bool lp_buf_push_u32(LpByteBuf *b, uint32_t v) {
  if (!lp_buf_reserve(b, 4))
    return false;
  b->data[b->len++] = (uint8_t)(v & 0xFFu);
  b->data[b->len++] = (uint8_t)((v >> 8) & 0xFFu);
  b->data[b->len++] = (uint8_t)((v >> 16) & 0xFFu);
  b->data[b->len++] = (uint8_t)((v >> 24) & 0xFFu);
  return true;
}

bool lp_buf_push_bytes(LpByteBuf *b, const uint8_t *src, size_t n) {
  if (n == 0)
    return true;
  if (!lp_buf_reserve(b, n))
    return false;
  memcpy(b->data + b->len, src, n);
  b->len += n;
  return true;
}

/* ---- Strict UTF-8 Validator
 * ------------------------------------------------------------------ */
bool lp_utf8_valid(const uint8_t *s, size_t len) {
  size_t i = 0;
  while (i < len) {
    uint8_t c = s[i];
    if (c < 0x80u) {
      i += 1;
    } else if (c >= 0xC2u && c <= 0xDFu) {
      if (i + 1 >= len)
        return false;
      if ((s[i + 1] & 0xC0u) != 0x80u)
        return false;
      i += 2;
    } else if (c >= 0xE0u && c <= 0xEFu) {
      if (i + 2 >= len)
        return false;
      uint8_t b1 = s[i + 1], b2 = s[i + 2];
      if ((b1 & 0xC0u) != 0x80u || (b2 & 0xC0u) != 0x80u)
        return false;
      if (c == 0xE0u && b1 < 0xA0u)
        return false; /* overlong */
      if (c == 0xEDu && b1 >= 0xA0u)
        return false; /* UTF-16 surrogate */
      i += 3;
    } else if (c >= 0xF0u && c <= 0xF4u) {
      if (i + 3 >= len)
        return false;
      uint8_t b1 = s[i + 1], b2 = s[i + 2], b3 = s[i + 3];
      if ((b1 & 0xC0u) != 0x80u || (b2 & 0xC0u) != 0x80u ||
          (b3 & 0xC0u) != 0x80u)
        return false;
      if (c == 0xF0u && b1 < 0x90u)
        return false; /* overlong */
      if (c == 0xF4u && b1 >= 0x90u)
        return false; /* > U+10FFFF */
      i += 4;
    } else {
      return false;
    }
  }
  return true;
}

/* ---- RawFrame (LPRT)
 * ------------------------------------------------------------------------- */
void lp_raw_frame_free(LpRawFrame *f) {
  if (!f)
    return;
  for (size_t i = 0; i < f->record_count; i++) {
    free_term(f->records[i].payload);
    free(f->records[i].numbers);
    for (size_t j = 0; f->records[i].texts && j < f->records[i].text_count;
         j++) {
      free(f->records[i].texts[j].str);
    }
    free(f->records[i].texts);
  }
  free(f->records);
  memset(f, 0, sizeof(*f));
}

int64_t lp_raw_frame_extent(const uint8_t *bytes, size_t len) {
  if (len < 16 || rd_u32(bytes) != LP_RAW_MAGIC ||
      rd_u32(bytes + 4) != LP_FRAME_VERSION)
    return -1;
  uint64_t records = rd_u32(bytes + 12);
  size_t off = 16;
  for (uint64_t r = 0; r < records; r++) {
    if (len - off < 8)
      return -1;
    uint64_t n_num = rd_u32(bytes + off + 4);
    off += 8;
    if (n_num > (len - off) / 4)
      return -1;
    off += (size_t)(4 * n_num);
    if (len - off < 4)
      return -1;
    uint64_t n_txt = rd_u32(bytes + off);
    off += 4;
    for (uint64_t t = 0; t < n_txt; t++) {
      if (len - off < 4)
        return -1;
      uint64_t tlen = rd_u32(bytes + off);
      off += 4;
      if (tlen > len - off)
        return -1;
      off += (size_t)tlen;
    }
    if (len - off < 4)
      return -1;
    uint32_t flag = rd_u32(bytes + off);
    off += 4;
    if (flag > 1)
      return -1;
    if (flag) {
      if (len - off < 4)
        return -1;
      size_t n = rd_u32(bytes + off);
      off += 4;
      if (n > LP_RAW_MAX_BYTES || n > len - off)
        return -1;
      off += n;
    }
  }
  return (int64_t)off;
}

bool lp_raw_decode(const uint8_t *bytes, size_t len, LpRawFrame *out, char *err,
                   size_t err_cap) {
  memset(out, 0, sizeof(*out));
  if (len > LP_RAW_MAX_BYTES) {
    set_err(err, err_cap, "raw.tooLarge");
    return false;
  }
  if (len < 4) {
    set_err(err, err_cap, "raw.truncated");
    return false;
  }
  if (rd_u32(bytes) != LP_RAW_MAGIC) {
    set_err(err, err_cap, "raw.badMagic");
    return false;
  }
  if (len < 8) {
    set_err(err, err_cap, "raw.truncated");
    return false;
  }
  if (rd_u32(bytes + 4) != LP_FRAME_VERSION) {
    set_err(err, err_cap, "raw.badVersion");
    return false;
  }
  if (len < 16) {
    set_err(err, err_cap, "raw.truncated");
    return false;
  }

  out->schema_version = rd_u32(bytes + 8);
  uint64_t n_rec = rd_u32(bytes + 12);
  size_t off = 16;
  if (n_rec * 16 > len - off) {
    set_err(err, err_cap, "raw.impossibleCount");
    return false;
  }

  if (n_rec > 0) {
    out->records = (LpRawRecord *)calloc((size_t)n_rec, sizeof(LpRawRecord));
    if (!out->records) {
      set_err(err, err_cap, "oom");
      return false;
    }
  }
  out->record_count = (size_t)n_rec;

  for (size_t i = 0; i < (size_t)n_rec; i++) {
    if (len - off < 8) {
      set_err(err, err_cap, "raw.truncated");
      lp_raw_frame_free(out);
      return false;
    }
    uint32_t tag = rd_u32(bytes + off);
    uint64_t n_num = rd_u32(bytes + off + 4);
    off += 8;
    if (n_num * 4 + 4 > len - off) {
      set_err(err, err_cap, "raw.impossibleCount");
      lp_raw_frame_free(out);
      return false;
    }
    out->records[i].tag = tag;
    out->records[i].num_count = (size_t)n_num;
    if (n_num > 0) {
      out->records[i].numbers =
          (uint32_t *)malloc((size_t)n_num * sizeof(uint32_t));
      if (!out->records[i].numbers) {
        set_err(err, err_cap, "oom");
        lp_raw_frame_free(out);
        return false;
      }
      for (size_t j = 0; j < (size_t)n_num; j++) {
        out->records[i].numbers[j] = rd_u32(bytes + off);
        off += 4;
      }
    }
    uint64_t n_txt = rd_u32(bytes + off);
    off += 4;
    if (n_txt * 4 > len - off) {
      set_err(err, err_cap, "raw.impossibleCount");
      lp_raw_frame_free(out);
      return false;
    }
    out->records[i].text_count = (size_t)n_txt;
    if (n_txt > 0) {
      out->records[i].texts =
          (LpSpanStr *)calloc((size_t)n_txt, sizeof(LpSpanStr));
      if (!out->records[i].texts) {
        set_err(err, err_cap, "oom");
        lp_raw_frame_free(out);
        return false;
      }
      for (size_t j = 0; j < (size_t)n_txt; j++) {
        if (len - off < 4) {
          set_err(err, err_cap, "raw.truncated");
          lp_raw_frame_free(out);
          return false;
        }
        uint64_t tlen = rd_u32(bytes + off);
        off += 4;
        if (tlen > len - off) {
          set_err(err, err_cap, "raw.truncated");
          lp_raw_frame_free(out);
          return false;
        }
        if (!lp_utf8_valid(bytes + off, (size_t)tlen)) {
          set_err(err, err_cap, "raw.malformedUTF8");
          lp_raw_frame_free(out);
          return false;
        }
        out->records[i].texts[j].str = dup_span(bytes + off, (size_t)tlen);
        out->records[i].texts[j].len = (size_t)tlen;
        if (!out->records[i].texts[j].str) {
          set_err(err, err_cap, "oom");
          lp_raw_frame_free(out);
          return false;
        }
        off += (size_t)tlen;
      }
    }
    if (len - off < 4)
      goto payload_bad;
    uint32_t flag = rd_u32(bytes + off);
    off += 4;
    if (flag > 1)
      goto payload_bad;
    if (flag) {
      if (len - off < 4)
        goto payload_bad;
      size_t n = rd_u32(bytes + off);
      off += 4;
      if (n > LP_RAW_MAX_BYTES || n > len - off)
        goto payload_bad;
      size_t used = 0;
      out->records[i].payload =
          read_term(bytes + off, n, &used, LP_RAW_MAX_DEPTH, LP_RAW_MAX_BYTES);
      if (!out->records[i].payload || used != n)
        goto payload_bad;
      off += n;
    }
  }
  if (off != len) {
    set_err(err, err_cap, "raw.trailingBytes");
    lp_raw_frame_free(out);
    return false;
  }
  return true;
payload_bad:
  set_err(err, err_cap, "raw.badPayload");
  lp_raw_frame_free(out);
  return false;
}

static bool raw_encode_into(uint32_t schema_version, const LpRawRecord *records,
                   size_t count, LpByteBuf *out) {
  if (count > (LP_RAW_MAX_BYTES-16u)/16u || (count && !records))
    return false;
  if (!lp_buf_push_u32(out, LP_RAW_MAGIC))
    return false;
  if (!lp_buf_push_u32(out, LP_FRAME_VERSION))
    return false;
  if (!lp_buf_push_u32(out, schema_version))
    return false;
  if (!lp_buf_push_u32(out, (uint32_t)count))
    return false;
  for (size_t i = 0; i < count; i++) {
    const LpRawRecord *r = &records[i];
    if (r->num_count > LP_RAW_MAX_BYTES/4u || r->text_count > LP_RAW_MAX_BYTES/4u ||
        out->len > LP_RAW_MAX_BYTES-16u ||
        r->num_count > (LP_RAW_MAX_BYTES-out->len-16u)/4u ||
        (r->num_count && !r->numbers) || (r->text_count && !r->texts))
      return false;
    if (!lp_buf_push_u32(out, r->tag))
      return false;
    if (!lp_buf_push_u32(out, (uint32_t)r->num_count))
      return false;
    for (size_t j = 0; j < r->num_count; j++) {
      if (!lp_buf_push_u32(out, r->numbers[j]))
        return false;
    }
    if (!lp_buf_push_u32(out, (uint32_t)r->text_count))
      return false;
    for (size_t j = 0; j < r->text_count; j++) {
      size_t length=r->texts[j].len;
      if(length>LP_RAW_MAX_BYTES || out->len>LP_RAW_MAX_BYTES-length ||
         LP_RAW_MAX_BYTES-out->len-length<8 || (length&&!r->texts[j].str) ||
         !lp_utf8_valid((const uint8_t *)r->texts[j].str,length))return false;
      if (!lp_buf_push_u32(out, (uint32_t)length))
        return false;
      if (!lp_buf_push_bytes(out, (const uint8_t *)r->texts[j].str,
                             r->texts[j].len))
        return false;
    }
    if (!lp_buf_push_u32(out, r->payload ? 1 : 0))
      return false;
    if (r->payload) {
      LpByteBuf b = {0};
      if (!write_term(&b, r->payload) || b.len > LP_RAW_MAX_BYTES) {
        lp_buf_free(&b);
        return false;
      }
      bool ok = out->len<=LP_RAW_MAX_BYTES-4u && b.len<=LP_RAW_MAX_BYTES-out->len-4u &&
                lp_buf_push_u32(out, (uint32_t)b.len) &&
                lp_buf_push_bytes(out, b.data, b.len);
      lp_buf_free(&b);
      if (!ok)
        return false;
    }
  }
  return out->len <= LP_RAW_MAX_BYTES;
}

bool lp_raw_encode(uint32_t schema_version,const LpRawRecord *records,size_t count,LpByteBuf *out) {
  if(!out)return false;
  LpByteBuf candidate={0};
  bool ok=raw_encode_into(schema_version,records,count,&candidate)&&
    lp_buf_push_bytes(out,candidate.data,candidate.len);
  lp_buf_free(&candidate);return ok;
}

static bool push_nat_term(LpByteBuf *out, uint64_t n);
static bool event_int(LpByteBuf *b, int64_t n) {
  uint8_t le[LP_DATA_MAX_NAT_BYTES];
  uint64_t v = n < 0 ? (uint64_t)(-(n + 1)) : (uint64_t)n;
  size_t z = lp_u64_to_nat(v, le);
  return lp_buf_push_u8(b, n < 0 ? LP_TERM_INT_NEG_M1 : LP_TERM_INT_NONNEG) &&
         lp_buf_push_u32(b, (uint32_t)z) && lp_buf_push_bytes(b, le, z);
}
static bool event_pair(LpByteBuf *b) { return lp_buf_push_u8(b, LP_TERM_PAIR); }
static bool event_unit(LpByteBuf *b) { return lp_buf_push_u8(b, LP_TERM_UNIT); }
static bool event_bool(LpByteBuf *b, bool v) {
  return lp_buf_push_u8(b, v ? LP_TERM_BOOL_TRUE : LP_TERM_BOOL_FALSE);
}
static bool event_mods(LpByteBuf *b, LpModifiers m) {
  return event_pair(b) && event_bool(b, m.shift) && event_pair(b) &&
         event_bool(b, m.control) && event_pair(b) && event_bool(b, m.alt) &&
         event_pair(b) && event_bool(b, m.meta) && event_unit(b);
}
static bool event_pointer(LpByteBuf *b, const LpPointerData *p) {
  return event_pair(b) && push_nat_term(b, p->pointer_id) && event_pair(b) &&
         event_int(b, p->x) && event_pair(b) && event_int(b, p->y) &&
         event_pair(b) && push_nat_term(b, p->buttons) && event_pair(b) &&
         push_nat_term(b, p->pressure) && event_pair(b) &&
         event_mods(b, p->modifiers) && event_unit(b);
}
static bool event_string(LpByteBuf *b, const char *s, size_t n) {
  return n <= LP_DATA_MAX_BYTES && (!n || s) &&
         lp_utf8_valid((const uint8_t *)s, n) &&
         lp_buf_push_u8(b, LP_TERM_STRING) && lp_buf_push_u32(b, (uint32_t)n) &&
         lp_buf_push_bytes(b, (const uint8_t *)s, n);
}
const char *lp_element_event_name(LpElementEventKind kind) {
  return (unsigned)kind < 17 ? semantic_event_names[kind] : NULL;
}
/* Sequence type1 uses deterministic midpoint branches. Width consumes log
 * depth. */
static bool event_sequence(LpByteBuf *out, const LpPointerData *contacts,
                           size_t count) {
  uint8_t family = 1, kind = count == 0 ? 0 : count == 1 ? 1 : 2;
  if (!lp_buf_push_u8(out, LP_TERM_CTOR) || !lp_buf_push_u32(out, 1) ||
      !lp_buf_push_bytes(out, &family, 1) ||
      !lp_buf_push_u32(out, kind ? 1 : 0) ||
      (kind && !lp_buf_push_bytes(out, &kind, 1)))
    return false;
  if (!count)
    return event_unit(out);
  if (count == 1)
    return event_pointer(out, contacts);
  size_t left = count / 2;
  return event_pair(out) && event_sequence(out, contacts, left) &&
         event_sequence(out, contacts + left, count - left);
}
static bool event_payload(LpByteBuf *b, const LpElementEvent *e) {
  switch (e->kind) {
  case LP_EVENT_CLICK:
  case LP_EVENT_FOCUS:
  case LP_EVENT_BLUR:
    return event_unit(b);
  case LP_EVENT_POINTER_DOWN:
  case LP_EVENT_POINTER_MOVE:
  case LP_EVENT_POINTER_UP:
  case LP_EVENT_POINTER_CANCEL:
    return event_pointer(b, &e->data.pointer);
  case LP_EVENT_KEY_DOWN:
  case LP_EVENT_KEY_UP:
    return event_pair(b) &&
           event_string(b, e->data.key.key, e->data.key.key_len) &&
           event_pair(b) &&
           event_string(b, e->data.key.code, e->data.key.code_len) &&
           event_pair(b) && event_bool(b, e->data.key.repeat) &&
           event_pair(b) && event_mods(b, e->data.key.modifiers) &&
           event_unit(b);
  case LP_EVENT_TOUCH_START:
  case LP_EVENT_TOUCH_MOVE:
  case LP_EVENT_TOUCH_END:
  case LP_EVENT_TOUCH_CANCEL:
    /* Refuse only an actual byte/address extent impossibility, never a
     * spine-depth cap. */
    if (e->data.touch.count > LP_RAW_MAX_BYTES ||
        e->data.touch.count > SIZE_MAX / sizeof(*e->data.touch.contacts) ||
        (e->data.touch.count && !e->data.touch.contacts))
      return false;
    return event_sequence(b, e->data.touch.contacts, e->data.touch.count);
  case LP_EVENT_SCROLL:
    return event_pair(b) && event_int(b, e->data.scroll.x) && event_pair(b) &&
           event_int(b, e->data.scroll.y) && event_pair(b) &&
           event_int(b, e->data.scroll.delta_x) && event_pair(b) &&
           event_int(b, e->data.scroll.delta_y) && event_unit(b);
  case LP_EVENT_PAN:
  case LP_EVENT_PINCH:
  case LP_EVENT_SWIPE:
    return event_pair(b) && event_int(b, e->data.gesture.x) && event_pair(b) &&
           event_int(b, e->data.gesture.y) && event_pair(b) &&
           event_int(b, e->data.gesture.delta_x) && event_pair(b) &&
           event_int(b, e->data.gesture.delta_y) && event_pair(b) &&
           push_nat_term(b, e->data.gesture.scale) && event_unit(b);
  default:
    return false;
  }
}
bool lp_req2_encode_element_capture(LpEpoch ep, uint32_t seq, uint32_t gen,
                                    uint32_t serial, const LpElementEvent *e,
                                    LpByteBuf *out) {
  if (!out || !e || !lp_element_event_name(e->kind))
    return false;
  LpByteBuf payload = {0}, frame = {0};
  uint8_t family = 2, kind = (uint8_t)e->kind;
  bool ok = lp_buf_push_u8(&payload, LP_TERM_CTOR) &&
            lp_buf_push_u32(&payload, 1) &&
            lp_buf_push_bytes(&payload, &family, 1) &&
            lp_buf_push_u32(&payload, kind ? 1 : 0) &&
            (!kind || lp_buf_push_bytes(&payload, &kind, 1)) &&
            event_payload(&payload, e);
  uint32_t words[] = {LP_RAW_MAGIC,
                      LP_FRAME_VERSION,
                      LP_SCHEMA_VERSION,
                      1,
                      0x2408,
                      7,
                      ep.owner,
                      ep.lifetime,
                      ep.reload,
                      seq,
                      0,
                      gen,
                      serial,
                      0,
                      1,
                      (uint32_t)payload.len};
  for (size_t i = 0; ok && i < sizeof(words) / sizeof(*words); i++)
    ok = lp_buf_push_u32(&frame, words[i]);
  ok = ok && lp_buf_push_bytes(&frame, payload.data, payload.len) &&
       frame.len <= LP_RAW_MAX_BYTES;
  if (ok)
    ok = lp_buf_push_bytes(out, frame.data, frame.len);
  lp_buf_free(&payload);
  lp_buf_free(&frame);
  return ok;
}

/* ---- Pack
 * ------------------------------------------------------------------------------------
 */
static bool pack_decode(uint32_t byte_len, const uint32_t *words,
                        size_t word_count, uint8_t **out_bytes,
                        size_t *out_len) {
  size_t want_words = ((size_t)byte_len + 3u) / 4u;
  if (word_count != want_words)
    return false;
  uint8_t *buf = (uint8_t *)calloc(want_words * 4u + 1u, 1u);
  if (!buf)
    return false;
  for (size_t k = 0; k < word_count; k++) {
    uint32_t w = words[k];
    buf[4 * k + 0] = (uint8_t)(w & 0xFFu);
    buf[4 * k + 1] = (uint8_t)((w >> 8) & 0xFFu);
    buf[4 * k + 2] = (uint8_t)((w >> 16) & 0xFFu);
    buf[4 * k + 3] = (uint8_t)((w >> 24) & 0xFFu);
  }
  for (size_t k = byte_len; k < want_words * 4u; k++) {
    if (buf[k] != 0) {
      free(buf);
      return false;
    }
  }
  *out_bytes = buf;
  *out_len = byte_len;
  return true;
}

/* ---- Request2 Encoders
 * ----------------------------------------------------------------------- */
static bool encode_simple_req(uint32_t tag, LpEpoch ep, uint32_t seq,
                              LpByteBuf *out) {
  uint32_t nums[5] = {ep.owner, ep.lifetime, ep.reload, seq, 0u};
  LpRawRecord rec = {.tag = tag,
                     .numbers = nums,
                     .num_count = 5,
                     .texts = NULL,
                     .text_count = 0};
  return lp_raw_encode(LP_SCHEMA_VERSION, &rec, 1, out);
}

bool lp_req2_encode_initialize(LpEpoch ep, uint32_t seq, LpByteBuf *out) {
  return encode_simple_req(LP_TAG_INITIALIZE, ep, seq, out);
}

bool lp_req2_encode_drain(LpEpoch ep, uint32_t seq, LpByteBuf *out) {
  return encode_simple_req(LP_TAG_DRAIN, ep, seq, out);
}

bool lp_req2_encode_retire(LpEpoch ep, uint32_t seq, LpByteBuf *out) {
  return encode_simple_req(LP_TAG_RETIRE, ep, seq, out);
}

bool lp_req2_encode_ack(LpEpoch ep, uint32_t seq, uint32_t generation,
                        uint32_t commit, LpByteBuf *out) {
  uint32_t nums[7] = {ep.owner, ep.lifetime, ep.reload, seq,
                      0u,       generation,  commit};
  LpRawRecord rec = {.tag = LP_TAG_ACK,
                     .numbers = nums,
                     .num_count = 7,
                     .texts = NULL,
                     .text_count = 0};
  return lp_raw_encode(LP_SCHEMA_VERSION, &rec, 1, out);
}

bool lp_req2_encode_capture(LpEpoch ep, uint32_t seq, uint32_t captured_gen,
                            uint32_t serial, uint32_t kind, uint32_t comp_seq,
                            uint32_t origin, const char *text, size_t text_len,
                            LpByteBuf *out) {
  if (kind >= 5 || origin >= 2)
    return false;
  uint32_t nums[10] = {ep.owner,     ep.lifetime, ep.reload, seq,      0u,
                       captured_gen, serial,      kind,      comp_seq, origin};
  LpSpanStr txt = {.str = (char *)(uintptr_t)(text ? text : ""),
                   .len = text_len};
  LpRawRecord rec = {.tag = LP_TAG_CAPTURE,
                     .numbers = nums,
                     .num_count = 10,
                     .texts = &txt,
                     .text_count = 1};
  return lp_raw_encode(LP_SCHEMA_VERSION, &rec, 1, out);
}

bool lp_req2_encode_named(LpEpoch ep, uint32_t seq, uint32_t message_id,
                          const uint8_t *payload, size_t payload_len,
                          LpByteBuf *out) {
  size_t words = (payload_len + 3u) / 4u;
  uint32_t *nums = (uint32_t *)calloc(7u + words, sizeof(uint32_t));
  if (!nums)
    return false;
  nums[0] = ep.owner;
  nums[1] = ep.lifetime;
  nums[2] = ep.reload;
  nums[3] = seq;
  nums[4] = 0u;
  nums[5] = message_id;
  nums[6] = (uint32_t)payload_len;
  for (size_t k = 0; k < payload_len; k++) {
    nums[7u + (k / 4u)] |= ((uint32_t)payload[k]) << (8u * (k % 4u));
  }
  LpRawRecord rec = {.tag = LP_TAG_NAMED,
                     .numbers = nums,
                     .num_count = 7u + words,
                     .texts = NULL,
                     .text_count = 0};
  bool ok = lp_raw_encode(LP_SCHEMA_VERSION, &rec, 1, out);
  free(nums);
  return ok;
}

/* ---- Reply2 Decoder
 * -------------------------------------------------------------------------- */
static bool words_zero(const uint32_t *n, size_t a, size_t b) {
  for (; a < b; a++)
    if (n[a])
      return false;
  return true;
}
static bool decode_metadata(const LpRawRecord *r, LpReplyMetadata *m, char *err,
                            size_t cap) {
  const uint32_t *n = r->numbers;
  if (r->num_count < 15 || r->text_count || r->payload)
    goto bad;
  m->kind = n[0];
  if (r->num_count == 15 && words_zero(n, 2, 15)) {
    if (n[0] == 1 && n[1] < 3) {
      m->legacy = n[1];
      return true;
    }
    if (n[0] == 0 && n[1] < 8) {
      m->disposition = n[1];
      return true;
    }
  }
  if (n[0] || n[1] >= 8 || n[2] != 1 || n[3] > 7 ||
      (n[3] == 0   ? n[4] > 8
       : n[3] == 1 ? n[4] > 9
                   : n[4] != 0))
    goto bad;
  m->disposition = n[1];
  m->has_diagnostic = true;
  LpDiagnostic *d = &m->diagnostic;
  d->category = n[3];
  d->detail = n[4];
  d->step = n[5];
  d->subject = n[6];
  if (n[6] == 0 && r->num_count == 15 && words_zero(n, 7, 15))
    return true;
  if (n[6] == 2 && r->num_count == 15 && words_zero(n, 7, 13) && !n[14]) {
    d->tentative_index = n[13];
    return true;
  }
  if (n[6] == 1 && !n[13]) {
    uint8_t *bytes = NULL;
    size_t len = 0;
    if (!pack_decode(n[14], n + 15, r->num_count - 15, &bytes, &len))
      goto bad;
    bool ok =
        lp_data_code_decode(bytes, len, &d->old_live.output_code, err, cap);
    free(bytes);
    if (!ok)
      goto bad;
    d->old_live.graph_epoch = n[7];
    d->old_live.module_epoch = n[8];
    d->old_live.namespace_id = n[9];
    d->old_live.owner = n[10];
    d->old_live.index = n[11];
    d->old_live.generation = n[12];
    return true;
  }
bad:
  set_err(err, cap, "Reply2.invalidMetadata");
  return false;
}
void lp_reply2_free(LpReplyMessage *m) {
  if (!m)
    return;
  for (size_t i = 0; i < m->op_count; i++) {
    lp_element_value_free(m->ops[i].element);
    lp_element_value_free(m->ops[i].value_write);
    free(m->ops[i].label);
    free(m->ops[i].value);
    free(m->ops[i].error);
  }
  free(m->ops);
  for (size_t i = 0; i < m->presented_count; i++) {
    free(m->presented[i].bytes);
  }
  free(m->presented);
  lp_data_code_free(m->metadata.diagnostic.old_live.output_code);
  free(m->app_info.descriptor);
  memset(m, 0, sizeof(*m));
}

static bool parse_summary(uint32_t f, uint32_t cid, uint32_t count,
                          LpSummary *out) {
  if (f == 0 && cid == 0 && count == 0) {
    out->present = false;
    out->commit_id = 0;
    out->count = 0;
    return true;
  }
  if (f == 1) {
    out->present = true;
    out->commit_id = cid;
    out->count = count;
    return true;
  }
  return false;
}

static bool parse_reply_header(const LpRawRecord *r, LpReplyHeader *h) {
  if (r->tag != LP_TAG_HEADER || r->num_count != 18 || r->text_count != 0 ||
      r->payload)
    return false;
  const uint32_t *n = r->numbers;
  if (n[0] == 0) {
    if (n[1] >= 3)
      return false;
    h->outcome = LP_OUTCOME_NO_COMMIT;
    h->no_commit_reason = n[1];
  } else if (n[0] >= 1 && n[0] <= 4 && n[1] == 0) {
    h->outcome = (LpOutcome)n[0];
    h->no_commit_reason = 0;
  } else {
    return false;
  }
  h->epoch.owner = n[2];
  h->epoch.lifetime = n[3];
  h->epoch.reload = n[4];
  h->generation = n[5];
  h->host_delivery_commit = n[6];
  h->next_transport_seq = n[7];
  if (n[8] >= 4)
    return false;
  h->phase = (LpPhase)n[8];
  h->released_through = n[9];
  if (!parse_summary(n[10], n[11], n[12], &h->held))
    return false;
  if (!parse_summary(n[13], n[14], n[15], &h->undispatched))
    return false;
  if (n[16] > 1)
    return false;
  h->input_consumed = (n[16] == 1);
  if (n[17] >= 3)
    return false;
  h->readiness = (LpReadiness)n[17];
  return true;
}

const char *lp_op_kind_name(LpOpKind kind) {
  switch (kind) {
  case LP_OP_CREATE_TEXT: return "createText";
  case LP_OP_REMOVE: return "remove";
  case LP_OP_PLACE: return "place";
  case LP_OP_SET_TEXT: return "setText";
  case LP_OP_CREATE_ELEMENT: return "createElement";
  case LP_OP_SET_ELEMENT: return "setElement";
  default: return NULL;
  }
}

static bool parse_reply_op(const LpRawRecord *r, LpReplyOp *op) {
  memset(op, 0, sizeof(*op));
  const uint32_t *n = r->numbers;
  const LpSpanStr *t = r->texts;
  if (r->num_count < 1 || (r->payload && r->tag != LP_TAG_CREATE_ELEMENT &&
                           r->tag != LP_TAG_SET_ELEMENT))
    return false;
  op->id = n[0];
  switch (r->tag) {
  case LP_TAG_CREATE_ELEMENT:
  case LP_TAG_SET_ELEMENT:
    if (r->num_count != 1 || r->text_count != 0 || !r->payload)
      return false;
    {
      LpElementDecodeContext context = {0};
      const LpDataTerm *props = r->payload;
      op->kind = r->tag == LP_TAG_CREATE_ELEMENT ? LP_OP_CREATE_ELEMENT
                                                 : LP_OP_SET_ELEMENT;
      if (op->kind == LP_OP_SET_ELEMENT) {
        if (props->tag != LP_TERM_PAIR)
          return false;
        if (!lp_element_policy_decode(&context, props->b, &op->value_write))
          return false;
        props = props->a;
      }
      if (!lp_element_props_decode(&context, props, &op->element))
        return false;
      if (op->kind == LP_OP_SET_ELEMENT &&
          !lp_element_update_validate(&context, op->element, op->element,
                                      op->value_write, true))
        return false;
      op->enabled = lp_element_value_at(op->element, 2)->as.boolean;
      op->label = semantic_copy_string(lp_element_value_at(op->element, 1),
                                       &op->label_len);
      if (!op->label)
        return false;
      LpElementContentKind kind;
      if (!lp_element_props_kind(op->element, &kind))
        return false;
      const LpElementValue *content = semantic_content(op->element);
      if (kind == LP_CONTENT_INPUT || kind == LP_CONTENT_TEXT) {
        op->value = semantic_copy_string(
            lp_element_value_at(content, kind == LP_CONTENT_INPUT ? 1 : 2),
            &op->value_len);
        if (!op->value)
          return false;
      }
      if (kind == LP_CONTENT_INPUT &&
          lp_element_value_at(content, 2)->kind != LP_ELEMENT_NONE) {
        op->error = semantic_copy_string(lp_element_value_at(content, 2),
                                         &op->error_len);
        if (!op->error)
          return false;
      }
    }
    return true;
  case LP_TAG_CREATE_TEXT:
    if (r->num_count != 1 || r->text_count != 1)
      return false;
    op->kind = LP_OP_CREATE_TEXT;
    {
      op->value = dup_span((const uint8_t *)t[0].str, t[0].len);
      op->value_len = t[0].len;
    }
    return op->value != NULL;
  case LP_TAG_REMOVE:
    if (r->num_count != 1 || r->text_count != 0)
      return false;
    op->kind = LP_OP_REMOVE;
    return true;
  case LP_TAG_PLACE:
    if (r->num_count != 4 || r->text_count != 0)
      return false;
    op->kind = LP_OP_PLACE;
    op->index = n[3];
    if (n[1] == 0 && n[2] == 0) {
      op->has_parent = false;
      return true;
    }
    if (n[1] == 1) {
      op->has_parent = true;
      op->parent = n[2];
      return true;
    }
    return false;
  case LP_TAG_SET_TEXT:
    if (r->num_count != 1 || r->text_count != 1)
      return false;
    op->kind = LP_OP_SET_TEXT;
    {
      op->value = dup_span((const uint8_t *)t[0].str, t[0].len);
      op->value_len = t[0].len;
    }
    return op->value != NULL;
  default:
    return false;
  }
}

/* The same predicate as Reply2.Structural.Message.valid in ReplySemantic.lean.
 * Parsing record shape alone does not establish the session's semantic reply
 * invariants. Keep this admission in the canonical decoder before publication. */
static bool reply_semantically_valid(const LpReplyMessage *m) {
  const LpReplyHeader *h = &m->header;
  if (h->released_through > h->host_delivery_commit)
    return false;
  if (h->held.present) {
    if ((h->phase != LP_PHASE_AWAIT_ACK &&
         h->phase != LP_PHASE_AWAIT_REMOUNT_ACK) ||
        h->held.commit_id != h->host_delivery_commit ||
        (h->held.count != 0 && h->released_through >= h->held.commit_id))
      return false;
  } else if (h->phase == LP_PHASE_AWAIT_ACK) {
    return false;
  }
  if (h->undispatched.present && h->phase != LP_PHASE_RETIRED)
    return false;
  switch (h->outcome) {
  case LP_OUTCOME_COMMITTED:
    if (h->phase != LP_PHASE_AWAIT_ACK) return false;
    break;
  case LP_OUTCOME_PRESENTED:
    if (h->phase != LP_PHASE_IDLE || m->op_count != 0) return false;
    break;
  case LP_OUTCOME_REMOUNTING:
    if (h->phase != LP_PHASE_AWAIT_REMOUNT_ACK) return false;
    break;
  case LP_OUTCOME_RETIRED:
    if (h->phase != LP_PHASE_RETIRED || m->op_count != 0) return false;
    break;
  case LP_OUTCOME_NO_COMMIT:
    if (h->phase != LP_PHASE_IDLE &&
        !(h->phase == LP_PHASE_AWAIT_ACK && h->held.present &&
          h->held.count == 0))
      return false;
    if ((m->op_count == 0) != (h->phase == LP_PHASE_IDLE))
      return false;
    break;
  default:
    return false;
  }
  if (m->presented_count != 0 &&
      (h->outcome != LP_OUTCOME_PRESENTED || m->has_app_info))
    return false;
  for (size_t i = 0; i < m->presented_count; ++i) {
    const LpPresented *cmd = &m->presented[i];
    if (cmd->commit_id != h->host_delivery_commit || cmd->commit_id == 0 ||
        i > UINT32_MAX || cmd->index != (uint32_t)i ||
        h->host_delivery_commit > h->released_through)
      return false;
  }
  return true;
}

bool lp_reply2_decode(const uint8_t *bytes, size_t len, LpReplyMessage *out,
                      char *err, size_t err_cap) {
  memset(out, 0, sizeof(*out));
  LpRawFrame f;
  if (!lp_raw_decode(bytes, len, &f, err, err_cap))
    return false;
  if (f.schema_version != LP_SCHEMA_VERSION || f.record_count == 0) {
    set_err(err, err_cap, "Reply2.invalidHeader");
    lp_raw_frame_free(&f);
    return false;
  }
  if (!parse_reply_header(&f.records[0], &out->header)) {
    set_err(err, err_cap, "Reply2.invalidHeader");
    lp_raw_frame_free(&f);
    return false;
  }

  size_t k = 1;
  size_t op_start = k;
  while (k < f.record_count && f.records[k].tag >= LP_TAG_CREATE_TEXT &&
         f.records[k].tag <= LP_TAG_SET_ELEMENT)
    k++;
  size_t n_ops = k - op_start;
  if (n_ops > 0) {
    out->ops = (LpReplyOp *)calloc(n_ops, sizeof(LpReplyOp));
    if (!out->ops) {
      lp_raw_frame_free(&f);
      return false;
    }
    out->op_count = n_ops;
    for (size_t i = 0; i < n_ops; i++) {
      if (!parse_reply_op(&f.records[op_start + i], &out->ops[i])) {
        set_err(err, err_cap, "Reply2.invalidOp");
        lp_reply2_free(out);
        lp_raw_frame_free(&f);
        return false;
      }
    }
  }

  size_t pres_start = k;
  while (k < f.record_count && f.records[k].tag == LP_TAG_PRESENTED)
    k++;
  size_t n_pres = k - pres_start;
  if (n_pres > 0) {
    out->presented = (LpPresented *)calloc(n_pres, sizeof(LpPresented));
    if (!out->presented) {
      lp_reply2_free(out);
      lp_raw_frame_free(&f);
      return false;
    }
    out->presented_count = n_pres;
    for (size_t i = 0; i < n_pres; i++) {
      const LpRawRecord *pr = &f.records[pres_start + i];
      if (pr->num_count < 3 || pr->text_count != 0 || pr->payload) {
        set_err(err, err_cap, "Reply2.invalidPresented");
        lp_reply2_free(out);
        lp_raw_frame_free(&f);
        return false;
      }
      out->presented[i].commit_id = pr->numbers[0];
      out->presented[i].index = pr->numbers[1];
      if (!pack_decode(pr->numbers[2], pr->numbers + 3, pr->num_count - 3,
                       &out->presented[i].bytes, &out->presented[i].len)) {
        set_err(err, err_cap, "Reply2.invalidPresentedPack");
        lp_reply2_free(out);
        lp_raw_frame_free(&f);
        return false;
      }
    }
  }

  if (k < f.record_count && f.records[k].tag == LP_TAG_METADATA) {
    if (!decode_metadata(&f.records[k], &out->metadata, err, err_cap)) {
      lp_reply2_free(out);
      lp_raw_frame_free(&f);
      return false;
    }
    out->has_metadata = true;
    k++;
  }
  if (k < f.record_count && f.records[k].tag == LP_TAG_APP_INFO) {
    const LpRawRecord *ar = &f.records[k];
    if (ar->num_count < 2 || ar->text_count != 0 || ar->payload ||
        ar->numbers[0] >= 2) {
      set_err(err, err_cap, "Reply2.invalidAppInfo");
      lp_reply2_free(out);
      lp_raw_frame_free(&f);
      return false;
    }
    uint8_t *tmp = NULL;
    size_t tlen = 0;
    if (!pack_decode(ar->numbers[1], ar->numbers + 2, ar->num_count - 2, &tmp,
                     &tlen)) {
      set_err(err, err_cap, "Reply2.invalidAppInfoPack");
      lp_reply2_free(out);
      lp_raw_frame_free(&f);
      return false;
    }
    out->app_info.mode = ar->numbers[0];
    out->app_info.descriptor = tmp;
    out->app_info.descriptor_len = tlen;
    out->has_app_info = true;
    k++;
  }
  if (k != f.record_count) {
    set_err(err, err_cap, "Reply2.wrongOrder");
    lp_reply2_free(out);
    lp_raw_frame_free(&f);
    return false;
  }
  if (!reply_semantically_valid(out)) {
    set_err(err, err_cap, "Reply2.invalidHeader");
    lp_reply2_free(out);
    lp_raw_frame_free(&f);
    return false;
  }
  lp_raw_frame_free(&f);
  return true;
}

/* ---- Snapshot Decoder
 * ------------------------------------------------------------------------ */
bool lp_reply_validate_binding(const LpReplyMessage *reply,
                               const LpSnapshot *snapshot, LpEpoch expected,
                               uint32_t seq, char *err, size_t cap) {
  if (!reply) {
    set_err(err, cap, "Packet.invalidBinding");
    return false;
  }
  const LpReplyHeader *h = &reply->header;
  bool valid = lp_epoch_eq(h->epoch, expected) && seq != UINT32_MAX &&
      h->next_transport_seq == seq + 1;
  if (h->outcome == LP_OUTCOME_NO_COMMIT) {
    /* Session2.prepared publishes no snapshot for noCommit. Machine.stageNoCommit
     * may nevertheless stage corrective presentation ops with an empty held
     * batch at the existing commit. That queue summary is not a new snapshot.
     * Keep the exact empty-ack shape and never admit command images here. */
    valid = valid && !snapshot && reply->presented_count == 0 &&
        (!h->held.present || (h->phase == LP_PHASE_AWAIT_ACK &&
          h->held.count == 0 && h->held.commit_id == h->host_delivery_commit &&
          reply->op_count > 0));
  } else {
    valid = valid && h->held.present == (snapshot != NULL);
  }
  if (snapshot)
    valid = valid && lp_epoch_eq(snapshot->host_epoch, expected) &&
        snapshot->request_seq == seq && snapshot->generation == h->generation &&
        snapshot->presentation_commit == h->host_delivery_commit &&
        snapshot->presentation_commit == h->held.commit_id &&
        snapshot->count == h->held.count;
  if (!valid) set_err(err, cap, "Packet.invalidBinding");
  return valid;
}

void lp_snapshot_free(LpSnapshot *s) {
  if (!s)
    return;
  for (size_t i = 0; i < s->image_count; i++) {
    free(s->images[i].bytes);
  }
  free(s->images);
  memset(s, 0, sizeof(*s));
}

bool lp_snapshot_decode(const uint8_t *bytes, size_t len, LpSnapshot *out,
                        char *err, size_t err_cap) {
  memset(out, 0, sizeof(*out));
  if (len == 0)
    return true;
  LpRawFrame f;
  if (!lp_raw_decode(bytes, len, &f, err, err_cap))
    return false;
  if (f.schema_version != LP_SCHEMA_VERSION || f.record_count == 0) {
    set_err(err, err_cap, "Snapshot.invalidSchema");
    lp_raw_frame_free(&f);
    return false;
  }
  const LpRawRecord *hd = &f.records[0];
  if (hd->tag != LP_TAG_SNAP_HEADER || hd->num_count != 9 ||
      hd->text_count != 0 || hd->payload) {
    set_err(err, err_cap, "Snapshot.invalidHeader");
    lp_raw_frame_free(&f);
    return false;
  }
  out->host_epoch.owner = hd->numbers[0];
  out->host_epoch.lifetime = hd->numbers[1];
  out->host_epoch.reload = hd->numbers[2];
  out->request_seq = hd->numbers[3];
  out->generation = hd->numbers[4];
  out->presentation_commit = hd->numbers[5];
  out->app_commit = hd->numbers[6];
  out->count = hd->numbers[7];
  out->image_bytes = hd->numbers[8];

  size_t imgs = f.record_count - 1;
  if (out->count != imgs) {
    set_err(err, err_cap, "Snapshot.countMismatch");
    lp_raw_frame_free(&f);
    return false;
  }
  if (imgs > 0) {
    out->images = (LpBlob *)calloc(imgs, sizeof(LpBlob));
    if (!out->images) {
      lp_raw_frame_free(&f);
      return false;
    }
    out->image_count = imgs;
  }
  size_t total = 0;
  for (size_t i = 0; i < imgs; i++) {
    const LpRawRecord *r = &f.records[1 + i];
    if (r->tag != LP_TAG_SNAP_IMAGE || r->num_count < 1 || r->text_count != 0 ||
        r->payload) {
      set_err(err, err_cap, "Snapshot.invalidImage");
      lp_snapshot_free(out);
      lp_raw_frame_free(&f);
      return false;
    }
    if (!pack_decode(r->numbers[0], r->numbers + 1, r->num_count - 1,
                     &out->images[i].bytes, &out->images[i].len)) {
      set_err(err, err_cap, "Snapshot.packError");
      lp_snapshot_free(out);
      lp_raw_frame_free(&f);
      return false;
    }
    total += out->images[i].len;
  }
  lp_raw_frame_free(&f);
  if (total != out->image_bytes) {
    set_err(err, err_cap, "Snapshot.imageBytesMismatch");
    lp_snapshot_free(out);
    return false;
  }
  return true;
}

/* ---- RejectX Decoder
 * ------------------------------------------------------------------------- */
bool lp_rejectx_decode(const uint8_t *bytes, size_t len, LpRejectX *out,
                       char *err, size_t err_cap) {
  memset(out, 0, sizeof(*out));
  LpRawFrame f;
  if (!lp_raw_decode(bytes, len, &f, err, err_cap))
    return false;
  if (f.schema_version != LP_SCHEMA_VERSION || f.record_count != 1) {
    set_err(err, err_cap, "RejectX.invalidFrame");
    lp_raw_frame_free(&f);
    return false;
  }
  const LpRawRecord *r = &f.records[0];
  if (r->tag != LP_TAG_REJECTX || r->num_count != 6 || r->text_count != 0 ||
      r->payload || r->numbers[4] != 0 || r->numbers[5] != 0) {
    set_err(err, err_cap, "RejectX.invalidRecord");
    lp_raw_frame_free(&f);
    return false;
  }
  out->kind = r->numbers[0];
  out->code = r->numbers[1];
  out->need_public = r->numbers[2];
  out->need_held = r->numbers[3];
  out->is_capacity = (out->kind == 9u && out->code == 0u);
  lp_raw_frame_free(&f);
  return true;
}

bool lp_request2_is_drain(const uint8_t *bytes, size_t len) {
  if (!bytes || len < 20u)
    return false;
  uint32_t magic = rd_u32(bytes + 0u);
  uint32_t ver = rd_u32(bytes + 4u);
  uint32_t schema = rd_u32(bytes + 8u);
  uint32_t count = rd_u32(bytes + 12u);
  uint32_t tag = rd_u32(bytes + 16u);
  return magic == LP_RAW_MAGIC && ver == LP_FRAME_VERSION &&
         schema == LP_SCHEMA_VERSION && count == 1u && tag == LP_TAG_DRAIN;
}

size_t lp_rejectx_describe(const LpRejectX *rx, bool is_drain, char *buf,
                           size_t cap) {
  if (!buf || cap == 0u)
    return 0u;
  if (!rx) {
    int n = snprintf(buf, cap, "refusal: unknown");
    return n > 0 ? (size_t)n : 0u;
  }
  int n = 0;
  if (rx->kind == 4u && rx->code == 0u) {
    const char *field = is_drain ? "StyledApp.profile.drain.maxCount"
                                 : "StyledApp.profile.input.maxCount";
    const char *example = is_drain
                              ? "profile := ⟨⟨64, 131072⟩, ⟨128, 131072⟩⟩"
                              : "profile := ⟨⟨128, 131072⟩, ⟨64, 131072⟩⟩";
    n = snprintf(
        buf, cap,
        "commandTooMany: step emitted more commands than %s (default 64). "
        "Override `profile` on your StyledApp/ReactiveStyledApp/KeyedReactiveStyledApp "
        "record (e.g. `%s`); see `lakeport docs command-limits`.",
        field, example);
  } else if (rx->kind == 7u && rx->code == 0u) {
    const char *field = is_drain ? "StyledApp.profile.drain.maxTotalBytes"
                                 : "StyledApp.profile.input.maxTotalBytes";
    const char *example = is_drain
                              ? "profile := ⟨⟨64, 131072⟩, ⟨64, 262144⟩⟩"
                              : "profile := ⟨⟨64, 262144⟩, ⟨64, 131072⟩⟩";
    n = snprintf(
        buf, cap,
        "commandTotalTooLarge: step encoded command bytes exceeded %s "
        "(default 131072 bytes). Override `profile` on your "
        "StyledApp/ReactiveStyledApp/KeyedReactiveStyledApp record (e.g. `%s`); "
        "see `lakeport docs command-limits`.",
        field, example);
  } else if (rx->kind == 9u && rx->code == 0u) {
    n = snprintf(buf, cap, "capacity(needPublic %u, needHeld %u)",
                 rx->need_public, rx->need_held);
  } else {
    n = snprintf(buf, cap, "dispatch refused: kind=%u code=%u a=%u b=%u",
                 rx->kind, rx->code, rx->need_public, rx->need_held);
  }
  if (n < 0) {
    buf[0] = '\0';
    return 0u;
  }
  return (size_t)n < cap ? (size_t)n : cap - 1u;
}

void lp_node_style_free(LpNodeStyle *s) {
  if (!s)
    return;
  free(s->class_name);
  free(s->placeholder);
  for (size_t i = 0; i < s->class_count; i++)
    free(s->classes[i]);
  free(s->classes);
  for (size_t i = 0; i < s->var_count; i++) {
    free(s->vars[i].key);
    free(s->vars[i].val);
  }
  free(s->vars);
  for (size_t i = 0; i < s->attr_count; i++) {
    free(s->attrs[i].key);
    free(s->attrs[i].val);
  }
  free(s->attrs);
  memset(s, 0, sizeof(*s));
}

const char *lp_node_style_attr(const LpNodeStyle *s, const char *name) {
  if (!s || !name)
    return NULL;
  const char *norm = (strncmp(name, "data-", 5) == 0) ? (name + 5) : name;
  const char *res = NULL;
  for (size_t i = 0; i < s->attr_count; i++) {
    if (strcmp(s->attrs[i].key, name) == 0 ||
        strcmp(s->attrs[i].key, norm) == 0) {
      res = s->attrs[i].val;
    }
  }
  return res;
}

bool lp_node_style_has_class(const LpNodeStyle *s, const char *cls) {
  if (!s || !cls)
    return false;
  for (size_t i = 0; i < s->class_count; i++) {
    if (strcmp(s->classes[i], cls) == 0)
      return true;
  }
  return false;
}

/* Explicit platform capability preflight; the canonical decoder itself
 * preserves NUL. */
bool lp_reply_require_c_strings(const LpReplyMessage *reply, char *err,
                                size_t cap) {
  for (size_t i = 0; i < reply->op_count; ++i) {
    const LpReplyOp *op = &reply->ops[i];
    if ((op->label && memchr(op->label, 0, op->label_len)) ||
        (op->value && memchr(op->value, 0, op->value_len)) ||
        (op->error && memchr(op->error, 0, op->error_len)) ||
        (op->element && !lp_props_require_c_strings(op->element, NULL))) {
      set_err(err, cap, "Host.unsupportedNulString at node %u", op->id);
      return false;
    }
  }
  return true;
}

/* ---- LPDT v1 DataCodec
 * ----------------------------------------------------------------------- */
void lp_data_code_free(LpDataCode *c) {
  /* Rotate left links into a work list: constant memory, no recursion. */
  while (c) {
    if (c->a) {
      LpDataCode *a = c->a;
      c->a = a->b;
      a->b = c;
      c = a;
    } else {
      LpDataCode *next = c->b;
      free(c->named_bytes);
      free(c);
      c = next;
    }
  }
}
static void free_code(LpDataCode *c) { lp_data_code_free(c); }

static void free_term(LpDataTerm *t) {
  if (!t)
    return;
  free(t->blob);
  free(t->nat_le);
  free(t->nat2_le);
  free_term(t->a);
  free_term(t->b);
  free_code(t->h_code);
  free(t);
}

void lp_data_payload_free(LpDataPayload *p) {
  if (!p)
    return;
  free_code(p->code);
  free_term(p->term);
  memset(p, 0, sizeof(*p));
}

bool lp_nat_to_u64(const uint8_t *le, size_t len, uint64_t *out) {
  if (len > 8)
    return false;
  uint64_t v = 0;
  for (int i = (int)len - 1; i >= 0; i--) {
    v = (v << 8) | (uint64_t)le[i];
  }
  *out = v;
  return true;
}

uint8_t lp_u64_to_nat(uint64_t v, uint8_t out_le[LP_DATA_MAX_NAT_BYTES]) {
  uint8_t n = 0;
  memset(out_le, 0, LP_DATA_MAX_NAT_BYTES);
  while (v != 0) {
    out_le[n++] = (uint8_t)(v & 0xFFu);
    v >>= 8;
  }
  return n;
}

static bool cur_nat(const uint8_t *b, size_t len, size_t *off,
                    uint8_t out_le[LP_DATA_MAX_NAT_BYTES], uint8_t *out_n) {
  if (*off > len || len - *off < 4)
    return false;
  uint32_t blen = rd_u32(b + *off);
  *off += 4;
  if (blen > len - *off || blen > LP_DATA_MAX_NAT_BYTES)
    return false;
  if (blen > 0 && b[*off + blen - 1] == 0)
    return false; /* non-canonical */
  memset(out_le, 0, LP_DATA_MAX_NAT_BYTES);
  if (blen > 0)
    memcpy(out_le, b + *off, blen);
  *out_n = (uint8_t)blen;
  *off += blen;
  return true;
}

static bool cur_nat_owned(const uint8_t *b, size_t len, size_t *off,
                          uint8_t **out, size_t *out_len,
                          size_t max_nat_bytes) {
  if (*off > len || len - *off < 4)
    return false;
  size_t count = rd_u32(b + *off);
  *off += 4;
  if (count > len - *off || count > max_nat_bytes ||
      (count && b[*off + count - 1] == 0))
    return false;
  uint8_t *data = count ? malloc(count) : NULL;
  if (count && !data)
    return false;
  if (count)
    memcpy(data, b + *off, count);
  *out = data;
  *out_len = count;
  *off += count;
  return true;
}

bool lp_data_code_decode(const uint8_t *b, size_t len, LpDataCode **out,
                         char *err, size_t cap) {
  if (!out || !b || !len || len > LP_RAW_MAX_BYTES ||
      len > SIZE_MAX / sizeof(LpDataCode **) - 1) {
    set_err(err, cap, "DataCode.invalid");
    return false;
  }
  LpDataCode *root = NULL;
  LpDataCode ***slots = malloc((len + 1) * sizeof(*slots));
  if (!slots)
    return false;
  size_t top = 0, off = 0;
  slots[top++] = &root;
  while (top) {
    if (off >= len)
      goto bad;
    uint8_t tag = b[off++];
    if (tag > 11)
      goto bad;
    LpDataCode *c = calloc(1, sizeof(*c));
    if (!c)
      goto bad;
    *slots[--top] = c;
    c->tag = (LpCodeTag)tag;
    if (tag == 11) {
      if (!cur_nat_owned(b, len, &off, &c->named_bytes, &c->named_bytes_len,
                         len))
        goto bad;
      if (c->named_bytes_len <= LP_DATA_MAX_NAT_BYTES) {
        c->named_len = (uint8_t)c->named_bytes_len;
        if (c->named_len)
          memcpy(c->named_le, c->named_bytes, c->named_len);
      }
    } else if (tag >= 6) {
      if (tag <= 7)
        slots[top++] = &c->b;
      slots[top++] = &c->a;
    }
  }
  if (off != len)
    goto bad;
  free(slots);
  *out = root;
  return true;
bad:
  free(slots);
  lp_data_code_free(root);
  set_err(err, cap, "DataCode.invalid");
  return false;
}

static LpDataCode *read_code(const uint8_t *b, size_t len, size_t *off,
                             uint32_t depth, size_t max_nat_bytes) {
  if (depth == 0 || *off >= len)
    return NULL;
  uint8_t tag = b[(*off)++];
  if (tag > 11)
    return NULL;
  LpDataCode *c = (LpDataCode *)calloc(1, sizeof(LpDataCode));
  if (!c)
    return NULL;
  c->tag = (LpCodeTag)tag;
  switch (tag) {
  case 0:
  case 1:
  case 2:
  case 3:
  case 4:
  case 5:
    return c;
  case 6:
  case 7:
    c->a = read_code(b, len, off, depth - 1, max_nat_bytes);
    if (!c->a) {
      free_code(c);
      return NULL;
    }
    c->b = read_code(b, len, off, depth - 1, max_nat_bytes);
    if (!c->b) {
      free_code(c);
      return NULL;
    }
    return c;
  case 8:
  case 9:
  case 10:
    c->a = read_code(b, len, off, depth - 1, max_nat_bytes);
    if (!c->a) {
      free_code(c);
      return NULL;
    }
    return c;
  case 11:
    if (!cur_nat_owned(b, len, off, &c->named_bytes, &c->named_bytes_len, max_nat_bytes)) {
      free_code(c);
      return NULL;
    }
    if(c->named_bytes_len<=LP_DATA_MAX_NAT_BYTES) {
      c->named_len=(uint8_t)c->named_bytes_len;
      if(c->named_len)memcpy(c->named_le,c->named_bytes,c->named_len);
    }
    return c;
  default:
    free_code(c);
    return NULL;
  }
}

static LpDataTerm *read_term(const uint8_t *b, size_t len, size_t *off,
                             uint32_t depth, size_t max_nat_bytes) {
  if (depth == 0 || *off >= len)
    return NULL;
  uint8_t tag = b[(*off)++];
  if (tag > 16)
    return NULL;
  LpDataTerm *t = (LpDataTerm *)calloc(1, sizeof(LpDataTerm));
  if (!t)
    return NULL;
  t->tag = (LpTermTag)tag;
  switch (tag) {
  case 0:
  case 1:
  case 2:
  case 11:
  case 13:
    return t;
  case 3:
  case 4:
  case 5:
    if (!cur_nat_owned(b, len, off, &t->nat_le, &t->nat_len, max_nat_bytes)) {
      free_term(t);
      return NULL;
    }
    return t;
  case 6:
  case 7: {
    if (len - *off < 4) {
      free_term(t);
      return NULL;
    }
    uint32_t blen = rd_u32(b + *off);
    *off += 4;
    if (blen > len - *off || blen > LP_RAW_MAX_BYTES) {
      free_term(t);
      return NULL;
    }
    if (tag == 6 && !lp_utf8_valid(b + *off, blen)) {
      free_term(t);
      return NULL;
    }
    t->blob = (uint8_t *)malloc((size_t)blen + 1u);
    if (!t->blob) {
      free_term(t);
      return NULL;
    }
    if (blen > 0)
      memcpy(t->blob, b + *off, blen);
    t->blob[blen] = '\0';
    t->blob_len = blen;
    *off += blen;
    return t;
  }
  case 8:
  case 12:
    t->a = read_term(b, len, off, depth - 1, max_nat_bytes);
    if (!t->a) {
      free_term(t);
      return NULL;
    }
    t->b = read_term(b, len, off, depth - 1, max_nat_bytes);
    if (!t->b) {
      free_term(t);
      return NULL;
    }
    return t;
  case 9:
  case 10:
  case 14:
    t->a = read_term(b, len, off, depth - 1, max_nat_bytes);
    if (!t->a) {
      free_term(t);
      return NULL;
    }
    return t;
  case 15:
    for (int i = 0; i < 6; i++) {
      if (!cur_nat(b, len, off, t->h_nats[i], &t->h_lens[i])) {
        free_term(t);
        return NULL;
      }
    }
    t->h_code = read_code(b, len, off, depth - 1, max_nat_bytes);
    if (!t->h_code) {
      free_term(t);
      return NULL;
    }
    return t;
  case 16:
    if (!cur_nat_owned(b, len, off, &t->nat_le, &t->nat_len, max_nat_bytes) ||
        !cur_nat_owned(b, len, off, &t->nat2_le, &t->nat2_len, max_nat_bytes)) {
      free_term(t);
      return NULL;
    }
    t->a = read_term(b, len, off, depth - 1, max_nat_bytes);
    if (!t->a) {
      free_term(t);
      return NULL;
    }
    return t;
  default:
    free_term(t);
    return NULL;
  }
}

bool lp_data_decode(const uint8_t *bytes, size_t len, LpDataPayload *out,
                    char *err, size_t err_cap) {
  if(!out||(!bytes&&len)){set_err(err,err_cap,"data.null");return false;}
  memset(out, 0, sizeof(*out));
  if (len > LP_DATA_MAX_BYTES) {
    set_err(err, err_cap, "data.tooLarge");
    return false;
  }
  if (len < 12) {
    set_err(err, err_cap, "data.truncated");
    return false;
  }
  if (rd_u32(bytes) != LP_DATA_MAGIC) {
    set_err(err, err_cap, "data.badMagic");
    return false;
  }
  if (rd_u32(bytes + 4) != LP_DATA_VERSION) {
    set_err(err, err_cap, "data.badVersion");
    return false;
  }
  size_t off = 8;
  if (!cur_nat(bytes, len, &off, out->module_epoch_le,
               &out->module_epoch_len)) {
    set_err(err, err_cap, "data.badModuleEpoch");
    return false;
  }
  out->code = read_code(bytes, len, &off, LP_DATA_MAX_DEPTH, LP_DATA_MAX_NAT_BYTES);
  if (!out->code) {
    set_err(err, err_cap, "data.badCode");
    lp_data_payload_free(out);
    return false;
  }
  out->term =
      read_term(bytes, len, &off, LP_DATA_MAX_DEPTH, LP_DATA_MAX_NAT_BYTES);
  if (!out->term || off != len) {
    set_err(err, err_cap, "data.badTermOrTrailing");
    lp_data_payload_free(out);
    return false;
  }
  return true;
}

static bool write_blob(LpByteBuf *w, const uint8_t *b, size_t n) {
  return n<=UINT32_MAX && (!n||b) && lp_buf_push_u32(w, (uint32_t)n) && lp_buf_push_bytes(w, b, n);
}

/* Bounded writers share the decoder's actual admission budgets. Validate
 * before reading spans or descending: malformed/cyclic host DTOs cannot cause
 * unchecked recursion, narrowing or partially published encoded frames. */
typedef struct {LpByteBuf *buffer;size_t width,max;const char *error;} LpEncodeContext;
static bool encode_error(LpEncodeContext *context,const char *reason) {
  if(!context->error)context->error=reason;
  return false;
}
static bool blob_fits(LpEncodeContext *c,const uint8_t *bytes,size_t count) {
  if(count>UINT32_MAX||count>c->max||c->buffer->len>c->max-count||
     c->max-c->buffer->len-count<4)return encode_error(c,"data.tooLarge");
  if(count&&!bytes)return encode_error(c,"data.null");
  return true;
}
static bool bounded_byte(LpEncodeContext *c,uint8_t byte) {
  if(c->buffer->len>=c->max)return encode_error(c,"data.tooLarge");
  return lp_buf_push_u8(c->buffer,byte)||encode_error(c,"data.encodeFailed");
}
static bool bounded_blob(LpEncodeContext *c,const uint8_t *bytes,size_t count) {
  return blob_fits(c,bytes,count)&&
    ((lp_buf_push_u32(c->buffer,(uint32_t)count)&&lp_buf_push_bytes(c->buffer,bytes,count))||
     encode_error(c,"data.encodeFailed"));
}
static bool bounded_nat(LpEncodeContext *c,const uint8_t *bytes,size_t count) {
  if(count>c->width)return encode_error(c,"data.natTooWide");
  if(!blob_fits(c,bytes,count))return false;
  if(count&&!bytes[count-1])return encode_error(c,"data.nonCanonicalNat");
  return bounded_blob(c,bytes,count);
}
static bool write_code_at(LpEncodeContext *c,const LpDataCode *code,unsigned depth) {
  if(!depth)return encode_error(c,"data.tooDeep");
  if(!code)return encode_error(c,"data.null");
  if((unsigned)code->tag>LP_CODE_NAMED)return encode_error(c,"data.badTag");
  if(!bounded_byte(c,(uint8_t)code->tag))return false;
  switch(code->tag) {
  case LP_CODE_UNIT: case LP_CODE_BOOL: case LP_CODE_NAT: case LP_CODE_INT:
  case LP_CODE_STRING: case LP_CODE_BYTES:return true;
  case LP_CODE_PROD: case LP_CODE_SUM:
    return write_code_at(c,code->a,depth-1)&&write_code_at(c,code->b,depth-1);
  case LP_CODE_LIST: case LP_CODE_OPTION: case LP_CODE_HANDLE:
    return write_code_at(c,code->a,depth-1);
  case LP_CODE_NAMED:
    if(code->named_bytes||code->named_bytes_len)return bounded_nat(c,code->named_bytes,code->named_bytes_len);
    if(code->named_len>sizeof code->named_le)return encode_error(c,"data.natTooWide");
    return bounded_nat(c,code->named_le,code->named_len);
  default:return encode_error(c,"data.badTag");
  }
}
static bool write_term_at(LpEncodeContext *c,const LpDataTerm *term,unsigned depth) {
  if(!depth)return encode_error(c,"data.tooDeep");
  if(!term)return encode_error(c,"data.null");
  if((unsigned)term->tag>LP_TERM_CTOR)return encode_error(c,"data.badTag");
  if(!bounded_byte(c,(uint8_t)term->tag))return false;
  switch(term->tag) {
  case LP_TERM_UNIT: case LP_TERM_BOOL_FALSE: case LP_TERM_BOOL_TRUE:
  case LP_TERM_NIL: case LP_TERM_NONE:return true;
  case LP_TERM_NAT: case LP_TERM_INT_NONNEG: case LP_TERM_INT_NEG_M1:
    return bounded_nat(c,term->nat_le,term->nat_len);
  case LP_TERM_STRING:
    if(!blob_fits(c,term->blob,term->blob_len))return false;
    if(!lp_utf8_valid(term->blob,term->blob_len))return encode_error(c,"data.malformedUTF8");
    return bounded_blob(c,term->blob,term->blob_len);
  case LP_TERM_BYTES:return bounded_blob(c,term->blob,term->blob_len);
  case LP_TERM_PAIR: case LP_TERM_CONS:
    return write_term_at(c,term->a,depth-1)&&write_term_at(c,term->b,depth-1);
  case LP_TERM_LEFT: case LP_TERM_RIGHT: case LP_TERM_SOME:
    return write_term_at(c,term->a,depth-1);
  case LP_TERM_HANDLE:
    for(size_t i=0;i<6;i++) {
      if(term->h_lens[i]>sizeof term->h_nats[i])return encode_error(c,"data.natTooWide");
      if(!bounded_nat(c,term->h_nats[i],term->h_lens[i]))return false;
    }
    return write_code_at(c,term->h_code,depth-1);
  case LP_TERM_CTOR:
    return bounded_nat(c,term->nat_le,term->nat_len)&&bounded_nat(c,term->nat2_le,term->nat2_len)&&
      write_term_at(c,term->a,depth-1);
  default:return encode_error(c,"data.badTag");
  }
}
static bool write_term(LpByteBuf *w,const LpDataTerm *term) {
  LpEncodeContext context={w,LP_RAW_MAX_BYTES,LP_RAW_MAX_BYTES,NULL};
  return write_term_at(&context,term,LP_RAW_MAX_DEPTH);
}
bool lp_data_encode(const LpDataPayload *p,LpByteBuf *out,char *err,size_t err_cap) {
  if(!p||!out||!p->code||!p->term) {set_err(err,err_cap,"data.null");return false;}
  LpByteBuf candidate={0};LpEncodeContext context={&candidate,LP_DATA_MAX_NAT_BYTES,LP_DATA_MAX_BYTES,NULL};
  bool ok;
  if(p->module_epoch_len>sizeof p->module_epoch_le)ok=encode_error(&context,"data.natTooWide");
  else ok=lp_buf_push_u32(&candidate,LP_DATA_MAGIC)&&lp_buf_push_u32(&candidate,LP_DATA_VERSION)&&
    bounded_nat(&context,p->module_epoch_le,p->module_epoch_len)&&
    write_code_at(&context,p->code,LP_DATA_MAX_DEPTH)&&write_term_at(&context,p->term,LP_DATA_MAX_DEPTH)&&
    lp_buf_push_bytes(out,candidate.data,candidate.len);
  lp_buf_free(&candidate);
  if(!ok)set_err(err,err_cap,"%s",context.error?context.error:"data.encodeFailed");
  return ok;
}

/* ---- High-Level Typed Payload Helpers
 * -------------------------------------------------------- */
bool lp_codec_peek_module_epoch(const uint8_t *bytes, size_t len,
                                uint64_t *out_epoch) {
  if (len < 12 || rd_u32(bytes) != LP_DATA_MAGIC ||
      rd_u32(bytes + 4) != LP_DATA_VERSION)
    return false;
  size_t off = 8;
  uint8_t le[LP_DATA_MAX_NAT_BYTES];
  uint8_t n = 0;
  if (!cur_nat(bytes, len, &off, le, &n))
    return false;
  return lp_nat_to_u64(le, n, out_epoch);
}

bool lp_codec_decode_save_cmd(const uint8_t *bytes, size_t len,
                              uint64_t *out_rev) {
  LpDataPayload p;
  if (!lp_data_decode(bytes, len, &p, NULL, 0))
    return false;
  bool ok = (p.module_epoch_len == 0 && p.code->tag == LP_CODE_NAT &&
             p.term->tag == LP_TERM_NAT &&
             lp_nat_to_u64(p.term->nat_le, p.term->nat_len, out_rev));
  lp_data_payload_free(&p);
  return ok;
}

static bool push_nat_term(LpByteBuf *out, uint64_t v) {
  uint8_t le[LP_DATA_MAX_NAT_BYTES];
  uint8_t n = lp_u64_to_nat(v, le);
  return lp_buf_push_u8(out, (uint8_t)LP_TERM_NAT) && write_blob(out, le, n);
}

static bool push_str_term(LpByteBuf *out, const char *s) {
  const char *str = s ? s : "";
  size_t n = strlen(str);
  return lp_buf_push_u8(out, (uint8_t)LP_TERM_STRING) &&
         write_blob(out, (const uint8_t *)str, n);
}

bool lp_codec_encode_save_ack(uint64_t rev, LpByteBuf *out) {
  return lp_buf_push_u32(out, LP_DATA_MAGIC) &&
         lp_buf_push_u32(out, LP_DATA_VERSION) &&
         write_blob(out, NULL, 0) && /* moduleEpoch = 0 */
         lp_buf_push_u8(out, (uint8_t)LP_CODE_NAT) && push_nat_term(out, rev);
}

bool lp_codec_encode_drag_drop(uint64_t drag_payload_id, uint64_t drop_zone_id,
                               LpByteBuf *out) {
  return lp_buf_push_u32(out, LP_DATA_MAGIC) &&
         lp_buf_push_u32(out, LP_DATA_VERSION) &&
         write_blob(out, NULL, 0) && /* moduleEpoch = 0 */
         lp_buf_push_u8(out, (uint8_t)LP_CODE_PROD) &&
         lp_buf_push_u8(out, (uint8_t)LP_CODE_NAT) &&
         lp_buf_push_u8(out, (uint8_t)LP_CODE_NAT) &&
         lp_buf_push_u8(out, (uint8_t)LP_TERM_PAIR) &&
         push_nat_term(out, drag_payload_id) &&
         push_nat_term(out, drop_zone_id);
}

bool lp_codec_encode_navigate(const char *url, LpByteBuf *out) {
  const char *target = (url && url[0] != '\0') ? url : "/";
  return lp_buf_push_u32(out, LP_DATA_MAGIC) &&
         lp_buf_push_u32(out, LP_DATA_VERSION) &&
         write_blob(out, NULL, 0) && /* moduleEpoch = 0 */
         lp_buf_push_u8(out, (uint8_t)LP_CODE_STRING) &&
         push_str_term(out, target);
}

bool lp_codec_encode_back(LpByteBuf *out) {
  return lp_buf_push_u32(out, LP_DATA_MAGIC) &&
         lp_buf_push_u32(out, LP_DATA_VERSION) &&
         write_blob(out, NULL, 0) && /* moduleEpoch = 0 */
         lp_buf_push_u8(out, (uint8_t)LP_CODE_UNIT) &&
         lp_buf_push_u8(out, (uint8_t)LP_TERM_UNIT);
}

void lp_effect_req_free(LpEffectReq *r) {
  if (!r)
    return;
  free(r->arg1);
  free(r->arg2);
  memset(r, 0, sizeof(*r));
}

bool lp_effect_req_clone(LpEffectReq *out, const LpEffectReq *src) {
  if (!out || out == src)
    return false;
  memset(out, 0, sizeof(*out));
  if (!src || !src->arg_lengths_known || src->arg1_len == SIZE_MAX ||
      src->arg2_len == SIZE_MAX || (src->arg1_len && !src->arg1) ||
      (src->arg2_len && !src->arg2))
    return false;
  LpEffectReq copy;
  memset(&copy, 0, sizeof(copy));
  copy.arg1 = dup_span((const uint8_t *)src->arg1, src->arg1_len);
  if (!copy.arg1)
    return false;
  copy.arg2 = dup_span((const uint8_t *)src->arg2, src->arg2_len);
  if (!copy.arg2) {
    lp_effect_req_free(&copy);
    return false;
  }
  copy.op_tag = src->op_tag;
  copy.req_id = src->req_id;
  copy.arg1_len = src->arg1_len;
  copy.arg2_len = src->arg2_len;
  copy.arg_lengths_known = true;
  *out = copy;
  return true;
}

/*
 * LakeportEffects EffectReq:
 *   moduleEpoch = 1 (canonical LE: [0x01])
 *   code = .prod .nat (.prod .nat (.prod .string .string))
 *   term = .pair (.nat opTag) (.pair (.nat reqId) (.pair (.string arg1)
 * (.string arg2)))
 */
static bool effect_decimal(const char *s, size_t n) {
  if (!n) return false;
  uint64_t v=0;
  for(size_t i=0;i<n;i++) {
    if(s[i]<'0'||s[i]>'9'||v>(UINT64_MAX-(unsigned)(s[i]-'0'))/10) return false;
    v=v*10+(unsigned)(s[i]-'0');
  }
  return true;
}
/* WirePack escaped segment, over exact spans (NUL is ordinary UTF-8 data). */
static bool effect_segment(const char *s,size_t n,size_t *used) {
  for(size_t i=0;i<n;i++) {
    if(s[i]=='|'){*used=i+1;return true;}
    if(s[i]=='\\') {if(++i>=n || (s[i]!='p' && s[i]!='\\'))return false;}
  }
  return false;
}
static bool effect_http_shape(const LpEffectReq *r) {
  size_t m,h;
  if(!effect_segment(r->arg1,r->arg1_len,&m) ||
     !effect_segment(r->arg2,r->arg2_len,&h))return false;
  const char *methods[]={"GET|","POST|","PUT|","PATCH|","DELETE|","HEAD|","OPTIONS|"};
  bool valid=false;
  for(size_t i=0;i<7;i++)if(m==strlen(methods[i])&&!memcmp(r->arg1,methods[i],m))valid=true;
  /* The outer header segment must be unescaped before decoding its pairs.
   * Reuse the canonical segment logic, never parse a C-string prefix. */
  char *headers=malloc(h);if(!headers)return false;
  size_t count=0;
  for(size_t i=0;i+1<h;i++) {
    char c=r->arg2[i];if(c=='\\'){c=r->arg2[++i];if(c=='p')c='|';}
    headers[count++]=c;
  }
  size_t pos=0,used;
  while(valid && pos<count) {
    if(!effect_segment(headers+pos,count-pos,&used)){valid=false;break;}pos+=used;
    if(!effect_segment(headers+pos,count-pos,&used)){valid=false;break;}pos+=used;
  }
  free(headers);return valid;
}
/* Backend representation admission is stricter than arbitrary Lean Nat. */
bool lp_effect_req_native_admissible(const LpEffectReq *r) {
  if(!r || !r->arg_lengths_known || !r->arg1 || !r->arg2) return false;
  switch(r->op_tag) {
  case 1: case 3: case 5: case 7: return r->arg2_len==0;
  case 6: case 14: case 18:
    return r->arg2_len==0 && effect_decimal(r->arg1,r->arg1_len);
  case 10: case 11: case 15: return effect_decimal(r->arg1,r->arg1_len);
  case 8: {
    const char *styles[]={"light","medium","heavy","success","warning","error"};
    for(size_t i=0;i<6;i++) if(!r->arg2_len && r->arg1_len==strlen(styles[i]) && !memcmp(r->arg1,styles[i],r->arg1_len))return true;
    return false;
  }
  case 2: case 4: case 9: return true;
  case 12: case 13: return effect_http_shape(r);
  case 16: case 17: {size_t used;return effect_segment(r->arg1,r->arg1_len,&used);}
  default:return false;
  }
}
static bool effect_from_payload(const LpDataPayload *p, LpEffectReq *out) {
  uint64_t epoch = 0;
  if (!lp_nat_to_u64(p->module_epoch_le, p->module_epoch_len, &epoch) ||
      epoch != 1u) {
    
    return false;
  }
  /* Verify code == .prod .nat (.prod .nat (.prod .string .string)) */
  const LpDataCode *c0 = p->code;
  if (!c0 || c0->tag != LP_CODE_PROD || !c0->a || c0->a->tag != LP_CODE_NAT ||
      !c0->b) {
    
    return false;
  }
  const LpDataCode *c1 = c0->b;
  if (c1->tag != LP_CODE_PROD || !c1->a || c1->a->tag != LP_CODE_NAT ||
      !c1->b) {
    
    return false;
  }
  const LpDataCode *c2 = c1->b;
  if (c2->tag != LP_CODE_PROD || !c2->a || c2->a->tag != LP_CODE_STRING ||
      !c2->b || c2->b->tag != LP_CODE_STRING) {
    
    return false;
  }
  /* Extract right-nested 4-tuple term */
  const LpDataTerm *t0 = p->term;
  if (!t0 || t0->tag != LP_TERM_PAIR || !t0->a || t0->a->tag != LP_TERM_NAT ||
      !t0->b) {
    
    return false;
  }
  const LpDataTerm *t1 = t0->b;
  if (t1->tag != LP_TERM_PAIR || !t1->a || t1->a->tag != LP_TERM_NAT ||
      !t1->b) {
    
    return false;
  }
  const LpDataTerm *t2 = t1->b;
  if (t2->tag != LP_TERM_PAIR || !t2->a || t2->a->tag != LP_TERM_STRING ||
      !t2->b || t2->b->tag != LP_TERM_STRING) {
    
    return false;
  }
  LpEffectReq span;
  memset(&span, 0, sizeof(span));
  if (!lp_nat_to_u64(t0->a->nat_le, t0->a->nat_len, &span.op_tag) ||
      !lp_nat_to_u64(t1->a->nat_le, t1->a->nat_len, &span.req_id)) {
    
    return false;
  }
  span.arg1 = (char *)t2->a->blob;
  span.arg2 = (char *)t2->b->blob;
  span.arg1_len = t2->a->blob_len;
  span.arg2_len = t2->b->blob_len;
  span.arg_lengths_known = true;
  bool copied = lp_effect_req_clone(out, &span);
  
  return copied;
}

bool lp_codec_decode_effect_req(const uint8_t *bytes,size_t len,LpEffectReq *out) {
  memset(out,0,sizeof(*out));
  LpDataPayload p;
  if(!lp_data_decode(bytes,len,&p,NULL,0))return false;
  bool ok=effect_from_payload(&p,out);
  lp_data_payload_free(&p);
  return ok;
}
LpCommandAdmission lp_codec_classify_command(const uint8_t *bytes,size_t len,
                                             LpEffectReq *effect,uint64_t *rev) {
  memset(effect,0,sizeof(*effect));
  LpDataPayload p;
  if(!lp_data_decode(bytes,len,&p,NULL,0))return LP_COMMAND_MALFORMED;
  uint64_t epoch;
  LpCommandAdmission status=LP_COMMAND_UNREPRESENTABLE;
  if(lp_nat_to_u64(p.module_epoch_le,p.module_epoch_len,&epoch)) {
    status=LP_COMMAND_UNSUPPORTED;
    if(epoch==1) {
      status=effect_from_payload(&p,effect) && lp_effect_req_native_admissible(effect)?LP_COMMAND_EFFECT:LP_COMMAND_INVALID_EFFECT;
      if(status!=LP_COMMAND_EFFECT)lp_effect_req_free(effect);
    }
    else if(epoch==0 && p.code->tag==LP_CODE_NAT && p.term->tag==LP_TERM_NAT)
      status=lp_nat_to_u64(p.term->nat_le,p.term->nat_len,rev)?LP_COMMAND_SAVE:LP_COMMAND_UNREPRESENTABLE;
  }
  lp_data_payload_free(&p);
  return status;
}

/*
 * LakeportEffects EffectResp:
 *   moduleEpoch = 1 (canonical LE: [0x01])
 *   code = .prod .nat (.prod .nat (.prod .nat .string))
 *   term = .pair (.nat kindTag) (.pair (.nat reqId) (.pair (.nat statusOrFound)
 * (.string payload)))
 */
bool lp_codec_encode_effect_resp(uint64_t kind_tag, uint64_t req_id,
                                 uint64_t status_or_found, const char *payload,
                                 size_t payload_len, LpByteBuf *out) {
  if (!out || payload_len > LP_DATA_MAX_BYTES || (payload_len && !payload) ||
      !lp_utf8_valid((const uint8_t *)payload, payload_len))
    return false;
  /* Canonical typed completion outcomes: an error cannot be smuggled through
   * a success-only status or a body discarded by the Lean constructor. Keep
   * exact empty/some-empty distinction for KV reads. Compound HTTP header
   * semantics are still admitted by the authoritative Lean decoder. */
  switch (kind_tag) {
  case 2:
    if (status_or_found > 5 || (status_or_found != 1 && payload_len)) return false;
    break;
  case 3:
    if (status_or_found > 4) return false;
    break;
  case 4:
    if (status_or_found || payload_len) return false;
    break;
  case 5: case 6:
    if (status_or_found > 4 || payload_len) return false;
    break;
  case 7:
    if (status_or_found != 101) return false;
    break;
  case 9: case 14:
    if (payload_len) return false;
    break;
  case 16:
    if (status_or_found) return false;
    break;
  case 17:
    if (status_or_found > 6) return false;
    break;
  case 1: case 8: case 10: case 11: case 12: case 13: case 15: case 18:
    break;
  default: return false;
  }
  LpByteBuf temp = {0};
  LpByteBuf *target = out;
  out = &temp;
  uint8_t ep1 = 1u;
  bool ok = lp_buf_push_u32(out, LP_DATA_MAGIC) &&
            lp_buf_push_u32(out, LP_DATA_VERSION) &&
            write_blob(out, &ep1, 1) && /* moduleEpoch = 1 */
            /* code: .prod .nat (.prod .nat (.prod .nat .string)) */
            lp_buf_push_u8(out, (uint8_t)LP_CODE_PROD) &&
            lp_buf_push_u8(out, (uint8_t)LP_CODE_NAT) &&
            lp_buf_push_u8(out, (uint8_t)LP_CODE_PROD) &&
            lp_buf_push_u8(out, (uint8_t)LP_CODE_NAT) &&
            lp_buf_push_u8(out, (uint8_t)LP_CODE_PROD) &&
            lp_buf_push_u8(out, (uint8_t)LP_CODE_NAT) &&
            lp_buf_push_u8(out, (uint8_t)LP_CODE_STRING) &&
            /* term: (kind_tag, (req_id, (status_or_found, payload))) */
            lp_buf_push_u8(out, (uint8_t)LP_TERM_PAIR) &&
            push_nat_term(out, kind_tag) &&
            lp_buf_push_u8(out, (uint8_t)LP_TERM_PAIR) &&
            push_nat_term(out, req_id) &&
            lp_buf_push_u8(out, (uint8_t)LP_TERM_PAIR) &&
            push_nat_term(out, status_or_found) &&
            lp_buf_push_u8(out, (uint8_t)LP_TERM_STRING) &&
            write_blob(out, (const uint8_t *)payload, payload_len);
  ok = ok && temp.len <= LP_DATA_MAX_BYTES;
  if (ok)
    ok = lp_buf_push_bytes(target, temp.data, temp.len);
  lp_buf_free(&temp);
  return ok;
}

/* ---- ViewMirror -------------------------------------------------------------
 */
static void free_mirror_node(LpMirrorNode *n) {
  if (!n)
    return;
  lp_element_value_free(n->element);
  free(n->children);
  free(n->label);
  free(n->value);
  free(n->error);
  if (n->style) {
    lp_node_style_free(n->style);
    free(n->style);
  }
  free(n);
}

void lp_mirror_init(LpViewMirror *m) {
  memset(m, 0, sizeof(*m));
  m->revision = mirror_next_revision();
}
void lp_mirror_reset(LpViewMirror *m) {
  if (!m)
    return;
  for (size_t i = 0; m->buckets && i < m->bucket_cap; ++i) {
    free_mirror_node(m->buckets[i]);
    m->buckets[i] = NULL;
  }
  m->count = m->root_count = m->router_count = 0;
  m->revision = mirror_next_revision();
}
void lp_mirror_free(LpViewMirror *m) {
  if (!m)
    return;
  lp_mirror_reset(m);
  free(m->buckets);
  free(m->root_ids);
  free(m->router_ids);
  memset(m, 0, sizeof(*m));
}
static size_t mirror_slot(uint32_t id, size_t capacity) {
  uint64_t hash = (uint64_t)id * UINT64_C(11400714819323198485);
  return (size_t)(hash ^ (hash >> 32)) & (capacity - 1);
}
static void mirror_insert_pointer(LpMirrorNode **buckets, size_t capacity,
                                  LpMirrorNode *node) {
  size_t slot = mirror_slot(node->id, capacity);
  while (buckets[slot])
    slot = (slot + 1) & (capacity - 1);
  buckets[slot] = node;
}
static bool mirror_reserve(LpViewMirror *m) {
  if (m->count < m->bucket_cap / 2)
    return true;
  size_t capacity = m->bucket_cap ? m->bucket_cap * 2 : 16;
  if (capacity < m->bucket_cap || capacity > SIZE_MAX / sizeof(*m->buckets))
    return false;
  LpMirrorNode **next = calloc(capacity, sizeof(*next));
  if (!next)
    return false;
  for (size_t i = 0; i < m->bucket_cap; ++i)
    if (m->buckets[i])
      mirror_insert_pointer(next, capacity, m->buckets[i]);
  free(m->buckets);
  m->buckets = next;
  m->bucket_cap = capacity;
  return true;
}
LpMirrorNode *lp_mirror_get(const LpViewMirror *m, uint32_t id) {
  if (!m || !m->buckets || !m->bucket_cap)
    return NULL;
  size_t slot = mirror_slot(id, m->bucket_cap);
  for (size_t i = 0; i < m->bucket_cap; ++i) {
    LpMirrorNode *node = m->buckets[slot];
    if (!node || node->id == id)
      return node;
    slot = (slot + 1) & (m->bucket_cap - 1);
  }
  return NULL;
}
static bool mirror_ids_reserve(uint32_t **ids, size_t *capacity,
                               size_t needed) {
  if (needed <= *capacity)
    return true;
  size_t next = *capacity ? *capacity : 8;
  while (next < needed) {
    if (next > SIZE_MAX / 2)
      return false;
    next *= 2;
  }
  if (next > SIZE_MAX / sizeof(**ids))
    return false;
  uint32_t *copy = realloc(*ids, next * sizeof(*copy));
  if (!copy)
    return false;
  *ids = copy;
  *capacity = next;
  return true;
}
static LpMirrorNode *mirror_create(LpViewMirror *m, uint32_t id,
                                   LpMirrorNodeKind kind) {
  if (lp_mirror_get(m, id) || m->root_count == SIZE_MAX ||
      !mirror_ids_reserve(&m->root_ids, &m->root_cap, m->root_count + 1) ||
      !mirror_reserve(m))
    return NULL;
  LpMirrorNode *node = calloc(1, sizeof(*node));
  if (!node)
    return NULL;
  node->born_generation = node->last_value_write_generation = m->generation;
  node->id = id;
  node->kind = kind;
  mirror_insert_pointer(m->buckets, m->bucket_cap, node);
  m->root_ids[m->root_count++] = id;
  ++m->count;
  return node;
}
static void mirror_erase_pointer(LpViewMirror *m, uint32_t id) {
  size_t slot = mirror_slot(id, m->bucket_cap);
  while (m->buckets[slot] && m->buckets[slot]->id != id)
    slot = (slot + 1) & (m->bucket_cap - 1);
  if (!m->buckets[slot])
    return;
  m->buckets[slot] = NULL;
  /* Close the probe cluster without tombstones or allocation. */
  slot = (slot + 1) & (m->bucket_cap - 1);
  while (m->buckets[slot]) {
    LpMirrorNode *node = m->buckets[slot];
    m->buckets[slot] = NULL;
    mirror_insert_pointer(m->buckets, m->bucket_cap, node);
    slot = (slot + 1) & (m->bucket_cap - 1);
  }
  --m->count;
}

static void mirror_detach(LpViewMirror *m, LpMirrorNode *n) {
  if (!n->has_parent) {
    for (size_t i = 0; i < m->root_count; ++i)
      if (m->root_ids[i] == n->id) {
        memmove(m->root_ids + i, m->root_ids + i + 1,
                (m->root_count - i - 1) * sizeof(*m->root_ids));
        --m->root_count;
        break;
      }
    return;
  }
  LpMirrorNode *p = lp_mirror_get(m, n->parent_id);
  if (p) {
    for (size_t i = 0; i < p->child_count; i++) {
      if (p->children[i] == n->id) {
        memmove(&p->children[i], &p->children[i + 1],
                (p->child_count - i - 1) * sizeof(uint32_t));
        p->child_count--;
        break;
      }
    }
  }
  n->has_parent = false;
  n->parent_id = 0;
}

static void mirror_remove_router(LpViewMirror *mirror,uint32_t id) {
  for(size_t i=0;i<mirror->router_count;++i) if(mirror->router_ids[i]==id) {
    memmove(mirror->router_ids+i,mirror->router_ids+i+1,
      (mirror->router_count-i-1)*sizeof(*mirror->router_ids));
    --mirror->router_count;return;
  }
}
static bool mirror_has_router(const LpElementValue *props) {
  const LpElementValue *router=lp_element_value_at(props,4);
  return router && router->kind!=LP_ELEMENT_NONE;
}
static void mirror_remove_subtree(LpViewMirror *m, uint32_t id) {
  LpMirrorNode *node = lp_mirror_get(m, id);
  while (node) {
    if (node->child_count) {
      uint32_t child = node->children[--node->child_count];
      LpMirrorNode *next = lp_mirror_get(m, child);
      if (next)
        node = next;
      continue;
    }
    LpMirrorNode *parent =
        node->has_parent ? lp_mirror_get(m, node->parent_id) : NULL;
    mirror_remove_router(m,node->id);
    mirror_erase_pointer(m, node->id);
    free_mirror_node(node);
    node = parent;
  }
}

bool lp_mirror_apply_op(LpViewMirror *m, const LpReplyOp *op, char *err,
                        size_t err_cap) {
  LpMirrorNode *n = NULL;
  switch (op->kind) {
  case LP_OP_CREATE_ELEMENT:
  case LP_OP_SET_ELEMENT: {
    const bool creating = op->kind == LP_OP_CREATE_ELEMENT;
    LpElementDecodeContext context = {0};
    LpElementContentKind content_kind;
    if (!lp_element_props_kind(op->element, &content_kind)) {
      set_err(err, err_cap, "Mirror.invalidElement");
      return false;
    }
    n = lp_mirror_get(m, op->id);
    if ((creating && n) ||
        (!creating &&
         (!n || !lp_element_update_validate(&context, n->element, op->element,
                                            op->value_write, true)))) {
      set_err(err, err_cap, "Mirror.incompatibleElementOrWritePolicy");
      return false;
    }
    if (n && n->child_count && !lp_element_props_allows_children(op->element)) {
      set_err(err, err_cap, "Mirror.leafHasChildren");
      return false;
    }
    bool old_router=n && mirror_has_router(n->element);
    bool new_router=mirror_has_router(op->element);
    if(new_router && !old_router &&
       (m->router_count==SIZE_MAX || !mirror_ids_reserve(&m->router_ids,&m->router_cap,m->router_count+1))) {
      set_err(err,err_cap,"Mirror.routerIndexAllocationFailed");return false;
    }
    LpElementValue *v = NULL;
    if (!lp_element_value_clone(&context, op->element, &v))
      return false;
    LpNodeStyle *style = lp_node_style_project(op->id, v);
    const LpElementValue *content = semantic_content(v);
    LpMirrorNodeKind kind = content_kind == LP_CONTENT_BUTTON  ? LP_NODE_BUTTON
                            : content_kind == LP_CONTENT_INPUT ? LP_NODE_INPUT
                            : content_kind == LP_CONTENT_TEXT  ? LP_NODE_TEXT
                                                               : LP_NODE_GROUP;
    size_t label_len = 0, value_len = 0, error_len = 0;
    char *label = semantic_copy_string(lp_element_value_at(v, 1), &label_len);
    char *value = NULL, *error = NULL;
    bool has_value = kind == LP_NODE_INPUT || kind == LP_NODE_TEXT;
    bool has_error = kind == LP_NODE_INPUT &&
                     lp_element_value_at(content, 2)->kind != LP_ELEMENT_NONE;
    if (has_value)
      value = semantic_copy_string(
          lp_element_value_at(content, kind == LP_NODE_INPUT ? 1 : 2),
          &value_len);
    if (has_error)
      error = semantic_copy_string(lp_element_value_at(content, 2), &error_len);
    if (!style || !label || (has_value && !value) || (has_error && !error))
      goto element_failed;
    if (creating) {
      n = mirror_create(m, op->id, kind);
      if (!n)
        goto element_failed;
    }
    /* Full committed props remain in element. The physical control value is
     * separate and changes only for initialization or an earned write. */
    if (!creating && kind == LP_NODE_INPUT &&
        lp_element_value_at(op->value_write, 0)->as.tag == 0) {
      free(value);
      value = n->value;
      value_len = n->value_len;
      n->value = NULL;
    }
    lp_element_value_free(n->element);
    free(n->label);
    free(n->value);
    free(n->error);
    lp_node_style_free(n->style);
    free(n->style);
    if (creating || kind != LP_NODE_INPUT || lp_element_value_at(op->value_write, 0)->as.tag != 0)
      n->last_value_write_generation = m->generation;
    n->element = v;
    if(new_router && !old_router) m->router_ids[m->router_count++]=n->id;
    else if(old_router && !new_router) mirror_remove_router(m,n->id);
    n->style = style;
    n->kind = kind;
    n->label = label;
    n->label_len = label_len;
    n->value = value;
    n->value_len = value_len;
    n->error = error;
    n->error_len = error_len;
    n->enabled = lp_element_value_at(v, 2)->as.boolean;
    m->revision = mirror_next_revision();
    return true;
  element_failed:
    lp_element_value_free(v);
    lp_node_style_free(style);
    free(style);
    free(label);
    free(value);
    free(error);
    set_err(err, err_cap, "Mirror.elementAllocationFailed");
    return false;
  }
  case LP_OP_CREATE_TEXT:
  case LP_OP_SET_TEXT: {
    const bool creating = op->kind == LP_OP_CREATE_TEXT;
    n = lp_mirror_get(m, op->id);
    if ((creating && n) || (!creating && (!n || n->element || n->kind != LP_NODE_TEXT))) {
      set_err(err, err_cap, "Mirror.incompatibleText");
      return false;
    }
    char *value = dup_span((const uint8_t *)op->value, op->value_len);
    if (!value) return false;
    if (creating) n = mirror_create(m, op->id, LP_NODE_TEXT);
    if (!n) { free(value); return false; }
    free(n->value);
    n->value = value;
    n->value_len = op->value_len;
    n->last_value_write_generation = m->generation;
    m->revision = mirror_next_revision();
    return true;
  }
  case LP_OP_PLACE: {
    n = lp_mirror_get(m, op->id);
    if (!n) {
      set_err(err, err_cap, "Mirror.missingPlacementTarget");
      return false;
    }
    LpMirrorNode *parent = op->has_parent ? lp_mirror_get(m, op->parent) : NULL;
    if (op->has_parent) {
      if (!parent ||
          (!parent->element || !lp_element_props_allows_children(parent->element))) {
        set_err(err, err_cap, "Mirror.invalidPlacementParent");
        return false;
      }
      LpMirrorNode *ancestor = parent;
      size_t steps = 0;
      while (ancestor) {
        if (ancestor == n || ++steps > m->count) {
          set_err(err, err_cap, "Mirror.placementCycle");
          return false;
        }
        if (!ancestor->has_parent)
          break;
        ancestor = lp_mirror_get(m, ancestor->parent_id);
        if (!ancestor) {
          set_err(err, err_cap, "Mirror.brokenParent");
          return false;
        }
      }
    }
    bool same_parent = parent && n->has_parent && n->parent_id == parent->id;
    size_t length = parent ? parent->child_count - (same_parent ? 1 : 0)
                           : m->root_count - (!n->has_parent ? 1 : 0);
    if (op->index > length || length == SIZE_MAX) {
      set_err(err, err_cap, "Mirror.invalidPlacementIndex");
      return false;
    }
    uint32_t **ids = parent ? &parent->children : &m->root_ids;
    size_t *capacity = parent ? &parent->child_cap : &m->root_cap;
    if (!mirror_ids_reserve(ids, capacity, length + 1))
      return false;
    mirror_detach(m, n);
    memmove(*ids + op->index + 1, *ids + op->index,
            (length - op->index) * sizeof(**ids));
    (*ids)[op->index] = n->id;
    if (parent) {
      ++parent->child_count;
      n->has_parent = true;
      n->parent_id = parent->id;
    } else
      ++m->root_count;
    m->revision = mirror_next_revision();
    return true;
  }
  case LP_OP_REMOVE:
    n = lp_mirror_get(m, op->id);
    if (!n) {
      set_err(err, err_cap, "remove unknown %u", op->id);
      return false;
    }
    mirror_detach(m, n);
    mirror_remove_subtree(m, op->id);
    m->revision = mirror_next_revision();
    return true;
  default:
    return false;
  }
}

size_t lp_mirror_roots(const LpViewMirror *m, uint32_t **out_ids) {
  if (!out_ids)
    return 0;
  *out_ids = NULL;
  if (!m || !m->root_count || m->root_count > SIZE_MAX / sizeof(**out_ids))
    return 0;
  *out_ids = malloc(m->root_count * sizeof(**out_ids));
  if (!*out_ids)
    return 0;
  memcpy(*out_ids, m->root_ids, m->root_count * sizeof(**out_ids));
  return m->root_count;
}

bool lp_mirror_clone(LpViewMirror *out, const LpViewMirror *src, char *err,
                     size_t cap) {
  if (!out || !src || out == src) {
    set_err(err, cap, "Mirror.invalidAlias");
    return false;
  }
  LpViewMirror tmp = {0};
  if (src->bucket_cap > SIZE_MAX / sizeof(*tmp.buckets))
    goto bad;
  tmp.generation = src->generation;
  tmp.root_count = src->root_count;
  tmp.root_cap = src->root_count;
  if (src->root_count) {
    if (src->root_count > SIZE_MAX / sizeof(*tmp.root_ids))
      goto bad;
    tmp.root_ids = malloc(src->root_count * sizeof(*tmp.root_ids));
    if (!tmp.root_ids)
      goto bad;
    memcpy(tmp.root_ids, src->root_ids,
           src->root_count * sizeof(*tmp.root_ids));
  }
  tmp.router_count=src->router_count;tmp.router_cap=src->router_count;
  if(src->router_count) {
    if(src->router_count>SIZE_MAX/sizeof(*tmp.router_ids)) goto bad;
    tmp.router_ids=malloc(src->router_count*sizeof(*tmp.router_ids));
    if(!tmp.router_ids) goto bad;
    memcpy(tmp.router_ids,src->router_ids,src->router_count*sizeof(*tmp.router_ids));
  }
  tmp.bucket_cap = src->bucket_cap;
  tmp.buckets =
      calloc(tmp.bucket_cap ? tmp.bucket_cap : 1, sizeof(*tmp.buckets));
  if (!tmp.buckets)
    goto bad;
  for (size_t i = 0; i < src->bucket_cap; i++) {
    const LpMirrorNode *s = src->buckets[i];
    if (!s)
      continue;
    LpMirrorNode *n = calloc(1, sizeof(*n));
    if (!n)
      goto bad;
    tmp.buckets[i] = n;
    *n = *s;
    n->children = NULL;
    n->label = NULL;
    n->value = NULL;
    n->error = NULL;
    n->element = NULL;
    n->style = NULL;
    n->child_cap = s->child_count;
    if (s->child_count) {
      if (s->child_count > SIZE_MAX / sizeof(*n->children))
        goto bad;
      n->children = malloc(s->child_count * sizeof(*n->children));
      if (!n->children)
        goto bad;
      memcpy(n->children, s->children, s->child_count * sizeof(*n->children));
    }
    if (s->label &&
        !(n->label = dup_span((const uint8_t *)s->label, s->label_len)))
      goto bad;
    if (s->value &&
        !(n->value = dup_span((const uint8_t *)s->value, s->value_len)))
      goto bad;
    if (s->error &&
        !(n->error = dup_span((const uint8_t *)s->error, s->error_len)))
      goto bad;
    if (s->element) {
      LpElementDecodeContext context = {0};
      if (!lp_element_value_clone(&context, s->element, &n->element) ||
          !(n->style = lp_node_style_project(n->id, n->element)))
        goto bad;
    } else if (s->style)
      goto bad; /* no style authority independent of props */
    tmp.count++;
  }
  tmp.revision = mirror_next_revision();
  lp_mirror_free(out);
  *out = tmp;
  return true;
bad:
  lp_mirror_free(&tmp);
  set_err(err, cap, "Mirror.cloneFailed");
  return false;
}
bool lp_mirror_install_reply(LpViewMirror *m, const LpReplyMessage *r,
                             bool reset, char *err, size_t cap) {
  if (!m || !r || (r->op_count && !r->ops)) {
    set_err(err, cap, "Mirror.invalidReply");
    return false;
  }
  LpViewMirror tmp = {0};
  if (!reset && !lp_mirror_clone(&tmp, m, err, cap))
    return false;
  tmp.generation = r->header.generation;
  for (size_t i = 0; i < r->op_count; i++) {
    if (!lp_mirror_apply_op(&tmp, &r->ops[i], err, cap)) {
      lp_mirror_free(&tmp);
      return false;
    }
  }
  tmp.revision = mirror_next_revision();
  lp_mirror_free(m);
  *m = tmp;
  return true;
}

bool lp_mirror_observe_input(LpViewMirror *m, uint32_t id, uint32_t captured,
 const uint8_t *bytes, size_t len, char *err, size_t cap) {
 LpMirrorNode *n = m ? lp_mirror_get(m,id) : NULL;
 if (!n || n->kind != LP_NODE_INPUT || !n->enabled ||
     captured < n->born_generation || captured < n->last_value_write_generation ||
     captured > m->generation || len > LP_RAW_MAX_BYTES || (!bytes && len) ||
     !lp_utf8_valid(bytes,len)) {
   set_err(err,cap,"Mirror.invalidInputObservation"); return false;
 }
 char *copy=dup_span(bytes,len);
 if(!copy){set_err(err,cap,"Mirror.observationAllocationFailed");return false;}
 free(n->value);n->value=copy;n->value_len=len;m->revision=mirror_next_revision();return true;
}
