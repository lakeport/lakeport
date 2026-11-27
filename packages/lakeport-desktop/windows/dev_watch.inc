/* Same-account local dev manifests transported over the configured SSH channel.
 * The compiler publishes immutable code/style files before replacing current.json.
 * Hashes are not signatures and native constructors are not sandboxed. */
static const char *dev_string(const JmVal *object,const char *name){
 const JmVal *value=jm_get(object,name);
 return value&&value->type==JM_STRING&&!memchr(value->str,0,value->str_len)?value->str:nullptr;
}
static bool dev_sha_valid(const char *value){
 if(!value||strlen(value)!=64)return false;
 for(size_t i=0;i<64;i++)if(!((value[i]>='0'&&value[i]<='9')||(value[i]>='a'&&value[i]<='f')))return false;
 return true;
}
static bool dev_digest(const uint8_t *bytes,size_t size,char out[65]){
 if(size>ULONG_MAX)return false;
 BCRYPT_ALG_HANDLE algorithm=nullptr;BCRYPT_HASH_HANDLE hash=nullptr;DWORD object_size=0,got=0;uint8_t result[32];uint8_t *object=nullptr;
 bool ok=BCryptOpenAlgorithmProvider(&algorithm,BCRYPT_SHA256_ALGORITHM,nullptr,0)>=0;
 if(ok)ok=BCryptGetProperty(algorithm,BCRYPT_OBJECT_LENGTH,(PUCHAR)&object_size,sizeof object_size,&got,0)>=0;
 if(ok){object=(uint8_t *)malloc(object_size);ok=object!=nullptr;}
 if(ok)ok=BCryptCreateHash(algorithm,&hash,object,object_size,nullptr,0,0)>=0;
 if(ok)ok=BCryptHashData(hash,(PUCHAR)bytes,(ULONG)size,0)>=0 && BCryptFinishHash(hash,result,sizeof result,0)>=0;
 if(hash)BCryptDestroyHash(hash);if(algorithm)BCryptCloseAlgorithmProvider(algorithm,0);free(object);
 if(ok){for(size_t i=0;i<32;i++)snprintf(out+2*i,3,"%02x",result[i]);out[64]=0;}
 return ok;
}
static uint8_t *dev_read(const char *path,size_t limit,size_t *length){
 *length=0;wchar_t *wide=config_wide(path);if(!wide)return nullptr;
 HANDLE file=CreateFileW(wide,GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_DELETE,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);free(wide);
 if(file==INVALID_HANDLE_VALUE)return nullptr;
 LARGE_INTEGER size;uint8_t *bytes=nullptr;DWORD got=0;
 if(GetFileSizeEx(file,&size)&&size.QuadPart>=0&&(uint64_t)size.QuadPart<=limit){
  bytes=(uint8_t *)malloc((size_t)size.QuadPart+1);
  if(bytes && (!ReadFile(file,bytes,(DWORD)size.QuadPart,&got,nullptr)||got!=(DWORD)size.QuadPart)){free(bytes);bytes=nullptr;}
  if(bytes){*length=got;bytes[got]=0;}
 }
 CloseHandle(file);return bytes;
}
static std::wstring dev_final_path(const char *path){
 wchar_t *wide=config_wide(path);if(!wide)return {};
 HANDLE file=CreateFileW(wide,FILE_READ_ATTRIBUTES,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,nullptr,OPEN_EXISTING,FILE_FLAG_BACKUP_SEMANTICS,nullptr);free(wide);
 if(file==INVALID_HANDLE_VALUE)return {};
 DWORD needed=GetFinalPathNameByHandleW(file,nullptr,0,FILE_NAME_NORMALIZED|VOLUME_NAME_DOS);
 std::wstring value;if(needed && needed<=32768){value.resize(needed);DWORD got=GetFinalPathNameByHandleW(file,&value[0],needed,FILE_NAME_NORMALIZED|VOLUME_NAME_DOS);if(got&&got<needed)value.resize(got);else value.clear();}
 CloseHandle(file);return value;
}
static bool dev_owned(HostApp *app,const char *path){
 if(!path||!app->cfg.dev_manifest)return false;
 std::string base(app->cfg.dev_manifest);size_t slash=base.find_last_of("/\\");if(slash==std::string::npos)return false;
 base.resize(slash);std::wstring root=dev_final_path(base.c_str()),file=dev_final_path(path);
 return !root.empty()&&file.size()>root.size()&&file[root.size()]==L'\\'&&CompareStringOrdinal(root.c_str(),(int)root.size(),file.c_str(),(int)root.size(),TRUE)==CSTR_EQUAL;
}
static void dev_json(const char *bytes,size_t size){
 putchar('"');for(size_t i=0;i<size;i++){unsigned char c=(unsigned char)bytes[i];if(c=='"'||c=='\\'){putchar('\\');putchar(c);}else if(c<32)printf("\\u%04x",c);else putchar(c);}putchar('"');
}
static void host_dev_emit(HostApp *app,const char *event,uint32_t id,bool ok,const char *reason){
 printf("{\"lakeportNativeDev\":1,\"pid\":%lu,\"sequence\":%u,\"reload\":%u,\"id\":%u,\"ok\":%s,\"event\":",(unsigned long)GetCurrentProcessId(),app->dev_sequence,app->epoch.reload,id,ok?"true":"false");dev_json(event,strlen(event));
 printf(",\"moduleSha256\":");dev_json(app->dev_module_sha,strlen(app->dev_module_sha));printf(",\"styleSha256\":");dev_json(app->dev_style_sha,strlen(app->dev_style_sha));
 printf(",\"reason\":");dev_json(reason?reason:"",reason?strlen(reason):0);printf(",\"texts\":[");bool first=true;
 for(size_t i=0;i<app->mirror.bucket_cap;i++){const LpMirrorNode *node=app->mirror.buckets[i];if(node&&node->kind==LP_NODE_TEXT){if(!first)putchar(',');first=false;dev_json(node->value?node->value:"",node->value_len);}}
 puts("]}");fflush(stdout);
}
static bool host_admit_stylesheet(HostApp *app,LpNativeStylesheet *styles,char *error,size_t cap){
 if(app->terminal||app->read_frame){snprintf(error,cap,"stylesheet reader/terminal admission refused");return false;}
 if(host_hmr_ime_active(app)){snprintf(error,cap,"HMR deferred: active IME composition in progress");return false;}
 if(!host_hmr_validate_live_native_views(app,error,cap))return false;
 HostApp next={};next.dev_staging=true;next.cfg=app->cfg;next.epoch=app->epoch;next.engine=app->engine;next.measurer=app->measurer;
 next.styles=styles;next.mirror=app->mirror;next.vp=app->vp;next.inter=app->inter;next.input_scrolls=app->input_scrolls;next.input_scroll_count=app->input_scroll_count;
 next.native_hwnds=app->native_hwnds;next.native_hwnd_count=app->native_hwnd_count;
 host_relayout(&next);
 if(next.terminal||!next.frame||!lp_native_stylesheet_retain(styles)){
  lp_native_frame_release(next.frame);snprintf(error,cap,"stylesheet frame refused: %.180s",next.terminal_msg);return false;
 }
 auto *old_frame=app->frame;auto *old_styles=app->styles;app->frame=next.frame;app->styles=styles;
 lp_native_frame_release(old_frame);lp_native_stylesheet_release(old_styles);
 if(!app->cfg.headless&&app->hwnd){
  sync_native_hwnds(app);
  lpw_reconcile_native_edits(app);
  InvalidateRect(app->hwnd,nullptr,FALSE);
 }
 return true;
}
static void host_dev_poll(HostApp *app){
 if(!app->cfg.dev_manifest)return;
 std::string stop(app->cfg.dev_manifest);size_t separator=stop.find_last_of("/\\");
 if(separator!=std::string::npos){
  stop.resize(separator+1);stop+="stop";wchar_t *wide=config_wide(stop.c_str());
  DWORD attributes=wide?GetFileAttributesW(wide):INVALID_FILE_ATTRIBUTES;free(wide);
  if(attributes!=INVALID_FILE_ATTRIBUTES){app->dev_stop_requested=true;if(app->hwnd)PostMessageW(app->hwnd,WM_CLOSE,0,0);return;}
 }
 if(app->terminal||app->read_frame||app->phase!=LP_PHASE_IDLE)return;
 if(host_hmr_ime_active(app)){app->dev_hmr_deferred=true;return;}
 app->dev_hmr_deferred=false;
 size_t length=0;uint8_t *raw=dev_read(app->cfg.dev_manifest,65536,&length);if(!raw)return;
 char digest[65]={},error[512]={};if(!dev_digest(raw,length,digest)){free(raw);return;}
 JmVal *manifest=jm_parse((const char *)raw,length,error,sizeof error);free(raw);
 uint32_t sequence=0;const char *schema=dev_string(manifest,"schema"),*platform=dev_string(manifest,"platform"),*kind=dev_string(manifest,"kind");
 if(!schema||strcmp(schema,"lakeport.dev-native-generation/1")||!platform||strcmp(platform,"windows")||!kind||!meta_u32(jm_get(manifest,"sequence"),&sequence)||!sequence){
  if(strcmp(app->dev_bad_manifest_sha,digest)){memcpy(app->dev_bad_manifest_sha,digest,65);host_dev_emit(app,"refused",0,false,"malformed native manifest");}jm_free(manifest);return;
 }
 if(sequence<=app->dev_sequence){jm_free(manifest);return;}
 app->dev_sequence=sequence;
 const char *module=dev_string(manifest,"module"),*module_sha=dev_string(manifest,"moduleSha256"),*sheet=dev_string(manifest,"styles"),*sheet_sha=dev_string(manifest,"stylesSha256"),*base=dev_string(manifest,"baseModuleSha256");
 bool style_only=!strcmp(kind,"styles");bool ok=(style_only||!strcmp(kind,"module"))&&dev_sha_valid(module_sha)&&dev_sha_valid(sheet_sha)&&dev_owned(app,sheet);
 if(style_only)ok=ok&&base&&!strcmp(base,app->dev_module_sha);else ok=ok&&dev_owned(app,module);
 LpNativeStylesheet *styles=nullptr;char actual[65]={};size_t size=0;
 if(ok){uint8_t *bytes=dev_read(sheet,16*1024*1024,&size);LpNativeError failure={};ok=bytes&&dev_digest(bytes,size,actual)&&!strcmp(actual,sheet_sha)&&lp_native_stylesheet_parse(bytes,size,&styles,&failure)==LP_NATIVE_READY;free(bytes);}
 if(ok&&!style_only){uint8_t *bytes=dev_read(module,32*1024*1024,&size);ok=bytes&&dev_digest(bytes,size,actual)&&!strcmp(actual,module_sha);free(bytes);}
 if(ok)ok=style_only?host_admit_stylesheet(app,styles,error,sizeof error):host_admit_module_styled(app,module,styles,error,sizeof error);
 if(ok){memcpy(app->dev_module_sha,module_sha,65);memcpy(app->dev_style_sha,sheet_sha,65);}
 lp_native_stylesheet_release(styles);
 host_dev_emit(app,ok?(style_only?"styles":"admitted"):"refused",0,ok,error[0]?error:ok?"":"candidate path/hash/base/style admission refused");jm_free(manifest);
}
static bool host_dev_control(HostApp *app,const char *line,size_t length){
 char error[256]={};JmVal *request=jm_parse(line,length,error,sizeof error);uint32_t id=0;
 if(request)meta_u32(jm_get(request,"id"),&id);const char *type=dev_string(request,"type");bool ok=false,quit=false;
 if(type&&!strcmp(type,"snapshot"))ok=true;
 else if(type&&!strcmp(type,"click")){
  const char *label=dev_string(request,"text");uint32_t serial=0;bool found=false;
  if(label){HostRead read(app);const LpLayoutNode *target=read?host_find_click_text(app,label):nullptr;if(target&&target->id>=0){serial=(uint32_t)target->id;found=true;}}
  else found=meta_u32(jm_get(request,"serial"),&serial);
  ok=found&&host_send_press(app,serial);if(ok){host_process_queued_work(app,false);host_relayout(app);}
 }else if(type&&!strcmp(type,"input")){
  uint32_t serial=0;const char *text=dev_string(request,"text");ok=text&&meta_u32(jm_get(request,"serial"),&serial)&&host_send_input(app,serial,text);if(ok){host_process_queued_work(app,false);host_relayout(app);}
 }else if(type&&!strcmp(type,"png")){
  const char *path=dev_string(request,"path");
  if(path){char *previous=app->cfg.headless_png;app->cfg.headless_png=exact_copy(path);ok=app->cfg.headless_png&&run_headless(app)==0;free(app->cfg.headless_png);app->cfg.headless_png=previous;}
 }else if(type&&!strcmp(type,"stale"))ok=host_expect_stale_epoch(app);
 else if(type&&!strcmp(type,"quit")){ok=true;quit=true;}
 host_dev_emit(app,type?type:"invalid",id,ok,error);jm_free(request);return !quit;
}
static int host_dev_session(HostApp *app){
 host_relayout(app);if(app->terminal||!app->frame)return 1;
 if(app->cfg.dev_manifest){size_t n=0;uint8_t *style=dev_read(app->cfg.css_path,16*1024*1024,&n);if(style)dev_digest(style,n,app->dev_style_sha);free(style);}
 host_dev_emit(app,"ready",0,true,"");
 HANDLE input=GetStdHandle(STD_INPUT_HANDLE);char line[65536];size_t used=0;bool running=true;
 while(running&&!app->terminal&&!app->dev_stop_requested){
  host_dev_poll(app);DWORD available=0;
  if(!PeekNamedPipe(input,nullptr,0,nullptr,&available,nullptr)){
   DWORD reason=GetLastError();if(reason==ERROR_BROKEN_PIPE||reason==ERROR_INVALID_HANDLE)break;return 1;
  }
  while(available--&&running){char ch;DWORD got=0;if(!ReadFile(input,&ch,1,&got,nullptr)||got!=1){running=false;break;}
   if(ch=='\n'){running=host_dev_control(app,line,used);used=0;}
   else if(ch!='\r'){if(used==sizeof line){host_dev_emit(app,"invalid",0,false,"control line too large");return 1;}line[used++]=ch;}
  }
  Sleep(25);
 }
 return app->terminal?1:0;
}
