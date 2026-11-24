/*
 * Lakeport Desktop (Windows) — DirectWrite text measurer + drawing helpers (see text_dwrite.h)
 *
 * C++17 translation unit exposing a C ABI (extern "C"); the Windows SDK DirectWrite headers are
 * C++-only. Requires dwrite.lib (IDWriteFactory5: Windows 10 1703+).
 */
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <dwrite_3.h>

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#include "text_dwrite.h"
#include "../../lakeport-host/native/native_text_internal.h"
#include <limits.h>
#include <string>
#include <vector>
#include <algorithm>
#include <stdexcept>
#include <new>
#include <memory>

#define LP_DW_RESOLVE_SLOTS    64
#define LP_DW_UNBOUNDED_WIDTH  1.0e6f

/* ---------------------------------------------------------------------------------------------- */

namespace {

struct FontFileRec {
    std::string file_name;
    std::string stem;
    std::wstring family;
    std::string family_utf8;
    UINT16   upem;
    INT32    ascent;
    INT32    descent;
    INT32    line_gap;
};

struct DwRegisteredFace {
    LpFontFaceDesc desc;
    bool           loaded;
    std::wstring   alias_wide;
    std::string    alias_utf8;
    UINT16         upem;
    INT32          ascent;
    INT32          descent;
    INT32          line_gap;
    INT32          underline_pos;
    UINT16         underline_thick;
    DWRITE_FONT_WEIGHT  dw_weight;
    DWRITE_FONT_STYLE   dw_style;
    DWRITE_FONT_STRETCH dw_stretch;
    std::vector<uint8_t> raw_sfnt;
    bool                 has_cpal;
    DwRegisteredFace()
        : loaded(false), upem(1000), ascent(800), descent(200), line_gap(0),
          underline_pos(0), underline_thick(0),
          dw_weight(DWRITE_FONT_WEIGHT_NORMAL), dw_style(DWRITE_FONT_STYLE_NORMAL),
          dw_stretch(DWRITE_FONT_STRETCH_NORMAL), has_cpal(false) {
        lp_font_face_desc_init(&desc);
    }
    ~DwRegisteredFace() { lp_font_face_desc_free(&desc); }
    DwRegisteredFace(DwRegisteredFace &&o) noexcept
        : desc(o.desc), loaded(o.loaded), alias_wide(std::move(o.alias_wide)),
          alias_utf8(std::move(o.alias_utf8)), upem(o.upem), ascent(o.ascent),
          descent(o.descent), line_gap(o.line_gap),
          underline_pos(o.underline_pos), underline_thick(o.underline_thick),
          dw_weight(o.dw_weight), dw_style(o.dw_style), dw_stretch(o.dw_stretch),
          raw_sfnt(std::move(o.raw_sfnt)), has_cpal(o.has_cpal) {
        lp_font_face_desc_init(&o.desc);
        o.has_cpal = false;
    }
    DwRegisteredFace &operator=(DwRegisteredFace &&o) noexcept {
        if (this != &o) {
            lp_font_face_desc_free(&desc);
            desc = o.desc;
            loaded = o.loaded;
            alias_wide = std::move(o.alias_wide);
            alias_utf8 = std::move(o.alias_utf8);
            upem = o.upem; ascent = o.ascent; descent = o.descent; line_gap = o.line_gap;
            underline_pos = o.underline_pos; underline_thick = o.underline_thick;
            dw_weight = o.dw_weight; dw_style = o.dw_style; dw_stretch = o.dw_stretch;
            raw_sfnt = std::move(o.raw_sfnt);
            has_cpal = o.has_cpal;
            lp_font_face_desc_init(&o.desc);
            o.has_cpal = false;
        }
        return *this;
    }
    DwRegisteredFace(const DwRegisteredFace &) = delete;
    DwRegisteredFace &operator=(const DwRegisteredFace &) = delete;
};

struct DwPalCacheEntry {
    int32_t                        face_idx;
    uint64_t                       hash;
    IDWriteInMemoryFontFileLoader *loader;
    IDWriteFontCollection1        *coll;
    std::wstring                   alias_wide;
};

struct ResolveSlot {
    bool     used;
    std::string css_family;
    int32_t  weight;
    bool     italic;
    float    stretch_pct;
    std::wstring family;
    std::string family_utf8;
    bool     private_font;
    int32_t  ff_index;
    bool     has_urange;
    UINT16   upem;
    INT32    ascent;
    INT32    descent;
    INT32    line_gap;
    INT32    underline_pos;
    UINT16   underline_thick;
};

template <typename T>
void safe_release(T *&p) {
    if (p) {
        p->Release();
        p = nullptr;
    }
}

}  // namespace

struct DwProvider {
    volatile LONG refs;
    float                          density;
    float                          font_scale;
    IDWriteFactory5               *factory;
    IDWriteInMemoryFontFileLoader *loader;
    IDWriteFontSetBuilder1        *builder;
    IDWriteFontCollection1        *priv;
    IDWriteFontCollection         *sys;
    IDWriteInMemoryFontFileLoader *ff_loader;
    IDWriteFontCollection1        *ff_priv;
    uint64_t                       ff_gen;
    std::vector<DwRegisteredFace>  ff_faces;
    std::vector<const LpFontFaceDesc *> ff_ptrs;
    std::unique_ptr<bool[]>        ff_loaded;
    std::vector<DwPalCacheEntry>   pal_cache;
    std::vector<FontFileRec> files;
    std::vector<std::string> directories;
    size_t                         file_count;
    ResolveSlot                    resolve[LP_DW_RESOLVE_SLOTS];
    size_t                         resolve_cursor;

};

/* ---- small helpers ---------------------------------------------------------------------------- */

static wchar_t *utf8_to_wide(const char *s, UINT32 *out_len) {
    if (!s) s = "";
    if(strlen(s)>=INT_MAX) return nullptr;
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, NULL, 0);
    if (n <= 0) return nullptr;
    wchar_t *w = (wchar_t *)malloc((size_t)n * sizeof(wchar_t));
    if (!w) return NULL;
    if(MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, w, n)!=n) {free(w);return nullptr;}
    if (out_len) *out_len = (UINT32)(n - 1);
    return w;
}

static std::string wide_to_utf8(const wchar_t *w) {
    int n=WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS,w,-1,nullptr,0,nullptr,nullptr);
    if(n<=0) throw std::runtime_error("UTF-16 representation");
    std::string out((size_t)n,0);
    if(WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,w,-1,&out[0],n,nullptr,nullptr)!=n)
        throw std::runtime_error("UTF-16 conversion");
    out.resize(n-1); return out;
}
static void lower_ascii(char *s) {
    for (; *s; s++) {
        if (*s >= 'A' && *s <= 'Z') *s = (char)(*s - 'A' + 'a');
    }
}

static float snap64_up(float v) {
    if (!(v > 0.0f)) return 0.0f;
    /* CSS LayoutUnit-style 1/64 px resolution, rounding up while ignoring float noise. */
    double s = ceil((double)v * 64.0 - 1e-3) / 64.0;
    return (float)s;
}

/* ---- Font registration ------------------------------------------------------------------------ */

static bool ensure_factory(DwProvider *tm) {
    if (tm->factory) return true;
    HRESULT hr = DWriteCreateFactory(DWRITE_FACTORY_TYPE_ISOLATED, __uuidof(IDWriteFactory5),
                                     reinterpret_cast<IUnknown **>(&tm->factory));
    if (FAILED(hr) || !tm->factory) {
        tm->factory = nullptr;
        return false;
    }
    tm->factory->GetSystemFontCollection(&tm->sys, FALSE);
    return true;
}

/* DirectWrite factory/font interfaces are free-threaded. Final release may run
 * on a frame reader thread; this provider owns no apartment-bound D2D objects.
 * Measurement/cache mutation remains serialized by the owning host. */
static void dw_clear_palette_cache(DwProvider *tm) {
    if (!tm) return;
    for (auto &e : tm->pal_cache) {
        safe_release(e.coll);
        if (e.loader && tm->factory) tm->factory->UnregisterFontFileLoader(e.loader);
        safe_release(e.loader);
    }
    tm->pal_cache.clear();
}

static void provider_release(void *ctx) {
    DwProvider *tm=(DwProvider *)ctx;
    if (InterlockedDecrement(&tm->refs)) return;
    dw_clear_palette_cache(tm);
    safe_release(tm->ff_priv);
    if (tm->ff_loader && tm->factory) tm->factory->UnregisterFontFileLoader(tm->ff_loader);
    safe_release(tm->ff_loader);
    safe_release(tm->priv); safe_release(tm->builder);
    if (tm->loader && tm->factory) tm->factory->UnregisterFontFileLoader(tm->loader);
    safe_release(tm->loader); safe_release(tm->sys); safe_release(tm->factory); delete tm;
}
static bool provider_retain(void *ctx) {
    DwProvider *tm=(DwProvider *)ctx;
    LONG n=InterlockedCompareExchange(&tm->refs,0,0);
    while(n>0 && n<LONG_MAX) { LONG old=InterlockedCompareExchange(&tm->refs,n+1,n); if(old==n) return true; n=old; }
    return false;
}
static bool has_font_ext(const char *name) {
    size_t n = strlen(name);
    if (n < 5) return false;
    const char *ext = name + n - 4;
    return _stricmp(ext, ".ttf") == 0 || _stricmp(ext, ".otf") == 0;
}

/* A candidate owns all COM resources until the complete environment is ready.
 * Published providers (including any retained frame) are never mutated. */
static bool load_directory(DwProvider *tm,const char *dir) {
    std::string pattern=std::string(dir)+"\\*";
    wchar_t *wp=utf8_to_wide(pattern.c_str(),nullptr);
    if(!wp) return false;
    WIN32_FIND_DATAW fd{};
    HANDLE h=FindFirstFileW(wp,&fd); free(wp);
    if(h==INVALID_HANDLE_VALUE) return false;
    std::vector<std::wstring> names;
    try {
        do {
            if(!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) {
                std::string nm=wide_to_utf8(fd.cFileName);
                if(has_font_ext(nm.c_str())) names.emplace_back(fd.cFileName);
            }
        } while(FindNextFileW(h,&fd));
        DWORD err=GetLastError(); FindClose(h); h=INVALID_HANDLE_VALUE;
        if(err!=ERROR_NO_MORE_FILES) return false;
        std::sort(names.begin(),names.end());
    } catch(...) { if(h!=INVALID_HANDLE_VALUE) FindClose(h); throw; }
    for(const auto &name:names) {
        std::string path=std::string(dir)+"\\"+wide_to_utf8(name.c_str());
        wchar_t *wpath=utf8_to_wide(path.c_str(),nullptr);
        FILE *f=wpath ? _wfopen(wpath,L"rb") : nullptr; free(wpath);
        if(!f) return false;
        if(_fseeki64(f,0,SEEK_END)) {fclose(f);return false;}
        __int64 size=_ftelli64(f);
        if(size<=0 || size>UINT32_MAX || _fseeki64(f,0,SEEK_SET)) {fclose(f);return false;}
        void *data=malloc((size_t)size);
        size_t rd=data ? fread(data,1,(size_t)size,f):0; fclose(f);
        if(!data || rd!=(size_t)size) {free(data);return false;}
        IDWriteFontFile *file=nullptr;
        HRESULT hr=tm->loader->CreateInMemoryFontFileReference(tm->factory,data,(UINT32)size,nullptr,&file);
        free(data); if(FAILED(hr) || !file) return false;
        IDWriteFontFaceReference *ref=nullptr;
        IDWriteFontFace3 *face=nullptr;
        IDWriteLocalizedStrings *ls=nullptr;
        FontFileRec rec{};
        bool ok=false;
        try {
            rec.file_name=wide_to_utf8(name.c_str());
            rec.stem=rec.file_name.substr(0,rec.file_name.find_first_of("-."));
            lower_ascii(rec.stem.data());
            if(SUCCEEDED(tm->factory->CreateFontFaceReference(file,0,DWRITE_FONT_SIMULATIONS_NONE,&ref)) &&
               SUCCEEDED(ref->CreateFontFace(&face)) && SUCCEEDED(face->GetFamilyNames(&ls))) {
                UINT32 idx=0,len=0; BOOL exists=FALSE;
                hr=ls->FindLocaleName(L"en-us",&idx,&exists); if(!exists) idx=0;
                if(SUCCEEDED(hr) && SUCCEEDED(ls->GetStringLength(idx,&len)) && len<UINT32_MAX) {
                    rec.family.resize((size_t)len+1);
                    if(SUCCEEDED(ls->GetString(idx,rec.family.data(),len+1))) {
                        rec.family.resize(len); rec.family_utf8=wide_to_utf8(rec.family.c_str());
                        DWRITE_FONT_METRICS fm{}; face->GetMetrics(&fm);
                        rec.upem=fm.designUnitsPerEm; rec.ascent=fm.ascent; rec.descent=fm.descent; rec.line_gap=fm.lineGap;
                        ok=rec.upem && !rec.family.empty() && SUCCEEDED(tm->builder->AddFontFile(file));
                        if(ok) tm->files.push_back(std::move(rec));
                    }
                }
            }
        } catch(...) {safe_release(ls);safe_release(face);safe_release(ref);safe_release(file);throw;}
        safe_release(ls);safe_release(face);safe_release(ref);safe_release(file);
        if(!ok) return false;
    }
    tm->file_count=tm->files.size(); return true;
}
extern "C" size_t lp_measurer_register_fonts_dir(LpTextMeasurer *shared,const char *dir) {
    DwProvider *old=shared ? (DwProvider *)shared->callbacks.context:nullptr;
    if(!old || InterlockedCompareExchange(&old->refs,0,0)!=1 || !dir || !*dir) return 0;
    DwProvider *p=new(std::nothrow) DwProvider{};
    if(!p) return 0;
    p->refs=1; p->density=old->density;p->font_scale=old->font_scale;
    try {
        p->directories=old->directories; p->directories.emplace_back(dir);
        if(!ensure_factory(p) || FAILED(p->factory->CreateInMemoryFontFileLoader(&p->loader)) ||
           FAILED(p->factory->RegisterFontFileLoader(p->loader)) ||
           FAILED(p->factory->CreateFontSetBuilder(&p->builder))) {provider_release(p);return 0;}
        for(const auto &d:p->directories) if(!load_directory(p,d.c_str())) {provider_release(p);return 0;}
        size_t added=p->file_count-old->file_count;
        if(!added) {provider_release(p);return 0;}
        IDWriteFontSet *set=nullptr;
        HRESULT hr=p->builder->CreateFontSet(&set);
        if(SUCCEEDED(hr)) hr=p->factory->CreateFontCollectionFromFontSet(set,&p->priv);
        safe_release(set);
        if(FAILED(hr) || !p->priv) {provider_release(p);return 0;}
        shared->callbacks.context=p; shared->callbacks.font_environment_id=(uint64_t)(uintptr_t)p;
        lp_measurer_cache_reset(shared); provider_release(old); return added;
    } catch(...) {provider_release(p);return 0;}
}

/* ---- Font resolution -------------------------------------------------------------------------- */

static bool collection_has(IDWriteFontCollection *c, const wchar_t *fam, UINT32 *out_idx) {
    if (!c || !fam || !*fam) return false;
    UINT32 idx = 0;
    BOOL exists = FALSE;
    if (FAILED(c->FindFamilyName(fam, &idx, &exists)) || !exists) return false;
    if (out_idx) *out_idx = idx;
    return true;
}

static const FontFileRec *private_by_stem(DwProvider *tm, const char *stem_lower) {
    for (size_t i = 0; i < tm->file_count; i++) {
        if (strcmp(tm->files[i].stem.c_str(), stem_lower) == 0 && tm->files[i].family[0]) return &tm->files[i];
    }
    return nullptr;
}

static bool load_metrics(IDWriteFontCollection *c, const wchar_t *fam, int32_t weight, bool italic,
                         UINT16 *upem, INT32 *asc, INT32 *dsc, INT32 *gap,
                         INT32 *upos, UINT16 *uthick) {
    UINT32 idx = 0;
    if (!collection_has(c, fam, &idx)) return false;
    IDWriteFontFamily *family = nullptr;
    if (FAILED(c->GetFontFamily(idx, &family)) || !family) return false;
    IDWriteFont *font = nullptr;
    HRESULT hr = family->GetFirstMatchingFont((DWRITE_FONT_WEIGHT)weight, DWRITE_FONT_STRETCH_NORMAL,
                                              italic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL, &font);
    family->Release();
    if (FAILED(hr) || !font) return false;
    DWRITE_FONT_METRICS fm;
    font->GetMetrics(&fm);
    font->Release();
    *upem = fm.designUnitsPerEm ? fm.designUnitsPerEm : 1000;
    *asc = (INT32)fm.ascent;
    *dsc = (INT32)fm.descent;
    *gap = (INT32)fm.lineGap;
    if (upos) *upos = (INT32)fm.underlinePosition;
    if (uthick) *uthick = fm.underlineThickness;
    return true;
}

static bool dw_clone_face_desc(const LpFontFaceDesc *src, LpFontFaceDesc *dst) {
    if (!src || !dst) return false;
    *dst = *src;
    dst->family = nullptr;
    dst->srcs = nullptr;
    dst->src_count = 0;
    dst->unicode_ranges = nullptr;
    dst->unicode_range_count = 0;
    if (src->family) {
        size_t fl = strlen(src->family);
        dst->family = (char *)malloc(fl + 1);
        if (!dst->family) return false;
        memcpy(dst->family, src->family, fl + 1);
    }
    if (src->unicode_range_count > 0 && src->unicode_ranges) {
        dst->unicode_ranges = (LpUnicodeRange *)malloc((size_t)src->unicode_range_count * sizeof(LpUnicodeRange));
        if (!dst->unicode_ranges) { free(dst->family); dst->family = nullptr; return false; }
        memcpy(dst->unicode_ranges, src->unicode_ranges, (size_t)src->unicode_range_count * sizeof(LpUnicodeRange));
        dst->unicode_range_count = src->unicode_range_count;
    }
    return true;
}

static bool dw_find_local_font_ref(IDWriteFontCollection *coll, const wchar_t *wname,
                                   IDWriteFontFaceReference **out_ref) {
    *out_ref = nullptr;
    if (!coll || !wname || !*wname) return false;
    UINT32 fam_count = coll->GetFontFamilyCount();
    for (UINT32 fi = 0; fi < fam_count; fi++) {
        IDWriteFontFamily *fam = nullptr;
        if (FAILED(coll->GetFontFamily(fi, &fam)) || !fam) continue;
        bool fam_name_hit = false;
        IDWriteLocalizedStrings *fnames = nullptr;
        if (SUCCEEDED(fam->GetFamilyNames(&fnames)) && fnames) {
            UINT32 sc = fnames->GetCount();
            for (UINT32 si = 0; si < sc; si++) {
                UINT32 sl = 0;
                if (SUCCEEDED(fnames->GetStringLength(si, &sl)) && sl < 512) {
                    std::wstring buf((size_t)sl + 1, L'\0');
                    if (SUCCEEDED(fnames->GetString(si, buf.data(), sl + 1)) && _wcsicmp(buf.c_str(), wname) == 0) {
                        fam_name_hit = true;
                        break;
                    }
                }
            }
            fnames->Release();
        }
        UINT32 fc = fam->GetFontCount();
        for (UINT32 j = 0; j < fc; j++) {
            IDWriteFont *font = nullptr;
            if (FAILED(fam->GetFont(j, &font)) || !font) continue;
            bool hit = false;
            DWRITE_INFORMATIONAL_STRING_ID ids[2] = {
                DWRITE_INFORMATIONAL_STRING_FULL_NAME,
                DWRITE_INFORMATIONAL_STRING_POSTSCRIPT_NAME
            };
            for (int k = 0; k < 2 && !hit; k++) {
                IDWriteLocalizedStrings *ls = nullptr;
                BOOL exists = FALSE;
                if (SUCCEEDED(font->GetInformationalStrings(ids[k], &ls, &exists)) && exists && ls) {
                    UINT32 sc = ls->GetCount();
                    for (UINT32 si = 0; si < sc; si++) {
                        UINT32 sl = 0;
                        if (SUCCEEDED(ls->GetStringLength(si, &sl)) && sl < 512) {
                            std::wstring buf((size_t)sl + 1, L'\0');
                            if (SUCCEEDED(ls->GetString(si, buf.data(), sl + 1)) && _wcsicmp(buf.c_str(), wname) == 0) {
                                hit = true;
                                break;
                            }
                        }
                    }
                }
                safe_release(ls);
            }
            if (!hit && fam_name_hit && j == 0) hit = true;
            if (hit) {
                IDWriteFont3 *font3 = nullptr;
                if (SUCCEEDED(font->QueryInterface(__uuidof(IDWriteFont3), reinterpret_cast<void **>(&font3))) && font3) {
                    font3->GetFontFaceReference(out_ref);
                    font3->Release();
                }
            }
            font->Release();
            if (*out_ref) { fam->Release(); return true; }
        }
        fam->Release();
    }
    return false;
}

static bool dw_add_ref_as_alias(IDWriteFontSetBuilder1 *builder, IDWriteFontFaceReference *ref,
                                const std::wstring &alias_w, DwRegisteredFace &rec) {
    if (!builder || !ref) return false;
    IDWriteFontFace3 *face = nullptr;
    if (FAILED(ref->CreateFontFace(&face)) || !face) return false;
    DWRITE_FONT_METRICS fm{};
    face->GetMetrics(&fm);
    rec.upem = fm.designUnitsPerEm;
    rec.ascent = (INT32)fm.ascent;
    rec.descent = (INT32)fm.descent;
    rec.line_gap = (INT32)fm.lineGap;
    rec.underline_pos = (INT32)fm.underlinePosition;
    rec.underline_thick = fm.underlineThickness;
    rec.dw_weight = face->GetWeight();
    rec.dw_style = face->GetStyle();
    rec.dw_stretch = face->GetStretch();
    face->Release();
    if (!rec.upem) return false;
    DWRITE_FONT_PROPERTY props[2] = {};
    props[0].propertyId = DWRITE_FONT_PROPERTY_ID_FAMILY_NAME;
    props[0].propertyValue = alias_w.c_str();
    props[0].localeName = L"en-us";
    props[1].propertyId = DWRITE_FONT_PROPERTY_ID_PREFERRED_FAMILY_NAME;
    props[1].propertyValue = alias_w.c_str();
    props[1].localeName = L"en-us";
    return SUCCEEDED(builder->AddFontFaceReference(ref, props, 2));
}

extern "C" bool lp_measurer_register_font_faces(LpTextMeasurer *shared,
                                                const LpCssStylesheet *sheet,
                                                LpViewport viewport,
                                                const char *base_dir) try {
    DwProvider *tm = shared ? (DwProvider *)shared->callbacks.context : nullptr;
    if (!tm || !ensure_factory(tm)) return false;

    IDWriteInMemoryFontFileLoader *new_loader = nullptr;
    IDWriteFontSetBuilder1 *new_builder = nullptr;
    IDWriteFontCollection1 *new_priv = nullptr;
    std::vector<DwRegisteredFace> new_faces;
    std::vector<const LpFontFaceDesc *> new_ptrs;
    std::unique_ptr<bool[]> new_loaded;
    uint64_t gen = tm->ff_gen + 1;

    if (sheet && sheet->font_face_count > 0) {
        if (FAILED(tm->factory->CreateInMemoryFontFileLoader(&new_loader)) || !new_loader ||
            FAILED(tm->factory->RegisterFontFileLoader(new_loader)) ||
            FAILED(tm->factory->CreateFontSetBuilder(&new_builder)) || !new_builder) {
            if (new_loader) { tm->factory->UnregisterFontFileLoader(new_loader); new_loader->Release(); }
            safe_release(new_builder);
            return false;
        }
        size_t n = sheet->font_face_count;
        new_faces.resize(n);
        new_ptrs.resize(n);
        new_loaded.reset(new bool[n]());
        bool any_loaded = false;
        for (size_t i = 0; i < n; i++) {
            const LpCssFontFace *ff = &sheet->font_faces[i];
            new_ptrs[i] = &new_faces[i].desc;
            new_loaded[i] = false;
            if (!ff->parsed.valid || !lpcss_font_face_matches(ff, viewport)) continue;
            if (!dw_clone_face_desc(&ff->parsed, &new_faces[i].desc)) continue;
            char alias_buf[64];
            snprintf(alias_buf, sizeof(alias_buf), "__lp_ff_%llu_%zu", (unsigned long long)gen, i);
            std::unique_ptr<wchar_t, decltype(&free)> aw(utf8_to_wide(alias_buf, nullptr), &free);
            if (!aw) continue;
            std::wstring alias_w(aw.get());
            for (uint8_t si = 0; si < ff->parsed.src_count; si++) {
                LpFontFaceLoadedSrc loaded{};
                if (!lp_font_face_load_src_item(&ff->parsed.srcs[si], base_dir, &loaded)) continue;
                bool ok = false;
                if (loaded.is_local) {
                    std::unique_ptr<wchar_t, decltype(&free)> wloc(utf8_to_wide(loaded.local_name, nullptr), &free);
                    if (wloc) {
                        IDWriteFontFaceReference *ref = nullptr;
                        if (dw_find_local_font_ref(tm->priv, wloc.get(), &ref) ||
                            dw_find_local_font_ref(tm->sys, wloc.get(), &ref)) {
                            ok = dw_add_ref_as_alias(new_builder, ref, alias_w, new_faces[i]);
                            safe_release(ref);
                        }
                    }
                } else if (loaded.bytes && loaded.len >= 12 && loaded.len <= UINT32_MAX) {
                    IDWriteFontFile *file = nullptr;
                    if (SUCCEEDED(new_loader->CreateInMemoryFontFileReference(
                            tm->factory, loaded.bytes, (UINT32)loaded.len, nullptr, &file)) && file) {
                        IDWriteFontFaceReference *ref = nullptr;
                        if (SUCCEEDED(tm->factory->CreateFontFaceReference(
                                file, 0, DWRITE_FONT_SIMULATIONS_NONE, &ref)) && ref) {
                            ok = dw_add_ref_as_alias(new_builder, ref, alias_w, new_faces[i]);
                            ref->Release();
                        }
                        file->Release();
                    }
                    if (ok && lp_font_sfnt_has_cpal(loaded.bytes, loaded.len)) {
                        new_faces[i].raw_sfnt.assign(loaded.bytes, loaded.bytes + loaded.len);
                        new_faces[i].has_cpal = true;
                    }
                }
                lp_font_face_loaded_src_free(&loaded);
                if (ok) {
                    new_faces[i].alias_wide = alias_w;
                    new_faces[i].alias_utf8 = alias_buf;
                    new_faces[i].loaded = true;
                    new_loaded[i] = true;
                    any_loaded = true;
                    break;
                }
            }
        }
        if (any_loaded) {
            IDWriteFontSet *set = nullptr;
            HRESULT hr = new_builder->CreateFontSet(&set);
            if (SUCCEEDED(hr) && set) hr = tm->factory->CreateFontCollectionFromFontSet(set, &new_priv);
            safe_release(set);
            if (FAILED(hr) || !new_priv) {
                safe_release(new_builder);
                tm->factory->UnregisterFontFileLoader(new_loader);
                safe_release(new_loader);
                return false;
            }
        } else {
            tm->factory->UnregisterFontFileLoader(new_loader);
            safe_release(new_loader);
        }
        safe_release(new_builder);
    }

    dw_clear_palette_cache(tm);
    safe_release(tm->ff_priv);
    if (tm->ff_loader) {
        tm->factory->UnregisterFontFileLoader(tm->ff_loader);
        safe_release(tm->ff_loader);
    }
    tm->ff_loader = new_loader;
    tm->ff_priv = new_priv;
    tm->ff_gen = gen;
    tm->ff_faces = std::move(new_faces);
    tm->ff_ptrs.resize(tm->ff_faces.size());
    for (size_t i = 0; i < tm->ff_faces.size(); i++) tm->ff_ptrs[i] = &tm->ff_faces[i].desc;
    tm->ff_loaded = std::move(new_loaded);
    for (size_t i = 0; i < LP_DW_RESOLVE_SLOTS; i++) tm->resolve[i].used = false;
    lp_measurer_cache_reset(shared);
    return true;
} catch(...) { return false; }

static bool dw_is_css_generic(const char *t) {
    return _stricmp(t, "sans-serif") == 0 || _stricmp(t, "serif") == 0 ||
           _stricmp(t, "monospace") == 0 || _stricmp(t, "cursive") == 0 ||
           _stricmp(t, "fantasy") == 0 || _stricmp(t, "system-ui") == 0 ||
           _stricmp(t, "ui-sans-serif") == 0 || _stricmp(t, "ui-serif") == 0 ||
           _stricmp(t, "ui-monospace") == 0 || _stricmp(t, "ui-rounded") == 0 ||
           _stricmp(t, "math") == 0 || _stricmp(t, "emoji") == 0;
}

static bool dw_family_has_ff(const DwProvider *tm, const char *fam_name, bool *out_has_urange) {
    if (!tm || tm->ff_faces.empty() || !fam_name || !*fam_name) return false;
    bool found = false;
    for (size_t i = 0; i < tm->ff_faces.size(); i++) {
        if (!tm->ff_loaded[i] || !tm->ff_faces[i].desc.family) continue;
        if (_stricmp(tm->ff_faces[i].desc.family, fam_name) == 0) {
            found = true;
            if (out_has_urange && tm->ff_faces[i].desc.unicode_range_count > 0) *out_has_urange = true;
        }
    }
    return found;
}

static int32_t dw_resolve_face_for_cp(const DwProvider *tm, const LpComputedStyle *cs, uint32_t cp) {
    if (!tm || tm->ff_faces.empty() || !tm->ff_priv || !cs || !cs->font_family || !*cs->font_family) return -1;
    float weight = (float)(cs->font_weight < 1 ? 400 : cs->font_weight);
    float stretch = (cs->font_stretch > 0.0f) ? cs->font_stretch : 100.0f;
    const char *cur = cs->font_family;
    std::vector<char> tok(strlen(cur) + 1, '\0');
    bool quoted = false;
    while (lp_font_next_family_token(&cur, tok.data(), tok.size(), &quoted)) {
        if (!quoted && dw_is_css_generic(tok.data())) continue;
        int32_t idx = lp_font_face_match_family(tm->ff_ptrs.data(), tm->ff_loaded.get(), tm->ff_faces.size(),
                                                tok.data(), weight, cs->italic, stretch, cp);
        if (idx >= 0) return idx;
    }
    return -1;
}

static int32_t clamp_weight(int32_t w) {
    if (w < 100) return 400;
    if (w > 900) return 900;
    return w;
}

static bool is_generic_sans(const char *t) {
    static const char *const k[] = { "sans-serif", "system-ui", "ui-sans-serif", "-apple-system",
                                     "blinkmacsystemfont", "segoe ui", "roboto", "lakeportsans",
                                     "lakeport sans", nullptr };
    for (int i = 0; k[i]; i++) if (strcmp(t, k[i]) == 0) return true;
    return false;
}

static bool resolve_font_impl(DwProvider *tm, const LpComputedStyle *cs, uint32_t cp, bool skip_ff, ResolveSlot &slot) {
    const char *css = cs->font_family ? cs->font_family : "";
    int32_t weight = clamp_weight(cs->font_weight);
    bool italic = cs->italic;
    float stretch = (cs->font_stretch > 0.0f) ? cs->font_stretch : 100.0f;
    slot = ResolveSlot{};
    slot.used = true;
    slot.css_family = css;
    slot.weight = weight;
    slot.italic = italic;
    slot.stretch_pct = stretch;
    slot.ff_index = -1;
    slot.has_urange = false;

    bool found = false;
    IDWriteFontCollection *priv = tm->priv;
    const char *cur = css;
    std::vector<char> tok_buf(strlen(css) + 1, '\0');
    bool quoted = false;
    while (lp_font_next_family_token(&cur, tok_buf.data(), tok_buf.size(), &quoted)) {
        std::string tok(tok_buf.data()), low = tok;
        lower_ascii(low.data());

        bool has_ur = false;
        if (!tm->ff_faces.empty() && tm->ff_priv && (quoted || !dw_is_css_generic(tok.c_str())) &&
            dw_family_has_ff(tm, tok.c_str(), &has_ur)) {
            if (has_ur) slot.has_urange = true;
            if (!skip_ff && !found) {
                int32_t idx = lp_font_face_match_family(tm->ff_ptrs.data(), tm->ff_loaded.get(), tm->ff_faces.size(),
                                                        tok.c_str(), (float)weight, italic, stretch, cp);
                if (idx >= 0) {
                    const DwRegisteredFace &rf = tm->ff_faces[idx];
                    slot.family = rf.alias_wide;
                    slot.family_utf8 = rf.alias_utf8;
                    slot.private_font = true;
                    slot.ff_index = idx;
                    slot.upem = rf.upem;
                    slot.ascent = rf.ascent;
                    slot.descent = rf.descent;
                    slot.line_gap = rf.line_gap;
                    slot.underline_pos = rf.underline_pos;
                    slot.underline_thick = rf.underline_thick;
                    found = true;
                }
            }
            /* Shadow any local font of the same family name per CSS Fonts 4 §5.2. */
            continue;
        }
        if (found) continue;

        const char *stems_sans[] = { "lakeportsans", "inter", nullptr };
        if (is_generic_sans(low.c_str()) || strcmp(low.c_str(), "inter") == 0) {
            const char *const *stems = stems_sans;
            const char *only_inter[] = { "inter", "lakeportsans", nullptr };
            if (strcmp(low.c_str(), "inter") == 0) stems = only_inter;
            for (int s = 0; stems[s] && !found; s++) {
                const FontFileRec *fr = private_by_stem(tm, stems[s]);
                if (fr && collection_has(priv, fr->family.c_str(), nullptr)) {
                    slot.family = fr->family;
                    slot.private_font = true;
                    found = true;
                }
            }
            continue;
        }
        if (strcmp(low.c_str(), "monospace") == 0 || strcmp(low.c_str(), "ui-monospace") == 0 || strcmp(low.c_str(), "menlo") == 0 ||
            strcmp(low.c_str(), "sfmono-regular") == 0) {
            if (collection_has(tm->sys, L"Consolas", nullptr)) {
                slot.family = L"Consolas";
                found = true;
            }
            continue;
        }
        std::unique_ptr<wchar_t, decltype(&free)> token(utf8_to_wide(tok.c_str(), nullptr), &free);
        wchar_t *wtok = token.get();
        if (!wtok) return false;
        if (collection_has(priv, wtok, nullptr)) {
            slot.family = wtok;
            slot.private_font = true;
            found = true;
        } else {
            const FontFileRec *fr = private_by_stem(tm, low.c_str());
            if (fr && collection_has(priv, fr->family.c_str(), nullptr)) {
                slot.family = fr->family;
                slot.private_font = true;
                found = true;
            } else if (wtok && collection_has(tm->sys, wtok, nullptr)) {
                slot.family = wtok;
                found = true;
            }
        }
    }
    if (!found) {
        const char *fallback_stems[] = { "lakeportsans", "inter", nullptr };
        for (int s = 0; fallback_stems[s] && !found; s++) {
            const FontFileRec *fr = private_by_stem(tm, fallback_stems[s]);
            if (fr && collection_has(priv, fr->family.c_str(), nullptr)) {
                slot.family = fr->family;
                slot.private_font = true;
                found = true;
            }
        }
    }
    if (!found && collection_has(tm->sys, L"Segoe UI", nullptr)) {
        slot.family = L"Segoe UI";
        found = true;
    }
    if (!found) return false;
    if (slot.ff_index < 0) {
        IDWriteFontCollection *coll = slot.private_font ? (IDWriteFontCollection *)priv : tm->sys;
        if (!load_metrics(coll, slot.family.c_str(), weight, italic, &slot.upem, &slot.ascent, &slot.descent, &slot.line_gap,
                          &slot.underline_pos, &slot.underline_thick)) {
            return false;
        }
        slot.family_utf8 = wide_to_utf8(slot.family.c_str());
    }
    return true;
}

static const ResolveSlot *resolve_font(DwProvider *tm, const LpComputedStyle *cs) try {
    const char *css = cs->font_family ? cs->font_family : "";
    int32_t weight = clamp_weight(cs->font_weight);
    bool italic = cs->italic;
    float stretch = (cs->font_stretch > 0.0f) ? cs->font_stretch : 100.0f;
    for (size_t i = 0; i < LP_DW_RESOLVE_SLOTS; i++) {
        const ResolveSlot *r = &tm->resolve[i];
        if (r->used && r->weight == weight && r->italic == italic &&
            fabsf(r->stretch_pct - stretch) < 0.01f && strcmp(r->css_family.c_str(), css) == 0) return r;
    }
    ResolveSlot slot{};
    if (!resolve_font_impl(tm, cs, 0x20u, false, slot)) return nullptr;
    size_t at = tm->resolve_cursor++ % LP_DW_RESOLVE_SLOTS;
    tm->resolve[at] = std::move(slot);
    return &tm->resolve[at];
} catch(...) {return nullptr;}

static float font_px_of(const DwProvider *tm, const LpComputedStyle *cs) {
    return fmaxf(1.0f, cs->font_size * (tm ? tm->font_scale : 1.0f));
}

static void dw_compute_metrics(const DwProvider *tm, const ResolveSlot *r, float font_css_px,
                               float *out_asc, float *out_dsc, float *out_gap, float *out_normal_lh) {
    float eff_px = font_css_px;
    const LpFontFaceDesc *fd = nullptr;
    if (tm && r && r->ff_index >= 0 && (size_t)r->ff_index < tm->ff_faces.size()) {
        fd = &tm->ff_faces[r->ff_index].desc;
        eff_px = font_css_px * fd->size_adjust;
    }
    float raw_asc = (float)r->ascent * eff_px / (float)r->upem;
    float raw_dsc = (float)r->descent * eff_px / (float)r->upem;
    float raw_gap = (float)r->line_gap * eff_px / (float)r->upem;
    if (fd && (fd->has_ascent_override || fd->has_descent_override || fd->has_line_gap_override)) {
        float adj_asc = raw_asc, adj_dsc = raw_dsc, adj_gap = raw_gap;
        lp_font_face_apply_metrics(fd, font_css_px, raw_asc, raw_dsc, raw_gap, &adj_asc, &adj_dsc, &adj_gap);
        if (out_asc) *out_asc = adj_asc + 0.5f * adj_gap;
        if (out_dsc) *out_dsc = adj_dsc + 0.5f * adj_gap;
        if (out_gap) *out_gap = adj_gap;
        if (out_normal_lh) *out_normal_lh = adj_asc + adj_dsc + adj_gap;
    } else {
        if (out_asc) *out_asc = raw_asc;
        if (out_dsc) *out_dsc = raw_dsc;
        if (out_gap) *out_gap = raw_gap;
        if (out_normal_lh) *out_normal_lh = 0.0f;
    }
}

static float dw_measure_metric_ratio(DwProvider *tm, const ResolveSlot *r,
                                     const LpComputedStyle *cs, float font_px) {
    if (!tm || !r || !cs || !(font_px > 0.0f)) return 0.0f;
    IDWriteFontCollection *coll = (r->ff_index >= 0 && tm->ff_priv)
        ? (IDWriteFontCollection *)tm->ff_priv
        : (r->private_font ? (IDWriteFontCollection *)tm->priv : tm->sys);
    if (cs->font_size_adjust_metric == LP_FSA_METRIC_EX_HEIGHT ||
        cs->font_size_adjust_metric == LP_FSA_METRIC_CAP_HEIGHT) {
        if (coll) {
            UINT32 fam_idx = 0;
            BOOL exists = FALSE;
            if (SUCCEEDED(coll->FindFamilyName(r->family.c_str(), &fam_idx, &exists)) && exists) {
                IDWriteFontFamily *fam = nullptr;
                if (SUCCEEDED(coll->GetFontFamily(fam_idx, &fam)) && fam) {
                    IDWriteFont *font = nullptr;
                    DWRITE_FONT_STYLE st = r->italic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL;
                    if (SUCCEEDED(fam->GetFirstMatchingFont((DWRITE_FONT_WEIGHT)r->weight,
                                                            (DWRITE_FONT_STRETCH)lp_font_stretch_to_class(cs->font_stretch),
                                                            st, &font)) && font) {
                        DWRITE_FONT_METRICS fm{};
                        font->GetMetrics(&fm);
                        font->Release();
                        fam->Release();
                        if (fm.designUnitsPerEm > 0) {
                            UINT16 mval = (cs->font_size_adjust_metric == LP_FSA_METRIC_CAP_HEIGHT)
                                ? fm.capHeight : fm.xHeight;
                            if (mval > 0) return (float)mval / (float)fm.designUnitsPerEm;
                        }
                        return 0.0f;
                    }
                    fam->Release();
                }
            }
        }
        return 0.0f;
    }
    if (!tm->factory) return 0.0f;
    IDWriteTextFormat *pfmt = nullptr;
    DWRITE_FONT_STYLE st = r->italic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL;
    if (FAILED(tm->factory->CreateTextFormat(r->family.c_str(), coll, (DWRITE_FONT_WEIGHT)r->weight, st,
                                             (DWRITE_FONT_STRETCH)lp_font_stretch_to_class(cs->font_stretch),
                                             font_px, L"en-us", &pfmt)) || !pfmt) {
        return 0.0f;
    }
    const wchar_t *sample = (cs->font_size_adjust_metric == LP_FSA_METRIC_CH_WIDTH) ? L"0" : L"\u6C34";
    IDWriteTextLayout *pl = nullptr;
    float ratio = 0.0f;
    if (SUCCEEDED(tm->factory->CreateTextLayout(sample, 1, pfmt, 10000.0f, 10000.0f, &pl)) && pl) {
        DWRITE_TEXT_METRICS tm_p{};
        if (SUCCEEDED(pl->GetMetrics(&tm_p))) {
            float v = (cs->font_size_adjust_metric == LP_FSA_METRIC_IC_HEIGHT) ? tm_p.height : tm_p.width;
            if (v > 0.0f) ratio = v / font_px;
        }
        pl->Release();
    }
    pfmt->Release();
    return ratio;
}

static bool fill_info(LpTextMeasurer *shared, const ResolveSlot *r, const LpComputedStyle *cs, LpDwTextInfo *info) {
    memset(info, 0, sizeof(*info));
    LpNativeTypography used{}; LpNativeError err{};
    if(lp_measurer_typography(shared,cs,&used,&err)!=LP_NATIVE_READY) return false;
    DwProvider *tm = shared ? (DwProvider *)shared->callbacks.context : nullptr;
    float base_px = used.font_css_px;
    float eff_font_px = base_px;
    if (cs && cs->font_size_adjust_kind == LP_FSA_NUMBER && cs->font_size_adjust_value > 0.0f) {
        float actual_ratio = dw_measure_metric_ratio(tm, r, cs, base_px);
        float fsa_scale = lp_font_size_adjust_scale(cs->font_size_adjust_value, actual_ratio);
        if (isfinite(fsa_scale) && fsa_scale > 0.0f && fabsf(fsa_scale - 1.0f) > 1e-4f) {
            eff_font_px = fmaxf(1.0f, base_px * fsa_scale);
        }
    }
    bool adjusted = (fabsf(eff_font_px - base_px) > 0.05f);
    float adj_asc = used.ascent_css_px, adj_dsc = used.descent_css_px;
    float adj_gap = (float)r->line_gap * eff_font_px / r->upem;
    dw_compute_metrics(tm, r, eff_font_px, &adj_asc, &adj_dsc, &adj_gap, nullptr);
    info->font_px = eff_font_px;
    info->units_per_em = r->upem;
    info->ascent_px = adjusted ? adj_asc : used.ascent_css_px;
    info->descent_px = adjusted ? adj_dsc : used.descent_css_px;
    info->line_gap_px = adj_gap;
    info->line_height_px = used.line_height_css_px;
    if (adjusted && cs && cs->line_height_kind == LP_LH_NORMAL) {
        float raw_lh = info->ascent_px + info->descent_px + adj_gap;
        if (isfinite(raw_lh) && raw_lh > 0.0f) info->line_height_px = raw_lh;
    }
    info->half_leading = adjusted
        ? (0.5f * (info->line_height_px - (info->ascent_px + info->descent_px)))
        : used.half_leading_css_px;
    info->baseline_px = info->half_leading + info->ascent_px;
    info->underline_pos_px = (r->upem > 0 && r->underline_pos < 0)
        ? (-(float)r->underline_pos * eff_font_px / (float)r->upem) : 0.0f;
    info->underline_thick_px = (r->upem > 0 && r->underline_thick > 0)
        ? ((float)r->underline_thick * eff_font_px / (float)r->upem) : 0.0f;
    info->private_font = r->private_font;
    info->family_utf8 = r->family_utf8.c_str();
    return true;
}

/* ---- White-space processing ------------------------------------------------------------------- */

static bool is_css_space(char c) {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f';
}

extern "C" char *lp_dwrite_prepare_text(const char *utf8, LpWhiteSpace ws) {
    if (!utf8) utf8 = "";
    size_t n = strlen(utf8);
    char *out = (char *)malloc(n + 1);
    if (!out) return nullptr;
    size_t o = 0;
    if (ws == LP_WS_PRE || ws == LP_WS_PRE_WRAP) {
        for (size_t i = 0; i < n; i++) {
            if (utf8[i] == '\r' && i + 1 < n && utf8[i + 1] == '\n') continue;
            out[o++] = utf8[i];
        }
        out[o] = '\0';
        return out;
    }
    bool keep_newlines = (ws == LP_WS_PRE_LINE);
    bool pending_space = false;
    bool at_line_start = true;
    for (size_t i = 0; i < n; i++) {
        char c = utf8[i];
        if (keep_newlines && (c == '\n' || c == '\r')) {
            if (c == '\r' && i + 1 < n && utf8[i + 1] == '\n') i++;
            pending_space = false; /* spaces before a forced break are removed */
            out[o++] = '\n';
            at_line_start = true;
            continue;
        }
        if (is_css_space(c)) {
            if (!at_line_start) pending_space = true;
            continue;
        }
        if (pending_space) out[o++] = ' ';
        pending_space = false;
        at_line_start = false;
        out[o++] = c;
    }
    out[o] = '\0';
    return out;
}

/* ---- Format / layout construction ------------------------------------------------------------- */

static DWRITE_TEXT_ALIGNMENT map_align(LpTextAlign a) {
    switch (a) {
        case LP_TA_CENTER: return DWRITE_TEXT_ALIGNMENT_CENTER;
        case LP_TA_RIGHT:
        case LP_TA_END: return DWRITE_TEXT_ALIGNMENT_TRAILING;
        case LP_TA_JUSTIFY: return DWRITE_TEXT_ALIGNMENT_JUSTIFIED;
        default: return DWRITE_TEXT_ALIGNMENT_LEADING;
    }
}

static void dw_apply_font_synthesis(IDWriteFontCollection *coll, const wchar_t *family,
                                    const LpComputedStyle *cs,
                                    DWRITE_FONT_WEIGHT *dw_w, DWRITE_FONT_STYLE *dw_s,
                                    DWRITE_FONT_STRETCH stretch) {
    if (!coll || !family || !cs || !dw_w || !dw_s) return;
    if (cs->font_synthesis_weight != LP_FSYN_NONE && cs->font_synthesis_style != LP_FSYN_NONE) return;
    UINT32 idx = 0;
    BOOL exists = FALSE;
    if (FAILED(coll->FindFamilyName(family, &idx, &exists)) || !exists) return;
    IDWriteFontFamily *ff = nullptr;
    if (FAILED(coll->GetFontFamily(idx, &ff)) || !ff) return;
    IDWriteFont *font = nullptr;
    if (SUCCEEDED(ff->GetFirstMatchingFont(*dw_w, stretch, *dw_s, &font)) && font) {
        DWRITE_FONT_SIMULATIONS sims = font->GetSimulations();
        if (cs->font_synthesis_weight == LP_FSYN_NONE && (sims & DWRITE_FONT_SIMULATIONS_BOLD)) {
            *dw_w = DWRITE_FONT_WEIGHT_NORMAL;
        }
        if (cs->font_synthesis_style == LP_FSYN_NONE && (sims & DWRITE_FONT_SIMULATIONS_OBLIQUE)) {
            *dw_s = DWRITE_FONT_STYLE_NORMAL;
        }
        font->Release();
    }
    ff->Release();
}

static bool dw_font_has_native_caps(DwProvider *tm, const ResolveSlot *r, const LpComputedStyle *cs) {
    if (!tm || !r || !cs) return false;
    IDWriteFontCollection *coll = (r->ff_index >= 0 && tm->ff_priv)
        ? (IDWriteFontCollection *)tm->ff_priv
        : (r->private_font ? (IDWriteFontCollection *)tm->priv : tm->sys);
    if (!coll) return false;
    UINT32 idx = 0;
    BOOL exists = FALSE;
    if (FAILED(coll->FindFamilyName(r->family.c_str(), &idx, &exists)) || !exists) return false;
    IDWriteFontFamily *ff = nullptr;
    if (FAILED(coll->GetFontFamily(idx, &ff)) || !ff) return false;
    DWRITE_FONT_WEIGHT dw_w = (DWRITE_FONT_WEIGHT)r->weight;
    DWRITE_FONT_STYLE dw_s = r->italic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL;
    DWRITE_FONT_STRETCH stretch = (DWRITE_FONT_STRETCH)lp_font_stretch_to_class(cs->font_stretch);
    IDWriteFont *font = nullptr;
    bool has = false;
    if (SUCCEEDED(ff->GetFirstMatchingFont(dw_w, stretch, dw_s, &font)) && font) {
        IDWriteFontFace *face = nullptr;
        if (SUCCEEDED(font->CreateFontFace(&face)) && face) {
            const void *tbl = nullptr;
            UINT32 tbl_sz = 0;
            void *tbl_ctx = nullptr;
            BOOL tbl_exists = FALSE;
            if (SUCCEEDED(face->TryGetFontTable(DWRITE_MAKE_OPENTYPE_TAG('G','S','U','B'),
                                                &tbl, &tbl_sz, &tbl_ctx, &tbl_exists)) &&
                tbl_exists && tbl && tbl_sz >= 10) {
                const uint8_t *g = (const uint8_t *)tbl;
                switch (cs->font_variant_caps) {
                    case LP_FVC_SMALL_CAPS:
                        has = lp_font_gsub_table_has_feature(g, (size_t)tbl_sz, "smcp");
                        break;
                    case LP_FVC_ALL_SMALL_CAPS:
                        has = lp_font_gsub_table_has_feature(g, (size_t)tbl_sz, "smcp") &&
                              lp_font_gsub_table_has_feature(g, (size_t)tbl_sz, "c2sc");
                        break;
                    case LP_FVC_PETITE_CAPS:
                        has = lp_font_gsub_table_has_feature(g, (size_t)tbl_sz, "pcap") ||
                              lp_font_gsub_table_has_feature(g, (size_t)tbl_sz, "smcp");
                        break;
                    case LP_FVC_ALL_PETITE_CAPS:
                        has = (lp_font_gsub_table_has_feature(g, (size_t)tbl_sz, "pcap") &&
                               lp_font_gsub_table_has_feature(g, (size_t)tbl_sz, "c2pc")) ||
                              (lp_font_gsub_table_has_feature(g, (size_t)tbl_sz, "smcp") &&
                               lp_font_gsub_table_has_feature(g, (size_t)tbl_sz, "c2sc"));
                        break;
                    default:
                        has = true;
                        break;
                }
                face->ReleaseFontTable(tbl_ctx);
            }
            face->Release();
        }
        font->Release();
    }
    ff->Release();
    return has;
}

static bool dw_get_palette_collection(DwProvider *tm, int32_t face_idx,
                                      const LpFontPaletteSpec *spec,
                                      IDWriteFontCollection **out_coll,
                                      std::wstring *out_alias) {
    if (!tm || !tm->factory || !spec || face_idx < 0 || (size_t)face_idx >= tm->ff_faces.size()) return false;
    const DwRegisteredFace &rf = tm->ff_faces[(size_t)face_idx];
    if (!rf.has_cpal || rf.raw_sfnt.size() < 12) return false;
    for (const auto &e : tm->pal_cache) {
        if (e.face_idx == face_idx && e.hash == spec->hash && e.coll) {
            *out_coll = (IDWriteFontCollection *)e.coll;
            *out_alias = e.alias_wide;
            return true;
        }
    }
    uint8_t *patched = nullptr;
    size_t patched_len = 0;
    if (!lp_font_sfnt_patch_cpal(rf.raw_sfnt.data(), rf.raw_sfnt.size(), spec, &patched, &patched_len) ||
        !patched || patched_len < 12 || patched_len > UINT32_MAX) {
        free(patched);
        return false;
    }
    IDWriteInMemoryFontFileLoader *ploader = nullptr;
    IDWriteFontSetBuilder1 *pbuilder = nullptr;
    IDWriteFontCollection1 *pcoll = nullptr;
    IDWriteFontFile *pfile = nullptr;
    IDWriteFontFaceReference *pref = nullptr;
    IDWriteFontSet *pset = nullptr;
    char alias_buf[96];
    snprintf(alias_buf, sizeof(alias_buf), "__lp_pal_%llu_%d_%016llx",
             (unsigned long long)tm->ff_gen, face_idx, (unsigned long long)spec->hash);
    std::unique_ptr<wchar_t, decltype(&free)> aw(utf8_to_wide(alias_buf, nullptr), &free);
    bool ok = false;
    if (aw &&
        SUCCEEDED(tm->factory->CreateInMemoryFontFileLoader(&ploader)) && ploader &&
        SUCCEEDED(tm->factory->RegisterFontFileLoader(ploader)) &&
        SUCCEEDED(tm->factory->CreateFontSetBuilder(&pbuilder)) && pbuilder &&
        SUCCEEDED(ploader->CreateInMemoryFontFileReference(tm->factory, patched, (UINT32)patched_len, nullptr, &pfile)) && pfile &&
        SUCCEEDED(tm->factory->CreateFontFaceReference(pfile, 0, DWRITE_FONT_SIMULATIONS_NONE, &pref)) && pref) {
        std::wstring alias_w(aw.get());
        DWRITE_FONT_PROPERTY props[2] = {};
        props[0].propertyId = DWRITE_FONT_PROPERTY_ID_FAMILY_NAME;
        props[0].propertyValue = alias_w.c_str();
        props[0].localeName = L"en-us";
        props[1].propertyId = DWRITE_FONT_PROPERTY_ID_PREFERRED_FAMILY_NAME;
        props[1].propertyValue = alias_w.c_str();
        props[1].localeName = L"en-us";
        if (SUCCEEDED(pbuilder->AddFontFaceReference(pref, props, 2)) &&
            SUCCEEDED(pbuilder->CreateFontSet(&pset)) && pset &&
            SUCCEEDED(tm->factory->CreateFontCollectionFromFontSet(pset, &pcoll)) && pcoll) {
            if (tm->pal_cache.size() >= 32) {
                dw_clear_palette_cache(tm);
            }
            DwPalCacheEntry ent{};
            ent.face_idx = face_idx;
            ent.hash = spec->hash;
            ent.loader = ploader;
            ent.coll = pcoll;
            ent.alias_wide = alias_w;
            tm->pal_cache.push_back(std::move(ent));
            *out_coll = (IDWriteFontCollection *)pcoll;
            *out_alias = alias_w;
            ploader = nullptr;
            pcoll = nullptr;
            ok = true;
        }
    }
    free(patched);
    safe_release(pset);
    safe_release(pref);
    safe_release(pfile);
    safe_release(pbuilder);
    safe_release(pcoll);
    if (ploader) {
        tm->factory->UnregisterFontFileLoader(ploader);
        ploader->Release();
    }
    return ok;
}

static IDWriteTextFormat *create_format(DwProvider *tm, const LpComputedStyle *cs, const ResolveSlot *r,
                                        const LpDwTextInfo *info, bool wraps_finite, bool allow_justify) {
    IDWriteFontCollection *coll = (r->ff_index >= 0 && tm->ff_priv)
        ? (IDWriteFontCollection *)tm->ff_priv
        : (r->private_font ? (IDWriteFontCollection *)tm->priv : tm->sys);
    std::wstring family_w = r->family;
    if (cs && cs->font_palette_spec && r->ff_index >= 0) {
        IDWriteFontCollection *pcoll = nullptr;
        std::wstring palias;
        if (dw_get_palette_collection(tm, r->ff_index, cs->font_palette_spec, &pcoll, &palias)) {
            coll = pcoll;
            family_w = palias;
        }
    }
    IDWriteTextFormat *fmt = nullptr;
    DWRITE_FONT_WEIGHT dw_w = (DWRITE_FONT_WEIGHT)r->weight;
    DWRITE_FONT_STYLE dw_s = r->italic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL;
    DWRITE_FONT_STRETCH stretch = (DWRITE_FONT_STRETCH)lp_font_stretch_to_class(cs->font_stretch);
    float eff_px = info->font_px;
    if (r->ff_index >= 0 && (size_t)r->ff_index < tm->ff_faces.size()) {
        const DwRegisteredFace &rf = tm->ff_faces[r->ff_index];
        eff_px = fmaxf(0.1f, info->font_px * rf.desc.size_adjust);
        if (fabsf(rf.desc.weight_max - rf.desc.weight_min) < 0.5f) {
            if (!(cs->font_synthesis_weight == LP_FSYN_AUTO && r->weight >= 600 && rf.desc.weight_min < 600.0f)) {
                dw_w = rf.dw_weight;
            }
        }
        if (!rf.desc.style_auto) {
            if (!(cs->font_synthesis_style == LP_FSYN_AUTO && r->italic && rf.dw_style == DWRITE_FONT_STYLE_NORMAL)) {
                dw_s = rf.dw_style;
            }
        }
        if (fabsf(rf.desc.stretch_max_pct - rf.desc.stretch_min_pct) < 0.5f) stretch = rf.dw_stretch;
    }
    dw_apply_font_synthesis(coll, family_w.c_str(), cs, &dw_w, &dw_s, stretch);
    std::wstring locale_w = L"en-us";
    if (cs && cs->lang[0] != '\0') {
        UINT32 llen = 0;
        wchar_t *lw_s = utf8_to_wide(cs->lang, &llen);
        if (lw_s) {
            if (llen > 0) locale_w.assign(lw_s, llen);
            free(lw_s);
        }
    }
    HRESULT hr = tm->factory->CreateTextFormat(family_w.c_str(), coll, dw_w, dw_s,
                                               stretch, eff_px, locale_w.c_str(), &fmt);
    if (FAILED(hr) || !fmt) return nullptr;
    float L = info->line_height_px > 1e-3f ? info->line_height_px : 1e-3f;
    if(FAILED(fmt->SetLineSpacing(DWRITE_LINE_SPACING_METHOD_UNIFORM,L,info->baseline_px))){fmt->Release();return nullptr;}
    LpTextAlign ta_eff = lp_text_align_resolve(cs->text_align, cs->direction_rtl);
    DWRITE_TEXT_ALIGNMENT align = (ta_eff == LP_TA_JUSTIFY && !allow_justify)
                                      ? (cs->direction_rtl ? DWRITE_TEXT_ALIGNMENT_TRAILING : DWRITE_TEXT_ALIGNMENT_LEADING)
                                      : map_align(ta_eff);
    if(FAILED(fmt->SetTextAlignment(align)) || FAILED(fmt->SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_NEAR))){fmt->Release();return nullptr;}
    DWRITE_WORD_WRAPPING wrap = DWRITE_WORD_WRAPPING_NO_WRAP;
    if (wraps_finite) {
        wrap = cs->break_anywhere ? DWRITE_WORD_WRAPPING_CHARACTER : DWRITE_WORD_WRAPPING_WHOLE_WORD;
    }
    if(FAILED(fmt->SetWordWrapping(wrap))){fmt->Release();return nullptr;}
    return fmt;
}

static bool style_wraps(const LpComputedStyle *cs) {
    return cs->white_space != LP_WS_NOWRAP && cs->white_space != LP_WS_PRE;
}

class TabSpacerInlineObject final : public IDWriteInlineObject {
    LONG refs_;
    FLOAT width_;
    bool no_break_after_;
public:
    explicit TabSpacerInlineObject(FLOAT width, bool no_break_after = false)
        : refs_(1), width_(width > 0.0f ? width : 0.0f), no_break_after_(no_break_after) {}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **ppv) override {
        if (!ppv) return E_POINTER;
        if (riid == __uuidof(IUnknown) || riid == __uuidof(IDWriteInlineObject)) {
            *ppv = static_cast<IDWriteInlineObject *>(this);
            AddRef();
            return S_OK;
        }
        *ppv = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return (ULONG)InterlockedIncrement(&refs_); }
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG r = (ULONG)InterlockedDecrement(&refs_);
        if (r == 0) delete this;
        return r;
    }
    HRESULT STDMETHODCALLTYPE Draw(void *, IDWriteTextRenderer *, FLOAT, FLOAT, BOOL, BOOL, IUnknown *) override {
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetMetrics(DWRITE_INLINE_OBJECT_METRICS *m) override {
        if (!m) return E_POINTER;
        m->width = width_;
        m->height = 0.0f;
        m->baseline = 0.0f;
        m->supportsSideways = FALSE;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetOverhangMetrics(DWRITE_OVERHANG_METRICS *o) override {
        if (!o) return E_POINTER;
        o->left = 0.0f;
        o->top = 0.0f;
        o->right = 0.0f;
        o->bottom = 0.0f;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetBreakConditions(DWRITE_BREAK_CONDITION *before, DWRITE_BREAK_CONDITION *after) override {
        if (no_break_after_) {
            if (before) *before = DWRITE_BREAK_CONDITION_MAY_NOT_BREAK;
            if (after) *after = DWRITE_BREAK_CONDITION_MAY_NOT_BREAK;
        } else {
            if (before) *before = DWRITE_BREAK_CONDITION_CAN_BREAK;
            if (after) *after = DWRITE_BREAK_CONDITION_CAN_BREAK;
        }
        return S_OK;
    }
};

static bool measure_single_wchar(DwProvider *tm, IDWriteTextFormat *fmt, wchar_t ch, double *out_w) {
    IDWriteTextLayout *probe = nullptr;
    if (FAILED(tm->factory->CreateTextLayout(&ch, 1, fmt, LP_DW_UNBOUNDED_WIDTH, LP_DW_UNBOUNDED_WIDTH, &probe)) || !probe) {
        return false;
    }
    DWRITE_TEXT_METRICS m{};
    HRESULT hr = probe->GetMetrics(&m);
    probe->Release();
    if (FAILED(hr) || !isfinite(m.widthIncludingTrailingWhitespace)) return false;
    *out_w = fmax(0.0, (double)m.widthIncludingTrailingWhitespace);
    return true;
}

static bool apply_indent_spacer(IDWriteTextLayout *layout, float pos_indent_px) {
    if (pos_indent_px <= 1e-4f) return true;
    TabSpacerInlineObject *spacer = new(std::nothrow) TabSpacerInlineObject(pos_indent_px, true);
    if (!spacer) return false;
    DWRITE_TEXT_RANGE r = { 0, 1 };
    HRESULT hr = layout->SetInlineObject(spacer, r);
    spacer->Release();
    return SUCCEEDED(hr);
}

static bool apply_tab_stops(DwProvider *tm, IDWriteTextFormat *fmt, IDWriteTextLayout *layout,
                            const std::vector<UINT32> &tab_indices, UINT32 max_len, const LpComputedStyle *cs) {
    if (tab_indices.empty()) return true;

    double space_w = 0.0, zero_w = 0.0;
    if (!measure_single_wchar(tm, fmt, L' ', &space_w) || !measure_single_wchar(tm, fmt, L'0', &zero_w)) {
        return false;
    }
    double space_adv = fmax(0.0, space_w + cs->letter_spacing + cs->word_spacing);
    double interval = cs->tab_size_is_length ? (double)cs->tab_size : (double)cs->tab_size * space_adv;
    double minimum = 0.5 * zero_w;
    if (!isfinite(interval) || interval < 0.0) return false;

    IDWriteTextLayout1 *l1 = nullptr;
    if (fabsf(cs->letter_spacing) > 1e-4f) {
        layout->QueryInterface(__uuidof(IDWriteTextLayout1), reinterpret_cast<void **>(&l1));
    }

    bool ok = true;
    for (UINT32 i : tab_indices) {
        if (i >= max_len) break;
        double pos = 0.0;
        if (interval > 0.0) {
            UINT32 line_start = 0;
            DWRITE_TEXT_METRICS tm_cur{};
            if (SUCCEEDED(layout->GetMetrics(&tm_cur)) && tm_cur.lineCount > 0) {
                std::vector<DWRITE_LINE_METRICS> lm(tm_cur.lineCount);
                UINT32 actual = 0;
                if (SUCCEEDED(layout->GetLineMetrics(lm.data(), (UINT32)lm.size(), &actual))) {
                    UINT32 acc = 0;
                    for (UINT32 k = 0; k < actual; k++) {
                        if (i < acc + lm[k].length) { line_start = acc; break; }
                        acc += lm[k].length;
                    }
                }
            }
            FLOAT px = 0.0f, py = 0.0f, lx = 0.0f, ly = 0.0f;
            DWRITE_HIT_TEST_METRICS htm{}, lhtm{};
            if (SUCCEEDED(layout->HitTestTextPosition(i, FALSE, &px, &py, &htm)) &&
                SUCCEEDED(layout->HitTestTextPosition(line_start, FALSE, &lx, &ly, &lhtm))) {
                pos = fmax(0.0, (double)(px - lx));
            }
        }
        double adv = 0.0;
        if (!lp_text_tab_advance(pos, interval, minimum, &adv)) { ok = false; break; }
        TabSpacerInlineObject *spacer = new(std::nothrow) TabSpacerInlineObject((FLOAT)adv, false);
        if (!spacer) { ok = false; break; }
        DWRITE_TEXT_RANGE r = { i, 1 };
        HRESULT hr = layout->SetInlineObject(spacer, r);
        spacer->Release();
        if (FAILED(hr)) { ok = false; break; }
        if (l1 && FAILED(l1->SetCharacterSpacing(0.0f, 0.0f, 0.0f, r))) { ok = false; break; }
    }
    safe_release(l1);
    return ok;
}

static void dw_apply_merged_typography(DwProvider *tm, IDWriteTextLayout *layout,
                                       const LpFontFaceDesc *face, const LpComputedStyle *cs,
                                       DWRITE_TEXT_RANGE range) {
    if (!tm || !tm->factory || !layout || !cs || range.length == 0) return;
    LpFontFeature face_feats[LP_FONT_FACE_MAX_FEATURES];
    size_t face_cnt = 0;
    if (face) {
        for (uint8_t i = 0; i < face->feature_count && face_cnt < LP_FONT_FACE_MAX_FEATURES; i++) {
            memcpy(face_feats[face_cnt].tag, face->features[i].tag, 5);
            face_feats[face_cnt].value = (uint32_t)(face->features[i].value < 0 ? 0 : face->features[i].value);
            face_cnt++;
        }
    }
    LpFontFeature feats[LP_MAX_FONT_FEATURES + 64u];
    size_t fc = lp_font_resolve_all_features(cs, face_cnt ? face_feats : nullptr, face_cnt,
                                             feats, sizeof(feats) / sizeof(feats[0]));
    if (fc == 0) return;
    IDWriteTypography *typo = nullptr;
    if (SUCCEEDED(tm->factory->CreateTypography(&typo)) && typo) {
        for (size_t fi = 0; fi < fc; fi++) {
            DWRITE_FONT_FEATURE dff;
            dff.nameTag = (DWRITE_FONT_FEATURE_TAG)DWRITE_MAKE_OPENTYPE_TAG(
                feats[fi].tag[0], feats[fi].tag[1], feats[fi].tag[2], feats[fi].tag[3]);
            dff.parameter = (UINT32)feats[fi].value;
            typo->AddFontFeature(dff);
        }
        layout->SetTypography(typo, range);
        typo->Release();
    }
}

static uint32_t dw_utf16_next_cp(const wchar_t *wtext, UINT32 wlen, UINT32 *pos) {
    if (*pos >= wlen) return 0;
    uint32_t c = (uint32_t)wtext[(*pos)++];
    if (c >= 0xD800u && c <= 0xDBFFu && *pos < wlen) {
        uint32_t lo = (uint32_t)wtext[*pos];
        if (lo >= 0xDC00u && lo <= 0xDFFFu) {
            (*pos)++;
            return 0x10000u + (((c - 0xD800u) << 10) | (lo - 0xDC00u));
        }
    }
    return c;
}

static bool apply_layout_attrs(DwProvider *tm, IDWriteTextLayout *layout, const wchar_t *wtext, UINT32 wlen,
                               UINT32 indent_prefix, const LpComputedStyle *cs,
                               const ResolveSlot *r, float base_font_px) {
    bool has_ls = fabsf(cs->letter_spacing) > 1e-4f;
    bool has_ws = fabsf(cs->word_spacing) > 1e-4f;
    if ((has_ls || has_ws) && wlen > indent_prefix) {
        DWRITE_TEXT_RANGE body = { indent_prefix, wlen - indent_prefix };
        IDWriteTextLayout1 *l1 = nullptr;
        if (SUCCEEDED(layout->QueryInterface(__uuidof(IDWriteTextLayout1), reinterpret_cast<void **>(&l1))) && l1) {
            if (has_ls && FAILED(l1->SetCharacterSpacing(0.0f, cs->letter_spacing, 0.0f, body))) {
                l1->Release();
                return false;
            }
            if (has_ws) {
                for (UINT32 i = indent_prefix; i < wlen; i++) {
                    if (wtext[i] == L' ') {
                        DWRITE_TEXT_RANGE sp = { i, 1 };
                        if (FAILED(l1->SetCharacterSpacing(0.0f, cs->letter_spacing + cs->word_spacing, 0.0f, sp))) {
                            l1->Release();
                            return false;
                        }
                    }
                }
            }
            l1->Release();
        } else {
            return false;
        }
    }
    if (r && r->has_urange && wlen > indent_prefix && tm && tm->ff_priv) {
        ResolveSlot fb_slot{};
        bool has_fb = resolve_font_impl(tm, cs, 0, true, fb_slot);
        IDWriteFontCollection *fb_coll = (has_fb && fb_slot.private_font)
            ? (IDWriteFontCollection *)tm->priv : tm->sys;
        UINT32 pos = indent_prefix;
        while (pos < wlen) {
            UINT32 run_start = pos;
            uint32_t cp = dw_utf16_next_cp(wtext, wlen, &pos);
            int32_t fidx = dw_resolve_face_for_cp(tm, cs, cp);
            while (pos < wlen) {
                UINT32 next_pos = pos;
                uint32_t ncp = dw_utf16_next_cp(wtext, wlen, &next_pos);
                int32_t nfidx = dw_resolve_face_for_cp(tm, cs, ncp);
                if (nfidx != fidx) break;
                pos = next_pos;
            }
            DWRITE_TEXT_RANGE range = { run_start, pos - run_start };
            if (fidx >= 0 && (size_t)fidx < tm->ff_faces.size()) {
                const DwRegisteredFace &rf = tm->ff_faces[fidx];
                DWRITE_FONT_WEIGHT rw = (fabsf(rf.desc.weight_max - rf.desc.weight_min) < 0.5f)
                    ? rf.dw_weight : (DWRITE_FONT_WEIGHT)clamp_weight(cs->font_weight);
                DWRITE_FONT_STYLE rs = (!rf.desc.style_auto)
                    ? rf.dw_style : (cs->italic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL);
                DWRITE_FONT_STRETCH rst = (fabsf(rf.desc.stretch_max_pct - rf.desc.stretch_min_pct) < 0.5f)
                    ? rf.dw_stretch : (DWRITE_FONT_STRETCH)lp_font_stretch_to_class(cs->font_stretch);
                IDWriteFontCollection *rcoll = tm->ff_priv;
                std::wstring ralias = rf.alias_wide;
                if (cs->font_palette_spec) {
                    IDWriteFontCollection *pcoll = nullptr;
                    std::wstring palias;
                    if (dw_get_palette_collection(tm, fidx, cs->font_palette_spec, &pcoll, &palias)) {
                        rcoll = pcoll;
                        ralias = palias;
                    }
                }
                layout->SetFontCollection(rcoll, range);
                layout->SetFontFamilyName(ralias.c_str(), range);
                layout->SetFontSize(fmaxf(0.1f, base_font_px * rf.desc.size_adjust), range);
                layout->SetFontWeight(rw, range);
                layout->SetFontStyle(rs, range);
                layout->SetFontStretch(rst, range);
                dw_apply_merged_typography(tm, layout, &rf.desc, cs, range);
            } else if (has_fb) {
                layout->SetFontCollection(fb_coll, range);
                layout->SetFontFamilyName(fb_slot.family.c_str(), range);
                layout->SetFontSize(fmaxf(0.1f, base_font_px), range);
                layout->SetFontWeight((DWRITE_FONT_WEIGHT)fb_slot.weight, range);
                layout->SetFontStyle(fb_slot.italic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL, range);
                layout->SetFontStretch((DWRITE_FONT_STRETCH)lp_font_stretch_to_class(cs->font_stretch), range);
                dw_apply_merged_typography(tm, layout, nullptr, cs, range);
            }
        }
    } else if (wlen > indent_prefix && tm && tm->factory) {
        const LpFontFaceDesc *pface = (r && r->ff_index >= 0 && (size_t)r->ff_index < tm->ff_faces.size())
            ? &tm->ff_faces[r->ff_index].desc : nullptr;
        DWRITE_TEXT_RANGE body = { indent_prefix, wlen - indent_prefix };
        dw_apply_merged_typography(tm, layout, pface, cs, body);
    }
    /* CSS Text Decoration Level 4 (underline/overline/line-through, color, style, thickness,
     * underline-offset) is painted directly in render_d2d.cpp so DirectWrite built-in underline
     * and strikethrough are intentionally left disabled. */
    return true;
}

/* Core: builds one IDWriteTextLayout from a UTF-16 slice, optionally prepending a non-breaking
 * U+FFFC inline spacer of width pos_indent_px for positive CSS text-indent. */
static IDWriteTextLayout *build_layout_wide(DwProvider *tm, const wchar_t *raw_wtext, UINT32 raw_wlen,
                                            const LpComputedStyle *cs, const ResolveSlot *r,
                                            const LpDwTextInfo *info, float max_width_px,
                                            int32_t clamp, float pos_indent_px,
                                            bool for_min_content = false) {
    bool finite = isfinite(max_width_px) && max_width_px >= 0.0f;
    bool wraps_finite = style_wraps(cs) && finite;
    bool allow_justify = wraps_finite && !for_min_content;
    IDWriteTextFormat *fmt = create_format(tm, cs, r, info, wraps_finite, allow_justify);
    if (!fmt) return nullptr;

    UINT32 indent_prefix = (pos_indent_px > 1e-4f) ? 1u : 0u;
    std::wstring wbuf;
    wbuf.reserve((size_t)raw_wlen + (size_t)indent_prefix);
    if (indent_prefix) wbuf.push_back(L'\uFFFC');
    if (raw_wlen > 0 && raw_wtext) wbuf.append(raw_wtext, raw_wlen);

    /* DirectWrite processes U+0009 with its built-in incrementalTabStop before
     * consulting IDWriteInlineObject. Strip preserved tabs when tab-size is 0,
     * and substitute U+FFFC (1 UTF-16 unit) for preserved tabs when tab-size > 0
     * so TabSpacerInlineObject controls the exact CSS Text 3 §4.2 advance. */
    bool preserve_tabs = (cs->white_space == LP_WS_PRE || cs->white_space == LP_WS_PRE_WRAP ||
                          cs->white_space_collapse == LP_WSC_PRESERVE ||
                          cs->white_space_collapse == LP_WSC_PRESERVE_SPACES ||
                          cs->white_space_collapse == LP_WSC_BREAK_SPACES);
    std::vector<UINT32> tab_indices;
    bool has_tab = false;
    for (UINT32 i = indent_prefix; i < (UINT32)wbuf.size(); i++) {
        if (wbuf[i] == L'\t') { has_tab = true; break; }
    }
    if (has_tab) {
        if (!preserve_tabs) {
            for (UINT32 i = indent_prefix; i < (UINT32)wbuf.size(); i++) {
                if (wbuf[i] == L'\t') wbuf[i] = L' ';
            }
        } else if (!isfinite(cs->tab_size) || cs->tab_size <= 0.0f) {
            UINT32 w = indent_prefix;
            for (UINT32 i = indent_prefix; i < (UINT32)wbuf.size(); i++) {
                if (wbuf[i] != L'\t') wbuf[w++] = wbuf[i];
            }
            wbuf.resize(w);
        } else {
            for (UINT32 i = indent_prefix; i < (UINT32)wbuf.size(); i++) {
                if (wbuf[i] == L'\t') {
                    tab_indices.push_back(i);
                    wbuf[i] = L'\uFFFC';
                }
            }
        }
    }

    std::vector<DWRITE_TEXT_RANGE> sc_ranges;
    if (wbuf.size() > indent_prefix &&
        (cs->font_variant_caps == LP_FVC_SMALL_CAPS ||
         cs->font_variant_caps == LP_FVC_ALL_SMALL_CAPS ||
         cs->font_variant_caps == LP_FVC_PETITE_CAPS ||
         cs->font_variant_caps == LP_FVC_ALL_PETITE_CAPS)) {
        bool has_native = dw_font_has_native_caps(tm, r, cs);
        LpSmallCapsSynthMode sc_mode = lp_font_small_caps_synth_mode(cs, has_native);
        if (sc_mode != LP_SC_SYNTH_NONE) {
            std::string body_u8 = wide_to_utf8(wbuf.c_str() + indent_prefix);
            size_t run_cnt = 0;
            size_t need = lp_font_build_small_caps_runs(body_u8.data(), body_u8.size(), sc_mode,
                                                        nullptr, 0, nullptr, 0, &run_cnt);
            if (run_cnt > 0 && need < (size_t)INT_MAX / 2) {
                std::string up_u8(need, '\0');
                std::vector<LpSmallCapsRun> runs(run_cnt);
                lp_font_build_small_caps_runs(body_u8.data(), body_u8.size(), sc_mode,
                                              &up_u8[0], need + 1, runs.data(), run_cnt, &run_cnt);
                std::wstring new_wbuf;
                if (indent_prefix) new_wbuf.push_back(wbuf[0]);
                for (size_t ri = 0; ri < run_cnt; ri++) {
                    if (runs[ri].byte_len == 0) continue;
                    std::string seg(up_u8.data() + runs[ri].byte_start, runs[ri].byte_len);
                    UINT32 seg_wlen = 0;
                    wchar_t *seg_w = utf8_to_wide(seg.c_str(), &seg_wlen);
                    if (seg_w) {
                        UINT32 start_u16 = (UINT32)new_wbuf.size();
                        new_wbuf.append(seg_w, seg_wlen);
                        free(seg_w);
                        if (runs[ri].is_small_cap && seg_wlen > 0) {
                            sc_ranges.push_back(DWRITE_TEXT_RANGE{ start_u16, seg_wlen });
                        }
                    }
                }
                wbuf.swap(new_wbuf);
                if (!tab_indices.empty()) {
                    tab_indices.clear();
                    for (UINT32 ti = indent_prefix; ti < (UINT32)wbuf.size(); ti++) {
                        if (wbuf[ti] == L'\uFFFC') tab_indices.push_back(ti);
                    }
                }
            }
        }
    }

    UINT32 wlen = (UINT32)wbuf.size();
    const wchar_t *wtext = wbuf.c_str();
    float lw = finite ? max_width_px : LP_DW_UNBOUNDED_WIDTH;
    float L = info->line_height_px > 1e-3f ? info->line_height_px : 1e-3f;
    float lh_total = clamp > 0 ? L * (float)clamp : LP_DW_UNBOUNDED_WIDTH;
    IDWriteTextLayout *layout = nullptr;
    HRESULT hr = tm->factory->CreateTextLayout(wtext, wlen, fmt, lw, lh_total, &layout);
    if (FAILED(hr) || !layout) {
        fmt->Release();
        return nullptr;
    }
    if (!apply_indent_spacer(layout, pos_indent_px) ||
        !apply_layout_attrs(tm, layout, wtext, wlen, indent_prefix, cs, r, info->font_px) ||
        !apply_tab_stops(tm, fmt, layout, tab_indices, wlen, cs)) {
        layout->Release();
        fmt->Release();
        return nullptr;
    }
    if (!sc_ranges.empty()) {
        float sa = (r && r->ff_index >= 0 && (size_t)r->ff_index < tm->ff_faces.size())
            ? tm->ff_faces[r->ff_index].desc.size_adjust : 1.0f;
        float sc_px = fmaxf(0.1f, info->font_px * sa * LP_SMALL_CAPS_SYNTH_SCALE);
        for (const DWRITE_TEXT_RANGE &sr : sc_ranges) {
            layout->SetFontSize(sc_px, sr);
        }
    }

    if (cs->hyphens != LP_HYPHENS_NONE && wraps_finite && wlen > indent_prefix &&
        wcschr(wtext + indent_prefix, 0x00AD) != nullptr) {
        std::wstring hc_w;
        if (cs->hyphenate_character_custom) {
            if (cs->hyphenate_character[0] != '\0') {
                UINT32 hcl = 0;
                wchar_t *hcs = utf8_to_wide(cs->hyphenate_character, &hcl);
                if (hcs) { hc_w.assign(hcs, hcl); free(hcs); }
            }
        } else {
            hc_w = L"-";
        }

        auto measure_wstr_w = [&](const std::wstring &s) -> float {
            if (s.empty()) return 0.0f;
            IDWriteTextLayout *ml = nullptr;
            if (FAILED(tm->factory->CreateTextLayout(s.c_str(), (UINT32)s.size(), fmt, 1e6f, lh_total, &ml)) || !ml) {
                return 0.0f;
            }
            apply_layout_attrs(tm, ml, s.c_str(), (UINT32)s.size(), 0, cs, r, info->font_px);
            DWRITE_TEXT_METRICS mm{};
            float w = SUCCEEDED(ml->GetMetrics(&mm)) ? mm.widthIncludingTrailingWhitespace : 0.0f;
            ml->Release();
            return w;
        };

        auto strip_sh = [](const wchar_t *src, UINT32 a, UINT32 b) -> std::wstring {
            std::wstring out;
            out.reserve(b - a);
            for (UINT32 i = a; i < b; i++) {
                if (src[i] != 0x00AD) out.push_back(src[i]);
            }
            return out;
        };

        bool any_changed = false;
        for (int iter = 0; iter < 32; iter++) {
            DWRITE_TEXT_METRICS hm_chk{};
            if (FAILED(layout->GetMetrics(&hm_chk)) || hm_chk.lineCount <= 1) break;
            std::vector<DWRITE_LINE_METRICS> hlm(hm_chk.lineCount);
            UINT32 hactual = 0;
            if (FAILED(layout->GetLineMetrics(hlm.data(), (UINT32)hlm.size(), &hactual)) || hactual <= 1) break;

            UINT32 line_start = 0;
            UINT32 commit_pos = UINT32_MAX;
            UINT32 commit_line_start = 0;
            for (UINT32 k = 0; k + 1 < hactual; k++) {
                UINT32 line_end = line_start + hlm[k].length;
                if (line_end > wlen) line_end = wlen;
                if (line_end > indent_prefix && wtext[line_end - 1] == 0x00AD) {
                    UINT32 content_start = (k == 0 && line_start < indent_prefix) ? indent_prefix : line_start;
                    float line_avail = lw - ((k == 0 && pos_indent_px > 0.0f) ? pos_indent_px : 0.0f);
                    std::vector<UINT32> shy_positions;
                    for (UINT32 i = content_start; i < line_end; i++) {
                        if (wtext[i] == 0x00AD) shy_positions.push_back(i);
                    }
                    UINT32 chosen = line_end - 1;
                    if (!hc_w.empty() && shy_positions.size() > 1) {
                        for (size_t sidx = shy_positions.size(); sidx > 0; sidx--) {
                            UINT32 cand = shy_positions[sidx - 1];
                            std::wstring probe = strip_sh(wtext, content_start, cand) + hc_w;
                            float pw = measure_wstr_w(probe);
                            if (pw <= line_avail + 0.25f) {
                                chosen = cand;
                                break;
                            }
                            if (sidx == 1) chosen = cand;
                        }
                    }
                    commit_pos = chosen;
                    commit_line_start = line_start;
                    break;
                }
                line_start = line_end;
            }
            if (commit_pos == UINT32_MAX) break;

            std::wstring patched;
            patched.reserve(wlen + hc_w.size() + 2);
            for (UINT32 i = 0; i < wlen; i++) {
                if (i == commit_pos) {
                    patched.append(hc_w);
                    patched.push_back(L'\n');
                } else if (i >= commit_line_start && i < commit_pos && wtext[i] == 0x00AD) {
                    continue;
                } else {
                    patched.push_back(wtext[i]);
                }
            }
            IDWriteTextLayout *hlay = nullptr;
            if (SUCCEEDED(tm->factory->CreateTextLayout(patched.c_str(), (UINT32)patched.size(), fmt, lw, lh_total, &hlay)) && hlay) {
                if (apply_indent_spacer(hlay, pos_indent_px) &&
                    apply_layout_attrs(tm, hlay, patched.c_str(), (UINT32)patched.size(), indent_prefix, cs, r, info->font_px)) {
                    layout->Release();
                    layout = hlay;
                    wbuf.swap(patched);
                    wlen = (UINT32)wbuf.size();
                    wtext = wbuf.c_str();
                    any_changed = true;
                } else {
                    hlay->Release();
                    break;
                }
            } else {
                break;
            }
        }
        /* Strip any remaining unused U+00AD soft hyphens so fonts never render them visibly */
        if (any_changed && wcschr(wtext + indent_prefix, 0x00AD) != nullptr) {
            std::wstring clean;
            clean.reserve(wlen);
            for (UINT32 i = 0; i < wlen; i++) {
                if (wtext[i] != 0x00AD) clean.push_back(wtext[i]);
            }
            IDWriteTextLayout *hlay = nullptr;
            if (SUCCEEDED(tm->factory->CreateTextLayout(clean.c_str(), (UINT32)clean.size(), fmt, lw, lh_total, &hlay)) && hlay) {
                if (apply_indent_spacer(hlay, pos_indent_px) &&
                    apply_layout_attrs(tm, hlay, clean.c_str(), (UINT32)clean.size(), indent_prefix, cs, r, info->font_px)) {
                    layout->Release();
                    layout = hlay;
                    wbuf.swap(clean);
                    wlen = (UINT32)wbuf.size();
                    wtext = wbuf.c_str();
                } else {
                    hlay->Release();
                }
            }
        }
    }

    /* DirectWrite SetTrimming only trims horizontal overflow (no-wrap), not wrapped multi-line
     * line-clamp. When wrapped lineCount exceeds clamp, truncate to the end of line `clamp`
     * with U+2026 ellipsis so overflowing lines are never painted and the ellipsis is placed
     * cleanly on the final visible line. */
    if (clamp > 0 && wraps_finite && wlen > indent_prefix) {
        DWRITE_TEXT_METRICS tm_chk{};
        if (SUCCEEDED(layout->GetMetrics(&tm_chk)) && tm_chk.lineCount > (UINT32)clamp) {
            std::vector<DWRITE_LINE_METRICS> lm(tm_chk.lineCount);
            UINT32 actual = 0;
            if (SUCCEEDED(layout->GetLineMetrics(lm.data(), (UINT32)lm.size(), &actual)) &&
                actual > (UINT32)clamp) {
                auto is_tab_pos = [&](UINT32 idx) {
                    return std::binary_search(tab_indices.begin(), tab_indices.end(), idx);
                };
                UINT32 end_pos = 0;
                for (int32_t k = 0; k < clamp; k++) end_pos += lm[k].length;
                if (end_pos > wlen) end_pos = wlen;
                if (end_pos < indent_prefix) end_pos = indent_prefix;
                while (end_pos > indent_prefix &&
                       (wtext[end_pos - 1] == L' ' || is_tab_pos(end_pos - 1) ||
                        wtext[end_pos - 1] == L'\n' || wtext[end_pos - 1] == L'\r')) {
                    end_pos--;
                }
                std::wstring clamped;
                clamped.reserve((size_t)end_pos + 1);
                while (true) {
                    clamped.assign(wtext, end_pos);
                    clamped.push_back(L'\u2026');
                    IDWriteTextLayout *cand = nullptr;
                    if (FAILED(tm->factory->CreateTextLayout(clamped.c_str(), (UINT32)clamped.size(), fmt, lw, lh_total, &cand)) || !cand) {
                        layout->Release();
                        fmt->Release();
                        return nullptr;
                    }
                    if (!apply_indent_spacer(cand, pos_indent_px) ||
                        !apply_layout_attrs(tm, cand, clamped.c_str(), (UINT32)clamped.size(), indent_prefix, cs, r, info->font_px) ||
                        !apply_tab_stops(tm, fmt, cand, tab_indices, end_pos, cs)) {
                        cand->Release();
                        layout->Release();
                        fmt->Release();
                        return nullptr;
                    }
                    DWRITE_TEXT_METRICS cm{};
                    bool fits = SUCCEEDED(cand->GetMetrics(&cm)) && cm.lineCount <= (UINT32)clamp;
                    if (fits || end_pos <= indent_prefix) {
                        layout->Release();
                        layout = cand;
                        break;
                    }
                    cand->Release();
                    /* Step back one code point (avoid splitting UTF-16 surrogate pairs) */
                    end_pos--;
                    if (end_pos > indent_prefix && wtext[end_pos] >= 0xDC00 && wtext[end_pos] <= 0xDFFF &&
                        wtext[end_pos - 1] >= 0xD800 && wtext[end_pos - 1] <= 0xDBFF) {
                        end_pos--;
                    }
                    while (end_pos > indent_prefix && (wtext[end_pos - 1] == L' ' || is_tab_pos(end_pos - 1))) {
                        end_pos--;
                    }
                }
            }
        }
    }

    bool ellipsis = (clamp > 0 && wraps_finite) || (!style_wraps(cs) && cs->text_overflow_ellipsis && finite);
    if (ellipsis) {
        IDWriteInlineObject *sign = nullptr;
        if (SUCCEEDED(tm->factory->CreateEllipsisTrimmingSign(fmt, &sign)) && sign) {
            DWRITE_TRIMMING trim = { DWRITE_TRIMMING_GRANULARITY_CHARACTER, 0, 0 };
            HRESULT trim_hr=layout->SetTrimming(&trim,sign);
            sign->Release();
            if(FAILED(trim_hr)){layout->Release();fmt->Release();return nullptr;}
        } else {layout->Release();fmt->Release();return nullptr;}
    }
    fmt->Release();
    return layout;
}

static IDWriteTextLayout *build_layout_split(DwProvider *tm, const char *prepared, const LpComputedStyle *cs,
                                             const ResolveSlot *r, LpDwTextInfo *info, float max_width_px,
                                             int32_t clamp, IDWriteTextLayout **out_tail,
                                             bool for_min_content = false) {
    if (out_tail) *out_tail = nullptr;
    bool finite = isfinite(max_width_px) && max_width_px >= 0.0f;
    float indent_px = lp_resolve_text_indent(cs, finite ? max_width_px : 0.0f);
    info->indent_px = indent_px;
    info->indent_prefix = (indent_px > 1e-4f) ? 1u : 0u;

    std::string hy_buf;
    const char *eff_utf8 = prepared ? prepared : "";
    if (cs->hyphens != LP_HYPHENS_MANUAL && eff_utf8[0] != '\0') {
        size_t in_len = strlen(eff_utf8);
        size_t need = lp_text_prepare_hyphens_ex(eff_utf8, in_len, (uint8_t)cs->hyphens,
                                                 cs->lang,
                                                 cs->hyphenate_limit_word,
                                                 cs->hyphenate_limit_before,
                                                 cs->hyphenate_limit_after,
                                                 nullptr, 0);
        hy_buf.resize(need);
        if (need > 0) {
            lp_text_prepare_hyphens_ex(eff_utf8, in_len, (uint8_t)cs->hyphens,
                                       cs->lang,
                                       cs->hyphenate_limit_word,
                                       cs->hyphenate_limit_before,
                                       cs->hyphenate_limit_after,
                                       &hy_buf[0], need + 1);
        }
        eff_utf8 = hy_buf.c_str();
    }

    std::string lb_buf;
    if (cs->line_break != LP_LINE_BREAK_AUTO && eff_utf8[0] != '\0') {
        size_t in_len = strlen(eff_utf8);
        size_t need = lp_text_prepare_line_break(eff_utf8, in_len, (uint8_t)cs->line_break, nullptr, 0);
        lb_buf.resize(need);
        if (need > 0) {
            lp_text_prepare_line_break(eff_utf8, in_len, (uint8_t)cs->line_break, &lb_buf[0], need + 1);
        }
        eff_utf8 = lb_buf.c_str();
    }

    std::string bd_buf;
    if (cs->unicode_bidi != LP_UBIDI_NORMAL && eff_utf8[0] != '\0') {
        size_t in_len = strlen(eff_utf8);
        size_t need = lp_text_prepare_bidi(eff_utf8, in_len, cs->direction_rtl, (uint8_t)cs->unicode_bidi, nullptr, 0);
        bd_buf.resize(need);
        if (need > 0) {
            lp_text_prepare_bidi(eff_utf8, in_len, cs->direction_rtl, (uint8_t)cs->unicode_bidi, &bd_buf[0], need + 1);
        }
        eff_utf8 = bd_buf.c_str();
    }

    UINT32 wlen = 0;
    wchar_t *wtext = utf8_to_wide(eff_utf8, &wlen);
    if (!wtext) return nullptr;

    if (indent_px >= -1e-4f) {
        IDWriteTextLayout *layout = build_layout_wide(
            tm, wtext, wlen, cs, r, info, max_width_px, clamp,
            indent_px > 1e-4f ? indent_px : 0.0f, for_min_content);
        free(wtext);
        return layout;
    }

    /* Negative CSS text-indent: line 0 shifts inline-start by indent_px (< 0), giving line 0
     * available width (max_width_px - indent_px), while lines 1..N use max_width_px at x. */
    float w0 = finite ? (max_width_px - indent_px) : INFINITY;
    int32_t probe_clamp = (clamp == 1) ? 1 : 0;
    IDWriteTextLayout *probe = build_layout_wide(tm, wtext, wlen, cs, r, info, w0, probe_clamp, 0.0f, for_min_content);
    if (!probe) { free(wtext); return nullptr; }
    DWRITE_TEXT_METRICS pm{};
    if (FAILED(probe->GetMetrics(&pm)) || pm.lineCount <= 1 || clamp == 1) {
        free(wtext);
        return probe;
    }
    std::vector<DWRITE_LINE_METRICS> lm(pm.lineCount);
    UINT32 actual = 0;
    if (FAILED(probe->GetLineMetrics(lm.data(), (UINT32)lm.size(), &actual)) || actual <= 1) {
        free(wtext);
        return probe;
    }
    UINT32 split_pos = lm[0].length;
    if (split_pos > wlen) split_pos = wlen;
    UINT32 len0 = split_pos;
    while (len0 > 0 && (wtext[len0 - 1] == L'\n' || wtext[len0 - 1] == L'\r')) len0--;

    IDWriteTextLayout *l0 = build_layout_wide(tm, wtext, len0, cs, r, info, w0, 0, 0.0f, for_min_content);
    if (!l0) {
        free(wtext);
        return probe;
    }
    IDWriteTextLayout *ltail = nullptr;
    if (split_pos < wlen) {
        int32_t tail_clamp = (clamp > 1) ? (clamp - 1) : 0;
        ltail = build_layout_wide(tm, wtext + split_pos, wlen - split_pos, cs, r, info,
                                  max_width_px, tail_clamp, 0.0f, for_min_content);
        if (!ltail) {
            l0->Release();
            free(wtext);
            return probe;
        }
    }
    probe->Release();
    free(wtext);
    if (out_tail) *out_tail = ltail;
    else if (ltail) ltail->Release();
    return l0;
}

static bool measure_layout(IDWriteTextLayout *layout, const LpComputedStyle *cs, const LpDwTextInfo *info,
                           float max_width_px, int32_t clamp, LpTextMetrics *out) {
    DWRITE_TEXT_METRICS tmx;
    memset(&tmx, 0, sizeof(tmx));
    if (FAILED(layout->GetMetrics(&tmx))) return false;
    int32_t lines = (int32_t)tmx.lineCount;
    if (lines < 1) lines = 1;
    if (clamp > 0 && lines > clamp) lines = clamp;
    float w = (cs->white_space == LP_WS_PRE) ? tmx.widthIncludingTrailingWhitespace : tmx.width;
    w = snap64_up(w);
    if (isfinite(max_width_px) && max_width_px >= 0.0f && w > max_width_px) w = max_width_px;
    out->width = fmaxf(0.0f, w);
    out->height = fmaxf(0.0f, (float)lines * info->line_height_px);
    out->lines = lines;
    out->half_leading = info->half_leading;
    float last_w = out->width;
    if (lines > 1) {
        DWRITE_LINE_METRICS lm_stack[16];
        UINT32 actual = 0;
        DWRITE_LINE_METRICS *lm = lm_stack;
        HRESULT lhr = layout->GetLineMetrics(lm_stack, 16, &actual);
        if (lhr == E_NOT_SUFFICIENT_BUFFER && actual > 16) {
            lm = (DWRITE_LINE_METRICS *)malloc(actual * sizeof(DWRITE_LINE_METRICS));
            if (lm) lhr = layout->GetLineMetrics(lm, actual, &actual);
        }
        if (SUCCEEDED(lhr) && lm && (UINT32)lines <= actual) {
            UINT32 start = 0;
            for (int32_t k = 0; k < lines - 1; k++) start += lm[k].length;
            const DWRITE_LINE_METRICS &last_lm = lm[lines - 1];
            UINT32 trim_tail = (cs->white_space == LP_WS_PRE) ? last_lm.newlineLength : last_lm.trailingWhitespaceLength;
            UINT32 vis_len = (last_lm.length > trim_tail) ? (last_lm.length - trim_tail) : 0;
            if (vis_len == 0) {
                last_w = 0.0f;
            } else {
                DWRITE_HIT_TEST_METRICS htm_stack[8];
                UINT32 hc = 0;
                DWRITE_HIT_TEST_METRICS *htm = htm_stack;
                HRESULT hhr = layout->HitTestTextRange(start, vis_len, 0.0f, 0.0f, htm_stack, 8, &hc);
                if (hhr == E_NOT_SUFFICIENT_BUFFER && hc > 8) {
                    htm = (DWRITE_HIT_TEST_METRICS *)malloc(hc * sizeof(DWRITE_HIT_TEST_METRICS));
                    if (htm) hhr = layout->HitTestTextRange(start, vis_len, 0.0f, 0.0f, htm, hc, &hc);
                }
                if (SUCCEEDED(hhr) && htm && hc > 0) {
                    float min_l = htm[0].left, max_r = htm[0].left + htm[0].width;
                    for (UINT32 j = 1; j < hc; j++) {
                        if (htm[j].left < min_l) min_l = htm[j].left;
                        if (htm[j].left + htm[j].width > max_r) max_r = htm[j].left + htm[j].width;
                    }
                    float lw_last = snap64_up(fmaxf(0.0f, max_r - min_l));
                    if (isfinite(max_width_px) && max_width_px >= 0.0f && lw_last > max_width_px) lw_last = max_width_px;
                    last_w = lw_last;
                }
                bool valid=SUCCEEDED(hhr) && htm && hc>0;
                if (htm != htm_stack) free(htm);
                if(!valid) {if(lm!=lm_stack) free(lm);return false;}
            }
        }
        bool valid=SUCCEEDED(lhr) && lm && (UINT32)lines<=actual;
        if (lm != lm_stack) free(lm);
        if(!valid) return false;
    }
    out->last_line_width = last_w;
    return true;
}

extern "C" IDWriteFactory *lp_dwrite_factory(LpTextMeasurer *shared) {
    DwProvider *tm=shared ? (DwProvider *)shared->callbacks.context : nullptr;
    return tm ? static_cast<IDWriteFactory *>(tm->factory) : nullptr;
}

extern "C" IDWriteFontCollection *lp_dwrite_private_collection(LpTextMeasurer *shared) {
    DwProvider *tm=shared ? (DwProvider *)shared->callbacks.context : nullptr;
    return tm ? static_cast<IDWriteFontCollection *>(tm->priv) : nullptr;
}

extern "C" bool lp_dwrite_resolve_style(LpTextMeasurer *shared, const LpComputedStyle *cs, LpDwTextInfo *out_info) {
    DwProvider *tm=shared ? (DwProvider *)shared->callbacks.context : nullptr;
    if (!tm || !cs || !out_info) return false;
    const ResolveSlot *r = resolve_font(tm, cs);
    if (!r) {
        memset(out_info, 0, sizeof(*out_info));
        return false;
    }
    if(!fill_info(shared, r, cs, out_info)) return false;
    return true;
}

extern "C" IDWriteTextFormat *lp_dwrite_create_text_format(LpTextMeasurer *shared, const LpComputedStyle *cs,
                                                           LpDwTextInfo *out_info) {
    DwProvider *tm=shared ? (DwProvider *)shared->callbacks.context : nullptr;
    if (!tm || !cs) return nullptr;
    const ResolveSlot *r = resolve_font(tm, cs);
    if (!r) return nullptr;
    LpDwTextInfo info;
    if(!fill_info(shared, r, cs, &info)) return nullptr;
    if (out_info) *out_info = info;
    return create_format(tm, cs, r, &info, style_wraps(cs), style_wraps(cs));
}

static bool measure_layout_split(IDWriteTextLayout *layout, IDWriteTextLayout *tail,
                                 const LpComputedStyle *cs, const LpDwTextInfo *info,
                                 float max_width_px, int32_t clamp, LpTextMetrics *out) {
    bool finite = isfinite(max_width_px) && max_width_px >= 0.0f;
    float w0 = (info->indent_px < -1e-4f && finite) ? (max_width_px - info->indent_px) : max_width_px;
    if (!tail) {
        if (!measure_layout(layout, cs, info, w0, clamp, out)) return false;
        if (info->indent_px < -1e-4f) {
            float w = fmaxf(0.0f, out->width + info->indent_px);
            if (finite && w > max_width_px) w = max_width_px;
            out->width = w;
            float lw = fmaxf(0.0f, out->last_line_width + info->indent_px);
            if (finite && lw > max_width_px) lw = max_width_px;
            out->last_line_width = lw;
        }
        return true;
    }
    LpTextMetrics m0{}, mt{};
    if (!measure_layout(layout, cs, info, w0, 1, &m0)) return false;
    int32_t tail_clamp = (clamp > 1) ? (clamp - 1) : 0;
    if (!measure_layout(tail, cs, info, max_width_px, tail_clamp, &mt)) return false;
    int32_t lines = 1 + mt.lines;
    if (clamp > 0 && lines > clamp) lines = clamp;
    float w_line0 = fmaxf(0.0f, m0.width + info->indent_px);
    float w = fmaxf(w_line0, mt.width);
    if (finite && w > max_width_px) w = max_width_px;
    out->width = fmaxf(0.0f, w);
    out->height = fmaxf(0.0f, (float)lines * info->line_height_px);
    out->lines = lines;
    out->half_leading = info->half_leading;
    out->last_line_width = mt.last_line_width;
    return true;
}

extern "C" IDWriteTextLayout *lp_dwrite_create_text_layout_split(LpTextMeasurer *shared, const char *utf8_transformed,
                                                                 const LpComputedStyle *cs, float max_width_px,
                                                                 int32_t max_lines, LpDwTextInfo *out_info,
                                                                 IDWriteTextLayout **out_tail_layout) {
    if (out_tail_layout) *out_tail_layout = nullptr;
    DwProvider *tm=shared ? (DwProvider *)shared->callbacks.context : nullptr;
    if (!tm || !cs) return nullptr;
    const ResolveSlot *r = resolve_font(tm, cs);
    if (!r) return nullptr;
    LpDwTextInfo info;
    if(!fill_info(shared, r, cs, &info)) return nullptr;
    char *prepared = lp_dwrite_prepare_text(utf8_transformed, cs->white_space);
    if (!prepared) return nullptr;
    float mw = (isfinite(max_width_px) && max_width_px > 0.0f) ? max_width_px : INFINITY;
    int32_t clamp = max_lines > 0 ? max_lines : cs->line_clamp;
    IDWriteTextLayout *tail = nullptr;
    IDWriteTextLayout *layout = build_layout_split(tm, prepared, cs, r, &info, mw, clamp, &tail);
    if (layout && out_info) {
        LpTextMetrics m;
        memset(&m, 0, sizeof(m));
        if (*prepared && !measure_layout_split(layout, tail, cs, &info, mw, clamp, &m)) {
            if (tail) tail->Release();
            layout->Release();
            free(prepared);
            return nullptr;
        }
        info.lines = m.lines;
        info.width = m.width;
        info.height = m.height;
    }
    if (out_info) *out_info = info;
    if (out_tail_layout) *out_tail_layout = tail;
    else if (tail) tail->Release();
    free(prepared);
    return layout;
}

extern "C" IDWriteTextLayout *lp_dwrite_create_text_layout(LpTextMeasurer *shared, const char *utf8_transformed,
                                                           const LpComputedStyle *cs, float max_width_px,
                                                           int32_t max_lines, LpDwTextInfo *out_info) {
    return lp_dwrite_create_text_layout_split(shared, utf8_transformed, cs, max_width_px, max_lines, out_info, nullptr);
}

extern "C" void lp_dwrite_release(void *com_object) {
    if (com_object) static_cast<IUnknown *>(com_object)->Release();
}

extern "C" size_t lp_dwrite_font_file_count(LpTextMeasurer *shared) {
    DwProvider *tm=shared ? (DwProvider *)shared->callbacks.context : nullptr;
    return tm ? tm->file_count : 0;
}

extern "C" void lp_dwrite_cache_stats(LpTextMeasurer *shared, uint64_t *hits, uint64_t *misses) {
    LpTextCacheStats stats={}; lp_measurer_cache_stats(shared,&stats);
    if(hits) *hits=stats.hits; if(misses) *misses=stats.misses;
}

extern "C" size_t lp_dwrite_describe_fonts(LpTextMeasurer *shared, char *out, size_t out_cap) {
    DwProvider *tm=shared ? (DwProvider *)shared->callbacks.context : nullptr;
    if (!out || !out_cap) return 0;
    out[0] = '\0';
    if (!tm) return 0;
    size_t o = 0;
    for (size_t i = 0; i < tm->file_count; i++) {
        const FontFileRec *f = &tm->files[i];
        int w = snprintf(out + o, out_cap - o, "%s|%u|%d|%d|%d|%s\n", f->family_utf8.c_str(), (unsigned)f->upem, (int)f->ascent,
                         (int)f->descent, (int)f->line_gap, f->file_name.c_str());
        if (w < 0 || (size_t)w >= out_cap - o) break;
        o += (size_t)w;
    }
    return tm->file_count;
}


static LpNativeStatus dw_font(void *ctx,const LpNativeFontRequest *q,LpNativeFontMetrics *out,LpNativeError *) {
    DwProvider *tm=(DwProvider *)ctx;
    const ResolveSlot *r=resolve_font(tm,q->style);
    if(!r || !r->upem) return LP_NATIVE_MEASUREMENT_FAILED;
    float asc = 0.0f, dsc = 0.0f, nlh = 0.0f;
    dw_compute_metrics(tm, r, q->font_css_px, &asc, &dsc, nullptr, &nlh);
    out->ascent_css_px = asc;
    out->descent_css_px = dsc;
    out->normal_line_height_css_px = nlh;
    return LP_NATIVE_READY;
}
static LpNativeStatus dw_text(void *ctx,const LpNativeTextRequest *q,LpNativeShapedText *out,LpNativeError *) {
    if(!q || (!q->text.data && q->text.length) || q->text.length>INT_MAX) return LP_NATIVE_INVALID_INPUT;
    if(q->text.length && memchr(q->text.data,0,q->text.length)) return LP_NATIVE_UNSUPPORTED_NUL;
    DwProvider *tm=(DwProvider *)ctx;
    char *text=(char *)malloc(q->text.length+1);
    if(!text) return LP_NATIVE_RESOURCE_FAILURE;
    if(q->text.length) memcpy(text,q->text.data,q->text.length); text[q->text.length]=0;
    char *prepared=lp_dwrite_prepare_text(text,q->style->white_space); free(text);
    if(!prepared) return LP_NATIVE_RESOURCE_FAILURE;
    const ResolveSlot *r=resolve_font(tm,q->style);
    if(!r) {free(prepared);return LP_NATIVE_MEASUREMENT_FAILED;}
    float asc = 0.0f;
    dw_compute_metrics(tm, r, q->font_css_px, &asc, nullptr, nullptr, nullptr);
    LpDwTextInfo info={};
    info.font_px=q->font_css_px; info.line_height_px=q->line_height_css_px;
    info.half_leading=q->half_leading_css_px;
    info.baseline_px=q->half_leading_css_px+asc;
    IDWriteTextLayout *tail=nullptr;
    IDWriteTextLayout *layout=build_layout_split(tm,prepared,q->style,r,&info,q->max_width_css_px,q->max_lines,&tail);
    free(prepared);
    if(!layout) return LP_NATIVE_MEASUREMENT_FAILED;
    LpTextMetrics m={};
    bool ok=measure_layout_split(layout,tail,q->style,&info,q->max_width_css_px,q->max_lines,&m);
    if(tail) tail->Release();
    layout->Release();
    if(!ok) return LP_NATIVE_MEASUREMENT_FAILED;
    out->logical_width_css_px=m.width; out->lines=m.lines;
    out->logical_height_css_px=m.height-2*q->half_leading_css_px;
    out->last_line_width_css_px=m.last_line_width;
    return LP_NATIVE_READY;
}
extern "C" LpNativeHostCallbacks lp_measurer_dwrite_callbacks(LpTextMeasurer *tm) {
    return tm ? tm->callbacks : LpNativeHostCallbacks{};
}
extern "C" LpTextMeasurer *lp_measurer_create(float density,float scale) {
    DwProvider *p=new(std::nothrow) DwProvider{}; if(!p) return nullptr;
    p->refs=1; p->density=density; p->font_scale=scale;
    if(!ensure_factory(p)) {provider_release(p);return nullptr;}
    LpNativeHostCallbacks cb={p,provider_retain,provider_release,dw_font,dw_text,(uint64_t)(uintptr_t)p};
    LpTextMeasurer *tm=lp_measurer_create_callbacks(&cb,scale); provider_release(p); return tm;
}
extern "C" void lp_measurer_destroy(LpTextMeasurer *tm) {lp_measurer_destroy_callbacks(tm);}
