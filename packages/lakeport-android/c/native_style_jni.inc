/* Included in native_wire_jni.c to borrow the canonical registry under its lock.
 * This file contains host marshaling/lifetimes only; CSS and layout run in shared C. */
#include "../../lakeport-host/native/native_style_engine.h"
#include "../../lakeport-desktop/linux/layout_native.h"
#include <limits.h>
#include <math.h>
#define NS(name) Java_dev_lakeport_runtime_NativeStyleFrame_##name
/* Preserve the original provider exception, including its identity and stack. */
static void style_error(JNIEnv *e,const LpNativeError *err){
 if((*e)->ExceptionCheck(e))return;
 bool cached=jni_cache_ensure(e);
 jclass c=cached?jni_cache.cls_NSF_BuildEx:(*e)->FindClass(e,"dev/lakeport/runtime/NativeStyleFrame$BuildException");
 if(!c)return;
 jmethodID init=cached?jni_cache.mid_NSF_BuildEx_init:(*e)->GetMethodID(e,c,"<init>","(IJLjava/lang/String;)V");
 jstring message=string_span(e,err->message,strlen(err->message));
 jobject failure=init&&message?(*e)->NewObject(e,c,init,(jint)err->status,(jlong)err->node_id,message):NULL;
 if(failure){(*e)->Throw(e,(jthrowable)failure);(*e)->DeleteLocalRef(e,failure);}
 if(message)(*e)->DeleteLocalRef(e,message);
 if(!cached)(*e)->DeleteLocalRef(e,c);
}
typedef struct { JavaVM *vm; jobject provider,owner; jmethodID font,shape,shape_tab,shape_tab_indent,register_ff; uint64_t ff_hash; bool ff_registered; atomic_uint refs; } AndroidMeasure;
typedef struct StyleHandle { jlong id; LpNativeEngine *engine; LpNativeFrame *frame; AndroidMeasure *context; struct StyleHandle *next; } StyleHandle;
static StyleHandle *style_handles;
static uint64_t style_next=1;
static pthread_mutex_t style_mutex=PTHREAD_MUTEX_INITIALIZER;
static void style_lock(void){pthread_mutex_lock(&style_mutex);}
static void style_unlock(void){pthread_mutex_unlock(&style_mutex);}
static StyleHandle *style_find(jlong id){for(StyleHandle *p=style_handles;p;p=p->next)if(p->id==id)return p;return NULL;}
static jlong style_publish(LpNativeEngine *engine,LpNativeFrame *frame,AndroidMeasure *ctx){
 StyleHandle *p=calloc(1,sizeof *p);if(!p)return 0;style_lock();
 if(style_next>(uint64_t)INT64_MAX){style_unlock();free(p);return 0;}
 p->id=(jlong)style_next++;p->engine=engine;p->frame=frame;p->context=ctx;p->next=style_handles;style_handles=p;style_unlock();return p->id;
}

/* Parsed LpNativeStylesheet LRU cache keyed by (length, FNV-1a-64 hash) + exact byte match.
 * Eliminates per-frame / per-scroll-tick CSS re-parsing while remaining safe under HMR stylesheet swaps. */
#define LP_STYLE_CACHE_CAP 16u
#define LP_STYLE_CACHE_MAX_BYTES (8u * 1024u * 1024u)
typedef struct {
 uint64_t hash;
 size_t len;
 uint8_t *bytes;
 LpNativeStylesheet *sheet;
 uint64_t lru_tick;
} StyleCacheEntry;
static StyleCacheEntry style_cache[LP_STYLE_CACHE_CAP];
static uint64_t style_cache_tick = 0;
static pthread_mutex_t style_cache_mutex = PTHREAD_MUTEX_INITIALIZER;

static uint64_t style_hash_bytes(const uint8_t *data, size_t len) {
 uint64_t h = 14695981039346656037ULL;
 for (size_t i = 0; i < len; i++) h = (h ^ (uint64_t)data[i]) * 1099511628211ULL;
 return h;
}
static LpNativeStatus android_stylesheet_get_or_parse(const uint8_t *data, size_t len, LpNativeStylesheet **out, LpNativeError *err) {
 uint64_t hash = style_hash_bytes(data, len);
 pthread_mutex_lock(&style_cache_mutex);
 for (size_t i = 0; i < LP_STYLE_CACHE_CAP; i++) {
  StyleCacheEntry *ent = &style_cache[i];
  if (ent->sheet && ent->hash == hash && ent->len == len && (len == 0 || memcmp(ent->bytes, data, len) == 0)) {
   if (lp_native_stylesheet_retain(ent->sheet)) {
    ent->lru_tick = ++style_cache_tick;
    *out = ent->sheet;
    pthread_mutex_unlock(&style_cache_mutex);
    return LP_NATIVE_READY;
   }
  }
 }
 pthread_mutex_unlock(&style_cache_mutex);

 LpNativeStylesheet *parsed = NULL;
 LpNativeStatus status = lp_native_stylesheet_parse(data, len, &parsed, err);
 if (status != LP_NATIVE_READY || !parsed) return status;

 if (len <= LP_STYLE_CACHE_MAX_BYTES && lp_native_stylesheet_retain(parsed)) {
  uint8_t *copy = len > 0 ? malloc(len) : NULL;
  if (len == 0 || copy) {
   if (len > 0) memcpy(copy, data, len);
   LpNativeStylesheet *evicted_sheet = NULL;
   uint8_t *evicted_bytes = NULL;
   pthread_mutex_lock(&style_cache_mutex);
   bool already = false;
   size_t victim = 0;
   uint64_t oldest = UINT64_MAX;
   for (size_t i = 0; i < LP_STYLE_CACHE_CAP; i++) {
    StyleCacheEntry *ent = &style_cache[i];
    if (ent->sheet && ent->hash == hash && ent->len == len && (len == 0 || memcmp(ent->bytes, data, len) == 0)) {
     ent->lru_tick = ++style_cache_tick;
     already = true;
     break;
    }
    if (!ent->sheet) { victim = i; oldest = 0; break; }
    if (ent->lru_tick < oldest) { oldest = ent->lru_tick; victim = i; }
   }
   if (already) {
    evicted_sheet = parsed;
    evicted_bytes = copy;
   } else {
    evicted_sheet = style_cache[victim].sheet;
    evicted_bytes = style_cache[victim].bytes;
    style_cache[victim].hash = hash;
    style_cache[victim].len = len;
    style_cache[victim].bytes = copy;
    style_cache[victim].sheet = parsed;
    style_cache[victim].lru_tick = ++style_cache_tick;
   }
   pthread_mutex_unlock(&style_cache_mutex);
   if (evicted_sheet) lp_native_stylesheet_release(evicted_sheet);
   free(evicted_bytes);
  } else {
   lp_native_stylesheet_release(parsed);
  }
 }
 *out = parsed;
 return LP_NATIVE_READY;
}
static void style_cache_clear(void) {
 StyleCacheEntry drained[LP_STYLE_CACHE_CAP];
 pthread_mutex_lock(&style_cache_mutex);
 memcpy(drained, style_cache, sizeof(drained));
 memset(style_cache, 0, sizeof(style_cache));
 pthread_mutex_unlock(&style_cache_mutex);
 for (size_t i = 0; i < LP_STYLE_CACHE_CAP; i++) {
  if (drained[i].sheet) lp_native_stylesheet_release(drained[i].sheet);
  free(drained[i].bytes);
 }
}

static bool android_retain(void *v){AndroidMeasure *a=v;unsigned n=atomic_load(&a->refs);while(n>0&&n<UINT_MAX){if(atomic_compare_exchange_weak(&a->refs,&n,n+1))return true;}return false;}
static void android_release(void *v){AndroidMeasure *a=v;if(atomic_fetch_sub(&a->refs,1)!=1)return;JNIEnv *e=NULL;bool attached=false;
 if((*a->vm)->GetEnv(a->vm,(void**)&e,JNI_VERSION_1_6)!=JNI_OK){
#ifdef __ANDROID__
 if((*a->vm)->AttachCurrentThread(a->vm,&e,NULL)!=JNI_OK)abort();
#else
 if((*a->vm)->AttachCurrentThread(a->vm,(void**)&e,NULL)!=JNI_OK)abort();
#endif
 attached=true;
 }
 (*e)->DeleteGlobalRef(e,a->provider);(*e)->DeleteGlobalRef(e,a->owner);if(attached)(*a->vm)->DetachCurrentThread(a->vm);free(a);
}
static bool android_owner(JNIEnv *e,AndroidMeasure *a){
 bool cached=jni_cache_ensure(e);
 jclass t=cached?jni_cache.cls_Thread:(*e)->FindClass(e,"java/lang/Thread");
 if(!t)return false;
 jmethodID current=cached?jni_cache.mid_Thread_current:(*e)->GetStaticMethodID(e,t,"currentThread","()Ljava/lang/Thread;");
 jobject thread=current?(*e)->CallStaticObjectMethod(e,t,current):NULL;
 (void)(*e)->ExceptionCheck(e);
 bool ok=thread&&(*e)->IsSameObject(e,thread,a->owner);
 if(thread)(*e)->DeleteLocalRef(e,thread);
 if(!cached)(*e)->DeleteLocalRef(e,t);
 return ok;
}
static JNIEnv *android_env(AndroidMeasure *a){JNIEnv *e=NULL;if((*a->vm)->GetEnv(a->vm,(void**)&e,JNI_VERSION_1_6)!=JNI_OK||!android_owner(e,a))return NULL;return e;}

typedef struct { uint8_t *data; size_t len, cap; bool oom; } LpFfBuf;
static void lpff_grow(LpFfBuf *b, size_t add) {
 if (b->oom) return;
 if (add > SIZE_MAX - b->len) { b->oom = true; return; }
 size_t need = b->len + add;
 if (need <= b->cap) return;
 size_t ncap = b->cap ? b->cap : 256u;
 while (ncap < need) { if (ncap > SIZE_MAX / 2u) { ncap = need; break; } ncap *= 2u; }
 uint8_t *p = realloc(b->data, ncap);
 if (!p) { b->oom = true; return; }
 b->data = p; b->cap = ncap;
}
static void lpff_u8(LpFfBuf *b, uint8_t v) { lpff_grow(b, 1); if (!b->oom) b->data[b->len++] = v; }
static void lpff_u32(LpFfBuf *b, uint32_t v) {
 lpff_grow(b, 4); if (b->oom) return;
 b->data[b->len++] = (uint8_t)(v & 0xFFu); b->data[b->len++] = (uint8_t)((v >> 8) & 0xFFu);
 b->data[b->len++] = (uint8_t)((v >> 16) & 0xFFu); b->data[b->len++] = (uint8_t)((v >> 24) & 0xFFu);
}
static void lpff_f32(LpFfBuf *b, float f) { uint32_t u = 0; memcpy(&u, &f, 4); lpff_u32(b, u); }
static void lpff_bytes(LpFfBuf *b, const void *p, size_t n) {
 lpff_grow(b, n); if (!b->oom && n > 0) { memcpy(b->data + b->len, p, n); b->len += n; }
}
static jbyteArray android_pack_font_faces(JNIEnv *e, const LpCssStylesheet *css, LpViewport vp, const char *base_dir, uint64_t *out_hash) {
 LpFfBuf b = {0};
 lpff_bytes(&b, "LPFF", 4);
 lpff_u32(&b, 0); /* placeholder count */
 uint32_t count = 0;
 if (css && css->font_face_count > 0 && css->font_faces) {
  for (size_t i = 0; i < css->font_face_count; i++) {
   const LpCssFontFace *ff = &css->font_faces[i];
   if (!ff->parsed.valid || !ff->parsed.family || !ff->parsed.src_count) continue;
   if (!lpcss_font_face_matches(ff, vp)) continue;
   LpFontFaceLoadedSrc cands[16];
   uint8_t cand_count = 0;
   for (uint8_t s = 0; s < ff->parsed.src_count && cand_count < 16u; s++) {
    LpFontFaceLoadedSrc loaded = {0};
    if (!lp_font_face_load_src_item(&ff->parsed.srcs[s], base_dir, &loaded)) continue;
    if (loaded.is_local && loaded.local_name) {
     cands[cand_count++] = loaded;
    } else if (loaded.bytes && loaded.len > 0 && loaded.len <= (size_t)INT32_MAX &&
        (loaded.format == LP_FONT_FMT_TTF || loaded.format == LP_FONT_FMT_OTF ||
         loaded.format == LP_FONT_FMT_TTC || loaded.format == LP_FONT_FMT_UNKNOWN)) {
     cands[cand_count++] = loaded;
     break; /* First loadable font file terminates fallback chain */
    } else {
     lp_font_face_loaded_src_free(&loaded);
    }
   }
   if (cand_count == 0) continue;
   const LpFontFaceDesc *d = &ff->parsed;
   size_t flen = strlen(d->family);
   lpff_u32(&b, (uint32_t)flen); lpff_bytes(&b, d->family, flen);
   lpff_f32(&b, d->weight_min); lpff_f32(&b, d->weight_max);
   lpff_u8(&b, (uint8_t)d->style_kind); lpff_u8(&b, d->style_auto ? 1u : 0u);
   lpff_f32(&b, d->oblique_min_deg); lpff_f32(&b, d->oblique_max_deg);
   lpff_f32(&b, d->stretch_min_pct); lpff_f32(&b, d->stretch_max_pct);
   lpff_f32(&b, d->size_adjust);
   uint8_t ov = (d->has_ascent_override ? 1u : 0u) | (d->has_descent_override ? 2u : 0u) | (d->has_line_gap_override ? 4u : 0u);
   lpff_u8(&b, ov);
   lpff_f32(&b, d->ascent_override); lpff_f32(&b, d->descent_override); lpff_f32(&b, d->line_gap_override);
   lpff_u8(&b, d->unicode_range_count);
   for (uint8_t u = 0; u < d->unicode_range_count; u++) {
    lpff_u32(&b, d->unicode_ranges[u].start); lpff_u32(&b, d->unicode_ranges[u].end);
   }
   lpff_u8(&b, d->feature_count);
   for (uint8_t f = 0; f < d->feature_count; f++) {
    lpff_bytes(&b, d->features[f].tag, 4); lpff_u32(&b, (uint32_t)d->features[f].value);
   }
   lpff_u8(&b, d->variation_count);
   for (uint8_t v = 0; v < d->variation_count; v++) {
    lpff_bytes(&b, d->variations[v].tag, 4); lpff_f32(&b, d->variations[v].value);
   }
   lpff_u8(&b, cand_count);
   for (uint8_t c = 0; c < cand_count; c++) {
    if (cands[c].is_local && cands[c].local_name) {
     size_t lnl = strlen(cands[c].local_name);
     lpff_u8(&b, 1u); lpff_u32(&b, (uint32_t)lnl); lpff_bytes(&b, cands[c].local_name, lnl);
    } else if (cands[c].bytes && cands[c].len > 0) {
     lpff_u8(&b, 2u); lpff_u32(&b, (uint32_t)cands[c].len); lpff_bytes(&b, cands[c].bytes, cands[c].len);
    } else {
     lpff_u8(&b, 0u); lpff_u32(&b, 0u);
    }
    lp_font_face_loaded_src_free(&cands[c]);
   }
   count++;
  }
 }
 if (b.oom || b.len > (size_t)INT32_MAX) { free(b.data); return NULL; }
 b.data[4] = (uint8_t)(count & 0xFFu); b.data[5] = (uint8_t)((count >> 8) & 0xFFu);
 b.data[6] = (uint8_t)((count >> 16) & 0xFFu); b.data[7] = (uint8_t)((count >> 24) & 0xFFu);
 if (out_hash) {
  uint64_t h = 14695981039346656037ULL;
  for (size_t i = 0; i < b.len; i++) h = (h ^ b.data[i]) * 1099511628211ULL;
  *out_hash = h;
 }
 jbyteArray arr = byte_array(e, b.data, b.len);
 free(b.data);
 return arr;
}

static LpNativeStatus android_font(void *v,const LpNativeFontRequest *r,LpNativeFontMetrics *out,LpNativeError *err){
 (void)err;AndroidMeasure *a=v;JNIEnv *e=android_env(a);if(!e)return LP_NATIVE_MEASUREMENT_FAILED;
 jstring family=string_span(e,r->style->font_family?r->style->font_family:"",r->style->font_family?strlen(r->style->font_family):0);
 jfloatArray values=(*e)->CallObjectMethod(e,a->provider,a->font,family,r->font_css_px,(jint)r->style->font_weight,(jboolean)r->style->italic);(*e)->DeleteLocalRef(e,family);
 if((*e)->ExceptionCheck(e))return LP_NATIVE_MEASUREMENT_FAILED;
 jsize vlen=values?(*e)->GetArrayLength(e,values):0;
 if(!values||(vlen!=2&&vlen!=3)){if(values)(*e)->DeleteLocalRef(e,values);return LP_NATIVE_MEASUREMENT_FAILED;}
 float f[3]={0,0,0};(*e)->GetFloatArrayRegion(e,values,0,vlen,f);(*e)->DeleteLocalRef(e,values);
 *out=(LpNativeFontMetrics){f[0],f[1],vlen==3?f[2]:0.0f};return LP_NATIVE_READY;
}
static LpNativeStatus android_shape(void *v,const LpNativeTextRequest *r,LpNativeShapedText *out,LpNativeError *err){
 (void)err;AndroidMeasure *a=v;JNIEnv *e=android_env(a);if(!e||r->text.length>INT32_MAX)return LP_NATIVE_MEASUREMENT_FAILED;
 const uint8_t *eff_data=r->text.data; size_t eff_len=r->text.length; char *lb_buf=NULL;
 if(eff_len>0&&r->style->line_break!=LP_LINE_BREAK_AUTO){
  size_t need=lp_text_prepare_line_break((const char *)eff_data,eff_len,(uint8_t)r->style->line_break,NULL,0);
  if(need<=(size_t)INT32_MAX){
   lb_buf=(char *)malloc(need+1);
   if(!lb_buf)return LP_NATIVE_RESOURCE_FAILURE;
   lp_text_prepare_line_break((const char *)eff_data,eff_len,(uint8_t)r->style->line_break,lb_buf,need+1);
   eff_data=(const uint8_t *)lb_buf; eff_len=need;
  }
 }
 jbyteArray text=byte_array(e,eff_data,eff_len); free(lb_buf);
 jstring family=string_span(e,r->style->font_family?r->style->font_family:"",r->style->font_family?strlen(r->style->font_family):0);
 if(!text||!family)return LP_NATIVE_MEASUREMENT_FAILED;
 bool preserve_tabs=(r->style->white_space==LP_WS_PRE||r->style->white_space==LP_WS_PRE_WRAP||
                     r->style->white_space_collapse==LP_WSC_PRESERVE||
                     r->style->white_space_collapse==LP_WSC_PRESERVE_SPACES||
                     r->style->white_space_collapse==LP_WSC_BREAK_SPACES);
 float indent_px=lp_resolve_text_indent(r->style,r->max_width_css_px);
 jfloatArray values=a->shape_tab_indent
  ? (*e)->CallObjectMethod(e,a->provider,a->shape_tab_indent,text,family,r->font_css_px,(jint)r->style->font_weight,(jboolean)r->style->italic,r->style->letter_spacing,r->style->word_spacing,r->line_height_css_px,r->half_leading_css_px,r->max_width_css_px,(jint)r->max_lines,r->style->tab_size,(jboolean)r->style->tab_size_is_length,(jboolean)preserve_tabs,indent_px)
  : a->shape_tab
  ? (*e)->CallObjectMethod(e,a->provider,a->shape_tab,text,family,r->font_css_px,(jint)r->style->font_weight,(jboolean)r->style->italic,r->style->letter_spacing,r->style->word_spacing,r->line_height_css_px,r->half_leading_css_px,r->max_width_css_px,(jint)r->max_lines,r->style->tab_size,(jboolean)r->style->tab_size_is_length,(jboolean)preserve_tabs)
  : (*e)->CallObjectMethod(e,a->provider,a->shape,text,family,r->font_css_px,(jint)r->style->font_weight,(jboolean)r->style->italic,r->style->letter_spacing,r->style->word_spacing,r->line_height_css_px,r->half_leading_css_px,r->max_width_css_px,(jint)r->max_lines);
 (*e)->DeleteLocalRef(e,text);(*e)->DeleteLocalRef(e,family);if((*e)->ExceptionCheck(e))return LP_NATIVE_MEASUREMENT_FAILED;
 if(!values||(*e)->GetArrayLength(e,values)!=4){if(values)(*e)->DeleteLocalRef(e,values);return LP_NATIVE_MEASUREMENT_FAILED;}float f[4];(*e)->GetFloatArrayRegion(e,values,0,4,f);(*e)->DeleteLocalRef(e,values);
 if(!isfinite(f[3])||f[3]<0||f[3]>=2147483648.0f||floorf(f[3])!=f[3])return LP_NATIVE_INVALID_METRICS;
 *out=(LpNativeShapedText){f[0],f[1],f[2],(int32_t)f[3]};return LP_NATIVE_READY;
}
JNIEXPORT jlong JNICALL NS(open)(JNIEnv *e,jclass c,jobject provider){(void)c;if(!provider){invalid(e);return 0;}AndroidMeasure *a=calloc(1,sizeof *a);if(!a){invalid(e);return 0;}atomic_init(&a->refs,1);(*e)->GetJavaVM(e,&a->vm);a->provider=(*e)->NewGlobalRef(e,provider);
 bool cached=jni_cache_ensure(e);
 jclass t=cached?jni_cache.cls_Thread:(*e)->FindClass(e,"java/lang/Thread");jmethodID current=cached?jni_cache.mid_Thread_current:(t?(*e)->GetStaticMethodID(e,t,"currentThread","()Ljava/lang/Thread;"):NULL);jobject thread=current?(*e)->CallStaticObjectMethod(e,t,current):NULL;(void)(*e)->ExceptionCheck(e);a->owner=thread?(*e)->NewGlobalRef(e,thread):NULL;if(thread)(*e)->DeleteLocalRef(e,thread);if(!cached&&t)(*e)->DeleteLocalRef(e,t);
 jclass p=(*e)->GetObjectClass(e,provider);a->font=(*e)->GetMethodID(e,p,"font","(Ljava/lang/String;FIZ)[F");a->shape=(*e)->GetMethodID(e,p,"shape","([BLjava/lang/String;FIZFFFFFI)[F");a->shape_tab=(*e)->GetMethodID(e,p,"shapeWithTab","([BLjava/lang/String;FIZFFFFFIFZZ)[F");if(!a->shape_tab)(*e)->ExceptionClear(e);a->shape_tab_indent=(*e)->GetMethodID(e,p,"shapeWithTabAndIndent","([BLjava/lang/String;FIZFFFFFIFZZF)[F");if(!a->shape_tab_indent)(*e)->ExceptionClear(e);a->register_ff=(*e)->GetMethodID(e,p,"registerFontFaces","([B)V");if(!a->register_ff)(*e)->ExceptionClear(e);(*e)->DeleteLocalRef(e,p);
 LpNativeEngine *engine=NULL;LpNativeError err={0};LpNativeHostCallbacks cb={a,android_retain,android_release,android_font,android_shape,1};
 if(!a->provider||!a->owner||!a->font||!a->shape||(*e)->ExceptionCheck(e)||lp_native_engine_create(&cb,&engine,&err)!=LP_NATIVE_READY){android_release(a);invalid(e);return 0;}android_release(a);jlong id=style_publish(engine,NULL,a);if(!id){lp_native_engine_release(engine);invalid(e);}return id;
}
JNIEXPORT jbyteArray JNICALL NS(extractFontFaces0)(JNIEnv *e,jclass c,jbyteArray bytes,jfloat w,jfloat h,jfloat density,jfloat scale,jboolean dark,jlong media,jstring base_dir){
 (void)c;if(!bytes)return NULL;
 jsize len=(*e)->GetArrayLength(e,bytes);jbyte *data=(*e)->GetByteArrayElements(e,bytes,NULL);if(!data)return NULL;
 LpNativeStylesheet *sheet=NULL;LpNativeError err={0};
 LpNativeStatus st=android_stylesheet_get_or_parse((const uint8_t*)data,(size_t)len,&sheet,&err);
 (*e)->ReleaseByteArrayElements(e,bytes,data,JNI_ABORT);
 if(st!=LP_NATIVE_READY||!sheet)return NULL;
 LpViewport vp=lp_viewport_make(w,h,density,scale,dark);
 if(media>=0&&media<=0x3fff)lp_viewport_set_media_environment(&vp,(uint32_t)media);
 const char *bdir=base_dir?(*e)->GetStringUTFChars(e,base_dir,NULL):NULL;
 jbyteArray out=android_pack_font_faces(e,lp_native_stylesheet_css(sheet),vp,bdir,NULL);
 if(bdir)(*e)->ReleaseStringUTFChars(e,base_dir,bdir);
 lp_native_stylesheet_release(sheet);
 return out;
}
static void style_close(JNIEnv *e,jlong id,bool frame){style_lock();StyleHandle **link=&style_handles;while(*link&&(*link)->id!=id)link=&(*link)->next;StyleHandle *p=*link;
 if(!p||(frame?!p->frame:!p->engine)){style_unlock();invalid(e);return;}*link=p->next;style_unlock();lp_native_frame_release(p->frame);lp_native_engine_release(p->engine);free(p);
}
JNIEXPORT void JNICALL NS(closeEngine)(JNIEnv *e,jclass c,jlong id){(void)c;style_close(e,id,false);}
JNIEXPORT void JNICALL NS(closeFrame)(JNIEnv *e,jclass c,jlong id){(void)c;style_close(e,id,true);}
static LpNativeFrame *style_frame(JNIEnv *e,jlong id){style_lock();StyleHandle *p=style_find(id);LpNativeFrame *f=p?p->frame:NULL;if(f&&!lp_native_frame_retain(f))f=NULL;style_unlock();if(!f)invalid(e);return f;}
JNIEXPORT jlong JNICALL NS(retainFrame)(JNIEnv *e,jclass c,jlong id){(void)c;LpNativeFrame *f=style_frame(e,id);if(!f)return 0;jlong next=style_publish(NULL,f,NULL);if(!next){lp_native_frame_release(f);invalid(e);}return next;}
JNIEXPORT jboolean JNICALL NS(animationsRunning0)(JNIEnv *e,jclass c,jlong id){(void)c;LpNativeFrame *f=style_frame(e,id);if(!f)return JNI_FALSE;bool running=lp_native_frame_animations_running(f);lp_native_frame_release(f);return running;}
JNIEXPORT jlongArray JNICALL NS(identity0)(JNIEnv *e,jclass c,jlong id){(void)c;LpNativeFrame *f=style_frame(e,id);if(!f)return NULL;LpEpoch ep={0};lp_native_frame_epoch(f,&ep);jlong v[]={ep.owner,ep.lifetime,ep.reload,lp_native_frame_generation(f)};jlongArray out=longs(e,v,4);lp_native_frame_release(f);return out;}
JNIEXPORT jobjectArray JNICALL NS(semantics0)(JNIEnv *e,jclass c,jlong id){
 (void)c;LpNativeFrame *f=style_frame(e,id);if(!f)return NULL;
 bool cached=jni_cache_ensure(e);
 jclass wire=cached?jni_cache.cls_NativeWire:(*e)->FindClass(e,"dev/lakeport/runtime/NativeWire");
 jobjectArray out=wire?mirror_nodes(e,wire,(LpViewMirror*)lp_native_frame_mirror(f)):NULL;
 if(!cached&&wire)(*e)->DeleteLocalRef(e,wire);
 lp_native_frame_release(f);return out;
}
JNIEXPORT jfloatArray JNICALL NS(geometry0)(JNIEnv *e,jclass c,jlong id,jlong node){(void)c;LpNativeFrame *f=style_frame(e,id);if(!f)return NULL;const LpLayoutNode *n=lp_native_frame_find(f,node);jfloatArray out=NULL;if(n){float v[]={n->x,n->y,n->abs_x,n->abs_y,n->width,n->height,n->pad_top,n->pad_right,n->pad_bottom,n->pad_left,n->scroll_width,n->scroll_height};out=(*e)->NewFloatArray(e,12);if(out)(*e)->SetFloatArrayRegion(e,out,0,12,v);}lp_native_frame_release(f);return out;}
JNIEXPORT jlong JNICALL NS(hit0)(JNIEnv *e,jclass c,jlong id,jfloat x,jfloat y,jboolean interactive){(void)c;LpNativeFrame *f=style_frame(e,id);if(!f)return -1;const LpLayoutNode *n=lp_native_frame_hit_test(f,x,y,interactive);jlong result=n?n->id:-1;lp_native_frame_release(f);return result;}
JNIEXPORT jlongArray JNICALL NS(build0)(JNIEnv *e,jclass c,jlong id,jlong mirror,jbyteArray bytes,jfloat w,jfloat h,jfloat density,jfloat scale,jboolean dark,jlong media,jboolean reject,jint motion,jlongArray epoch,jlongArray interaction,jlongArray scroll_ids,jfloatArray scroll_xy,jlongArray mounts,jdouble time,jlong previous){
 (void)c;LpNativeEngine *engine=NULL;AndroidMeasure *ctx=NULL;style_lock();StyleHandle *p=style_find(id);if(p&&p->engine&&lp_native_engine_retain(p->engine)){engine=p->engine;ctx=p->context;}style_unlock();
 LpNativeFrame *frame=NULL;LpNativeStylesheet *sheet=NULL;LpViewMirror snapshot;lp_mirror_init(&snapshot);LpNativeError err={.status=LP_NATIVE_INVALID_INPUT,.node_id=-1,.message="invalid Android frame request"};LpNativeFrameReport report={0};LpScrollState *scrolls=NULL;uint32_t *mount_ids=NULL;jlongArray result=NULL;
 if(media<0||media>0x3fff||motion<0||motion>1)goto done;
 uint32_t groups[]={3,12,48,448,1536};for(size_t i=0;i<5;i++){uint32_t bits=(uint32_t)media&groups[i];if(bits&(bits-1))goto done;}
 if((media&2048)&&(media&12288))goto done;
 if(!engine||!android_owner(e,ctx)||!bytes||!epoch||!interaction||!scroll_ids||!scroll_xy||!mounts||(*e)->GetArrayLength(e,epoch)!=3||(*e)->GetArrayLength(e,interaction)!=5)goto done;
 jlong ep[3],inter[5];(*e)->GetLongArrayRegion(e,epoch,0,3,ep);(*e)->GetLongArrayRegion(e,interaction,0,5,inter);for(int i=0;i<3;i++)if(ep[i]<0||ep[i]>UINT32_MAX)goto done;for(int i=0;i<5;i++)if(inter[i]<-1||inter[i]>UINT32_MAX)goto done;
 jsize ns=(*e)->GetArrayLength(e,scroll_ids),nm=(*e)->GetArrayLength(e,mounts);if(ns>INT32_MAX/2||(*e)->GetArrayLength(e,scroll_xy)!=ns*2)goto done;
 scrolls=calloc((size_t)ns+1,sizeof *scrolls);mount_ids=calloc((size_t)nm+1,sizeof *mount_ids);if(!scrolls||!mount_ids){err.status=LP_NATIVE_RESOURCE_FAILURE;strcpy(err.message,"Android frame input allocation failed");goto done;}
 for(jsize i=0;i<ns;i++){jlong node;float xy[2];(*e)->GetLongArrayRegion(e,scroll_ids,i,1,&node);(*e)->GetFloatArrayRegion(e,scroll_xy,2*i,2,xy);scrolls[i]=(LpScrollState){node,xy[0],xy[1]};}
 for(jsize i=0;i<nm;i++){jlong node;(*e)->GetLongArrayRegion(e,mounts,i,1,&node);if(node<0||node>UINT32_MAX)goto done;mount_ids[i]=(uint32_t)node;}
 mirror_lock();MirrorEntry *m=mirror_find(mirror);char why[256];bool cloned=m&&lp_mirror_clone(&snapshot,&m->mirror,why,sizeof why);mirror_unlock();if(!cloned){err.status=m?LP_NATIVE_SNAPSHOT_CLONE_FAILED:LP_NATIVE_INVALID_INPUT;strcpy(err.message,m?"canonical mirror clone failed":"invalid canonical mirror capability");goto done;}
 jsize len=(*e)->GetArrayLength(e,bytes);jbyte *data=(*e)->GetByteArrayElements(e,bytes,NULL);if(!data)goto done;LpNativeStatus status=android_stylesheet_get_or_parse((const uint8_t*)data,(size_t)len,&sheet,&err);(*e)->ReleaseByteArrayElements(e,bytes,data,JNI_ABORT);if(status!=LP_NATIVE_READY)goto done;
 if(previous){frame=style_frame(e,previous);if(!frame)goto done;}
 LpInteractionState is={inter[0],inter[1],inter[2],inter[3],inter[4],NULL,0,0};LpNativeFrameRequest req={.host_epoch={(uint32_t)ep[0],(uint32_t)ep[1],(uint32_t)ep[2]},.mirror=&snapshot,.stylesheet=sheet,.viewport=lp_viewport_make(w,h,density,scale,dark),.interaction=&is,.scrolls=scrolls,.scroll_count=(size_t)ns,.native_mounts=mount_ids,.native_mount_count=(size_t)nm,.sample_time_ms=time,.motion_policy=(LpNativeMotionPolicy)motion,.reject_unresolved_css=reject};
 lp_viewport_set_media_environment(&req.viewport,(uint32_t)media);
 if(ctx->register_ff){
  const LpCssStylesheet *css=lp_native_stylesheet_css(sheet);
  bool has_ff=css&&css->font_face_count>0;
  if(has_ff||ctx->ff_registered){
   uint64_t h=0;
   jbyteArray blob=android_pack_font_faces(e,css,req.viewport,NULL,&h);
   if(blob){
    if(!ctx->ff_registered||h!=ctx->ff_hash){
     (*e)->CallVoidMethod(e,ctx->provider,ctx->register_ff,blob);
     if(!(*e)->ExceptionCheck(e)){ctx->ff_hash=h;ctx->ff_registered=has_ff;}
    }
    (*e)->DeleteLocalRef(e,blob);
    if((*e)->ExceptionCheck(e))goto done;
   }
  }
 }
 if(lp_native_frame_build(engine,&req,&frame,&report,&err)!=LP_NATIVE_READY)goto done;
 result=(*e)->NewLongArray(e,3);if(!result)goto done;
 jlong values[]={0,(jlong)report.diagnostic_count,(jlong)report.unresolved_css_count};
 (*e)->SetLongArrayRegion(e,result,0,3,values);if((*e)->ExceptionCheck(e)){result=NULL;goto done;}
 values[0]=style_publish(NULL,frame,NULL);if(values[0]){frame=NULL;(*e)->SetLongArrayRegion(e,result,0,1,values);if((*e)->ExceptionCheck(e)){style_close(e,values[0],true);result=NULL;}}else {result=NULL;err.status=LP_NATIVE_RESOURCE_FAILURE;strcpy(err.message,"Android frame capability allocation failed");}
 done:free(scrolls);free(mount_ids);lp_mirror_free(&snapshot);lp_native_stylesheet_release(sheet);lp_native_frame_release(frame);lp_native_engine_release(engine);if(!result)style_error(e,&err);return result;
}

#include "native_frame_projection.inc"
