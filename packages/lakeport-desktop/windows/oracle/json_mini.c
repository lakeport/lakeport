/*
 * Lakeport Desktop (Windows oracle helpers) — minimal strict JSON DOM reader (C11)
 */
#include "json_mini.h"

#include <stdint.h>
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

static bool push_item(JmVal *v, char *key, JmVal *item, size_t *cap) {
    if (v->count == *cap) {
        size_t ncap = *cap ? *cap * 2 : 8;
        JmVal **ni = (JmVal **)realloc(v->items, ncap * sizeof(JmVal *));
        if (!ni) return false;
        v->items = ni;
        if (v->type == JM_OBJECT) {
            char **nk = (char **)realloc(v->keys, ncap * sizeof(char *));
            if (!nk) return false;
            v->keys = nk;
        }
        *cap = ncap;
    }
    v->items[v->count] = item;
    if (v->type == JM_OBJECT) v->keys[v->count] = key;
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

static char *parse_string_raw(JmParser *p, size_t *out_len) {
    /* p->s[p->pos] == '"' */
    p->pos++;
    size_t start = p->pos;
    size_t cap = 16;
    while (p->pos < p->len && p->s[p->pos] != '"') {
        if (p->s[p->pos] == '\\') p->pos++;
        p->pos++;
        cap++;
    }
    if (p->pos >= p->len) { jm_fail(p, "unterminated string"); return NULL; }
    size_t end = p->pos;
    p->pos++; /* closing quote */
    char *out = (char *)malloc(cap * 4 + 1);
    if (!out) return NULL;
    size_t o = 0;
    for (size_t i = start; i < end; i++) {
        char c = p->s[i];
        if (c != '\\') { out[o++] = c; continue; }
        i++;
        char e = p->s[i];
        switch (e) {
            case '"': out[o++] = '"'; break;
            case '\\': out[o++] = '\\'; break;
            case '/': out[o++] = '/'; break;
            case 'b': out[o++] = '\b'; break;
            case 'f': out[o++] = '\f'; break;
            case 'n': out[o++] = '\n'; break;
            case 'r': out[o++] = '\r'; break;
            case 't': out[o++] = '\t'; break;
            case 'u': {
                if (i + 4 >= end + 1) { free(out); jm_fail(p, "bad \\u escape"); return NULL; }
                uint32_t cp = 0;
                for (int k = 1; k <= 4; k++) {
                    int h = hexval(p->s[i + (size_t)k]);
                    if (h < 0) { free(out); jm_fail(p, "bad \\u hex"); return NULL; }
                    cp = (cp << 4) | (uint32_t)h;
                }
                i += 4;
                if (cp >= 0xD800 && cp <= 0xDBFF && i + 6 < end + 1 && p->s[i + 1] == '\\' && p->s[i + 2] == 'u') {
                    uint32_t lo = 0;
                    bool ok = true;
                    for (int k = 3; k <= 6; k++) {
                        int h = hexval(p->s[i + (size_t)k]);
                        if (h < 0) { ok = false; break; }
                        lo = (lo << 4) | (uint32_t)h;
                    }
                    if (ok && lo >= 0xDC00 && lo <= 0xDFFF) {
                        cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                        i += 6;
                    }
                }
                put_utf8(out, &o, cp);
                break;
            }
            default:
                free(out);
                jm_fail(p, "bad escape");
                return NULL;
        }
    }
    out[o] = '\0';
    if (out_len) *out_len = o;
    return out;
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
        size_t cap = 0;
        p->pos++;
        skip_ws(p);
        if (p->pos < p->len && p->s[p->pos] == '}') { p->pos++; p->depth--; return v; }
        for (;;) {
            skip_ws(p);
            if (p->pos >= p->len || p->s[p->pos] != '"') { jm_fail(p, "expected key"); jm_free(v); return NULL; }
            char *key = parse_string_raw(p, NULL);
            if (!key) { jm_free(v); return NULL; }
            skip_ws(p);
            if (p->pos >= p->len || p->s[p->pos] != ':') { free(key); jm_fail(p, "expected ':'"); jm_free(v); return NULL; }
            p->pos++;
            JmVal *item = parse_value(p);
            if (!item) { free(key); jm_free(v); return NULL; }
            if (!push_item(v, key, item, &cap)) { free(key); jm_free(item); jm_free(v); return NULL; }
            skip_ws(p);
            if (p->pos < p->len && p->s[p->pos] == ',') { p->pos++; continue; }
            if (p->pos < p->len && p->s[p->pos] == '}') { p->pos++; break; }
            jm_fail(p, "expected ',' or '}'");
            jm_free(v);
            return NULL;
        }
    } else if (c == '[') {
        v = new_val(JM_ARRAY);
        size_t cap = 0;
        p->pos++;
        skip_ws(p);
        if (p->pos < p->len && p->s[p->pos] == ']') { p->pos++; p->depth--; return v; }
        for (;;) {
            JmVal *item = parse_value(p);
            if (!item) { jm_free(v); return NULL; }
            if (!push_item(v, NULL, item, &cap)) { jm_free(item); jm_free(v); return NULL; }
            skip_ws(p);
            if (p->pos < p->len && p->s[p->pos] == ',') { p->pos++; continue; }
            if (p->pos < p->len && p->s[p->pos] == ']') { p->pos++; break; }
            jm_fail(p, "expected ',' or ']'");
            jm_free(v);
            return NULL;
        }
    } else if (c == '"') {
        v = new_val(JM_STRING);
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
        while (p->pos < p->len) {
            char d = p->s[p->pos];
            if ((d >= '0' && d <= '9') || d == '.' || d == 'e' || d == 'E' || d == '+' || d == '-') p->pos++;
            else break;
        }
        v = new_val(JM_NUMBER);
        size_t n = p->pos - start;
        v->str = (char *)malloc(n + 1);
        memcpy(v->str, p->s + start, n);
        v->str[n] = '\0';
        v->str_len = n;
        char *endp = NULL;
        v->num = strtod(v->str, &endp);
        if (!endp || *endp != '\0') { jm_fail(p, "bad number"); jm_free(v); return NULL; }
    } else {
        jm_fail(p, "unexpected character");
        return NULL;
    }
    p->depth--;
    return v;
}

JmVal *jm_parse(const char *text, size_t len, char *err, size_t err_cap) {
    if (err && err_cap) err[0] = '\0';
    JmParser p = { text, len, 0, err, err_cap, 0 };
    /* Skip UTF-8 BOM */
    if (len >= 3 && (unsigned char)text[0] == 0xEF && (unsigned char)text[1] == 0xBB && (unsigned char)text[2] == 0xBF) p.pos = 3;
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
    free(v->str);
    free(v);
}

char *jm_read_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
    long sz = ftell(f);
    if (sz < 0) { fclose(f); return NULL; }
    rewind(f);
    char *buf = (char *)malloc((size_t)sz + 1);
    if (!buf) { fclose(f); return NULL; }
    size_t rd = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    buf[rd] = '\0';
    if (out_len) *out_len = rd;
    return buf;
}

const JmVal *jm_get(const JmVal *obj, const char *key) {
    if (!obj || obj->type != JM_OBJECT) return NULL;
    for (size_t i = 0; i < obj->count; i++) {
        if (strcmp(obj->keys[i], key) == 0) return obj->items[i];
    }
    return NULL;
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
    if (v->type == JM_STRING) {
        char *endp = NULL;
        double d = strtod(v->str, &endp);
        if (endp && endp != v->str) return d;
    }
    return def;
}

bool jm_is_true(const JmVal *v) {
    if (!v) return false;
    if (v->type == JM_TRUE) return true;
    if (v->type == JM_STRING) return strcmp(v->str, "true") == 0;
    if (v->type == JM_NUMBER) return v->num != 0.0;
    return false;
}

bool jm_get_bool(const JmVal *obj, const char *key, bool def) {
    const JmVal *v = jm_get(obj, key);
    if (!v || v->type == JM_NULL) return def;
    return jm_is_true(v);
}
