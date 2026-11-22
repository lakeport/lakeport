/* Direct owned JNI projection. The capability is retained across the full copy. */
static _Thread_local jint pj_budget=-1;
static bool pj_allow(JNIEnv *e){
 if((*e)->ExceptionCheck(e))return false;
 if(pj_budget<0)return true;
 if(pj_budget>0){pj_budget--;return true;}
 jclass c=atomic_load_explicit(&jni_cache_ready,memory_order_acquire)?jni_cache.cls_OOM:NULL;
 if(c){(*e)->ThrowNew(e,c,"injected projection allocation/reference failure");return false;}
 c=(*e)->FindClass(e,"java/lang/OutOfMemoryError");
 if(c){(*e)->ThrowNew(e,c,"injected projection allocation/reference failure");(*e)->DeleteLocalRef(e,c);}
 return false;
}
static jobjectArray pj_array_cls(JNIEnv *e,size_t count,jclass cached_cls,const char *fallback_name){
 if(!pj_allow(e))return NULL;
 if(count>INT32_MAX){invalid(e);return NULL;}
 if(cached_cls)return (*e)->NewObjectArray(e,(jsize)count,cached_cls,NULL);
 jclass c=(*e)->FindClass(e,fallback_name);if(!c)return NULL;
 jobjectArray a=(*e)->NewObjectArray(e,(jsize)count,c,NULL);(*e)->DeleteLocalRef(e,c);return a;
}
static jobjectArray pj_array_str(JNIEnv *e,size_t count){
 return pj_array_cls(e,count,atomic_load_explicit(&jni_cache_ready,memory_order_acquire)?jni_cache.cls_String:NULL,"java/lang/String");
}
static jobjectArray pj_array_obj(JNIEnv *e,size_t count){
 return pj_array_cls(e,count,atomic_load_explicit(&jni_cache_ready,memory_order_acquire)?jni_cache.cls_Object:NULL,"java/lang/Object");
}
static jobjectArray pj_array_rec(JNIEnv *e,size_t count){
 return pj_array_cls(e,count,atomic_load_explicit(&jni_cache_ready,memory_order_acquire)?jni_cache.cls_NFS_Record:NULL,"dev/lakeport/runtime/NativeFrameSnapshot$Record");
}
static jstring pj_ascii(JNIEnv *e,const char *literal){
 if((*e)->ExceptionCheck(e)||!literal)return NULL;
 return (*e)->NewStringUTF(e,literal);
}
static bool pj_set(JNIEnv *e,jobjectArray a,size_t i,jobject x){
 if((*e)->ExceptionCheck(e))return false;
 (*e)->SetObjectArrayElement(e,a,(jsize)i,x);if(x)(*e)->DeleteLocalRef(e,x);return !(*e)->ExceptionCheck(e);
}
static jobject pj_box_fallback(JNIEnv *e,const char *type,const char *sig,jvalue v){
 jclass c=(*e)->FindClass(e,type);if(!c)return NULL;
 jmethodID m=(*e)->GetStaticMethodID(e,c,"valueOf",sig);
 jobject r=m?(*e)->CallStaticObjectMethodA(e,c,m,&v):NULL;
 (void)(*e)->ExceptionCheck(e);(*e)->DeleteLocalRef(e,c);return r;
}
static jobject pj_int(JNIEnv *e,jlong v){
 if(!pj_allow(e))return NULL;
 if(atomic_load_explicit(&jni_cache_ready,memory_order_acquire)){
  jobject r=(*e)->CallStaticObjectMethod(e,jni_cache.cls_Long,jni_cache.mid_Long_valueOf,v);
  (void)(*e)->ExceptionCheck(e);return r;
 }
 return pj_box_fallback(e,"java/lang/Long","(J)Ljava/lang/Long;",(jvalue){.j=v});
}
static jobject pj_real(JNIEnv *e,double v){
 if(!pj_allow(e))return NULL;
 if(atomic_load_explicit(&jni_cache_ready,memory_order_acquire)){
  jobject r=(*e)->CallStaticObjectMethod(e,jni_cache.cls_Double,jni_cache.mid_Double_valueOf,(jdouble)v);
  (void)(*e)->ExceptionCheck(e);return r;
 }
 return pj_box_fallback(e,"java/lang/Double","(D)Ljava/lang/Double;",(jvalue){.d=v});
}
static jobject pj_bool(JNIEnv *e,bool v){
 if(!pj_allow(e))return NULL;
 if(atomic_load_explicit(&jni_cache_ready,memory_order_acquire)){
  jobject r=(*e)->CallStaticObjectMethod(e,jni_cache.cls_Boolean,jni_cache.mid_Boolean_valueOf,(jboolean)v);
  (void)(*e)->ExceptionCheck(e);return r;
 }
 return pj_box_fallback(e,"java/lang/Boolean","(Z)Ljava/lang/Boolean;",(jvalue){.z=v});
}
static _Thread_local int64_t pj_node;
static _Thread_local int pj_slot;
static jobject pj_gradient(JNIEnv *e,const LpPreciseGradient *v){
 if(!v || !pj_allow(e))return NULL;
 if(atomic_load_explicit(&jni_cache_ready,memory_order_acquire)){
  return (*e)->NewObject(e,jni_cache.cls_NFS_GradientRef,jni_cache.mid_NFS_GradientRef_init,(jlong)pj_node,(jint)pj_slot);
 }
 jclass c=(*e)->FindClass(e,"dev/lakeport/runtime/NativeFrameSnapshot$GradientRef");
 if(!c)return NULL;
 jmethodID m=(*e)->GetMethodID(e,c,"<init>","(JI)V");
 jobject out=m?(*e)->NewObject(e,c,m,(jlong)pj_node,(jint)pj_slot):NULL;
 (*e)->DeleteLocalRef(e,c);return out;
}
static jobject pj_record(JNIEnv *e,jobjectArray names,jobjectArray values){
 if(!pj_allow(e))return NULL;
 if(atomic_load_explicit(&jni_cache_ready,memory_order_acquire)){
  jobject r=(*e)->CallStaticObjectMethod(e,jni_cache.cls_NativeFrameSnapshot,jni_cache.mid_NFS_record,names,values);
  (void)(*e)->ExceptionCheck(e);return r;
 }
 jclass c=(*e)->FindClass(e,"dev/lakeport/runtime/NativeFrameSnapshot");if(!c)return NULL;
 jmethodID m=(*e)->GetStaticMethodID(e,c,"record","([Ljava/lang/String;[Ljava/lang/Object;)Ldev/lakeport/runtime/NativeFrameSnapshot$Record;");
 jobject r=m?(*e)->CallStaticObjectMethod(e,c,m,names,values):NULL;
 (void)(*e)->ExceptionCheck(e);(*e)->DeleteLocalRef(e,c);return r;
}
#include "native_frame_projection_generated.inc"
JNIEXPORT jobject JNICALL NS(project0)(JNIEnv *e,jclass c,jlong id,jint budget){
 (void)c;(void)jni_cache_ensure(e);pj_budget=budget;LpNativeFrame *f=style_frame(e,id);if(!f){pj_budget=-1;return NULL;}
 jobjectArray result=NULL;LpNativeCanvasView canvas={0};
 if(lp_native_frame_canvas(f,&canvas)!=LP_NATIVE_READY){invalid(e);goto project_done;}
 result=pj_array_rec(e,2);
 if(!result)goto project_done;
 if(!pj_set(e,result,0,pj_LpStyledDocument(e,lp_native_frame_document(f)))||
    !pj_set(e,result,1,pj_LpNativeCanvasView(e,&canvas))){
    (*e)->DeleteLocalRef(e,result);result=NULL;
 }
project_done:
 lp_native_frame_release(f);pj_budget=-1;return result;
}

static void gradient_error(JNIEnv *e,LpValueStatus status){
 if((*e)->ExceptionCheck(e))return;
 bool cached=jni_cache_ensure(e);
 jclass c=cached?jni_cache.cls_NFS_GradientEx:(*e)->FindClass(e,"dev/lakeport/runtime/NativeFrameSnapshot$GradientException");
 if(!c)return;
 jmethodID m=cached?jni_cache.mid_NFS_GradientEx_init:(*e)->GetMethodID(e,c,"<init>","(I)V");
 jobject err=m?(*e)->NewObject(e,c,m,(jint)status):NULL;
 if(err){(*e)->Throw(e,err);(*e)->DeleteLocalRef(e,err);}
 if(!cached)(*e)->DeleteLocalRef(e,c);
}
JNIEXPORT jobject JNICALL NS(raster0)(JNIEnv *e,jclass cls,jlong id,jlong node,jint slot,jdouble w,jdouble h,jdouble scale,jdouble x,jdouble y){
 (void)cls;
 LpNativeFrame *f=style_frame(e,id);if(!f)return NULL;
 LpPreparedGradient *prepared=NULL;LpGradientRaster raster={0};jobject out=NULL;
 LpValueStatus status=LP_VALUE_INVALID;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 const LpComputedStyle *s=n?(slot==0?&n->style:slot==1?n->placeholder_style:NULL):NULL;
 if(!s||!s->has_gradient||!s->precise_gradient||!isfinite(w)||!isfinite(h)||w<=0||h<=0||!isfinite(scale)||scale<=0||!isfinite(x)||!isfinite(y))goto done;
 status=lp_gradient_prepare(s->precise_gradient,w,h,&prepared);
 if(status!=LP_VALUE_OK)goto done;
 status=lp_gradient_raster(prepared,scale,x,y,&raster);
 if(status!=LP_VALUE_OK)goto done;
 if(raster.stride%4||raster.stride/4<raster.width||raster.height==0||raster.stride/4>INT32_MAX/raster.height){status=LP_VALUE_RESOURCE;goto done;}
 jsize count=(jsize)(raster.stride/4*raster.height);
 jintArray pixels=(*e)->NewIntArray(e,count);
 if(!pixels)goto done;
 (*e)->SetIntArrayRegion(e,pixels,0,count,(const jint*)raster.pixels);
 if(!(*e)->ExceptionCheck(e)){
  bool cached=jni_cache_ensure(e);
  jclass c=cached?jni_cache.cls_NFS_Raster:(*e)->FindClass(e,"dev/lakeport/runtime/NativeFrameSnapshot$Raster");
  if(c){
   jmethodID m=cached?jni_cache.mid_NFS_Raster_init:(*e)->GetMethodID(e,c,"<init>","([IIIIDDD)V");
   if(m)out=(*e)->NewObject(e,c,m,pixels,(jint)raster.width,(jint)raster.height,(jint)raster.stride,raster.scale,raster.x,raster.y);
   if(!cached)(*e)->DeleteLocalRef(e,c);
  }
 }
 (*e)->DeleteLocalRef(e,pixels);
 done:lp_gradient_raster_free(&raster);lp_gradient_prepared_free(prepared);lp_native_frame_release(f);
 if(status!=LP_VALUE_OK)gradient_error(e,status);
 return out;
}
JNIEXPORT jintArray JNICALL NS(filterOutset0)(JNIEnv *e,jclass cls,jlong id,jlong node,jboolean backdrop,jdouble scale){
 (void)cls;
 LpNativeFrame *f=style_frame(e,id);if(!f)return NULL;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 const LpFilterList *fl=n?(backdrop?&n->style.backdrop_filter:&n->style.filter):NULL;
 jint vals[4]={0,0,0,0};
 if(fl&&fl->count>0&&isfinite(scale)&&scale>0){
  LpFilterOutset o=lp_filter_compute_outset(fl,scale);
  vals[0]=o.left;vals[1]=o.top;vals[2]=o.right;vals[3]=o.bottom;
 }
 lp_native_frame_release(f);
 jintArray out=(*e)->NewIntArray(e,4);
 if(out)(*e)->SetIntArrayRegion(e,out,0,4,vals);
 return out;
}
JNIEXPORT jboolean JNICALL NS(applyFilter0)(JNIEnv *e,jclass cls,jlong id,jlong node,jboolean backdrop,jbyteArray rgba,jint width,jint height,jdouble scale,jboolean edgeClamp){
 (void)cls;
 if(!rgba||width<=0||height<=0||width>8192||height>8192||!isfinite(scale)||scale<=0)return JNI_FALSE;
 uint64_t need=(uint64_t)(uint32_t)width*(uint64_t)(uint32_t)height*4u;
 jsize len=(*e)->GetArrayLength(e,rgba);
 if(len<0||(uint64_t)len<need)return JNI_FALSE;
 LpNativeFrame *f=style_frame(e,id);if(!f)return JNI_FALSE;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 const LpFilterList *fl=n?(backdrop?&n->style.backdrop_filter:&n->style.filter):NULL;
 jboolean ok=JNI_FALSE;
 if(fl&&fl->count>0){
  jbyte *ptr=(*e)->GetByteArrayElements(e,rgba,NULL);
  if(ptr){
   bool applied=lp_filter_apply_buffer(fl,(uint8_t*)ptr,(uint32_t)width,(uint32_t)height,(uint32_t)width*4u,LP_FILTER_FMT_RGBA8_PREMUL,scale,edgeClamp!=JNI_FALSE);
   (*e)->ReleaseByteArrayElements(e,rgba,ptr,applied?0:JNI_ABORT);
   ok=applied?JNI_TRUE:JNI_FALSE;
  }
 }
 lp_native_frame_release(f);
 return ok;
}
JNIEXPORT jdoubleArray JNICALL NS(resolveTransform0)(JNIEnv *e,jclass cls,jlong id,jlong node){
 (void)cls;
 LpNativeFrame *f=style_frame(e,id);if(!f)return NULL;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 if(!n){lp_native_frame_release(f);return NULL;}
 const LpComputedStyle *cs=&n->style;
 const LpLayoutNode *par=n->parent;
 bool par_persp=(par&&par->style.has_perspective);
 bool is_anim=(n->visual.mask&LP_CSS_TRANSITION_TRANSFORM)!=0;
 double out_vals[24];
 memset(out_vals,0,sizeof(out_vals));
 LpMat4 eff_m;
 lp_mat4_identity(&eff_m);
 if(!par_persp&&!cs->backface_hidden&&(is_anim||lp_transform_is_simple_trs_2d(&cs->transform))){
  for(int i=0;i<16;i++)out_vals[i]=eff_m.m[i];
  out_vals[16]=0.0;
 }else{
  LpMat4 local_m;
  lp_mat4_identity(&local_m);
  if(is_anim){
   lp_mat4_from_trs_2d(n->visual.tx,n->visual.ty,n->visual.sx,n->visual.sy,n->visual.deg,
                       n->paint_facts.transform_origin_x,n->paint_facts.transform_origin_y,&local_m);
  }else if(cs->transform.count>0){
   float trx=0.0f,try_=0.0f,trw=n->width,trh=n->height;
   lp_layout_transform_ref_box(n,&trx,&try_,&trw,&trh);
   lp_transform_build_mat4(&cs->transform,
                           n->paint_facts.transform_origin_x,n->paint_facts.transform_origin_y,
                           n->paint_facts.transform_origin_z,trw,trh,&local_m);
  }
  eff_m=local_m;
  if(par_persp){
   LpMat4 pm,t_pos,t_neg,tmp;
   lp_mat4_perspective_origin((double)par->style.perspective,
                              (double)par->paint_facts.perspective_origin_x,
                              (double)par->paint_facts.perspective_origin_y,&pm);
   double dx=(double)(n->x+n->paint_facts.sticky_dx-par->scroll_offset_x);
   double dy=(double)(n->y+n->paint_facts.sticky_dy-par->scroll_offset_y);
   lp_mat4_translate(dx,dy,0.0,&t_pos);
   lp_mat4_translate(-dx,-dy,0.0,&t_neg);
   lp_mat4_mul(&t_pos,&local_m,&tmp);
   lp_mat4_mul(&pm,&tmp,&tmp);
   lp_mat4_mul(&t_neg,&tmp,&eff_m);
  }
  for(int i=0;i<16;i++)out_vals[i]=eff_m.m[i];
  if(!lp_mat4_finite(&eff_m)||(cs->backface_hidden&&lp_mat4_is_backface(&eff_m))){
   out_vals[16]=-1.0;
   out_vals[17]=1.0;
  }else{
   double aff2d[6];
   bool vis=true;
   if(lp_mat4_is_plane_affine(&eff_m,aff2d,&vis)){
    if(!vis){
     out_vals[16]=-1.0;
    }else{
     out_vals[16]=1.0;
     for(int i=0;i<6;i++)out_vals[18+i]=aff2d[i];
    }
   }else{
    out_vals[16]=2.0;
   }
  }
 }
 lp_native_frame_release(f);
 jdoubleArray arr=(*e)->NewDoubleArray(e,24);
 if(arr)(*e)->SetDoubleArrayRegion(e,arr,0,24,out_vals);
 return arr;
}
JNIEXPORT jbyteArray JNICALL NS(warpTransform0)(JNIEnv *e,jclass cls,jlong id,jbyteArray srcRgba,
                                                jint srcW,jint srcH,jdouble ux0,jdouble uy0,jdouble srcScale,
                                                jdoubleArray mat16,jint clipX0,jint clipY0,jint clipX1,jint clipY1,
                                                jintArray outBounds4){
 (void)cls;(void)id;
 if(!srcRgba||!mat16||!outBounds4||srcW<=0||srcH<=0||srcW>8192||srcH>8192||
    !isfinite(ux0)||!isfinite(uy0)||!isfinite(srcScale)||srcScale<=0.0)return NULL;
 if((*e)->GetArrayLength(e,mat16)<16||(*e)->GetArrayLength(e,outBounds4)<4)return NULL;
 uint64_t need=(uint64_t)(uint32_t)srcW*(uint64_t)(uint32_t)srcH*4u;
 jsize slen=(*e)->GetArrayLength(e,srcRgba);
 if(slen<0||(uint64_t)slen<need)return NULL;
 LpMat4 m_phys;
 (*e)->GetDoubleArrayRegion(e,mat16,0,16,m_phys.m);
 if((*e)->ExceptionCheck(e)||!lp_mat4_finite(&m_phys))return NULL;
 double ux1=ux0+(double)srcW/srcScale;
 double uy1=uy0+(double)srcH/srcScale;
 LpTransformBounds dst_b;
 if(!lp_transform3d_project_bounds(&m_phys,ux0,uy0,ux1,uy1,clipX0,clipY0,clipX1,clipY1,&dst_b))return NULL;
 if(dst_b.width<=0||dst_b.height<=0||dst_b.width>4096||dst_b.height>4096)return NULL;
 uint64_t dst_bytes=(uint64_t)(uint32_t)dst_b.width*(uint64_t)(uint32_t)dst_b.height*4u;
 if(dst_bytes>16u*1024u*1024u*4u)return NULL;
 jbyteArray dst=(*e)->NewByteArray(e,(jsize)dst_bytes);
 if(!dst)return NULL;
 jbyte *sp=(*e)->GetByteArrayElements(e,srcRgba,NULL);
 jbyte *dp=(*e)->GetByteArrayElements(e,dst,NULL);
 bool ok=false;
 if(sp&&dp){
  memset(dp,0,(size_t)dst_bytes);
  ok=lp_transform3d_warp_buffer((const uint8_t*)sp,(uint32_t)srcW,(uint32_t)srcH,(uint32_t)srcW*4u,
                                ux0,uy0,srcScale,&m_phys,
                                (uint8_t*)dp,dst_b.x0,dst_b.y0,(uint32_t)dst_b.width,(uint32_t)dst_b.height,
                                (uint32_t)dst_b.width*4u,LP_TF3D_FMT_RGBA8_PREMUL);
 }
 if(sp)(*e)->ReleaseByteArrayElements(e,srcRgba,sp,JNI_ABORT);
 if(dp)(*e)->ReleaseByteArrayElements(e,dst,dp,ok?0:JNI_ABORT);
 if(!ok){(*e)->DeleteLocalRef(e,dst);return NULL;}
 jint b[4]={dst_b.x0,dst_b.y0,dst_b.width,dst_b.height};
 (*e)->SetIntArrayRegion(e,outBounds4,0,4,b);
 return dst;
}
JNIEXPORT jboolean JNICALL NS(applyMask0)(JNIEnv *e,jclass cls,jlong id,jlong node,jbyteArray rgba,jint width,jint height,jdouble boxX,jdouble boxY,jdouble scale){
 (void)cls;
 if(!rgba||width<=0||height<=0||width>8192||height>8192||!isfinite(boxX)||!isfinite(boxY)||!isfinite(scale)||scale<=0.0)return JNI_FALSE;
 uint64_t need=(uint64_t)(uint32_t)width*(uint64_t)(uint32_t)height*4u;
 jsize len=(*e)->GetArrayLength(e,rgba);
 if(len<0||(uint64_t)len<need)return JNI_FALSE;
 LpNativeFrame *f=style_frame(e,id);if(!f)return JNI_FALSE;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 jboolean ok=JNI_FALSE;
 if(n&&n->style.mask.active){
  const LpComputedStyle *cs=&n->style;
  LpMaskMetrics mm;
  memset(&mm,0,sizeof(mm));
  mm.box_x=boxX;
  mm.box_y=boxY;
  mm.box_w=(double)n->width;
  mm.box_h=(double)n->paint_facts.box_height;
  double bt=(cs->border_top_style!=LP_BORDER_NONE)?(double)cs->border_top:0.0;
  double br=(cs->border_right_style!=LP_BORDER_NONE)?(double)cs->border_right:0.0;
  double bb=(cs->border_bottom_style!=LP_BORDER_NONE)?(double)cs->border_bottom:0.0;
  double bl=(cs->border_left_style!=LP_BORDER_NONE)?(double)cs->border_left:0.0;
  mm.border_top=bt;mm.border_right=br;mm.border_bottom=bb;mm.border_left=bl;
  mm.padding_top=fmax(0.0,(double)n->pad_top-bt);
  mm.padding_right=fmax(0.0,(double)n->pad_right-br);
  mm.padding_bottom=fmax(0.0,(double)n->pad_bottom-bb);
  mm.padding_left=fmax(0.0,(double)n->pad_left-bl);
  for(int i=0;i<4;i++)mm.radii[i]=(double)n->paint_facts.radii[i];
  mm.scale=scale;
  mm.image_pixelated=(cs->image_rendering==LP_IR_PIXELATED||cs->image_rendering==LP_IR_CRISP_EDGES);
  jbyte *ptr=(*e)->GetByteArrayElements(e,rgba,NULL);
  if(ptr){
   bool applied=lp_mask_apply_buffer(&cs->mask,&mm,NULL,0,(uint8_t*)ptr,(uint32_t)width,(uint32_t)height,(uint32_t)width*4u,LP_FILTER_FMT_RGBA8_PREMUL);
   (*e)->ReleaseByteArrayElements(e,rgba,ptr,applied?0:JNI_ABORT);
   ok=applied?JNI_TRUE:JNI_FALSE;
  }
 }
 lp_native_frame_release(f);
 return ok;
}
JNIEXPORT jint JNICALL NS(bgFlags0)(JNIEnv *e,jclass cls,jlong id,jlong node){
 (void)cls;
 LpNativeFrame *f=style_frame(e,id);if(!f)return 0;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 jint flags=0;
 if(n){
  if(lp_bg_needs_custom_render(&n->style.bg))flags|=1;
  if(lp_bg_is_clip_text(&n->style.bg))flags|=2;
  if(lp_border_image_is_active(&n->style.border_image))flags|=4;
 }
 lp_native_frame_release(f);
 return flags;
}
JNIEXPORT jboolean JNICALL NS(renderBackground0)(JNIEnv *e,jclass cls,jlong id,jlong node,jbyteArray rgba,jint width,jint height,jdouble scale,jbyteArray textMask){
 (void)cls;
 if(!rgba||width<=0||height<=0||width>8192||height>8192||!isfinite(scale)||scale<=0.0)return JNI_FALSE;
 uint64_t need=(uint64_t)(uint32_t)width*(uint64_t)(uint32_t)height*4u;
 jsize len=(*e)->GetArrayLength(e,rgba);
 if(len<0||(uint64_t)len<need)return JNI_FALSE;
 if(textMask){
  jsize mlen=(*e)->GetArrayLength(e,textMask);
  if(mlen<0||(uint64_t)mlen<need)return JNI_FALSE;
 }
 LpNativeFrame *f=style_frame(e,id);if(!f)return JNI_FALSE;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 jboolean ok=JNI_FALSE;
 if(n){
  const LpComputedStyle *cs=&n->style;
  LpMaskMetrics bm;
  memset(&bm,0,sizeof(bm));
  bm.box_w=(double)n->width;
  bm.box_h=(double)n->paint_facts.box_height;
  double bt=(cs->border_top_style!=LP_BORDER_NONE)?(double)cs->border_top:0.0;
  double br=(cs->border_right_style!=LP_BORDER_NONE)?(double)cs->border_right:0.0;
  double bb=(cs->border_bottom_style!=LP_BORDER_NONE)?(double)cs->border_bottom:0.0;
  double bl=(cs->border_left_style!=LP_BORDER_NONE)?(double)cs->border_left:0.0;
  bm.border_top=bt;bm.border_right=br;bm.border_bottom=bb;bm.border_left=bl;
  bm.padding_top=fmax(0.0,(double)n->pad_top-bt);
  bm.padding_right=fmax(0.0,(double)n->pad_right-br);
  bm.padding_bottom=fmax(0.0,(double)n->pad_bottom-bb);
  bm.padding_left=fmax(0.0,(double)n->pad_left-bl);
  bm.scroll_x=(double)n->scroll_offset_x;
  bm.scroll_y=(double)n->scroll_offset_y;
  bm.scroll_w=(double)n->scroll_width;
  bm.scroll_h=(double)n->scroll_height;
  lp_layout_node_viewport_origin(n,&bm.viewport_x,&bm.viewport_y,&bm.viewport_w,&bm.viewport_h);
  for(int i=0;i<4;i++)bm.radii[i]=(double)n->paint_facts.radii[i];
  bm.scale=scale;
  bm.image_pixelated=(cs->image_rendering==LP_IR_PIXELATED||cs->image_rendering==LP_IR_CRISP_EDGES);
  uint32_t bg_col=n->visual.background_color;
  jbyte *ptr=(*e)->GetByteArrayElements(e,rgba,NULL);
  if(ptr){
   bool rendered=lp_background_render_buffer(&cs->bg,bg_col,&bm,NULL,0,(uint8_t*)ptr,
                                             (uint32_t)width,(uint32_t)height,(uint32_t)width*4u,
                                             LP_FILTER_FMT_RGBA8_PREMUL);
   if(rendered&&textMask&&lp_bg_is_clip_text(&cs->bg)){
    jbyte *mptr=(*e)->GetByteArrayElements(e,textMask,NULL);
    if(mptr){
     lp_bg_apply_text_clip_mask((uint8_t*)ptr,(const uint8_t*)mptr,
                                (uint32_t)width,(uint32_t)height,
                                (uint32_t)width*4u,(uint32_t)width*4u);
     (*e)->ReleaseByteArrayElements(e,textMask,mptr,JNI_ABORT);
    }
   }
   (*e)->ReleaseByteArrayElements(e,rgba,ptr,rendered?0:JNI_ABORT);
   ok=rendered?JNI_TRUE:JNI_FALSE;
  }
 }
 lp_native_frame_release(f);
 return ok;
}
JNIEXPORT jdoubleArray JNICALL NS(borderImageOutsets0)(JNIEnv *e,jclass cls,jlong id,jlong node){
 (void)cls;
 LpNativeFrame *f=style_frame(e,id);if(!f)return NULL;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 jdoubleArray out=NULL;
 if(n&&lp_border_image_is_active(&n->style.border_image)){
  const LpComputedStyle *cs=&n->style;
  double bt=(cs->border_top_style!=LP_BORDER_NONE&&cs->border_top_style!=LP_BORDER_HIDDEN)?(double)cs->border_top:0.0;
  double br=(cs->border_right_style!=LP_BORDER_NONE&&cs->border_right_style!=LP_BORDER_HIDDEN)?(double)cs->border_right:0.0;
  double bb=(cs->border_bottom_style!=LP_BORDER_NONE&&cs->border_bottom_style!=LP_BORDER_HIDDEN)?(double)cs->border_bottom:0.0;
  double bl=(cs->border_left_style!=LP_BORDER_NONE&&cs->border_left_style!=LP_BORDER_HIDDEN)?(double)cs->border_left:0.0;
  double trbl[4]={0.0,0.0,0.0,0.0};
  lp_border_image_resolved_outsets(&cs->border_image,bt,br,bb,bl,trbl);
  out=(*e)->NewDoubleArray(e,4);
  if(out){
   jdouble buf[4]={trbl[0],trbl[1],trbl[2],trbl[3]};
   (*e)->SetDoubleArrayRegion(e,out,0,4,buf);
  }
 }
 lp_native_frame_release(f);
 return out;
}
JNIEXPORT jboolean JNICALL NS(renderBorderImage0)(JNIEnv *e,jclass cls,jlong id,jlong node,jbyteArray rgba,jint width,jint height,jdouble scale,jbyteArray extRgba,jint extW,jint extH){
 (void)cls;
 if(!rgba||width<=0||height<=0||width>8192||height>8192||!isfinite(scale)||scale<=0.0)return JNI_FALSE;
 uint64_t need=(uint64_t)(uint32_t)width*(uint64_t)(uint32_t)height*4u;
 jsize len=(*e)->GetArrayLength(e,rgba);
 if(len<0||(uint64_t)len<need)return JNI_FALSE;
 bool has_ext=false;
 if(extRgba&&extW>0&&extH>0&&extW<=8192&&extH<=8192){
  uint64_t eneed=(uint64_t)(uint32_t)extW*(uint64_t)(uint32_t)extH*4u;
  jsize elen=(*e)->GetArrayLength(e,extRgba);
  if(elen>=0&&(uint64_t)elen>=eneed)has_ext=true;
 }
 LpNativeFrame *f=style_frame(e,id);if(!f)return JNI_FALSE;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 jboolean ok=JNI_FALSE;
 if(n&&lp_border_image_is_active(&n->style.border_image)){
  const LpComputedStyle *cs=&n->style;
  double bt=(cs->border_top_style!=LP_BORDER_NONE&&cs->border_top_style!=LP_BORDER_HIDDEN)?(double)cs->border_top:0.0;
  double br=(cs->border_right_style!=LP_BORDER_NONE&&cs->border_right_style!=LP_BORDER_HIDDEN)?(double)cs->border_right:0.0;
  double bb=(cs->border_bottom_style!=LP_BORDER_NONE&&cs->border_bottom_style!=LP_BORDER_HIDDEN)?(double)cs->border_bottom:0.0;
  double bl=(cs->border_left_style!=LP_BORDER_NONE&&cs->border_left_style!=LP_BORDER_HIDDEN)?(double)cs->border_left:0.0;
  double trbl[4]={0.0,0.0,0.0,0.0};
  lp_border_image_resolved_outsets(&cs->border_image,bt,br,bb,bl,trbl);
  LpMaskMetrics bm;
  memset(&bm,0,sizeof(bm));
  bm.box_x=trbl[3];
  bm.box_y=trbl[0];
  bm.box_w=(double)n->width;
  bm.box_h=(double)n->paint_facts.box_height;
  bm.border_top=bt;bm.border_right=br;bm.border_bottom=bb;bm.border_left=bl;
  bm.scale=scale;
  bm.image_pixelated=(cs->image_rendering==LP_IR_PIXELATED||cs->image_rendering==LP_IR_CRISP_EDGES);
  jbyte *ptr=(*e)->GetByteArrayElements(e,rgba,NULL);
  if(ptr){
   jbyte *eptr=NULL;
   LpMaskExternalImage ext;
   memset(&ext,0,sizeof(ext));
   const LpMaskExternalImage *ext_p=NULL;
   if(has_ext){
    eptr=(*e)->GetByteArrayElements(e,extRgba,NULL);
    if(eptr){
     ext.pixels=(const uint8_t*)eptr;
     ext.width=(uint32_t)extW;
     ext.height=(uint32_t)extH;
     ext.stride=(uint32_t)extW*4u;
     ext.format=LP_FILTER_FMT_RGBA8_PREMUL;
     ext_p=&ext;
    }
   }
   bool rendered=lp_border_image_render_buffer(&cs->border_image,&bm,ext_p,(uint8_t*)ptr,
                                               (uint32_t)width,(uint32_t)height,(uint32_t)width*4u,
                                               LP_FILTER_FMT_RGBA8_PREMUL);
   if(eptr)(*e)->ReleaseByteArrayElements(e,extRgba,eptr,JNI_ABORT);
   (*e)->ReleaseByteArrayElements(e,rgba,ptr,rendered?0:JNI_ABORT);
   ok=rendered?JNI_TRUE:JNI_FALSE;
  }
 }
 lp_native_frame_release(f);
 return ok;
}
JNIEXPORT jboolean JNICALL NS(blendComposite0)(JNIEnv *e,jclass cls,jlong id,jlong node,jbyteArray dstRgba,jbyteArray srcRgba,jint width,jint height,jfloat opacity){
 (void)cls;(void)opacity;
 if(!dstRgba||!srcRgba||width<=0||height<=0||width>8192||height>8192)return JNI_FALSE;
 uint64_t need=(uint64_t)(uint32_t)width*(uint64_t)(uint32_t)height*4u;
 jsize dlen=(*e)->GetArrayLength(e,dstRgba);
 jsize slen=(*e)->GetArrayLength(e,srcRgba);
 if(dlen<0||(uint64_t)dlen<need||slen<0||(uint64_t)slen<need)return JNI_FALSE;
 LpNativeFrame *f=style_frame(e,id);if(!f)return JNI_FALSE;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 jboolean ok=JNI_FALSE;
 if(n){
  jbyte *dptr=(*e)->GetByteArrayElements(e,dstRgba,NULL);
  jbyte *sptr=(*e)->GetByteArrayElements(e,srcRgba,NULL);
  if(dptr&&sptr){
   ok=lp_blend_composite_buffer(n->style.mix_blend_mode,(const uint8_t*)sptr,(uint8_t*)dptr,
                                (uint32_t)width,(uint32_t)height,(uint32_t)width*4u,(uint32_t)width*4u,
                                LP_FILTER_FMT_RGBA8_PREMUL)?JNI_TRUE:JNI_FALSE;
  }
  if(sptr)(*e)->ReleaseByteArrayElements(e,srcRgba,sptr,JNI_ABORT);
  if(dptr)(*e)->ReleaseByteArrayElements(e,dstRgba,dptr,ok?0:JNI_ABORT);
 }
 lp_native_frame_release(f);
 return ok;
}
JNIEXPORT jdoubleArray JNICALL NS(clipPathCommands0)(JNIEnv *e,jclass cls,jlong id,jlong node){
 (void)cls;
 LpNativeFrame *f=style_frame(e,id);if(!f)return NULL;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 if(!n||!n->style.clip_path.active){lp_native_frame_release(f);return NULL;}
 LpClipMetrics cm;
 lp_layout_clip_metrics(n,n->paint_facts.box_height,n->paint_facts.radii,&cm);
 LpClipCmdList cmds;
 memset(&cmds,0,sizeof(cmds));
 bool ok=lp_clip_path_build_commands(&n->style.clip_path,&cm,0.0,0.0,&cmds);
 lp_native_frame_release(f);
 if(!ok||cmds.count==0||!cmds.cmds){
  lp_clip_path_cmd_list_free(&cmds);
  double empty_hdr[2]={0.0,0.0};
  jdoubleArray arr=(*e)->NewDoubleArray(e,2);
  if(arr)(*e)->SetDoubleArrayRegion(e,arr,0,2,empty_hdr);
  return arr;
 }
 size_t total=2u+cmds.count*7u;
 if(total>(size_t)INT32_MAX){lp_clip_path_cmd_list_free(&cmds);return NULL;}
 double *buf=(double*)malloc(total*sizeof(double));
 if(!buf){lp_clip_path_cmd_list_free(&cmds);return NULL;}
 buf[0]=(cmds.fill_rule==LP_CLIP_FILL_EVENODD)?1.0:0.0;
 buf[1]=(double)cmds.count;
 for(size_t i=0;i<cmds.count;i++){
  const LpClipCmd *c=&cmds.cmds[i];
  double *o=&buf[2u+i*7u];
  o[0]=(double)c->kind;
  o[1]=c->x1;o[2]=c->y1;
  o[3]=c->x2;o[4]=c->y2;
  o[5]=c->x;o[6]=c->y;
 }
 lp_clip_path_cmd_list_free(&cmds);
 jdoubleArray arr=(*e)->NewDoubleArray(e,(jsize)total);
 if(arr)(*e)->SetDoubleArrayRegion(e,arr,0,(jsize)total,buf);
 free(buf);
 return arr;
}
JNIEXPORT jbyteArray JNICALL NS(patchFontPalette0)(JNIEnv *e,jclass cls,jlong id,jlong node,jbyteArray sfnt){
 (void)cls;
 if(!sfnt)return NULL;
 jsize len=(*e)->GetArrayLength(e,sfnt);
 if(len<12)return NULL;
 LpNativeFrame *f=style_frame(e,id);if(!f)return NULL;
 const LpLayoutNode *n=lp_native_frame_find(f,node);
 if(!n||!n->style.font_palette_spec){lp_native_frame_release(f);return NULL;}
 jbyte *src=(*e)->GetByteArrayElements(e,sfnt,NULL);
 if(!src){lp_native_frame_release(f);return NULL;}
 uint8_t *patched=NULL;
 size_t patched_len=0;
 bool ok=lp_font_sfnt_patch_cpal((const uint8_t*)src,(size_t)len,n->style.font_palette_spec,&patched,&patched_len);
 (*e)->ReleaseByteArrayElements(e,sfnt,src,JNI_ABORT);
 lp_native_frame_release(f);
 if(!ok||!patched||patched_len==0||patched_len>(size_t)INT32_MAX){
  free(patched);
  return NULL;
 }
 jbyteArray out=(*e)->NewByteArray(e,(jsize)patched_len);
 if(out)(*e)->SetByteArrayRegion(e,out,0,(jsize)patched_len,(const jbyte*)patched);
 free(patched);
 return out;
}



