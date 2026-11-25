/*
 * Lakeport Desktop (Linux C11) — PangoCairo Text Measurement, Styled DOM, and Flex/Grid Layout
 */
#define _POSIX_C_SOURCE 200809L

#include "text_pango_native.h"

#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <sys/stat.h>
#include <pango/pangofc-fontmap.h>
#include <dirent.h>
#include <float.h>
#include <fontconfig/fontconfig.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>

/* ==============================================================================================
 * 1. PangoCairo Text Measurer + Fontconfig Custom Fonts + CSS Fonts 4 @font-face
 * ============================================================================================== */

#include "../../lakeport-host/native/native_text_internal.h"
#include <pthread.h>
#include <stdatomic.h>

typedef struct {
    LpFontFaceDesc desc;
    bool           loaded;
    bool           is_local;
    char          *pango_alias; /* unique "__lp_ff_<gen>_<idx>" in private FcConfig */
    char          *temp_path;   /* owned temp file path if loaded from bytes */
} PangoRegisteredFace;

struct PangoProvider {
    PangoLayout *layout;
    atomic_size_t refs;
    FcConfig *config;
    PangoFontMap *map;
    PangoContext *context;
    int base_app_font_count;
    uint64_t face_gen;
    char *temp_dir;
    PangoRegisteredFace *faces;
    const LpFontFaceDesc **face_ptrs;
    bool *face_loaded;
    size_t face_count;
    bool counted_provider;
};

static LpNativeStatus pango_metrics(void *, const LpNativeFontRequest *, LpNativeFontMetrics *, LpNativeError *);
static LpNativeStatus pango_measure(void *, const LpNativeTextRequest *, LpNativeShapedText *, LpNativeError *);
static atomic_uint_fast64_t environment_ids=1;
static atomic_size_t lp_pango_live_providers = 0;
static atomic_bool lp_fc_initialized = false;
static atomic_bool lp_fc_finalized = false;
static pthread_once_t lp_fc_init_once = PTHREAD_ONCE_INIT;
static bool has_font_ext(const char *);

static void lp_pango_fc_atexit(void) {
    if (atomic_load_explicit(&lp_pango_live_providers, memory_order_acquire) != 0) return;
    if (!atomic_load_explicit(&lp_fc_initialized, memory_order_acquire)) return;
    if (!atomic_exchange_explicit(&lp_fc_finalized, true, memory_order_acq_rel)) {
        const char *skip = getenv("LP_SKIP_FC_FINI");
        if (!skip || !*skip || strcmp(skip, "0") == 0) {
            FcFini();
        }
    }
}

static void lp_pango_fc_init_once(void) {
    (void)FcInit();
    atomic_store_explicit(&lp_fc_initialized, true, memory_order_release);
    atexit(lp_pango_fc_atexit);
}

void lp_pango_global_shutdown(void) {
    lp_pango_fc_atexit();
}

void lp_native_text_shutdown(void) {
    if (atomic_load_explicit(&lp_pango_live_providers, memory_order_acquire) != 0) return;
    cairo_debug_reset_static_data();
    lp_pango_global_shutdown();
}

static void pango_clear_font_faces(struct PangoProvider *p) {
    if (!p) return;
    if (p->config) {
        FcFontSet *app_set = FcConfigGetFonts(p->config, FcSetApplication);
        if (app_set && app_set->nfont > p->base_app_font_count) {
            for (int k = p->base_app_font_count; k < app_set->nfont; k++) {
                if (app_set->fonts[k]) FcPatternDestroy(app_set->fonts[k]);
                app_set->fonts[k] = NULL;
            }
            app_set->nfont = p->base_app_font_count;
        }
    }
    for (size_t i = 0; i < p->face_count; i++) {
        if (p->faces[i].temp_path) {
            unlink(p->faces[i].temp_path);
            free(p->faces[i].temp_path);
        }
        free(p->faces[i].pango_alias);
        lp_font_face_desc_free(&p->faces[i].desc);
    }
    free(p->faces); p->faces = NULL;
    free(p->face_ptrs); p->face_ptrs = NULL;
    free(p->face_loaded); p->face_loaded = NULL;
    p->face_count = 0;
}

static bool pango_clone_face_desc(const LpFontFaceDesc *src, LpFontFaceDesc *dst) {
    if (!src || !dst) return false;
    *dst = *src;
    dst->family = NULL;
    dst->srcs = NULL;
    dst->src_count = 0;
    dst->unicode_ranges = NULL;
    dst->unicode_range_count = 0;
    if (src->family) {
        size_t fl = strlen(src->family);
        dst->family = (char *)malloc(fl + 1);
        if (!dst->family) return false;
        memcpy(dst->family, src->family, fl + 1);
    }
    if (src->unicode_range_count > 0 && src->unicode_ranges) {
        dst->unicode_ranges = (LpUnicodeRange *)malloc((size_t)src->unicode_range_count * sizeof(LpUnicodeRange));
        if (!dst->unicode_ranges) { free(dst->family); dst->family = NULL; return false; }
        memcpy(dst->unicode_ranges, src->unicode_ranges, (size_t)src->unicode_range_count * sizeof(LpUnicodeRange));
        dst->unicode_range_count = src->unicode_range_count;
    }
    return true;
}

static void pango_tag_registered_pattern(FcPattern *pat, const char *alias, const LpFontFaceDesc *desc) {
    FcPatternDel(pat, FC_FAMILY);
    FcPatternDel(pat, FC_FAMILYLANG);
    FcPatternDel(pat, FC_FULLNAME);
    FcPatternDel(pat, FC_FULLNAMELANG);
    FcPatternDel(pat, FC_POSTSCRIPT_NAME);
    FcPatternAddString(pat, FC_FAMILY, (const FcChar8 *)alias);
    if (desc && fabsf(desc->weight_max - desc->weight_min) < 0.5f) {
        FcPatternDel(pat, FC_WEIGHT);
        FcPatternAddDouble(pat, FC_WEIGHT, FcWeightFromOpenTypeDouble((double)desc->weight_min));
    }
    if (desc && !desc->style_auto) {
        int fc_slant = FC_SLANT_ROMAN;
        if (desc->style_kind == LP_FONT_STYLE_ITALIC) fc_slant = FC_SLANT_ITALIC;
        else if (desc->style_kind == LP_FONT_STYLE_OBLIQUE) fc_slant = FC_SLANT_OBLIQUE;
        FcPatternDel(pat, FC_SLANT);
        FcPatternAddInteger(pat, FC_SLANT, fc_slant);
    }
}

static bool pango_ensure_temp_dir(struct PangoProvider *p) {
    if (p->temp_dir) return true;
    const char *base = getenv("TMPDIR");
    if (!base || !*base) base = "/tmp";
    size_t bl = strlen(base);
    while (bl > 1 && base[bl - 1] == '/') bl--;
    char *tmpl = (char *)malloc(bl + 16);
    if (!tmpl) return false;
    memcpy(tmpl, base, bl);
    memcpy(tmpl + bl, "/lp_ff_XXXXXX", 14);
    if (!mkdtemp(tmpl)) { free(tmpl); return false; }
    p->temp_dir = tmpl;
    return true;
}

static bool pango_register_local_face(struct PangoProvider *p, const char *local_name,
                                      const char *alias, const LpFontFaceDesc *desc) {
    if (!p || !p->config || !local_name || !*local_name) return false;
    FcSetName sets[2] = { FcSetApplication, FcSetSystem };
    const FcChar8 *matched_file = NULL;
    int matched_index = -1;
    for (int s = 0; s < 2 && !matched_file; s++) {
        FcFontSet *fs = FcConfigGetFonts(p->config, sets[s]);
        if (!fs) continue;
        int limit = (s == 0) ? p->base_app_font_count : fs->nfont;
        if (limit > fs->nfont) limit = fs->nfont;
        for (int i = 0; i < limit && !matched_file; i++) {
            FcPattern *pat = fs->fonts[i];
            if (!pat) continue;
            bool hit = false;
            const char *props[3] = { FC_FULLNAME, FC_POSTSCRIPT_NAME, FC_FAMILY };
            for (int pi = 0; pi < 3 && !hit; pi++) {
                FcChar8 *val = NULL;
                for (int vi = 0; FcPatternGetString(pat, props[pi], vi, &val) == FcResultMatch; vi++) {
                    if (val && strcasecmp((const char *)val, local_name) == 0) { hit = true; break; }
                }
            }
            if (hit) {
                FcChar8 *file = NULL;
                if (FcPatternGetString(pat, FC_FILE, 0, &file) == FcResultMatch && file && *file) {
                    matched_file = file;
                    int idx = 0;
                    if (FcPatternGetInteger(pat, FC_INDEX, 0, &idx) == FcResultMatch) matched_index = idx;
                }
            }
        }
    }
    if (!matched_file) return false;
    char *file_copy = strdup((const char *)matched_file);
    if (!file_copy) return false;
    FcFontSet *app_set = FcConfigGetFonts(p->config, FcSetApplication);
    int before_n = app_set ? app_set->nfont : 0;
    FcBool ok = FcConfigAppFontAddFile(p->config, (const FcChar8 *)file_copy);
    free(file_copy);
    if (!ok) return false;
    app_set = FcConfigGetFonts(p->config, FcSetApplication);
    if (!app_set || app_set->nfont <= before_n) return false;
    int kept = before_n;
    for (int k = before_n; k < app_set->nfont; k++) {
        FcPattern *pat = app_set->fonts[k];
        int idx = 0;
        bool keep = (matched_index < 0) ||
                    (FcPatternGetInteger(pat, FC_INDEX, 0, &idx) == FcResultMatch && idx == matched_index) ||
                    (k == before_n && kept == before_n && k == app_set->nfont - 1);
        if (keep) {
            pango_tag_registered_pattern(pat, alias, desc);
            app_set->fonts[kept++] = pat;
        } else {
            FcPatternDestroy(pat);
        }
    }
    app_set->nfont = kept;
    return kept > before_n;
}

static bool pango_register_bytes_face(struct PangoProvider *p, const uint8_t *bytes, size_t len,
                                      LpFontFormat fmt, const char *alias, const LpFontFaceDesc *desc,
                                      char **out_temp_path) {
    *out_temp_path = NULL;
    if (!p || !p->config || !bytes || len < 12) return false;
    if (!pango_ensure_temp_dir(p)) return false;
    const char *ext = ".ttf";
    if (fmt == LP_FONT_FMT_OTF) ext = ".otf";
    else if (fmt == LP_FONT_FMT_TTC) ext = ".ttc";
    else if (fmt == LP_FONT_FMT_WOFF) ext = ".woff";
    else if (fmt == LP_FONT_FMT_WOFF2) ext = ".woff2";
    size_t plen = strlen(p->temp_dir) + strlen(alias) + strlen(ext) + 4;
    char *path = (char *)malloc(plen);
    if (!path) return false;
    snprintf(path, plen, "%s/%s%s", p->temp_dir, alias, ext);
    FILE *f = fopen(path, "wb");
    if (!f) { free(path); return false; }
    size_t nw = fwrite(bytes, 1, len, f);
    int cerr = fclose(f);
    if (nw != len || cerr != 0) { unlink(path); free(path); return false; }
    FcFontSet *app_set = FcConfigGetFonts(p->config, FcSetApplication);
    int before_n = app_set ? app_set->nfont : 0;
    FcBool ok = FcConfigAppFontAddFile(p->config, (const FcChar8 *)path);
    app_set = FcConfigGetFonts(p->config, FcSetApplication);
    if (!ok || !app_set || app_set->nfont <= before_n) {
        unlink(path);
        free(path);
        return false;
    }
    for (int k = before_n; k < app_set->nfont; k++) {
        pango_tag_registered_pattern(app_set->fonts[k], alias, desc);
    }
    *out_temp_path = path;
    return true;
}

LpPangoStatus lp_measurer_create(float density, float font_scale, const LpPangoFontConfig *cfg,
                                 LpTextMeasurer **out, size_t *missing) {
    if (!out) return LP_PANGO_INVALID_INPUT;
    *out=NULL; if(missing)*missing=0;
    if (!isfinite(density)||density<=0||!isfinite(font_scale)||font_scale<=0 ||
        (cfg && cfg->directory_count && !cfg->directories)) return LP_PANGO_INVALID_INPUT;
    LpTextMeasurer *tm=calloc(1,sizeof(*tm));
    if(!tm)return LP_PANGO_RESOURCE_FAILURE;
    struct PangoProvider *p=calloc(1,sizeof(*p));
    if(!p){free(tm);return LP_PANGO_RESOURCE_FAILURE;}
    tm->platform=p; atomic_init(&p->refs,1);
    tm->density=density;tm->font_scale=font_scale;
    LpPangoStatus status=LP_PANGO_RESOURCE_FAILURE;
    if(!lp_text_lru_init(&tm->cache,LP_TEXT_LRU_CAPACITY))goto fail;
    pthread_once(&lp_fc_init_once, lp_pango_fc_init_once);
    if (atomic_exchange_explicit(&lp_fc_finalized, false, memory_order_acq_rel)) {
        (void)FcInit();
    }
    p->config=FcConfigCreate();
    if(!p->config)goto fail;
    atomic_fetch_add_explicit(&lp_pango_live_providers, 1, memory_order_acq_rel);
    p->counted_provider = true;
    if((!cfg||cfg->load_system_fonts) &&
       (!FcConfigParseAndLoad(p->config,NULL,FcTrue)||!FcConfigBuildFonts(p->config)))goto fail;
    for(size_t i=0;cfg && i<cfg->directory_count;i++) {
        const LpPangoFontDirectory *d=&cfg->directories[i];
        if(!d->path||!*d->path){status=LP_PANGO_INVALID_INPUT;goto fail;}
        DIR *dir=opendir(d->path);
        if(!dir){if(errno==ENOENT&&d->optional_missing){if(missing)(*missing)++;continue;}
            status=errno==ENOENT?LP_PANGO_MISSING_DIRECTORY:LP_PANGO_IO_FAILURE;goto fail;}
        struct dirent *ent; errno=0;
        while((ent=readdir(dir))) {
            if(!has_font_ext(ent->d_name))continue;
            size_t n=strlen(d->path), m=strlen(ent->d_name);
            if(n>SIZE_MAX-m-2){status=LP_PANGO_OVERFLOW;closedir(dir);goto fail;}
            char *path=malloc(n+m+2);
            if(!path){closedir(dir);goto fail;}
            snprintf(path,n+m+2,"%s/%s",d->path,ent->d_name);
            FILE *file=fopen(path,"rb");
            if(!file){free(path);closedir(dir);status=LP_PANGO_IO_FAILURE;goto fail;}
            fclose(file);
            FcBool ok=FcConfigAppFontAddFile(p->config,(const FcChar8 *)path);free(path);
            if(!ok){closedir(dir);status=LP_PANGO_INVALID_FONT;goto fail;}
            errno=0;
        }
        int read_error=errno;closedir(dir);
        if(read_error){status=LP_PANGO_IO_FAILURE;goto fail;}
    }
    {
        FcFontSet *app_set = FcConfigGetFonts(p->config, FcSetApplication);
        p->base_app_font_count = app_set ? app_set->nfont : 0;
    }
    p->map=pango_cairo_font_map_new();if(!p->map)goto fail;
    pango_fc_font_map_set_config(PANGO_FC_FONT_MAP(p->map),p->config);
    p->context=pango_font_map_create_context(p->map);if(!p->context)goto fail;
    /* CSS advances remain fractional. Integer glyph rounding accumulates
     * spacing errors and changes wrapping relative to browser shaping. The
     * same context is used by both measurement and the host painter. */
    pango_context_set_round_glyph_positions(p->context,FALSE);
    cairo_font_options_t *fo=cairo_font_options_create();
    if(cairo_font_options_status(fo)!=CAIRO_STATUS_SUCCESS){cairo_font_options_destroy(fo);goto fail;}
    cairo_font_options_set_antialias(fo,CAIRO_ANTIALIAS_GRAY);
    cairo_font_options_set_hint_metrics(fo,CAIRO_HINT_METRICS_OFF);
    /* Keep outline geometry unhinted as well as fractional glyph advances. */
    cairo_font_options_set_hint_style(fo,CAIRO_HINT_STYLE_NONE);
    pango_cairo_context_set_font_options(p->context,fo);cairo_font_options_destroy(fo);
    p->layout=pango_layout_new(p->context);if(!p->layout)goto fail;
    uint_fast64_t id=atomic_load(&environment_ids);
    do {if(!id||id==UINT64_MAX){status=LP_PANGO_OVERFLOW;goto fail;}}
    while(!atomic_compare_exchange_weak(&environment_ids,&id,id+1));
    tm->callbacks=(LpNativeHostCallbacks){.context=tm,.font_metrics=pango_metrics,.measure_text=pango_measure,.font_environment_id=id};
    *out=tm;return LP_PANGO_READY;
fail: lp_measurer_destroy(tm);return status;
}

LpPangoStatus lp_measurer_register_font_faces(LpTextMeasurer *tm,
                                              const LpCssStylesheet *sheet,
                                              LpViewport viewport,
                                              const char *base_dir) {
    if (!tm || !tm->platform) return LP_PANGO_INVALID_INPUT;
    struct PangoProvider *p = (struct PangoProvider *)tm->platform;
    pango_clear_font_faces(p);
    p->face_gen++;
    if (sheet && sheet->font_face_count > 0) {
        size_t n = sheet->font_face_count;
        p->faces = (PangoRegisteredFace *)calloc(n, sizeof(PangoRegisteredFace));
        p->face_ptrs = (const LpFontFaceDesc **)calloc(n, sizeof(const LpFontFaceDesc *));
        p->face_loaded = (bool *)calloc(n, sizeof(bool));
        if (!p->faces || !p->face_ptrs || !p->face_loaded) {
            pango_clear_font_faces(p);
            return LP_PANGO_RESOURCE_FAILURE;
        }
        p->face_count = n;
        for (size_t i = 0; i < n; i++) {
            const LpCssFontFace *ff = &sheet->font_faces[i];
            lp_font_face_desc_init(&p->faces[i].desc);
            p->face_ptrs[i] = &p->faces[i].desc;
            p->face_loaded[i] = false;
            if (!ff->parsed.valid || !lpcss_font_face_matches(ff, viewport)) continue;
            if (!pango_clone_face_desc(&ff->parsed, &p->faces[i].desc)) {
                pango_clear_font_faces(p);
                return LP_PANGO_RESOURCE_FAILURE;
            }
            char alias[64];
            snprintf(alias, sizeof(alias), "__lp_ff_%llu_%zu", (unsigned long long)p->face_gen, i);
            for (uint8_t si = 0; si < ff->parsed.src_count; si++) {
                LpFontFaceLoadedSrc loaded = {0};
                if (!lp_font_face_load_src_item(&ff->parsed.srcs[si], base_dir, &loaded)) continue;
                bool ok = false;
                if (loaded.is_local) {
                    ok = pango_register_local_face(p, loaded.local_name, alias, &p->faces[i].desc);
                    if (ok) p->faces[i].is_local = true;
                } else {
                    ok = pango_register_bytes_face(p, loaded.bytes, loaded.len, loaded.format,
                                                   alias, &p->faces[i].desc, &p->faces[i].temp_path);
                }
                lp_font_face_loaded_src_free(&loaded);
                if (ok) {
                    p->faces[i].pango_alias = strdup(alias);
                    if (!p->faces[i].pango_alias) {
                        pango_clear_font_faces(p);
                        return LP_PANGO_RESOURCE_FAILURE;
                    }
                    p->faces[i].loaded = true;
                    p->face_loaded[i] = true;
                    break;
                }
            }
        }
    }
    pango_fc_font_map_config_changed(PANGO_FC_FONT_MAP(p->map));
    lp_measurer_cache_reset(tm);
    uint_fast64_t id = atomic_load(&environment_ids);
    do { if (!id || id == UINT64_MAX) return LP_PANGO_OVERFLOW; }
    while (!atomic_compare_exchange_weak(&environment_ids, &id, id + 1));
    tm->callbacks.font_environment_id = id;
    return LP_PANGO_READY;
}

PangoLayout *lp_measurer_pango_layout(LpTextMeasurer *tm) {
    return tm?pango_layout_new(((struct PangoProvider *)tm->platform)->context):NULL;
}

void lp_measurer_destroy(LpTextMeasurer *tm) {
    if (!tm) return;
    if (atomic_fetch_sub_explicit(&((struct PangoProvider *)tm->platform)->refs,1,memory_order_acq_rel)!=1) return;
    if (((struct PangoProvider *)tm->platform)->layout) g_object_unref(((struct PangoProvider *)tm->platform)->layout);
    struct PangoProvider *p=tm->platform;
    if(p->context)g_object_unref(p->context);
    if(p->map){
        /* Pango 1.52's shutdown/finalize does not drop the reference taken by
         * set_config. Detach while the map is live (config_changed uses its
         * caches), then shut down. NULL here only releases our private config;
         * no default map or process-global Fontconfig cleanup is involved. */
        pango_fc_font_map_set_config(PANGO_FC_FONT_MAP(p->map),NULL);
        pango_fc_font_map_shutdown(PANGO_FC_FONT_MAP(p->map));
        g_object_unref(p->map);
    }
    pango_clear_font_faces(p);
    if(p->temp_dir){rmdir(p->temp_dir);free(p->temp_dir);}
    if(p->config)FcConfigDestroy(p->config);
    if(p->counted_provider){
        p->counted_provider = false;
        atomic_fetch_sub_explicit(&lp_pango_live_providers, 1, memory_order_acq_rel);
    }
    lp_text_lru_free(&tm->cache);
    free(tm->platform);
    free(tm);
}

static bool pango_provider_retain(void *context) {
    LpTextMeasurer *tm=context;
    struct PangoProvider *provider=tm->platform;
    size_t count=atomic_load_explicit(&provider->refs,memory_order_relaxed);
    while(count&&count<SIZE_MAX) {
      if(atomic_compare_exchange_weak_explicit(&provider->refs,&count,count+1,memory_order_relaxed,memory_order_relaxed))return true;
    }
    return false;
}
static void pango_provider_release(void *context) { lp_measurer_destroy(context); }
LpNativeHostCallbacks lp_measurer_pango_callbacks(LpTextMeasurer *tm) {
    if (!tm) return (LpNativeHostCallbacks){0};
    LpNativeHostCallbacks callbacks=tm->callbacks;
    callbacks.retain_context=pango_provider_retain;
    callbacks.release_context=pango_provider_release;
    return callbacks;
}

static bool has_font_ext(const char *name) {
    size_t n = strlen(name);
    if (n < 5) return false;
    const char *ext = name + n - 4;
    return strcasecmp(ext, ".ttf") == 0 || strcasecmp(ext, ".otf") == 0;
}

static bool pango_is_css_generic(const char *tok) {
    return strcasecmp(tok, "sans-serif") == 0 || strcasecmp(tok, "serif") == 0 ||
           strcasecmp(tok, "monospace") == 0 || strcasecmp(tok, "cursive") == 0 ||
           strcasecmp(tok, "fantasy") == 0 || strcasecmp(tok, "system-ui") == 0 ||
           strcasecmp(tok, "ui-sans-serif") == 0 || strcasecmp(tok, "ui-serif") == 0 ||
           strcasecmp(tok, "ui-monospace") == 0 || strcasecmp(tok, "ui-rounded") == 0 ||
           strcasecmp(tok, "math") == 0 || strcasecmp(tok, "emoji") == 0;
}

static bool pango_family_has_registered_faces(const struct PangoProvider *p, const char *fam_name, bool *out_has_urange) {
    if (!p || p->face_count == 0 || !fam_name || !*fam_name) return false;
    bool found = false;
    for (size_t i = 0; i < p->face_count; i++) {
        if (!p->face_loaded[i] || !p->faces[i].desc.family) continue;
        if (strcasecmp(p->faces[i].desc.family, fam_name) == 0) {
            found = true;
            if (out_has_urange && p->faces[i].desc.unicode_range_count > 0) *out_has_urange = true;
        }
    }
    return found;
}

static int32_t pango_resolve_face_for_cp(const struct PangoProvider *p, const LpComputedStyle *cs, uint32_t cp) {
    if (!p || p->face_count == 0 || !cs || !cs->font_family || !*cs->font_family) return -1;
    float weight = (float)(cs->font_weight < 1 ? 400 : cs->font_weight);
    float stretch = (cs->font_stretch > 0.0f) ? cs->font_stretch : 100.0f;
    const char *cur = cs->font_family;
    char tok[160];
    bool quoted = false;
    while (lp_font_next_family_token(&cur, tok, sizeof(tok), &quoted)) {
        if (!quoted && pango_is_css_generic(tok)) continue;
        int32_t idx = lp_font_face_match_family(p->face_ptrs, p->face_loaded, p->face_count,
                                                tok, weight, cs->italic, stretch, cp);
        if (idx >= 0) return idx;
    }
    return -1;
}

static size_t pango_format_merged_variations(const LpFontFaceDesc *face, const LpComputedStyle *cs,
                                             char *out, size_t out_cap) {
    LpFontVariation merged[LP_MAX_FONT_VARIATIONS + LP_FONT_FACE_MAX_VARIATIONS];
    uint8_t count = 0;
    if (face) {
        for (uint8_t i = 0; i < face->variation_count && count < LP_MAX_FONT_VARIATIONS; i++) {
            memcpy(merged[count].tag, face->variations[i].tag, 5);
            merged[count].value = face->variations[i].value;
            count++;
        }
    }
    if (cs) {
        for (uint8_t i = 0; i < cs->font_variation_count; i++) {
            bool replaced = false;
            for (uint8_t j = 0; j < count; j++) {
                if (memcmp(merged[j].tag, cs->font_variations[i].tag, 4) == 0) {
                    merged[j].value = cs->font_variations[i].value;
                    replaced = true;
                    break;
                }
            }
            if (!replaced && count < (uint8_t)(LP_MAX_FONT_VARIATIONS + LP_FONT_FACE_MAX_VARIATIONS)) {
                memcpy(merged[count].tag, cs->font_variations[i].tag, 5);
                merged[count].value = cs->font_variations[i].value;
                count++;
            }
        }
    }
    if (count == 0) return 0;
    return lp_font_format_variations(merged, count, out, out_cap);
}

static size_t pango_format_merged_features(const LpFontFaceDesc *face, const LpComputedStyle *cs,
                                           char *out, size_t out_cap) {
    if (!cs) return 0;
    LpFontFeature face_feats[LP_FONT_FACE_MAX_FEATURES];
    size_t face_cnt = 0;
    if (face) {
        for (uint8_t i = 0; i < face->feature_count && face_cnt < LP_FONT_FACE_MAX_FEATURES; i++) {
            memcpy(face_feats[face_cnt].tag, face->features[i].tag, 5);
            face_feats[face_cnt].value = (uint32_t)(face->features[i].value < 0 ? 0 : face->features[i].value);
            face_cnt++;
        }
    }
    return lp_font_format_all_features(cs, face_cnt ? face_feats : NULL, face_cnt, out, out_cap);
}

static bool pango_style_has_any_features(const LpFontFaceDesc *face, const LpComputedStyle *cs) {
    if (!cs) return false;
    return cs->font_variant_numeric != 0 ||
           cs->font_variant_caps != LP_FVC_NORMAL ||
           cs->font_variant_ligatures != 0 ||
           cs->font_variant_position != LP_FVP_NORMAL ||
           cs->font_variant_east_asian != 0 ||
           cs->font_alt_feature_count > 0 ||
           cs->font_kerning != LP_FKERN_AUTO ||
           cs->font_feature_count > 0 ||
           (face && face->feature_count > 0);
}

static bool pango_font_has_gsub_tag(PangoFont *pf, const char tag[4]) {
    if (!pf || !tag) return false;
    hb_font_t *hb = pango_font_get_hb_font(pf);
    if (!hb) return false;
    hb_face_t *hface = hb_font_get_face(hb);
    if (!hface) return false;
    hb_blob_t *blob = hb_face_reference_blob(hface);
    if (!blob) return false;
    unsigned int blen = 0;
    const char *data = hb_blob_get_data(blob, &blen);
    bool has = (data && blen >= 12) ? lp_font_sfnt_has_gsub_feature((const uint8_t *)data, (size_t)blen, tag) : false;
    hb_blob_destroy(blob);
    return has;
}

static bool pango_font_has_native_caps(PangoContext *pctx, const PangoFontDescription *desc, LpFontVariantCaps fvc) {
    if (!pctx || !desc) return false;
    PangoFont *pf = pango_context_load_font(pctx, desc);
    if (!pf) return false;
    bool has = false;
    switch (fvc) {
        case LP_FVC_SMALL_CAPS:
            has = pango_font_has_gsub_tag(pf, "smcp");
            break;
        case LP_FVC_ALL_SMALL_CAPS:
            has = pango_font_has_gsub_tag(pf, "smcp") && pango_font_has_gsub_tag(pf, "c2sc");
            break;
        case LP_FVC_PETITE_CAPS:
            has = pango_font_has_gsub_tag(pf, "pcap") || pango_font_has_gsub_tag(pf, "smcp");
            break;
        case LP_FVC_ALL_PETITE_CAPS:
            has = (pango_font_has_gsub_tag(pf, "pcap") && pango_font_has_gsub_tag(pf, "c2pc")) ||
                  (pango_font_has_gsub_tag(pf, "smcp") && pango_font_has_gsub_tag(pf, "c2sc"));
            break;
        default:
            has = true;
            break;
    }
    g_object_unref(pf);
    return has;
}

static void pango_apply_font_synthesis(PangoContext *pctx, PangoFontDescription *desc,
                                       const LpComputedStyle *cs) {
    if (!pctx || !desc || !cs) return;
    if (cs->font_synthesis_weight != LP_FSYN_NONE && cs->font_synthesis_style != LP_FSYN_NONE) return;
    PangoFont *pf = pango_context_load_font(pctx, desc);
    if (!pf) return;
    if (PANGO_IS_FC_FONT(pf)) {
        FcPattern *pat = pango_fc_font_get_pattern(PANGO_FC_FONT(pf));
        if (pat) {
            if (cs->font_synthesis_weight == LP_FSYN_NONE) {
                FcBool embolden = FcFalse;
                if (FcPatternGetBool(pat, FC_EMBOLDEN, 0, &embolden) == FcResultMatch && embolden) {
                    pango_font_description_set_weight(desc, PANGO_WEIGHT_NORMAL);
                }
            }
            if (cs->font_synthesis_style == LP_FSYN_NONE) {
                FcMatrix *mat = NULL;
                if (FcPatternGetMatrix(pat, FC_MATRIX, 0, &mat) == FcResultMatch && mat && fabs(mat->xy) > 1e-4) {
                    pango_font_description_set_style(desc, PANGO_STYLE_NORMAL);
                }
            }
        }
    }
    g_object_unref(pf);
}

static char *build_pango_family_list_ex(const struct PangoProvider *p, const LpComputedStyle *cs,
                                        uint32_t primary_cp, bool skip_registered,
                                        int32_t *out_primary_face, bool *out_needs_per_cp) {
    if (out_primary_face) *out_primary_face = -1;
    if (out_needs_per_cp) *out_needs_per_cp = false;
    const char *css_family = cs ? cs->font_family : NULL;
    size_t n = css_family ? strlen(css_family) : 0;
    if (n > (SIZE_MAX - 256) / 16) return NULL;
    size_t out_cap = n * 16 + 256;
    char *out = (char *)malloc(out_cap);
    if (!out) return NULL;
    if (!css_family || !*css_family) {
        snprintf(out, out_cap, "Inter, system-ui, DejaVu Sans, Noto Sans, sans-serif");
        return out;
    }
    float weight = (float)(cs->font_weight < 1 ? 400 : cs->font_weight);
    float stretch = (cs->font_stretch > 0.0f) ? cs->font_stretch : 100.0f;
    size_t pos = 0;
    out[0] = '\0';
    const char *cur = css_family;
    bool saw_sans = false;
    bool saw_mono = false;
    size_t tok_cap = n + 2;
    char *tok = (char *)malloc(tok_cap);
    if (!tok) { free(out); return NULL; }
    bool quoted = false;
    while (lp_font_next_family_token(&cur, tok, tok_cap, &quoted)) {
        const char *mapped = tok;
        bool has_ur = false;
        if (p && p->face_count > 0 && (quoted || !pango_is_css_generic(tok)) &&
            pango_family_has_registered_faces(p, tok, &has_ur)) {
            if (has_ur && out_needs_per_cp) *out_needs_per_cp = true;
            if (skip_registered) {
                /* Per CSS Fonts 4 §5.2, a family defined by @font-face shadows any
                 * local font of the same name for uncovered unicode-range codepoints. */
                continue;
            }
            int32_t idx = lp_font_face_match_family(p->face_ptrs, p->face_loaded, p->face_count,
                                                    tok, weight, cs->italic, stretch, primary_cp);
            if (idx >= 0) {
                mapped = p->faces[idx].pango_alias;
                if (out_primary_face && *out_primary_face < 0) *out_primary_face = idx;
            } else {
                continue;
            }
        } else if (!quoted && (strcasecmp(tok, "system-ui") == 0 || strcasecmp(tok, "ui-sans-serif") == 0)) {
            mapped = "Inter, DejaVu Sans, Noto Sans";
            saw_sans = true;
        } else if (strcasecmp(tok, "ui-monospace") == 0 ||
                   strcasecmp(tok, "SFMono-Regular") == 0 ||
                   strcasecmp(tok, "Menlo") == 0) {
            mapped = "JetBrains Mono, DejaVu Sans Mono";
            saw_mono = true;
        } else if (strcasecmp(tok, "monospace") == 0) {
            saw_mono = true;
        } else if (strcasecmp(tok, "sans-serif") == 0) {
            saw_sans = true;
        }

        size_t need = pos + (pos > 0 ? 2 : 0) + strlen(mapped) + 64;
        if (need > out_cap) {
            size_t ncap = need * 2;
            char *nb = (char *)realloc(out, ncap);
            if (!nb) { free(tok); free(out); return NULL; }
            out = nb;
            out_cap = ncap;
        }
        int w = snprintf(out + pos, out_cap - pos, "%s%s", pos > 0 ? ", " : "", mapped);
        if (w < 0 || (size_t)w >= out_cap - pos) { free(tok); free(out); return NULL; }
        pos += (size_t)w;
    }
    free(tok);
    if (!saw_sans && !saw_mono && pos + 32 < out_cap) {
        snprintf(out + pos, out_cap - pos, "%sDejaVu Sans, sans-serif", pos > 0 ? ", " : "");
    } else if (pos == 0) {
        snprintf(out, out_cap, "DejaVu Sans, sans-serif");
    }
    return out;
}

static void pango_fill_font_desc(PangoContext *pctx, PangoFontDescription *desc, const char *fam,
                                 const LpComputedStyle *cs, const LpFontFaceDesc *face, float base_font_px) {
    pango_font_description_set_family(desc, fam);
    int weight = cs->font_weight < 100 ? 400 : (cs->font_weight > 900 ? 900 : cs->font_weight);
    PangoStyle pstyle = cs->italic ? PANGO_STYLE_ITALIC : PANGO_STYLE_NORMAL;
    if (face) {
        if (fabsf(face->weight_max - face->weight_min) < 0.5f) {
            int fw = (int)lroundf(face->weight_min);
            if (fw >= 100 && fw <= 900) {
                /* Allow synthetic bold when requested weight >= 600 on a regular face and synthesis is auto */
                if (!(cs->font_synthesis_weight == LP_FSYN_AUTO && weight >= 600 && fw < 600)) {
                    weight = fw;
                }
            }
        }
        if (!face->style_auto) {
            if (face->style_kind == LP_FONT_STYLE_ITALIC) pstyle = PANGO_STYLE_ITALIC;
            else if (face->style_kind == LP_FONT_STYLE_OBLIQUE) pstyle = PANGO_STYLE_OBLIQUE;
            else if (!(cs->font_synthesis_style == LP_FSYN_AUTO && cs->italic)) pstyle = PANGO_STYLE_NORMAL;
        }
    }
    pango_font_description_set_weight(desc, (PangoWeight)weight);
    pango_font_description_set_style(desc, pstyle);
    pango_font_description_set_stretch(desc, (PangoStretch)(lp_font_stretch_to_class(cs->font_stretch) - 1));
    float eff_px = base_font_px * (face ? face->size_adjust : 1.0f);
    if (eff_px < 0.1f) eff_px = 0.1f;
    pango_font_description_set_absolute_size(desc, (double)eff_px * (double)PANGO_SCALE);
    char var_buf[512];
    if (pango_format_merged_variations(face, cs, var_buf, sizeof(var_buf)) > 0) {
        pango_font_description_set_variations(desc, var_buf);
    }
    pango_apply_font_synthesis(pctx, desc, cs);
}

static float pango_measure_metric_ratio(PangoContext *pctx, const PangoFontDescription *desc,
                                        float font_px, LpFontSizeAdjustMetric metric) {
    if (!pctx || !desc || !(font_px > 0.0f)) return 0.0f;
    PangoLayout *probe = pango_layout_new(pctx);
    if (!probe) return 0.0f;
    pango_layout_set_font_description(probe, desc);
    const char *sample = "x";
    bool use_width = false;
    bool use_ink = true;
    switch (metric) {
        case LP_FSA_METRIC_EX_HEIGHT:  sample = "x"; break;
        case LP_FSA_METRIC_CAP_HEIGHT: sample = "H"; break;
        case LP_FSA_METRIC_CH_WIDTH:   sample = "0"; use_width = true; use_ink = false; break;
        case LP_FSA_METRIC_IC_WIDTH:   sample = "\xE6\xB0\xB4"; use_width = true; use_ink = false; break;
        case LP_FSA_METRIC_IC_HEIGHT:  sample = "\xE6\xB0\xB4"; use_width = false; use_ink = false; break;
    }
    pango_layout_set_text(probe, sample, -1);
    PangoRectangle ink = {0, 0, 0, 0}, log_r = {0, 0, 0, 0};
    pango_layout_get_extents(probe, &ink, &log_r);
    g_object_unref(probe);
    int val = use_width ? (use_ink ? ink.width : log_r.width) : (use_ink ? ink.height : log_r.height);
    if (val <= 0) val = use_width ? log_r.width : log_r.height;
    float px = (float)val / (float)PANGO_SCALE;
    return (px > 0.0f) ? (px / font_px) : 0.0f;
}

LpNativeStatus lp_measurer_configure_pango(LpTextMeasurer *tm,
                                 PangoLayout *pl,
                                 const char *utf8_transformed, size_t text_length,
                                 const LpComputedStyle *cs,
                                 float max_width_px,
                                 int32_t max_lines,
                                 float *out_half_leading,
                                 float *out_line_height, LpNativeError *error) {
    (void)error;
    if(!tm||!pl||!cs||text_length>INT_MAX||(!utf8_transformed&&text_length))return LP_NATIVE_INVALID_INPUT;
    if(text_length && memchr(utf8_transformed,0,text_length))return LP_NATIVE_UNSUPPORTED_NUL;
    struct PangoProvider *prov = (struct PangoProvider *)tm->platform;
    if(pango_context_get_font_map(pango_layout_get_context(pl))!=prov->map)return LP_NATIVE_INVALID_INPUT;
    const char *txt = utf8_transformed ? utf8_transformed : "";
    if(!isfinite(cs->font_size)||cs->font_size<=0||
       (double)cs->font_size*tm->font_scale*PANGO_SCALE>INT_MAX)return LP_NATIVE_INVALID_INPUT;
    float base_font_px = fmaxf(1.0f, cs->font_size * (tm ? tm->font_scale : 1.0f));
    float font_px = base_font_px;

    int32_t primary_face_idx = -1;
    bool needs_per_cp = false;
    /* CSS Inline Layout 3 §2.2: first available font is the first face covering U+0020 (space). */
    char *fam = build_pango_family_list_ex(prov, cs, 0x20u, false, &primary_face_idx, &needs_per_cp);
    if(!fam)return LP_NATIVE_RESOURCE_FAILURE;
    const LpFontFaceDesc *primary_face = (primary_face_idx >= 0) ? &prov->faces[primary_face_idx].desc : NULL;

    PangoContext *pctx = pango_layout_get_context(pl);
    if (cs->lang[0] != '\0') {
        pango_context_set_language(pctx, pango_language_from_string(cs->lang));
    } else {
        pango_context_set_language(pctx, pango_language_get_default());
    }
    pango_context_set_base_dir(pctx,
        (cs->unicode_bidi == LP_UBIDI_PLAINTEXT) ? PANGO_DIRECTION_NEUTRAL
                                                 : (cs->direction_rtl ? PANGO_DIRECTION_RTL : PANGO_DIRECTION_LTR));
    PangoFontDescription *desc = pango_font_description_new();
    pango_fill_font_desc(pctx, desc, fam, cs, primary_face, font_px);
    if (cs->font_size_adjust_kind == LP_FSA_NUMBER && cs->font_size_adjust_value > 0.0f) {
        float actual_ratio = pango_measure_metric_ratio(pctx, desc, font_px, cs->font_size_adjust_metric);
        float fsa_scale = lp_font_size_adjust_scale(cs->font_size_adjust_value, actual_ratio);
        if (isfinite(fsa_scale) && fsa_scale > 0.0f && fabsf(fsa_scale - 1.0f) > 1e-4f) {
            float adj = fmaxf(1.0f, base_font_px * fsa_scale);
            if ((double)adj * PANGO_SCALE <= INT_MAX) {
                font_px = adj;
                pango_fill_font_desc(pctx, desc, fam, cs, primary_face, font_px);
            }
        }
    }
    free(fam);
    pango_layout_set_font_description(pl, desc);

    LpSmallCapsSynthMode sc_mode = LP_SC_SYNTH_NONE;
    if (cs->font_variant_caps == LP_FVC_SMALL_CAPS ||
        cs->font_variant_caps == LP_FVC_ALL_SMALL_CAPS ||
        cs->font_variant_caps == LP_FVC_PETITE_CAPS ||
        cs->font_variant_caps == LP_FVC_ALL_PETITE_CAPS) {
        bool has_native_caps = pango_font_has_native_caps(pctx, desc, cs->font_variant_caps);
        sc_mode = lp_font_small_caps_synth_mode(cs, has_native_caps);
    }

    PangoFontMetrics *metrics = pango_context_get_metrics(pctx, desc, pango_context_get_language(pctx));
    float raw_asc = NAN, raw_dsc = NAN, raw_lh = NAN;
    if (metrics) {
        int asc = pango_font_metrics_get_ascent(metrics);
        int dsc = pango_font_metrics_get_descent(metrics);
        if ((double)asc + dsc > 0) {
            raw_asc = (float)asc / (float)PANGO_SCALE;
            raw_dsc = (float)dsc / (float)PANGO_SCALE;
            raw_lh = (float)((double)asc + dsc) / (float)PANGO_SCALE;
        }
        pango_font_metrics_unref(metrics);
    }
    pango_font_description_free(desc);

    float adj_asc = raw_asc, adj_dsc = raw_dsc, adj_gap = 0.0f;
    bool has_metric_overrides = primary_face &&
        (primary_face->has_ascent_override || primary_face->has_descent_override || primary_face->has_line_gap_override);
    if (has_metric_overrides && isfinite(raw_asc) && isfinite(raw_dsc)) {
        lp_font_face_apply_metrics(primary_face, font_px, raw_asc, raw_dsc, 0.0f, &adj_asc, &adj_dsc, &adj_gap);
    }
    float adj_lh = adj_asc + adj_dsc + adj_gap;
    float target_lh = lp_computed_line_height_px(cs, base_font_px);
    if (cs->line_height_kind == LP_LH_NORMAL && has_metric_overrides && isfinite(adj_lh) && adj_lh > 0.0f) {
        target_lh = adj_lh;
    } else if (cs->line_height_kind == LP_LH_NORMAL && fabsf(font_px - base_font_px) > 0.05f && isfinite(raw_lh) && raw_lh > 0.0f) {
        target_lh = raw_lh;
    }
    float lead = target_lh - raw_lh;
    /* Exact CSS baseline offset: places Pango's baseline (at raw_asc) at the CSS baseline
     * (at adj_asc + 0.5*adj_gap + 0.5*(target_lh - adj_lh)). Reduces to 0.5*(target_lh - raw_lh)
     * whenever no metric overrides are active. */
    float half_lead = has_metric_overrides
        ? ((adj_asc + 0.5f * adj_gap + 0.5f * (target_lh - adj_lh)) - raw_asc)
        : (0.5f * lead);
    if(!isfinite(lead)||fabs((double)lead*PANGO_SCALE)>INT_MAX ||
       !isfinite(cs->letter_spacing)||!isfinite(cs->word_spacing)||
       fabs((double)cs->letter_spacing*PANGO_SCALE)>INT_MAX||
       fabs(((double)cs->letter_spacing+cs->word_spacing)*PANGO_SCALE)>INT_MAX||
       (isfinite(max_width_px)&&ceil(fmax(1,max_width_px)*PANGO_SCALE)>INT_MAX))return LP_NATIVE_INVALID_INPUT;
    pango_layout_set_spacing(pl, (int)lround((double)lead * PANGO_SCALE));
    pango_layout_set_indent(pl, 0);

    bool preserve_tabs = (cs->white_space == LP_WS_PRE || cs->white_space == LP_WS_PRE_WRAP ||
                          cs->white_space_collapse == LP_WSC_PRESERVE ||
                          cs->white_space_collapse == LP_WSC_PRESERVE_SPACES ||
                          cs->white_space_collapse == LP_WSC_BREAK_SPACES);
    char *collapsed_tabs = NULL;
    const char *eff_txt = txt;
    size_t eff_len = text_length;
    bool has_tab = (text_length > 0 && memchr(txt, '\t', text_length) != NULL);
    if (has_tab && !preserve_tabs) {
        collapsed_tabs = (char *)malloc(text_length + 1);
        if (!collapsed_tabs) return LP_NATIVE_RESOURCE_FAILURE;
        for (size_t i = 0; i < text_length; i++) {
            collapsed_tabs[i] = (txt[i] == '\t') ? ' ' : txt[i];
        }
        collapsed_tabs[text_length] = '\0';
        eff_txt = collapsed_tabs;
        has_tab = false;
    } else if (has_tab && preserve_tabs && (!isfinite(cs->tab_size) || cs->tab_size <= 0.0f)) {
        /* CSS Text 3 §4.2: tab-size: 0 renders tabs with zero advance width.
         * Stripping '\t' avoids Pango shape-item splits that would otherwise drop
         * letter-spacing on the character immediately preceding the tab. */
        collapsed_tabs = (char *)malloc(text_length + 1);
        if (!collapsed_tabs) return LP_NATIVE_RESOURCE_FAILURE;
        size_t w = 0;
        for (size_t i = 0; i < text_length; i++) {
            if (txt[i] != '\t') collapsed_tabs[w++] = txt[i];
        }
        collapsed_tabs[w] = '\0';
        eff_txt = collapsed_tabs;
        eff_len = w;
        has_tab = false;
    }

    if (eff_len > 0 && cs->hyphens != LP_HYPHENS_MANUAL) {
        size_t need = lp_text_prepare_hyphens_ex(eff_txt, eff_len, (uint8_t)cs->hyphens,
                                                 cs->lang,
                                                 cs->hyphenate_limit_word,
                                                 cs->hyphenate_limit_before,
                                                 cs->hyphenate_limit_after,
                                                 NULL, 0);
        if (need <= (size_t)INT_MAX / 2) {
            char *hy_buf = (char *)malloc(need + 1);
            if (!hy_buf) { free(collapsed_tabs); return LP_NATIVE_RESOURCE_FAILURE; }
            lp_text_prepare_hyphens_ex(eff_txt, eff_len, (uint8_t)cs->hyphens,
                                       cs->lang,
                                       cs->hyphenate_limit_word,
                                       cs->hyphenate_limit_before,
                                       cs->hyphenate_limit_after,
                                       hy_buf, need + 1);
            free(collapsed_tabs);
            collapsed_tabs = hy_buf;
            eff_txt = collapsed_tabs;
            eff_len = need;
        }
    }

    if (eff_len > 0 && cs->line_break != LP_LINE_BREAK_AUTO) {
        size_t need = lp_text_prepare_line_break(eff_txt, eff_len, (uint8_t)cs->line_break, NULL, 0);
        if (need <= (size_t)INT_MAX / 2) {
            char *lb_buf = (char *)malloc(need + 1);
            if (!lb_buf) { free(collapsed_tabs); return LP_NATIVE_RESOURCE_FAILURE; }
            lp_text_prepare_line_break(eff_txt, eff_len, (uint8_t)cs->line_break, lb_buf, need + 1);
            free(collapsed_tabs);
            collapsed_tabs = lb_buf;
            eff_txt = collapsed_tabs;
            eff_len = need;
        }
    }

    if (eff_len > 0 && cs->unicode_bidi != LP_UBIDI_NORMAL) {
        size_t need = lp_text_prepare_bidi(eff_txt, eff_len, cs->direction_rtl, (uint8_t)cs->unicode_bidi, NULL, 0);
        if (need <= (size_t)INT_MAX / 2) {
            char *bd_buf = (char *)malloc(need + 1);
            if (!bd_buf) { free(collapsed_tabs); return LP_NATIVE_RESOURCE_FAILURE; }
            lp_text_prepare_bidi(eff_txt, eff_len, cs->direction_rtl, (uint8_t)cs->unicode_bidi, bd_buf, need + 1);
            free(collapsed_tabs);
            collapsed_tabs = bd_buf;
            eff_txt = collapsed_tabs;
            eff_len = need;
        }
    }

    float indent_px = lp_resolve_text_indent(cs, isfinite(max_width_px) ? max_width_px : 0.0f);
    size_t indent_prefix = 0;
    if (indent_px > 1e-4f && eff_len > 0 && (double)indent_px * PANGO_SCALE <= INT_MAX / 2) {
        /* Prepend invisible U+FFFC shape spacer so text-indent applies ONLY to line 0,
         * never after explicit '\n' breaks in white-space: pre / pre-wrap / pre-line. */
        char *with_indent = (char *)malloc(eff_len + 4);
        if (!with_indent) { free(collapsed_tabs); return LP_NATIVE_RESOURCE_FAILURE; }
        with_indent[0] = (char)0xEF;
        with_indent[1] = (char)0xBF;
        with_indent[2] = (char)0xBC;
        memcpy(with_indent + 3, eff_txt, eff_len);
        with_indent[eff_len + 3] = '\0';
        free(collapsed_tabs);
        collapsed_tabs = with_indent;
        eff_txt = collapsed_tabs;
        eff_len += 3;
        indent_prefix = 3;
    }

    LpSmallCapsRun *sc_runs = NULL;
    size_t sc_run_count = 0;
    if (sc_mode != LP_SC_SYNTH_NONE && eff_len > indent_prefix) {
        const char *body = eff_txt + indent_prefix;
        size_t body_len = eff_len - indent_prefix;
        size_t need_bytes = lp_font_build_small_caps_runs(body, body_len, sc_mode, NULL, 0, NULL, 0, &sc_run_count);
        if (need_bytes <= (size_t)INT_MAX / 2 && sc_run_count > 0) {
            char *sc_buf = (char *)malloc(indent_prefix + need_bytes + 1);
            sc_runs = (LpSmallCapsRun *)malloc(sc_run_count * sizeof(LpSmallCapsRun));
            if (!sc_buf || !sc_runs) {
                free(sc_buf);
                free(sc_runs);
                free(collapsed_tabs);
                return LP_NATIVE_RESOURCE_FAILURE;
            }
            if (indent_prefix > 0) memcpy(sc_buf, eff_txt, indent_prefix);
            lp_font_build_small_caps_runs(body, body_len, sc_mode,
                                          sc_buf + indent_prefix, need_bytes + 1,
                                          sc_runs, sc_run_count, &sc_run_count);
            free(collapsed_tabs);
            collapsed_tabs = sc_buf;
            eff_txt = collapsed_tabs;
            eff_len = indent_prefix + need_bytes;
        }
    }

    PangoAttrList *attrs = pango_attr_list_new();
    if (indent_prefix == 3) {
        PangoRectangle ink0 = {0, 0, 0, 0};
        PangoRectangle log_ind = {0, 0, (int)lround((double)indent_px * PANGO_SCALE), 0};
        PangoAttribute *sh = pango_attr_shape_new(&ink0, &log_ind);
        sh->start_index = 0;
        sh->end_index = 3;
        pango_attr_list_insert(attrs, sh);
        if (fabsf(cs->letter_spacing) > 1e-4f) {
            PangoAttribute *ls0 = pango_attr_letter_spacing_new(0);
            ls0->start_index = 0;
            ls0->end_index = 3;
            pango_attr_list_insert(attrs, ls0);
        }
    }
    /* CSS Text 3/4 hyphens + hyphenate-character: disable automatic hyphenation on arbitrary character
     * breaks, and enable visible hyphen insertion at U+00AD unless hyphenate-character is "". */
    pango_attr_list_insert(attrs,pango_attr_insert_hyphens_new(FALSE));
    if (cs->hyphens != LP_HYPHENS_NONE &&
        !(cs->hyphenate_character_custom && cs->hyphenate_character[0] == '\0')) {
        for(size_t i=indent_prefix;i+1<eff_len;i++)if((unsigned char)eff_txt[i]==0xc2&&(unsigned char)eff_txt[i+1]==0xad){
            PangoAttribute *a=pango_attr_insert_hyphens_new(TRUE);
            a->start_index=(guint)i;a->end_index=(guint)(i+2);pango_attr_list_insert(attrs,a);
        }
    }
    if (needs_per_cp && eff_len > indent_prefix) {
        char *fallback_fam = build_pango_family_list_ex(prov, cs, 0, true, NULL, NULL);
        if (!fallback_fam) {
            pango_attr_list_unref(attrs);
            free(sc_runs);
            free(collapsed_tabs);
            return LP_NATIVE_RESOURCE_FAILURE;
        }
        size_t pos = indent_prefix;
        while (pos < eff_len) {
            size_t run_start = pos;
            uint32_t cp = lp_font_utf8_next_cp(eff_txt, eff_len, &pos);
            int32_t fidx = pango_resolve_face_for_cp(prov, cs, cp);
            while (pos < eff_len) {
                size_t next_pos = pos;
                uint32_t ncp = lp_font_utf8_next_cp(eff_txt, eff_len, &next_pos);
                int32_t nfidx = pango_resolve_face_for_cp(prov, cs, ncp);
                if (nfidx != fidx) break;
                pos = next_pos;
            }
            const LpFontFaceDesc *rface = (fidx >= 0) ? &prov->faces[fidx].desc : NULL;
            const char *rfam = (fidx >= 0) ? prov->faces[fidx].pango_alias : fallback_fam;
            PangoFontDescription *rdesc = pango_font_description_new();
            pango_fill_font_desc(pctx, rdesc, rfam, cs, rface, font_px);
            PangoAttribute *fda = pango_attr_font_desc_new(rdesc);
            pango_font_description_free(rdesc);
            fda->start_index = (guint)run_start;
            fda->end_index = (guint)pos;
            pango_attr_list_insert(attrs, fda);
            char rfeat[1024];
            if (pango_format_merged_features(rface, cs, rfeat, sizeof(rfeat)) > 0) {
                PangoAttribute *fa = pango_attr_font_features_new(rfeat);
                fa->start_index = (guint)run_start;
                fa->end_index = (guint)pos;
                pango_attr_list_insert(attrs, fa);
            }
        }
        free(fallback_fam);
    } else if (pango_style_has_any_features(primary_face, cs)) {
        char feat_buf[1024];
        if (pango_format_merged_features(primary_face, cs, feat_buf, sizeof(feat_buf)) > 0) {
            PangoAttribute *fa = pango_attr_font_features_new(feat_buf);
            fa->start_index = (guint)indent_prefix;
            fa->end_index = (guint)eff_len;
            pango_attr_list_insert(attrs, fa);
        }
    }
    if (sc_runs) {
        float eff_sc_px = font_px * (primary_face ? primary_face->size_adjust : 1.0f) * LP_SMALL_CAPS_SYNTH_SCALE;
        if (eff_sc_px < 0.1f) eff_sc_px = 0.1f;
        int sc_size = (int)lround((double)eff_sc_px * (double)PANGO_SCALE);
        for (size_t r = 0; r < sc_run_count; r++) {
            if (!sc_runs[r].is_small_cap || sc_runs[r].byte_len == 0) continue;
            PangoAttribute *sa = pango_attr_size_new_absolute(sc_size);
            sa->start_index = (guint)(indent_prefix + sc_runs[r].byte_start);
            sa->end_index = (guint)(indent_prefix + sc_runs[r].byte_start + sc_runs[r].byte_len);
            pango_attr_list_insert(attrs, sa);
        }
        free(sc_runs);
        sc_runs = NULL;
    }
    if (fabsf(cs->letter_spacing) > 1e-4f) {
        PangoAttribute *a = pango_attr_letter_spacing_new((int)lround((double)cs->letter_spacing * PANGO_SCALE));
        a->start_index = (guint)indent_prefix;
        a->end_index = (guint)eff_len;
        pango_attr_list_insert(attrs, a);
    }
    if (fabsf(cs->word_spacing) > 1e-4f) {
        int ws_units = (int)lround(((double)cs->letter_spacing + cs->word_spacing) * PANGO_SCALE);
        for (size_t i = indent_prefix; i<eff_len; i++) {
            if (eff_txt[i] == ' ') {
                PangoAttribute *a = pango_attr_letter_spacing_new(ws_units);
                a->start_index = (guint)i;
                a->end_index = (guint)(i + 1);
                pango_attr_list_insert(attrs, a);
            }
        }
    }
    /* Text decorations (underline / overline / line-through, styles, colors, thickness, offset)
     * are painted directly per-line in the Cairo painter rather than via Pango built-in attrs. */

    double css_tab_interval = 0.0, css_tab_minimum = 0.0;
    bool apply_tab_stops = false;
    pango_layout_set_tabs(pl, NULL);
    if (has_tab && preserve_tabs) {
        PangoLayout *probe = pango_layout_new(pctx);
        if (!probe) {
            pango_attr_list_unref(attrs);
            free(collapsed_tabs);
            return LP_NATIVE_RESOURCE_FAILURE;
        }
        pango_layout_set_font_description(probe, pango_layout_get_font_description(pl));
        pango_layout_set_text(probe, " ", 1);
        PangoRectangle sp_log, zero_log;
        pango_layout_get_extents(probe, NULL, &sp_log);
        pango_layout_set_text(probe, "0", 1);
        pango_layout_get_extents(probe, NULL, &zero_log);
        g_object_unref(probe);

        double space_adv = fmax(0.0, (double)sp_log.width / PANGO_SCALE + cs->letter_spacing + cs->word_spacing);
        double interval = cs->tab_size_is_length ? (double)cs->tab_size : (double)cs->tab_size * space_adv;
        if (!isfinite(interval) || interval < 0.0 || interval * PANGO_SCALE > INT_MAX / 2) {
            pango_attr_list_unref(attrs);
            free(collapsed_tabs);
            return LP_NATIVE_INVALID_METRICS;
        }
        css_tab_interval = interval;
        css_tab_minimum = fmax(0.0, (double)zero_log.width / PANGO_SCALE) * 0.5;
        if (interval == 0.0) {
            PangoRectangle zero_rect = {0, 0, 0, 0};
            for (size_t i = indent_prefix; i < eff_len; i++) {
                if (eff_txt[i] == '\t') {
                    PangoAttribute *sh = pango_attr_shape_new(&zero_rect, &zero_rect);
                    sh->start_index = (guint)i;
                    sh->end_index = (guint)(i + 1);
                    pango_attr_list_insert(attrs, sh);
                    if (fabsf(cs->letter_spacing) > 1e-4f) {
                        PangoAttribute *ls0 = pango_attr_letter_spacing_new(0);
                        ls0->start_index = (guint)i;
                        ls0->end_index = (guint)(i + 1);
                        pango_attr_list_insert(attrs, ls0);
                    }
                }
            }
        } else {
            int stop = (int)lround(interval * PANGO_SCALE);
            if (stop < 1) stop = 1;
            PangoTabArray *tabs = pango_tab_array_new_with_positions(2, FALSE, PANGO_TAB_LEFT, stop, PANGO_TAB_LEFT, stop * 2);
            if (!tabs) {
                pango_attr_list_unref(attrs);
                free(collapsed_tabs);
                return LP_NATIVE_RESOURCE_FAILURE;
            }
            pango_layout_set_tabs(pl, tabs);
            pango_tab_array_free(tabs);
            apply_tab_stops = true;
        }
    }
    pango_layout_set_attributes(pl, attrs);
    pango_attr_list_unref(attrs);

    LpTextAlign ta = lp_text_align_resolve(cs->text_align, cs->direction_rtl);
    LpTextAlign ta_last = lp_text_align_effective_last(cs->text_align, cs->text_align_last, cs->direction_rtl);
    PangoAlignment align = PANGO_ALIGN_LEFT;
    if (ta == LP_TA_CENTER) align = PANGO_ALIGN_CENTER;
    else if (ta == LP_TA_RIGHT) align = PANGO_ALIGN_RIGHT;
    pango_layout_set_alignment(pl, align);
    pango_layout_set_justify(pl, ta == LP_TA_JUSTIFY ? TRUE : FALSE);
#if PANGO_VERSION_CHECK(1, 50, 0)
    pango_layout_set_justify_last_line(pl, (ta == LP_TA_JUSTIFY && ta_last == LP_TA_JUSTIFY) ? TRUE : FALSE);
#else
    (void)ta_last;
#endif

    bool wraps = (cs->white_space != LP_WS_NOWRAP && cs->white_space != LP_WS_PRE);
    int32_t clamp = max_lines > 0 ? max_lines : cs->line_clamp;
    pango_layout_set_single_paragraph_mode(pl, cs->white_space == LP_WS_NOWRAP ? TRUE : FALSE);

    bool neg_indent_hang = (indent_px < -1e-4f && wraps && isfinite(max_width_px) && max_width_px >= 0.0f &&
                            memchr(eff_txt + indent_prefix, '\n', eff_len - indent_prefix) == NULL &&
                            fabs((double)indent_px * PANGO_SCALE) < INT_MAX / 2);
    if (neg_indent_hang) {
        /* Pango negative indent indents lines 1..N right by |indent|; widen layout by |indent|
         * and shift draw origin left by |indent| so line 0 starts at -|indent| and lines 1..N at 0. */
        pango_layout_set_indent(pl, (int)lround((double)indent_px * PANGO_SCALE));
    }

    if (wraps && isfinite(max_width_px) && max_width_px >= 0.0f) {
        double eff_w = fmax(1.0, (double)max_width_px + (neg_indent_hang ? -(double)indent_px : 0.0));
        int pw = (int)ceil(eff_w * PANGO_SCALE);
        pango_layout_set_width(pl, pw);
        pango_layout_set_wrap(pl, cs->break_anywhere ? PANGO_WRAP_CHAR : PANGO_WRAP_WORD_CHAR);
        if (clamp > 0) {
            pango_layout_set_height(pl, -clamp);
            pango_layout_set_ellipsize(pl, PANGO_ELLIPSIZE_END);
        } else {
            pango_layout_set_height(pl, -1);
            pango_layout_set_ellipsize(pl, PANGO_ELLIPSIZE_NONE);
        }
    } else if (!wraps && cs->text_overflow_ellipsis && isfinite(max_width_px) && max_width_px >= 0.0f) {
        int pw = (int)ceil(fmax(1.0, max_width_px) * PANGO_SCALE);
        pango_layout_set_width(pl, pw);
        pango_layout_set_height(pl, -1);
        pango_layout_set_ellipsize(pl, PANGO_ELLIPSIZE_END);
    } else {
        pango_layout_set_width(pl, -1);
        pango_layout_set_height(pl, -1);
        pango_layout_set_ellipsize(pl, PANGO_ELLIPSIZE_NONE);
    }

    pango_layout_set_auto_dir(pl, (cs->unicode_bidi == LP_UBIDI_PLAINTEXT) ? TRUE : FALSE);
    pango_layout_set_text(pl, eff_txt, (int)eff_len);

    if (cs->hyphens != LP_HYPHENS_NONE && cs->hyphenate_character_custom &&
        cs->hyphenate_character[0] != '\0' && wraps && isfinite(max_width_px) &&
        eff_len >= 2 && pango_layout_get_line_count(pl) > 1) {
        GSList *lines = pango_layout_get_lines_readonly(pl);
        size_t active_cnt = 0;
        uint8_t *active_sh = (uint8_t *)calloc(eff_len, 1);
        if (active_sh) {
            for (GSList *it = lines; it && it->next; it = it->next) {
                PangoLayoutLine *ln = (PangoLayoutLine *)it->data;
                if (!ln || ln->length < 2) continue;
                size_t end_i = (size_t)ln->start_index + (size_t)ln->length;
                if (end_i >= 2 && end_i <= eff_len &&
                    (unsigned char)eff_txt[end_i - 2] == 0xC2u &&
                    (unsigned char)eff_txt[end_i - 1] == 0xADu) {
                    active_sh[end_i - 2] = 1;
                    active_cnt++;
                }
            }
            if (active_cnt > 0) {
                size_t hc_len = strlen(cs->hyphenate_character);
                size_t max_out = eff_len + active_cnt * (hc_len + 1) + 1;
                char *patched = (char *)malloc(max_out);
                if (patched) {
                    size_t w = 0;
                    for (size_t i = 0; i < eff_len; ) {
                        if (i + 1 < eff_len &&
                            (unsigned char)eff_txt[i] == 0xC2u &&
                            (unsigned char)eff_txt[i + 1] == 0xADu) {
                            if (active_sh[i]) {
                                memcpy(patched + w, cs->hyphenate_character, hc_len);
                                w += hc_len;
                                patched[w++] = '\n';
                            }
                            i += 2;
                        } else {
                            patched[w++] = eff_txt[i++];
                        }
                    }
                    patched[w] = '\0';
                    PangoAttrList *no_hy = pango_attr_list_new();
                    pango_attr_list_insert(no_hy, pango_attr_insert_hyphens_new(FALSE));
                    if (fabsf(cs->letter_spacing) > 1e-4f) {
                        PangoAttribute *la = pango_attr_letter_spacing_new((int)lround((double)cs->letter_spacing * PANGO_SCALE));
                        la->start_index = (guint)indent_prefix;
                        la->end_index = (guint)w;
                        pango_attr_list_insert(no_hy, la);
                    }
                    if (indent_prefix == 3) {
                        PangoRectangle ink0 = {0, 0, 0, 0};
                        PangoRectangle log_ind = {0, 0, (int)lround((double)indent_px * PANGO_SCALE), 0};
                        PangoAttribute *sh = pango_attr_shape_new(&ink0, &log_ind);
                        sh->start_index = 0;
                        sh->end_index = 3;
                        pango_attr_list_insert(no_hy, sh);
                    }
                    pango_layout_set_attributes(pl, no_hy);
                    pango_attr_list_unref(no_hy);
                    pango_layout_set_text(pl, patched, (int)w);
                    free(collapsed_tabs);
                    collapsed_tabs = patched;
                    eff_txt = collapsed_tabs;
                    eff_len = w;
                }
            }
            free(active_sh);
        }
    }

    if (apply_tab_stops) {
        PangoAttrList *adjusted = pango_attr_list_copy(pango_layout_get_attributes(pl));
        if (!adjusted) {
            free(collapsed_tabs);
            return LP_NATIVE_RESOURCE_FAILURE;
        }
        for (size_t i = indent_prefix; i < eff_len; i++) {
            if (eff_txt[i] != '\t') continue;
            int line_idx = 0, x_pos = 0;
            pango_layout_index_to_line_x(pl, (int)i, FALSE, &line_idx, &x_pos);
            double pos_px = fmax(0.0, (double)x_pos / PANGO_SCALE);
            double corrected = 0.0;
            if (!lp_text_tab_advance(pos_px, css_tab_interval, css_tab_minimum, &corrected)) {
                pango_attr_list_unref(adjusted);
                free(collapsed_tabs);
                return LP_NATIVE_INVALID_METRICS;
            }
            double scaled = corrected * PANGO_SCALE;
            if (!isfinite(scaled) || scaled > INT_MAX) {
                pango_attr_list_unref(adjusted);
                free(collapsed_tabs);
                return LP_NATIVE_INVALID_METRICS;
            }
            PangoRectangle ink0 = {0, 0, 0, 0};
            PangoRectangle log_tab = {0, 0, (int)lround(scaled), 0};
            PangoAttribute *sh = pango_attr_shape_new(&ink0, &log_tab);
            sh->start_index = (guint)i;
            sh->end_index = (guint)(i + 1);
            pango_attr_list_insert(adjusted, sh);
            if (fabsf(cs->letter_spacing) > 1e-4f) {
                PangoAttribute *ls0 = pango_attr_letter_spacing_new(0);
                ls0->start_index = (guint)i;
                ls0->end_index = (guint)(i + 1);
                pango_attr_list_insert(adjusted, ls0);
            }
            pango_layout_set_attributes(pl, adjusted);
        }
        pango_attr_list_unref(adjusted);
    }
    free(collapsed_tabs);

    if (out_half_leading) *out_half_leading = half_lead;
    if (out_line_height) *out_line_height = target_lh;
    return LP_NATIVE_READY;
}


static LpNativeStatus pango_metrics(void *ctx,const LpNativeFontRequest *r,LpNativeFontMetrics *out,LpNativeError *err) {
    (void)err; LpTextMeasurer *tm=ctx;
    if(!isfinite(r->font_css_px)||r->font_css_px<=0||r->font_css_px>INT_MAX/PANGO_SCALE)return LP_NATIVE_INVALID_INPUT;
    struct PangoProvider *prov = (struct PangoProvider *)tm->platform;
    int32_t primary_face_idx = -1;
    char *fam = build_pango_family_list_ex(prov, r->style, 0x20u, false, &primary_face_idx, NULL);
    if(!fam)return LP_NATIVE_RESOURCE_FAILURE;
    const LpFontFaceDesc *primary_face = (primary_face_idx >= 0) ? &prov->faces[primary_face_idx].desc : NULL;
    PangoContext *pctx = pango_layout_get_context(prov->layout);
    PangoFontDescription *desc=pango_font_description_new();
    float font_px = r->font_css_px;
    pango_fill_font_desc(pctx, desc, fam, r->style, primary_face, font_px);
    if (r->style->font_size_adjust_kind == LP_FSA_NUMBER && r->style->font_size_adjust_value > 0.0f) {
        float actual_ratio = pango_measure_metric_ratio(pctx, desc, font_px, r->style->font_size_adjust_metric);
        float fsa_scale = lp_font_size_adjust_scale(r->style->font_size_adjust_value, actual_ratio);
        if (isfinite(fsa_scale) && fsa_scale > 0.0f && fabsf(fsa_scale - 1.0f) > 1e-4f) {
            float adj = fmaxf(1.0f, r->font_css_px * fsa_scale);
            if ((double)adj * PANGO_SCALE <= INT_MAX) {
                font_px = adj;
                pango_fill_font_desc(pctx, desc, fam, r->style, primary_face, font_px);
            }
        }
    }
    free(fam);
    PangoFontMetrics *m=pango_context_get_metrics(pctx,desc,pango_language_get_default());
    pango_font_description_free(desc);
    if (!m) return LP_NATIVE_MEASUREMENT_FAILED;
    float raw_asc = (float)pango_font_metrics_get_ascent(m) / (float)PANGO_SCALE;
    float raw_dsc = (float)pango_font_metrics_get_descent(m) / (float)PANGO_SCALE;
    pango_font_metrics_unref(m);
    out->normal_line_height_css_px = 0.0f;
    if (primary_face && (primary_face->has_ascent_override || primary_face->has_descent_override || primary_face->has_line_gap_override)) {
        float adj_asc = raw_asc, adj_dsc = raw_dsc, adj_gap = 0.0f;
        lp_font_face_apply_metrics(primary_face, r->font_css_px, raw_asc, raw_dsc, 0.0f, &adj_asc, &adj_dsc, &adj_gap);
        out->ascent_css_px = adj_asc + 0.5f * adj_gap;
        out->descent_css_px = adj_dsc + 0.5f * adj_gap;
        out->normal_line_height_css_px = adj_asc + adj_dsc + adj_gap;
    } else {
        out->ascent_css_px = raw_asc;
        out->descent_css_px = raw_dsc;
    }
    return LP_NATIVE_READY;
}
static LpNativeStatus pango_measure(void *ctx,const LpNativeTextRequest *r,LpNativeShapedText *out,LpNativeError *err) {
    (void)err; LpTextMeasurer *tm=ctx;
    if (r->text.length>INT32_MAX) return LP_NATIVE_INVALID_INPUT;
    struct PangoProvider *prov = (struct PangoProvider *)tm->platform;
    PangoLayout *pl=prov->layout;
    float cfg_lh = 0.0f;
    LpNativeStatus status=lp_measurer_configure_pango(tm,pl,(const char *)r->text.data,r->text.length,r->style,r->max_width_css_px,r->max_lines,NULL,&cfg_lh,err);
    if(status!=LP_NATIVE_READY)return status;
    if(!isfinite(r->half_leading_css_px)||fabs(2.0*r->half_leading_css_px*PANGO_SCALE)>INT_MAX)return LP_NATIVE_INVALID_INPUT;
    int32_t primary_face_idx = pango_resolve_face_for_cp(prov, r->style, 0x20u);
    const LpFontFaceDesc *pf = (primary_face_idx >= 0) ? &prov->faces[primary_face_idx].desc : NULL;
    bool has_overrides = pf && (pf->has_ascent_override || pf->has_descent_override || pf->has_line_gap_override);
    if (!has_overrides) {
        pango_layout_set_spacing(pl,(int)lround(2.0*r->half_leading_css_px*PANGO_SCALE));
    }
    PangoRectangle logical; pango_layout_get_extents(pl,NULL,&logical);
    bool preserve_tabs = (r->style->white_space == LP_WS_PRE || r->style->white_space == LP_WS_PRE_WRAP ||
                          r->style->white_space_collapse == LP_WSC_PRESERVE ||
                          r->style->white_space_collapse == LP_WSC_BREAK_SPACES);
    const char *pl_text = pango_layout_get_text(pl);
    size_t pl_len = pl_text ? strlen(pl_text) : 0;
    float css_width=0;
    for(int i=0;i<pango_layout_get_line_count(pl);i++){
        PangoLayoutLine *line=pango_layout_get_line_readonly(pl,i);
        if(!line)return LP_NATIVE_MEASUREMENT_FAILED;
        PangoRectangle extents;pango_layout_line_get_extents(line,NULL,&extents);
        bool last_is_tab = (preserve_tabs && pl_text && line->length > 0 &&
                            (size_t)(line->start_index + line->length) <= pl_len &&
                            pl_text[line->start_index + line->length - 1] == '\t');
        /* Match Chromium's observed trailing-tracking advance. CSS Text's
         * normative line-edge suppression remains a conformance gate. */
        float width=(float)extents.width/PANGO_SCALE+((line->length && !last_is_tab)?r->style->letter_spacing:0);
        if(!isfinite(width))return LP_NATIVE_INVALID_METRICS;
        css_width=fmaxf(css_width,width);
    }
    out->logical_width_css_px=css_width;
    out->lines=pango_layout_get_line_count(pl);
    if (has_overrides && isfinite(r->line_height_css_px) && r->line_height_css_px > 0.0f) {
        float eff_h = (float)out->lines * r->line_height_css_px - 2.0f * r->half_leading_css_px;
        out->logical_height_css_px = eff_h > 0.0f ? eff_h : 0.0f;
    } else {
        out->logical_height_css_px=(float)logical.height/PANGO_SCALE;
    }
    int lines=out->lines;
    if(r->max_lines>0 && lines>r->max_lines) lines=r->max_lines;
    PangoLayoutLine *ll=pango_layout_get_line_readonly(pl,lines-1);
    if(!ll) return LP_NATIVE_MEASUREMENT_FAILED;
    pango_layout_line_get_extents(ll,NULL,&logical);
    bool ll_last_is_tab = (preserve_tabs && pl_text && ll->length > 0 &&
                           (size_t)(ll->start_index + ll->length) <= pl_len &&
                           pl_text[ll->start_index + ll->length - 1] == '\t');
    out->last_line_width_css_px=fmaxf(0,(float)logical.width/PANGO_SCALE+((ll->length && !ll_last_is_tab)?r->style->letter_spacing:0));
    return LP_NATIVE_READY;
}

/* Match Chromium's trailing-tracking alignment without changing line breaks.
 * This is browser compatibility, not normative line-edge suppression. */
float lp_measurer_pango_tracking_offset(const LpComputedStyle *style) {
    if(!style)return 0;
    if(style->text_align==LP_TA_CENTER)return -style->letter_spacing*.5f;
    if(style->text_align==LP_TA_RIGHT||style->text_align==LP_TA_END)return -style->letter_spacing;
    return 0;
}

bool lp_pango_apply_font_palette(PangoLayout *pl,
                                 cairo_t *cr,
                                 const LpComputedStyle *cs,
                                 cairo_font_options_t **out_saved_ctx_opts) {
    if (out_saved_ctx_opts) *out_saved_ctx_opts = NULL;
    if (!pl || !cr || !cs || !cs->font_palette_spec) return false;
#if CAIRO_VERSION >= CAIRO_VERSION_ENCODE(1, 18, 0)
    /* Find the first shaped run font that carries an OpenType CPAL table. */
    hb_blob_t *cpal_blob = NULL;
    GSList *lines = pango_layout_get_lines_readonly(pl);
    for (GSList *ln = lines; ln && !cpal_blob; ln = ln->next) {
        PangoLayoutLine *line = (PangoLayoutLine *)ln->data;
        if (!line) continue;
        for (GSList *rn = line->runs; rn && !cpal_blob; rn = rn->next) {
            PangoGlyphItem *gi = (PangoGlyphItem *)rn->data;
            if (!gi || !gi->item || !gi->item->analysis.font) continue;
            hb_font_t *hbf = pango_font_get_hb_font(gi->item->analysis.font);
            if (!hbf) continue;
            hb_face_t *hface = hb_font_get_face(hbf);
            if (!hface) continue;
            hb_blob_t *b = hb_face_reference_table(hface, HB_TAG('C','P','A','L'));
            if (b && hb_blob_get_length(b) >= 12u) {
                cpal_blob = b;
            } else if (b) {
                hb_blob_destroy(b);
            }
        }
    }
    if (!cpal_blob) return false;
    unsigned int cpal_len = 0;
    const char *cpal_data = hb_blob_get_data(cpal_blob, &cpal_len);
    uint32_t colors[256];
    size_t entry_cnt = 0;
    bool ok = (cpal_data && cpal_len >= 12u) &&
              lp_font_cpal_resolve_palette((const uint8_t *)cpal_data, (size_t)cpal_len,
                                           cs->font_palette_spec, colors, 256u, &entry_cnt) &&
              entry_cnt > 0u;
    hb_blob_destroy(cpal_blob);
    if (!ok) return false;
    if (entry_cnt > 256u) entry_cnt = 256u;

    PangoContext *pctx = pango_layout_get_context(pl);
    if (!pctx) return false;
    const cairo_font_options_t *prev = pango_cairo_context_get_font_options(pctx);
    cairo_font_options_t *saved = prev ? cairo_font_options_copy(prev) : cairo_font_options_create();
    cairo_font_options_t *fo = prev ? cairo_font_options_copy(prev) : cairo_font_options_create();
    if (!saved || !fo) {
        if (saved) cairo_font_options_destroy(saved);
        if (fo) cairo_font_options_destroy(fo);
        return false;
    }
    cairo_font_options_set_color_mode(fo, CAIRO_COLOR_MODE_COLOR);
    cairo_font_options_set_color_palette(fo, CAIRO_COLOR_PALETTE_DEFAULT);
    for (size_t i = 0; i < entry_cnt; i++) {
        double a = (double)((colors[i] >> 24) & 0xFFu) / 255.0;
        double r = (double)((colors[i] >> 16) & 0xFFu) / 255.0;
        double g = (double)((colors[i] >> 8)  & 0xFFu) / 255.0;
        double b = (double)(colors[i] & 0xFFu) / 255.0;
        cairo_font_options_set_custom_palette_color(fo, (unsigned int)i, r, g, b, a);
    }
    pango_cairo_context_set_font_options(pctx, fo);
    pango_layout_context_changed(pl);
    cairo_set_font_options(cr, fo);
    cairo_font_options_destroy(fo);
    if (out_saved_ctx_opts) *out_saved_ctx_opts = saved;
    else cairo_font_options_destroy(saved);
    return true;
#else
    return false;
#endif
}

void lp_pango_restore_font_palette(PangoLayout *pl,
                                   cairo_font_options_t *saved_ctx_opts) {
    if (!saved_ctx_opts) return;
    if (pl) {
        PangoContext *pctx = pango_layout_get_context(pl);
        if (pctx) {
            pango_cairo_context_set_font_options(pctx, saved_ctx_opts);
            pango_layout_context_changed(pl);
        }
    }
    cairo_font_options_destroy(saved_ctx_opts);
}
