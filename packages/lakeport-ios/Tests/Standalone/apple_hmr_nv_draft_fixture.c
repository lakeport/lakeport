/* Portable dynamic module (.dylib / .so / .dll) exporting lp_dev_module_api
 * for multi-generation Apple AppKit HMR handoff & fail-closed verification:
 *   1. Keyed <native-view> (#main-map, viewType="lakeport.test.badge") with
 *      structured NativeValue props (tag, zoom, items array) and fallback child.
 *   2. Single-line (#draft-input), multiline (#notes-input), and password
 *      (#secret-input) inputs supporting both noCommit (half-typed uncommitted
 *      draft) and committing candidate modes, plus IME composition captures.
 *   3. Negative fail-closed modes for removed/duplicate/unkeyed/viewType-changed
 *      <native-view> and removed/disabled/readOnly/type-changed/multiline-changed/
 *      candidate-clobbered/unkeyed draft controls. */
#define _POSIX_C_SOURCE 200809L
#define LP_DEV_MODULE_BUILD 1
#include "../../../lakeport-host/native/lp2_wire_native.h"
#include "../../../lakeport-host/native/element_value.h"
#include "../../../lakeport-host/native/dev/runtime_module.h"
#include "../../../lakeport-web/host/lakeport.h"
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef HMR_MOD_BASE
#define HMR_MOD_BASE 10u
#endif

#ifndef HMR_MOD_GEN_TAG
#define HMR_MOD_GEN_TAG "gen1"
#endif

#ifndef HMR_MOD_ZOOM_STR
#define HMR_MOD_ZOOM_STR "10"
#endif

/* 0 = keyed "lakeport.test.badge" (#main-map)
 * 1 = omit <native-view> (removed)
 * 2 = wrong viewType ("lakeport.test.other")
 * 3 = duplicate key (#main-map x 2)
 * 4 = unkeyed <native-view> */
#ifndef HMR_MOD_NV_MODE
#define HMR_MOD_NV_MODE 0
#endif

/* 0 = LP_OUTCOME_NO_COMMIT on LP_CAPTURE_INPUT (leaves half-typed draft uncommitted)
 * 1 = LP_OUTCOME_COMMITTED on LP_CAPTURE_INPUT (accepts & stores draft in state)
 * 2 = LP_OUTCOME_COMMITTED overwriting #draft-input with "WIPED" */
#ifndef HMR_MOD_INPUT_STEP
#define HMR_MOD_INPUT_STEP 0
#endif

/* 0 = normal single-line type="text" #draft-input
 * 1 = omit #draft-input
 * 2 = change #draft-input to type="password"
 * 3 = change #draft-input to multiline <textarea>
 * 4 = disable #draft-input
 * 5 = readOnly #draft-input
 * 6 = unkeyed #draft-input */
#ifndef HMR_MOD_DRAFT_VARIANT
#define HMR_MOD_DRAFT_VARIANT 0
#endif

#ifdef _WIN32
#define HMR_EXPORT __declspec(dllexport)
#else
#define HMR_EXPORT __attribute__((visibility("default")))
#endif

static LpDataTerm *node(LpTermTag k) {
  LpDataTerm *t = (LpDataTerm *)calloc(1, sizeof(*t));
  assert(t);
  t->tag = k;
  return t;
}
static void mag(uint64_t n, uint8_t **p, size_t *l) {
  *p = (uint8_t *)calloc(8, 1);
  assert(*p);
  while (n) {
    (*p)[(*l)++] = (uint8_t)(n & 255u);
    n >>= 8;
  }
}
static LpDataTerm *nat(uint64_t n) {
  LpDataTerm *t = node(LP_TERM_NAT);
  mag(n, &t->nat_le, &t->nat_len);
  return t;
}
static LpDataTerm *unit(void) { return node(LP_TERM_UNIT); }
static LpDataTerm *pair(LpDataTerm *a, LpDataTerm *b) {
  LpDataTerm *t = node(LP_TERM_PAIR);
  t->a = a;
  t->b = b;
  return t;
}
static LpDataTerm *ct(unsigned f, unsigned k, LpDataTerm *a) {
  LpDataTerm *t = node(LP_TERM_CTOR);
  mag(f, &t->nat_le, &t->nat_len);
  mag(k, &t->nat2_le, &t->nat2_len);
  t->a = a;
  return t;
}
static LpDataTerm *strn(const void *p, size_t n) {
  LpDataTerm *t = node(LP_TERM_STRING);
  t->blob = (uint8_t *)malloc(n + 1);
  assert(t->blob);
  if (n) memcpy(t->blob, p, n);
  t->blob[n] = 0;
  t->blob_len = n;
  return t;
}
static LpDataTerm *s(const char *p) { return strn(p, strlen(p)); }
static LpDataTerm *some(LpDataTerm *a) {
  LpDataTerm *t = node(LP_TERM_SOME);
  t->a = a;
  return t;
}
static LpDataTerm *none(void) { return node(LP_TERM_NONE); }
static LpDataTerm *r_list(LpDataTerm **x, size_t n) {
  LpDataTerm *t = unit();
  while (n) t = pair(x[--n], t);
  return t;
}
#define R(...) \
  r_list((LpDataTerm *[]){__VA_ARGS__}, \
         sizeof((LpDataTerm *[]){__VA_ARGS__}) / sizeof(LpDataTerm *))
static LpDataTerm *seq(LpDataTerm **x, size_t n) {
  if (!n) return ct(1, 0, unit());
  if (n == 1) return ct(1, 1, x[0]);
  return ct(1, 2, pair(seq(x, n / 2), seq(x + n / 2, n - n / 2)));
}
static LpDataTerm *empty(void) { return seq(NULL, 0); }
static void tf(LpDataTerm *t) {
  if (!t) return;
  tf(t->a);
  tf(t->b);
  free(t->nat_le);
  free(t->nat2_le);
  free(t->blob);
  free(t);
}
static LpDataTerm *nv(unsigned k, LpDataTerm *p) {
  return ct(0, k, k ? R(p) : unit());
}

static LpDataTerm *make_a11y_id(const char *id_val) {
  if (!id_val || !*id_val) return none();
  return some(R(some(s(id_val)), none(), none(), none(), none(), none(),
                none(), none(), none(), none(), none(), none(), none(),
                none(), none(), none(), none()));
}

static LpDataTerm *make_props_extras_key(const char *key_val) {
  return R(empty(), none(), some(R(s(key_val), none(), none())));
}

static LpDataTerm *make_props_full(LpDataTerm *content, const char *id_val,
                                   const char *cls, bool enabled, bool sub_click) {
  LpDataTerm *attrs = empty();
  if (id_val && *id_val) {
    LpDataTerm *a[1] = {pair(s("key"), s(id_val))};
    tf(attrs);
    attrs = seq(a, 1);
  }
  LpDataTerm *ev = empty();
  if (sub_click) {
    LpDataTerm *e[1] = {R(nat(0), unit())};
    tf(ev);
    ev = seq(e, 1);
  }
  if (id_val && *id_val) {
    return ct(4, 0,
              R(content, s(id_val),
                node(enabled ? LP_TERM_BOOL_TRUE : LP_TERM_BOOL_FALSE),
                ev, none(), none(),
                R(s(cls ? cls : "box"), attrs, empty()),
                none(), none(), make_a11y_id(id_val),
                make_props_extras_key(id_val)));
  }
  return ct(4, 0,
            R(content, s(""),
              node(enabled ? LP_TERM_BOOL_TRUE : LP_TERM_BOOL_FALSE),
              ev, none(), none(),
              R(s(cls ? cls : "box"), attrs, empty()),
              none(), none(), none()));
}

static LpDataTerm *make_text_input_content(const char *val, const char *ph,
                                           bool multiline, bool is_password,
                                           bool is_readonly) {
  if (is_password || is_readonly) {
    LpDataTerm *extras = some(R(
        nat(is_password ? 1u : 0u),
        node(LP_TERM_BOOL_FALSE),
        node(LP_TERM_BOOL_FALSE),
        none(), none(), none(),
        node(LP_TERM_BOOL_FALSE),
        node(is_readonly ? LP_TERM_BOOL_TRUE : LP_TERM_BOOL_FALSE),
        none(), none(), none()));
    return ct(3, 2, R(s(val), unit(), none(), s(ph), nat(multiline ? 1u : 0u), extras));
  }
  return ct(3, 2, R(s(val), unit(), none(), s(ph), nat(multiline ? 1u : 0u)));
}

static LpDataTerm *make_native_view_content(const char *view_type, const char *zoom_str) {
  LpDataTerm *arr_items[2] = {nv(3, s(HMR_MOD_GEN_TAG)), nv(3, s(zoom_str))};
  LpDataTerm *kv[3] = {
      pair(s("tag"), nv(3, s(HMR_MOD_GEN_TAG))),
      pair(s("zoom"), nv(3, s(zoom_str))),
      pair(s("items"), nv(4, seq(arr_items, 2))),
  };
  return ct(3, 5, R(s(view_type), seq(kv, 3)));
}

typedef struct {
  bool in_use;
  uint32_t lifecycle;
  uint32_t reload_epoch;
  uint32_t counter;
  uint32_t gen_num;
  uint32_t call_token;
  int32_t last_status;
  char draft[512];
  char notes[512];
  char secret[512];
  uint8_t *in_buf;
  uint32_t in_cap;
  uint8_t *pub_buf;
  uint32_t pub_cap;
  uint32_t pub_len;
  uint8_t *held_buf;
  uint32_t held_cap;
  uint32_t held_len;
} MockInst;

static MockInst g_insts[8];

static MockInst *lookup(uint32_t h) {
  if (h == 0 || h > 8 || !g_insts[h - 1].in_use) return NULL;
  return &g_insts[h - 1];
}

static void format_status(const MockInst *m, char *buf, size_t cap) {
  snprintf(buf, cap, "STATUS:%s|C=%u|D=%s|N=%s|SL=%zu",
           HMR_MOD_GEN_TAG, m->counter, m->draft, m->notes, strlen(m->secret));
}

static uint32_t m_open(void) {
  for (uint32_t i = 0; i < 8; i++) {
    if (!g_insts[i].in_use) {
      memset(&g_insts[i], 0, sizeof(MockInst));
      g_insts[i].in_use = true;
      g_insts[i].lifecycle = LP_UNINIT;
      return i + 1;
    }
  }
  return 0;
}

static int32_t m_reserve(uint32_t h, uint32_t in_cap, uint32_t pub_cap, uint32_t held_cap) {
  MockInst *m = lookup(h);
  if (!m) return LP_E_CONTRACT;
  free(m->in_buf);
  free(m->pub_buf);
  free(m->held_buf);
  m->in_buf = (uint8_t *)calloc(1, in_cap ? in_cap : 64);
  m->pub_buf = (uint8_t *)calloc(1, pub_cap ? pub_cap : 64);
  m->held_buf = (uint8_t *)calloc(1, held_cap ? held_cap : 64);
  if (!m->in_buf || !m->pub_buf || !m->held_buf) return LP_E_BAD_CAPS;
  m->in_cap = in_cap;
  m->pub_cap = pub_cap;
  m->held_cap = held_cap;
  return LP_OK;
}

static int32_t m_init(uint32_t h) {
  MockInst *m = lookup(h);
  if (!m) return LP_E_CONTRACT;
  m->lifecycle = LP_READY;
  return LP_OK;
}

static uint32_t m_lifecycle(uint32_t h) {
  MockInst *m = lookup(h);
  return m ? m->lifecycle : LP_RETIRED;
}

static uint32_t m_glue_abi(void) { return LP_GLUE_ABI; }
static uint32_t m_wire_schema(void) { return LP_WIRE_SCHEMA; }
static uint32_t m_ptr_bytes(void) { return (uint32_t)sizeof(void *); }
static uint32_t m_min_public_cap(void) { return LP_MIN_PUBLIC_CAP; }
static int32_t m_output_status(uint32_t h, uint32_t t) {
  MockInst *m = lookup(h);
  return (m && m->call_token == t) ? m->last_status : LP_E_STALE_TOKEN;
}

static uint32_t m_in_cap(uint32_t h) { MockInst *m = lookup(h); return m ? m->in_cap : 0; }
static uint32_t m_pub_cap(uint32_t h) { MockInst *m = lookup(h); return m ? m->pub_cap : 0; }
static uint32_t m_held_cap(uint32_t h) { MockInst *m = lookup(h); return m ? m->held_cap : 0; }
static uintptr_t m_in_buf(uint32_t h) { MockInst *m = lookup(h); return m ? (uintptr_t)m->in_buf : 0; }
static uint32_t m_call_token(uint32_t h) { MockInst *m = lookup(h); return m ? m->call_token : 0; }
static uint32_t m_pub_len(uint32_t h, uint32_t t) { MockInst *m = lookup(h); return (m && m->call_token == t) ? m->pub_len : 0; }
static uint32_t m_held_len(uint32_t h, uint32_t t) { MockInst *m = lookup(h); return (m && m->call_token == t) ? m->held_len : 0; }
static uintptr_t m_pub_buf(uint32_t h, uint32_t t) { MockInst *m = lookup(h); return (m && m->call_token == t && m->pub_len > 0) ? (uintptr_t)m->pub_buf : 0; }
static uintptr_t m_held_buf(uint32_t h, uint32_t t) { MockInst *m = lookup(h); return (m && m->call_token == t && m->held_len > 0) ? (uintptr_t)m->held_buf : 0; }

static int32_t m_dispatch(uint32_t h, uint32_t req_len, uint32_t pub_cap, uint32_t held_cap) {
  (void)pub_cap;
  (void)held_cap;
  MockInst *m = lookup(h);
  if (!m || m->lifecycle != LP_READY) return LP_E_NOT_READY;
  LpRawFrame req = {0};
  if (!lp_raw_decode(m->in_buf, req_len, &req, NULL, 0) || req.record_count == 0) {
    m->last_status = LP_FRAME_REFUSED;
    return LP_FRAME_REFUSED;
  }

  uint32_t sess = 1, app_e = 1, rel = m->reload_epoch, seq = 0;
  uint32_t req_tag = req.records[0].tag;
  uint32_t cap_serial = 0, cap_kind = 0;
  char cap_text[512] = {0};
  if (req.records[0].num_count >= 4) {
    sess = req.records[0].numbers[0];
    app_e = req.records[0].numbers[1];
    rel = req.records[0].numbers[2];
    seq = req.records[0].numbers[3];
  }
  if (req_tag == 0x2408u && req.records[0].num_count >= 7) {
    cap_serial = req.records[0].numbers[6];
  } else if (req_tag == LP_TAG_CAPTURE && req.records[0].num_count >= 8) {
    cap_serial = req.records[0].numbers[6];
    cap_kind = req.records[0].numbers[7];
    if (req.records[0].text_count >= 1 && req.records[0].texts[0].str) {
      size_t tl = req.records[0].texts[0].len;
      if (tl >= sizeof(cap_text)) tl = sizeof(cap_text) - 1;
      memcpy(cap_text, req.records[0].texts[0].str, tl);
      cap_text[tl] = '\0';
    }
  }
  lp_raw_frame_free(&req);

  if (req_tag == LP_TAG_INITIALIZE && m->reload_epoch == 0) {
    m->reload_epoch = rel;
  }
  if (rel != m->reload_epoch) {
    uint32_t rej_nums[6] = {0u, 1u, 0u, 0u, 0u, 0u};
    LpRawRecord rej_rec = {.tag = LP_TAG_REJECTX, .numbers = rej_nums, .num_count = 6};
    LpByteBuf rej_buf = {0};
    if (lp_raw_encode(LP_SCHEMA_VERSION, &rej_rec, 1, &rej_buf) && rej_buf.len <= m->pub_cap) {
      memcpy(m->pub_buf, rej_buf.data, rej_buf.len);
      m->pub_len = (uint32_t)rej_buf.len;
      m->held_len = 0;
      m->call_token++;
    }
    lp_buf_free(&rej_buf);
    m->last_status = LP_FRAME_REFUSED;
    return LP_FRAME_REFUSED;
  }

  uint32_t id_root = HMR_MOD_BASE + 0u;
  uint32_t id_status_box = HMR_MOD_BASE + 1u;
  uint32_t id_status_txt = HMR_MOD_BASE + 2u;
  uint32_t id_draft = HMR_MOD_BASE + 3u;
  uint32_t id_nv = HMR_MOD_BASE + 4u;
  uint32_t id_notes = HMR_MOD_BASE + 5u;
  uint32_t id_nv_dup = HMR_MOD_BASE + 6u;
  uint32_t id_secret = HMR_MOD_BASE + 7u;
  uint32_t id_btn = HMR_MOD_BASE + 8u;
  uint32_t id_btn_txt = HMR_MOD_BASE + 9u;
  uint32_t id_nv_fb_box = HMR_MOD_BASE + 10u;
  uint32_t id_nv_fb_txt = HMR_MOD_BASE + 11u;

  LpByteBuf encoded = {0};
  LpByteBuf held_enc = {0};
  bool ok = false;

  if (req_tag == LP_TAG_ACK || req_tag == LP_TAG_NAMED || req_tag == LP_TAG_DRAIN) {
    uint32_t header[18] = {
        0, 0, sess, app_e, rel, m->gen_num, m->gen_num, seq + 1u,
        0, m->gen_num, 0, 0, 0, 0, 0, 0, 1, 0
    };
    LpRawRecord rec = {.tag = LP_TAG_HEADER, .numbers = header, .num_count = 18};
    ok = lp_raw_encode(LP_SCHEMA_VERSION, &rec, 1, &encoded);
  } else if (((req_tag == LP_TAG_CAPTURE && cap_kind == 0u) || req_tag == 0x2408u) && cap_serial == id_btn) {
    /* Button click -> increment counter and update status text */
    m->counter++;
    uint32_t prev_gen = m->gen_num;
    m->gen_num++;
    char st_buf[1400];
    format_status(m, st_buf, sizeof(st_buf));
    LpSpanStr st_span = {.str = st_buf, .len = strlen(st_buf)};
    uint32_t header[18] = {
        1, 0, sess, app_e, rel, m->gen_num, m->gen_num, seq + 1u,
        1, prev_gen, 1, m->gen_num, 0, 0, 0, 0, 1, 0
    };
    LpRawRecord recs[2] = {
        {.tag = LP_TAG_HEADER, .numbers = header, .num_count = 18},
        {.tag = LP_TAG_SET_TEXT, .numbers = &id_status_txt, .num_count = 1, .texts = &st_span, .text_count = 1},
    };
    ok = lp_raw_encode(LP_SCHEMA_VERSION, recs, 2, &encoded);
    uint32_t snap_nums[9] = {sess, app_e, rel, seq, m->gen_num, m->gen_num, m->gen_num, 0, 0};
    LpRawRecord snap_rec = {.tag = LP_TAG_SNAP_HEADER, .numbers = snap_nums, .num_count = 9};
    ok = ok && lp_raw_encode(LP_SCHEMA_VERSION, &snap_rec, 1, &held_enc);
  } else if (req_tag == LP_TAG_CAPTURE && cap_kind == LP_CAPTURE_INPUT) {
    if (HMR_MOD_INPUT_STEP == 0) {
      /* noCommit: leaves user's live input as an uncommitted draft */
      uint32_t header[18] = {
          0, 2, sess, app_e, rel, m->gen_num, m->gen_num, seq + 1u,
          0, m->gen_num, 0, 0, 0, 0, 0, 0, 1, 0
      };
      LpRawRecord rec = {.tag = LP_TAG_HEADER, .numbers = header, .num_count = 18};
      ok = lp_raw_encode(LP_SCHEMA_VERSION, &rec, 1, &encoded);
    } else if (HMR_MOD_INPUT_STEP == 2 && cap_serial == id_draft) {
      /* Overwrite draft with "WIPED" -> host HMR must fail closed! */
      snprintf(m->draft, sizeof(m->draft), "%s", "WIPED");
      uint32_t prev_gen = m->gen_num;
      m->gen_num++;
      char st_buf[1400];
      format_status(m, st_buf, sizeof(st_buf));
      LpSpanStr st_span = {.str = st_buf, .len = strlen(st_buf)};
      LpDataTerm *in_props = make_props_full(
          make_text_input_content(m->draft, "Draft...", false, false, false),
          "draft-input", "input-box", true, false);
      LpDataTerm *set_in = pair(in_props, ct(5, 1, s("WIPED")));
      uint32_t header[18] = {
          1, 0, sess, app_e, rel, m->gen_num, m->gen_num, seq + 1u,
          1, prev_gen, 1, m->gen_num, 0, 0, 0, 0, 1, 0
      };
      LpRawRecord recs[3] = {
          {.tag = LP_TAG_HEADER, .numbers = header, .num_count = 18},
          {.tag = LP_TAG_SET_TEXT, .numbers = &id_status_txt, .num_count = 1, .texts = &st_span, .text_count = 1},
          {.tag = LP_TAG_SET_ELEMENT, .numbers = &id_draft, .num_count = 1, .payload = set_in},
      };
      ok = lp_raw_encode(LP_SCHEMA_VERSION, recs, 3, &encoded);
      tf(set_in);
      uint32_t snap_nums[9] = {sess, app_e, rel, seq, m->gen_num, m->gen_num, m->gen_num, 0, 0};
      LpRawRecord snap_rec = {.tag = LP_TAG_SNAP_HEADER, .numbers = snap_nums, .num_count = 9};
      ok = ok && lp_raw_encode(LP_SCHEMA_VERSION, &snap_rec, 1, &held_enc);
    } else {
      /* HMR_MOD_INPUT_STEP == 1: accept and commit migrated draft! */
      uint32_t target = id_draft;
      const char *tid = (HMR_MOD_DRAFT_VARIANT == 6) ? NULL : "draft-input";
      const char *tcls = "input-box";
      bool tmulti = (HMR_MOD_DRAFT_VARIANT == 3);
      bool tpw = (HMR_MOD_DRAFT_VARIANT == 2);
      bool tro = (HMR_MOD_DRAFT_VARIANT == 5);
      char *dst = m->draft;
      if (cap_serial == id_notes) {
        target = id_notes; tid = "notes-input"; tcls = "notes-box"; tmulti = true; tpw = false; tro = false; dst = m->notes;
      } else if (cap_serial == id_secret) {
        target = id_secret; tid = "secret-input"; tcls = "input-box"; tmulti = false; tpw = true; tro = false; dst = m->secret;
      }
      snprintf(dst, 512, "%s", cap_text);
      uint32_t prev_gen = m->gen_num;
      m->gen_num++;
      char st_buf[1400];
      format_status(m, st_buf, sizeof(st_buf));
      LpSpanStr st_span = {.str = st_buf, .len = strlen(st_buf)};
      LpDataTerm *in_props = make_props_full(
          make_text_input_content(dst, "Draft...", tmulti, tpw, tro),
          tid, tcls, true, false);
      LpDataTerm *set_in = pair(in_props, ct(5, 0, unit()));
      uint32_t header[18] = {
          1, 0, sess, app_e, rel, m->gen_num, m->gen_num, seq + 1u,
          1, prev_gen, 1, m->gen_num, 0, 0, 0, 0, 1, 0
      };
      LpRawRecord recs[3] = {
          {.tag = LP_TAG_HEADER, .numbers = header, .num_count = 18},
          {.tag = LP_TAG_SET_TEXT, .numbers = &id_status_txt, .num_count = 1, .texts = &st_span, .text_count = 1},
          {.tag = LP_TAG_SET_ELEMENT, .numbers = &target, .num_count = 1, .payload = set_in},
      };
      ok = lp_raw_encode(LP_SCHEMA_VERSION, recs, 3, &encoded);
      tf(set_in);
      uint32_t snap_nums[9] = {sess, app_e, rel, seq, m->gen_num, m->gen_num, m->gen_num, 0, 0};
      LpRawRecord snap_rec = {.tag = LP_TAG_SNAP_HEADER, .numbers = snap_nums, .num_count = 9};
      ok = ok && lp_raw_encode(LP_SCHEMA_VERSION, &snap_rec, 1, &held_enc);
    }
  } else if (req_tag == LP_TAG_INITIALIZE) {
    m->gen_num = 1u;
    char st_buf[1400];
    format_status(m, st_buf, sizeof(st_buf));
    LpSpanStr st_span = {.str = st_buf, .len = strlen(st_buf)};
    LpSpanStr btn_span = {.str = "Increment", .len = 9};
    LpSpanStr fb_span = {.str = "FALLBACK_VISIBLE", .len = 16};

    LpDataTerm *terms[12] = {0};
    size_t term_n = 0;
    LpRawRecord recs[28];
    memset(recs, 0, sizeof(recs));
    uint32_t header[18] = {
        3, 0, sess, app_e, rel, 1, 1, seq + 1u,
        2, 0, 0, 0, 0, 0, 0, 0, 1, 0
    };
    size_t rc = 0;
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_HEADER, .numbers = header, .num_count = 18};

    LpDataTerm *t_root = make_props_full(ct(3, 0, nat(0)), "root-box", "root-box", true, false);
    terms[term_n++] = t_root;
    LpDataTerm *t_sbox = make_props_full(ct(3, 0, nat(0)), "status-box", "status-box", true, false);
    terms[term_n++] = t_sbox;

    uint32_t place_root[4] = {id_root, 0u, 0u, 0u};
    uint32_t place_sbox[4] = {id_status_box, 1u, id_root, 0u};
    uint32_t place_stxt[4] = {id_status_txt, 1u, id_status_box, 0u};

    recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_root, .num_count = 1, .payload = t_root};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_status_box, .num_count = 1, .payload = t_sbox};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_TEXT, .numbers = &id_status_txt, .num_count = 1, .texts = &st_span, .text_count = 1};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_root, .num_count = 4};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_sbox, .num_count = 4};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_stxt, .num_count = 4};

    uint32_t child_idx = 1u;
    uint32_t place_draft[4] = {id_draft, 1u, id_root, 0u};
    if (HMR_MOD_DRAFT_VARIANT != 1) {
      bool ml = (HMR_MOD_DRAFT_VARIANT == 3);
      bool pw = (HMR_MOD_DRAFT_VARIANT == 2);
      bool en = (HMR_MOD_DRAFT_VARIANT != 4);
      bool ro = (HMR_MOD_DRAFT_VARIANT == 5);
      const char *did = (HMR_MOD_DRAFT_VARIANT == 6) ? NULL : "draft-input";
      LpDataTerm *t_draft = make_props_full(
          make_text_input_content(m->draft, "Draft...", ml, pw, ro),
          did, "input-box", en, false);
      terms[term_n++] = t_draft;
      place_draft[3] = child_idx++;
      recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_draft, .num_count = 1, .payload = t_draft};
      recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_draft, .num_count = 4};
    }

    LpDataTerm *t_notes = make_props_full(
        make_text_input_content(m->notes, "Notes...", true, false, false),
        "notes-input", "notes-box", true, false);
    terms[term_n++] = t_notes;
    uint32_t place_notes[4] = {id_notes, 1u, id_root, child_idx++};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_notes, .num_count = 1, .payload = t_notes};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_notes, .num_count = 4};

    LpDataTerm *t_secret = make_props_full(
        make_text_input_content(m->secret, "Secret...", false, true, false),
        "secret-input", "input-box", true, false);
    terms[term_n++] = t_secret;
    uint32_t place_secret[4] = {id_secret, 1u, id_root, child_idx++};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_secret, .num_count = 1, .payload = t_secret};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_secret, .num_count = 4};

    LpDataTerm *t_btn = make_props_full(ct(3, 1, unit()), "inc-btn", "btn-box", true, true);
    terms[term_n++] = t_btn;
    uint32_t place_btn[4] = {id_btn, 1u, id_root, child_idx++};
    uint32_t place_btxt[4] = {id_btn_txt, 1u, id_btn, 0u};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_btn, .num_count = 1, .payload = t_btn};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_TEXT, .numbers = &id_btn_txt, .num_count = 1, .texts = &btn_span, .text_count = 1};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_btn, .num_count = 4};
    recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_btxt, .num_count = 4};

    uint32_t place_nv[4] = {id_nv, 1u, id_root, 0u};
    uint32_t place_nv_fb_box[4] = {id_nv_fb_box, 1u, id_nv, 0u};
    uint32_t place_nv_fb_txt[4] = {id_nv_fb_txt, 1u, id_nv_fb_box, 0u};
    uint32_t place_nv_dup[4] = {id_nv_dup, 1u, id_root, 0u};
    if (HMR_MOD_NV_MODE != 1) {
      const char *vt = (HMR_MOD_NV_MODE == 2) ? "lakeport.test.other" : "lakeport.test.badge";
      const char *nv_id = (HMR_MOD_NV_MODE == 4) ? NULL : "main-map";
      LpDataTerm *t_nv = make_props_full(
          make_native_view_content(vt, HMR_MOD_ZOOM_STR),
          nv_id, "map-box", true, false);
      terms[term_n++] = t_nv;
      LpDataTerm *t_fb = make_props_full(ct(3, 0, nat(1)), NULL, "fb-box", true, false);
      terms[term_n++] = t_fb;
      place_nv[3] = child_idx++;
      recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_nv, .num_count = 1, .payload = t_nv};
      recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_nv_fb_box, .num_count = 1, .payload = t_fb};
      recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_TEXT, .numbers = &id_nv_fb_txt, .num_count = 1, .texts = &fb_span, .text_count = 1};
      recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_nv, .num_count = 4};
      recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_nv_fb_box, .num_count = 4};
      recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_nv_fb_txt, .num_count = 4};
      if (HMR_MOD_NV_MODE == 3) {
        LpDataTerm *t_nv2 = make_props_full(
            make_native_view_content(vt, HMR_MOD_ZOOM_STR),
            "main-map", "map-box", true, false);
        terms[term_n++] = t_nv2;
        place_nv_dup[3] = child_idx++;
        recs[rc++] = (LpRawRecord){.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_nv_dup, .num_count = 1, .payload = t_nv2};
        recs[rc++] = (LpRawRecord){.tag = LP_TAG_PLACE, .numbers = place_nv_dup, .num_count = 4};
      }
    }

    ok = lp_raw_encode(LP_SCHEMA_VERSION, recs, rc, &encoded);
    for (size_t i = 0; i < term_n; i++) tf(terms[i]);
  } else {
    /* Composition start/update/end, focus/blur, etc. -> accepted noCommit */
    uint32_t header[18] = {
        0, 2, sess, app_e, rel, m->gen_num, m->gen_num, seq + 1u,
        0, m->gen_num, 0, 0, 0, 0, 0, 0, 1, 0
    };
    LpRawRecord rec = {.tag = LP_TAG_HEADER, .numbers = header, .num_count = 18};
    ok = lp_raw_encode(LP_SCHEMA_VERSION, &rec, 1, &encoded);
  }

  if (!ok || encoded.len > m->pub_cap || held_enc.len > m->held_cap) {
    lp_buf_free(&encoded);
    lp_buf_free(&held_enc);
    m->last_status = LP_E_BAD_CAPS;
    return LP_E_BAD_CAPS;
  }
  memcpy(m->pub_buf, encoded.data, encoded.len);
  m->pub_len = (uint32_t)encoded.len;
  if (held_enc.len > 0) {
    memcpy(m->held_buf, held_enc.data, held_enc.len);
  }
  m->held_len = (uint32_t)held_enc.len;
  m->call_token++;
  m->last_status = LP_FRAME_INSTALLED;
  lp_buf_free(&encoded);
  lp_buf_free(&held_enc);
  return LP_FRAME_INSTALLED;
}

typedef struct {
  uint32_t magic;
  uint32_t counter;
  char draft[512];
  char notes[512];
  char secret[512];
} MockCheckpoint;

static int32_t m_hmr_save(uint32_t h) {
  MockInst *m = lookup(h);
  if (!m || m->in_cap < sizeof(MockCheckpoint)) return LP_E_NOT_READY;
  /* Checkpoints committed domain state (uncommitted noCommit drafts remain empty in m!). */
  MockCheckpoint cp;
  memset(&cp, 0, sizeof(cp));
  cp.magic = 0x4150484Du;
  cp.counter = m->counter;
  memcpy(cp.draft, m->draft, sizeof(cp.draft));
  memcpy(cp.notes, m->notes, sizeof(cp.notes));
  memcpy(cp.secret, m->secret, sizeof(cp.secret));
  memcpy(m->in_buf, &cp, sizeof(cp));
  return (int32_t)sizeof(cp);
}

static int32_t m_hmr_restore(uint32_t h, uint32_t len, uint32_t reload_epoch) {
  MockInst *m = lookup(h);
  if (!m || len != sizeof(MockCheckpoint)) return LP_E_CONTRACT;
  MockCheckpoint cp;
  memcpy(&cp, m->in_buf, sizeof(cp));
  if (cp.magic != 0x4150484Du) return LP_E_CONTRACT;
  m->counter = cp.counter + 10u;
  memcpy(m->draft, cp.draft, sizeof(m->draft));
  m->draft[sizeof(m->draft) - 1] = '\0';
  memcpy(m->notes, cp.notes, sizeof(m->notes));
  m->notes[sizeof(m->notes) - 1] = '\0';
  memcpy(m->secret, cp.secret, sizeof(m->secret));
  m->secret[sizeof(m->secret) - 1] = '\0';
  m->reload_epoch = reload_epoch;
  return LP_OK;
}

static int32_t m_dispose(uint32_t h) {
  MockInst *m = lookup(h);
  if (!m) return LP_E_CONTRACT;
  m->lifecycle = LP_DISPOSED;
  return LP_OK;
}

static int32_t m_release(uint32_t h) {
  MockInst *m = lookup(h);
  if (!m) return LP_E_CONTRACT;
  free(m->in_buf);
  free(m->pub_buf);
  free(m->held_buf);
  memset(m, 0, sizeof(*m));
  return LP_OK;
}

static const LpDevRuntimeApi g_api = {
    .module_abi = LP_DEV_MODULE_ABI,
    .struct_bytes = sizeof(LpDevRuntimeApi),
    .open = m_open,
    .reserve = m_reserve,
    .release = m_release,
    .glue_abi = m_glue_abi,
    .wire_schema = m_wire_schema,
    .ptr_bytes = m_ptr_bytes,
    .in_cap = m_in_cap,
    .public_cap = m_pub_cap,
    .held_cap = m_held_cap,
    .in_buf = m_in_buf,
    .lifecycle = m_lifecycle,
    .init = m_init,
    .dispose = m_dispose,
    .dispatch = m_dispatch,
    .call_token = m_call_token,
    .public_len = m_pub_len,
    .held_len = m_held_len,
    .public_buf = m_pub_buf,
    .held_buf = m_held_buf,
    .hmr_save = m_hmr_save,
    .hmr_restore = m_hmr_restore,
    .output_status = m_output_status,
    .min_public_cap = m_min_public_cap,
};

HMR_EXPORT const LpDevRuntimeApi *lp_dev_module_api(void) {
  return &g_api;
}
