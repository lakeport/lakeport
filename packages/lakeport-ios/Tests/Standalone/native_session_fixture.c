#include "native_session_fixture.h"
#include "../../../lakeport-desktop/linux/text_pango_native.h"
#include <stdatomic.h>
#include <limits.h>
#include <stdlib.h>
/* Real Pango measurements; only refusal/reentry are injected. No app decisions
 * or protocol frames are synthesized in this fixture. */
struct LpaiSessionTextProvider {
    atomic_uint refs;
    LpTextMeasurer *tm;
    LpNativeHostCallbacks base;
    bool fail;
    LpaiSessionTextHook hook;
    void *hook_context;
};
static bool retain_provider(void *context){
    LpaiSessionTextProvider *p=context;unsigned refs=atomic_load(&p->refs);
    while(refs&&refs<UINT_MAX){if(atomic_compare_exchange_weak(&p->refs,&refs,refs+1))return true;}return false;
}
void lpai_session_text_release(LpaiSessionTextProvider *p){if(p&&atomic_fetch_sub(&p->refs,1)==1){lp_measurer_destroy(p->tm);free(p);}}
static void release_provider(void *p){lpai_session_text_release(p);}
static void hook(LpaiSessionTextProvider *p){if(p->hook){LpaiSessionTextHook f=p->hook;void *c=p->hook_context;p->hook=NULL;p->hook_context=NULL;f(c);}}
static LpNativeStatus metrics(void *context,const LpNativeFontRequest *request,LpNativeFontMetrics *out,LpNativeError *error){
    LpaiSessionTextProvider *p=context;hook(p);if(p->fail)return LP_NATIVE_MEASUREMENT_FAILED;
    return p->base.font_metrics(p->base.context,request,out,error);
}
static LpNativeStatus measure(void *context,const LpNativeTextRequest *request,LpNativeShapedText *out,LpNativeError *error){
    LpaiSessionTextProvider *p=context;hook(p);if(p->fail)return LP_NATIVE_MEASUREMENT_FAILED;
    return p->base.measure_text(p->base.context,request,out,error);
}
LpaiSessionTextProvider *lpai_session_text_provider(const char *directory,LpNativeHostCallbacks *out){
    if(!directory||!out)return NULL;
    LpaiSessionTextProvider *p=calloc(1,sizeof(*p));if(!p)return NULL;atomic_init(&p->refs,1);
    LpPangoFontDirectory fonts={directory,false};LpPangoFontConfig config={false,&fonts,1};size_t missing=0;
    if(lp_measurer_create(1,1,&config,&p->tm,&missing)!=LP_PANGO_READY||missing){lp_measurer_destroy(p->tm);free(p);return NULL;}
    p->base=lp_measurer_pango_callbacks(p->tm);
    *out=(LpNativeHostCallbacks){.context=p,.retain_context=retain_provider,.release_context=release_provider,
        .font_metrics=metrics,.measure_text=measure,.font_environment_id=p->base.font_environment_id};return p;
}
void lpai_session_text_fail(LpaiSessionTextProvider *p,bool fail){if(p)p->fail=fail;}
void lpai_session_text_hook(LpaiSessionTextProvider *p,LpaiSessionTextHook f,void *context){if(p){p->hook=f;p->hook_context=context;}}
