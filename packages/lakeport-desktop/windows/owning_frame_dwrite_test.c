/* Actual DirectWrite callbacks and production shared C engine; no GUI. */
#include <assert.h>
#include <windows.h>
#include "text_dwrite.h"
static DWORD WINAPI reader_drop(LPVOID p){LpNativeFrame *f=p;assert(lp_native_frame_find(f,2));lp_native_frame_release(f);return 0;}
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../linux/tests/layout_canonical_fixture.h"
typedef struct {LpNativeHostCallbacks dw;bool fail;} CheckedProvider;
static bool refuse_hold(void *p){(void)p;return false;}
static bool hold(void *p){CheckedProvider *v=p;return v->dw.retain_context(v->dw.context);}
static void drop(void *p){CheckedProvider *v=p;v->dw.release_context(v->dw.context);}
static LpNativeStatus font(void *p,const LpNativeFontRequest *q,LpNativeFontMetrics *m,LpNativeError *e){CheckedProvider *v=p;return v->fail?LP_NATIVE_MEASUREMENT_FAILED:v->dw.font_metrics(v->dw.context,q,m,e);}
static LpNativeStatus measure(void *p,const LpNativeTextRequest *q,LpNativeShapedText *m,LpNativeError *e){CheckedProvider *v=p;return v->fail?LP_NATIVE_MEASUREMENT_FAILED:v->dw.measure_text(v->dw.context,q,m,e);}
int main(int argc,char **argv){
 assert(argc==2);FILE *f=fopen(argv[1],"rb");assert(f);fseek(f,0,SEEK_END);size_t size=ftell(f);rewind(f);unsigned char *bytes=malloc(size);assert(fread(bytes,1,size,f)==size);fclose(f);
 LpTextMeasurer *tm=lp_measurer_create(1,1);assert(tm);

 /* Real private font, long file stem and directory beyond the old 1024-byte path.
  * Extended paths are supplied explicitly; no platform long-path policy assumed. */
 char base[32768],dir[32768],file[32768],stem[300],families[1400];
 assert(GetTempPathA(sizeof(base),base));
 snprintf(dir,sizeof(dir),"\\\\?\\%slakeport-owned-fonts-%lu",base,(unsigned long)GetCurrentProcessId());
 assert(CreateDirectoryA(dir,NULL) || GetLastError()==ERROR_ALREADY_EXISTS);
 for(int i=0;i<12;i++){size_t n=strlen(dir);dir[n]='\\';memset(dir+n+1,'a'+i,90);dir[n+91]=0;assert(CreateDirectoryA(dir,NULL)||GetLastError()==ERROR_ALREADY_EXISTS);}
 memset(stem,'z',sizeof(stem)-1);stem[sizeof(stem)-1]=0;stem[200]=0;
 snprintf(file,sizeof(file),"%s\\%s.ttf",dir,stem);
 bool long_fixture=GetFileAttributesA("long.ttf")!=INVALID_FILE_ATTRIBUTES;
 assert(CopyFileA(long_fixture?"long.ttf":"C:\\Windows\\Fonts\\segoeui.ttf",file,FALSE));
 assert(lp_measurer_register_fonts_dir(tm,dir)==1);
 LpNativeHostCallbacks before=lp_measurer_dwrite_callbacks(tm);
 assert(lp_measurer_register_fonts_dir(tm,"C:\\lakeport-missing-font-directory")==0);
 assert(lp_measurer_dwrite_callbacks(tm).context==before.context);
 LpComputedStyle longstyle;lp_computed_style_init(&longstyle);
 snprintf(families,sizeof(families),"'%s', 'missing, quoted family', sans-serif",stem);
 free(longstyle.font_family);longstyle.font_family=_strdup(families);
 LpDwTextInfo fi={0};assert(lp_dwrite_resolve_style(tm,&longstyle,&fi));assert(fi.private_font);
 IDWriteTextLayout *layout=lp_dwrite_create_text_layout(tm,"Exact font",&longstyle,200,0,NULL);assert(layout);lp_dwrite_release(layout);
 /* Cache keys sharing >160 prefix still resolve independently. */
 memset(families,'q',900);strcpy(families+900,", sans-serif");
 free(longstyle.font_family);longstyle.font_family=_strdup(families);
 assert(lp_dwrite_resolve_style(tm,&longstyle,&fi));assert(fi.private_font==false);
 if(long_fixture) {
 char exactfamily[220];strcpy(exactfamily,"LakeportExact");memset(exactfamily+13,'x',180);exactfamily[193]=0;
 free(longstyle.font_family);longstyle.font_family=_strdup(exactfamily);
 assert(lp_dwrite_resolve_style(tm,&longstyle,&fi));assert(fi.private_font);
 assert(strcmp(fi.family_utf8,exactfamily)==0);
 LpTextMetrics exactmetrics={0};LpNativeError exacterr={0};
 assert(lp_measurer_measure_span(tm,(LpElementString){(const unsigned char *)"Exact font",10},&longstyle,200,0,&exactmetrics,&exacterr)==LP_NATIVE_READY);
 LpDwTextInfo painted={0};layout=lp_dwrite_create_text_layout(tm,"Exact font",&longstyle,200,0,&painted);assert(layout);
 assert(fabsf(ceilf(painted.width)-exactmetrics.width)<0.02f);lp_dwrite_release(layout);
 puts("PASS exact 193-byte internal family, private measure/paint layout parity");
 }

 lp_computed_style_free(&longstyle);
 assert(DeleteFileA(file));
 for(int i=0;i<13;i++){assert(RemoveDirectoryA(dir));char *slash=strrchr(dir,'\\');assert(slash);*slash=0;}
 CheckedProvider provider={lp_measurer_dwrite_callbacks(tm),false};
 LpNativeHostCallbacks cb={&provider,hold,drop,font,measure,1};LpNativeError err={0};
 LpNativeEngine *engine=NULL;assert(lp_native_engine_create(&cb,&engine,&err)==LP_NATIVE_READY);
 LpNativeEngine *saved_engine=engine;LpNativeHostCallbacks refusing=cb;refusing.retain_context=refuse_hold;
 assert(lp_native_engine_create(&refusing,&engine,&err)==LP_NATIVE_RESOURCE_FAILURE);assert(engine==saved_engine);
 LpComputedStyle style;lp_computed_style_init(&style);style.font_size=16;
 const char *vectors[]={"Hello world","one two three four five","line one\nline two",""};
 for(size_t i=0;i<4;i++){LpTextMetrics m={0};LpElementString span={(const unsigned char *)vectors[i],strlen(vectors[i])};assert(lp_measurer_measure_span(tm,span,&style,80,0,&m,&err)==LP_NATIVE_READY);assert(isfinite(m.width)&&isfinite(m.height));if(i<3)assert(m.lines>=1);}
 unsigned char nul[]={'a',0,'b'};LpTextMetrics m={0};assert(lp_measurer_measure_span(tm,(LpElementString){nul,3},&style,80,0,&m,&err)==LP_NATIVE_UNSUPPORTED_NUL);
 unsigned char exact[]={'x','y','z'};LpNativeTextRequest tq={0};tq.text=(LpElementString){exact,2};tq.style=&style;tq.font_css_px=16;tq.line_height_css_px=20;tq.half_leading_css_px=2;tq.max_width_css_px=INFINITY;
 LpNativeShapedText shaped={0};assert(cb.measure_text(cb.context,&tq,&shaped,&err)==LP_NATIVE_READY);assert(shaped.lines==1 && shaped.logical_width_css_px>0);
 LpTextMeasurer *second=lp_measurer_create(1,1);assert(second && second!=tm);LpTextMetrics other={0};assert(lp_measurer_measure_span(second,(LpElementString){exact,2},&style,80,0,&other,&err)==LP_NATIVE_READY);lp_measurer_destroy(second);
 LpNativeStylesheet *sheet=NULL;assert(lp_native_stylesheet_parse(bytes,size,&sheet,&err)==LP_NATIVE_READY);free(bytes);
 LpViewMirror mirror;lp_mirror_init(&mirror);lc_add(&mirror,LC_CONTAINER,1,-1,"",NULL);lc_add(&mirror,LC_TEXT,2,1,"Hello world",NULL);
 LpNativeFrameRequest r={0};r.host_epoch=(LpEpoch){1,2,3};r.mirror=&mirror;r.stylesheet=sheet;r.viewport=lp_viewport_make(640,480,1,1,false);
 LpNativeFrame *frame=NULL;assert(lp_native_frame_build(engine,&r,&frame,NULL,&err)==LP_NATIVE_READY);assert(frame);LpNativeFrame *old=frame;assert(lp_native_frame_retain(old));
 assert(lp_measurer_register_fonts_dir(tm,"C:\\Windows\\Fonts")==0);assert(lp_measurer_dwrite_callbacks(tm).context==before.context);
 assert(lp_native_frame_document(old)->root->width==640);assert(lp_native_frame_find(old,2));assert(lp_native_frame_mirror(old)!=&mirror);
 LpScrollState scroll={1,10,20};r.scrolls=&scroll;r.scroll_count=1;assert(lp_native_frame_build(engine,&r,&frame,NULL,&err)==LP_NATIVE_READY);assert(frame!=old);size_t count=0;assert(lp_native_frame_scrolls(frame,&count)&&count==1);assert(lp_native_frame_scrolls(old,&count)==NULL || count==0);
 LpNativeFrame *prior=frame;uint32_t unknown=999;r.native_mounts=&unknown;r.native_mount_count=1;
 assert(lp_native_frame_build(engine,&r,&frame,NULL,&err)==LP_NATIVE_INVALID_INPUT);assert(frame==prior);r.native_mount_count=0;r.native_mounts=NULL;
 lp_native_engine_set_fast_path(engine,false);
 provider.fail=true;assert(lp_native_frame_build(engine,&r,&frame,NULL,&err)==LP_NATIVE_MEASUREMENT_FAILED);assert(frame==prior);provider.fail=false;
 lp_mirror_free(&mirror);lp_native_stylesheet_release(sheet);lp_native_engine_release(engine);lp_measurer_destroy(tm);
 assert(lp_native_frame_find(old,2));assert(lp_native_frame_find(frame,2));lp_native_frame_release(old);
 HANDLE reader=CreateThread(NULL,0,reader_drop,frame,0,NULL);assert(reader);
 assert(WaitForSingleObject(reader,30000)==WAIT_OBJECT_0);CloseHandle(reader);lp_computed_style_free(&style);
 puts("PASS actual DirectWrite/shared frames: measured vectors, exact root width, NUL refusal, scroll snapshots, callback refusal/prior identity, independent provider and canonical lifetime");return 0;
}
