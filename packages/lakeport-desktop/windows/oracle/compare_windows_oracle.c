/*
 * Lakeport Desktop (Windows oracle helpers) — windows-directwrite vs reference oracle comparator (C11)
 *
 *   compare_windows_oracle --cases cases.json --subject windows=<file>
 *                          --ref chromium=<file> [--ref apple=<file>] [--ref android=<file>]
 *                          --out-json report.json --out-md report.md [--suite-note <text>]
 *                          [--ref-note name=<text>]
 *
 * Geometry rule (same as examples/css-conformance-gallery/oracle/CompareOracles.lean): numbers are
 * parsed from their decimal source text into exact integer millipixels (3 fractional digits,
 * half-up on the 4th), and a node passes when |dx|,|dy|,|dw|,|dh| <= 1000 milli (1.000px). Nodes are
 * enumerated from the REFERENCE result of each case and looked up by id in the subject; a missing
 * subject node/case is a failure, a case absent from the reference is reported as "not covered"
 * (never counted as a pass).
 *
 * Internal reftests: for every case with reftestPairs [[subject, reference], ...] the two nodes in the
 * SUBJECT result must match exactly (0 milli on x, y, w, h). The CompareOracles.lean criterion
 * (<= 1.000px) is reported alongside.
 */
#if !defined(_WIN32)
#define _POSIX_C_SOURCE 200809L
#endif
#include "json_mini.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if defined(_MSC_VER)
#define strdup _strdup
#endif

#define MAX_REFS 8
#define TOL_MILLI 1000
#define MISSING_MILLI 999999

typedef struct { int64_t x, y, w, h; bool ok; } MRect;

static bool parse_milli(const char *s, int64_t *out) {
    if (!s || !*s) return false;
    bool neg = false;
    if (*s == '-') { neg = true; s++; }
    else if (*s == '+') s++;
    const char *e = strpbrk(s, "eE");
    if (e) {
        /* mantissa then exponent, like parseDecimalToMilli */
        char mant[64];
        size_t ml = (size_t)(e - s);
        if (ml == 0 || ml >= sizeof(mant)) return false;
        memcpy(mant, s, ml);
        mant[ml] = '\0';
        int64_t base;
        if (!parse_milli(mant, &base)) return false;
        const char *ep = e + 1;
        bool eneg = false;
        if (*ep == '-') { eneg = true; ep++; }
        else if (*ep == '+') ep++;
        int ev = 0;
        if (!*ep) return false;
        for (; *ep; ep++) { if (*ep < '0' || *ep > '9') return false; ev = ev * 10 + (*ep - '0'); }
        int64_t p = 1;
        for (int i = 0; i < ev; i++) p *= 10;
        int64_t v = eneg ? base / p : base * p;
        *out = neg ? -v : v;
        return true;
    }
    int64_t ip = 0;
    const char *p = s;
    bool any = false;
    while (*p >= '0' && *p <= '9') { ip = ip * 10 + (*p - '0'); p++; any = true; }
    int64_t frac = 0;
    if (*p == '.') {
        p++;
        int digits[4] = {0, 0, 0, 0};
        int nd = 0;
        while (*p >= '0' && *p <= '9') {
            if (nd < 4) digits[nd] = *p - '0';
            nd++;
            p++;
        }
        frac = digits[0] * 100 + digits[1] * 10 + digits[2];
        if (nd >= 4 && digits[3] >= 5) frac += 1;
    } else if (!any) {
        return false;
    }
    if (*p) return false;
    int64_t mag = ip * 1000 + frac;
    *out = neg ? -mag : mag;
    return true;
}

static bool num_milli(const JmVal *v, int64_t *out) {
    if (!v) return false;
    if (v->type == JM_NUMBER || v->type == JM_STRING) return parse_milli(v->str, out);
    return false;
}

static MRect decode_rect(const JmVal *n) {
    MRect r = {0, 0, 0, 0, false};
    const JmVal *x = jm_get(n, "x"); if (!x) x = jm_get(n, "left");
    const JmVal *y = jm_get(n, "y"); if (!y) y = jm_get(n, "top");
    const JmVal *w = jm_get(n, "w"); if (!w) w = jm_get(n, "width");
    const JmVal *h = jm_get(n, "h"); if (!h) h = jm_get(n, "height");
    r.ok = num_milli(x, &r.x) && num_milli(y, &r.y) && num_milli(w, &r.w) && num_milli(h, &r.h);
    return r;
}

static int64_t iabs64(int64_t v) { return v < 0 ? -v : v; }
static int64_t imax64(int64_t a, int64_t b) { return a > b ? a : b; }

typedef struct {
    char        name[32];
    char        path[1024];
    char        note[512];
    JmVal      *doc;
    const JmVal *results;
    char        err[256];
} Engine;

static const JmVal *case_nodes(const Engine *e, const char *cid) {
    if (!e->results) return NULL;
    const JmVal *c = NULL;
    if (e->results->type == JM_OBJECT) c = jm_get(e->results, cid);
    else if (e->results->type == JM_ARRAY) {
        for (size_t i = 0; i < e->results->count; i++) {
            const char *id = jm_get_str(e->results->items[i], "id");
            if (id && strcmp(id, cid) == 0) { c = e->results->items[i]; break; }
        }
    }
    if (!c) return NULL;
    const JmVal *n = jm_get(c, "nodes");
    return n ? n : c;
}

static void load_engine(Engine *e) {
    size_t len = 0;
    char *t = jm_read_file(e->path, &len);
    if (!t) { snprintf(e->err, sizeof(e->err), "missing_input"); return; }
    e->doc = jm_parse(t, len, e->err, sizeof(e->err));
    free(t);
    if (!e->doc) return;
    e->results = jm_get(e->doc, "results");
    if (!e->results) e->results = e->doc;
}

/* ---- string builder ---- */
typedef struct { char *d; size_t n, cap; } SB;
static void sbn(SB *b, const char *s, size_t n) {
    if (b->n + n + 1 > b->cap) {
        size_t c = b->cap ? b->cap : 65536;
        while (b->n + n + 1 > c) c *= 2;
        b->d = (char *)realloc(b->d, c);
        b->cap = c;
    }
    memcpy(b->d + b->n, s, n);
    b->n += n;
    b->d[b->n] = 0;
}
static void sbs(SB *b, const char *s) { sbn(b, s, strlen(s)); }

#include <stdarg.h>
static void sbf(SB *b, const char *fmt, ...) {
    char tmp[4096];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(tmp, sizeof(tmp), fmt, ap);
    va_end(ap);
    if (n <= 0) return;
    if ((size_t)n < sizeof(tmp)) { sbn(b, tmp, (size_t)n); return; }
    /* The reftest array exceeds the stack buffer on the full suite. Never
     * silently truncate the JSON (or a long Markdown failure listing). */
    char *full = (char *)malloc((size_t)n + 1);
    if (!full) { fprintf(stderr, "report allocation failed\n"); exit(1); }
    va_start(ap, fmt);
    vsnprintf(full, (size_t)n + 1, fmt, ap);
    va_end(ap);
    sbn(b, full, (size_t)n);
    free(full);
}
static void sbj(SB *b, const char *s) {
    sbs(b, "\"");
    for (; s && *s; s++) {
        if (*s == '"' || *s == '\\') { char t[3] = {'\\', *s, 0}; sbs(b, t); }
        else if (*s == '\n') sbs(b, "\\n");
        else if ((unsigned char)*s < 0x20) sbf(b, "\\u%04x", (unsigned char)*s);
        else sbn(b, s, 1);
    }
    sbs(b, "\"");
}
static void fmt_px(char *out, size_t cap, int64_t m) {
    if (m >= MISSING_MILLI) { snprintf(out, cap, "missing"); return; }
    int64_t a = iabs64(m);
    snprintf(out, cap, "%s%lld.%03lld", m < 0 ? "-" : "", (long long)(a / 1000), (long long)(a % 1000));
}

/* ---- per-pair accounting ---- */
typedef struct {
    char    category[64];
    int     cases, nodes, passed, failed, not_covered;
    int64_t max_delta;
} CatStat;

typedef struct {
    char    case_id[96];
    char    category[64];
    char    node[96];
    int64_t dx, dy, dw, dh, dmax;
    char    detail[96];
} Viol;

typedef struct {
    char     ref[32];
    int      cases, nodes, passed, failed, not_covered;
    int64_t  max_delta;
    CatStat  cats[64];
    int      ncats;
    Viol    *v;
    size_t   nv, cv;
    char   **failed_cases;
    size_t   nfc, cfc;
} PairStat;

static CatStat *cat_of(PairStat *p, const char *cat) {
    for (int i = 0; i < p->ncats; i++) if (strcmp(p->cats[i].category, cat) == 0) return &p->cats[i];
    if (p->ncats >= 64) return &p->cats[63];
    CatStat *c = &p->cats[p->ncats++];
    memset(c, 0, sizeof(*c));
    snprintf(c->category, sizeof(c->category), "%s", cat);
    return c;
}

static void add_viol(PairStat *p, const char *cid, const char *cat, const char *node, int64_t dx, int64_t dy,
                     int64_t dw, int64_t dh, const char *detail) {
    if (p->nv == p->cv) {
        p->cv = p->cv ? p->cv * 2 : 64;
        p->v = (Viol *)realloc(p->v, p->cv * sizeof(Viol));
    }
    Viol *v = &p->v[p->nv++];
    snprintf(v->case_id, sizeof(v->case_id), "%s", cid);
    snprintf(v->category, sizeof(v->category), "%s", cat);
    snprintf(v->node, sizeof(v->node), "%s", node);
    v->dx = dx; v->dy = dy; v->dw = dw; v->dh = dh;
    v->dmax = imax64(imax64(dx, dy), imax64(dw, dh));
    snprintf(v->detail, sizeof(v->detail), "%s", detail);
}

static int cmp_viol_desc(const void *a, const void *b) {
    const Viol *x = (const Viol *)a, *y = (const Viol *)b;
    if (x->dmax != y->dmax) return x->dmax < y->dmax ? 1 : -1;
    int c = strcmp(x->case_id, y->case_id);
    return c ? c : strcmp(x->node, y->node);
}

int main(int argc, char **argv) {
    const char *cases_path = NULL, *out_json = NULL, *out_md = NULL, *suite_note = "";
    Engine subj;
    memset(&subj, 0, sizeof(subj));
    Engine refs[MAX_REFS];
    memset(refs, 0, sizeof(refs));
    int nrefs = 0;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--cases") && i + 1 < argc) cases_path = argv[++i];
        else if (!strcmp(argv[i], "--out-json") && i + 1 < argc) out_json = argv[++i];
        else if (!strcmp(argv[i], "--out-md") && i + 1 < argc) out_md = argv[++i];
        else if (!strcmp(argv[i], "--suite-note") && i + 1 < argc) suite_note = argv[++i];
        else if ((!strcmp(argv[i], "--subject") || !strcmp(argv[i], "--ref") || !strcmp(argv[i], "--ref-note")) && i + 1 < argc) {
            const char *arg = argv[++i];
            const char *eq = strchr(arg, '=');
            if (!eq) { fprintf(stderr, "expected name=value: %s\n", arg); return 2; }
            char name[32];
            size_t nl = (size_t)(eq - arg);
            if (nl >= sizeof(name)) nl = sizeof(name) - 1;
            memcpy(name, arg, nl);
            name[nl] = 0;
            if (!strcmp(argv[i - 1], "--subject")) {
                snprintf(subj.name, sizeof(subj.name), "%s", name);
                snprintf(subj.path, sizeof(subj.path), "%s", eq + 1);
            } else if (!strcmp(argv[i - 1], "--ref")) {
                if (nrefs < MAX_REFS) {
                    snprintf(refs[nrefs].name, sizeof(refs[nrefs].name), "%s", name);
                    snprintf(refs[nrefs].path, sizeof(refs[nrefs].path), "%s", eq + 1);
                    nrefs++;
                }
            } else {
                for (int r = 0; r < nrefs; r++)
                    if (!strcmp(refs[r].name, name)) snprintf(refs[r].note, sizeof(refs[r].note), "%s", eq + 1);
            }
        } else {
            fprintf(stderr, "usage: see header comment\n");
            return 2;
        }
    }
    if (!cases_path || !subj.path[0] || !out_json || !out_md) { fprintf(stderr, "missing required args\n"); return 2; }

    size_t clen = 0;
    char *ct = jm_read_file(cases_path, &clen);
    char perr[256];
    JmVal *suite = ct ? jm_parse(ct, clen, perr, sizeof(perr)) : NULL;
    free(ct);
    if (!suite) { fprintf(stderr, "cannot parse cases\n"); return 1; }
    const JmVal *cases = jm_get(suite, "cases");
    if (!cases || cases->type != JM_ARRAY) { fprintf(stderr, "no cases\n"); return 1; }

    load_engine(&subj);
    if (!subj.doc) { fprintf(stderr, "subject %s: %s\n", subj.path, subj.err); return 1; }
    for (int r = 0; r < nrefs; r++) load_engine(&refs[r]);

    /* subject-level: case errors + internal reftests */
    int subj_cases = 0, subj_errors = 0, subj_nodes = 0;
    int rt_pairs = 0, rt_exact = 0, rt_tol = 0;
    int64_t rt_max = 0;
    SB rtj = {0};
    PairStat *pairs = (PairStat *)calloc((size_t)(nrefs ? nrefs : 1), sizeof(PairStat));
    for (int r = 0; r < nrefs; r++) snprintf(pairs[r].ref, sizeof(pairs[r].ref), "%s", refs[r].name);

    for (size_t ci = 0; ci < cases->count; ci++) {
        const JmVal *c = cases->items[ci];
        const char *cid = jm_get_str(c, "id");
        const char *cat = jm_get_str(c, "category");
        if (!cid) continue;
        if (!cat) cat = "uncategorized";
        const JmVal *sn = case_nodes(&subj, cid);
        if (sn) {
            subj_cases++;
            subj_nodes += (int)sn->count;
            const JmVal *sc = (subj.results && subj.results->type == JM_OBJECT) ? jm_get(subj.results, cid) : NULL;
            if (sc && jm_get(sc, "error")) subj_errors++;
        }
        const JmVal *rp = jm_get(c, "reftestPairs");
        if (rp && rp->type == JM_ARRAY) {
            for (size_t k = 0; k < rp->count; k++) {
                const JmVal *pr = rp->items[k];
                if (!pr || pr->type != JM_ARRAY || pr->count != 2) continue;
                const char *a = jm_str(pr->items[0]), *b = jm_str(pr->items[1]);
                if (!a || !b) continue;
                rt_pairs++;
                const JmVal *na = sn ? jm_get(sn, a) : NULL, *nb = sn ? jm_get(sn, b) : NULL;
                MRect ra = na ? decode_rect(na) : (MRect){0, 0, 0, 0, false};
                MRect rb = nb ? decode_rect(nb) : (MRect){0, 0, 0, 0, false};
                int64_t dm = MISSING_MILLI;
                int64_t dx = MISSING_MILLI, dy = MISSING_MILLI, dw = MISSING_MILLI, dh = MISSING_MILLI;
                if (ra.ok && rb.ok) {
                    dx = iabs64(ra.x - rb.x); dy = iabs64(ra.y - rb.y);
                    dw = iabs64(ra.w - rb.w); dh = iabs64(ra.h - rb.h);
                    dm = imax64(imax64(dx, dy), imax64(dw, dh));
                    if (dm > rt_max) rt_max = dm;
                    if (dm == 0) rt_exact++;
                    if (dm <= TOL_MILLI) rt_tol++;
                }
                char px[4][32], pm[32];
                fmt_px(px[0], 32, dx); fmt_px(px[1], 32, dy); fmt_px(px[2], 32, dw); fmt_px(px[3], 32, dh); fmt_px(pm, 32, dm);
                sbs(&rtj, rtj.n ? ",\n    " : "\n    ");
                sbs(&rtj, "{\"caseId\": "); sbj(&rtj, cid);
                sbs(&rtj, ", \"subject\": "); sbj(&rtj, a);
                sbs(&rtj, ", \"reference\": "); sbj(&rtj, b);
                sbf(&rtj, ", \"dxPx\": \"%s\", \"dyPx\": \"%s\", \"dwPx\": \"%s\", \"dhPx\": \"%s\", \"maxDeltaPx\": \"%s\", \"exact\": %s}",
                    px[0], px[1], px[2], px[3], pm, dm == 0 ? "true" : "false");
            }
        }

        for (int r = 0; r < nrefs; r++) {
            PairStat *p = &pairs[r];
            if (!refs[r].doc) continue;
            const JmVal *rn = case_nodes(&refs[r], cid);
            CatStat *cs = cat_of(p, cat);
            if (!rn) {
                p->not_covered++;
                cs->not_covered++;
                continue;
            }
            p->cases++;
            cs->cases++;
            bool ok = true;
            int64_t cmax = 0;
            if (!sn) {
                ok = false;
                add_viol(p, cid, cat, "<case>", MISSING_MILLI, MISSING_MILLI, MISSING_MILLI, MISSING_MILLI, "missing case in subject");
                cmax = MISSING_MILLI;
            } else {
                for (size_t k = 0; k < rn->count; k++) {
                    const char *nid = rn->keys[k];
                    MRect rr = decode_rect(rn->items[k]);
                    if (!rr.ok) continue;
                    p->nodes++;
                    cs->nodes++;
                    const JmVal *snode = jm_get(sn, nid);
                    MRect sr = snode ? decode_rect(snode) : (MRect){0, 0, 0, 0, false};
                    if (!sr.ok) {
                        ok = false;
                        cmax = MISSING_MILLI;
                        add_viol(p, cid, cat, nid, MISSING_MILLI, MISSING_MILLI, MISSING_MILLI, MISSING_MILLI, "missing node in subject");
                        continue;
                    }
                    int64_t dx = iabs64(sr.x - rr.x), dy = iabs64(sr.y - rr.y);
                    int64_t dw = iabs64(sr.w - rr.w), dh = iabs64(sr.h - rr.h);
                    int64_t dm = imax64(imax64(dx, dy), imax64(dw, dh));
                    if (dm > cmax) cmax = dm;
                    if (dx > TOL_MILLI || dy > TOL_MILLI || dw > TOL_MILLI || dh > TOL_MILLI) {
                        ok = false;
                        add_viol(p, cid, cat, nid, dx, dy, dw, dh, "exceeded 1.000px tolerance");
                    }
                }
            }
            if (cmax > p->max_delta) p->max_delta = cmax;
            if (cmax > cs->max_delta) cs->max_delta = cmax;
            if (ok) { p->passed++; cs->passed++; }
            else {
                p->failed++;
                cs->failed++;
                if (p->nfc == p->cfc) {
                    p->cfc = p->cfc ? p->cfc * 2 : 64;
                    p->failed_cases = (char **)realloc(p->failed_cases, p->cfc * sizeof(char *));
                }
                p->failed_cases[p->nfc++] = strdup(cid);
            }
        }
    }

    /* ---- JSON report ---- */
    SB j = {0};
    char tmp[64];
    sbs(&j, "{\n  \"schema\": \"lakeport-windows-oracle-report/1\",\n  \"subject\": "); sbj(&j, subj.name);
    sbs(&j, ",\n  \"subjectPath\": "); sbj(&j, subj.path);
    sbs(&j, ",\n  \"casesPath\": "); sbj(&j, cases_path);
    sbf(&j, ",\n  \"suiteCaseCount\": %zu", cases->count);
    sbs(&j, ",\n  \"suiteNote\": "); sbj(&j, suite_note);
    sbf(&j, ",\n  \"tolerancePx\": \"1.000\",\n  \"toleranceMilli\": %d", TOL_MILLI);
    sbf(&j, ",\n  \"subjectCases\": %d,\n  \"subjectNodes\": %d,\n  \"subjectCaseErrors\": %d", subj_cases, subj_nodes, subj_errors);
    fmt_px(tmp, sizeof(tmp), rt_max);
    sbf(&j, ",\n  \"internalReftests\": {\"pairCount\": %d, \"exactZeroPass\": %d, \"exactZeroFail\": %d, "
            "\"withinTolerancePass\": %d, \"maxDeltaPx\": \"%s\", \"status\": \"%s\", \"pairs\": [%s\n  ]}",
        rt_pairs, rt_exact, rt_pairs - rt_exact, rt_tol, tmp, (rt_pairs > 0 && rt_exact == rt_pairs) ? "pass" : "fail",
        rtj.d ? rtj.d : "");
    sbs(&j, ",\n  \"pairs\": [");
    for (int r = 0; r < nrefs; r++) {
        PairStat *p = &pairs[r];
        qsort(p->v, p->nv, sizeof(Viol), cmp_viol_desc);
        const char *status = !refs[r].doc ? (refs[r].err[0] ? refs[r].err : "missing_input")
                                          : (p->failed == 0 && p->cases > 0 ? "pass" : "fail");
        fmt_px(tmp, sizeof(tmp), p->max_delta);
        sbs(&j, r ? ",\n    {" : "\n    {");
        sbs(&j, "\"name\": "); { char nm[80]; snprintf(nm, sizeof(nm), "%.36s_vs_%.36s", subj.name, refs[r].name); sbj(&j, nm); }
        sbs(&j, ", \"reference\": "); sbj(&j, refs[r].name);
        sbs(&j, ", \"referencePath\": "); sbj(&j, refs[r].path);
        sbs(&j, ", \"referenceNote\": "); sbj(&j, refs[r].note);
        sbs(&j, ", \"referenceEngine\": "); sbj(&j, refs[r].doc ? jm_get_str(refs[r].doc, "engine") : "");
        sbs(&j, ", \"status\": "); sbj(&j, status);
        sbf(&j, ", \"casesChecked\": %d, \"casesNotCoveredByReference\": %d, \"nodesChecked\": %d, \"passedCases\": %d, \"failedCases\": %d, \"maxDeltaPx\": \"%s\"",
            p->cases, p->not_covered, p->nodes, p->passed, p->failed, tmp);
        sbs(&j, ",\n      \"categories\": [");
        for (int k = 0; k < p->ncats; k++) {
            CatStat *c = &p->cats[k];
            fmt_px(tmp, sizeof(tmp), c->max_delta);
            sbf(&j, "%s\n        {\"category\": \"%s\", \"casesChecked\": %d, \"notCovered\": %d, \"nodesChecked\": %d, \"passedCases\": %d, \"failedCases\": %d, \"maxDeltaPx\": \"%s\"}",
                k ? "," : "", c->category, c->cases, c->not_covered, c->nodes, c->passed, c->failed, tmp);
        }
        sbs(&j, "\n      ],\n      \"failedCaseIds\": [");
        for (size_t k = 0; k < p->nfc; k++) { sbs(&j, k ? ", " : ""); sbj(&j, p->failed_cases[k]); }
        sbs(&j, "],\n      \"violations\": [");
        for (size_t k = 0; k < p->nv; k++) {
            Viol *v = &p->v[k];
            char a[32], b[32], c2[32], d[32], m[32];
            fmt_px(a, 32, v->dx); fmt_px(b, 32, v->dy); fmt_px(c2, 32, v->dw); fmt_px(d, 32, v->dh); fmt_px(m, 32, v->dmax);
            sbs(&j, k ? ",\n        " : "\n        ");
            sbs(&j, "{\"caseId\": "); sbj(&j, v->case_id);
            sbs(&j, ", \"category\": "); sbj(&j, v->category);
            sbs(&j, ", \"nodeId\": "); sbj(&j, v->node);
            sbs(&j, ", \"detail\": "); sbj(&j, v->detail);
            sbf(&j, ", \"dxPx\": \"%s\", \"dyPx\": \"%s\", \"dwPx\": \"%s\", \"dhPx\": \"%s\", \"maxDeltaPx\": \"%s\"}", a, b, c2, d, m);
        }
        sbs(&j, p->nv ? "\n      ]}" : "]}");
    }
    sbs(&j, "\n  ]\n}\n");
    FILE *fj = fopen(out_json, "wb");
    if (!fj) { fprintf(stderr, "cannot write %s\n", out_json); return 1; }
    fwrite(j.d, 1, j.n, fj);
    fclose(fj);

    /* ---- Markdown report ---- */
    SB m = {0};
    sbs(&m, "# Lakeport Windows (DirectWrite) Layout Oracle — Comparison Report\n\n");
    sbf(&m, "- **Subject**: `%s` (`%s`)\n", subj.name, subj.path);
    sbf(&m, "- **Suite**: `%s` — %zu cases\n", cases_path, cases->count);
    if (*suite_note) sbf(&m, "- **Suite note**: %s\n", suite_note);
    sbf(&m, "- **Subject coverage**: %d cases, %d nodes, %d case errors\n", subj_cases, subj_nodes, subj_errors);
    sbs(&m, "- **Geometry tolerance**: `|Δx|,|Δy|,|Δw|,|Δh| ≤ 1.000px` per node (exact integer millipixels, CompareOracles.lean parsing)\n\n");
    fmt_px(tmp, sizeof(tmp), rt_max);
    sbs(&m, "## Internal W3C reftest pairs (subject vs itself)\n\n");
    sbf(&m, "| Pairs | Exact 0.000px pass | Exact fail | ≤1.000px pass | Max Δ (px) | Status (exact) |\n| ---: | ---: | ---: | ---: | ---: | :--- |\n| %d | %d | %d | %d | `%s` | `%s` |\n\n",
        rt_pairs, rt_exact, rt_pairs - rt_exact, rt_tol, tmp, (rt_pairs > 0 && rt_exact == rt_pairs) ? "pass" : "fail");
    sbs(&m, "## Pairwise comparisons\n\n| Pair | Status | Cases checked | Not covered by reference | Nodes | Passed | Failed | Max Δ (px) |\n| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |\n");
    for (int r = 0; r < nrefs; r++) {
        PairStat *p = &pairs[r];
        const char *status = !refs[r].doc ? (refs[r].err[0] ? refs[r].err : "missing_input")
                                          : (p->failed == 0 && p->cases > 0 ? "pass" : "fail");
        fmt_px(tmp, sizeof(tmp), p->max_delta);
        sbf(&m, "| `%s_vs_%s` | `%s` | %d | %d | %d | %d | %d | `%s` |\n", subj.name, refs[r].name, status, p->cases,
            p->not_covered, p->nodes, p->passed, p->failed, tmp);
    }
    for (int r = 0; r < nrefs; r++) {
        if (refs[r].note[0]) sbf(&m, "\n> **%s reference note:** %s\n", refs[r].name, refs[r].note);
    }
    for (int r = 0; r < nrefs; r++) {
        PairStat *p = &pairs[r];
        if (!refs[r].doc) continue;
        sbf(&m, "\n## `%s_vs_%s` per category\n\n| Category | Cases | Not covered | Nodes | Passed | Failed | Max Δ (px) |\n| :--- | ---: | ---: | ---: | ---: | ---: | ---: |\n",
            subj.name, refs[r].name);
        for (int k = 0; k < p->ncats; k++) {
            CatStat *c = &p->cats[k];
            fmt_px(tmp, sizeof(tmp), c->max_delta);
            sbf(&m, "| `%s` | %d | %d | %d | %d | %d | `%s` |\n", c->category, c->cases, c->not_covered, c->nodes, c->passed, c->failed, tmp);
        }
        if (p->nv) {
            sbf(&m, "\n### `%s_vs_%s` worst deltas (top 15 node violations)\n\n| Case | Node | Δx | Δy | Δw | Δh | Detail |\n| :--- | :--- | ---: | ---: | ---: | ---: | :--- |\n",
                subj.name, refs[r].name);
            for (size_t k = 0; k < p->nv && k < 15; k++) {
                Viol *v = &p->v[k];
                char a[32], b[32], c2[32], d[32];
                fmt_px(a, 32, v->dx); fmt_px(b, 32, v->dy); fmt_px(c2, 32, v->dw); fmt_px(d, 32, v->dh);
                sbf(&m, "| `%s` | `%s` | %s | %s | %s | %s | %s |\n", v->case_id, v->node, a, b, c2, d, v->detail);
            }
            sbf(&m, "\n### `%s_vs_%s` every failing case (%zu)\n\n", subj.name, refs[r].name, p->nfc);
            for (size_t k = 0; k < p->nfc; k++) sbf(&m, "%s`%s`", k ? ", " : "", p->failed_cases[k]);
            sbs(&m, "\n");
        }
    }
    FILE *fm = fopen(out_md, "wb");
    if (!fm) { fprintf(stderr, "cannot write %s\n", out_md); return 1; }
    fwrite(m.d, 1, m.n, fm);
    fclose(fm);

    for (int r = 0; r < nrefs; r++) {
        PairStat *p = &pairs[r];
        fmt_px(tmp, sizeof(tmp), p->max_delta);
        printf("%s_vs_%s: cases=%d notCovered=%d nodes=%d passed=%d failed=%d maxDelta=%s\n", subj.name, refs[r].name,
               p->cases, p->not_covered, p->nodes, p->passed, p->failed, tmp);
    }
    fmt_px(tmp, sizeof(tmp), rt_max);
    printf("reftests: pairs=%d exact=%d withinTol=%d max=%s\n", rt_pairs, rt_exact, rt_tol, tmp);
    return 0;
}
