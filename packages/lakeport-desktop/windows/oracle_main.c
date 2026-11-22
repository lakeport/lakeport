/*
 * Lakeport Desktop (Windows) — headless CSS layout oracle (engine "windows-directwrite")
 *
 *   windows_layout_oracle.exe --cases cases.json --fonts <dir> --out oracle-windows.json
 *                             [--lpcss-dir <dir>] [--only <caseId>] [--fonts-report <file>] [--boxes]
 *
 * For every case in cases.json (lakeport-css-conformance-suite/1) the oracle:
 *   1. loads the case's PRECOMPILED .lpcss (no CSS text is parsed at runtime, exactly like the real
 *      desktop host): the case's "lpcssPath" if present, else <lpcss-dir>/<caseId>.lpcss. The .lpcss
 *      files are produced on Linux by the repo's Lean compiler (`lakeport compile-lpcss`) from the
 *      case's cssFile (see build_windows_oracle.sh + lpcss-manifest.json). A missing/unparseable
 *      .lpcss is reported as an explicit per-case "error" with no nodes (never a fallback);
 *   2. builds an LpViewMirror through the public wire API (lp_mirror_apply_op CREATE_xxx + PLACE and
 *      canonical typed element records carrying tag kind, classes, attrs, inline custom props);
 *   3. builds an owning shared C frame with DirectWrite callbacks at the
 *      case viewport with :hover/:focus/:active from the case tree;
 *   4. emits {"engine","results":{caseId:{"nodes":{id:{x,y,width,height,display,...}}}}} using the
 *      same field names and number formatting as the Apple/Android oracle files.
 *
 * With -DLP_ORACLE_LINUX_BASELINE this same file builds on Linux against
 * linux/layout_native.{h,c} (PangoCairo) as a *diagnostic* baseline (engine "linux-pango-diagnostic").
 */
#if !defined(_WIN32) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif
#ifdef LP_ORACLE_LINUX_BASELINE
#include "layout_native.h"
#define LP_ORACLE_ENGINE "linux-pango-diagnostic"
#else
#include "layout_win.h"
#include "text_dwrite.h"
#define LP_ORACLE_ENGINE "windows-directwrite"
#endif

#include "oracle/json_mini.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(_MSC_VER)
#define strdup _strdup
#endif

/* ---- output buffer --------------------------------------------------------------------------- */

typedef struct {
    char  *d;
    size_t len;
    size_t cap;
} SBuf;

static void sb_putn(SBuf *b, const char *s, size_t n) {
    if (b->len + n + 1 > b->cap) {
        size_t nc = b->cap ? b->cap : 65536;
        while (b->len + n + 1 > nc) nc *= 2;
        char *nd = (char *)realloc(b->d, nc);
        if (!nd) { fprintf(stderr, "oom\n"); exit(2); }
        b->d = nd;
        b->cap = nc;
    }
    memcpy(b->d + b->len, s, n);
    b->len += n;
    b->d[b->len] = '\0';
}
static void sb_puts(SBuf *b, const char *s) { sb_putn(b, s, strlen(s)); }
static void sb_indent(SBuf *b, int n) { for (int i = 0; i < n; i++) sb_putn(b, " ", 1); }

static void sb_json_str(SBuf *b, const char *s) {
    sb_putn(b, "\"", 1);
    for (const unsigned char *p = (const unsigned char *)(s ? s : ""); *p; p++) {
        char tmp[8];
        switch (*p) {
            case '"': sb_puts(b, "\\\""); break;
            case '\\': sb_puts(b, "\\\\"); break;
            case '\n': sb_puts(b, "\\n"); break;
            case '\r': sb_puts(b, "\\r"); break;
            case '\t': sb_puts(b, "\\t"); break;
            case '\b': sb_puts(b, "\\b"); break;
            case '\f': sb_puts(b, "\\f"); break;
            default:
                if (*p < 0x20) {
                    snprintf(tmp, sizeof(tmp), "\\u%04x", *p);
                    sb_puts(b, tmp);
                } else {
                    sb_putn(b, (const char *)p, 1);
                }
        }
    }
    sb_putn(b, "\"", 1);
}

/* Same snapping + formatting as the Apple oracle (snapMetric + formatJsonNumber). */
static float snap_metric(float v) {
    if (isnan(v) || isinf(v)) return 0.0f;
    if (fabsf(v) < 1e-5f) return 0.0f;
    float ri = roundf(v);
    if (fabsf(v - ri) < 1e-4f) return ri == 0.0f ? 0.0f : ri;
    float r = roundf(v * 1000.0f) / 1000.0f;
    return r == 0.0f ? 0.0f : r;
}

static void sb_num(SBuf *b, float f) {
    double d = (double)f;
    char tmp[64];
    if (isnan(d) || isinf(d) || fabs(d) < 1e-9) {
        sb_puts(b, "0.0");
        return;
    }
    if (floor(d) == d && fabs(d) < 1e12) {
        snprintf(tmp, sizeof(tmp), "%lld.0", (long long)d);
        sb_puts(b, tmp);
        return;
    }
    snprintf(tmp, sizeof(tmp), "%.4f", d);
    size_t n = strlen(tmp);
    while (n > 2 && tmp[n - 1] == '0' && tmp[n - 2] != '.') tmp[--n] = '\0';
    sb_puts(b, tmp);
}

static void format_color(LpColor argb, char out[16]) {
    unsigned a = (argb >> 24) & 0xFF, r = (argb >> 16) & 0xFF, g = (argb >> 8) & 0xFF, bl = argb & 0xFF;
    if (a == 0) { snprintf(out, 16, "transparent"); return; }
    if (a == 255) snprintf(out, 16, "#%02x%02x%02x", r, g, bl);
    else snprintf(out, 16, "#%02x%02x%02x%02x", r, g, bl, a);
}

static const char *display_keyword(LpDisplay d) {
    switch (d) {
        case LP_DISP_NONE: return "none";
        case LP_DISP_CONTENTS: return "contents";
        case LP_DISP_BLOCK: return "block";
        case LP_DISP_FLEX: return "flex";
        case LP_DISP_GRID: return "grid";
        case LP_DISP_INLINE: return "inline";
        case LP_DISP_INLINE_BLOCK: return "inline-block";
        case LP_DISP_INLINE_FLEX: return "inline-flex";
        case LP_DISP_INLINE_GRID: return "inline-grid";
        case LP_DISP_LIST_ITEM: return "list-item";
        case LP_DISP_TABLE: return "table";
        case LP_DISP_INLINE_TABLE: return "inline-table";
        case LP_DISP_TABLE_ROW_GROUP: return "table-row-group";
        case LP_DISP_TABLE_HEADER_GROUP: return "table-header-group";
        case LP_DISP_TABLE_FOOTER_GROUP: return "table-footer-group";
        case LP_DISP_TABLE_ROW: return "table-row";
        case LP_DISP_TABLE_CELL: return "table-cell";
        case LP_DISP_TABLE_COLUMN: return "table-column";
        case LP_DISP_TABLE_COLUMN_GROUP: return "table-column-group";
        case LP_DISP_TABLE_CAPTION: return "table-caption";
        case LP_DISP_RUBY: return "ruby";
        case LP_DISP_BLOCK_RUBY: return "block ruby";
        case LP_DISP_RUBY_BASE: return "ruby-base";
        case LP_DISP_RUBY_TEXT: return "ruby-text";
        case LP_DISP_RUBY_BASE_CONTAINER: return "ruby-base-container";
        case LP_DISP_RUBY_TEXT_CONTAINER: return "ruby-text-container";
        default: break;
    }
    return "block";
}

/* ---- case tree -> ViewMirror ----------------------------------------------------------------- */

typedef struct {
    char    *name;    /* case node id */
    uint32_t serial;  /* mirror id */
} NamedNode;

typedef struct {
    LpViewMirror      mirror;
    NamedNode        *named;
    size_t            named_count;
    size_t            named_cap;
    uint32_t          next_id;
    LpInteractionState inter;
    LpScrollState     *scrolls;      /* programmatic scrollLeft/scrollTop from the case tree */
    size_t             scroll_count;
    char              err[256];
} CaseBuild;

static int map_tag_kind(const char *tag) {
    if (!tag) return LP_TAG_KIND_DIV;
    char t[32];
    size_t n = strlen(tag);
    if (n >= sizeof(t)) n = sizeof(t) - 1;
    for (size_t i = 0; i < n; i++) t[i] = (char)((tag[i] >= 'A' && tag[i] <= 'Z') ? tag[i] - 'A' + 'a' : tag[i]);
    t[n] = '\0';
    static const struct { const char *n; int k; } map[] = {
        {"div", LP_TAG_KIND_DIV}, {"span", LP_TAG_KIND_SPAN}, {"header", LP_TAG_KIND_HEADER},
        {"section", LP_TAG_KIND_SECTION}, {"main", LP_TAG_KIND_MAIN}, {"aside", LP_TAG_KIND_ASIDE},
        {"footer", LP_TAG_KIND_FOOTER}, {"nav", LP_TAG_KIND_NAV}, {"h1", LP_TAG_KIND_H1},
        {"h2", LP_TAG_KIND_H2}, {"h3", LP_TAG_KIND_H3}, {"p", LP_TAG_KIND_P},
        {"button", LP_TAG_KIND_BUTTON}, {"input", LP_TAG_KIND_INPUT}, {"textarea", LP_TAG_KIND_TEXTAREA},
        {"a", LP_TAG_KIND_SPAN}, {"label", LP_TAG_KIND_SPAN}, {"strong", LP_TAG_KIND_SPAN},
        {"em", LP_TAG_KIND_SPAN}, {"b", LP_TAG_KIND_SPAN}, {"i", LP_TAG_KIND_SPAN},
        {"code", LP_TAG_KIND_SPAN}, {"small", LP_TAG_KIND_SPAN}, {NULL, 0}
    };
    for (int i = 0; map[i].n; i++) if (strcmp(map[i].n, t) == 0) return map[i].k;
    return LP_TAG_KIND_DIV;
}

static char *jstr_dup_scalar(const JmVal *v) {
    if (!v || v->type == JM_NULL) return NULL;
    if (v->type == JM_STRING) {
        if (v->str_len == SIZE_MAX) return NULL;
        char *s = malloc(v->str_len + 1);
        if (!s) return NULL;
        memcpy(s, v->str, v->str_len); s[v->str_len] = 0;
        return s;
    }
    if (v->type == JM_NUMBER) return strdup(v->str);
    if (v->type == JM_TRUE) return strdup("true");
    if (v->type == JM_FALSE) return strdup("false");
    return NULL;
}

static void kv_push(LpKeyVal **arr, size_t *count, size_t *cap, const char *k, const char *v) {
    for (size_t i = 0; i < *count; i++) {
        if (strcmp((*arr)[i].key, k) == 0) {
            free((*arr)[i].val);
            (*arr)[i].val = strdup(v);
            return;
        }
    }
    if (*count == *cap) {
        *cap = *cap ? *cap * 2 : 8;
        *arr = (LpKeyVal *)realloc(*arr, *cap * sizeof(LpKeyVal));
    }
    (*arr)[*count].key = strdup(k);
    (*arr)[*count].val = strdup(v);
    (*count)++;
}

static int cmp_kv(const void *a, const void *b) {
    return strcmp(((const LpKeyVal *)a)->key, ((const LpKeyVal *)b)->key);
}

#include "../linux/tests/layout_canonical_fixture.h"
static bool canonical_create(CaseBuild *cb,LpReplyOp *op,LcContentKind kind,uint8_t tag,const char *classes,
 const LpKeyVal *vars,size_t nv,const LpKeyVal *attrs,size_t na,const char *placeholder) {
 LpDataTerm *content=lc_content(kind,op->value);
 if(kind==LC_CONTAINER){tf(content);content=ct(3,0,nat(tag));}
 if(kind==LC_INPUT){tf(content);content=ct(3,2,R(strn(op->value?op->value:"",op->value_len),unit(),none(),s(placeholder?placeholder:""),nat(tag==LP_TAG_KIND_TEXTAREA?1:0)));}
 LpDataTerm **v=nv?calloc(nv,sizeof(*v)):NULL,**a=na?calloc(na,sizeof(*a)):NULL;
 for(size_t i=0;i<nv;i++)v[i]=pair(s(vars[i].key),s(vars[i].val));
 for(size_t i=0;i<na;i++)a[i]=pair(s(attrs[i].key),s(attrs[i].val));
 LpDataTerm *term=ct(4,0,R(content,s(op->label?op->label:""),node(op->enabled?LP_TERM_BOOL_TRUE:LP_TERM_BOOL_FALSE),empty(),none(),none(),R(s(classes?classes:""),seq(v,nv),seq(a,na)),none(),none()));free(v);free(a);
 LpElementValue *value=NULL;LpElementDecodeContext dc={0};bool ok=lp_element_props_decode(&dc,term,&value);tf(term);
 if(!ok){snprintf(cb->err,sizeof(cb->err),"canonical props: %s",dc.error);return false;}
 LpReplyOp canonical={0};canonical.kind=LP_OP_CREATE_ELEMENT;canonical.id=op->id;canonical.element=value;
 char error[192];ok=lp_mirror_apply_op(&cb->mirror,&canonical,error,sizeof(error));lp_element_value_free(value);
 if(!ok)snprintf(cb->err,sizeof(cb->err),"canonical create: %s",error);return ok;
}
static bool apply_op(CaseBuild *cb, LpReplyOp *op) {
    char err[160] = {0};
    if (!lp_mirror_apply_op(&cb->mirror, op, err, sizeof(err))) {
        snprintf(cb->err, sizeof(cb->err), "mirror op failed: %s", err);
        return false;
    }
    return true;
}

static bool place(CaseBuild *cb, uint32_t id, bool has_parent, uint32_t parent, uint32_t index) {
    LpReplyOp op;
    memset(&op, 0, sizeof(op));
    op.kind = LP_OP_PLACE;
    op.id = id;
    op.has_parent = has_parent;
    op.parent = parent;
    op.index = index;
    return apply_op(cb, &op);
}

static bool build_case_node(CaseBuild *cb, const JmVal *jn, bool has_parent, uint32_t parent_id, uint32_t index) {
    if (!jn || jn->type != JM_OBJECT) return true;
    const char *tag = jm_get_str(jn, "tag");
    int tag_kind = map_tag_kind(tag ? tag : "div");
    const JmVal *jtext = jm_get(jn, "text");
    char *text = jstr_dup_scalar(jtext);
    const JmVal *kids = jm_get(jn, "children");
    size_t kid_count = (kids && kids->type == JM_ARRAY) ? kids->count : 0;

    /* attrs (+ "data-" stripped aliases, the form lp_node_style_attr matches) & pseudo-class state */
    LpKeyVal *attrs = NULL;
    size_t attr_count = 0, attr_cap = 0;
    bool disabled = jm_get_bool(jn, "disabled", false);
    const JmVal *jattrs = jm_get(jn, "attrs");
    if (jattrs && jattrs->type == JM_OBJECT) {
        for (size_t i = 0; i < jattrs->count; i++) {
            char *val = jstr_dup_scalar(jattrs->items[i]);
            if (!val) continue;
            const char *k = jattrs->keys[i];
            kv_push(&attrs, &attr_count, &attr_cap, k, val);
            if (strncmp(k, "data-", 5) == 0 && k[5]) kv_push(&attrs, &attr_count, &attr_cap, k + 5, val);
            if ((strcmp(k, "disabled") == 0 || strcmp(k, "data-disabled") == 0) && strcmp(val, "false") != 0) disabled = true;
            free(val);
        }
    }
    bool hover = jm_get_bool(jn, "hover", false);
    bool focus = jm_get_bool(jn, "focus", false);
    bool active = jm_get_bool(jn, "active", false);
    const JmVal *jps = jm_get(jn, "pseudo");
    if (jps && jps->type == JM_ARRAY) {
        for (size_t i = 0; i < jps->count; i++) {
            const char *ps = jm_str(jps->items[i]);
            if (!ps) continue;
            if (strcmp(ps, "hover") == 0) hover = true;
            else if (strcmp(ps, "focus") == 0 || strcmp(ps, "focus-visible") == 0) focus = true;
            else if (strcmp(ps, "active") == 0) active = true;
            else if (strcmp(ps, "disabled") == 0) disabled = true;
        }
    }

    /* inline custom properties from vars + styleVars */
    LpKeyVal *vars = NULL;
    size_t var_count = 0, var_cap = 0;
    const char *var_maps[2] = { "vars", "styleVars" };
    for (int m = 0; m < 2; m++) {
        const JmVal *jv = jm_get(jn, var_maps[m]);
        if (!jv || jv->type != JM_OBJECT) continue;
        for (size_t i = 0; i < jv->count; i++) {
            char *val = jstr_dup_scalar(jv->items[i]);
            if (!val) continue;
            char name[128];
            const char *k = jv->keys[i];
            if (strncmp(k, "--", 2) == 0) snprintf(name, sizeof(name), "%s", k);
            else snprintf(name, sizeof(name), "--%s", k);
            kv_push(&vars, &var_count, &var_cap, name, val);
            free(val);
        }
    }
    if (var_count > 1) qsort(vars, var_count, sizeof(LpKeyVal), cmp_kv);

    /* classes */
    char **classes = NULL;
    size_t class_count = 0;
    const char *class_name = jm_get_str(jn, "className");
    if (class_name) {
        char *tmp = strdup(class_name);
        classes = (char **)calloc(strlen(class_name) + 1, sizeof(char *));
        char *save = tmp;
        while (*save) {
            while (*save == ' ' || *save == '\t' || *save == '\n') save++;
            if (!*save) break;
            char *st = save;
            while (*save && *save != ' ' && *save != '\t' && *save != '\n') save++;
            char c = *save;
            *save = '\0';
            bool dup = false;
            for (size_t i = 0; i < class_count; i++) if (strcmp(classes[i], st) == 0) dup = true;
            if (!dup) classes[class_count++] = strdup(st);
            if (c) save++;
        }
        free(tmp);
    }

    /* node kind */
    LpReplyOp op;
    memset(&op, 0, sizeof(op));
    uint32_t my_id = cb->next_id++;
    op.id = my_id;
    op.enabled = !disabled;
    bool is_group = true;
    LcContentKind content_kind=LC_CONTAINER;
    if (tag_kind == LP_TAG_KIND_BUTTON) {
        content_kind = LC_BUTTON;
        op.label = text ? text : (char *)"";
        op.label_len = jtext && jtext->type == JM_STRING ? jtext->str_len : strlen(op.label);
    } else if ((tag_kind == LP_TAG_KIND_INPUT || tag_kind == LP_TAG_KIND_TEXTAREA) && kid_count == 0) {
        content_kind = LC_INPUT;
        op.value = text ? text : (char *)"";
        op.value_len = jtext && jtext->type == JM_STRING ? jtext->str_len : strlen(op.value);
        const char *ph = jm_get_str(jn, "placeholder");
        op.label = (char *)(ph ? ph : "");
        const JmVal *placeholder = jm_get(jn, "placeholder");
        op.label_len = placeholder && placeholder->type == JM_STRING ? placeholder->str_len : 0;
        is_group = false;
    } else {
        content_kind = LC_CONTAINER;
    }
    bool ok=canonical_create(cb,&op,content_kind,(uint8_t)tag_kind,class_name,vars,var_count,attrs,attr_count,jm_get_str(jn,"placeholder"));
    if(ok)ok=place(cb,my_id,has_parent,parent_id,index);

    const char *nid = jm_get_str(jn, "id");
    if (ok && nid && *nid) {
        if (cb->named_count == cb->named_cap) {
            cb->named_cap = cb->named_cap ? cb->named_cap * 2 : 16;
            cb->named = (NamedNode *)realloc(cb->named, cb->named_cap * sizeof(NamedNode));
        }
        cb->named[cb->named_count].name = strdup(nid);
        cb->named[cb->named_count].serial = my_id;
        cb->named_count++;
    }
    if (hover) cb->inter.hover_id = my_id;
    if (focus) cb->inter.focus_id = my_id;
    if (active) cb->inter.active_id = my_id;
    {
        double st = jm_get_num(jn, "scrollTop", 0.0), sl = jm_get_num(jn, "scrollLeft", 0.0);
        if (st != 0.0 || sl != 0.0) {
            cb->scrolls = (LpScrollState *)realloc(cb->scrolls, (cb->scroll_count + 1) * sizeof(LpScrollState));
            cb->scrolls[cb->scroll_count++] = (LpScrollState){ (int64_t)my_id, (float)sl, (float)st };
        }
    }

    if (ok && is_group) {
        uint32_t ci = 0;
        /* Element text content comes first in DOM order (chromium_oracle.mjs sets textContent, then
         * appends children): anonymous raw-text child (tag kind RAW_TEXT, no LPST record). */
        if (text && *text) {
            LpReplyOp t;
            memset(&t, 0, sizeof(t));
            t.kind = LP_OP_CREATE_TEXT;
            t.id = cb->next_id++;
            t.value = text;
            t.value_len = jtext && jtext->type == JM_STRING ? jtext->str_len : strlen(text);
            ok = apply_op(cb, &t) && place(cb, t.id, true, my_id, ci++);
        }
        for (size_t i = 0; i < kid_count && ok; i++) {
            const JmVal *k = kids->items[i];
            if (k->type == JM_OBJECT) {
                ok = build_case_node(cb, k, true, my_id, ci++);
            } else if (k->type == JM_STRING && k->str_len > 0) {
                LpReplyOp t;
                memset(&t, 0, sizeof(t));
                t.kind = LP_OP_CREATE_TEXT;
                t.id = cb->next_id++;
                t.value = k->str;
                t.value_len = k->str_len;
                ok = apply_op(cb, &t) && place(cb, t.id, true, my_id, ci++);
            }
        }
    }

    for (size_t i = 0; i < class_count; i++) free(classes[i]);
    free(classes);
    for (size_t i = 0; i < var_count; i++) { free(vars[i].key); free(vars[i].val); }
    free(vars);
    for (size_t i = 0; i < attr_count; i++) { free(attrs[i].key); free(attrs[i].val); }
    free(attrs);
    free(text);
    return ok;
}

/* ---- 2D affine visual transform (CSS Transforms 1 getBoundingClientRect) --------------------- */

typedef struct {
    float a, b, c, d, tx, ty; /* x' = a*x + c*y + tx, y' = b*x + d*y + ty */
} Mat2D;

static Mat2D mat2d_identity(void) {
    return (Mat2D){ 1.0f, 0.0f, 0.0f, 1.0f, 0.0f, 0.0f };
}

static Mat2D mat2d_translate(float tx, float ty) {
    return (Mat2D){ 1.0f, 0.0f, 0.0f, 1.0f, tx, ty };
}

static Mat2D mat2d_scale(float sx, float sy) {
    return (Mat2D){ sx, 0.0f, 0.0f, sy, 0.0f, 0.0f };
}

static Mat2D mat2d_rotate(float deg) {
    float rad = deg * (3.14159265358979323846f / 180.0f);
    float cs = cosf(rad), sn = sinf(rad);
    return (Mat2D){ cs, sn, -sn, cs, 0.0f, 0.0f };
}

/* Column-vector composition: applies `r` first, then `l` (`l * r`). */
static Mat2D mat2d_mul(Mat2D l, Mat2D r) {
    Mat2D o;
    o.a  = l.a * r.a  + l.c * r.b;
    o.b  = l.b * r.a  + l.d * r.b;
    o.c  = l.a * r.c  + l.c * r.d;
    o.d  = l.b * r.c  + l.d * r.d;
    o.tx = l.a * r.tx + l.c * r.ty + l.tx;
    o.ty = l.b * r.tx + l.d * r.ty + l.ty;
    return o;
}

static Mat2D node_local_transform(const LpLayoutNode *anc) {
    if (!anc->laid_out || anc->style.transform.count == 0) return mat2d_identity();
    float anc_vx = 0.0f, anc_vy = 0.0f;
    lp_styled_doc_viewport_origin(anc, &anc_vx, &anc_vy);
    float ox = lp_len_resolve(anc->style.transform_origin_x, anc->width);
    float oy = lp_len_resolve(anc->style.transform_origin_y, anc->height);
    if (isnan(ox)) ox = 0.5f * anc->width;
    if (isnan(oy)) oy = 0.5f * anc->height;
    float px = anc_vx + ox, py = anc_vy + oy;

    Mat2D ops = mat2d_identity();
    for (uint8_t i = 0; i < anc->style.transform.count; i++) {
        const LpTransformOp *op = &anc->style.transform.ops[i];
        if (op->kind == LP_TF_TRANSLATE) {
            float tx = lp_len_resolve(op->tx, anc->width);
            float ty = lp_len_resolve(op->ty, anc->height);
            if (isnan(tx)) tx = 0.0f;
            if (isnan(ty)) ty = 0.0f;
            ops = mat2d_mul(ops, mat2d_translate(tx, ty));
        } else if (op->kind == LP_TF_SCALE) {
            ops = mat2d_mul(ops, mat2d_scale(op->sx, op->sy));
        } else if (op->kind == LP_TF_ROTATE) {
            ops = mat2d_mul(ops, mat2d_rotate(op->deg));
        }
    }
    return mat2d_mul(mat2d_translate(px, py), mat2d_mul(ops, mat2d_translate(-px, -py)));
}

static void compute_bounding_client_rect(const LpLayoutNode *ln, float *out_x, float *out_y, float *out_w, float *out_h) {
    if (!ln || !ln->laid_out) {
        *out_x = *out_y = *out_w = *out_h = 0.0f;
        return;
    }
    float vx = 0.0f, vy = 0.0f;
    lp_styled_doc_viewport_origin(ln, &vx, &vy);

    const LpLayoutNode *chain[128];
    size_t n = 0;
    for (const LpLayoutNode *cur = ln; cur && n < 128; cur = cur->parent) {
        chain[n++] = cur;
        if (cur->style.position == LP_POS_FIXED) break;
    }
    Mat2D m = mat2d_identity();
    bool any_tf = false;
    for (size_t i = n; i > 0; i--) {
        const LpLayoutNode *anc = chain[i - 1];
        if (anc->laid_out && anc->style.transform.count > 0) {
            m = mat2d_mul(m, node_local_transform(anc));
            any_tf = true;
        }
    }
    if (!any_tf) {
        *out_x = vx;
        *out_y = vy;
        *out_w = ln->width;
        *out_h = ln->height;
        return;
    }
    float cx[4] = { vx, vx + ln->width, vx + ln->width, vx };
    float cy[4] = { vy, vy, vy + ln->height, vy + ln->height };
    float min_x = INFINITY, min_y = INFINITY, max_x = -INFINITY, max_y = -INFINITY;
    for (int k = 0; k < 4; k++) {
        float tx = m.a * cx[k] + m.c * cy[k] + m.tx;
        float ty = m.b * cx[k] + m.d * cy[k] + m.ty;
        if (tx < min_x) min_x = tx;
        if (tx > max_x) max_x = tx;
        if (ty < min_y) min_y = ty;
        if (ty > max_y) max_y = ty;
    }
    *out_x = min_x;
    *out_y = min_y;
    *out_w = fmaxf(0.0f, max_x - min_x);
    *out_h = fmaxf(0.0f, max_y - min_y);
}

static bool css_needs_supplement(const char *css) {
    if (!css) return false;
    return strstr(css, ":is(") || strstr(css, ":where(") || strstr(css, ":not(") || strstr(css, ":has(") ||
           strstr(css, "@property") || strstr(css, "orientation:") || strstr(css, "aspect-ratio:") ||
           strstr(css, "min-height:") || strstr(css, "max-height:") || strstr(css, "<=") || strstr(css, ">=");
}

static float res_nonneg(LpCssLength l, float basis) {
    if (l.kind != LP_LEN_VALUE && l.kind != LP_LEN_CLAMP) return 0.0f;
    float v = lp_len_resolve(l, basis);
    return isnan(v) ? 0.0f : fmaxf(0.0f, v);
}

static void emit_node(SBuf *out, int ind, const char *name, const LpLayoutNode *ln) {
    sb_indent(out, ind);
    sb_json_str(out, name);
    sb_puts(out, ": {\n");
    int i2 = ind + 2;
    const LpComputedStyle *cs = &ln->style;
    bool lo = ln->laid_out;
    float bx = 0.0f, by = 0.0f, bw = 0.0f, bh = 0.0f;
    if (lo) compute_bounding_client_rect(ln, &bx, &by, &bw, &bh);
    float x = lo ? snap_metric(bx) : 0.0f;
    float y = lo ? snap_metric(by) : 0.0f;
    float w = lo ? snap_metric(bw) : 0.0f;
    float h = lo ? snap_metric(bh) : 0.0f;
    float pt, pr, pb, pl;
    if (lo) {
        pt = snap_metric(fmaxf(0, ln->pad_top - cs->border_top));
        pr = snap_metric(fmaxf(0, ln->pad_right - cs->border_right));
        pb = snap_metric(fmaxf(0, ln->pad_bottom - cs->border_bottom));
        pl = snap_metric(fmaxf(0, ln->pad_left - cs->border_left));
    } else {
        pt = snap_metric(res_nonneg(cs->padding_top, 0));
        pr = snap_metric(res_nonneg(cs->padding_right, 0));
        pb = snap_metric(res_nonneg(cs->padding_bottom, 0));
        pl = snap_metric(res_nonneg(cs->padding_left, 0));
    }
    char bg[16], fg[16];
    format_color(cs->background_color, bg);
    format_color(cs->color, fg);
    sb_indent(out, i2); sb_puts(out, "\"x\": "); sb_num(out, x); sb_puts(out, ",\n");
    sb_indent(out, i2); sb_puts(out, "\"y\": "); sb_num(out, y); sb_puts(out, ",\n");
    sb_indent(out, i2); sb_puts(out, "\"width\": "); sb_num(out, w); sb_puts(out, ",\n");
    sb_indent(out, i2); sb_puts(out, "\"height\": "); sb_num(out, h); sb_puts(out, ",\n");
    sb_indent(out, i2); sb_puts(out, "\"display\": "); sb_json_str(out, display_keyword(cs->display)); sb_puts(out, ",\n");
    sb_indent(out, i2); sb_puts(out, "\"backgroundColor\": "); sb_json_str(out, bg); sb_puts(out, ",\n");
    sb_indent(out, i2); sb_puts(out, "\"color\": "); sb_json_str(out, fg); sb_puts(out, ",\n");
    sb_indent(out, i2); sb_puts(out, "\"fontSize\": "); sb_num(out, snap_metric(cs->font_size)); sb_puts(out, ",\n");
    sb_indent(out, i2); sb_puts(out, "\"opacity\": "); sb_num(out, snap_metric(cs->opacity)); sb_puts(out, ",\n");
    sb_indent(out, i2); sb_puts(out, "\"padding\": [");
    sb_num(out, pt); sb_puts(out, ", "); sb_num(out, pr); sb_puts(out, ", "); sb_num(out, pb); sb_puts(out, ", "); sb_num(out, pl);
    sb_puts(out, "],\n");
    sb_indent(out, i2); sb_puts(out, "\"border\": [");
    sb_num(out, snap_metric(cs->border_top)); sb_puts(out, ", "); sb_num(out, snap_metric(cs->border_right)); sb_puts(out, ", ");
    sb_num(out, snap_metric(cs->border_bottom)); sb_puts(out, ", "); sb_num(out, snap_metric(cs->border_left));
    sb_puts(out, "]\n");
    sb_indent(out, ind);
    sb_puts(out, "}");
}

/* ---- main ------------------------------------------------------------------------------------ */

static char *path_join(const char *dir, const char *rel) {
    if (!rel) return NULL;
    bool abs = rel[0] == '/' || rel[0] == '\\' || (rel[0] && rel[1] == ':');
    if (abs || !dir || !*dir) return strdup(rel);
    size_t n = strlen(dir) + strlen(rel) + 2;
    char *p = (char *)malloc(n);
    snprintf(p, n, "%s/%s", dir, rel);
    return p;
}

static char *dir_of(const char *path) {
    char *d = strdup(path);
    char *s1 = strrchr(d, '/'), *s2 = strrchr(d, '\\');
    char *s = s1 > s2 ? s1 : s2;
    if (s) *s = '\0';
    else { free(d); d = strdup("."); }
    return d;
}

static uint8_t *read_bin(const char *path, size_t *len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    rewind(f);
    if (sz <= 0) { fclose(f); return NULL; }
    uint8_t *b = (uint8_t *)malloc((size_t)sz);
    size_t rd = b ? fread(b, 1, (size_t)sz, f) : 0;
    fclose(f);
    if (rd != (size_t)sz) { free(b); return NULL; }
    *len = rd;
    return b;
}

static void usage(void) {
    fprintf(stderr, "usage: windows_layout_oracle --cases cases.json --fonts <dir> --out oracle-windows.json "
                    "[--lpcss-dir <dir>] [--only <caseId>] [--fonts-report <file>]\n");
}

int main(int argc, char **argv) {
    const char *cases_path = NULL, *fonts_dir = NULL, *out_path = NULL, *lpcss_dir = NULL, *only = NULL;
    const char *fonts_report = NULL, *suite_sha = NULL;
    bool boxes = false;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--cases") == 0 && i + 1 < argc) cases_path = argv[++i];
        else if ((strcmp(argv[i], "--fonts") == 0 || strcmp(argv[i], "--fonts-dir") == 0) && i + 1 < argc) fonts_dir = argv[++i];
        else if (strcmp(argv[i], "--out") == 0 && i + 1 < argc) out_path = argv[++i];
        else if (strcmp(argv[i], "--lpcss-dir") == 0 && i + 1 < argc) lpcss_dir = argv[++i];
        else if (strcmp(argv[i], "--only") == 0 && i + 1 < argc) only = argv[++i];
        else if (strcmp(argv[i], "--fonts-report") == 0 && i + 1 < argc) fonts_report = argv[++i];
        else if (strcmp(argv[i], "--suite-sha256") == 0 && i + 1 < argc) suite_sha = argv[++i];
        else if (strcmp(argv[i], "--boxes") == 0) boxes = true;
        else { usage(); return 2; }
    }
    if (!cases_path || !out_path) { usage(); return 2; }

    size_t clen = 0;
    char *ctext = jm_read_file(cases_path, &clen);
    if (!ctext) { fprintf(stderr, "cannot read %s\n", cases_path); return 1; }
    char perr[256];
    JmVal *suite = jm_parse(ctext, clen, perr, sizeof(perr));
    free(ctext);
    if (!suite) { fprintf(stderr, "%s: %s\n", cases_path, perr); return 1; }
    const JmVal *cases = jm_get(suite, "cases");
    if (!cases || cases->type != JM_ARRAY) cases = suite->type == JM_ARRAY ? suite : NULL;
    if (!cases) { fprintf(stderr, "no cases array\n"); return 1; }

    char *base = dir_of(cases_path);
    char *lp_dir = lpcss_dir ? strdup(lpcss_dir) : path_join(base, "lpcss");

    LpTextMeasurer *tm = lp_measurer_create(1.0f, 1.0f);
    if (!tm) { fprintf(stderr, "text measurer creation failed (DirectWrite unavailable?)\n"); return 1; }
    LpNativeEngine *engine=NULL;LpNativeError native_error={0};
    LpNativeHostCallbacks callbacks=lp_measurer_dwrite_callbacks(tm);
    size_t nfonts = fonts_dir ? lp_measurer_register_fonts_dir(tm, fonts_dir) : 0;
    if(lp_native_engine_create(&callbacks,&engine,&native_error)!=LP_NATIVE_READY)return 1;

    fprintf(stderr, "[oracle] engine=%s fonts registered=%zu from %s\n", LP_ORACLE_ENGINE, nfonts, fonts_dir ? fonts_dir : "(none)");
#ifndef LP_ORACLE_LINUX_BASELINE
    {
        char desc[4096];
        lp_dwrite_describe_fonts(tm, desc, sizeof(desc));
        fprintf(stderr, "[oracle] fonts (family|upem|ascent|descent|lineGap|file):\n%s", desc);
        if (fonts_report) {
            FILE *fr = fopen(fonts_report, "wb");
            if (fr) { fputs(desc, fr); fclose(fr); }
        }
    }
#else
    (void)fonts_report;
#endif

    SBuf out = {0};
    sb_puts(&out, "{\n  \"engine\": ");
    sb_json_str(&out, LP_ORACLE_ENGINE);
    if (suite_sha && *suite_sha) {
        sb_puts(&out, ",\n  \"suiteSha256\": ");
        sb_json_str(&out, suite_sha);
    }
    sb_puts(&out, boxes ? ",\n  \"cases\": [" : ",\n  \"results\": {");
    size_t emitted = 0, errors = 0;

    for (size_t ci = 0; ci < cases->count; ci++) {
        const JmVal *c = cases->items[ci];
        const char *cid = jm_get_str(c, "id");
        if (!cid) continue;
        if (only && strcmp(only, cid) != 0) continue;

        const JmVal *vpo = jm_get(c, "viewport");
        float vw = (float)jm_get_num(c, "viewportWidth", vpo ? jm_get_num(vpo, "width", 800) : 800);
        float vh = (float)jm_get_num(c, "viewportHeight", vpo ? jm_get_num(vpo, "height", 600) : 600);
        bool dark = jm_get_bool(c, "darkMode", vpo ? jm_get_bool(vpo, "dark", false) : false);

        char case_err[512] = {0};
        char *lp_path = NULL;
        const char *explicit_lp = jm_get_str(c, "lpcssPath");
        if (explicit_lp) lp_path = path_join(base, explicit_lp);
        else {
            size_t n = strlen(lp_dir) + strlen(cid) + 8;
            lp_path = (char *)malloc(n);
            snprintf(lp_path, n, "%s/%s.lpcss", lp_dir, cid);
        }
        LpNativeStylesheet *sheet=NULL;
        bool have_sheet = false;
        size_t blen = 0;
        uint8_t *bytes = read_bin(lp_path, &blen);
        if (!bytes) {
            snprintf(case_err, sizeof(case_err), "missing precompiled stylesheet %s", lp_path);
        } else {
            char lerr[256] = {0};
            have_sheet = lp_native_stylesheet_parse(bytes,blen,&sheet,&native_error)==LP_NATIVE_READY;
            if (!have_sheet) snprintf(case_err, sizeof(case_err), "lpcss_parse failed: %s", lerr);
            free(bytes);
        }
        free(lp_path);


        sb_puts(&out, emitted ? ",\n    " : "\n    ");
        if (boxes) sb_puts(&out, "{\n      \"id\": ");
        sb_json_str(&out, cid);
        sb_puts(&out, boxes ? ",\n" : ": {\n");
        emitted++;

        CaseBuild cb;
        memset(&cb, 0, sizeof(cb));
        lp_mirror_init(&cb.mirror);
        cb.next_id = 1;
        cb.inter = (LpInteractionState){ -1, -1, -1, -1, -1, NULL, 0, 0 };

        bool built = false;
        if (have_sheet) {
            const JmVal *root = jm_get(c, "root");
            built = root && build_case_node(&cb, root, false, 0, 0);
            if (!built) snprintf(case_err, sizeof(case_err), "tree build failed: %s", cb.err[0] ? cb.err : "no root");
        }

        if (built) {
            LpViewport vp = lp_viewport_make( vw, vh, 1.0f, 1.0f, dark );
            LpNativeFrame *frame=NULL;LpNativeFrameRequest request={0};
            request.mirror=&cb.mirror;request.stylesheet=sheet;request.viewport=vp;request.interaction=&cb.inter;
            request.scrolls=cb.scrolls;request.scroll_count=cb.scroll_count;
            if(lp_native_frame_build(engine,&request,&frame,NULL,&native_error)!=LP_NATIVE_READY){fprintf(stderr,"oracle frame refused: %s\n",native_error.message);return 1;}
            const LpStyledDocument *doc=lp_native_frame_document(frame);
            sb_puts(&out, boxes ? "      \"boxes\": {" : "      \"nodes\": {");
            size_t ne = 0;
            for (size_t i = 0; i < cb.named_count; i++) {
                LpLayoutNode *ln = lp_styled_doc_find_by_id(doc, (int64_t)cb.named[i].serial);
                if (!ln) continue;
                sb_puts(&out, ne ? ",\n" : "\n");
                emit_node(&out, 8, cb.named[i].name, ln);
                ne++;
            }
            sb_puts(&out, ne ? "\n      }\n" : "}\n");
            lp_native_frame_release(frame);
        } else {
            errors++;
            fprintf(stderr, "[oracle] %s: %s\n", cid, case_err);
            sb_puts(&out, "      \"nodes\": {},\n      \"error\": ");
            sb_json_str(&out, case_err);
            sb_puts(&out, "\n");
        }
        sb_puts(&out, "    }");

        for (size_t i = 0; i < cb.named_count; i++) free(cb.named[i].name);
        free(cb.named);
        free(cb.scrolls);
        lp_mirror_free(&cb.mirror);
        lp_native_stylesheet_release(sheet);
    }
    sb_puts(&out, boxes ? "\n  ]\n}\n" : (emitted ? "\n  }\n}\n" : "}\n}\n"));

    FILE *fo = fopen(out_path, "wb");
    if (!fo) { fprintf(stderr, "cannot write %s\n", out_path); return 1; }
    fwrite(out.d, 1, out.len, fo);
    fclose(fo);
#ifndef LP_ORACLE_LINUX_BASELINE
    uint64_t hits = 0, misses = 0;
    lp_dwrite_cache_stats(tm, &hits, &misses);
    fprintf(stderr, "[oracle] cases=%zu errors=%zu text-cache hits=%llu misses=%llu -> %s\n", emitted, errors,
            (unsigned long long)hits, (unsigned long long)misses, out_path);
#else
    fprintf(stderr, "[oracle] cases=%zu errors=%zu -> %s\n", emitted, errors, out_path);
#endif
    lp_native_engine_release(engine);lp_measurer_destroy(tm);
    free(out.d);
    free(base);
    free(lp_dir);
    jm_free(suite);
    return errors ? 3 : 0;
}
