/* All calls occur on the host's UI/semantic thread. Superseded and rejected
 * HMR modules are reclaimed via lp_dev_module_unload (dlclose) after their
 * runtime handle is disposed/released so 100+ hot reloads stay flat in RSS
 * and open library handle count. */
static LpDevModule dev_active_module;
static bool dev_active_module_loaded;
static size_t dev_active_module_count;
static size_t dev_unloaded_module_count;

static void host_dev_unload_active_module(void) {
 if (dev_active_module_loaded) {
  lp_dev_module_unload(&dev_active_module);
  dev_active_module_loaded = false;
  if (dev_active_module_count > 0) dev_active_module_count--;
  dev_unloaded_module_count++;
 }
}

static bool host_has_native_views(const LpViewMirror *mirror){
 for(size_t i=0;i<mirror->bucket_cap;i++){
  const LpMirrorNode *n=mirror->buckets[i];
  if(n&&n->element&&lp_element_attr(n->element,"viewType"))return true;
 }
 return false;
}

static const char *host_hmr_node_key(const LpMirrorNode *n) {
 if (!n) return NULL;
 if (n->element) {
  const char *k = lp_element_attr(n->element, "id");
  if (k && *k) return k;
  k = lp_element_attr(n->element, "name");
  if (k && *k) return k;
  k = lp_element_attr(n->element, "aria-label");
  if (k && *k) return k;
 }
 if (n->label && *n->label) return n->label;
 return NULL;
}

static int64_t host_hmr_resolve_node(const LpViewMirror *old_mirror, const LpViewMirror *new_mirror, int64_t old_id) {
 if (old_id < 0 || !old_mirror || !new_mirror) return -1;
 const LpMirrorNode *old_node = lp_mirror_get(old_mirror, (uint32_t)old_id);
 if (!old_node) return -1;
 const char *old_key = host_hmr_node_key(old_node);
 if (old_key) {
  for (size_t i = 0; i < new_mirror->bucket_cap; i++) {
   const LpMirrorNode *cand = new_mirror->buckets[i];
   if (!cand || cand->kind != old_node->kind) continue;
   const char *cand_key = host_hmr_node_key(cand);
   if (cand_key && strcmp(cand_key, old_key) == 0) return (int64_t)cand->id;
  }
 }
 const LpMirrorNode *same_id = lp_mirror_get(new_mirror, (uint32_t)old_id);
 if (same_id && same_id->kind == old_node->kind) return (int64_t)same_id->id;
 return -1;
}

static size_t host_hmr_clamp_utf8_offset(const char *s, size_t offset) {
 if (!s) return 0;
 size_t len = strlen(s);
 if (offset >= len) return len;
 while (offset > 0 && (((unsigned char)s[offset]) & 0xC0u) == 0x80u) offset--;
 return offset;
}

static void host_cancel_generation_effects(HostApp *app) {
 host_cancel_work_timers(app);
 app->pending_timer_count = 0;
 native_http_cleanup(app);
 native_ws_cleanup(app);
 for (size_t i = 0; i < app->queued_effect_count; i++) {
  lp_effect_req_free(&app->queued_effects[i]);
 }
 app->queued_effect_count = 0;
}

static bool host_hmr_ime_active(const HostApp *app) {
 return app && (app->ime_composing || (app->ime_preedit && *app->ime_preedit) ||
                host_native_input_ime_active(app));
}

static bool host_admit_module_styled(HostApp *app,const char *path,LpNativeStylesheet *candidate_styles,char *error,size_t cap){
#define HMR_REFUSE(message) do{snprintf(error,cap,"%s",message);return false;}while(0)
 if(app->terminal||app->read_frame||app->phase!=LP_PHASE_IDLE||app->readiness!=LP_READY_ACCEPT_EXTERNAL)
  HMR_REFUSE("live generation is not idle");
 if(host_hmr_ime_active(app))
  HMR_REFUSE("HMR deferred: active IME composition in progress");
 if(app->native_view_count)
  HMR_REFUSE("HMR requires quiescent native views");
 if(app->epoch.reload==UINT32_MAX)HMR_REFUSE("reload epoch exhausted");
 const LpDevRuntimeApi *old=host_api(app);
 if(!old->hmr_save)HMR_REFUSE("live root has no checkpoint API");
 int32_t n=old->hmr_save(app->runtime_handle);
 if(n<0)HMR_REFUSE("live checkpoint refused");
 uint8_t *checkpoint=malloc(n?(size_t)n:1);
 if(!checkpoint)HMR_REFUSE("checkpoint allocation refused");
 if(n)memcpy(checkpoint,(const void *)old->in_buf(app->runtime_handle),(size_t)n);
 LpDevModule module={0};
 if(!lp_dev_module_load(path,&module,error,cap)){free(checkpoint);return false;}
 HostApp next={0};next.runtime=module.api;next.dev_staging=true;
 next.cfg=app->cfg;next.engine=app->engine;next.measurer=app->measurer;
 next.epoch=app->epoch;next.epoch.reload++;
 next.pub_cap=app->pub_cap;next.held_cap=app->held_cap;
 next.vp=app->vp;next.inter=(LpInteractionState){-1,-1,-1,-1,-1,NULL,0,0};
 next.clock_origin_ms=app->clock_origin_ms;
 lp_mirror_init(&next.mirror);
 next.runtime_handle=module.api->open();
 bool ready=next.runtime_handle&&module.api->reserve(next.runtime_handle,(uint32_t)n>65536?(uint32_t)n:65536,next.pub_cap,next.held_cap)==LP_OK&&
  module.api->init(next.runtime_handle)==LP_OK;
 if(ready){
  if(n)memcpy((void *)module.api->in_buf(next.runtime_handle),checkpoint,(size_t)n);
  ready=module.api->hmr_restore(next.runtime_handle,(uint32_t)n,next.epoch.reload)==LP_OK;
 }
 free(checkpoint);
 if(ready && candidate_styles){
  ready=lp_native_stylesheet_retain(candidate_styles);
  if(ready)next.styles=candidate_styles;
 } else if(ready){
  char *dir=g_path_get_dirname(path),*style_path=g_build_filename(dir,"bundle.lpcss",NULL);
  size_t length=0;uint8_t *bytes=read_entire_file(style_path,&length);
  LpNativeError style_error={0};
  ready=bytes&&lp_native_stylesheet_parse(bytes,length,&next.styles,&style_error)==LP_NATIVE_READY;
  free(bytes);g_free(dir);g_free(style_path);
 }
 if(ready)ready=host_send_initialize(&next)&&!next.terminal&&
  !host_has_native_views(&next.mirror)&&next.phase==LP_PHASE_IDLE;
 /* Preserve focus, hover, and keyed scroll container offsets before first frame build. */
 LpScrollState *preserved_scrolls=NULL;
 size_t preserved_scroll_count=0;
 if(ready){
  next.inter.focus_id=host_hmr_resolve_node(&app->mirror,&next.mirror,app->inter.focus_id);
  next.inter.hover_id=host_hmr_resolve_node(&app->mirror,&next.mirror,app->inter.hover_id);
  if(app->input_scroll_count>0){
   preserved_scrolls=malloc(app->input_scroll_count*sizeof(*preserved_scrolls));
   if(!preserved_scrolls){
    ready=false;
   } else {
    for(size_t i=0;i<app->input_scroll_count;i++){
     int64_t mapped=host_hmr_resolve_node(&app->mirror,&next.mirror,app->input_scrolls[i].node_id);
     if(mapped<0)continue;
     bool dup=false;
     for(size_t j=0;j<preserved_scroll_count;j++){
      if(preserved_scrolls[j].node_id==mapped){
       preserved_scrolls[j].scroll_x=app->input_scrolls[i].scroll_x;
       preserved_scrolls[j].scroll_y=app->input_scrolls[i].scroll_y;
       dup=true;
       break;
      }
     }
     if(!dup){
      preserved_scrolls[preserved_scroll_count++]=(LpScrollState){
       mapped,app->input_scrolls[i].scroll_x,app->input_scrolls[i].scroll_y
      };
     }
    }
    next.input_scrolls=preserved_scrolls;
    next.input_scroll_count=preserved_scroll_count;
   }
  }
 }
 if(ready){host_layout(&next);ready=!next.terminal&&next.frame;}
 if(!ready){
  if(next.runtime_handle){module.api->dispose(next.runtime_handle);module.api->release(next.runtime_handle);}
  lp_dev_module_unload(&module);
  dev_unloaded_module_count++;
  free(preserved_scrolls);
  lp_mirror_free(&next.mirror);
  if(next.frame)lp_native_frame_release(next.frame);
  lp_native_stylesheet_release(next.styles);
  for(size_t i=0;i<next.queued_effect_count;i++)lp_effect_req_free(&next.queued_effects[i]);
  free(next.queued_effects);
  snprintf(error,cap,"candidate refused: %.180s",next.terminal_msg[0]?next.terminal_msg:"migration/init/frame/native-view admission");
  return false;
 }
 /* Cancel old-generation timers/HTTP/WebSockets/queued effects before cutover
  * so stale callbacks can never fire against the new generation. */
 host_cancel_generation_effects(app);
 int64_t next_edit_node=app->edit_cursor_init
  ? host_hmr_resolve_node(&app->mirror,&next.mirror,app->edit_node_id)
  : -1;
 /* No effect execution, callback, GTK call or fallible construction is allowed
  * between this cut and complete runtime/mirror/frame adoption. */
 uint32_t old_handle=app->runtime_handle;
 LpViewMirror old_mirror=app->mirror;LpNativeFrame *old_frame=app->frame;
 LpNativeStylesheet *old_styles=app->styles;
 LpScrollState *old_scrolls=app->input_scrolls;
 LpEffectReq *old_effects=app->queued_effects;
 app->runtime=next.runtime;app->runtime_handle=next.runtime_handle;
 app->epoch=next.epoch;app->generation=next.generation;app->next_seq=next.next_seq;
 app->delivery_commit=next.delivery_commit;app->phase=next.phase;app->readiness=next.readiness;
 app->mirror=next.mirror;app->frame=next.frame;app->styles=next.styles;app->inter=next.inter;
 app->input_scrolls=preserved_scrolls;app->input_scroll_count=preserved_scroll_count;
 app->queued_effects=next.queued_effects;app->queued_effect_count=next.queued_effect_count;app->queued_effect_cap=next.queued_effect_cap;
 lp_drag_reset(&app->drag);app->suppress_click=false;
 if(next_edit_node>=0){
  const LpMirrorNode *edit_mn=lp_mirror_get(&app->mirror,(uint32_t)next_edit_node);
  if(edit_mn&&edit_mn->kind==LP_NODE_INPUT){
   const char *val=edit_mn->value?edit_mn->value:"";
   app->edit_node_id=next_edit_node;
   app->edit_cursor=host_hmr_clamp_utf8_offset(val,app->edit_cursor);
   app->edit_anchor=host_hmr_clamp_utf8_offset(val,app->edit_anchor);
   app->edit_last_len=strlen(val);
   app->edit_cursor_init=true;
  } else {
   app->edit_node_id=-1;app->edit_cursor=0;app->edit_anchor=0;app->edit_last_len=0;app->edit_cursor_init=false;
  }
 } else {
  app->edit_node_id=-1;app->edit_cursor=0;app->edit_anchor=0;app->edit_last_len=0;app->edit_cursor_init=false;
 }
 old->dispose(old_handle);old->release(old_handle);
 host_dev_unload_active_module();
 dev_active_module=module;
 dev_active_module_loaded=true;
 dev_active_module_count=1;
 free(old_scrolls);
 free(old_effects);
 lp_mirror_free(&old_mirror);if(old_frame)lp_native_frame_release(old_frame);
 lp_native_stylesheet_release(old_styles);
 if(app->queued_effect_count>0&&!app->terminal){
  host_process_queued_work(app,false);
  if(!app->terminal)host_layout(app);
 }
 host_sync_native_view_geometry(app);
 host_sync_native_inputs(app);
 host_sync_a11y_tree(app);
 host_a11y_sync_focus(app);
 if(app->drawing_area)gtk_widget_queue_draw(app->drawing_area);
 return true;
#undef HMR_REFUSE
}

static bool host_admit_module(HostApp *app,const char *path,char *error,size_t cap){
 return host_admit_module_styled(app,path,NULL,error,cap);
}
static bool host_admit_stylesheet(HostApp *app,LpNativeStylesheet *styles,char *error,size_t cap){
 if(app->terminal||app->read_frame||app->native_view_count||host_has_native_views(&app->mirror)){
  snprintf(error,cap,"stylesheet adoption requires an idle frame reader and supported views");return false;
 }
 if(host_hmr_ime_active(app)){
  snprintf(error,cap,"HMR deferred: active IME composition in progress");return false;
 }
 HostApp next={0};next.cfg=app->cfg;next.epoch=app->epoch;next.engine=app->engine;
 next.styles=styles;next.mirror=app->mirror;next.vp=app->vp;next.inter=app->inter;
 next.input_scrolls=app->input_scrolls;next.input_scroll_count=app->input_scroll_count;
 next.clock_origin_ms=app->clock_origin_ms;
 host_layout(&next);
 if(next.terminal||!next.frame){
  if(next.frame)lp_native_frame_release(next.frame);
  snprintf(error,cap,"stylesheet frame refused: %.180s",next.terminal_msg);return false;
 }
 if(!lp_native_stylesheet_retain(styles)){
  lp_native_frame_release(next.frame);snprintf(error,cap,"stylesheet reference limit");return false;
 }
 LpNativeFrame *old_frame=app->frame;LpNativeStylesheet *old_styles=app->styles;
 app->frame=next.frame;app->styles=styles;
 lp_native_frame_release(old_frame);lp_native_stylesheet_release(old_styles);
 host_sync_native_view_geometry(app);
 host_sync_native_inputs(app);
 host_sync_a11y_tree(app);
 host_a11y_sync_focus(app);
 if(app->drawing_area)gtk_widget_queue_draw(app->drawing_area);
 return true;
}
