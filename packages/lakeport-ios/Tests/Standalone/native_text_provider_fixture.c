#include "native_text_provider_fixture.h"
#include <pthread.h>
#include <string.h>
typedef struct { LpNativeHostCallbacks callbacks;int result; } Probe;
static void *probe(void *pointer){
    Probe *p=pointer;LpComputedStyle style;lp_computed_style_init(&style);
    LpNativeFontRequest font={.style=&style,.font_css_px=16,.viewport=lp_viewport_make(800,600,1,1,false)};
    LpNativeTextRequest text={.text={(const unsigned char *)"probe",5},.style=&style,.font_css_px=16,
        .line_height_css_px=20,.max_width_css_px=100,.viewport=font.viewport};
    LpNativeFontMetrics fm={123,456, 0};LpNativeShapedText tm={123,456,789,9};LpNativeError error={0};
    LpNativeStatus a=p->callbacks.font_metrics(p->callbacks.context,&font,&fm,&error);
    LpNativeStatus b=p->callbacks.measure_text(p->callbacks.context,&text,&tm,&error);
    bool retained=p->callbacks.retain_context(p->callbacks.context);
    if(retained)p->callbacks.release_context(p->callbacks.context);
    p->result=a==LP_NATIVE_INVALID_INPUT&&b==LP_NATIVE_INVALID_INPUT&&retained&&
        fm.ascent_css_px==123&&fm.descent_css_px==456&&tm.logical_width_css_px==123&&tm.lines==9;
    lp_computed_style_free(&style);return NULL;
}
int lpai_text_provider_foreign_probe(const LpNativeHostCallbacks *callbacks){
    if(!callbacks||!callbacks->context||!callbacks->font_metrics||!callbacks->measure_text||
       !callbacks->retain_context||!callbacks->release_context)return 0;
    Probe p={.callbacks=*callbacks};pthread_t thread;
    if(pthread_create(&thread,NULL,probe,&p)||pthread_join(thread,NULL))return 0;
    return p.result;
}
