/*
 * LpstIosDemoRoot — synthetic C-stubbed StyledRoot for Lakeport iOS tests and Simulator bringup.
 *
 *   NOT COMPILED LEAN. Implements the 3-symbol root ABI bound by packages/lakeport-web/host/lp2.h
 *   (initialize_LpstIosDemoRoot, lakeport_lp2_create, lakeport_lp2_step) to emit byte-exact Wire2
 *   Reply2 + Snapshot + RejectX + LPST v1 frames styled for Fixtures/ios-workspace-board.css:
 *     - Root .app with data-lp-url and data-lp-can-back router reflection
 *     - Topbar with brand, .route-pill, animated .live-badge (::before dot + @keyframes pulse-dot),
 *       and conditional .btn-back ("← Back") when can_back is true
 *     - Filter tabs (.nav-tabs / .tab-btn[data-active]) for "/" and "/filter/high"
 *     - Draggable cards with [data-flip-id="task-<id>"], [data-priority], [data-status], --badge,
 *       "Move →" (column cycle for FLIP layout motion) and "Details" (routed fixed drawer)
 *     - NAMED_SAVE_ACK = 1, NAMED_DRAG_DROP = 2, NAMED_NAVIGATE = 3, NAMED_BACK = 4
 *
 * Guarded by #ifndef LP2_EXTERNAL_ROOT so linking a compiled Lean root can omit this stub cleanly.
 */
#ifndef LP2_EXTERNAL_ROOT

#include <lean/lean.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define EPOCH_OWNER 42u
#define EPOCH_LIFETIME 1u
#define EPOCH_RELOAD 1u
#define MAX_NODES 8192u
#define MAX_TASKS 512u
#define MAX_HISTORY 32u

enum { KIND_UNDECODED = 1, KIND_REFUSED = 2, KIND_INSTALLED = 3 };
enum {
    T_CAPTURE = 0x2400,
    T_ACK = 0x2401,
    T_NAMED = 0x2404,
    T_DRAIN = 0x2405,
    T_INIT = 0x2407,
    T_REJECTX = 0x2500,
    T_HEADER = 0x2600,
    T_CREATE_TEXT = 0x2610,
    T_CREATE_BUTTON = 0x2611,
    T_CREATE_INPUT = 0x2612,
    T_CREATE_GROUP = 0x2613,
    T_REMOVE = 0x2614,
    T_PLACE = 0x2615,
    T_SET_TEXT = 0x2616,
    T_SET_INPUT_META = 0x2618,
    T_SET_VALUE = 0x2619,
    T_PRESENTED = 0x2620,
    T_SNAP_HEADER = 0x2700,
    T_SNAP_IMAGE = 0x2701
};
enum {
    TAG_DIV = 0,
    TAG_SPAN = 1,
    TAG_HEADER = 2,
    TAG_SECTION = 3,
    TAG_MAIN = 4,
    TAG_ASIDE = 5,
    TAG_NAV = 7,
    TAG_H1 = 8,
    TAG_H2 = 9,
    TAG_P = 11,
    TAG_BUTTON = 12,
    TAG_INPUT = 13
};
enum { OUT_NOCOMMIT = 0, OUT_COMMITTED = 1, OUT_PRESENTED = 2 };
enum { NOCOMMIT_DENIED = 0, NOCOMMIT_NO_HANDLER = 1, NOCOMMIT_OBSERVATION = 2 };
enum { PHASE_IDLE = 0, PHASE_AWAIT_ACK = 1 };
enum { RJ_TRANSPORT = 0, RJ_REFUSED = 1, RJ_CAPACITY = 9, RJ_REQUEST_DECODE = 10 };
enum {
    TR_EPOCH = 1,
    TR_SEQUENCE = 2,
    TR_BUSY = 8,
    TR_WRONG_PHASE = 10,
    TR_WRONG_ACK_PHASE = 11,
    TR_WRONG_ACK_GEN = 12,
    TR_WRONG_ACK_COMMIT = 13
};
enum { RF_ROUTE_WRONG_CODE = 3, RF_ROUTE_UNKNOWN = 4 };

/* -------------------------------------------------------------------------------------- buffers */
typedef struct {
    uint8_t *p;
    size_t n, cap;
} buf_t;

static void bput(buf_t *b, const void *src, size_t k) {
    if (b->n + k > b->cap) {
        size_t c = b->cap ? b->cap : 512u;
        uint8_t *q;
        while (c < b->n + k) c *= 2u;
        q = (uint8_t *)realloc(b->p, c);
        if (q == NULL) abort();
        b->p = q;
        b->cap = c;
    }
    if (k) memcpy(b->p + b->n, src, k);
    b->n += k;
}
static void bu8(buf_t *b, uint32_t v) {
    uint8_t x = (uint8_t)v;
    bput(b, &x, 1);
}
static void bu16(buf_t *b, uint32_t v) {
    uint8_t x[2];
    x[0] = (uint8_t)v;
    x[1] = (uint8_t)(v >> 8);
    bput(b, x, 2);
}
static void bu32(buf_t *b, uint32_t v) {
    uint8_t x[4];
    x[0] = (uint8_t)v;
    x[1] = (uint8_t)(v >> 8);
    x[2] = (uint8_t)(v >> 16);
    x[3] = (uint8_t)(v >> 24);
    bput(b, x, 4);
}
static void bset32(buf_t *b, size_t off, uint32_t v) {
    b->p[off] = (uint8_t)v;
    b->p[off + 1] = (uint8_t)(v >> 8);
    b->p[off + 2] = (uint8_t)(v >> 16);
    b->p[off + 3] = (uint8_t)(v >> 24);
}
static void bfree(buf_t *b) {
    free(b->p);
    memset(b, 0, sizeof(*b));
}
static uint32_t rd32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

typedef struct {
    buf_t b;
    uint32_t count;
} recs_t;

static void rec(recs_t *r, uint32_t tag, const uint32_t *nums, uint32_t nn, const char *const *texts, uint32_t nt) {
    uint32_t i;
    bu32(&r->b, tag);
    bu32(&r->b, nn);
    for (i = 0; i < nn; i++) bu32(&r->b, nums[i]);
    bu32(&r->b, nt);
    for (i = 0; i < nt; i++) {
        size_t len = strlen(texts[i]);
        bu32(&r->b, (uint32_t)len);
        bput(&r->b, texts[i], len);
    }
    r->count++;
}

static void rec_packed(recs_t *r, uint32_t tag, const uint32_t *head, uint32_t nh, const uint8_t *bytes, uint32_t len) {
    static const uint8_t zero[4] = {0, 0, 0, 0};
    uint32_t i;
    uint32_t words = (len + 3u) / 4u;
    bu32(&r->b, tag);
    bu32(&r->b, nh + 1u + words);
    for (i = 0; i < nh; i++) bu32(&r->b, head[i]);
    bu32(&r->b, len);
    bput(&r->b, bytes, len);
    bput(&r->b, zero, words * 4u - len);
    bu32(&r->b, 0);
    r->count++;
}

static void frame_of(buf_t *out, const recs_t *const *parts, int n) {
    uint32_t total = 0;
    int i;
    for (i = 0; i < n; i++) total += parts[i]->count;
    bu32(out, 0x5452504Cu); /* LPRT */
    bu32(out, 1u);
    bu32(out, 2u);
    bu32(out, total);
    for (i = 0; i < n; i++) bput(out, parts[i]->b.p, parts[i]->b.n);
}

static void rejectx(buf_t *out, uint32_t kind, uint32_t code, uint32_t a, uint32_t b) {
    recs_t r;
    const recs_t *parts[1];
    uint32_t n[6];
    n[0] = kind;
    n[1] = code;
    n[2] = a;
    n[3] = b;
    n[4] = 0;
    n[5] = 0;
    memset(&r, 0, sizeof(r));
    rec(&r, T_REJECTX, n, 6u, NULL, 0u);
    parts[0] = &r;
    frame_of(out, parts, 1);
    bfree(&r.b);
}

/* ------------------------------------------------------------------------------------ DataCodec */
static void nat_blob(buf_t *b, uint64_t v) {
    uint8_t m[8];
    uint32_t k = 0;
    while (v) {
        m[k++] = (uint8_t)(v & 0xffu);
        v >>= 8;
    }
    bu32(b, k);
    bput(b, m, k);
}

static void save_command(buf_t *b, uint32_t rev) {
    bu32(b, 0x5444504Cu); /* LPDT */
    bu32(b, 1u);
    bu32(b, 0u); /* module epoch 0 */
    bu8(b, 2u);  /* code nat */
    bu8(b, 3u);  /* term nat */
    nat_blob(b, rev);
}

typedef struct {
    const uint8_t *p;
    size_t n, off;
    int bad;
} cur_t;

static uint32_t cu8(cur_t *c) {
    if (c->off + 1 > c->n) {
        c->bad = 1;
        return 0;
    }
    return c->p[c->off++];
}
static uint32_t cu32(cur_t *c) {
    uint32_t v;
    if (c->off + 4 > c->n) {
        c->bad = 1;
        return 0;
    }
    v = rd32(c->p + c->off);
    c->off += 4;
    return v;
}
static uint64_t cnat(cur_t *c) {
    uint32_t len = cu32(c);
    uint32_t i;
    uint64_t v = 0;
    if (c->bad || len > 8u || c->off + len > c->n || (len && c->p[c->off + len - 1u] == 0)) {
        c->bad = 1;
        return 0;
    }
    for (i = len; i > 0; i--) v = (v << 8) | c->p[c->off + i - 1u];
    c->off += len;
    return v;
}

static int valid_utf8(const uint8_t *s, size_t n) {
    size_t i = 0;
    while (i < n) {
        uint8_t c = s[i];
        if (c < 0x80u) {
            i++;
        } else if ((c & 0xe0u) == 0xc0u) {
            if (i + 1 >= n || (s[i + 1] & 0xc0u) != 0x80u || c < 0xc2u) return 0;
            i += 2;
        } else if ((c & 0xf0u) == 0xe0u) {
            uint32_t cp;
            if (i + 2 >= n || (s[i + 1] & 0xc0u) != 0x80u || (s[i + 2] & 0xc0u) != 0x80u) return 0;
            cp = ((uint32_t)(c & 0x0fu) << 12) | ((uint32_t)(s[i + 1] & 0x3fu) << 6) | (uint32_t)(s[i + 2] & 0x3fu);
            if (cp < 0x800u || (cp >= 0xd800u && cp <= 0xdfffu)) return 0;
            i += 3;
        } else if ((c & 0xf8u) == 0xf0u) {
            uint32_t cp;
            if (i + 3 >= n || (s[i + 1] & 0xc0u) != 0x80u || (s[i + 2] & 0xc0u) != 0x80u || (s[i + 3] & 0xc0u) != 0x80u) return 0;
            cp = ((uint32_t)(c & 0x07u) << 18) | ((uint32_t)(s[i + 1] & 0x3fu) << 12) | ((uint32_t)(s[i + 2] & 0x3fu) << 6) | (uint32_t)(s[i + 3] & 0x3fu);
            if (cp < 0x10000u || cp > 0x10ffffu) return 0;
            i += 4;
        } else {
            return 0;
        }
    }
    return 1;
}

static int decode_nat_payload(const uint8_t *p, size_t n, uint64_t *out) {
    cur_t c = {p, n, 0, 0};
    if (cu32(&c) != 0x5444504Cu || cu32(&c) != 1u || cnat(&c) != 0 || c.bad) return 0;
    if (cu8(&c) != 2u || cu8(&c) != 3u) return 0;
    *out = cnat(&c);
    return !c.bad && c.off == n;
}

static int decode_pair_payload(const uint8_t *p, size_t n, uint64_t *a, uint64_t *b) {
    cur_t c = {p, n, 0, 0};
    if (cu32(&c) != 0x5444504Cu || cu32(&c) != 1u || cnat(&c) != 0 || c.bad) return 0;
    if (cu8(&c) != 6u || cu8(&c) != 2u || cu8(&c) != 2u) return 0; /* prod nat nat */
    if (cu8(&c) != 8u || cu8(&c) != 3u) return 0;                  /* pair (nat ...) */
    *a = cnat(&c);
    if (cu8(&c) != 3u) return 0;
    *b = cnat(&c);
    return !c.bad && c.off == n;
}

static int decode_string_payload(const uint8_t *p, size_t n, char *dst, size_t cap) {
    cur_t c = {p, n, 0, 0};
    uint32_t len;
    if (cu32(&c) != 0x5444504Cu || cu32(&c) != 1u || cnat(&c) != 0 || c.bad) return 0;
    if (cu8(&c) != 4u || cu8(&c) != 6u) return 0; /* (.string, .string s) */
    len = cu32(&c);
    if (c.bad || c.off + len != n || len >= cap) return 0;
    if (!valid_utf8(p + c.off, len)) return 0;
    memcpy(dst, p + c.off, len);
    dst[len] = '\0';
    return 1;
}

static int decode_unit_payload(const uint8_t *p, size_t n) {
    cur_t c = {p, n, 0, 0};
    if (cu32(&c) != 0x5444504Cu || cu32(&c) != 1u || cnat(&c) != 0 || c.bad) return 0;
    if (cu8(&c) != 0u || cu8(&c) != 0u) return 0; /* (.unit, .unit) */
    return !c.bad && c.off == n;
}

/* ------------------------------------------------------------------------------------ app state */
typedef struct {
    uint32_t id, card, title, row, meta, actions, move_btn, details;
    uint8_t column, priority, alive, pad;
    char text[96];
} task_t;

typedef struct {
    uint32_t next_id, gen, commit, released, next_seq;
    uint8_t phase, started, field_error, drawer_open;
    uint8_t base_route; /* 0 = "/", 1 = "/filter/high" */
    uint8_t history[MAX_HISTORY];
    uint32_t hist_len;
    uint32_t rev, saved_rev;
    uint32_t app, topbar, topbar_left, back_btn, brand, route_pill, topbar_right, live_badge, live_text;
    uint32_t summary_bar, summary, status;
    uint32_t nav_tabs, tab_all, tab_high;
    uint32_t composer, field, add, board, col[3], col_title[3];
    uint32_t backdrop, drawer, drawer_hdr, drawer_title, drawer_route, drawer_field, drawer_close, open_task;
    uint32_t pending_commit, pending_rev;
    uint8_t pending;
    char field_value[256];
    uint16_t nchild[MAX_NODES];
    task_t tasks[MAX_TASKS];
    uint32_t ntasks, next_task;
} state_t;

static state_t S;
static int g_initialized;
static const char *const PRIORITY[3] = {"low", "medium", "high"};
static const char *const STATUS[3] = {"todo", "doing", "done"};
static const char *const COLUMN_TITLE[3] = {"To Do", "In Progress", "Done"};

typedef struct {
    recs_t *ops;
    buf_t *lp;
    uint32_t lpcount;
} out_t;

static uint32_t new_id(void) { return S.next_id++; }

static void op1(out_t *o, uint32_t tag, uint32_t id) {
    uint32_t n[1];
    n[0] = id;
    rec(o->ops, tag, n, 1u, NULL, 0u);
}
static void op_text(out_t *o, uint32_t tag, uint32_t id, const char *v) {
    uint32_t n[1];
    const char *t[1];
    n[0] = id;
    t[0] = v;
    rec(o->ops, tag, n, 1u, t, 1u);
}
static void op_button(out_t *o, uint32_t id, int enabled, const char *label) {
    uint32_t n[2];
    const char *t[1];
    n[0] = id;
    n[1] = enabled ? 1u : 0u;
    t[0] = label;
    rec(o->ops, T_CREATE_BUTTON, n, 2u, t, 1u);
}
static void op_input(out_t *o, uint32_t id, const char *label, const char *err, const char *value) {
    uint32_t n[3];
    const char *t[3];
    n[0] = id;
    n[1] = 1u;
    n[2] = err ? 1u : 0u;
    t[0] = label;
    t[1] = err ? err : "";
    t[2] = value;
    rec(o->ops, T_CREATE_INPUT, n, 3u, t, 3u);
}
static void op_input_meta(out_t *o, uint32_t id, const char *label, const char *err) {
    uint32_t n[3];
    const char *t[2];
    n[0] = id;
    n[1] = 1u;
    n[2] = err ? 1u : 0u;
    t[0] = label;
    t[1] = err ? err : "";
    rec(o->ops, T_SET_INPUT_META, n, 3u, t, 2u);
}
static void op_place(out_t *o, uint32_t id, uint32_t parent) {
    uint32_t n[4];
    n[0] = id;
    n[1] = parent ? 1u : 0u;
    n[2] = parent;
    n[3] = parent ? S.nchild[parent] : 0u;
    rec(o->ops, T_PLACE, n, 4u, NULL, 0u);
    if (parent) S.nchild[parent]++;
}
static void op_place_at(out_t *o, uint32_t id, uint32_t parent, uint32_t index) {
    uint32_t n[4];
    n[0] = id;
    n[1] = 1u;
    n[2] = parent;
    n[3] = index;
    rec(o->ops, T_PLACE, n, 4u, NULL, 0u);
    S.nchild[parent]++;
}

static void lp_str(buf_t *b, const char *s) {
    size_t len = strlen(s);
    bu16(b, (uint32_t)len);
    bput(b, s, len);
}
static void lp_upsert(out_t *o, uint32_t id, uint32_t tag, uint32_t flags, uint32_t drag, uint32_t drop,
                      const char *cls, const char *placeholder, int nv, const char *const *vars,
                      int na, const char *const *attrs) {
    int i;
    bu8(o->lp, 1u);
    bu32(o->lp, id);
    bu8(o->lp, tag);
    bu8(o->lp, flags);
    bu16(o->lp, 0u);
    bu32(o->lp, drag);
    bu32(o->lp, drop);
    lp_str(o->lp, cls);
    lp_str(o->lp, placeholder);
    bu16(o->lp, (uint32_t)nv);
    for (i = 0; i < 2 * nv; i++) lp_str(o->lp, vars[i]);
    bu16(o->lp, (uint32_t)na);
    for (i = 0; i < 2 * na; i++) lp_str(o->lp, attrs[i]);
    o->lpcount++;
}
static void lp_remove(out_t *o, uint32_t id) {
    bu8(o->lp, 2u);
    bu32(o->lp, id);
    o->lpcount++;
}
static void lp_simple(out_t *o, uint32_t id, uint32_t tag, const char *cls) {
    lp_upsert(o, id, tag, 0u, 0u, 0u, cls, "", 0, NULL, 0, NULL);
}

static int can_go_back(void) {
    return S.drawer_open != 0 || S.hist_len > 0;
}

static void current_url(char *dst, size_t cap) {
    if (S.drawer_open && S.open_task != 0) {
        snprintf(dst, cap, "/task/%u", S.open_task);
    } else if (S.base_route == 1u) {
        snprintf(dst, cap, "/filter/high");
    } else {
        snprintf(dst, cap, "/");
    }
}

static void app_style(out_t *o) {
    char url[48];
    const char *attrs[4];
    current_url(url, sizeof(url));
    attrs[0] = "lp-url";
    attrs[1] = url;
    attrs[2] = "lp-can-back";
    attrs[3] = can_go_back() ? "true" : "false";
    lp_upsert(o, S.app, TAG_DIV, 0u, 0u, 0u, "app", "", 0, NULL, 2, attrs);
}

static void tab_styles(out_t *o) {
    const char *a_all[2];
    const char *a_high[2];
    a_all[0] = "active";
    a_all[1] = S.base_route == 0u ? "true" : "false";
    a_high[0] = "active";
    a_high[1] = S.base_route == 1u ? "true" : "false";
    lp_upsert(o, S.tab_all, TAG_BUTTON, 0u, 0u, 0u, "tab-btn", "", 0, NULL, 1, a_all);
    lp_upsert(o, S.tab_high, TAG_BUTTON, 0u, 0u, 0u, "tab-btn", "", 0, NULL, 1, a_high);
}

static void card_style(out_t *o, const task_t *t) {
    char flip[32];
    const char *attrs[6];
    const char *vars[2];
    const char *cls = (S.base_route == 1u && t->priority != 2u) ? "card hidden" : "card";
    snprintf(flip, sizeof(flip), "task-%u", t->id);
    attrs[0] = "flip-id";
    attrs[1] = flip;
    attrs[2] = "priority";
    attrs[3] = PRIORITY[t->priority];
    attrs[4] = "status";
    attrs[5] = STATUS[t->column];
    vars[0] = "--badge";
    vars[1] = "#dc2626";
    lp_upsert(o, t->card, TAG_DIV, 1u /* draggable */, t->id, 0u, cls, "", t->priority == 2u ? 1 : 0, vars, 3, attrs);
}

static void refresh_filter(out_t *o) {
    uint32_t i;
    tab_styles(o);
    for (i = 0; i < S.ntasks; i++) {
        if (S.tasks[i].alive) card_style(o, &S.tasks[i]);
    }
}

static void sync_route_ui(out_t *o) {
    char url[48];
    int back = can_go_back();
    current_url(url, sizeof(url));
    app_style(o);
    op_text(o, T_SET_TEXT, S.route_pill, url);
    if (back && S.back_btn == 0u) {
        S.back_btn = new_id();
        op_button(o, S.back_btn, 1, "\xe2\x86\x90 Back");
        op_place_at(o, S.back_btn, S.topbar_left, 0u);
        lp_simple(o, S.back_btn, TAG_BUTTON, "btn-back");
    } else if (!back && S.back_btn != 0u) {
        op1(o, T_REMOVE, S.back_btn);
        S.nchild[S.topbar_left]--;
        lp_remove(o, S.back_btn);
        S.back_btn = 0u;
    }
}

static void push_history(uint8_t r) {
    if (S.hist_len < MAX_HISTORY) {
        S.history[S.hist_len++] = r;
    }
}

static void summary_text(char *dst, size_t cap) {
    uint32_t c[3] = {0, 0, 0};
    uint32_t i;
    for (i = 0; i < S.ntasks; i++) {
        if (S.tasks[i].alive) c[S.tasks[i].column]++;
    }
    snprintf(dst, cap, "%u To Do \xc2\xb7 %u In Progress \xc2\xb7 %u Done", c[0], c[1], c[2]);
}

static const char *status_text(void) {
    return S.rev > S.saved_rev ? "Saving changes\xe2\x80\xa6" : "All changes saved";
}

static void emit_card(out_t *o, task_t *t) {
    char meta[64];
    t->card = new_id();
    t->title = new_id();
    t->row = new_id();
    t->meta = new_id();
    t->actions = new_id();
    t->move_btn = new_id();
    t->details = new_id();

    op1(o, T_CREATE_GROUP, t->card);
    op_place(o, t->card, S.col[t->column]);
    card_style(o, t);

    op_text(o, T_CREATE_TEXT, t->title, t->text);
    op_place(o, t->title, t->card);
    lp_simple(o, t->title, TAG_P, "card-title");

    op1(o, T_CREATE_GROUP, t->row);
    op_place(o, t->row, t->card);
    lp_simple(o, t->row, TAG_DIV, "card-row");

    snprintf(meta, sizeof(meta), "%s priority", t->priority == 2u ? "High" : t->priority == 1u ? "Medium" : "Low");
    op_text(o, T_CREATE_TEXT, t->meta, meta);
    op_place(o, t->meta, t->row);
    lp_simple(o, t->meta, TAG_SPAN, "card-meta");

    op1(o, T_CREATE_GROUP, t->actions);
    op_place(o, t->actions, t->row);
    lp_simple(o, t->actions, TAG_DIV, "card-actions");

    op_button(o, t->move_btn, 1, "Move \xe2\x86\x92");
    op_place(o, t->move_btn, t->actions);
    lp_simple(o, t->move_btn, TAG_BUTTON, "btn btn-ghost");

    op_button(o, t->details, 1, "Details");
    op_place(o, t->details, t->actions);
    lp_simple(o, t->details, TAG_BUTTON, "btn btn-ghost");
}

static task_t *add_task(const char *title, uint8_t column, uint8_t priority) {
    task_t *t;
    if (S.ntasks >= MAX_TASKS) return NULL;
    t = &S.tasks[S.ntasks++];
    memset(t, 0, sizeof(*t));
    t->id = S.next_task++;
    t->column = column;
    t->priority = priority;
    t->alive = 1u;
    snprintf(t->text, sizeof(t->text), "%s", title);
    return t;
}

static void build_initial(out_t *o) {
    char sum[96];
    char url[48];
    const char *ph = "Add a new task\xe2\x80\xa6";
    int c;
    uint32_t i;

    current_url(url, sizeof(url));

    S.app = new_id();
    op1(o, T_CREATE_GROUP, S.app);
    op_place(o, S.app, 0u);
    app_style(o);

    S.topbar = new_id();
    op1(o, T_CREATE_GROUP, S.topbar);
    op_place(o, S.topbar, S.app);
    lp_simple(o, S.topbar, TAG_HEADER, "topbar");

    S.topbar_left = new_id();
    op1(o, T_CREATE_GROUP, S.topbar_left);
    op_place(o, S.topbar_left, S.topbar);
    lp_simple(o, S.topbar_left, TAG_DIV, "topbar-row");

    S.brand = new_id();
    op_text(o, T_CREATE_TEXT, S.brand, "Workspace Board");
    op_place(o, S.brand, S.topbar_left);
    lp_simple(o, S.brand, TAG_H1, "brand");

    S.route_pill = new_id();
    op_text(o, T_CREATE_TEXT, S.route_pill, url);
    op_place(o, S.route_pill, S.topbar_left);
    lp_simple(o, S.route_pill, TAG_SPAN, "route-pill");

    S.topbar_right = new_id();
    op1(o, T_CREATE_GROUP, S.topbar_right);
    op_place(o, S.topbar_right, S.topbar);
    lp_simple(o, S.topbar_right, TAG_DIV, "topbar-row");

    S.live_badge = new_id();
    op1(o, T_CREATE_GROUP, S.live_badge);
    op_place(o, S.live_badge, S.topbar_right);
    lp_simple(o, S.live_badge, TAG_DIV, "live-badge");

    S.live_text = new_id();
    op_text(o, T_CREATE_TEXT, S.live_text, "Sync Live");
    op_place(o, S.live_text, S.live_badge);
    lp_simple(o, S.live_text, TAG_SPAN, "");

    S.summary_bar = new_id();
    op1(o, T_CREATE_GROUP, S.summary_bar);
    op_place(o, S.summary_bar, S.app);
    lp_simple(o, S.summary_bar, TAG_DIV, "summary-bar");

    S.summary = new_id();
    summary_text(sum, sizeof(sum));
    op_text(o, T_CREATE_TEXT, S.summary, sum);
    op_place(o, S.summary, S.summary_bar);
    lp_simple(o, S.summary, TAG_SPAN, "summary");

    S.status = new_id();
    op_text(o, T_CREATE_TEXT, S.status, status_text());
    op_place(o, S.status, S.summary_bar);
    lp_simple(o, S.status, TAG_SPAN, "summary muted");

    S.nav_tabs = new_id();
    op1(o, T_CREATE_GROUP, S.nav_tabs);
    op_place(o, S.nav_tabs, S.app);
    lp_simple(o, S.nav_tabs, TAG_NAV, "nav-tabs");

    S.tab_all = new_id();
    op_button(o, S.tab_all, 1, "All Tasks");
    op_place(o, S.tab_all, S.nav_tabs);

    S.tab_high = new_id();
    op_button(o, S.tab_high, 1, "High Priority");
    op_place(o, S.tab_high, S.nav_tabs);
    tab_styles(o);

    S.composer = new_id();
    op1(o, T_CREATE_GROUP, S.composer);
    op_place(o, S.composer, S.app);
    lp_simple(o, S.composer, TAG_SECTION, "composer");

    S.field = new_id();
    op_input(o, S.field, "New task title", NULL, "");
    op_place(o, S.field, S.composer);
    lp_upsert(o, S.field, TAG_INPUT, 0u, 0u, 0u, "field", ph, 0, NULL, 0, NULL);

    S.add = new_id();
    op_button(o, S.add, 1, "Add Task");
    op_place(o, S.add, S.composer);
    lp_simple(o, S.add, TAG_BUTTON, "btn");

    S.board = new_id();
    op1(o, T_CREATE_GROUP, S.board);
    op_place(o, S.board, S.app);
    lp_simple(o, S.board, TAG_MAIN, "board");

    for (c = 0; c < 3; c++) {
        S.col[c] = new_id();
        op1(o, T_CREATE_GROUP, S.col[c]);
        op_place(o, S.col[c], S.board);
        lp_upsert(o, S.col[c], TAG_SECTION, 2u /* dropTarget */, 0u, (uint32_t)c + 1u, "column", "", 0, NULL, 0, NULL);
        S.col_title[c] = new_id();
        op_text(o, T_CREATE_TEXT, S.col_title[c], COLUMN_TITLE[c]);
        op_place(o, S.col_title[c], S.col[c]);
        lp_simple(o, S.col_title[c], TAG_H2, "column-title");
    }

    for (i = 0; i < S.ntasks; i++) emit_card(o, &S.tasks[i]);
}

static void refresh_summary(out_t *o) {
    char sum[96];
    summary_text(sum, sizeof(sum));
    op_text(o, T_SET_TEXT, S.summary, sum);
    op_text(o, T_SET_TEXT, S.status, status_text());
}

static task_t *task_by_id(uint64_t id) {
    uint32_t i;
    for (i = 0; i < S.ntasks; i++) {
        if (S.tasks[i].alive && S.tasks[i].id == id) return &S.tasks[i];
    }
    return NULL;
}
static task_t *task_by_details(uint32_t node) {
    uint32_t i;
    for (i = 0; i < S.ntasks; i++) {
        if (S.tasks[i].alive && S.tasks[i].details == node) return &S.tasks[i];
    }
    return NULL;
}
static task_t *task_by_move(uint32_t node) {
    uint32_t i;
    for (i = 0; i < S.ntasks; i++) {
        if (S.tasks[i].alive && S.tasks[i].move_btn == node) return &S.tasks[i];
    }
    return NULL;
}

static void open_drawer(out_t *o, task_t *t) {
    char rtext[48];
    snprintf(rtext, sizeof(rtext), "/task/%u", t->id);

    S.backdrop = new_id();
    op1(o, T_CREATE_GROUP, S.backdrop);
    op_place(o, S.backdrop, S.app);
    lp_simple(o, S.backdrop, TAG_DIV, "backdrop");

    S.drawer = new_id();
    op1(o, T_CREATE_GROUP, S.drawer);
    op_place(o, S.drawer, S.app);
    lp_simple(o, S.drawer, TAG_ASIDE, "drawer");

    S.drawer_hdr = new_id();
    op1(o, T_CREATE_GROUP, S.drawer_hdr);
    op_place(o, S.drawer_hdr, S.drawer);
    lp_simple(o, S.drawer_hdr, TAG_DIV, "drawer-header");

    S.drawer_title = new_id();
    op_text(o, T_CREATE_TEXT, S.drawer_title, "Task details");
    op_place(o, S.drawer_title, S.drawer_hdr);
    lp_simple(o, S.drawer_title, TAG_H2, "drawer-title");

    S.drawer_route = new_id();
    op_text(o, T_CREATE_TEXT, S.drawer_route, rtext);
    op_place(o, S.drawer_route, S.drawer_hdr);
    lp_simple(o, S.drawer_route, TAG_SPAN, "drawer-route");

    S.drawer_field = new_id();
    op_input(o, S.drawer_field, "Task title", NULL, t->text);
    op_place(o, S.drawer_field, S.drawer);
    lp_upsert(o, S.drawer_field, TAG_INPUT, 0u, 0u, 0u, "field", "Task title", 0, NULL, 0, NULL);

    S.drawer_close = new_id();
    op_button(o, S.drawer_close, 1, "Close");
    op_place(o, S.drawer_close, S.drawer);
    lp_simple(o, S.drawer_close, TAG_BUTTON, "btn");

    S.drawer_open = 1u;
    S.open_task = t->id;
}

static void close_drawer(out_t *o) {
    op1(o, T_REMOVE, S.backdrop);
    op1(o, T_REMOVE, S.drawer);
    S.nchild[S.app] = (uint16_t)(S.nchild[S.app] - 2u);
    lp_remove(o, S.backdrop);
    lp_remove(o, S.drawer);
    lp_remove(o, S.drawer_hdr);
    lp_remove(o, S.drawer_title);
    lp_remove(o, S.drawer_route);
    lp_remove(o, S.drawer_field);
    lp_remove(o, S.drawer_close);
    S.drawer_open = 0u;
    S.open_task = 0u;
}

static int parse_task_route(const char *path, uint64_t *id_out) {
    const char *s;
    uint64_t v = 0;
    if (strncmp(path, "/task/", 6) != 0) return 0;
    s = path + 6;
    if (*s == '\0') return 0;
    while (*s != '\0') {
        if (*s < '0' || *s > '9') return 0;
        v = v * 10u + (uint64_t)(*s - '0');
        if (v > 0xffffffffull) return 0;
        s++;
    }
    if (v == 0) return 0;
    *id_out = v;
    return 1;
}

static void normalize_url(const char *raw, char *out, size_t cap) {
    size_t i = 0;
    if (raw[0] != '/') {
        out[i++] = '/';
    }
    while (*raw != '\0' && *raw != '?' && *raw != '#' && i + 1 < cap) {
        out[i++] = *raw++;
    }
    while (i > 1 && out[i - 1] == '/') i--;
    out[i] = '\0';
}

typedef struct {
    uint32_t outcome, reason;
    int commit;
    int save;
    int presented;
} result_t;

static void apply_navigate(out_t *o, const char *raw_url, result_t *res) {
    char path[256];
    uint64_t tid = 0;
    normalize_url(raw_url, path, sizeof(path));

    if (strcmp(path, "/") == 0 || strcmp(path, "/board") == 0) {
        int changed = 0;
        if (S.drawer_open) {
            close_drawer(o);
            changed = 1;
        }
        if (S.base_route != 0u || S.hist_len != 0u) {
            uint8_t prev = S.base_route;
            S.base_route = 0u;
            S.hist_len = 0u;
            if (prev != 0u) refresh_filter(o);
            changed = 1;
        }
        if (changed) {
            sync_route_ui(o);
            res->outcome = OUT_COMMITTED;
            res->commit = 1;
        } else {
            res->outcome = OUT_NOCOMMIT;
            res->reason = NOCOMMIT_OBSERVATION;
        }
    } else if (strcmp(path, "/filter/high") == 0) {
        int changed = 0;
        if (S.drawer_open) {
            close_drawer(o);
            changed = 1;
        }
        if (S.base_route != 1u) {
            push_history(S.base_route);
            S.base_route = 1u;
            refresh_filter(o);
            changed = 1;
        }
        if (changed) {
            sync_route_ui(o);
            res->outcome = OUT_COMMITTED;
            res->commit = 1;
        } else {
            res->outcome = OUT_NOCOMMIT;
            res->reason = NOCOMMIT_OBSERVATION;
        }
    } else if (parse_task_route(path, &tid)) {
        task_t *t = task_by_id(tid);
        if (t == NULL) {
            res->outcome = OUT_NOCOMMIT;
            res->reason = NOCOMMIT_DENIED;
        } else if (S.drawer_open && S.open_task == t->id) {
            res->outcome = OUT_NOCOMMIT;
            res->reason = NOCOMMIT_OBSERVATION;
        } else {
            if (S.drawer_open) close_drawer(o);
            open_drawer(o, t);
            sync_route_ui(o);
            res->outcome = OUT_COMMITTED;
            res->commit = 1;
        }
    } else {
        res->outcome = OUT_NOCOMMIT;
        res->reason = NOCOMMIT_NO_HANDLER;
    }
}

static void apply_back(out_t *o, result_t *res) {
    if (S.drawer_open) {
        close_drawer(o);
        sync_route_ui(o);
        res->outcome = OUT_COMMITTED;
        res->commit = 1;
    } else if (S.hist_len > 0u) {
        uint8_t prev = S.base_route;
        S.base_route = S.history[--S.hist_len];
        if (S.base_route != prev) refresh_filter(o);
        sync_route_ui(o);
        res->outcome = OUT_COMMITTED;
        res->commit = 1;
    } else {
        res->outcome = OUT_NOCOMMIT;
        res->reason = NOCOMMIT_OBSERVATION;
    }
}

/* ----------------------------------------------------------------------------------- requests */
typedef struct {
    uint32_t tag, nn, nt;
    const uint8_t *nums;
    const uint8_t *text;
    uint32_t textlen;
} req_t;

static uint32_t rn(const req_t *r, uint32_t i) { return rd32(r->nums + 4u * i); }

static int parse_req(const uint8_t *p, size_t n, req_t *r) {
    size_t off = 16u;
    uint32_t t;
    memset(r, 0, sizeof(*r));
    if (n < 16u || rd32(p) != 0x5452504Cu || rd32(p + 4) != 1u || rd32(p + 8) != 2u || rd32(p + 12) != 1u) return 0;
    if (n - off < 8u) return 0;
    r->tag = rd32(p + off);
    r->nn = rd32(p + off + 4);
    off += 8u;
    if (r->nn > (n - off) / 4u) return 0;
    r->nums = p + off;
    off += 4u * (size_t)r->nn;
    if (n - off < 4u) return 0;
    r->nt = rd32(p + off);
    off += 4u;
    for (t = 0; t < r->nt; t++) {
        uint32_t len;
        if (n - off < 4u) return 0;
        len = rd32(p + off);
        off += 4u;
        if (len > n - off) return 0;
        if (t == 0u) {
            r->text = p + off;
            r->textlen = len;
        }
        off += len;
    }
    return off == n && r->nn >= 5u && rn(r, 4u) == 0u;
}

static uint32_t handle(const uint8_t *p, size_t n, uint32_t pubCap, uint32_t heldCap, buf_t *pub, buf_t *held) {
    req_t r;
    recs_t ops, hdr, pres, snap;
    buf_t lp, frame;
    out_t o;
    result_t res;
    state_t saved;
    uint32_t seq;
    const recs_t *parts[3];

    memset(&ops, 0, sizeof(ops));
    memset(&hdr, 0, sizeof(hdr));
    memset(&pres, 0, sizeof(pres));
    memset(&snap, 0, sizeof(snap));
    memset(&lp, 0, sizeof(lp));
    memset(&frame, 0, sizeof(frame));
    memset(&res, 0, sizeof(res));

    if (!parse_req(p, n, &r)) {
        rejectx(pub, RJ_REQUEST_DECODE, 8u /* invalidRecord */, 0u, 0u);
        return KIND_UNDECODED;
    }
    if (rn(&r, 0u) != EPOCH_OWNER || rn(&r, 1u) != EPOCH_LIFETIME || rn(&r, 2u) != EPOCH_RELOAD) {
        rejectx(pub, RJ_TRANSPORT, TR_EPOCH, 0u, 0u);
        return KIND_REFUSED;
    }
    seq = rn(&r, 3u);
    if (seq != S.next_seq) {
        rejectx(pub, RJ_TRANSPORT, TR_SEQUENCE, 0u, 0u);
        return KIND_REFUSED;
    }

    memcpy(&saved, &S, sizeof(S));
    o.ops = &ops;
    o.lp = &lp;
    o.lpcount = 0u;
    bu32(&lp, 0u); /* patchCount placeholder */

    if (r.tag == T_INIT && r.nn == 5u) {
        if (S.started) goto wrong_phase;
        S.started = 1u;
        build_initial(&o);
        res.outcome = OUT_COMMITTED;
        res.commit = 1;
    } else if (!S.started) {
        goto wrong_phase;
    } else if (r.tag == T_ACK && r.nn == 7u) {
        if (S.phase != PHASE_AWAIT_ACK) {
            memcpy(&S, &saved, sizeof(S));
            bfree(&lp);
            rejectx(pub, RJ_TRANSPORT, TR_WRONG_ACK_PHASE, 0u, 0u);
            return KIND_REFUSED;
        }
        if (rn(&r, 5u) != S.gen) {
            memcpy(&S, &saved, sizeof(S));
            bfree(&lp);
            rejectx(pub, RJ_TRANSPORT, TR_WRONG_ACK_GEN, 0u, 0u);
            return KIND_REFUSED;
        }
        if (rn(&r, 6u) != S.commit) {
            memcpy(&S, &saved, sizeof(S));
            bfree(&lp);
            rejectx(pub, RJ_TRANSPORT, TR_WRONG_ACK_COMMIT, 0u, 0u);
            return KIND_REFUSED;
        }
        S.phase = PHASE_IDLE;
        S.released = S.commit;
        res.outcome = OUT_PRESENTED;
        res.presented = S.pending;
    } else if (S.phase != PHASE_IDLE) {
        memcpy(&S, &saved, sizeof(S));
        bfree(&lp);
        rejectx(pub, RJ_TRANSPORT, TR_BUSY, 0u, 0u);
        return KIND_REFUSED;
    } else if (r.tag == T_CAPTURE && r.nn == 10u && r.nt == 1u) {
        uint32_t serial = rn(&r, 6u);
        uint32_t kind = rn(&r, 7u);
        task_t *t;
        res.outcome = OUT_COMMITTED;
        res.commit = 1;
        if (kind == 0u && serial == S.add) {
            if (S.field_value[0] == '\0') {
                if (!S.field_error) {
                    S.field_error = 1u;
                    op_input_meta(&o, S.field, "New task title", "Please enter a task title");
                }
            } else if ((t = add_task(S.field_value, 0u, S.base_route == 1u ? 2u : 1u)) != NULL) {
                emit_card(&o, t);
                S.field_value[0] = '\0';
                op_text(&o, T_SET_VALUE, S.field, "");
                S.rev++;
                res.save = 1;
                refresh_summary(&o);
            }
        } else if (kind == 0u && S.back_btn != 0u && serial == S.back_btn) {
            res.commit = 0;
            apply_back(&o, &res);
        } else if (kind == 0u && serial == S.tab_all) {
            res.commit = 0;
            apply_navigate(&o, "/", &res);
        } else if (kind == 0u && serial == S.tab_high) {
            res.commit = 0;
            apply_navigate(&o, "/filter/high", &res);
        } else if (kind == 0u && S.drawer_open && serial == S.drawer_close) {
            close_drawer(&o);
            sync_route_ui(&o);
        } else if (kind == 0u && (t = task_by_details(serial)) != NULL) {
            if (S.drawer_open) close_drawer(&o);
            open_drawer(&o, t);
            sync_route_ui(&o);
        } else if (kind == 0u && (t = task_by_move(serial)) != NULL) {
            S.nchild[S.col[t->column]]--;
            t->column = (uint8_t)((t->column + 1u) % 3u);
            op_place(&o, t->card, S.col[t->column]);
            card_style(&o, t);
            S.rev++;
            res.save = 1;
            refresh_summary(&o);
        } else if (kind == 1u && serial == S.field) {
            size_t len = r.textlen < sizeof(S.field_value) - 1u ? r.textlen : sizeof(S.field_value) - 1u;
            memcpy(S.field_value, r.text, len);
            S.field_value[len] = '\0';
            if (S.field_error && len > 0u) {
                S.field_error = 0u;
                op_input_meta(&o, S.field, "New task title", NULL);
            }
        } else if (kind == 1u && S.drawer_open && serial == S.drawer_field && (t = task_by_id(S.open_task)) != NULL) {
            size_t len = r.textlen < sizeof(t->text) - 1u ? r.textlen : sizeof(t->text) - 1u;
            memcpy(t->text, r.text, len);
            t->text[len] = '\0';
            op_text(&o, T_SET_TEXT, t->title, t->text);
            S.rev++;
            res.save = 1;
            op_text(&o, T_SET_TEXT, S.status, status_text());
        } else {
            res.outcome = OUT_NOCOMMIT;
            res.reason = NOCOMMIT_NO_HANDLER;
            res.commit = 0;
        }
    } else if (r.tag == T_NAMED && r.nn >= 7u) {
        uint32_t id = rn(&r, 5u);
        uint32_t len = rn(&r, 6u);
        const uint8_t *bytes = r.nums + 4u * 7u;
        uint64_t a = 0, b = 0;
        uint32_t pad;
        if ((uint64_t)(len + 3u) / 4u != (uint64_t)(r.nn - 7u)) goto wrong_code;
        for (pad = len; pad < (r.nn - 7u) * 4u; pad++) {
            if (bytes[pad] != 0u) goto wrong_code;
        }
        if (id == 1u) {
            if (!decode_nat_payload(bytes, len, &a) || a > S.rev) goto wrong_code;
            res.outcome = OUT_COMMITTED;
            res.commit = 1;
            if (a > S.saved_rev) S.saved_rev = (uint32_t)a;
            op_text(&o, T_SET_TEXT, S.status, status_text());
        } else if (id == 2u) {
            task_t *t;
            if (!decode_pair_payload(bytes, len, &a, &b) || b < 1u || b > 3u || (t = task_by_id(a)) == NULL) goto wrong_code;
            if (t->column == (uint8_t)(b - 1u)) {
                res.outcome = OUT_NOCOMMIT;
                res.reason = NOCOMMIT_OBSERVATION;
            } else {
                S.nchild[S.col[t->column]]--;
                t->column = (uint8_t)(b - 1u);
                op_place(&o, t->card, S.col[t->column]);
                card_style(&o, t);
                S.rev++;
                res.save = 1;
                refresh_summary(&o);
                res.outcome = OUT_COMMITTED;
                res.commit = 1;
            }
        } else if (id == 3u) {
            char url_buf[256];
            if (!decode_string_payload(bytes, len, url_buf, sizeof(url_buf))) goto wrong_code;
            apply_navigate(&o, url_buf, &res);
        } else if (id == 4u) {
            if (!decode_unit_payload(bytes, len)) goto wrong_code;
            apply_back(&o, &res);
        } else {
            memcpy(&S, &saved, sizeof(S));
            bfree(&lp);
            rejectx(pub, RJ_REFUSED, RF_ROUTE_UNKNOWN, 0u, 0u);
            return KIND_REFUSED;
        }
    } else {
        goto wrong_phase;
    }

    if (res.commit) {
        S.gen++;
        S.commit++;
        S.phase = PHASE_AWAIT_ACK;
    }
    S.next_seq = seq + 1u;
    {
        uint32_t held_present = 0u, held_commit = 0u;
        buf_t cmd;
        memset(&cmd, 0, sizeof(cmd));
        if (res.save) {
            save_command(&cmd, S.rev);
            held_present = 1u;
            held_commit = S.commit;
            S.pending = 1u;
            S.pending_commit = S.commit;
            S.pending_rev = S.rev;
            {
                uint32_t sh[9];
                const recs_t *sp[1];
                sh[0] = EPOCH_OWNER;
                sh[1] = EPOCH_LIFETIME;
                sh[2] = EPOCH_RELOAD;
                sh[3] = seq;
                sh[4] = S.gen;
                sh[5] = S.commit;
                sh[6] = S.commit;
                sh[7] = 1u;
                sh[8] = (uint32_t)cmd.n;
                rec(&snap, T_SNAP_HEADER, sh, 9u, NULL, 0u);
                rec_packed(&snap, T_SNAP_IMAGE, NULL, 0u, cmd.p, (uint32_t)cmd.n);
                sp[0] = &snap;
                frame_of(held, sp, 1);
            }
        }
        if (res.presented) {
            buf_t img;
            uint32_t ph[2];
            memset(&img, 0, sizeof(img));
            ph[0] = S.pending_commit;
            ph[1] = 0u;
            save_command(&img, S.pending_rev);
            rec_packed(&pres, T_PRESENTED, ph, 2u, img.p, (uint32_t)img.n);
            bfree(&img);
            S.pending = 0u;
        }
        {
            uint32_t h[18];
            h[0] = res.outcome;
            h[1] = res.reason;
            h[2] = EPOCH_OWNER;
            h[3] = EPOCH_LIFETIME;
            h[4] = EPOCH_RELOAD;
            h[5] = S.gen;
            h[6] = S.commit;
            h[7] = S.next_seq;
            h[8] = S.phase;
            h[9] = S.released;
            h[10] = held_present;
            h[11] = held_commit;
            h[12] = held_present ? 1u : 0u;
            h[13] = 0u;
            h[14] = 0u;
            h[15] = 0u;
            h[16] = 1u;
            h[17] = 0u;
            rec(&hdr, T_HEADER, h, 18u, NULL, 0u);
        }
        bfree(&cmd);
    }

    parts[0] = &hdr;
    parts[1] = &ops;
    parts[2] = &pres;
    frame_of(&frame, parts, 3);
    bset32(&lp, 0u, o.lpcount);
    if (frame.n + lp.n + 16u > pubCap || held->n > heldCap) {
        uint32_t need_pub = (uint32_t)(frame.n + lp.n + 16u);
        uint32_t need_held = (uint32_t)held->n;
        memcpy(&S, &saved, sizeof(S));
        bfree(held);
        rejectx(pub, RJ_CAPACITY, 0u, need_pub, need_held);
        bfree(&frame);
        bfree(&lp);
        bfree(&ops.b);
        bfree(&hdr.b);
        bfree(&pres.b);
        bfree(&snap.b);
        return KIND_REFUSED;
    }

    bput(pub, frame.p, frame.n);
    bput(pub, lp.p, lp.n);
    bu32(pub, (uint32_t)frame.n);
    bu32(pub, (uint32_t)lp.n);
    bu32(pub, 1u);
    bu32(pub, 0x5453504Cu); /* LPST */

    bfree(&frame);
    bfree(&lp);
    bfree(&ops.b);
    bfree(&hdr.b);
    bfree(&pres.b);
    bfree(&snap.b);
    return KIND_INSTALLED;

wrong_code:
    memcpy(&S, &saved, sizeof(S));
    bfree(&lp);
    bfree(&ops.b);
    rejectx(pub, RJ_REFUSED, RF_ROUTE_WRONG_CODE, 0u, 0u);
    return KIND_REFUSED;

wrong_phase:
    memcpy(&S, &saved, sizeof(S));
    bfree(&lp);
    bfree(&ops.b);
    rejectx(pub, RJ_TRANSPORT, TR_WRONG_PHASE, 0u, 0u);
    return KIND_REFUSED;
}

/* ------------------------------------------------------------------------------------- root ABI */
static lean_object *mk_bytes(const buf_t *b) {
    lean_object *a = lean_alloc_sarray(1u, b->n, b->n);
    if (b->n) memcpy(lean_sarray_cptr(a), b->p, b->n);
    return a;
}

lean_object *initialize_LpstIosDemoRoot(uint8_t builtin);
lean_object *lakeport_lp2_create(lean_object *unit);
lean_object *lakeport_lp2_step(lean_object *ctx, lean_object *req, uint32_t publicCap, uint32_t heldCap);

lean_object *initialize_LpstIosDemoRoot(uint8_t builtin) {
    (void)builtin;
    g_initialized = 1;
    return lean_io_result_mk_ok(lean_box(0));
}

lean_object *lakeport_lp2_create(lean_object *unit) {
    lean_object *ctx, *ok;
    (void)unit;
    memset(&S, 0, sizeof(S));
    S.next_id = 1u;
    S.next_task = 101u;
    add_task("Prepare customer demo", 0u, 2u);
    add_task("Book dentist", 0u, 0u);
    add_task("Water plants", 0u, 1u);
    add_task("Write release notes", 1u, 1u);
    add_task("Fix login bug", 1u, 2u);
    add_task("Plan sprint", 2u, 0u);
    add_task("Update docs", 2u, 0u);
    ctx = lean_alloc_ctor(0u, 0u, sizeof(uint64_t));
    lean_ctor_set_uint64(ctx, 0u, (uint64_t)0x4c505354494f5331ull);
    ok = lean_alloc_ctor(1u, 1u, 0u); /* Except.ok ctx */
    lean_ctor_set(ok, 0u, ctx);
    return ok;
}

lean_object *lakeport_lp2_step(lean_object *ctx, lean_object *req, uint32_t publicCap, uint32_t heldCap) {
    buf_t pub, held;
    uint32_t kind;
    lean_object *st;
    memset(&pub, 0, sizeof(pub));
    memset(&held, 0, sizeof(held));
    kind = handle(lean_sarray_cptr(req), lean_sarray_size(req), publicCap, heldCap, &pub, &held);
    lean_dec(req);
    st = lean_alloc_ctor(0u, 3u, 1u);
    lean_ctor_set(st, 0u, ctx);
    lean_ctor_set(st, 1u, mk_bytes(&pub));
    lean_ctor_set(st, 2u, mk_bytes(&held));
    lean_ctor_set_uint8(st, (unsigned)(sizeof(void *) * 3u), (uint8_t)kind);
    bfree(&pub);
    bfree(&held);
    return st;
}

#else
typedef int lp2_ios_demo_root_omitted_t;
#endif /* !LP2_EXTERNAL_ROOT */
