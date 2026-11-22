/* Real dynamic shared object exporting lp_dev_module_api for Linux HMR soak
 * and interactive state handoff testing. Compile with -DHMR_GEN_ID=0|1 and
 * optionally -DHMR_GEN_FAIL=1 (refuses hmr_restore). */
#define _POSIX_C_SOURCE 200809L
#define LP_DEV_MODULE_BUILD 1
#include "../lp2_wire_native.h"
#include "lakeport.h"
#include "../../../lakeport-host/native/dev/runtime_module.h"
#include "complete_element_fixture.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifndef HMR_GEN_ID
#define HMR_GEN_ID 0
#endif

#ifndef HMR_GEN_FAIL
#define HMR_GEN_FAIL 0
#endif

#ifndef HMR_EMIT_CMD
#define HMR_EMIT_CMD 0
#endif

#ifdef _WIN32
#define HMR_EXPORT __declspec(dllexport)
#else
#define HMR_EXPORT __attribute__((visibility("default")))
#endif

typedef struct {
  bool in_use;
  uint32_t lifecycle;
  uint32_t reload_epoch;
  uint32_t counter;
  uint32_t call_token;
  int32_t last_status;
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

static LpDataTerm *make_props_with_id(LpDataTerm *content, const char *id_val) {
  LpDataTerm *attrs = empty();
  if (id_val && *id_val) {
    LpDataTerm *a[1] = {pair(s("key"), s(id_val))};
    tf(attrs);
    attrs = seq(a, 1);
  }
  return ct(4, 0,
            R(content, s(id_val ? id_val : ""), node(LP_TERM_BOOL_TRUE), empty(), none(),
              none(), R(s("box"), attrs, empty()), none(), none()));
}

static LpDataTerm *make_input_content(const char *val) {
  return ct(3, 2, R(s(val), unit(), none(), s(""), nat(0)));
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
  m->in_buf = calloc(1, in_cap ? in_cap : 64);
  m->pub_buf = calloc(1, pub_cap ? pub_cap : 64);
  m->held_buf = calloc(1, held_cap ? held_cap : 64);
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
  (void)pub_cap; (void)held_cap;
  MockInst *m = lookup(h);
  if (!m || m->lifecycle != LP_READY) return LP_E_NOT_READY;
  LpRawFrame req = {0};
  if (!lp_raw_decode(m->in_buf, req_len, &req, NULL, 0) || req.record_count == 0) {
    m->last_status = LP_FRAME_REFUSED;
    return LP_FRAME_REFUSED;
  }
  uint32_t sess = 1, app_e = 1, rel = m->reload_epoch, seq = 0;
  uint32_t req_tag = req.records[0].tag;
  if (req.records[0].num_count >= 4) {
    sess = req.records[0].numbers[0];
    app_e = req.records[0].numbers[1];
    rel = req.records[0].numbers[2];
    seq = req.records[0].numbers[3];
  }
  lp_raw_frame_free(&req);
  if (req_tag == LP_TAG_INITIALIZE && m->reload_epoch == 0) {
    m->reload_epoch = rel;
  }
  if (rel != m->reload_epoch) {
    m->last_status = LP_FRAME_REFUSED;
    return LP_FRAME_REFUSED;
  }

  LpByteBuf encoded = {0};
  bool ok = false;
  if (req_tag == LP_TAG_ACK) {
#if HMR_EMIT_CMD
    uint32_t header[18] = {
        2, 0, sess, app_e, rel, 1, 1, seq + 1u,
        0, 1, 0, 0, 0, 0, 0, 0, 1, 0
    };
    uint32_t cmd_word = (HMR_GEN_ID == 0) ? 0x304E4547u : 0x314E4547u; /* "GEN0" / "GEN1" */
    uint32_t pres_nums[4] = {1u, 0u, 4u, cmd_word};
    LpRawRecord recs[2] = {
        {.tag = LP_TAG_HEADER, .numbers = header, .num_count = 18},
        {.tag = LP_TAG_PRESENTED, .numbers = pres_nums, .num_count = 4},
    };
    ok = lp_raw_encode(LP_SCHEMA_VERSION, recs, 2, &encoded);
#else
    /* Idle noCommit reply after remount ack */
    uint32_t header[18] = {
        0, 0, sess, app_e, rel, 1, 1, seq + 1u,
        0, 0, 0, 0, 0, 0, 0, 0, 1, 0
    };
    LpRawRecord rec = {.tag = LP_TAG_HEADER, .numbers = header, .num_count = 18};
    ok = lp_raw_encode(LP_SCHEMA_VERSION, &rec, 1, &encoded);
#endif
  } else if (req_tag == LP_TAG_CAPTURE || req_tag == LP_TAG_NAMED || req_tag == LP_TAG_DRAIN) {
    uint32_t released = HMR_EMIT_CMD ? 1u : 0u;
    uint32_t header[18] = {
        0, 0, sess, app_e, rel, 1, 1, seq + 1u,
        0, released, 0, 0, 0, 0, 0, 0, 1, 0
    };
    LpRawRecord rec = {.tag = LP_TAG_HEADER, .numbers = header, .num_count = 18};
    ok = lp_raw_encode(LP_SCHEMA_VERSION, &rec, 1, &encoded);
  } else {
    /* Generation 0 uses node IDs 10..13; Generation 1 shifts IDs to 20..23
     * while preserving stable element id attributes! */
    uint32_t base = (HMR_GEN_ID == 0) ? 10u : 20u;
    uint32_t id_root = base + 0;
    uint32_t id_scroll_a = base + 1;
    uint32_t id_scroll_b = base + 2;
    uint32_t id_input = base + 3;

    LpDataTerm *t_root = make_props_with_id(ct(3, 0, nat(0)), "root-box");
    LpDataTerm *t_sa = make_props_with_id(ct(3, 0, nat(0)), "scroll-a");
    LpDataTerm *t_sb = make_props_with_id(ct(3, 0, nat(0)), "scroll-b");
    const char *input_val = (HMR_GEN_ID == 0) ? "Hello Lakeport" : "Hello World";
    LpDataTerm *t_in = make_props_with_id(make_input_content(input_val), "name-input");

    uint32_t header[18] = {
        3, 0, sess, app_e, rel, 1, 1, seq + 1u,
        2, 0, 0, 0, 0, 0, 0, 0, 1, 0
    };
    uint32_t place_root[4] = {id_root, 0u, 0u, 0u};
    uint32_t place_sa[4] = {id_scroll_a, 1u, id_root, 0u};
    uint32_t place_sb[4] = {id_scroll_b, 1u, id_root, 1u};
    uint32_t place_in[4] = {id_input, 1u, id_root, 2u};
    LpRawRecord recs[9] = {
        {.tag = LP_TAG_HEADER, .numbers = header, .num_count = 18},
        {.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_root, .num_count = 1, .payload = t_root},
        {.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_scroll_a, .num_count = 1, .payload = t_sa},
        {.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_scroll_b, .num_count = 1, .payload = t_sb},
        {.tag = LP_TAG_CREATE_ELEMENT, .numbers = &id_input, .num_count = 1, .payload = t_in},
        {.tag = LP_TAG_PLACE, .numbers = place_root, .num_count = 4},
        {.tag = LP_TAG_PLACE, .numbers = place_sa, .num_count = 4},
        {.tag = LP_TAG_PLACE, .numbers = place_sb, .num_count = 4},
        {.tag = LP_TAG_PLACE, .numbers = place_in, .num_count = 4},
    };
    ok = lp_raw_encode(LP_SCHEMA_VERSION, recs, 9, &encoded);
    tf(t_root); tf(t_sa); tf(t_sb); tf(t_in);
  }
  if (!ok || encoded.len > m->pub_cap) {
    lp_buf_free(&encoded);
    m->last_status = LP_E_BAD_CAPS;
    return LP_E_BAD_CAPS;
  }
  memcpy(m->pub_buf, encoded.data, encoded.len);
  m->pub_len = (uint32_t)encoded.len;
  m->held_len = 0;
  m->call_token++;
  m->last_status = LP_FRAME_INSTALLED;
  lp_buf_free(&encoded);
  return LP_FRAME_INSTALLED;
}

static int32_t m_hmr_save(uint32_t h) {
  MockInst *m = lookup(h);
  if (!m || m->in_cap < 8) return LP_E_NOT_READY;
  uint32_t payload[2] = {0x4C50484Du, m->counter};
  memcpy(m->in_buf, payload, sizeof(payload));
  return (int32_t)sizeof(payload);
}

static int32_t m_hmr_restore(uint32_t h, uint32_t len, uint32_t reload_epoch) {
  MockInst *m = lookup(h);
  if (!m) return LP_E_CONTRACT;
#if HMR_GEN_FAIL
  (void)len; (void)reload_epoch;
  return LP_E_CONTRACT;
#else
  if (len != 8) return LP_E_CONTRACT;
  uint32_t payload[2] = {0};
  memcpy(payload, m->in_buf, sizeof(payload));
  if (payload[0] != 0x4C50484Du) return LP_E_CONTRACT;
  m->counter = payload[1] + 1u;
  m->reload_epoch = reload_epoch;
  return LP_OK;
#endif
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
