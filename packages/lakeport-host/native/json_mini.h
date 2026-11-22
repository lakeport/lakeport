/*
 * Lakeport Desktop (Windows oracle helpers) — minimal strict JSON DOM reader (C11, no dependencies)
 *
 * Used by windows/oracle_main.c (reads cases.json + lpcss manifest) and
 * windows/oracle/compare_windows_oracle.c (reads oracle result files). Object member order is
 * preserved. Numbers are kept both as double and as their exact source text so comparators can do
 * exact decimal (millipixel) arithmetic without binary rounding.
 */
#ifndef LAKEPORT_JSON_MINI_H
#define LAKEPORT_JSON_MINI_H

#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    JM_NULL = 0,
    JM_FALSE,
    JM_TRUE,
    JM_NUMBER,
    JM_STRING,
    JM_ARRAY,
    JM_OBJECT
} JmType;

typedef struct JmVal JmVal;
struct JmVal {
    JmType  type;
    double  num;
    char   *str;      /* JM_STRING: decoded UTF-8; JM_NUMBER: source text */
    size_t  str_len;
    JmVal **items;    /* JM_ARRAY items or JM_OBJECT values */
    char  **keys;     /* JM_OBJECT keys (same count as items) */
    size_t *key_lens; /* Exact decoded byte lengths; embedded NUL is preserved. */
    size_t  count;
};

/* Strict UTF-8 JSON; rejects BOM, duplicate decoded keys, out-of-range doubles,
 * and value nesting beyond 256. No Unicode normalization. NULL on failure.
 * str/keys are terminated for convenience; use lengths for exact bytes. */
JmVal      *jm_parse(const char *text, size_t len, char *err, size_t err_cap);
void        jm_free(JmVal *v);
/* Reads a whole file into a NUL-terminated buffer (caller frees). */
char       *jm_read_file(const char *path, size_t *out_len);

const JmVal *jm_get_n(const JmVal *obj, const char *key, size_t len);
const JmVal *jm_get(const JmVal *obj, const char *key);           /* NULL if absent / not object */
/* String convenience accessors preserve bytes, including NUL; consumers must
 * use str_len or explicitly reject NUL before passing to C-string APIs.
 * Numeric/bool helpers accept only matching JSON types (no coercion). */
const char  *jm_str(const JmVal *v);                              /* NULL unless string */
const char  *jm_get_str(const JmVal *obj, const char *key);
double       jm_get_num(const JmVal *obj, const char *key, double def);
bool         jm_get_bool(const JmVal *obj, const char *key, bool def);
bool         jm_is_true(const JmVal *v);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_JSON_MINI_H */
