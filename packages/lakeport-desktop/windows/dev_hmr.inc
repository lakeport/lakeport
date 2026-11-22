/* Semantic/UI-thread transaction. Superseded and rejected HMR modules are
 * reclaimed via lp_dev_module_unload (FreeLibrary) after their runtime handle
 * is disposed/released so 100+ hot reloads stay flat in RSS and module count. */
static LpDevModule dev_active_module;
static bool dev_active_module_loaded;
static uint64_t dev_active_module_bytes;
static size_t dev_unloaded_module_count;

static void host_dev_unload_active_module(void) {
 if (dev_active_module_loaded) {
  lp_dev_module_unload(&dev_active_module);
  dev_active_module_loaded = false;
  dev_active_module_bytes = 0;
  dev_unloaded_module_count++;
 }
}

static bool host_has_native_views(const LpViewMirror *mirror){
 for(size_t i=0;i<mirror->bucket_cap;i++){
  const LpMirrorNode *node=mirror->buckets[i];
  if(!node || !node->element)continue;
  LpElementContentKind ck=LP_CONTENT_CONTAINER;
  if((lp_element_props_kind(node->element,&ck) && ck==LP_CONTENT_NATIVE_VIEW) ||
     lp_element_attr(node->element,"viewType"))return true;
 }
 return false;
}

static bool host_hmr_copy_node_key(const LpMirrorNode *n, char *buf, size_t cap) {
 if (!n || !buf || cap < 2) return false;
 buf[0] = '\0';
 const LpElementValue *a11y = lpw_a11y_for_mirror(n);
 const char *aid = nullptr;
 size_t alen = 0;
 if (a11y && lpw_a11y_opt_str(a11y, 0, &aid, &alen) && alen > 0) {
  size_t cpy = alen < cap - 1 ? alen : cap - 1;
  memcpy(buf, aid, cpy);
  buf[cpy] = '\0';
  return true;
 }
 if (n->element) {
  const char *k = lp_element_attr(n->element, "id");
  if (k && *k) { snprintf(buf, cap, "%s", k); return true; }
  k = lp_element_attr(n->element, "name");
  if (k && *k) { snprintf(buf, cap, "%s", k); return true; }
  k = lp_element_attr(n->element, "aria-label");
  if (k && *k) { snprintf(buf, cap, "%s", k); return true; }
 }
 if (n->label && *n->label) { snprintf(buf, cap, "%s", n->label); return true; }
 return false;
}

static int64_t host_hmr_resolve_node(const LpViewMirror *old_mirror, const LpViewMirror *new_mirror, int64_t old_id) {
 if (old_id < 0 || !old_mirror || !new_mirror) return -1;
 const LpMirrorNode *old_node = lp_mirror_get(old_mirror, (uint32_t)old_id);
 if (!old_node) return -1;
 char old_key[256] = {};
 if (host_hmr_copy_node_key(old_node, old_key, sizeof(old_key))) {
  for (size_t i = 0; i < new_mirror->bucket_cap; i++) {
   const LpMirrorNode *cand = new_mirror->buckets[i];
   if (!cand || cand->kind != old_node->kind) continue;
   char cand_key[256] = {};
   if (host_hmr_copy_node_key(cand, cand_key, sizeof(cand_key)) && strcmp(cand_key, old_key) == 0) {
    return (int64_t)cand->id;
   }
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

static bool host_hmr_ime_active(const HostApp *app) {
 return app && (app->ime_composing || (app->ime_preedit && *app->ime_preedit) ||
                lpw_any_native_edit_ime_composing(app));
}

static void host_cancel_generation_effects(HostApp *app) {
 if (app->hwnd) {
  for (size_t i = 0; i < app->win_timer_count; i++) {
   KillTimer(app->hwnd, app->win_timers[i].timer_id);
  }
 }
 app->win_timer_count = 0;
 app->pending_timer_count = 0;
 lpw_async_set_window(&app->async_manager, nullptr);
 lpw_async_shutdown(&app->async_manager);
 memset(&app->async_manager, 0, sizeof(app->async_manager));
 if (app->hwnd) lpw_async_set_window(&app->async_manager, app->hwnd);
 lpw_ws_destroy(app->ws);
 app->ws = nullptr;
 for (size_t i = 0; i < app->queued_effect_count; i++) {
  lp_effect_req_free(&app->queued_effects[i]);
 }
 app->queued_effect_count = 0;
}

static bool host_admit_module_styled(HostApp *app,const char *path,LpNativeStylesheet *styles,char *error,size_t cap){
#define HMR_REFUSE(message) do{snprintf(error,cap,"%s",message);return false;}while(0)
 if(app->terminal||app->read_frame||app->phase!=LP_PHASE_IDLE||app->readiness!=LP_READY_ACCEPT_EXTERNAL)
  HMR_REFUSE("live generation is not idle");
 if(host_hmr_ime_active(app))
  HMR_REFUSE("HMR deferred: active IME composition in progress");
 if(app->native_hwnd_count||host_has_native_views(&app->mirror))
  HMR_REFUSE("native-view reconciliation required");
 if(app->epoch.reload==UINT32_MAX)HMR_REFUSE("reload epoch exhausted");
 wchar_t *wide=config_wide(path);WIN32_FILE_ATTRIBUTE_DATA facts={};
 if(!wide)HMR_REFUSE("invalid native module path");
 bool regular=GetFileAttributesExW(wide,GetFileExInfoStandard,&facts)!=0 && !(facts.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY);
 free(wide);uint64_t bytes=((uint64_t)facts.nFileSizeHigh<<32)|facts.nFileSizeLow;
 if(!regular||bytes>32*1024*1024)HMR_REFUSE("native module file size bound");
 const LpDevRuntimeApi *old=host_api(app);
 int32_t n=old->hmr_save(app->runtime_handle);
 if(n<0)HMR_REFUSE("live canonical checkpoint refused");
 uint8_t *checkpoint=(uint8_t *)malloc(n?(size_t)n:1);
 if(!checkpoint)HMR_REFUSE("checkpoint allocation refused");
 if(n)memcpy(checkpoint,(const void *)old->in_buf(app->runtime_handle),(size_t)n);
 LpDevModule module={};
 if(!lp_dev_module_load(path,&module,error,cap)){free(checkpoint);return false;}
 HostApp next={};next.runtime=module.api;next.dev_staging=true;
 next.cfg=app->cfg;next.engine=app->engine;next.measurer=app->measurer;
 next.epoch=app->epoch;next.epoch.reload++;next.pub_cap=app->pub_cap;next.held_cap=app->held_cap;
 next.vp=app->vp;next.inter={-1,-1,-1,-1,-1,NULL,0,0};lp_mirror_init(&next.mirror);
 next.runtime_handle=module.api->open();
 bool ready=next.runtime_handle && module.api->reserve(next.runtime_handle,(uint32_t)n>65536?(uint32_t)n:65536,next.pub_cap,next.held_cap)==LP_OK &&
  module.api->init(next.runtime_handle)==LP_OK;
 if(ready){
  if(n)memcpy((void *)module.api->in_buf(next.runtime_handle),checkpoint,(size_t)n);
  ready=module.api->hmr_restore(next.runtime_handle,(uint32_t)n,next.epoch.reload)==LP_OK;
 }
 free(checkpoint);
 if(ready && styles){ready=lp_native_stylesheet_retain(styles);if(ready)next.styles=styles;}
 else if(ready){
  std::string sheet(path);size_t slash=sheet.find_last_of("/\\");
  if(slash==std::string::npos)ready=false;
  else{
   sheet.resize(slash+1);sheet+="bundle.lpcss";size_t length=0;
   uint8_t *data=lpw_read_file(sheet.c_str(),&length);LpNativeError failure={};
   ready=data && lp_native_stylesheet_parse(data,length,&next.styles,&failure)==LP_NATIVE_READY;free(data);
  }
 }
 if(ready)ready=host_send_initialize(&next)&&!next.terminal&&
  !host_has_native_views(&next.mirror)&&next.phase==LP_PHASE_IDLE&&next.readiness==LP_READY_ACCEPT_EXTERNAL;
 LpScrollState *preserved_scrolls=nullptr;
 size_t preserved_scroll_count=0;
 if(ready){
  next.inter.focus_id=host_hmr_resolve_node(&app->mirror,&next.mirror,app->inter.focus_id);
  next.inter.hover_id=host_hmr_resolve_node(&app->mirror,&next.mirror,app->inter.hover_id);
  if(app->input_scroll_count>0){
   preserved_scrolls=(LpScrollState *)malloc(app->input_scroll_count*sizeof(*preserved_scrolls));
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
      preserved_scrolls[preserved_scroll_count++]={mapped,app->input_scrolls[i].scroll_x,app->input_scrolls[i].scroll_y};
     }
    }
    next.input_scrolls=preserved_scrolls;
    next.input_scroll_count=preserved_scroll_count;
   }
  }
 }
 if(ready){host_relayout(&next);ready=!next.terminal&&next.frame;}
 if(!ready){
  if(next.runtime_handle){module.api->dispose(next.runtime_handle);module.api->release(next.runtime_handle);}
  lp_dev_module_unload(&module);
  dev_unloaded_module_count++;
  free(preserved_scrolls);
  lp_mirror_free(&next.mirror);lp_native_frame_release(next.frame);lp_native_stylesheet_release(next.styles);
  for(size_t i=0;i<next.queued_effect_count;i++)lp_effect_req_free(&next.queued_effects[i]);free(next.queued_effects);
  snprintf(error,cap,"candidate refused: %.400s",next.terminal_msg[0]?next.terminal_msg:"migration/init/frame/command admission");return false;
 }
 host_cancel_generation_effects(app);
 int64_t next_edit_node=app->edit_cursor_init
  ? host_hmr_resolve_node(&app->mirror,&next.mirror,app->edit_node_id)
  : -1;
 uint32_t old_handle=app->runtime_handle;LpViewMirror old_mirror=app->mirror;
 LpNativeFrame *old_frame=app->frame;LpNativeStylesheet *old_styles=app->styles;
 LpScrollState *old_scrolls=app->input_scrolls;
 LpEffectReq *old_effects=app->queued_effects;
 app->runtime=next.runtime;app->runtime_handle=next.runtime_handle;app->epoch=next.epoch;
 app->generation=next.generation;app->next_seq=next.next_seq;app->delivery_commit=next.delivery_commit;
 app->phase=next.phase;app->readiness=next.readiness;app->mirror=next.mirror;app->frame=next.frame;app->styles=next.styles;
 app->inter=next.inter;app->input_scrolls=preserved_scrolls;app->input_scroll_count=preserved_scroll_count;
 app->queued_effects=next.queued_effects;app->queued_effect_count=next.queued_effect_count;app->queued_effect_cap=next.queued_effect_cap;
 app->mouse_down=false;app->drag_candidate=false;app->pending_high_surrogate=0;app->smooth_on=false;
 for(size_t i=0;i<app->native_edit_count;i++){
  int64_t mapped=host_hmr_resolve_node(&old_mirror,&app->mirror,app->native_edits[i].node_id);
  if(mapped>=0){
   for(size_t j=0;j<i;j++){
    if(app->native_edits[j].node_id==mapped){ mapped=-1; break; }
   }
  }
  app->native_edits[i].node_id=mapped;
 }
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
 app->css_diag_logged_sheet=nullptr;
 app->css_diag_logged_gen=0;
 old->dispose(old_handle);old->release(old_handle);
 host_dev_unload_active_module();
 dev_active_module=module;
 dev_active_module_loaded=true;
 dev_active_module_bytes=bytes;
 free(old_scrolls);
 free(old_effects);
 lp_mirror_free(&old_mirror);lp_native_frame_release(old_frame);lp_native_stylesheet_release(old_styles);
 if(app->queued_effect_count>0&&!app->terminal){
  host_process_queued_work(app,false);
  if(!app->terminal)host_relayout(app);
 }
 if(!app->terminal){
  lpw_reconcile_native_edits(app);
  if(!app->cfg.headless&&app->inter.focus_id>=0&&lpw_native_edit_is_mounted(app,app->inter.focus_id)){
   lpw_native_edit_focus_node(app,app->inter.focus_id);
  } else if(!app->cfg.headless&&app->hwnd){
   HWND cur_focus=GetFocus();
   if(!cur_focus || cur_focus!=app->hwnd) SetFocus(app->hwnd);
  }
 }
 if(app->hwnd)InvalidateRect(app->hwnd,NULL,FALSE);
 return true;
#undef HMR_REFUSE
}
static bool host_expect_stale_epoch(HostApp *app){
 if(app->epoch.reload<=1)return false;
 LpEpoch stale=app->epoch;stale.reload--;LpByteBuf request;lp_buf_init(&request);
 bool encoded=lp_req2_encode_drain(stale,app->next_seq,&request);const auto *api=host_api(app);
 if(encoded && request.len<=api->in_cap(app->runtime_handle)){
  memcpy((void *)api->in_buf(app->runtime_handle),request.data,request.len);
  int32_t status=api->dispatch(app->runtime_handle,(uint32_t)request.len,app->pub_cap,app->held_cap);
  uint32_t token=api->call_token(app->runtime_handle);LpRejectX reason={};char error[256]={};
  encoded=status==LP_FRAME_REFUSED && lp_rejectx_decode((const uint8_t *)api->public_buf(app->runtime_handle,token),
    api->public_len(app->runtime_handle,token),&reason,error,sizeof error) && reason.kind==0 && reason.code==1;
 } else encoded=false;
 lp_buf_free(&request);return encoded;
}
