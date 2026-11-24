/*
 * Explicitly synthetic C LpDevRuntimeApi fixture for testing Android JNI route
 * lifecycle, refcounting, safe dlclose pinning, pending-effect HMR policy,
 * native-view gating, and stale-generation callback rejection.
 *
 * NOT a compiled Lean application root; never conflate with compiled Lean roots.
 *
 * Compile-time variants:
 *   -DSTUB_GEN=0         base generation (input id 13)
 *   -DSTUB_GEN=1         replacement generation (shifted input id 23; can emit rebound init effect)
 *   -DSTUB_GEN=2         bad generation (refuses hmr_restore with LP_E_HMR_RESTORE)
 *   -DSTUB_STICKY_RELEASE=1  release() returns LP_OK while lifecycle() stays LP_LC_READY
 *                            (simulating leaked live objects so lp2_jni.c must pin instead of dlclose)
 *   -DSTUB_NATIVE_VIEW=1 emits a <native-view> element (content kind 5) on init
 */
#include "../../../lakeport-web/host/lakeport.h"
#include "../../../lakeport-host/native/dev/runtime_module.h"
#include "../../../lakeport-host/native/data_value.h"
#include "../../../lakeport-desktop/linux/lp2_wire_native.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifndef STUB_GEN
#define STUB_GEN 0
#endif
#ifndef STUB_STICKY_RELEASE
#define STUB_STICKY_RELEASE 0
#endif
#ifndef STUB_NATIVE_VIEW
#define STUB_NATIVE_VIEW 0
#endif

enum {
    T_CAPTURE = 0x2400, T_ACK = 0x2401, T_NAMED = 0x2404, T_DRAIN = 0x2405, T_INIT = 0x2407,
    T_REJECTX = 0x2500, T_HEADER = 0x2600, T_PLACE = 0x2615, T_CREATE_EL = 0x261a,
    T_PRESENTED = 0x2620, T_SNAP_HEADER = 0x2700, T_SNAP_IMAGE = 0x2701
};
enum { OUT_NOCOMMIT = 0, OUT_COMMITTED = 1, OUT_PRESENTED = 2 };
enum { PHASE_IDLE = 0, PHASE_AWAIT_ACK = 1 };

typedef struct {
    uint8_t *p;
    size_t n, cap;
} buf_t;

static void bput(buf_t *b, const void *src, size_t k) {
    if (b->n + k > b->cap) {
        size_t c = b->cap ? b->cap : 512;
        while (c < b->n + k) c *= 2;
        uint8_t *q = (uint8_t *)realloc(b->p, c);
        if (!q) abort();
        b->p = q;
        b->cap = c;
    }
    if (k) memcpy(b->p + b->n, src, k);
    b->n += k;
}
static void bfree(buf_t *b) { free(b->p); memset(b, 0, sizeof *b); }

typedef struct {
    buf_t b;
    uint32_t count;
} recs_t;

static void rec(recs_t *r, uint32_t tag, const uint32_t *nums, uint32_t nn, const LpDataTerm *payload) {
    LpRawRecord record = {
        .tag = tag,
        .numbers = (uint32_t *)nums,
        .num_count = nn,
        .texts = NULL,
        .text_count = 0,
        .payload = (LpDataTerm *)payload
    };
    LpByteBuf bytes;
    lp_buf_init(&bytes);
    if (!lp_raw_encode(LP_SCHEMA_VERSION, &record, 1, &bytes)) abort();
    bput(&r->b, bytes.data + 16, bytes.len - 16);
    lp_buf_free(&bytes);
    r->count++;
}

static void rec_packed(recs_t *r, uint32_t tag, const uint32_t *head, uint32_t nh, const uint8_t *bytes, uint32_t len) {
    uint32_t words = (len + 3u) / 4u;
    uint32_t *nums = (uint32_t *)calloc((size_t)nh + 1u + words, sizeof *nums);
    if (!nums) abort();
    if (nh) memcpy(nums, head, nh * sizeof *nums);
    nums[nh] = len;
    for (uint32_t i = 0; i < len; i++) nums[nh + 1u + i / 4u] |= (uint32_t)bytes[i] << (8u * (i % 4u));
    rec(r, tag, nums, nh + 1u + words, NULL);
    free(nums);
}

static void frame_of(buf_t *out, const recs_t *const *parts, size_t nparts) {
    uint32_t total = 0;
    for (size_t i = 0; i < nparts; i++) total += parts[i]->count;
    uint8_t hdr[16];
    uint32_t fields[4] = {LP_RAW_MAGIC, LP_FRAME_VERSION, LP_SCHEMA_VERSION, total};
    for (int i = 0; i < 4; i++) {
        hdr[i * 4 + 0] = (uint8_t)(fields[i]);
        hdr[i * 4 + 1] = (uint8_t)(fields[i] >> 8);
        hdr[i * 4 + 2] = (uint8_t)(fields[i] >> 16);
        hdr[i * 4 + 3] = (uint8_t)(fields[i] >> 24);
    }
    bput(out, hdr, 16);
    for (size_t i = 0; i < nparts; i++) bput(out, parts[i]->b.p, parts[i]->b.n);
}

/* Tiny DataTerm arena for building canonical complete element props. */
static LpDataTerm arena[512];
static size_t arena_used;
static LpDataTerm *t_new(int tag) {
    if (arena_used >= 512) abort();
    LpDataTerm *t = &arena[arena_used++];
    memset(t, 0, sizeof *t);
    t->tag = (LpTermTag)tag;
    return t;
}
static LpDataTerm *t_nat(uint32_t v) {
    LpDataTerm *t = t_new(LP_TERM_NAT);
    t->nat_le = (uint8_t *)calloc(4, 1);
    while (v) { t->nat_le[t->nat_len++] = (uint8_t)v; v >>= 8; }
    return t;
}
static LpDataTerm *t_str(const char *s) {
    LpDataTerm *t = t_new(LP_TERM_STRING);
    t->blob = (uint8_t *)(s ? s : "");
    t->blob_len = strlen((const char *)t->blob);
    return t;
}
static LpDataTerm *t_pair(LpDataTerm *a, LpDataTerm *b) {
    LpDataTerm *t = t_new(LP_TERM_PAIR);
    t->a = a;
    t->b = b;
    return t;
}
static LpDataTerm *t_ctor(uint32_t type_id, uint32_t ctor_tag, LpDataTerm *a) {
    LpDataTerm *t = t_new(LP_TERM_CTOR);
    LpDataTerm *x = t_nat(type_id), *y = t_nat(ctor_tag);
    t->nat_le = x->nat_le; t->nat_len = x->nat_len; x->nat_le = NULL;
    t->nat2_le = y->nat_le; t->nat2_len = y->nat_len; y->nat_le = NULL;
    t->a = a;
    return t;
}
static LpDataTerm *t_record(LpDataTerm **v, int n) {
    LpDataTerm *t = t_new(LP_TERM_UNIT);
    while (n > 0) t = t_pair(v[--n], t);
    return t;
}
static void arena_reset(void) {
    for (size_t i = 0; i < arena_used; i++) {
        free(arena[i].nat_le);
        free(arena[i].nat2_le);
    }
    arena_used = 0;
}

static void emit_element(recs_t *ops, uint32_t id, uint32_t parent, int kind, const char *label, const char *val) {
    arena_used = 0;
    LpDataTerm *content;
    if (kind == 2) {
        /* INPUT */
        LpDataTerm *iv[] = {t_str(val), t_new(LP_TERM_UNIT), t_new(LP_TERM_NONE), t_str(""), t_nat(0)};
        content = t_ctor(3, 2, t_record(iv, 5));
    } else if (kind == 5) {
        /* NATIVE_VIEW (type_name = "test-map", props = empty list) */
        LpDataTerm *nv_fields[] = {t_str("test-map"), t_ctor(1, 0, t_new(LP_TERM_UNIT))};
        content = t_ctor(3, 5, t_record(nv_fields, 2));
    } else {
        /* CONTAINER (div=0) */
        content = t_ctor(3, 0, t_nat(0));
    }
    LpDataTerm *empty_list = t_ctor(1, 0, t_new(LP_TERM_UNIT));
    LpDataTerm *pres[] = {t_str(""), empty_list, empty_list};
    LpDataTerm *props_fields[] = {
        content, t_str(label), t_new(LP_TERM_BOOL_TRUE), empty_list,
        t_new(LP_TERM_NONE), t_new(LP_TERM_NONE), t_record(pres, 3),
        t_new(LP_TERM_NONE), t_new(LP_TERM_NONE)
    };
    LpDataTerm *props = t_ctor(4, 0, t_record(props_fields, 9));
    rec(ops, T_CREATE_EL, &id, 1, props);
    uint32_t place_nums[4] = {id, parent ? 1u : 0u, parent, 0u};
    rec(ops, T_PLACE, place_nums, 4, NULL);
    arena_reset();
}

typedef struct {
    int in_use;
    uint32_t lc;
    uint32_t token;
    int32_t last_status;
    uint8_t *in_mem, *pub_mem, *held_mem;
    uint32_t in_cap, pub_cap, held_cap;
    uint32_t pub_len, held_len;
    /* Session state */
    uint32_t owner, lifetime, reload;
    int epoch_set;
    uint32_t next_seq, gen, commit, released;
    uint8_t phase, started;
    uint32_t counter;
    uint32_t effect_responses_received;
    /* Staged command/effect to emit on next ack or init */
    uint8_t pending_cmd[4096];
    uint32_t pending_cmd_len;
    uint32_t pending_commit;
    /* Rebound init effect carried inside checkpoint */
    uint8_t init_cmd[4096];
    uint32_t init_cmd_len;
    /* Simulate C runtime 29 s->unlinking returning NULL from lp_in_buf() */
    int null_in_buf;
} stub_inst_t;

#define MAX_INST 8
static stub_inst_t INST[MAX_INST];

static stub_inst_t *get_inst(uint32_t h) {
    if (h == 0 || h > MAX_INST) return NULL;
    stub_inst_t *s = &INST[h - 1];
    return s->in_use ? s : NULL;
}

static uint32_t st_open(void) {
    for (uint32_t i = 0; i < MAX_INST; i++) {
        if (!INST[i].in_use) {
            memset(&INST[i], 0, sizeof INST[i]);
            INST[i].in_use = 1;
            INST[i].lc = LP_UNINIT;
            INST[i].last_status = LP_OK;
            return i + 1u;
        }
    }
    return 0;
}

static int32_t st_reserve(uint32_t h, uint32_t in_c, uint32_t pub_c, uint32_t held_c) {
    stub_inst_t *s = get_inst(h);
    if (!s) return LP_E_INVALID_HANDLE;
    if (in_c > s->in_cap) {
        uint8_t *p = (uint8_t *)realloc(s->in_mem, in_c);
        if (!p) return LP_E_ALLOCATION;
        s->in_mem = p; s->in_cap = in_c;
    }
    if (pub_c > s->pub_cap) {
        uint8_t *p = (uint8_t *)realloc(s->pub_mem, pub_c);
        if (!p) return LP_E_ALLOCATION;
        s->pub_mem = p; s->pub_cap = pub_c;
    }
    if (held_c > s->held_cap) {
        uint8_t *p = (uint8_t *)realloc(s->held_mem, held_c);
        if (!p) return LP_E_ALLOCATION;
        s->held_mem = p; s->held_cap = held_c;
    }
    return LP_OK;
}

static int32_t st_release(uint32_t h) {
    stub_inst_t *s = get_inst(h);
    if (!s) return LP_E_INVALID_HANDLE;
    if (STUB_STICKY_RELEASE) {
        /* Deliberately keep in_use=1 and lc=LP_READY while returning LP_OK so
         * lp2_jni.c detects live runtime objects and pins the .so instead of dlclose. */
        s->lc = LP_READY;
        return LP_OK;
    }
    free(s->in_mem); free(s->pub_mem); free(s->held_mem);
    memset(s, 0, sizeof *s);
    return LP_OK;
}

static uint32_t st_glue_abi(void) { return LP_GLUE_ABI; }
static uint32_t st_wire_schema(void) { return LP_WIRE_SCHEMA; }
static uint32_t st_ptr_bytes(void) { return (uint32_t)sizeof(void *); }
static uint32_t st_in_cap(uint32_t h) { stub_inst_t *s = get_inst(h); return s ? s->in_cap : 0; }
static uint32_t st_public_cap(uint32_t h) { stub_inst_t *s = get_inst(h); return s ? s->pub_cap : 0; }
static uint32_t st_held_cap(uint32_t h) { stub_inst_t *s = get_inst(h); return s ? s->held_cap : 0; }
static uintptr_t st_in_buf(uint32_t h) { stub_inst_t *s = get_inst(h); return (s && !s->null_in_buf) ? (uintptr_t)s->in_mem : 0; }
static uint32_t st_lifecycle(uint32_t h) { stub_inst_t *s = get_inst(h); return s ? s->lc : 0u; }
static uint32_t st_call_token(uint32_t h) { stub_inst_t *s = get_inst(h); return s ? s->token : 0; }
static uint32_t st_min_public_cap(void) { return LP_MIN_PUBLIC_CAP; }

static int32_t st_init(uint32_t h) {
    stub_inst_t *s = get_inst(h);
    if (!s) return LP_E_INVALID_HANDLE;
    if (s->lc != LP_UNINIT) return LP_E_ALREADY_READY;
    s->lc = LP_READY;
    return LP_OK;
}

static int32_t st_dispose(uint32_t h) {
    stub_inst_t *s = get_inst(h);
    if (!s) return LP_E_INVALID_HANDLE;
    s->lc = LP_DISPOSED;
    return LP_OK;
}

static int32_t st_output_status(uint32_t h, uint32_t token) {
    stub_inst_t *s = get_inst(h);
    if (!s) return LP_E_INVALID_HANDLE;
    if (s->lc == LP_UNINIT) return LP_E_NOT_READY;
    if (token == 0 || token != s->token) return LP_E_STALE_TOKEN;
    return s->last_status;
}

static uint32_t st_public_len(uint32_t h, uint32_t token) {
    stub_inst_t *s = get_inst(h);
    return (s && token && token == s->token) ? s->pub_len : 0;
}

static uint32_t st_held_len(uint32_t h, uint32_t token) {
    stub_inst_t *s = get_inst(h);
    return (s && token && token == s->token) ? s->held_len : 0;
}

static uintptr_t st_public_buf(uint32_t h, uint32_t token) {
    stub_inst_t *s = get_inst(h);
    return (s && token && token == s->token && s->pub_len) ? (uintptr_t)s->pub_mem : 0;
}

static uintptr_t st_held_buf(uint32_t h, uint32_t token) {
    stub_inst_t *s = get_inst(h);
    return (s && token && token == s->token && s->held_len) ? (uintptr_t)s->held_mem : 0;
}

static int32_t finish_reply(stub_inst_t *s, int32_t status, const buf_t *pub, const buf_t *held) {
    if (pub->n > s->pub_cap || held->n > s->held_cap) {
        s->token++;
        s->last_status = LP_E_BAD_CAPS;
        s->pub_len = 0;
        s->held_len = 0;
        return LP_E_BAD_CAPS;
    }
    if (pub->n) memcpy(s->pub_mem, pub->p, pub->n);
    if (held->n) memcpy(s->held_mem, held->p, held->n);
    s->pub_len = (uint32_t)pub->n;
    s->held_len = (uint32_t)held->n;
    s->token++;
    s->last_status = status;
    return status;
}

/* Checkpoint format written into in_mem (matches lakeport_runtime.c lp_hmr_save):
 * [magic:4 "HMR1"][counter:4][init_cmd_len:4][init_cmd:init_cmd_len] */
static int32_t st_hmr_save(uint32_t h) {
    stub_inst_t *s = get_inst(h);
    if (!s || s->lc != LP_READY) return -1;
    uint32_t total = 12u + s->init_cmd_len;
    if (total > s->in_cap) return -1;
    s->in_mem[0] = 'H'; s->in_mem[1] = 'M'; s->in_mem[2] = 'R'; s->in_mem[3] = '1';
    s->in_mem[4] = (uint8_t)s->counter; s->in_mem[5] = (uint8_t)(s->counter >> 8);
    s->in_mem[6] = (uint8_t)(s->counter >> 16); s->in_mem[7] = (uint8_t)(s->counter >> 24);
    s->in_mem[8] = (uint8_t)s->init_cmd_len; s->in_mem[9] = (uint8_t)(s->init_cmd_len >> 8);
    s->in_mem[10] = (uint8_t)(s->init_cmd_len >> 16); s->in_mem[11] = (uint8_t)(s->init_cmd_len >> 24);
    if (s->init_cmd_len) memcpy(s->in_mem + 12, s->init_cmd, s->init_cmd_len);
    return (int32_t)total;
}

static int32_t st_hmr_restore(uint32_t h, uint32_t len, uint32_t reload) {
    stub_inst_t *s = get_inst(h);
    if (!s || s->lc != LP_READY || s->token != 0 || !reload) return -1;
    if (STUB_GEN == 2) return -1;
    if (len < 12 || len > s->in_cap) return -1;
    if (memcmp(s->in_mem, "HMR1", 4) != 0) return -1;
    s->counter = (uint32_t)s->in_mem[4] | ((uint32_t)s->in_mem[5] << 8)
               | ((uint32_t)s->in_mem[6] << 16) | ((uint32_t)s->in_mem[7] << 24);
    uint32_t ilen = (uint32_t)s->in_mem[8] | ((uint32_t)s->in_mem[9] << 8)
                  | ((uint32_t)s->in_mem[10] << 16) | ((uint32_t)s->in_mem[11] << 24);
    if (12u + ilen != len || ilen > sizeof s->init_cmd) return -1;
    s->init_cmd_len = ilen;
    if (ilen) memcpy(s->init_cmd, s->in_mem + 12, ilen);
    return LP_OK;
}

static int32_t st_dispatch(uint32_t h, uint32_t req_len, uint32_t pub_cap, uint32_t held_cap) {
    (void)pub_cap; (void)held_cap;
    stub_inst_t *s = get_inst(h);
    if (!s) return LP_E_INVALID_HANDLE;
    if (s->lc != LP_READY) return LP_E_NOT_READY;
    if (req_len > s->in_cap) return LP_E_BAD_INPUT_LENGTH;

    LpRawFrame req = {0};
    char err[128] = {0};
    if (!lp_raw_decode(s->in_mem, req_len, &req, err, sizeof err) || req.record_count != 1) {
        lp_raw_frame_free(&req);
        return LP_FRAME_REFUSED;
    }
    const LpRawRecord *r = &req.records[0];
    if (r->num_count < 4) { lp_raw_frame_free(&req); return LP_FRAME_REFUSED; }
    uint32_t owner = r->numbers[0], lifetime = r->numbers[1], reload = r->numbers[2], seq = r->numbers[3];

    if (!s->epoch_set && r->tag == T_INIT) {
        s->owner = owner; s->lifetime = lifetime; s->reload = reload; s->epoch_set = 1;
    }
    if (!s->epoch_set || owner != s->owner || lifetime != s->lifetime || reload != s->reload || seq != s->next_seq) {
        lp_raw_frame_free(&req);
        buf_t pub = {0}, held = {0};
        recs_t rej = {0};
        uint32_t rn[4] = {0, 1, 0, 0};
        rec(&rej, T_REJECTX, rn, 4, NULL);
        const recs_t *parts[1] = {&rej};
        frame_of(&pub, parts, 1);
        int32_t rc = finish_reply(s, LP_FRAME_REFUSED, &pub, &held);
        bfree(&rej.b); bfree(&pub); bfree(&held);
        return rc;
    }

    recs_t hdr = {0}, ops = {0}, pres = {0}, snap = {0};
    buf_t pub = {0}, held = {0};
    uint32_t outcome = OUT_COMMITTED;
    uint32_t reason = 0;
    int emit_held = 0;
    uint32_t emit_cmd_len = 0;
    const uint8_t *emit_cmd = NULL;
    int release_pending = 0;

    if (r->tag == T_INIT) {
        s->started = 1;
        s->gen++;
        s->commit++;
        s->phase = PHASE_AWAIT_ACK;
        emit_held = 1;
        emit_element(&ops, 1u, 0u, 0, "Root", "");
        uint32_t input_id = (STUB_GEN == 1) ? 23u : 13u;
        emit_element(&ops, input_id, 1u, 2, "Field", "hello");
        if (STUB_NATIVE_VIEW) {
            emit_element(&ops, 30u, 1u, 5, "NativeMap", "");
        }
        if (s->init_cmd_len > 0) {
            memcpy(s->pending_cmd, s->init_cmd, s->init_cmd_len);
            s->pending_cmd_len = s->init_cmd_len;
            s->pending_commit = s->commit;
            emit_cmd = s->pending_cmd;
            emit_cmd_len = s->pending_cmd_len;
        }
    } else if (r->tag == T_ACK) {
        s->phase = PHASE_IDLE;
        s->released = s->commit;
        outcome = OUT_PRESENTED;
        if (s->pending_cmd_len > 0) release_pending = 1;
    } else if (r->tag == T_NAMED && r->num_count >= 7) {
        uint32_t msg_id = r->numbers[5];
        uint32_t byte_len = r->numbers[6];
        uint8_t bytes[4096];
        if (byte_len > sizeof bytes) byte_len = sizeof bytes;
        for (uint32_t i = 0; i < byte_len; i++) {
            uint32_t widx = 7u + i / 4u;
            uint32_t word = (widx < r->num_count) ? r->numbers[widx] : 0u;
            bytes[i] = (uint8_t)((word >> (8u * (i % 4u))) & 0xffu);
        }
        if (msg_id == 99u) {
            /* Echo payload as a presented command on this commit (trigger any effect/save from test). */
            s->gen++;
            s->commit++;
            s->phase = PHASE_AWAIT_ACK;
            emit_held = 1;
            memcpy(s->pending_cmd, bytes, byte_len);
            s->pending_cmd_len = byte_len;
            s->pending_commit = s->commit;
            emit_cmd = s->pending_cmd;
            emit_cmd_len = byte_len;
        } else if (msg_id == 98u) {
            /* Configure rebound init_cmd to be preserved inside checkpoint and emitted on next gen init. */
            memcpy(s->init_cmd, bytes, byte_len);
            s->init_cmd_len = byte_len;
            outcome = OUT_NOCOMMIT;
            reason = 2;
        } else if (msg_id == 97u) {
            /* Increment counter. */
            s->counter++;
            outcome = OUT_NOCOMMIT;
            reason = 2;
        } else if (msg_id == 96u) {
            /* Simulate C runtime 29 unlinking state where lp_in_buf() returns NULL. */
            s->null_in_buf = 1;
            outcome = OUT_NOCOMMIT;
            reason = 2;
        } else {
            /* Normal named effect response (e.g. msg_id == 2). */
            s->effect_responses_received++;
            s->counter += 100u;
            outcome = OUT_NOCOMMIT;
            reason = 2;
        }
    } else {
        outcome = OUT_NOCOMMIT;
        reason = 1;
    }

    s->next_seq = seq + 1u;

    if (emit_held) {
        uint32_t sh[9] = {
            s->owner, s->lifetime, s->reload, seq, s->gen, s->commit, s->commit,
            emit_cmd_len ? 1u : 0u, emit_cmd_len
        };
        rec(&snap, T_SNAP_HEADER, sh, 9, NULL);
        if (emit_cmd_len) rec_packed(&snap, T_SNAP_IMAGE, NULL, 0, emit_cmd, emit_cmd_len);
        const recs_t *sp[1] = {&snap};
        frame_of(&held, sp, 1);
    }
    if (release_pending) {
        uint32_t ph[2] = {s->pending_commit, 0u};
        rec_packed(&pres, T_PRESENTED, ph, 2, s->pending_cmd, s->pending_cmd_len);
        s->pending_cmd_len = 0;
    }
    {
        uint32_t hfields[18] = {
            outcome, reason, s->owner, s->lifetime, s->reload, s->gen, s->commit,
            s->next_seq, s->phase, s->released, (uint32_t)(emit_held ? 1u : 0u),
            emit_held ? s->commit : 0u, emit_cmd_len ? 1u : 0u,
            0u, 0u, 0u, 1u, 0u
        };
        rec(&hdr, T_HEADER, hfields, 18, NULL);
    }
    const recs_t *parts[3] = {&hdr, &ops, &pres};
    frame_of(&pub, parts, 3);
    int32_t rc = finish_reply(s, LP_FRAME_INSTALLED, &pub, &held);

    lp_raw_frame_free(&req);
    bfree(&hdr.b); bfree(&ops.b); bfree(&pres.b); bfree(&snap.b);
    bfree(&pub); bfree(&held);
    return rc;
}

static const LpDevRuntimeApi STUB_API = {
    .module_abi = LP_DEV_MODULE_ABI,
    .struct_bytes = sizeof(LpDevRuntimeApi),
    .open = st_open,
    .reserve = st_reserve,
    .release = st_release,
    .glue_abi = st_glue_abi,
    .wire_schema = st_wire_schema,
    .ptr_bytes = st_ptr_bytes,
    .in_cap = st_in_cap,
    .public_cap = st_public_cap,
    .held_cap = st_held_cap,
    .in_buf = st_in_buf,
    .lifecycle = st_lifecycle,
    .init = st_init,
    .dispose = st_dispose,
    .dispatch = st_dispatch,
    .call_token = st_call_token,
    .public_len = st_public_len,
    .held_len = st_held_len,
    .public_buf = st_public_buf,
    .held_buf = st_held_buf,
    .hmr_save = st_hmr_save,
    .hmr_restore = st_hmr_restore,
    .output_status = st_output_status,
    .min_public_cap = st_min_public_cap,
};

const LpDevRuntimeApi *lp_dev_module_api(void) {
    return &STUB_API;
}
