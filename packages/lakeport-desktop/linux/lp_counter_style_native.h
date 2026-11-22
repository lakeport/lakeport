/*
 * Shared pure-C11 CSS Counter Styles Level 3 (@counter-style & symbols()) engine.
 * Included by Linux, Windows, Android (JNI/NDK), and Apple (CLakeportLP2).
 * Zero painter edits and zero LpLayoutNode ABI edits.
 */
#ifndef LAKEPORT_LP_COUNTER_STYLE_NATIVE_H
#define LAKEPORT_LP_COUNTER_STYLE_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "lp_list_table_native.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    LP_CSYS_SYMBOLIC = 0,   /* default system per CSS Counter Styles 3 §3.1 */
    LP_CSYS_CYCLIC,
    LP_CSYS_FIXED,
    LP_CSYS_ALPHABETIC,
    LP_CSYS_NUMERIC,
    LP_CSYS_ADDITIVE,
    LP_CSYS_EXTENDS
} LpCounterSystem;

typedef enum {
    LP_CS_SPEAK_AUTO = 0,
    LP_CS_SPEAK_BULLETS,
    LP_CS_SPEAK_NUMBERS,
    LP_CS_SPEAK_WORDS,
    LP_CS_SPEAK_SPELL_OUT,
    LP_CS_SPEAK_REF
} LpCounterSpeakAs;

typedef struct {
    int32_t min_val; /* INT32_MIN represents -infinite */
    int32_t max_val; /* INT32_MAX represents +infinite */
} LpCounterRange;

typedef struct {
    int32_t weight;
    char   *symbol;
} LpAdditiveTuple;

typedef struct {
    char             *name;
    LpCounterSystem   system;
    bool              has_system;
    int32_t           fixed_first;
    char             *extends_name;

    char            **symbols;
    size_t            symbol_count;
    bool              has_symbols;

    LpAdditiveTuple  *additive;
    size_t            additive_count;
    bool              has_additive;

    char             *neg_prefix;
    char             *neg_suffix;
    bool              has_negative;

    char             *prefix;
    bool              has_prefix;

    char             *suffix;
    bool              has_suffix;

    LpCounterRange   *ranges;
    size_t            range_count;
    bool              range_auto;
    bool              has_range;

    int32_t           pad_width;
    char             *pad_symbol;
    bool              has_pad;

    char             *fallback;
    bool              has_fallback;

    LpCounterSpeakAs  speak_as;
    char             *speak_as_ref;
    bool              has_speak_as;

    bool              valid;
} LpCounterStyleDef;

typedef struct {
    LpCounterStyleDef *defs;
    size_t             count;
    size_t             cap;
} LpCounterStyleRegistry;

void lp_counter_style_registry_init(LpCounterStyleRegistry *reg);
void lp_counter_style_registry_free(LpCounterStyleRegistry *reg);

/* Parse one @counter-style rule from (name, descriptor prop/val pairs) and append
 * to reg if it forms a valid counter style definition per CSS Counter Styles 3 §3.
 * Invalid definitions are silently ignored (never clobbering earlier valid rules).
 * Returns false only on OOM. */
bool lp_counter_style_registry_add(LpCounterStyleRegistry *reg,
                                   const char *name,
                                   const char *const *desc_props,
                                   const char *const *desc_vals,
                                   size_t desc_count);

/* Returns true if reg contains an active valid @counter-style definition for name
 * (respecting ASCII case-insensitivity for predefined names and case-sensitivity
 * for custom names). */
bool lp_counter_style_registry_has(const LpCounterStyleRegistry *reg, const char *name);

/* Validates CSS Counter Styles 3 §4 anonymous `symbols([<type>]? <string>+)` notation. */
bool lp_counter_style_validate_symbols_fn(const char *raw);

/* Validates a CSS Counter Styles 3 <counter-style-name> (single <custom-ident>,
 * excluding CSS-wide keywords and `none`). */
bool lp_counter_style_is_valid_name_ident(const char *raw);

/* Returns canonical ASCII lowercase name for predefined styles that can be overridden,
 * or NULL for non-overridable / non-predefined names. */
const char *lp_counter_style_predefined_name(LpListStyleType type);

/* Format a counter representation (NO prefix/suffix) for `counter()` / `counters()`.
 * Handles custom @counter-style, overridden predefined styles, symbols(), and built-ins. */
size_t lp_counter_style_format_counter(const LpCounterStyleRegistry *reg,
                                       LpListStyleType type,
                                       const char *custom_or_symbols,
                                       int32_t value,
                                       char *out,
                                       size_t out_cap);

/* Format a full list marker string (prefix + representation + suffix) for `list-style-type`.
 * Returns byte length written (excluding NUL). Sets *out_is_symbolic_bullet to true only
 * for un-overridden disc/circle/square when caller should draw a geometric bullet box. */
size_t lp_counter_style_format_marker(const LpCounterStyleRegistry *reg,
                                      LpListStyleType type,
                                      const char *custom_or_symbols,
                                      int32_t ordinal,
                                      char *out,
                                      size_t out_cap);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_LP_COUNTER_STYLE_NATIVE_H */
