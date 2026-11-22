/*
 * Shared pure-C11 implementation for CSS Generated Content Level 3 & CSS Lists/Counters Level 3.
 * Included by lp_native_pure.c.
 */
#include "lp_generated_content_native.h"

#include <stdlib.h>
#include <string.h>

void lp_content_value_free(LpContentValue *cv) {
    if (!cv) return;
    if (cv->items) {
        for (size_t i = 0; i < cv->item_count; i++) {
            free(cv->items[i].text);
            free(cv->items[i].secondary);
            free(cv->items[i].counter_style_name);
        }
        free(cv->items);
    }
    cv->items = NULL;
    cv->item_count = 0;
    cv->mode = LP_CONTENT_NORMAL;
}

void lp_quotes_value_free(LpQuotesValue *qv) {
    if (!qv) return;
    if (qv->pairs) {
        for (size_t i = 0; i < qv->pair_count; i++) {
            free(qv->pairs[i].open_str);
            free(qv->pairs[i].close_str);
        }
        free(qv->pairs);
    }
    qv->pairs = NULL;
    qv->pair_count = 0;
    qv->mode = LP_QUOTES_AUTO;
}

void lp_counter_op_list_free(LpCounterOpList *cl) {
    if (!cl) return;
    if (cl->ops) {
        for (size_t i = 0; i < cl->op_count; i++) {
            free(cl->ops[i].name);
        }
        free(cl->ops);
    }
    cl->ops = NULL;
    cl->op_count = 0;
}

void lp_counter_state_init(LpCounterState *st) {
    if (!st) return;
    memset(st, 0, sizeof(*st));
}

void lp_counter_state_free(LpCounterState *st) {
    if (!st) return;
    if (st->entries) {
        for (size_t i = 0; i < st->count; i++) {
            free(st->entries[i].name);
        }
        free(st->entries);
    }
    memset(st, 0, sizeof(*st));
}

static char *lp_gc_strdup(const char *s) {
    if (!s) return NULL;
    size_t n = strlen(s);
    char *out = (char *)malloc(n + 1);
    if (!out) return NULL;
    memcpy(out, s, n + 1);
    return out;
}

static bool lp_counter_state_push(LpCounterState *st, const char *name, int32_t value, int depth, bool reversed) {
    if (!st || !name || !*name) return false;
    if (st->count >= st->cap) {
        size_t ncap = st->cap ? st->cap * 2 : 16;
        if (ncap > 65536) return false;
        LpCounterEntry *ne = (LpCounterEntry *)realloc(st->entries, ncap * sizeof(LpCounterEntry));
        if (!ne) return false;
        st->entries = ne;
        st->cap = ncap;
    }
    char *dup = lp_gc_strdup(name);
    if (!dup) return false;
    st->entries[st->count].name = dup;
    st->entries[st->count].value = value;
    st->entries[st->count].depth = depth;
    st->entries[st->count].reversed = reversed;
    st->count++;
    return true;
}

static LpCounterEntry *lp_counter_state_find_innermost(LpCounterState *st, const char *name) {
    if (!st || !name) return NULL;
    for (size_t i = st->count; i > 0; i--) {
        if (strcmp(st->entries[i - 1].name, name) == 0) {
            return &st->entries[i - 1];
        }
    }
    return NULL;
}

static LpCounterEntry *lp_counter_state_find_at_depth(LpCounterState *st, const char *name, int depth) {
    if (!st || !name) return NULL;
    for (size_t i = st->count; i > 0; i--) {
        if (st->entries[i - 1].depth == depth && strcmp(st->entries[i - 1].name, name) == 0) {
            return &st->entries[i - 1];
        }
    }
    return NULL;
}

bool lp_counter_state_apply_ops(LpCounterState *st,
                                int depth,
                                const LpCounterOpList *reset,
                                const LpCounterOpList *set,
                                const LpCounterOpList *inc,
                                bool implicit_list_item) {
    if (!st) return false;
    /* CSS Lists 3 §5.3: processing order is counter-reset -> counter-increment -> counter-set. */
    if (reset) {
        for (size_t i = 0; i < reset->op_count; i++) {
            const LpCounterOp *op = &reset->ops[i];
            if (!op->name || !*op->name) continue;
            LpCounterEntry *same = lp_counter_state_find_at_depth(st, op->name, depth);
            if (same) {
                same->value = op->value;
                same->reversed = op->reversed;
            } else {
                if (!lp_counter_state_push(st, op->name, op->value, depth, op->reversed)) return false;
            }
        }
    }
    bool has_explicit_list_item_inc = false;
    if (inc) {
        for (size_t i = 0; i < inc->op_count; i++) {
            const LpCounterOp *op = &inc->ops[i];
            if (!op->name || !*op->name) continue;
            if (strcmp(op->name, "list-item") == 0) has_explicit_list_item_inc = true;
            LpCounterEntry *e = lp_counter_state_find_innermost(st, op->name);
            if (e) {
                /* Signed 32-bit wrap-safe addition via int64_t clamp */
                int64_t sum = (int64_t)e->value + (int64_t)op->value;
                if (sum > INT32_MAX) sum = INT32_MAX;
                else if (sum < INT32_MIN) sum = INT32_MIN;
                e->value = (int32_t)sum;
            } else {
                if (!lp_counter_state_push(st, op->name, op->value, depth, false)) return false;
            }
        }
    }
    if (implicit_list_item && !has_explicit_list_item_inc) {
        LpCounterEntry *e = lp_counter_state_find_innermost(st, "list-item");
        if (e) {
            int32_t delta = e->reversed ? -1 : 1;
            int64_t sum = (int64_t)e->value + (int64_t)delta;
            if (sum > INT32_MAX) sum = INT32_MAX;
            else if (sum < INT32_MIN) sum = INT32_MIN;
            e->value = (int32_t)sum;
        } else {
            if (!lp_counter_state_push(st, "list-item", 1, depth, false)) return false;
        }
    }
    if (set) {
        for (size_t i = 0; i < set->op_count; i++) {
            const LpCounterOp *op = &set->ops[i];
            if (!op->name || !*op->name) continue;
            LpCounterEntry *e = lp_counter_state_find_innermost(st, op->name);
            if (e) {
                e->value = op->value;
            } else {
                if (!lp_counter_state_push(st, op->name, op->value, depth, false)) return false;
            }
        }
    }
    return true;
}

void lp_counter_state_pop_deeper_than(LpCounterState *st, int depth) {
    if (!st) return;
    size_t write = 0;
    for (size_t i = 0; i < st->count; i++) {
        if (st->entries[i].depth > depth) {
            free(st->entries[i].name);
        } else {
            if (write != i) st->entries[write] = st->entries[i];
            write++;
        }
    }
    st->count = write;
}

bool lp_counter_state_value(const LpCounterState *st, const char *name, int32_t *out_val) {
    if (out_val) *out_val = 0;
    if (!st || !name || !*name) return false;
    for (size_t i = st->count; i > 0; i--) {
        if (strcmp(st->entries[i - 1].name, name) == 0) {
            if (out_val) *out_val = st->entries[i - 1].value;
            return true;
        }
    }
    return false;
}

static size_t lp_gc_append(char *out, size_t cap, size_t pos, const char *s) {
    if (!s) return pos;
    while (*s) {
        if (pos + 1 < cap) out[pos] = *s;
        pos++;
        s++;
    }
    if (cap > 0) out[pos < cap ? pos : cap - 1] = '\0';
    return pos;
}

size_t lp_counter_state_format_single(const LpCounterState *st,
                                      const char *name,
                                      LpListStyleType style,
                                      char *out,
                                      size_t out_cap) {
    if (!out || out_cap == 0) return 0;
    out[0] = '\0';
    int32_t val = 0;
    (void)lp_counter_state_value(st, name, &val);
    return lp_list_format_counter(style, val, out, out_cap);
}

size_t lp_counter_state_format_nested(const LpCounterState *st,
                                      const char *name,
                                      const char *sep,
                                      LpListStyleType style,
                                      char *out,
                                      size_t out_cap) {
    if (!out || out_cap == 0) return 0;
    out[0] = '\0';
    if (!name || !*name) return 0;
    size_t pos = 0;
    size_t matches = 0;
    if (st) {
        for (size_t i = 0; i < st->count; i++) {
            if (strcmp(st->entries[i].name, name) != 0) continue;
            if (matches > 0 && sep && *sep) {
                pos = lp_gc_append(out, out_cap, pos, sep);
            }
            char buf[64];
            lp_list_format_counter(style, st->entries[i].value, buf, sizeof(buf));
            pos = lp_gc_append(out, out_cap, pos, buf);
            matches++;
        }
    }
    if (matches == 0) {
        /* CSS Lists 3 §5.4: referencing a counter not in scope instantiates it at 0. */
        char buf[64];
        lp_list_format_counter(style, 0, buf, sizeof(buf));
        pos = lp_gc_append(out, out_cap, pos, buf);
    }
    return pos;
}

size_t lp_counter_state_format_single_cs(const LpCounterState *st,
                                         const LpCounterStyleRegistry *reg,
                                         const char *name,
                                         LpListStyleType style,
                                         const char *custom_or_symbols,
                                         char *out,
                                         size_t out_cap) {
    if (!out || out_cap == 0) return 0;
    out[0] = '\0';
    int32_t val = 0;
    (void)lp_counter_state_value(st, name, &val);
    return lp_counter_style_format_counter(reg, style, custom_or_symbols, val, out, out_cap);
}

size_t lp_counter_state_format_nested_cs(const LpCounterState *st,
                                         const LpCounterStyleRegistry *reg,
                                         const char *name,
                                         const char *sep,
                                         LpListStyleType style,
                                         const char *custom_or_symbols,
                                         char *out,
                                         size_t out_cap) {
    if (!out || out_cap == 0) return 0;
    out[0] = '\0';
    if (!name || !*name) return 0;
    size_t pos = 0;
    size_t matches = 0;
    if (st) {
        for (size_t i = 0; i < st->count; i++) {
            if (strcmp(st->entries[i].name, name) != 0) continue;
            if (matches > 0 && sep && *sep) {
                pos = lp_gc_append(out, out_cap, pos, sep);
            }
            char buf[256];
            lp_counter_style_format_counter(reg, style, custom_or_symbols,
                                            st->entries[i].value, buf, sizeof(buf));
            pos = lp_gc_append(out, out_cap, pos, buf);
            matches++;
        }
    }
    if (matches == 0) {
        char buf[256];
        lp_counter_style_format_counter(reg, style, custom_or_symbols, 0, buf, sizeof(buf));
        pos = lp_gc_append(out, out_cap, pos, buf);
    }
    return pos;
}

const char *lp_quotes_next_open(const LpQuotesValue *q, int *quote_depth) {
    int d = quote_depth ? *quote_depth : 0;
    if (d < 0) d = 0;
    if (quote_depth) *quote_depth = d + 1;
    if (!q || q->mode == LP_QUOTES_AUTO || (q->mode == LP_QUOTES_PAIRS && q->pair_count == 0)) {
        return d == 0 ? "\xE2\x80\x9C" : "\xE2\x80\x98"; /* U+201C “ / U+2018 ‘ */
    }
    if (q->mode == LP_QUOTES_NONE) return "";
    size_t idx = (size_t)d < q->pair_count ? (size_t)d : (q->pair_count - 1);
    return q->pairs[idx].open_str ? q->pairs[idx].open_str : "";
}

const char *lp_quotes_next_close(const LpQuotesValue *q, int *quote_depth) {
    int d = (quote_depth && *quote_depth > 0) ? (*quote_depth - 1) : 0;
    if (quote_depth) *quote_depth = d;
    if (!q || q->mode == LP_QUOTES_AUTO || (q->mode == LP_QUOTES_PAIRS && q->pair_count == 0)) {
        return d == 0 ? "\xE2\x80\x9D" : "\xE2\x80\x99"; /* U+201D ” / U+2019 ’ */
    }
    if (q->mode == LP_QUOTES_NONE) return "";
    size_t idx = (size_t)d < q->pair_count ? (size_t)d : (q->pair_count - 1);
    return q->pairs[idx].close_str ? q->pairs[idx].close_str : "";
}
