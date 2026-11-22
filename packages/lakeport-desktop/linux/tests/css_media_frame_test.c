/* The seven real gallery media trees, through canonical complete props and
 * checked owning frames. Golden rectangles are supplied from pinned Chromium
 * results. Empty divs require no text shaping; this is not a font/paint test.
 */
#include "../../../lakeport-host/native/native_style_engine.h"
#include "../layout_native.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include "layout_canonical_fixture.h"

static unsigned checks,failures;
static const char *subject;
static void check(bool ok,const char *label) {
    checks++;if(!ok)failures++;
    printf("%s %u - %s: %s\n",ok?"ok":"not ok",checks,subject,label);
}
static bool retain_context(void *context){(void)context;return true;}
static void release_context(void *context){(void)context;}
static LpNativeStatus font_metrics(void *context,const LpNativeFontRequest *request,
                                  LpNativeFontMetrics *out,LpNativeError *error) {
    (void)context;(void)error;
    *out=(LpNativeFontMetrics){request->font_css_px*.8f,request->font_css_px*.2f, 0};
    return LP_NATIVE_READY;
}
static LpNativeStatus no_text(void *context,const LpNativeTextRequest *request,
                             LpNativeShapedText *out,LpNativeError *error) {
    (void)context;(void)request;(void)out;(void)error;
    return LP_NATIVE_MEASUREMENT_FAILED;
}
int main(int argc,char **argv) {
    if(argc!=3)return 2;
    FILE *f=fopen(argv[1],"rb");if(!f)return 2;
    if(fseek(f,0,SEEK_END))return 2;
    long size=ftell(f);if(size<=0||fseek(f,0,SEEK_SET))return 2;
    unsigned char *bytes=malloc((size_t)size);if(!bytes)return 2;
    if(fread(bytes,1,(size_t)size,f)!=(size_t)size)return 2;
    fclose(f);
    LpNativeHostCallbacks callbacks={.retain_context=retain_context,.release_context=release_context,
        .font_metrics=font_metrics,.measure_text=no_text,.font_environment_id=1};
    LpNativeEngine *engine=NULL;LpNativeStylesheet *sheet=NULL;LpNativeError error={0};
    if(lp_native_engine_create(&callbacks,&engine,&error)!=LP_NATIVE_READY)return 2;
    if(lp_native_stylesheet_parse(bytes,(size_t)size,&sheet,&error)!=LP_NATIVE_READY)return 2;
    free(bytes);
    LpViewMirror mirror;lp_mirror_init(&mirror);
    lc_add(&mirror,LC_CONTAINER,1,-1,NULL,"layout");
    for(uint32_t id=2;id<=4;id++)lc_add(&mirror,LC_CONTAINER,id,1,NULL,"panel");
    f=fopen(argv[2],"r");if(!f)return 2;
    char id[80];float width,height;int dark;unsigned cases=0;
    while(fscanf(f,"%79s %f %f %d",id,&width,&height,&dark)==4) {
        subject=id;float expected[4][4];
        for(unsigned node=0;node<4;node++)for(unsigned axis=0;axis<4;axis++)
            if(fscanf(f,"%f",&expected[node][axis])!=1)return 2;
        LpNativeFrameRequest request={.host_epoch={42,1,1},.mirror=&mirror,.stylesheet=sheet,
            .viewport=lp_viewport_make(width,height,1,1,dark!=0),.reject_unresolved_css=true,
            .motion_policy=LP_NATIVE_MOTION_AT_REST};
        LpNativeFrame *frame=NULL;LpNativeFrameReport report={0};
        LpNativeStatus status=lp_native_frame_build(engine,&request,&frame,&report,&error);
        check(status==LP_NATIVE_READY,"checked canonical frame publishes");
        if(status!=LP_NATIVE_READY)fprintf(stderr,"frame refusal %u: %s\n",status,error.message);
        check(report.unresolved_css_count==0,"frame has no reported unresolved CSS");
        if(frame)for(unsigned node=0;node<4;node++) {
            const LpLayoutNode *n=lp_native_frame_find(frame,(int64_t)node+1);
            check(n!=NULL,"canonical node retained in frame");
            if(n) {
                float actual[]={n->abs_x,n->abs_y,n->width,n->height};
                for(unsigned axis=0;axis<4;axis++) {
                    bool same=fabsf(actual[axis]-expected[node][axis])<.01f;
                    check(same,"native rectangle component matches pinned Chromium");
                    if(!same)fprintf(stderr,"%s node%u axis%u actual=%g browser=%g\n",id,node+1,axis,actual[axis],expected[node][axis]);
                }
            }
        }
        lp_native_frame_release(frame);cases++;
    }
    check(cases==7&&feof(f),"all seven golden subjects consumed");fclose(f);
    lp_mirror_free(&mirror);lp_native_stylesheet_release(sheet);lp_native_engine_release(engine);
    printf("1..%u\n",checks);return failures?1:0;
}
