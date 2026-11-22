/*
 * Shared pure-C11 CSS Generated Content Level 3 & CSS Lists/Counters Level 3 helpers.
 * Included by Linux, Windows, Android (JNI/NDK), and Apple (CLakeportLP2).
 */
#ifndef LAKEPORT_LP_GENERATED_CONTENT_NATIVE_H
#define LAKEPORT_LP_GENERATED_CONTENT_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "lp_list_table_native.h"
#include "lp_counter_style_native.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    LP_CONTENT_NORMAL = 0, /* initial value: no generated box on ::before/::after */
    LP_CONTENT_NONE,       /* explicitly suppresses generated box */
    LP_CONTENT_LIST        /* 1+ evaluated content items */
} LpContentMode;

typedef enum {
    LP_CONTENT_ITEM_STRING = 0,    /* literal UTF-8 string (may be "") */
    LP_CONTENT_ITEM_ATTR,          /* attr(name [, fallback]) */
    LP_CONTENT_ITEM_COUNTER,       /* counter(name [, style]) */
    LP_CONTENT_ITEM_COUNTERS,      /* counters(name, sep [, style]) */
    LP_CONTENT_ITEM_OPEN_QUOTE,    /* open-quote */
    LP_CONTENT_ITEM_CLOSE_QUOTE,   /* close-quote */
    LP_CONTENT_ITEM_NO_OPEN_QUOTE, /* no-open-quote */
    LP_CONTENT_ITEM_NO_CLOSE_QUOTE /* no-close-quote */
} LpContentItemKind;

typedef struct {
    LpContentItemKind kind;
    char             *text;               /* string literal, attr name, or counter name (owned) */
    char             *secondary;          /* counters() separator or attr() fallback (owned, nullable) */
    LpListStyleType   counter_style;      /* for COUNTER / COUNTERS (default LP_LIST_STYLE_DECIMAL) */
    char             *counter_style_name; /* custom @counter-style name or symbols(...) raw expr (owned, nullable) */
} LpContentItem;

typedef struct {
    LpContentMode  mode;
    LpContentItem *items;
    size_t         item_count;
} LpContentValue;

typedef enum {
    LP_QUOTES_AUTO = 0, /* language-appropriate typographic quotes (“ ” ‘ ’) */
    LP_QUOTES_NONE,     /* produces empty string for open/close-quote while updating quote depth */
    LP_QUOTES_PAIRS     /* explicit list of (open, close) string pairs */
} LpQuotesMode;

typedef struct {
    char *open_str;
    char *close_str;
} LpQuotePair;

typedef struct {
    LpQuotesMode mode;
    LpQuotePair *pairs;
    size_t       pair_count;
} LpQuotesValue;

typedef struct {
    char    *name;     /* counter identifier (owned) */
    int32_t  value;    /* reset initial (default 0), set value (default 0), or increment delta (default 1) */
    bool     reversed; /* reversed(name) in counter-reset */
} LpCounterOp;

typedef struct {
    LpCounterOp *ops;
    size_t       op_count;
} LpCounterOpList;

/* Owned value teardown helpers (safe on zero-initialized structs). */
void lp_content_value_free(LpContentValue *cv);
void lp_quotes_value_free(LpQuotesValue *qv);
void lp_counter_op_list_free(LpCounterOpList *cl);

/* Document-order CSS Lists 3 counter scope stack & CSS Content 3 quote nesting depth. */
typedef struct {
    char   *name;
    int32_t value;
    int     depth;
    bool    reversed;
} LpCounterEntry;

typedef struct {
    LpCounterEntry *entries;
    size_t          count;
    size_t          cap;
    int             quote_depth;
} LpCounterState;

void   lp_counter_state_init(LpCounterState *st);
void   lp_counter_state_free(LpCounterState *st);
bool   lp_counter_state_apply_ops(LpCounterState *st,
                                  int depth,
                                  const LpCounterOpList *reset,
                                  const LpCounterOpList *set,
                                  const LpCounterOpList *inc,
                                  bool implicit_list_item);
void   lp_counter_state_pop_deeper_than(LpCounterState *st, int depth);
bool   lp_counter_state_value(const LpCounterState *st, const char *name, int32_t *out_val);
size_t lp_counter_state_format_single(const LpCounterState *st,
                                      const char *name,
                                      LpListStyleType style,
                                      char *out,
                                      size_t out_cap);
size_t lp_counter_state_format_nested(const LpCounterState *st,
                                      const char *name,
                                      const char *sep,
                                      LpListStyleType style,
                                      char *out,
                                      size_t out_cap);
size_t lp_counter_state_format_single_cs(const LpCounterState *st,
                                         const LpCounterStyleRegistry *reg,
                                         const char *name,
                                         LpListStyleType style,
                                         const char *custom_or_symbols,
                                         char *out,
                                         size_t out_cap);
size_t lp_counter_state_format_nested_cs(const LpCounterState *st,
                                         const LpCounterStyleRegistry *reg,
                                         const char *name,
                                         const char *sep,
                                         LpListStyleType style,
                                         const char *custom_or_symbols,
                                         char *out,
                                         size_t out_cap);
const char *lp_quotes_next_open(const LpQuotesValue *q, int *quote_depth);
const char *lp_quotes_next_close(const LpQuotesValue *q, int *quote_depth);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_LP_GENERATED_CONTENT_NATIVE_H */
