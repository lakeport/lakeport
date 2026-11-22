/* Development-only resident host control. Artifact manifests are published by
 * the checked compiler with immutable files, then an atomic current.json rename.
 * Same-account code/constructors remain trusted; this is not a sandbox. */
static const char *dev_string(const JmVal *obj,const char *name){
 const JmVal *v=jm_get(obj,name);
 return v&&v->type==JM_STRING&&!memchr(v->str,0,v->str_len)?v->str:NULL;
}
static void dev_json_span(const char *bytes,size_t size){
 putchar('"');
 for(size_t i=0;i<size;i++){
  unsigned char c=(unsigned char)bytes[i];
  if(c=='"'||c=='\\'){putchar('\\');putchar(c);}
  else if(c<32)printf("\\u%04x",c);
  else putchar(c);
 }
 putchar('"');
}
static void host_dev_emit(HostApp *app,const char *event,uint32_t id,bool ok,const char *reason){
 printf("{\"lakeportNativeDev\":1,\"pid\":%ld,\"id\":%u,\"sequence\":%u,\"reload\":%u,\"ok\":%s,\"event\":",(long)getpid(),id,app->dev_sequence,app->epoch.reload,ok?"true":"false");
 dev_json_span(event,strlen(event));printf(",\"styleSha256\":");dev_json_span(app->dev_style_sha,strlen(app->dev_style_sha));
 printf(",\"moduleSha256\":");dev_json_span(app->dev_module_sha,strlen(app->dev_module_sha));
 if(app->dev_pixel_valid){printf(",\"pixelPremultipliedRgba\":[%u,%u,%u,%u]",app->dev_pixel[0],app->dev_pixel[1],app->dev_pixel[2],app->dev_pixel[3]);app->dev_pixel_valid=false;}
 printf(",\"reason\":");dev_json_span(reason?reason:"",reason?strlen(reason):0);
 printf(",\"texts\":[");bool first=true;
 for(size_t i=0;i<app->mirror.bucket_cap;i++){
  const LpMirrorNode *node=app->mirror.buckets[i];
  if(node&&node->kind==LP_NODE_TEXT){if(!first)putchar(',');first=false;dev_json_span(node->value?node->value:"",node->value_len);}
 }
 puts("]}");fflush(stdout);
}
static bool dev_sha_valid(const char *sha){
 if(!sha||strlen(sha)!=64)return false;
 for(size_t i=0;i<64;i++)if(!((sha[i]>='0'&&sha[i]<='9')||(sha[i]>='a'&&sha[i]<='f')))return false;
 return true;
}
static bool dev_owned_path(HostApp *app,const char *path){
 if(!path||path[0]!='/'||!app->cfg.dev_manifest)return false;
 char *dir=g_path_get_dirname(app->cfg.dev_manifest);
 char base[PATH_MAX],resolved[PATH_MAX];bool ok=false;
 if(realpath(dir,base)&&realpath(path,resolved)){
  size_t n=strlen(base);ok=!strncmp(base,resolved,n)&&resolved[n]=='/';
 }
 g_free(dir);return ok;
}
static bool dev_check_bytes(const uint8_t *bytes,size_t len,const char *sha){
 if(!bytes||!dev_sha_valid(sha))return false;
 char *actual=g_compute_checksum_for_data(G_CHECKSUM_SHA256,bytes,len);
 bool same=actual&&!strcmp(actual,sha);g_free(actual);return same;
}
static gboolean host_dev_poll(gpointer data){
 HostApp *app=data;
 if(app->terminal){app->dev_watch_source=0;return G_SOURCE_REMOVE;}
 if(app->read_frame||app->phase!=LP_PHASE_IDLE)return G_SOURCE_CONTINUE;
 if(host_hmr_ime_active(app)){app->dev_hmr_deferred=true;return G_SOURCE_CONTINUE;}
 app->dev_hmr_deferred=false;
 size_t len=0;uint8_t *raw=read_entire_file(app->cfg.dev_manifest,&len);
 if(!raw)return G_SOURCE_CONTINUE;
 char error[256]={0};
 char *manifest_sha=g_compute_checksum_for_data(G_CHECKSUM_SHA256,raw,len);
 JmVal *manifest=len<=65536?jm_parse((const char *)raw,len,error,sizeof(error)):NULL;free(raw);
 uint32_t seq=0;
 const char *schema=dev_string(manifest,"schema"),*platform=dev_string(manifest,"platform"),*kind=dev_string(manifest,"kind");
 if(!schema||strcmp(schema,"lakeport.dev-native-generation/1")||!platform||strcmp(platform,"linux")||
    !kind||!config_json_uint(jm_get(manifest,"sequence"),&seq)||!seq){
  if(manifest_sha&&strcmp(manifest_sha,app->dev_rejected_manifest_sha)){
   memcpy(app->dev_rejected_manifest_sha,manifest_sha,65);
   host_dev_emit(app,"refused",0,false,"invalid native generation manifest (schema/fields/JSON)");
  }
  g_free(manifest_sha);jm_free(manifest);return G_SOURCE_CONTINUE;
 }
 g_free(manifest_sha);
 if(seq<=app->dev_sequence){jm_free(manifest);return G_SOURCE_CONTINUE;}
 const char *styles=dev_string(manifest,"styles"),*style_sha=dev_string(manifest,"stylesSha256");
 const char *module=dev_string(manifest,"module"),*module_sha=dev_string(manifest,"moduleSha256");
 bool is_code=!strcmp(kind,"module"),is_style=!strcmp(kind,"styles");
 app->dev_sequence=seq;
 const char *base=dev_string(manifest,"baseModuleSha256");
 bool ok=(is_code||is_style)&&dev_owned_path(app,styles)&&dev_sha_valid(style_sha);
 if(is_style&&(!base||strcmp(base,app->dev_module_sha)))ok=false;
 if(!ok)snprintf(error,sizeof error,"invalid native generation manifest");
 size_t style_len=0;uint8_t *style_bytes=ok?read_entire_file(styles,&style_len):NULL;
 if(ok&&!dev_check_bytes(style_bytes,style_len,style_sha)){ok=false;snprintf(error,sizeof error,"stylesheet artifact hash mismatch");}
 LpNativeStylesheet *candidate_styles=NULL;LpNativeError style_error={0};
 if(ok&&lp_native_stylesheet_parse(style_bytes,style_len,&candidate_styles,&style_error)!=LP_NATIVE_READY){ok=false;snprintf(error,sizeof error,"stylesheet refused: %.180s",style_error.message);}
 free(style_bytes);
 if(ok&&is_code){
  size_t module_len=0;uint8_t *module_bytes=dev_owned_path(app,module)?read_entire_file(module,&module_len):NULL;
  ok=dev_check_bytes(module_bytes,module_len,module_sha);free(module_bytes);
  if(!ok)snprintf(error,sizeof error,"module artifact path/hash mismatch");
  if(ok)ok=host_admit_module_styled(app,module,candidate_styles,error,sizeof(error));
 } else if(ok)ok=host_admit_stylesheet(app,candidate_styles,error,sizeof(error));
 if(ok){memcpy(app->dev_style_sha,style_sha,65);if(is_code)memcpy(app->dev_module_sha,module_sha,65);}
 lp_native_stylesheet_release(candidate_styles);
 host_dev_emit(app,ok?(is_code?"admitted":"css"):"refused",0,ok,error);
 jm_free(manifest);return G_SOURCE_CONTINUE;
}
static void host_dev_watch_start(HostApp *app){
 if(!app->cfg.dev_manifest||app->dev_watch_source)return;
 app->dev_sequence=app->cfg.dev_sequence;
 if(dev_sha_valid(app->cfg.dev_module_sha))memcpy(app->dev_module_sha,app->cfg.dev_module_sha,65);
 size_t len=0;uint8_t *styles=read_entire_file(app->cfg.css_path,&len);
 if(styles){char *sha=g_compute_checksum_for_data(G_CHECKSUM_SHA256,styles,len);if(sha){memcpy(app->dev_style_sha,sha,65);g_free(sha);}free(styles);}
 app->dev_watch_source=g_timeout_add(100,host_dev_poll,app);
 host_dev_emit(app,"ready",0,true,"");
}
static gboolean host_dev_input(GIOChannel *channel,GIOCondition condition,gpointer data){
 HostApp *app=data;
 if(condition&G_IO_NVAL){app->dev_input_source=0;return G_SOURCE_REMOVE;}
 while(true){
  char *line=NULL;gsize size=0;GError *io_error=NULL;
  GIOStatus status=g_io_channel_read_line(channel,&line,&size,NULL,&io_error);
  if(status==G_IO_STATUS_AGAIN){g_free(line);g_clear_error(&io_error);break;}
  if(status!=G_IO_STATUS_NORMAL){g_free(line);g_clear_error(&io_error);app->dev_input_source=0;return G_SOURCE_REMOVE;}
  char error[256]={0};JmVal *request=size<=65536?jm_parse(line,size,error,sizeof(error)):NULL;g_free(line);
  uint32_t id=0;config_json_uint(jm_get(request,"id"),&id);
  const char *type=dev_string(request,"type");bool ok=type!=NULL;
  if(ok&&!strcmp(type,"quit")){host_dev_emit(app,"command",id,true,"");jm_free(request);g_main_loop_quit(app->dev_loop);return G_SOURCE_CONTINUE;}
  if(ok&&!strcmp(type,"click")){
   const char *label=dev_string(request,"label");uint32_t target=0;bool found=false;
   if(label){HostRead read=host_read_begin(app);const LpLayoutNode *node=host_find_click_label(app,label);if(node&&node->id>=0){target=(uint32_t)node->id;found=true;}host_read_end(&read);}
   ok=found&&host_send_press(app,target);
   if(ok){host_process_queued_work(app,false);host_relayout_and_redraw(app);}
  } else if(ok&&!strcmp(type,"input")){
   uint32_t serial=0;const char *text=dev_string(request,"text");
   ok=text&&config_json_uint(jm_get(request,"serial"),&serial)&&host_send_input(app,serial,text);
   if(ok){host_process_queued_work(app,false);host_relayout_and_redraw(app);}
  } else if(ok&&!strcmp(type,"pixel")){
   uint32_t x=0,y=0;
   ok=config_json_uint(jm_get(request,"x"),&x)&&config_json_uint(jm_get(request,"y"),&y)&&x<(uint32_t)app->cfg.width&&y<(uint32_t)app->cfg.height;
   if(ok){
    cairo_surface_t *surface=cairo_image_surface_create(CAIRO_FORMAT_ARGB32,app->cfg.width,app->cfg.height);
    ok=cairo_surface_status(surface)==CAIRO_STATUS_SUCCESS;
    if(ok){
     cairo_t *cr=cairo_create(surface);render_scene(app,cr,app->cfg.width,app->cfg.height);cairo_surface_flush(surface);
     ok=cairo_status(cr)==CAIRO_STATUS_SUCCESS;
     if(ok){uint32_t pixel;memcpy(&pixel,cairo_image_surface_get_data(surface)+(size_t)y*cairo_image_surface_get_stride(surface)+4*x,4);
      app->dev_pixel[0]=(uint8_t)(pixel>>16);app->dev_pixel[1]=(uint8_t)(pixel>>8);app->dev_pixel[2]=(uint8_t)pixel;app->dev_pixel[3]=(uint8_t)(pixel>>24);app->dev_pixel_valid=true;}
     cairo_destroy(cr);
    }
    cairo_surface_destroy(surface);
   }
  } else if(ok&&!strcmp(type,"stale")){
   LpEpoch stale=app->epoch;LpByteBuf bytes;lp_buf_init(&bytes);
   ok=stale.reload>0;
   if(ok){stale.reload--;ok=lp_req2_encode_drain(stale,app->next_seq,&bytes)&&!host_dispatch_raw(app,bytes.data,bytes.len,false)&&!app->terminal;}
   lp_buf_free(&bytes);
  } else if(ok&&strcmp(type,"snapshot"))ok=false;
  if(app->terminal)ok=false;
  host_dev_emit(app,"command",id,ok,ok?"":app->terminal?app->terminal_msg:"command refused");jm_free(request);
 }
 return G_SOURCE_CONTINUE;
}
static void host_dev_session(HostApp *app){
 app->dev_loop=g_main_loop_new(NULL,FALSE);
 host_dev_watch_start(app);
 GIOChannel *channel=g_io_channel_unix_new(STDIN_FILENO);GError *error=NULL;
 g_io_channel_set_encoding(channel,NULL,&error);g_clear_error(&error);
 g_io_channel_set_flags(channel,g_io_channel_get_flags(channel)|G_IO_FLAG_NONBLOCK,&error);g_clear_error(&error);
 app->dev_input_source=g_io_add_watch(channel,G_IO_IN|G_IO_HUP|G_IO_ERR|G_IO_NVAL,host_dev_input,app);
 g_io_channel_unref(channel);
 g_main_loop_run(app->dev_loop);
}
