/*
 * Lakeport Desktop (Windows oracle helpers) — minimal strict JSON DOM reader (C11)
 */
#include "json_mini.h"

#include <stdint.h>
#include <math.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    const char *s;
    size_t      len;
    size_t      pos;
    char       *err;
    size_t      err_cap;
    int         depth;
} JmParser;

static void jm_fail(JmParser *p, const char *msg) {
    if (p->err && p->err_cap && !p->err[0]) {
        snprintf(p->err, p->err_cap, "json: %s at byte %zu", msg, p->pos);
    }
}

static void skip_ws(JmParser *p) {
    while (p->pos < p->len) {
        char c = p->s[p->pos];
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r') p->pos++;
        else break;
    }
}

static JmVal *new_val(JmType t) {
    JmVal *v = (JmVal *)calloc(1, sizeof(JmVal));
    if (v) v->type = t;
    return v;
}

static bool push_item(JmVal *v, char *key, size_t key_len, JmVal *item, size_t *cap) {
    if (v->count == *cap) {
        if (*cap > SIZE_MAX / 2) return false;
        size_t ncap = *cap ? *cap * 2 : 8;
        if (ncap > SIZE_MAX / sizeof(JmVal *) || ncap > SIZE_MAX / sizeof(char *) || ncap > SIZE_MAX / sizeof(size_t)) return false;
        JmVal **ni = (JmVal **)realloc(v->items, ncap * sizeof(JmVal *));
        if (!ni) return false;
        v->items = ni;
        if (v->type == JM_OBJECT) {
            char **nk = (char **)realloc(v->keys, ncap * sizeof(char *));
            if (!nk) return false;
            v->keys = nk;
            size_t *nl = (size_t *)realloc(v->key_lens, ncap * sizeof(size_t));
            if (!nl) return false;
            v->key_lens = nl;
        }
        *cap = ncap;
    }
    v->items[v->count] = item;
    if (v->type == JM_OBJECT) { v->keys[v->count] = key; v->key_lens[v->count] = key_len; }
    v->count++;
    return true;
}

static int hexval(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static void put_utf8(char *out, size_t *o, uint32_t cp) {
    if (cp < 0x80) {
        out[(*o)++] = (char)cp;
    } else if (cp < 0x800) {
        out[(*o)++] = (char)(0xC0 | (cp >> 6));
        out[(*o)++] = (char)(0x80 | (cp & 0x3F));
    } else if (cp < 0x10000) {
        out[(*o)++] = (char)(0xE0 | (cp >> 12));
        out[(*o)++] = (char)(0x80 | ((cp >> 6) & 0x3F));
        out[(*o)++] = (char)(0x80 | (cp & 0x3F));
    } else {
        out[(*o)++] = (char)(0xF0 | (cp >> 18));
        out[(*o)++] = (char)(0x80 | ((cp >> 12) & 0x3F));
        out[(*o)++] = (char)(0x80 | ((cp >> 6) & 0x3F));
        out[(*o)++] = (char)(0x80 | (cp & 0x3F));
    }
}

static bool read_hex(JmParser *p, uint32_t *cp) {
    if (p->len - p->pos < 4) return false;
    *cp = 0;
    for (int k = 0; k < 4; k++) {
        int h = hexval(p->s[p->pos++]);
        if (h < 0) return false;
        *cp = (*cp << 4) | (uint32_t)h;
    }
    return true;
}

static char *parse_string_raw(JmParser *p, size_t *out_len) {
    size_t start = ++p->pos, end = start;
    /* Decoding never expands beyond source bytes. Find a bounded allocation. */
    while (end < p->len && p->s[end] != '"') {
        if (p->s[end++] == '\\' && end < p->len) end++;
    }
    if (end == p->len) { jm_fail(p, "unterminated string"); return NULL; }
    char *out = (char *)malloc(end - start + 1);
    if (!out) { jm_fail(p, "out of memory"); return NULL; }
    size_t o = 0;
    while (p->pos < end) {
        unsigned char c = (unsigned char)p->s[p->pos++];
        if (c < 0x20) goto invalid;
        if (c == '\\') {
            char e = p->s[p->pos++];
            switch (e) {
                case '"': case '\\': case '/': out[o++] = e; break;
                case 'b': out[o++] = '\b'; break;
                case 'f': out[o++] = '\f'; break;
                case 'n': out[o++] = '\n'; break;
                case 'r': out[o++] = '\r'; break;
                case 't': out[o++] = '\t'; break;
                case 'u': {
                    uint32_t cp, lo;
                    if (end - p->pos < 4 || !read_hex(p, &cp)) goto invalid;
                    if (cp >= 0xD800 && cp <= 0xDBFF) {
                        if (end - p->pos < 6 || p->s[p->pos] != '\\' || p->s[p->pos+1] != 'u') goto invalid;
                        p->pos += 2;
                        if (!read_hex(p, &lo) || lo < 0xDC00 || lo > 0xDFFF) goto invalid;
                        cp = 0x10000 + ((cp - 0xD800) << 10) + lo - 0xDC00;
                    } else if (cp >= 0xDC00 && cp <= 0xDFFF) goto invalid;
                    put_utf8(out, &o, cp); break;
                }
                default: goto invalid;
            }
        } else if (c < 0x80) out[o++] = (char)c;
        else {
            size_t n; uint32_t cp, min;
            if (c >= 0xC2 && c <= 0xDF) { n=1; cp=c&31; min=0x80; }
            else if (c >= 0xE0 && c <= 0xEF) { n=2; cp=c&15; min=0x800; }
            else if (c >= 0xF0 && c <= 0xF4) { n=3; cp=c&7; min=0x10000; }
            else goto invalid;
            if (end - p->pos < n) goto invalid;
            for (size_t i=0; i<n; i++) {
                unsigned char d=(unsigned char)p->s[p->pos++];
                if ((d&0xC0)!=0x80) goto invalid;
                cp=(cp<<6)|(d&63);
            }
            if (cp<min || cp>0x10FFFF || (cp>=0xD800 && cp<=0xDFFF)) goto invalid;
            put_utf8(out, &o, cp);
        }
    }
    p->pos++;
    out[o]=0; *out_len=o; return out;
invalid:
    free(out); jm_fail(p, "invalid string or UTF-8"); return NULL;
}

static JmVal *parse_value(JmParser *p);

static JmVal *parse_value(JmParser *p) {
    skip_ws(p);
    if (p->pos >= p->len) { jm_fail(p, "unexpected end"); return NULL; }
    if (++p->depth > 256) { jm_fail(p, "nesting too deep"); return NULL; }
    char c = p->s[p->pos];
    JmVal *v = NULL;
    if (c == '{') {
        v = new_val(JM_OBJECT);
        if (!v) goto oom;
        size_t cap = 0;
        p->pos++;
        skip_ws(p);
        if (p->pos < p->len && p->s[p->pos] == '}') { p->pos++; p->depth--; return v; }
        for (;;) {
            skip_ws(p);
            if (p->pos >= p->len || p->s[p->pos] != '"') { jm_fail(p, "expected key"); jm_free(v); return NULL; }
            size_t key_len;
            char *key = parse_string_raw(p, &key_len);
            if (!key) { jm_free(v); return NULL; }
            if (jm_get_n(v, key, key_len)) { free(key); jm_free(v); jm_fail(p, "duplicate key"); return NULL; }
            skip_ws(p);
            if (p->pos >= p->len || p->s[p->pos] != ':') { free(key); jm_fail(p, "expected ':'"); jm_free(v); return NULL; }
            p->pos++;
            JmVal *item = parse_value(p);
            if (!item) { free(key); jm_free(v); return NULL; }
            if (!push_item(v, key, key_len, item, &cap)) { free(key); jm_free(item); jm_free(v); goto oom; }
            skip_ws(p);
            if (p->pos < p->len && p->s[p->pos] == ',') { p->pos++; continue; }
            if (p->pos < p->len && p->s[p->pos] == '}') { p->pos++; break; }
            jm_fail(p, "expected ',' or '}'");
            jm_free(v);
            return NULL;
        }
    } else if (c == '[') {
        v = new_val(JM_ARRAY);
        if (!v) goto oom;
        size_t cap = 0;
        p->pos++;
        skip_ws(p);
        if (p->pos < p->len && p->s[p->pos] == ']') { p->pos++; p->depth--; return v; }
        for (;;) {
            JmVal *item = parse_value(p);
            if (!item) { jm_free(v); return NULL; }
            if (!push_item(v, NULL, 0, item, &cap)) { jm_free(item); jm_free(v); goto oom; }
            skip_ws(p);
            if (p->pos < p->len && p->s[p->pos] == ',') { p->pos++; continue; }
            if (p->pos < p->len && p->s[p->pos] == ']') { p->pos++; break; }
            jm_fail(p, "expected ',' or ']'");
            jm_free(v);
            return NULL;
        }
    } else if (c == '"') {
        v = new_val(JM_STRING);
        if (!v) goto oom;
        v->str = parse_string_raw(p, &v->str_len);
        if (!v->str) { free(v); return NULL; }
    } else if (c == 't' && p->len - p->pos >= 4 && memcmp(p->s + p->pos, "true", 4) == 0) {
        v = new_val(JM_TRUE);
        p->pos += 4;
    } else if (c == 'f' && p->len - p->pos >= 5 && memcmp(p->s + p->pos, "false", 5) == 0) {
        v = new_val(JM_FALSE);
        p->pos += 5;
    } else if (c == 'n' && p->len - p->pos >= 4 && memcmp(p->s + p->pos, "null", 4) == 0) {
        v = new_val(JM_NULL);
        p->pos += 4;
    } else if (c == '-' || (c >= '0' && c <= '9')) {
        size_t start = p->pos;
        if (p->s[p->pos] == '-') p->pos++;
        if (p->pos == p->len) goto bad_number;
        if (p->s[p->pos] == '0') p->pos++;
        else {
            if (p->s[p->pos] < '1' || p->s[p->pos] > '9') goto bad_number;
            do { p->pos++; } while (p->pos < p->len && p->s[p->pos] >= '0' && p->s[p->pos] <= '9');
        }
        if (p->pos < p->len && p->s[p->pos] == '.') {
            p->pos++;
            size_t digits = p->pos;
            while (p->pos < p->len && p->s[p->pos] >= '0' && p->s[p->pos] <= '9') p->pos++;
            if (digits == p->pos) goto bad_number;
        }
        if (p->pos < p->len && (p->s[p->pos] == 'e' || p->s[p->pos] == 'E')) {
            p->pos++;
            if (p->pos < p->len && (p->s[p->pos] == '+' || p->s[p->pos] == '-')) p->pos++;
            size_t digits = p->pos;
            while (p->pos < p->len && p->s[p->pos] >= '0' && p->s[p->pos] <= '9') p->pos++;
            if (digits == p->pos) goto bad_number;
        }
        v = new_val(JM_NUMBER);
        if (!v) goto oom;
        size_t n = p->pos - start;
        if (n == SIZE_MAX) { jm_free(v); goto oom; }
        v->str = (char *)malloc(n + 1);
        if (!v->str) { jm_free(v); goto oom; }
        memcpy(v->str, p->s + start, n);
        v->str[n] = '\0';
        v->str_len = n;
        char *endp = NULL;
        errno = 0;
        v->num = strtod(v->str, &endp);
        if (!endp || *endp != '\0' || !isfinite(v->num) || errno == ERANGE) { jm_fail(p, "bad number"); jm_free(v); return NULL; }
    } else {
        jm_fail(p, "unexpected character");
        return NULL;
    }
    if (!v) goto oom;
    p->depth--;
    return v;
bad_number:
    jm_fail(p, "bad number"); return NULL;
oom:
    jm_fail(p, "out of memory or capacity overflow"); return NULL;
}

JmVal *jm_parse(const char *text, size_t len, char *err, size_t err_cap) {
    if (err && err_cap) err[0] = '\0';
    JmParser p = { text, len, 0, err, err_cap, 0 };
    if (!text || len == SIZE_MAX) { jm_fail(&p, "invalid input span"); return NULL; }
    JmVal *v = parse_value(&p);
    if (!v) return NULL;
    skip_ws(&p);
    if (p.pos != p.len) {
        jm_fail(&p, "trailing data");
        jm_free(v);
        return NULL;
    }
    return v;
}

void jm_free(JmVal *v) {
    if (!v) return;
    for (size_t i = 0; i < v->count; i++) {
        jm_free(v->items[i]);
        if (v->keys) free(v->keys[i]);
    }
    free(v->items);
    free(v->keys);
    free(v->key_lens);
    free(v->str);
    free(v);
}

char *jm_read_file(const char *path, size_t *out_len) {
    if (out_len) *out_len = 0;
    if (!path) return NULL;
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
    long sz = ftell(f);
    if (sz < 0) { fclose(f); return NULL; }
    if ((uintmax_t)sz >= (uintmax_t)SIZE_MAX || fseek(f, 0, SEEK_SET) != 0) { fclose(f); return NULL; }
    char *buf = (char *)malloc((size_t)sz + 1);
    if (!buf) { fclose(f); return NULL; }
    size_t rd = fread(buf, 1, (size_t)sz, f);
    bool ok = rd == (size_t)sz && !ferror(f);
    if (ok) { int extra = fgetc(f); ok = extra == EOF && !ferror(f); }
    if (fclose(f) != 0) ok = false;
    if (!ok) { free(buf); return NULL; }
    buf[rd] = 0;
    if (out_len) *out_len = rd;
    return buf;
}

const JmVal *jm_get_n(const JmVal *obj, const char *key, size_t len) {
    if (!obj || obj->type != JM_OBJECT || !key) return NULL;
    for (size_t i = 0; i < obj->count; i++) {
        if (obj->key_lens[i] == len && memcmp(obj->keys[i], key, len) == 0) return obj->items[i];
    }
    return NULL;
}

const JmVal *jm_get(const JmVal *obj, const char *key) {
    return key ? jm_get_n(obj, key, strlen(key)) : NULL;
}

const char *jm_str(const JmVal *v) {
    return (v && v->type == JM_STRING) ? v->str : NULL;
}

const char *jm_get_str(const JmVal *obj, const char *key) {
    return jm_str(jm_get(obj, key));
}

double jm_get_num(const JmVal *obj, const char *key, double def) {
    const JmVal *v = jm_get(obj, key);
    if (!v) return def;
    if (v->type == JM_NUMBER) return v->num;
    return def;
}

bool jm_is_true(const JmVal *v) {
    if (!v) return false;
    if (v->type == JM_TRUE) return true;
    return false;
}

bool jm_get_bool(const JmVal *obj, const char *key, bool def) {
    const JmVal *v = jm_get(obj, key);
    if (!v || (v->type != JM_TRUE && v->type != JM_FALSE)) return def;
    return jm_is_true(v);
}
