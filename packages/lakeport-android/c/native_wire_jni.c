/* Android DTO marshaling only. Canonical framing/event validation lives in shared C11. */
#include <jni.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include "../../lakeport-desktop/linux/lp2_wire_native.h"

/* Process-lifetime JNI class/method cache populated once in JNI_OnLoad (or lazily on first use).
 * Eliminates thousands of FindClass/GetMethodID/GetStaticMethodID lookups per frame. */
typedef struct {
 jclass cls_String, cls_Object, cls_Long, cls_Double, cls_Boolean, cls_Thread;
 jclass cls_IAE, cls_OOM, cls_BigInteger, cls_ByteArray;
 jclass cls_NativeWire, cls_ViewMirrorNode, cls_RawRecord;
 jclass cls_NativeFrameSnapshot, cls_NFS_Record, cls_NFS_GradientRef, cls_NFS_Raster, cls_NFS_GradientEx;
 jclass cls_NSF_BuildEx;
 jstring str_UTF8;
 jmethodID mid_String_init;
 jmethodID mid_Long_valueOf, mid_Double_valueOf, mid_Boolean_valueOf;
 jmethodID mid_Thread_current;
 jmethodID mid_BigInteger_init, mid_BigInteger_not, mid_BigInteger_signum;
 jmethodID mid_NW_op, mid_NW_message, mid_NW_addOp, mid_NW_presented;
 jmethodID mid_NW_metadataDto, mid_NW_appInfoDto, mid_NW_snapshotDto, mid_NW_nodeDto;
 jmethodID mid_NW_rawRecord, mid_NW_rawFrame, mid_NW_natBytes;
 jmethodID mid_NW_codeDto, mid_NW_termDto, mid_NW_dataError, mid_NW_dataDto;
 jmethodID mid_NFS_record, mid_NFS_GradientRef_init, mid_NFS_Raster_init, mid_NFS_GradientEx_init;
 jmethodID mid_NSF_BuildEx_init;
} JniCache;

static JniCache jni_cache;
static atomic_bool jni_cache_ready = false;
static pthread_mutex_t jni_cache_mutex = PTHREAD_MUTEX_INITIALIZER;

static jclass jni_global_class(JNIEnv *e, const char *name) {
 jclass local = (*e)->FindClass(e, name);
 if (!local) { (*e)->ExceptionClear(e); return NULL; }
 jclass global = (*e)->NewGlobalRef(e, local);
 (*e)->DeleteLocalRef(e, local);
 if (!global) (*e)->ExceptionClear(e);
 return global;
}
static void jni_cache_destroy_struct(JNIEnv *e, JniCache *c) {
 jclass *classes[] = {
  &c->cls_String, &c->cls_Object, &c->cls_Long, &c->cls_Double, &c->cls_Boolean, &c->cls_Thread,
  &c->cls_IAE, &c->cls_OOM, &c->cls_BigInteger, &c->cls_ByteArray,
  &c->cls_NativeWire, &c->cls_ViewMirrorNode, &c->cls_RawRecord,
  &c->cls_NativeFrameSnapshot, &c->cls_NFS_Record, &c->cls_NFS_GradientRef,
  &c->cls_NFS_Raster, &c->cls_NFS_GradientEx, &c->cls_NSF_BuildEx
 };
 for (size_t i = 0; i < sizeof(classes) / sizeof(classes[0]); i++) {
  if (*classes[i]) { (*e)->DeleteGlobalRef(e, *classes[i]); *classes[i] = NULL; }
 }
 if (c->str_UTF8) { (*e)->DeleteGlobalRef(e, c->str_UTF8); c->str_UTF8 = NULL; }
}
static bool jni_cache_ensure(JNIEnv *e) {
 if (atomic_load_explicit(&jni_cache_ready, memory_order_acquire)) return true;
 if ((*e)->ExceptionCheck(e)) return false;
 /* Populate into a local struct without holding any lock across JNI allocations. */
 JniCache tmp;
 memset(&tmp, 0, sizeof(tmp));
 tmp.cls_String = jni_global_class(e, "java/lang/String");
 tmp.cls_Object = jni_global_class(e, "java/lang/Object");
 tmp.cls_Long = jni_global_class(e, "java/lang/Long");
 tmp.cls_Double = jni_global_class(e, "java/lang/Double");
 tmp.cls_Boolean = jni_global_class(e, "java/lang/Boolean");
 tmp.cls_Thread = jni_global_class(e, "java/lang/Thread");
 tmp.cls_IAE = jni_global_class(e, "java/lang/IllegalArgumentException");
 tmp.cls_OOM = jni_global_class(e, "java/lang/OutOfMemoryError");
 tmp.cls_BigInteger = jni_global_class(e, "java/math/BigInteger");
 tmp.cls_ByteArray = jni_global_class(e, "[B");
 tmp.cls_NativeWire = jni_global_class(e, "dev/lakeport/runtime/NativeWire");
 tmp.cls_ViewMirrorNode = jni_global_class(e, "dev/lakeport/runtime/ViewMirror$Node");
 tmp.cls_RawRecord = jni_global_class(e, "dev/lakeport/runtime/Wire2$RawRecord");
 tmp.cls_NativeFrameSnapshot = jni_global_class(e, "dev/lakeport/runtime/NativeFrameSnapshot");
 tmp.cls_NFS_Record = jni_global_class(e, "dev/lakeport/runtime/NativeFrameSnapshot$Record");
 tmp.cls_NFS_GradientRef = jni_global_class(e, "dev/lakeport/runtime/NativeFrameSnapshot$GradientRef");
 tmp.cls_NFS_Raster = jni_global_class(e, "dev/lakeport/runtime/NativeFrameSnapshot$Raster");
 tmp.cls_NFS_GradientEx = jni_global_class(e, "dev/lakeport/runtime/NativeFrameSnapshot$GradientException");
 tmp.cls_NSF_BuildEx = jni_global_class(e, "dev/lakeport/runtime/NativeStyleFrame$BuildException");
 jstring local_utf8 = (*e)->NewStringUTF(e, "UTF-8");
 if (local_utf8) {
  tmp.str_UTF8 = (*e)->NewGlobalRef(e, local_utf8);
  (*e)->DeleteLocalRef(e, local_utf8);
 }
 if (tmp.cls_String) tmp.mid_String_init = (*e)->GetMethodID(e, tmp.cls_String, "<init>", "([BLjava/lang/String;)V");
 if (tmp.cls_Long) tmp.mid_Long_valueOf = (*e)->GetStaticMethodID(e, tmp.cls_Long, "valueOf", "(J)Ljava/lang/Long;");
 if (tmp.cls_Double) tmp.mid_Double_valueOf = (*e)->GetStaticMethodID(e, tmp.cls_Double, "valueOf", "(D)Ljava/lang/Double;");
 if (tmp.cls_Boolean) tmp.mid_Boolean_valueOf = (*e)->GetStaticMethodID(e, tmp.cls_Boolean, "valueOf", "(Z)Ljava/lang/Boolean;");
 if (tmp.cls_Thread) tmp.mid_Thread_current = (*e)->GetStaticMethodID(e, tmp.cls_Thread, "currentThread", "()Ljava/lang/Thread;");
 if (tmp.cls_BigInteger) {
  tmp.mid_BigInteger_init = (*e)->GetMethodID(e, tmp.cls_BigInteger, "<init>", "(I[B)V");
  tmp.mid_BigInteger_not = (*e)->GetMethodID(e, tmp.cls_BigInteger, "not", "()Ljava/math/BigInteger;");
  tmp.mid_BigInteger_signum = (*e)->GetMethodID(e, tmp.cls_BigInteger, "signum", "()I");
 }
 if (tmp.cls_NativeWire) {
  tmp.mid_NW_op = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "op", "(Ljava/lang/String;JZLjava/lang/Long;JLjava/lang/String;Ljava/lang/String;Ljava/lang/String;[Ljava/lang/Object;[Ljava/lang/Object;)Ldev/lakeport/runtime/Wire2$Op;");
  tmp.mid_NW_message = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "message", "([J)Ldev/lakeport/runtime/Wire2$Message;");
  tmp.mid_NW_addOp = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "addOp", "(Ldev/lakeport/runtime/Wire2$Message;Ldev/lakeport/runtime/Wire2$Op;)V");
  tmp.mid_NW_presented = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "presented", "(Ldev/lakeport/runtime/Wire2$Message;JJ[B)V");
  tmp.mid_NW_metadataDto = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "metadataDto", "(Ldev/lakeport/runtime/Wire2$Message;[JLdev/lakeport/runtime/Wire2$Code;)V");
  tmp.mid_NW_appInfoDto = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "appInfoDto", "(Ldev/lakeport/runtime/Wire2$Message;J[B)V");
  tmp.mid_NW_snapshotDto = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "snapshotDto", "([J[[B)Ldev/lakeport/runtime/Wire2$Snapshot;");
  tmp.mid_NW_nodeDto = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "nodeDto", "(JIJ[JZLjava/lang/String;Ljava/lang/String;Ljava/lang/String;[Ljava/lang/Object;)Ldev/lakeport/runtime/ViewMirror$Node;");
  tmp.mid_NW_rawRecord = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "rawRecord", "(J[J[Ljava/lang/String;Ldev/lakeport/runtime/Wire2$Term;)Ldev/lakeport/runtime/Wire2$RawRecord;");
  tmp.mid_NW_rawFrame = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "rawFrame", "(J[Ldev/lakeport/runtime/Wire2$RawRecord;)Ldev/lakeport/runtime/Wire2$RawFrame;");
  tmp.mid_NW_natBytes = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "natBytes", "(Ljava/math/BigInteger;)[B");
  tmp.mid_NW_codeDto = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "codeDto", "(ILdev/lakeport/runtime/Wire2$Code;Ldev/lakeport/runtime/Wire2$Code;[B)Ldev/lakeport/runtime/Wire2$Code;");
  tmp.mid_NW_termDto = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "termDto", "(I[B[B[BLdev/lakeport/runtime/Wire2$Term;Ldev/lakeport/runtime/Wire2$Term;[[BLdev/lakeport/runtime/Wire2$Code;)Ldev/lakeport/runtime/Wire2$Term;");
  tmp.mid_NW_dataError = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "dataError", "(Ljava/lang/String;)V");
  tmp.mid_NW_dataDto = (*e)->GetStaticMethodID(e, tmp.cls_NativeWire, "dataDto", "([BLdev/lakeport/runtime/Wire2$Code;Ldev/lakeport/runtime/Wire2$Term;)Ldev/lakeport/runtime/Wire2$DataPayload;");
 }
 if (tmp.cls_NativeFrameSnapshot) tmp.mid_NFS_record = (*e)->GetStaticMethodID(e, tmp.cls_NativeFrameSnapshot, "record", "([Ljava/lang/String;[Ljava/lang/Object;)Ldev/lakeport/runtime/NativeFrameSnapshot$Record;");
 if (tmp.cls_NFS_GradientRef) tmp.mid_NFS_GradientRef_init = (*e)->GetMethodID(e, tmp.cls_NFS_GradientRef, "<init>", "(JI)V");
 if (tmp.cls_NFS_Raster) tmp.mid_NFS_Raster_init = (*e)->GetMethodID(e, tmp.cls_NFS_Raster, "<init>", "([IIIIDDD)V");
 if (tmp.cls_NFS_GradientEx) tmp.mid_NFS_GradientEx_init = (*e)->GetMethodID(e, tmp.cls_NFS_GradientEx, "<init>", "(I)V");
 if (tmp.cls_NSF_BuildEx) tmp.mid_NSF_BuildEx_init = (*e)->GetMethodID(e, tmp.cls_NSF_BuildEx, "<init>", "(IJLjava/lang/String;)V");
 if ((*e)->ExceptionCheck(e)) (*e)->ExceptionClear(e);

 bool complete = tmp.cls_String && tmp.cls_Object && tmp.cls_Long && tmp.cls_Double &&
  tmp.cls_Boolean && tmp.cls_Thread && tmp.cls_IAE && tmp.cls_OOM && tmp.cls_BigInteger &&
  tmp.cls_ByteArray && tmp.str_UTF8 && tmp.mid_String_init && tmp.mid_Long_valueOf &&
  tmp.mid_Double_valueOf && tmp.mid_Boolean_valueOf && tmp.mid_Thread_current &&
  tmp.mid_BigInteger_init && tmp.mid_BigInteger_not && tmp.mid_BigInteger_signum &&
  tmp.cls_NativeWire && tmp.cls_ViewMirrorNode && tmp.cls_RawRecord &&
  tmp.mid_NW_op && tmp.mid_NW_message && tmp.mid_NW_addOp && tmp.mid_NW_presented &&
  tmp.mid_NW_metadataDto && tmp.mid_NW_appInfoDto && tmp.mid_NW_snapshotDto &&
  tmp.mid_NW_nodeDto && tmp.mid_NW_rawRecord && tmp.mid_NW_rawFrame &&
  tmp.mid_NW_natBytes && tmp.mid_NW_codeDto && tmp.mid_NW_termDto &&
  tmp.mid_NW_dataError && tmp.mid_NW_dataDto &&
  tmp.cls_NativeFrameSnapshot && tmp.cls_NFS_Record && tmp.cls_NFS_GradientRef &&
  tmp.cls_NFS_Raster && tmp.cls_NFS_GradientEx && tmp.cls_NSF_BuildEx &&
  tmp.mid_NFS_record && tmp.mid_NFS_GradientRef_init && tmp.mid_NFS_Raster_init &&
  tmp.mid_NFS_GradientEx_init && tmp.mid_NSF_BuildEx_init;
 bool need_free_tmp = false;
 pthread_mutex_lock(&jni_cache_mutex);
 if (atomic_load_explicit(&jni_cache_ready, memory_order_relaxed)) {
  need_free_tmp = true;
 } else if (complete) {
  jni_cache = tmp;
  atomic_store_explicit(&jni_cache_ready, true, memory_order_release);
 } else {
  need_free_tmp = true;
 }
 pthread_mutex_unlock(&jni_cache_mutex);
 if (need_free_tmp) jni_cache_destroy_struct(e, &tmp);
 return atomic_load_explicit(&jni_cache_ready, memory_order_acquire);
}

static void invalid(JNIEnv *e) {
 if (!(*e)->ExceptionCheck(e)) {
  jclass c = atomic_load_explicit(&jni_cache_ready, memory_order_acquire) ? jni_cache.cls_IAE : NULL;
  if (c) { (*e)->ThrowNew(e, c, "invalid native wire DTO"); return; }
  c = (*e)->FindClass(e, "java/lang/IllegalArgumentException");
  if (c) { (*e)->ThrowNew(e, c, "invalid native wire DTO"); (*e)->DeleteLocalRef(e, c); }
 }
}
static jfieldID field(JNIEnv *e,jobject o,const char *n,const char *s) {
 if((*e)->ExceptionCheck(e))return NULL;
 if(!o) {invalid(e);return NULL;} jclass c=(*e)->GetObjectClass(e,o);
 jfieldID f=c?(*e)->GetFieldID(e,c,n,s):NULL; if(c)(*e)->DeleteLocalRef(e,c);return f;
}
static jlong number(JNIEnv *e,jobject o,const char *n) {jfieldID f=field(e,o,n,"J");return f?(*e)->GetLongField(e,o,f):0;}
static bool flag(JNIEnv *e,jobject o,const char *n) {jfieldID f=field(e,o,n,"Z");return f&&(*e)->GetBooleanField(e,o,f);}
static jobject object(JNIEnv *e,jobject o,const char *n,const char *s) {jfieldID f=field(e,o,n,s);return f?(*e)->GetObjectField(e,o,f):NULL;}
static bool word(JNIEnv *e,jobject o,const char *n,uint32_t *v) {jlong x=number(e,o,n);if(x<0||x>UINT32_MAX){invalid(e);return false;}*v=(uint32_t)x;return !(*e)->ExceptionCheck(e);}
/* Standard UTF-8, including embedded NUL; JNI modified UTF-8 is never a wire encoding. */
static char *utf8(JNIEnv *e,jstring s,size_t *len) {
 if((*e)->ExceptionCheck(e))return NULL;
 if(!s){invalid(e);return NULL;} jsize n=(*e)->GetStringLength(e,s);const jchar *p=(*e)->GetStringChars(e,s,NULL);if(!p)return NULL;
 char *b=malloc((size_t)n*3+1);size_t k=0;if(!b){(*e)->ReleaseStringChars(e,s,p);invalid(e);return NULL;}
 for(jsize i=0;i<n;i++){uint32_t c=p[i];if(c>=0xd800&&c<=0xdbff){if(i+1>=n||p[i+1]<0xdc00||p[i+1]>0xdfff)goto bad;c=0x10000+((c-0xd800)<<10)+(p[++i]-0xdc00);}else if(c>=0xdc00&&c<=0xdfff)goto bad;
 if(c<128)b[k++]=(char)c;else if(c<2048){b[k++]=(char)(0xc0|(c>>6));b[k++]=(char)(0x80|(c&63));}else if(c<65536){b[k++]=(char)(0xe0|(c>>12));b[k++]=(char)(0x80|((c>>6)&63));b[k++]=(char)(0x80|(c&63));}else{b[k++]=(char)(0xf0|(c>>18));b[k++]=(char)(0x80|((c>>12)&63));b[k++]=(char)(0x80|((c>>6)&63));b[k++]=(char)(0x80|(c&63));}}
 (*e)->ReleaseStringChars(e,s,p);b[k]=0;*len=k;return b;
 bad: (*e)->ReleaseStringChars(e,s,p);free(b);invalid(e);return NULL;
}
static bool pointer(JNIEnv *e,jobject o,LpPointerData *p){
 jlong id=number(e,o,"id"),buttons=number(e,o,"buttons"),pressure=number(e,o,"pressure");if(id<0||buttons<0||pressure<0){invalid(e);return false;}
 *p=(LpPointerData){.pointer_id=(uint64_t)id,.x=number(e,o,"x"),.y=number(e,o,"y"),.buttons=(uint64_t)buttons,.pressure=(uint64_t)pressure,.modifiers={flag(e,o,"shift"),flag(e,o,"control"),flag(e,o,"alt"),flag(e,o,"meta")}};return !(*e)->ExceptionCheck(e);
}
JNIEXPORT jbyteArray JNICALL Java_dev_lakeport_runtime_NativeWire_request0(JNIEnv *e,jclass cls,jobject r,jobject ev){
 (void)cls;LpByteBuf b;lp_buf_init(&b);bool ok=false;char *key=NULL,*code=NULL,*type=NULL;LpPointerData *contacts=NULL;
 jobject ep=object(e,r,"epoch","Ldev/lakeport/runtime/Wire2$Epoch;");jobject p=object(e,r,"payload","Ldev/lakeport/runtime/Wire2$Payload;");LpEpoch epoch;uint32_t seq,gen,serial;
 if(!word(e,ep,"owner",&epoch.owner)||!word(e,ep,"lifetime",&epoch.lifetime)||!word(e,ep,"reload",&epoch.reload)||!word(e,r,"transportSeq",&seq))goto done;
 size_t type_len;type=utf8(e,object(e,p,"type","Ljava/lang/String;"),&type_len);if(!type||strlen(type)!=type_len)goto done;
 if(!strcmp(type,"initialize"))ok=lp_req2_encode_initialize(epoch,seq,&b);
 else if(!strcmp(type,"drain"))ok=lp_req2_encode_drain(epoch,seq,&b);
 else if(!strcmp(type,"retire"))ok=lp_req2_encode_retire(epoch,seq,&b);
 else if(!strcmp(type,"ack")){uint32_t commit;if(word(e,p,"generation",&gen)&&word(e,p,"hostDeliveryCommit",&commit))ok=lp_req2_encode_ack(epoch,seq,gen,commit,&b);}
 else if(!strcmp(type,"named")){uint32_t message; jbyteArray a=object(e,p,"bytes","[B");
  if(!a||!word(e,p,"messageId",&message))goto done;
  jsize n=(*e)->GetArrayLength(e,a);jbyte *bytes=(*e)->GetByteArrayElements(e,a,NULL);if(!bytes)goto done;
  ok=lp_req2_encode_named(epoch,seq,message,(uint8_t *)bytes,(size_t)n,&b);
  (*e)->ReleaseByteArrayElements(e,a,bytes,JNI_ABORT);
 }
 else if(!strcmp(type,"presentationFailed")||!strcmp(type,"recoverHostInvariant")){
  if(!word(e,p,"generation",&gen))goto done;
  uint32_t nums[]={epoch.owner,epoch.lifetime,epoch.reload,seq,0,gen};
  LpRawRecord rec={.tag=!strcmp(type,"presentationFailed")?LP_TAG_PRES_FAILED:LP_TAG_RECOVER,.numbers=nums,.num_count=6};
  ok=lp_raw_encode(LP_SCHEMA_VERSION,&rec,1,&b);
 }
 else if(!strcmp(type,"capture")&&!ev){
  uint32_t comp,origin; jfieldID f=field(e,p,"kind","I");if(!f)goto done;
  jint kind=(*e)->GetIntField(e,p,f);f=field(e,p,"origin","I");if(!f)goto done;
  jint orig=(*e)->GetIntField(e,p,f);if(kind<0||kind>4||orig<0||orig>1)goto done;origin=(uint32_t)orig;
  size_t text_len=0;key=utf8(e,object(e,p,"text","Ljava/lang/String;"),&text_len);
  if(key&&word(e,p,"capturedGen",&gen)&&word(e,p,"serial",&serial)&&word(e,p,"compSeq",&comp))
   ok=lp_req2_encode_capture(epoch,seq,gen,serial,(uint32_t)kind,comp,origin,key,text_len,&b);
 }
 else if(!strcmp(type,"capture")&&ev){
  if(!word(e,p,"capturedGen",&gen)||!word(e,p,"serial",&serial))goto done;
  jfieldID f=field(e,ev,"kind","I");if(!f)goto done;jint kind=(*e)->GetIntField(e,ev,f);if(kind<0||kind>16)goto done;LpElementEvent event={.kind=(LpElementEventKind)kind};
  if(kind<=4){if(!pointer(e,object(e,ev,"pointer","Ldev/lakeport/runtime/NativeWire$Pointer;"),&event.data.pointer))goto done;}
  else if(kind==5||kind==6){key=utf8(e,object(e,ev,"key","Ljava/lang/String;"),&event.data.key.key_len);code=utf8(e,object(e,ev,"code","Ljava/lang/String;"),&event.data.key.code_len);if(!key||!code)goto done;LpPointerData mods;if(!pointer(e,object(e,ev,"pointer","Ldev/lakeport/runtime/NativeWire$Pointer;"),&mods))goto done;event.data.key.key=key;event.data.key.code=code;event.data.key.repeat=flag(e,ev,"repeat");event.data.key.modifiers=mods.modifiers;}
  else if(kind==9){event.data.scroll.x=number(e,ev,"x");event.data.scroll.y=number(e,ev,"y");event.data.scroll.delta_x=number(e,ev,"deltaX");event.data.scroll.delta_y=number(e,ev,"deltaY");}
  else if(kind>=10&&kind<=13){jobjectArray a=object(e,ev,"contacts","[Ldev/lakeport/runtime/NativeWire$Pointer;");if(!a)goto done;jsize n=(*e)->GetArrayLength(e,a);contacts=calloc((size_t)n+1,sizeof *contacts);if(!contacts)goto done;for(jsize i=0;i<n;i++){jobject item=(*e)->GetObjectArrayElement(e,a,i);bool valid=pointer(e,item,&contacts[i]);if(item)(*e)->DeleteLocalRef(e,item);if(!valid)goto done;}event.data.touch.contacts=contacts;event.data.touch.count=(size_t)n;}
  else if(kind>=14){jlong scale=number(e,ev,"scale");if(scale<0)goto done;event.data.gesture.x=number(e,ev,"x");event.data.gesture.y=number(e,ev,"y");event.data.gesture.delta_x=number(e,ev,"deltaX");event.data.gesture.delta_y=number(e,ev,"deltaY");event.data.gesture.scale=(uint64_t)scale;}
  if(!(*e)->ExceptionCheck(e))ok=lp_req2_encode_element_capture(epoch,seq,gen,serial,&event,&b);
 }
 done: free(key);free(code);free(type);free(contacts);jbyteArray out=NULL;if(ok&&b.len<=INT32_MAX&&!(*e)->ExceptionCheck(e)){out=(*e)->NewByteArray(e,(jsize)b.len);if(out)(*e)->SetByteArrayRegion(e,out,0,(jsize)b.len,(jbyte*)b.data);}else invalid(e);lp_buf_free(&b);return out;
}
/* Canonical decoders -> JVM DTOs. No modified UTF-8, JSON text, or wire reimplementation. */
static jstring string_span(JNIEnv *e,const char *s,size_t n){
 if((*e)->ExceptionCheck(e))return NULL;
 if(!s)return NULL;
 jbyteArray b=(*e)->NewByteArray(e,(jsize)n);if(!b)return NULL;
 if(n)(*e)->SetByteArrayRegion(e,b,0,(jsize)n,(const jbyte*)s);
 if(jni_cache_ensure(e)){
  jobject out=(*e)->NewObject(e,jni_cache.cls_String,jni_cache.mid_String_init,b,jni_cache.str_UTF8);
  (*e)->DeleteLocalRef(e,b);
  return out;
 }
 jclass c=(*e)->FindClass(e,"java/lang/String");
 jmethodID init=c?(*e)->GetMethodID(e,c,"<init>","([BLjava/lang/String;)V"):NULL;
 jstring encoding=(*e)->NewStringUTF(e,"UTF-8");
 jobject out=(c&&init&&encoding)?(*e)->NewObject(e,c,init,b,encoding):NULL;
 (*e)->DeleteLocalRef(e,b);if(encoding)(*e)->DeleteLocalRef(e,encoding);if(c)(*e)->DeleteLocalRef(e,c);return out;
}
static jbyteArray byte_array(JNIEnv *e,const uint8_t *s,size_t n){jbyteArray a=(*e)->NewByteArray(e,(jsize)n);if(a&&n)(*e)->SetByteArrayRegion(e,a,0,(jsize)n,(const jbyte*)s);return a;}
static jlongArray longs(JNIEnv *e,const jlong *p,size_t n){jlongArray a=(*e)->NewLongArray(e,(jsize)n);if(a)(*e)->SetLongArrayRegion(e,a,0,(jsize)n,p);return a;}
static jobject semantic(JNIEnv *e,const LpElementValue *v){
 if(!v||v->kind==LP_ELEMENT_NONE||v->kind==LP_ELEMENT_UNIT)return NULL;
 if(v->kind==LP_ELEMENT_STRING)return string_span(e,(const char*)v->as.span.ptr,v->as.span.len);
 bool cached=jni_cache_ensure(e);
 if(v->kind==LP_ELEMENT_INTEGER){
  size_t n=v->as.span.len;jbyteArray bytes=(*e)->NewByteArray(e,(jsize)n);if(!bytes)return NULL;
  for(size_t i=0;i<n;i++){jbyte x=(jbyte)v->as.span.ptr[n-1-i];(*e)->SetByteArrayRegion(e,bytes,(jsize)i,1,&x);}
  jclass c=cached?jni_cache.cls_BigInteger:(*e)->FindClass(e,"java/math/BigInteger");
  jmethodID init=cached?jni_cache.mid_BigInteger_init:(c?(*e)->GetMethodID(e,c,"<init>","(I[B)V"):NULL);
  jobject out=(c&&init)?(*e)->NewObject(e,c,init,(jint)1,bytes):NULL;
  if(out&&v->as.span.negative){
   jmethodID m=cached?jni_cache.mid_BigInteger_not:(*e)->GetMethodID(e,c,"not","()Ljava/math/BigInteger;");
   jobject neg=m?(*e)->CallObjectMethod(e,out,m):NULL;
   (*e)->DeleteLocalRef(e,out);out=neg;
  }
  (*e)->DeleteLocalRef(e,bytes);if(!cached&&c)(*e)->DeleteLocalRef(e,c);return out;
 }
 if(v->kind==LP_ELEMENT_BOOL||v->kind==LP_ELEMENT_TAG){
  bool boolean=v->kind==LP_ELEMENT_BOOL;
  if(cached){
   jobject o=boolean?(*e)->CallStaticObjectMethod(e,jni_cache.cls_Boolean,jni_cache.mid_Boolean_valueOf,(jboolean)v->as.boolean)
                    :(*e)->CallStaticObjectMethod(e,jni_cache.cls_Long,jni_cache.mid_Long_valueOf,(jlong)v->as.tag);
   (void)(*e)->ExceptionCheck(e);return o;
  }
  jclass c=(*e)->FindClass(e,boolean?"java/lang/Boolean":"java/lang/Long");
  jmethodID m=c?(*e)->GetStaticMethodID(e,c,"valueOf",boolean?"(Z)Ljava/lang/Boolean;":"(J)Ljava/lang/Long;"):NULL;
  jobject o=(c&&m)?(boolean?(*e)->CallStaticObjectMethod(e,c,m,(jboolean)v->as.boolean):(*e)->CallStaticObjectMethod(e,c,m,(jlong)v->as.tag)):NULL;
  (void)(*e)->ExceptionCheck(e);if(c)(*e)->DeleteLocalRef(e,c);return o;
 }
 jclass c=cached?jni_cache.cls_Object:(*e)->FindClass(e,"java/lang/Object");
 jobjectArray a=c?(*e)->NewObjectArray(e,(jsize)v->as.vector.count,c,NULL):NULL;
 if(!cached&&c)(*e)->DeleteLocalRef(e,c);
 for(size_t i=0;a&&i<v->as.vector.count&&!(*e)->ExceptionCheck(e);i++){jobject o=semantic(e,v->as.vector.items[i]);(*e)->SetObjectArrayElement(e,a,(jsize)i,o);if(o)(*e)->DeleteLocalRef(e,o);}return a;
}
static jobject code_to_dto(JNIEnv *,jclass,const LpDataCode *);
static jobject op_dto(JNIEnv *e,jclass c,const LpReplyOp *o){
 bool cached=jni_cache_ensure(e);
 jmethodID method=cached?jni_cache.mid_NW_op:(*e)->GetStaticMethodID(e,c,"op","(Ljava/lang/String;JZLjava/lang/Long;JLjava/lang/String;Ljava/lang/String;Ljava/lang/String;[Ljava/lang/Object;[Ljava/lang/Object;)Ldev/lakeport/runtime/Wire2$Op;");
 jobject parent=NULL;
 if(o->has_parent){
  if(cached){parent=(*e)->CallStaticObjectMethod(e,jni_cache.cls_Long,jni_cache.mid_Long_valueOf,(jlong)o->parent);(void)(*e)->ExceptionCheck(e);}
  else{jclass lc=(*e)->FindClass(e,"java/lang/Long");jmethodID value=lc?(*e)->GetStaticMethodID(e,lc,"valueOf","(J)Ljava/lang/Long;"):NULL;parent=(lc&&value)?(*e)->CallStaticObjectMethod(e,lc,value,(jlong)o->parent):NULL;(void)(*e)->ExceptionCheck(e);if(lc)(*e)->DeleteLocalRef(e,lc);}
 }
 jstring label=string_span(e,o->label,o->label_len),value=string_span(e,o->value,o->value_len),error=string_span(e,o->error,o->error_len);jobject props=semantic(e,o->element),policy=semantic(e,o->value_write);
 const char *name=lp_op_kind_name(o->kind);if(!name){invalid(e);return NULL;}jstring kind=(*e)->NewStringUTF(e,name);
 jobject out=method?(*e)->CallStaticObjectMethod(e,c,method,kind,(jlong)o->id,(jboolean)o->enabled,parent,(jlong)o->index,label,value,error,props,policy):NULL;(void)(*e)->ExceptionCheck(e);
 if(kind)(*e)->DeleteLocalRef(e,kind);
 if(policy)(*e)->DeleteLocalRef(e,policy);
 if(parent)(*e)->DeleteLocalRef(e,parent);
 if(label)(*e)->DeleteLocalRef(e,label);
 if(value)(*e)->DeleteLocalRef(e,value);
 if(error)(*e)->DeleteLocalRef(e,error);
 if(props)(*e)->DeleteLocalRef(e,props);
 return out;
}
JNIEXPORT jobject JNICALL Java_dev_lakeport_runtime_NativeWire_reply0(JNIEnv *e,jclass c,jbyteArray bytes){
 if(!bytes){invalid(e);return NULL;}jsize len=(*e)->GetArrayLength(e,bytes);jbyte *p=(*e)->GetByteArrayElements(e,bytes,NULL);if(!p)return NULL;
 LpReplyMessage m={0};char err[256];bool ok=lp_reply2_decode((uint8_t*)p,(size_t)len,&m,err,sizeof err);(*e)->ReleaseByteArrayElements(e,bytes,p,JNI_ABORT);
 if(!ok){invalid(e);return NULL;}LpReplyHeader *h=&m.header;
 bool cached=jni_cache_ensure(e);
 jlong n[]={h->outcome,h->no_commit_reason,h->epoch.owner,h->epoch.lifetime,h->epoch.reload,h->generation,h->host_delivery_commit,h->next_transport_seq,h->phase,h->released_through,h->held.present,h->held.commit_id,h->held.count,h->undispatched.present,h->undispatched.commit_id,h->undispatched.count,h->input_consumed,h->readiness};
 jlongArray a=longs(e,n,18);
 jmethodID factory=cached?jni_cache.mid_NW_message:(*e)->GetStaticMethodID(e,c,"message","([J)Ldev/lakeport/runtime/Wire2$Message;");
 jobject out=(a&&factory)?(*e)->CallStaticObjectMethod(e,c,factory,a):NULL;(void)(*e)->ExceptionCheck(e);if(a)(*e)->DeleteLocalRef(e,a);
 jmethodID add=cached?jni_cache.mid_NW_addOp:(*e)->GetStaticMethodID(e,c,"addOp","(Ldev/lakeport/runtime/Wire2$Message;Ldev/lakeport/runtime/Wire2$Op;)V");
 for(size_t i=0;out&&add&&i<m.op_count&&!(*e)->ExceptionCheck(e);i++){jobject o=op_dto(e,c,&m.ops[i]);(*e)->CallStaticVoidMethod(e,c,add,out,o);(void)(*e)->ExceptionCheck(e);if(o)(*e)->DeleteLocalRef(e,o);}
 jmethodID presented=cached?jni_cache.mid_NW_presented:(*e)->GetStaticMethodID(e,c,"presented","(Ldev/lakeport/runtime/Wire2$Message;JJ[B)V");
 for(size_t i=0;out&&presented&&i<m.presented_count&&!(*e)->ExceptionCheck(e);i++){LpPresented *v=&m.presented[i];jbyteArray b=byte_array(e,v->bytes,v->len);(*e)->CallStaticVoidMethod(e,c,presented,out,(jlong)v->commit_id,(jlong)v->index,b);(void)(*e)->ExceptionCheck(e);if(b)(*e)->DeleteLocalRef(e,b);}
 if(out&&m.has_metadata&&!(*e)->ExceptionCheck(e)){
  const LpReplyMetadata *md=&m.metadata;const LpDiagnostic *d=&md->diagnostic;const LpOldLive *v=&d->old_live;
  jlong fields[]={md->kind,md->disposition,md->legacy,md->has_diagnostic,d->category,d->detail,d->step,d->subject,d->tentative_index,v->graph_epoch,v->module_epoch,v->namespace_id,v->owner,v->index,v->generation};
  jlongArray ns=longs(e,fields,15);jobject code=code_to_dto(e,c,v->output_code);
  jmethodID method=cached?jni_cache.mid_NW_metadataDto:(*e)->GetStaticMethodID(e,c,"metadataDto","(Ldev/lakeport/runtime/Wire2$Message;[JLdev/lakeport/runtime/Wire2$Code;)V");
  if(method){(*e)->CallStaticVoidMethod(e,c,method,out,ns,code);}
  (void)(*e)->ExceptionCheck(e);
  if(ns)(*e)->DeleteLocalRef(e,ns);
  if(code)(*e)->DeleteLocalRef(e,code);
 }
 if(out&&m.has_app_info&&!(*e)->ExceptionCheck(e)){
  jbyteArray descriptor=byte_array(e,m.app_info.descriptor,m.app_info.descriptor_len);
  jmethodID method=cached?jni_cache.mid_NW_appInfoDto:(*e)->GetStaticMethodID(e,c,"appInfoDto","(Ldev/lakeport/runtime/Wire2$Message;J[B)V");
  if(method){(*e)->CallStaticVoidMethod(e,c,method,out,(jlong)m.app_info.mode,descriptor);}
  (void)(*e)->ExceptionCheck(e);
  if(descriptor)(*e)->DeleteLocalRef(e,descriptor);
 }
 lp_reply2_free(&m);return out;
}
JNIEXPORT jobject JNICALL Java_dev_lakeport_runtime_NativeWire_snapshot0(JNIEnv *e,jclass c,jbyteArray bytes){
 if(!bytes){invalid(e);return NULL;}jsize len=(*e)->GetArrayLength(e,bytes);jbyte *p=(*e)->GetByteArrayElements(e,bytes,NULL);if(!p)return NULL;LpSnapshot s={0};char err[256];bool ok=lp_snapshot_decode((uint8_t*)p,(size_t)len,&s,err,sizeof err);(*e)->ReleaseByteArrayElements(e,bytes,p,JNI_ABORT);if(!ok){invalid(e);return NULL;}
 bool cached=jni_cache_ensure(e);
 jlong n[]={s.host_epoch.owner,s.host_epoch.lifetime,s.host_epoch.reload,s.request_seq,s.generation,s.presentation_commit,s.app_commit,s.count,s.image_bytes};jlongArray a=longs(e,n,9);
 jclass bc=cached?jni_cache.cls_ByteArray:(*e)->FindClass(e,"[B");
 jobjectArray images=bc?(*e)->NewObjectArray(e,(jsize)s.image_count,bc,NULL):NULL;
 if(!cached&&bc)(*e)->DeleteLocalRef(e,bc);
 for(size_t i=0;images&&i<s.image_count;i++){jbyteArray b=byte_array(e,s.images[i].bytes,s.images[i].len);(*e)->SetObjectArrayElement(e,images,(jsize)i,b);if(b)(*e)->DeleteLocalRef(e,b);}
 jmethodID f=cached?jni_cache.mid_NW_snapshotDto:(*e)->GetStaticMethodID(e,c,"snapshotDto","([J[[B)Ldev/lakeport/runtime/Wire2$Snapshot;");
 jobject out=(a&&images&&f)?(*e)->CallStaticObjectMethod(e,c,f,a,images):NULL;(void)(*e)->ExceptionCheck(e);
 if(a){(*e)->DeleteLocalRef(e,a);}
 if(images){(*e)->DeleteLocalRef(e,images);}
 lp_snapshot_free(&s);return out;
}
static jobjectArray mirror_nodes(JNIEnv *e,jclass c,LpViewMirror *m){
 if(!m){invalid(e);return NULL;}
 bool cached=jni_cache_ensure(e);
 jclass nc=cached?jni_cache.cls_ViewMirrorNode:(*e)->FindClass(e,"dev/lakeport/runtime/ViewMirror$Node");
 jobjectArray out=nc?(*e)->NewObjectArray(e,(jsize)m->count,nc,NULL):NULL;
 if(!cached&&nc)(*e)->DeleteLocalRef(e,nc);
 if(!out)return NULL;
 jmethodID factory=cached?jni_cache.mid_NW_nodeDto:(*e)->GetStaticMethodID(e,c,"nodeDto","(JIJ[JZLjava/lang/String;Ljava/lang/String;Ljava/lang/String;[Ljava/lang/Object;)Ldev/lakeport/runtime/ViewMirror$Node;");
 if(!factory){(*e)->DeleteLocalRef(e,out);return NULL;}
 size_t index=0;
 for(size_t i=0;i<m->root_count+m->bucket_cap&&!(*e)->ExceptionCheck(e);i++){LpMirrorNode *n=NULL;
 if(i<m->root_count){for(size_t k=0;k<m->bucket_cap;k++)if(m->buckets[k]&&m->buckets[k]->id==m->root_ids[i]){n=m->buckets[k];break;}}else{n=m->buckets[i-m->root_count];if(n&&!n->has_parent)continue;}if(!n)continue;
 jlongArray children=(*e)->NewLongArray(e,(jsize)n->child_count);if(!children)break;
 if(n->child_count){
  jlong *tmp_ids=malloc(n->child_count*sizeof(jlong));
  if(tmp_ids){for(size_t j=0;j<n->child_count;j++)tmp_ids[j]=(jlong)n->children[j];(*e)->SetLongArrayRegion(e,children,0,(jsize)n->child_count,tmp_ids);free(tmp_ids);}
  else{for(size_t j=0;j<n->child_count;j++){jlong cid=(jlong)n->children[j];(*e)->SetLongArrayRegion(e,children,(jsize)j,1,&cid);}}
 }
 jstring label=string_span(e,n->label,n->label_len),value=string_span(e,n->value,n->value_len),error=string_span(e,n->error,n->error_len);jobject props=semantic(e,n->element);
 jobject node=(*e)->CallStaticObjectMethod(e,c,factory,(jlong)n->id,(jint)n->kind,n->has_parent?(jlong)n->parent_id:(jlong)-1,children,(jboolean)n->enabled,label,value,error,props);(void)(*e)->ExceptionCheck(e);
 (*e)->SetObjectArrayElement(e,out,(jsize)index++,node);
 if(node){(*e)->DeleteLocalRef(e,node);}
 (*e)->DeleteLocalRef(e,children);
 if(label)(*e)->DeleteLocalRef(e,label);
 if(value)(*e)->DeleteLocalRef(e,value);
 if(error)(*e)->DeleteLocalRef(e,error);
 if(props)(*e)->DeleteLocalRef(e,props);
 }return out;
}
JNIEXPORT jlongArray JNICALL Java_dev_lakeport_runtime_NativeWire_reject0(JNIEnv *e,jclass c,jbyteArray bytes){
 (void)c;if(!bytes){invalid(e);return NULL;}jbyte *p=(*e)->GetByteArrayElements(e,bytes,NULL);if(!p)return NULL;LpRejectX r;char err[256];bool ok=lp_rejectx_decode((uint8_t*)p,(size_t)(*e)->GetArrayLength(e,bytes),&r,err,sizeof err);(*e)->ReleaseByteArrayElements(e,bytes,p,JNI_ABORT);if(!ok){invalid(e);return NULL;}jlong n[]={r.kind,r.code,r.need_public,r.need_held,0,0};return longs(e,n,6);
}
/* Structural Raw and effect Data use independent admission budgets. Recursion is
 * bounded before allocation/child descent (512 Raw, 32 Data), including cycles.
 * Handle fields remain fixed-width; their Code shares the remaining depth. */
static LpDataTerm *term_from_dto(JNIEnv *,jobject,unsigned,unsigned,size_t,size_t);
static jobject term_to_dto(JNIEnv *,jclass,const LpDataTerm *);
JNIEXPORT jbyteArray JNICALL Java_dev_lakeport_runtime_NativeWire_rawEncode0(JNIEnv *e,jclass c,jlong schema,jobjectArray records){
 (void)c;if(!records||schema<0||schema>UINT32_MAX){invalid(e);return NULL;}
 LpRawFrame f={.schema_version=(uint32_t)schema};f.record_count=(size_t)(*e)->GetArrayLength(e,records);f.records=calloc(f.record_count+1,sizeof *f.records);if(!f.records){invalid(e);return NULL;}
 bool ok=true;for(size_t i=0;ok&&i<f.record_count;i++){
  jobject dto=(*e)->GetObjectArrayElement(e,records,(jsize)i);LpRawRecord *r=&f.records[i];ok=word(e,dto,"tag",&r->tag);if(!ok){if(dto)(*e)->DeleteLocalRef(e,dto);break;}
  jobject payload=object(e,dto,"payload","Ldev/lakeport/runtime/Wire2$Term;");if(payload){r->payload=term_from_dto(e,payload,1,LP_RAW_MAX_DEPTH,LP_RAW_MAX_BYTES,LP_RAW_MAX_BYTES);(*e)->DeleteLocalRef(e,payload);}if((*e)->ExceptionCheck(e)){ok=false;(*e)->DeleteLocalRef(e,dto);break;}
  jlongArray nums=object(e,dto,"numbers","[J");jobjectArray texts=object(e,dto,"texts","[Ljava/lang/String;");
  if(!nums||!texts){ok=false;break;}r->num_count=(size_t)(*e)->GetArrayLength(e,nums);r->text_count=(size_t)(*e)->GetArrayLength(e,texts);
  r->numbers=calloc(r->num_count+1,sizeof *r->numbers);r->texts=calloc(r->text_count+1,sizeof *r->texts);if(!r->numbers||!r->texts){ok=false;break;}
  for(size_t j=0;j<r->num_count;j++){jlong v;(*e)->GetLongArrayRegion(e,nums,(jsize)j,1,&v);if(v<0||v>UINT32_MAX){ok=false;break;}r->numbers[j]=(uint32_t)v;}
  for(size_t j=0;ok&&j<r->text_count;j++){jstring str=(*e)->GetObjectArrayElement(e,texts,(jsize)j);r->texts[j].str=utf8(e,str,&r->texts[j].len);if(!r->texts[j].str)ok=false;if(str)(*e)->DeleteLocalRef(e,str);}
  (*e)->DeleteLocalRef(e,dto);(*e)->DeleteLocalRef(e,nums);(*e)->DeleteLocalRef(e,texts);
 }
 LpByteBuf b;lp_buf_init(&b);ok=ok&&!(*e)->ExceptionCheck(e)&&lp_raw_encode((uint32_t)schema,f.records,f.record_count,&b);
 jbyteArray out=ok?byte_array(e,b.data,b.len):NULL;lp_buf_free(&b);lp_raw_frame_free(&f);if(!ok)invalid(e);return out;
}
JNIEXPORT jobject JNICALL Java_dev_lakeport_runtime_NativeWire_rawDecode0(JNIEnv *e,jclass c,jbyteArray bytes){
 if(!bytes){invalid(e);return NULL;}jbyte *p=(*e)->GetByteArrayElements(e,bytes,NULL);if(!p)return NULL;
 LpRawFrame f={0};char err[256];bool ok=lp_raw_decode((uint8_t*)p,(size_t)(*e)->GetArrayLength(e,bytes),&f,err,sizeof err);(*e)->ReleaseByteArrayElements(e,bytes,p,JNI_ABORT);if(!ok){invalid(e);return NULL;}
 bool cached=jni_cache_ensure(e);
 jclass rc=cached?jni_cache.cls_RawRecord:(*e)->FindClass(e,"dev/lakeport/runtime/Wire2$RawRecord");
 jmethodID ctor=cached?jni_cache.mid_NW_rawRecord:(*e)->GetStaticMethodID(e,c,"rawRecord","(J[J[Ljava/lang/String;Ldev/lakeport/runtime/Wire2$Term;)Ldev/lakeport/runtime/Wire2$RawRecord;");
 jobjectArray records=rc?(*e)->NewObjectArray(e,(jsize)f.record_count,rc,NULL):NULL;
 if(!cached&&rc)(*e)->DeleteLocalRef(e,rc);
 jclass sc=cached?jni_cache.cls_String:(*e)->FindClass(e,"java/lang/String");
 for(size_t i=0;records&&sc&&ctor&&i<f.record_count&&!(*e)->ExceptionCheck(e);i++){LpRawRecord *r=&f.records[i];jlongArray ns=(*e)->NewLongArray(e,(jsize)r->num_count);for(size_t j=0;j<r->num_count;j++){jlong n=r->numbers[j];(*e)->SetLongArrayRegion(e,ns,(jsize)j,1,&n);}
  jobjectArray ts=(*e)->NewObjectArray(e,(jsize)r->text_count,sc,NULL);for(size_t j=0;j<r->text_count;j++){jstring str=string_span(e,r->texts[j].str,r->texts[j].len);(*e)->SetObjectArrayElement(e,ts,(jsize)j,str);if(str)(*e)->DeleteLocalRef(e,str);}
  jobject payload=term_to_dto(e,c,r->payload);jobject dto=(*e)->CallStaticObjectMethod(e,c,ctor,(jlong)r->tag,ns,ts,payload);(void)(*e)->ExceptionCheck(e);if(payload)(*e)->DeleteLocalRef(e,payload);(*e)->SetObjectArrayElement(e,records,(jsize)i,dto);if(dto)(*e)->DeleteLocalRef(e,dto);(*e)->DeleteLocalRef(e,ns);(*e)->DeleteLocalRef(e,ts);
 }
 jmethodID factory=cached?jni_cache.mid_NW_rawFrame:(*e)->GetStaticMethodID(e,c,"rawFrame","(J[Ldev/lakeport/runtime/Wire2$RawRecord;)Ldev/lakeport/runtime/Wire2$RawFrame;");
 jobject out=(records&&factory)?(*e)->CallStaticObjectMethod(e,c,factory,(jlong)f.schema_version,records):NULL;(void)(*e)->ExceptionCheck(e);
 if(records){(*e)->DeleteLocalRef(e,records);}
 if(!cached&&sc){(*e)->DeleteLocalRef(e,sc);}
 lp_raw_frame_free(&f);return out;
}
/* Data trees are projected directly; framing, bounds and canonicality belong to lp_data_*. */
static const char *code_names[]={"unit","bool","nat","int","string","bytes","prod","sum","list","option","handle","named"};
static const char *term_names[]={"unit","bool","bool","nat","int","int","string","bytes","pair","left","right","nil","cons","none","some","handle","ctor"};
static int dto_tag(JNIEnv *e,jobject o,const char **names,int count){size_t n=0;char *tag=utf8(e,object(e,o,"tag","Ljava/lang/String;"),&n);if(!tag)return -1;int out=-1;for(int i=0;i<count;i++)if(strlen(names[i])==n&&!memcmp(names[i],tag,n)){out=i;break;}free(tag);return out;}
static jbyteArray nat_bytes(JNIEnv *e,jobject value){
 if((*e)->ExceptionCheck(e)){return NULL;}
 if(!value){invalid(e);return NULL;}
 if(jni_cache_ensure(e)){
  jbyteArray a=(*e)->CallStaticObjectMethod(e,jni_cache.cls_NativeWire,jni_cache.mid_NW_natBytes,value);
  (void)(*e)->ExceptionCheck(e);return a;
 }
 jclass c=(*e)->FindClass(e,"dev/lakeport/runtime/NativeWire");jmethodID m=c?(*e)->GetStaticMethodID(e,c,"natBytes","(Ljava/math/BigInteger;)[B"):NULL;jbyteArray a=(c&&m)?(*e)->CallStaticObjectMethod(e,c,m,value):NULL;(void)(*e)->ExceptionCheck(e);if(c)(*e)->DeleteLocalRef(e,c);return a;
}
static bool nat_fixed(JNIEnv *e,jobject value,uint8_t *out,uint8_t *len){jbyteArray a=nat_bytes(e,value);if(!a)return false;jsize n=(*e)->GetArrayLength(e,a);if((size_t)n>LP_DATA_MAX_NAT_BYTES){(*e)->DeleteLocalRef(e,a);invalid(e);return false;}(*e)->GetByteArrayRegion(e,a,0,n,(jbyte*)out);*len=(uint8_t)n;(*e)->DeleteLocalRef(e,a);return !(*e)->ExceptionCheck(e);}
static uint8_t *nat_owned(JNIEnv *e,jobject value,size_t *len,size_t max_bytes){jbyteArray a=nat_bytes(e,value);if(!a)return NULL;jsize n=(*e)->GetArrayLength(e,a);if((size_t)n>max_bytes){(*e)->DeleteLocalRef(e,a);invalid(e);return NULL;}uint8_t *p=calloc((size_t)n+1,1);if(p)(*e)->GetByteArrayRegion(e,a,0,n,(jbyte*)p);else invalid(e);*len=(size_t)n;(*e)->DeleteLocalRef(e,a);return p;}
static LpDataCode *code_from_dto(JNIEnv *e,jobject dto,unsigned depth,unsigned max_depth){if((*e)->ExceptionCheck(e)||!dto||depth>max_depth){invalid(e);return NULL;}int tag=dto_tag(e,dto,code_names,12);if(tag<0){invalid(e);return NULL;}LpDataCode *c=calloc(1,sizeof *c);if(!c){invalid(e);return NULL;}c->tag=(LpCodeTag)tag;
 if(tag>=6&&tag<=10){jobject a=object(e,dto,"a","Ldev/lakeport/runtime/Wire2$Code;");c->a=code_from_dto(e,a,depth+1,max_depth);if(a)(*e)->DeleteLocalRef(e,a);}
 if(tag==6||tag==7){jobject b=object(e,dto,"b","Ldev/lakeport/runtime/Wire2$Code;");c->b=code_from_dto(e,b,depth+1,max_depth);if(b)(*e)->DeleteLocalRef(e,b);}
 if(tag==11){jobject id=object(e,dto,"id","Ljava/math/BigInteger;");nat_fixed(e,id,c->named_le,&c->named_len);if(id)(*e)->DeleteLocalRef(e,id);}return c;
}
static LpDataTerm *term_from_dto(JNIEnv *e,jobject dto,unsigned depth,unsigned max_depth,size_t max_nat_bytes,size_t max_blob_bytes){if((*e)->ExceptionCheck(e)||!dto||depth>max_depth){invalid(e);return NULL;}int tag=dto_tag(e,dto,term_names,17);if(tag<0){invalid(e);return NULL;}LpDataTerm *t=calloc(1,sizeof *t);if(!t){invalid(e);return NULL;}t->tag=(LpTermTag)tag;
 if(tag==1)t->tag=flag(e,dto,"value")?LP_TERM_BOOL_TRUE:LP_TERM_BOOL_FALSE;
 if(tag==3||tag==4){jobject n=object(e,dto,"n","Ljava/math/BigInteger;");if(!n){invalid(e);return t;}if(tag==4){bool cached=jni_cache_ensure(e);jclass bi=cached?jni_cache.cls_BigInteger:(*e)->GetObjectClass(e,n);jmethodID sign=cached?jni_cache.mid_BigInteger_signum:(*e)->GetMethodID(e,bi,"signum","()I");jint signum=(*e)->CallIntMethod(e,n,sign);(void)(*e)->ExceptionCheck(e);if(signum<0){jmethodID neg=cached?jni_cache.mid_BigInteger_not:(*e)->GetMethodID(e,bi,"not","()Ljava/math/BigInteger;");jobject mag=(*e)->CallObjectMethod(e,n,neg);(void)(*e)->ExceptionCheck(e);t->tag=LP_TERM_INT_NEG_M1;t->nat_le=nat_owned(e,mag,&t->nat_len,max_nat_bytes);if(mag)(*e)->DeleteLocalRef(e,mag);}else t->nat_le=nat_owned(e,n,&t->nat_len,max_nat_bytes);if(!cached&&bi)(*e)->DeleteLocalRef(e,bi);}else t->nat_le=nat_owned(e,n,&t->nat_len,max_nat_bytes);if(n)(*e)->DeleteLocalRef(e,n);}
 if(tag==6){jstring str=object(e,dto,"s","Ljava/lang/String;");t->blob=(uint8_t*)utf8(e,str,&t->blob_len);if(str)(*e)->DeleteLocalRef(e,str);if(t->blob_len>max_blob_bytes)invalid(e);}
 if(tag==7){jbyteArray a=object(e,dto,"bytes","[B");if(!a){invalid(e);return t;}t->blob_len=(size_t)(*e)->GetArrayLength(e,a);if(t->blob_len>max_blob_bytes){(*e)->DeleteLocalRef(e,a);invalid(e);return t;}t->blob=calloc(t->blob_len+1,1);if(t->blob)(*e)->GetByteArrayRegion(e,a,0,(jsize)t->blob_len,(jbyte*)t->blob);else invalid(e);(*e)->DeleteLocalRef(e,a);}
 if(tag==8||tag==9||tag==10||tag==12||tag==14||tag==16){jobject a=object(e,dto,"a","Ldev/lakeport/runtime/Wire2$Term;");t->a=term_from_dto(e,a,depth+1,max_depth,max_nat_bytes,max_blob_bytes);if(a)(*e)->DeleteLocalRef(e,a);}
 if(tag==8||tag==12){jobject b=object(e,dto,"b","Ldev/lakeport/runtime/Wire2$Term;");t->b=term_from_dto(e,b,depth+1,max_depth,max_nat_bytes,max_blob_bytes);if(b)(*e)->DeleteLocalRef(e,b);}
 if(tag==15){jobject h=object(e,dto,"h","Ldev/lakeport/runtime/Wire2$Handle;");const char *ns[]={"graphEpoch","moduleEpoch","namespaceId","owner","index","generation"};for(int i=0;i<6;i++){jobject n=object(e,h,ns[i],"Ljava/math/BigInteger;");nat_fixed(e,n,t->h_nats[i],&t->h_lens[i]);if(n)(*e)->DeleteLocalRef(e,n);}jobject code=object(e,h,"outputCode","Ldev/lakeport/runtime/Wire2$Code;");t->h_code=code_from_dto(e,code,depth+1,max_depth);if(code)(*e)->DeleteLocalRef(e,code);if(h)(*e)->DeleteLocalRef(e,h);}
 if(tag==16){jobject id=object(e,dto,"id","Ljava/math/BigInteger;");t->nat_le=nat_owned(e,id,&t->nat_len,max_nat_bytes);if(id)(*e)->DeleteLocalRef(e,id);id=object(e,dto,"ctorTag","Ljava/math/BigInteger;");t->nat2_le=nat_owned(e,id,&t->nat2_len,max_nat_bytes);if(id)(*e)->DeleteLocalRef(e,id);}return t;
}
/* Iterative postorder DTO projection also handles standalone metadata Code depth.
 * This visits an already decoded C tree; it does not parse or validate grammar. */
static jobject code_to_dto(JNIEnv *e,jclass c,const LpDataCode *root){
 if(!root)return NULL;
 typedef struct {const LpDataCode *v;unsigned phase;jobject a,b;} Frame;
 size_t count=1,cap=64;Frame *stack=calloc(cap,sizeof *stack);if(!stack){invalid(e);return NULL;}stack[0].v=root;
 bool cached=jni_cache_ensure(e);
 jmethodID factory=cached?jni_cache.mid_NW_codeDto:(*e)->GetStaticMethodID(e,c,"codeDto","(ILdev/lakeport/runtime/Wire2$Code;Ldev/lakeport/runtime/Wire2$Code;[B)Ldev/lakeport/runtime/Wire2$Code;");
 jobject result=NULL;
 while(count&&factory&&!(*e)->ExceptionCheck(e)){
  Frame *f=&stack[count-1];const LpDataCode *child=NULL;
  if(f->phase==0){f->phase=1;child=f->v->a;}
  else if(f->phase==1){f->phase=2;child=f->v->b;}
  else {
   jbyteArray id=byte_array(e,f->v->named_bytes?f->v->named_bytes:f->v->named_le,f->v->named_bytes?f->v->named_bytes_len:f->v->named_len);
   result=(*e)->CallStaticObjectMethod(e,c,factory,(jint)f->v->tag,f->a,f->b,id);(void)(*e)->ExceptionCheck(e);
   if(id)(*e)->DeleteLocalRef(e,id);
   if(f->a)(*e)->DeleteLocalRef(e,f->a);
   if(f->b)(*e)->DeleteLocalRef(e,f->b);
   count--;
   if(count){Frame *parent=&stack[count-1];if(parent->phase==1)parent->a=result;else parent->b=result;result=NULL;}
   continue;
  }
  if(child){
   if(count==cap){if(cap>SIZE_MAX/2/sizeof *stack){invalid(e);break;}size_t next=cap*2;Frame *grown=realloc(stack,next*sizeof *stack);if(!grown){invalid(e);break;}stack=grown;cap=next;}
   stack[count++]=(Frame){.v=child};
  }
 }
 if((*e)->ExceptionCheck(e)){for(size_t i=0;i<count;i++){if(stack[i].a)(*e)->DeleteLocalRef(e,stack[i].a);if(stack[i].b)(*e)->DeleteLocalRef(e,stack[i].b);}if(result)(*e)->DeleteLocalRef(e,result);result=NULL;}
 free(stack);return result;
}
static jobject term_to_dto(JNIEnv *e,jclass c,const LpDataTerm *v){
 if(!v)return NULL;
 bool cached=jni_cache_ensure(e);
 jobject a=term_to_dto(e,c,v->a),b=term_to_dto(e,c,v->b);
 jbyteArray n=byte_array(e,v->nat_le,v->nat_len),n2=byte_array(e,v->nat2_le,v->nat2_len),blob=byte_array(e,v->blob,v->blob_len);
 jclass bc=cached?jni_cache.cls_ByteArray:(*e)->FindClass(e,"[B");
 jobjectArray hn=bc?(*e)->NewObjectArray(e,6,bc,NULL):NULL;
 if(!cached&&bc)(*e)->DeleteLocalRef(e,bc);
 for(int i=0;hn&&i<6;i++){jbyteArray val=byte_array(e,v->h_nats[i],v->h_lens[i]);(*e)->SetObjectArrayElement(e,hn,i,val);if(val)(*e)->DeleteLocalRef(e,val);}
 jobject code=code_to_dto(e,c,v->h_code);
 jmethodID m=cached?jni_cache.mid_NW_termDto:(*e)->GetStaticMethodID(e,c,"termDto","(I[B[B[BLdev/lakeport/runtime/Wire2$Term;Ldev/lakeport/runtime/Wire2$Term;[[BLdev/lakeport/runtime/Wire2$Code;)Ldev/lakeport/runtime/Wire2$Term;");
 jobject out=(hn&&m)?(*e)->CallStaticObjectMethod(e,c,m,(jint)v->tag,n,n2,blob,a,b,hn,code):NULL;(void)(*e)->ExceptionCheck(e);
 jobject refs[]={a,b,n,n2,blob,hn,code};for(int i=0;i<7;i++)if(refs[i])(*e)->DeleteLocalRef(e,refs[i]);return out;
}
static void data_error(JNIEnv *e,jclass c,const char *reason){
 if((*e)->ExceptionCheck(e))return;
 bool cached=jni_cache_ensure(e);
 jmethodID m=cached?jni_cache.mid_NW_dataError:(*e)->GetStaticMethodID(e,c,"dataError","(Ljava/lang/String;)V");
 jstring str=(*e)->NewStringUTF(e,reason);
 if(m&&str){(*e)->CallStaticVoidMethod(e,c,m,str);}
 (void)(*e)->ExceptionCheck(e);
 if(str)(*e)->DeleteLocalRef(e,str);
}
JNIEXPORT jbyteArray JNICALL Java_dev_lakeport_runtime_NativeWire_dataEncode0(JNIEnv *e,jclass c,jobject epoch,jobject code,jobject term,jint cap){(void)c;LpDataPayload p={0};bool ok=nat_fixed(e,epoch,p.module_epoch_le,&p.module_epoch_len);p.code=code_from_dto(e,code,1,LP_DATA_MAX_DEPTH);p.term=term_from_dto(e,term,1,LP_DATA_MAX_DEPTH,LP_DATA_MAX_NAT_BYTES,LP_DATA_MAX_BYTES);LpByteBuf b;lp_buf_init(&b);char err[256]="data.invalidDTO";ok=ok&&!(*e)->ExceptionCheck(e)&&lp_data_encode(&p,&b,err,sizeof err);
 if(ok&&(cap<0||b.len>(size_t)cap)){ok=false;strcpy(err,"data.tooLarge");}
 if(!ok)data_error(e,c,err);
 jbyteArray out=ok?byte_array(e,b.data,b.len):NULL;
 lp_buf_free(&b);lp_data_payload_free(&p);if(!ok)invalid(e);return out;}
JNIEXPORT jobject JNICALL Java_dev_lakeport_runtime_NativeWire_dataDecode0(JNIEnv *e,jclass c,jbyteArray bytes,jint cap){
 if(!bytes||cap<0||(*e)->GetArrayLength(e,bytes)>cap){data_error(e,c,"data.tooLarge");return NULL;}
 jbyte *b=(*e)->GetByteArrayElements(e,bytes,NULL);if(!b)return NULL;
 LpDataPayload p={0};char err[256];bool ok=lp_data_decode((uint8_t*)b,(size_t)(*e)->GetArrayLength(e,bytes),&p,err,sizeof err);(*e)->ReleaseByteArrayElements(e,bytes,b,JNI_ABORT);
 if(!ok){data_error(e,c,err);return NULL;}
 bool cached=jni_cache_ensure(e);
 jbyteArray epoch=byte_array(e,p.module_epoch_le,p.module_epoch_len);jobject code=code_to_dto(e,c,p.code),term=term_to_dto(e,c,p.term);
 jmethodID m=cached?jni_cache.mid_NW_dataDto:(*e)->GetStaticMethodID(e,c,"dataDto","([BLdev/lakeport/runtime/Wire2$Code;Ldev/lakeport/runtime/Wire2$Term;)Ldev/lakeport/runtime/Wire2$DataPayload;");
 jobject out=m?(*e)->CallStaticObjectMethod(e,c,m,epoch,code,term):NULL;(void)(*e)->ExceptionCheck(e);
 if(epoch){(*e)->DeleteLocalRef(e,epoch);}
 if(code){(*e)->DeleteLocalRef(e,code);}
 if(term){(*e)->DeleteLocalRef(e,term);}
 lp_data_payload_free(&p);return out;
}
JNIEXPORT jlong JNICALL Java_dev_lakeport_runtime_NativeWire_rawFrameExtent0(JNIEnv *e,jclass c,jbyteArray bytes){(void)c;if(!bytes){invalid(e);return -1;}jbyte *b=(*e)->GetByteArrayElements(e,bytes,NULL);if(!b)return -1;int64_t n=lp_raw_frame_extent((uint8_t*)b,(size_t)(*e)->GetArrayLength(e,bytes));(*e)->ReleaseByteArrayElements(e,bytes,b,JNI_ABORT);return (jlong)n;}

/* Public authority is a never-reused integer ID.
 * mirrors_mutex protects ONLY C mirror table lookups/clones/swaps — NEVER held across
 * JNI Java allocations, GetByteArrayElements, or Java callbacks (avoids GC safepoint
 * deadlocks and priority inversion). */
static pthread_mutex_t mirrors_mutex = PTHREAD_MUTEX_INITIALIZER;
typedef struct MirrorEntry { jlong id; uint64_t version; LpViewMirror mirror; struct MirrorEntry *next; } MirrorEntry;
static MirrorEntry *mirrors;
static uint64_t mirror_next = 1;
static void mirror_lock(void) { pthread_mutex_lock(&mirrors_mutex); }
static void mirror_unlock(void) { pthread_mutex_unlock(&mirrors_mutex); }
static MirrorEntry *mirror_find(jlong id) { for (MirrorEntry *p = mirrors; p; p = p->next) if (p->id == id) return p; return NULL; }

JNIEXPORT jlong JNICALL Java_dev_lakeport_runtime_NativeWire_mirrorOpen(JNIEnv *e, jclass c) {
 (void)c;
 MirrorEntry *p = calloc(1, sizeof *p);
 if (!p) { invalid(e); return 0; }
 mirror_lock();
 if (mirror_next > (uint64_t)INT64_MAX) {
  mirror_unlock();
  free(p);
  invalid(e);
  return 0;
 }
 p->id = (jlong)mirror_next++;
 p->version = 0;
 lp_mirror_init(&p->mirror);
 p->next = mirrors;
 mirrors = p;
 jlong out_id = p->id;
 mirror_unlock();
 return out_id;
}

JNIEXPORT void JNICALL Java_dev_lakeport_runtime_NativeWire_mirrorClose(JNIEnv *e, jclass c, jlong id) {
 (void)c;
 mirror_lock();
 MirrorEntry **link = &mirrors;
 while (*link && (*link)->id != id) link = &(*link)->next;
 MirrorEntry *p = *link;
 if (p) *link = p->next;
 mirror_unlock();
 if (p) {
  lp_mirror_free(&p->mirror);
  free(p);
 } else {
  invalid(e);
 }
}

JNIEXPORT jobjectArray JNICALL Java_dev_lakeport_runtime_NativeWire_mirrorInstall(JNIEnv *e, jclass c, jlong id, jbyteArray b, jboolean reset) {
 if (!b) { invalid(e); return NULL; }
 /* 1. Decode reply bytes from Java completely OUTSIDE mirrors_mutex. */
 jsize len = (*e)->GetArrayLength(e, b);
 jbyte *raw = (*e)->GetByteArrayElements(e, b, NULL);
 if (!raw) return NULL;
 LpReplyMessage reply = {0};
 char err[256];
 bool ok = lp_reply2_decode((uint8_t *)raw, (size_t)len, &reply, err, sizeof err);
 (*e)->ReleaseByteArrayElements(e, b, raw, JNI_ABORT);
 if (!ok) { invalid(e); return NULL; }

 /* 2. Clone existing C mirror under brief mutex critical section (no JNI!). */
 LpViewMirror next;
 lp_mirror_init(&next);
 uint64_t base_version = 0;
 bool found = false;
 mirror_lock();
 MirrorEntry *p = mirror_find(id);
 if (p) {
  found = true;
  base_version = p->version;
  ok = reset || lp_mirror_clone(&next, &p->mirror, err, sizeof err);
 } else {
  ok = false;
 }
 mirror_unlock();

 if (!found || !ok) {
  lp_reply2_free(&reply);
  lp_mirror_free(&next);
  invalid(e);
  return NULL;
 }

 /* 3. Apply reply ops to C mirror clone completely OUTSIDE mirrors_mutex. */
 ok = lp_mirror_install_reply(&next, &reply, reset, err, sizeof err);
 lp_reply2_free(&reply);
 if (!ok) {
  lp_mirror_free(&next);
  invalid(e);
  return NULL;
 }

 /* 4. Project C mirror snapshot to Java DTOs completely OUTSIDE mirrors_mutex. */
 jobjectArray projected = mirror_nodes(e, c, &next);
 if (!projected || (*e)->ExceptionCheck(e)) {
  if (projected) (*e)->DeleteLocalRef(e, projected);
  lp_mirror_free(&next);
  invalid(e);
  return NULL;
 }

 /* 5. Commit new C mirror under brief mutex critical section and free old outside lock. */
 LpViewMirror old_mirror;
 lp_mirror_init(&old_mirror);
 bool committed = false;
 mirror_lock();
 p = mirror_find(id);
 if (p && p->version == base_version) {
  old_mirror = p->mirror;
  p->mirror = next;
  p->version++;
  committed = true;
 }
 mirror_unlock();

 if (!committed) {
  lp_mirror_free(&next);
  (*e)->DeleteLocalRef(e, projected);
  invalid(e);
  return NULL;
 }
 lp_mirror_free(&old_mirror);
 return projected;
}

JNIEXPORT jobjectArray JNICALL Java_dev_lakeport_runtime_NativeWire_mirrorNodes(JNIEnv *e, jclass c, jlong id) {
 /* Clone C mirror under brief mutex critical section, then project JNI DTOs outside lock. */
 LpViewMirror snapshot;
 lp_mirror_init(&snapshot);
 char err[256];
 bool ok = false;
 mirror_lock();
 MirrorEntry *p = mirror_find(id);
 if (p) ok = lp_mirror_clone(&snapshot, &p->mirror, err, sizeof err);
 mirror_unlock();
 if (!ok) {
  lp_mirror_free(&snapshot);
  invalid(e);
  return NULL;
 }
 jobjectArray out = mirror_nodes(e, c, &snapshot);
 lp_mirror_free(&snapshot);
 return out;
}

JNIEXPORT void JNICALL Java_dev_lakeport_runtime_NativeWire_mirrorObserve(JNIEnv *e, jclass c, jlong id, jlong node, jlong gen, jstring text) {
 (void)c;
 size_t len = 0;
 char *b = utf8(e, text, &len);
 if (!b) return;
 char err[256];
 mirror_lock();
 MirrorEntry *p = mirror_find(id);
 bool ok = p && node >= 0 && node <= UINT32_MAX && gen >= 0 && gen <= UINT32_MAX &&
  lp_mirror_observe_input(&p->mirror, (uint32_t)node, (uint32_t)gen, (uint8_t *)b, len, err, sizeof err);
 if (ok) p->version++;
 mirror_unlock();
 free(b);
 if (!ok) invalid(e);
}

static void style_cache_clear(void);

/* Owning frames share the canonical mirror capability registry above. */
#include "native_style_jni.inc"

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm, void *reserved) {
 (void)reserved;
 JNIEnv *e = NULL;
 if ((*vm)->GetEnv(vm, (void **)&e, JNI_VERSION_1_6) != JNI_OK || !e) return JNI_ERR;
 (void)jni_cache_ensure(e);
 return JNI_VERSION_1_6;
}

JNIEXPORT void JNICALL JNI_OnUnload(JavaVM *vm, void *reserved) {
 (void)reserved;
 style_cache_clear();
 JNIEnv *e = NULL;
 if ((*vm)->GetEnv(vm, (void **)&e, JNI_VERSION_1_6) == JNI_OK && e) {
  JniCache old;
  memset(&old, 0, sizeof(old));
  pthread_mutex_lock(&jni_cache_mutex);
  if (atomic_load_explicit(&jni_cache_ready, memory_order_relaxed)) {
   old = jni_cache;
   memset(&jni_cache, 0, sizeof(jni_cache));
   atomic_store_explicit(&jni_cache_ready, false, memory_order_release);
  }
  pthread_mutex_unlock(&jni_cache_mutex);
  jni_cache_destroy_struct(e, &old);
 }
}
