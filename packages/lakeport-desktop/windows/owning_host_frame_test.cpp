#include "../../lakeport-host/native/native_style_engine.h"
static bool refuse_retain=false;
static bool test_frame_retain(LpNativeFrame *f){return !refuse_retain && lp_native_frame_retain(f);}
#define lp_native_frame_retain test_frame_retain
#define LAKEPORT_HOST_NO_MAIN 1
#define LAKEPORT_HOST_NO_BUILTIN_RUNTIME 1
#include "lakeport_windows_host.cpp"
#include <assert.h>
extern "C" void windows_runtime_fixture(LpViewMirror *);
extern "C" void windows_native_fixture(LpViewMirror *);
static HostApp *callback_app;
static int create_mode;
static HWND created_child;
static HWND create_test_child(HWND parent,const LpElementValue *props,void *) {
 assert(props);
 if(create_mode==1)return nullptr;
 created_child=CreateWindowExW(0,L"STATIC",L"test",WS_CHILD,0,0,10,10,parent,nullptr,GetModuleHandleW(nullptr),nullptr);
 assert(created_child && IsWindow(created_child));
 if(create_mode==2)callback_app->next_seq++;
 if(create_mode==3)((unsigned char *)&callback_app->epoch)[0]^=1;
 return created_child;
}
static int update_mode,updates;
static void update_test_child(HWND child,const LpElementValue *props,void *) {
 assert(props && IsWindow(child));updates++;
 if(update_mode==1)callback_app->next_seq++;
 if(update_mode==2)DestroyWindow(child);
}
int main(int argc,char **argv){
 assert(argc==2);HostApp app={};app.cfg.headless=true;lp_mirror_init(&app.mirror);
 app.measurer=lp_measurer_create(1,1);assert(app.measurer);
 auto cb=lp_measurer_dwrite_callbacks(app.measurer);LpNativeError error={};
 assert(lp_native_engine_create(&cb,&app.engine,&error)==LP_NATIVE_READY);
 FILE *file=fopen(argv[1],"rb");assert(file);fseek(file,0,SEEK_END);size_t size=ftell(file);rewind(file);auto *bytes=(unsigned char *)malloc(size);assert(bytes && fread(bytes,1,size,file)==size);fclose(file);
 assert(lp_native_stylesheet_parse(bytes,size,&app.styles,&error)==LP_NATIVE_READY);free(bytes);
 windows_runtime_fixture(&app.mirror);
 LpNativeFrameRequest r={};r.mirror=&app.mirror;r.stylesheet=app.styles;r.viewport=lp_viewport_make(640,480,1,1,false);
 assert(lp_native_frame_build(app.engine,&r,&app.frame,nullptr,&error)==LP_NATIVE_READY);
 assert(host_find_click_text(&app,"releases")->id==1);
 assert(!host_find_click_text(&app,"missing"));assert(!host_find_click_text(&app,""));
 auto *old=app.frame;assert(lp_native_frame_retain(old));
 {HOST_READ(&app);assert(host_frame(&app)==old);
  assert(host_set_scroll(&app,-1,11,22));r.scrolls=app.input_scrolls;r.scroll_count=app.input_scroll_count;
  assert(lp_native_frame_build(app.engine,&r,&app.frame,nullptr,&error)==LP_NATIVE_READY);
  assert(app.frame!=old && host_frame(&app)==old);
  {HOST_READ(&app);assert(host_frame(&app)==old);}
  assert(host_frame(&app)==old);assert(host_doc(&app)==lp_native_frame_document(old));
 }
 assert(host_frame(&app)==app.frame);
 // A nested retain failure must not borrow the outer guard's reference as its own.
 {HOST_READ(&app);assert(host_reader);auto *pinned=app.read_frame;
  refuse_retain=true;{HostRead failed(&app);assert(!failed && app.read_frame==nullptr && app.terminal);}
  assert(app.read_frame==pinned);refuse_retain=false;app.terminal=false;
 }
 // Host callers must return before touching missing geometry on a refused retain.

 const auto count=app.input_scroll_count;auto *scrolls=app.input_scrolls;
 app.input_scroll_count=SIZE_MAX/sizeof(LpScrollState);
 assert(!host_set_scroll(&app,9,1,2) && app.input_scrolls==scrolls);
 app.input_scroll_count=count;app.terminal=false;

 // Exercise real host staging and real invisible child HWNDs, through the production registry.
 windows_native_fixture(&app.mirror);callback_app=&app;app.cfg.headless=false;
 app.hwnd=CreateWindowExW(0,L"STATIC",L"test-parent",WS_POPUP,0,0,100,100,nullptr,nullptr,GetModuleHandleW(nullptr),nullptr);assert(app.hwnd);
 assert(lakeport_register_native_view("runtime-test",create_test_child,update_test_child,nullptr,nullptr));
 uint32_t mounts[16]={};create_mode=1;
 assert(stage_native_mounts(&app,&app.mirror,mounts)==0 && !app.native_hwnd_count && !app.terminal);
 create_mode=0;assert(stage_native_mounts(&app,&app.mirror,mounts)==1 && mounts[0]==9);
 assert(app.native_hwnd_count==1 && IsWindow(created_child));
 r.native_mounts=mounts;r.native_mount_count=1;r.host_epoch=app.epoch;
 assert(lp_native_frame_build(app.engine,&r,&app.frame,nullptr,&error)==LP_NATIVE_READY);
 sync_native_hwnds(&app);assert(updates==1 && !app.terminal && IsWindow(created_child));
 update_mode=1;sync_native_hwnds(&app);assert(updates==2 && !app.terminal && IsWindow(created_child));
 update_mode=2;sync_native_hwnds(&app);assert(updates==3 && app.terminal && !IsWindow(created_child));
 app.terminal=false;update_mode=0;
 if(IsWindow(created_child))DestroyWindow(created_child);free(app.native_hwnds[0].view_type);free(app.native_hwnds);app.native_hwnds=nullptr;app.native_hwnd_count=app.native_hwnd_cap=0;
 for(int mode=2;mode<=3;mode++) {
  create_mode=mode;app.terminal=false;
  assert(stage_native_mounts(&app,&app.mirror,mounts)==0 && app.terminal);
  assert(!IsWindow(created_child) && !app.native_hwnd_count);
 }
 DestroyWindow(app.hwnd);app.hwnd=nullptr;
 lp_mirror_free(&app.mirror);lp_measurer_destroy(app.measurer);lp_native_engine_release(app.engine);lp_native_stylesheet_release(app.styles);
 assert(lp_native_frame_document(old)->root->width==640);
 lp_native_frame_release(old);lp_native_frame_release(app.frame);free(app.input_scrolls);
 puts("PASS actual Windows host: canonical clickable-container lookup; production registry and HWND create refusal/success; sequence/epoch create reentry destroys child; update reentry; destroyed-child positioning fails terminal; HostRead and scroll lifetime");
}
