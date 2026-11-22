/* Checked timing representation, CSS integer admission and keyframe provenance.
 * Fixture is actual compiler output; no clock/layout/paint implementation copy.
 */
#include "lpcss_native.h"
#include <limits.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static LpCssStylesheet sheet;
static unsigned checks,failures,resources,invalid,substitution,unsupported;
static bool bad_source;
static LpCssSourceKind resource_kind;
static const char *subject,*expected_property;
static LpViewport viewport;
static void check(bool ok,const char *label) {
    checks++;if(!ok)failures++;
    printf("%s %u - %s: %s\n",ok?"ok":"not ok",checks,subject,label);
}
static void diagnostic(const LpCssDiagnostic *d,void *context) {
    (void)context;const LpCssDecl *decl=NULL;
    if(d->source.kind==LP_CSS_SOURCE_RULE&&d->source.container_index<sheet.rule_count) {
        const LpCssRule *r=&sheet.rules[d->source.container_index];
        if(d->source.declaration_index<r->decl_count)decl=&r->decls[d->source.declaration_index];
    } else if(d->source.kind==LP_CSS_SOURCE_KEYFRAME&&d->source.container_index<sheet.keyframes_count) {
        const LpCssKeyframes *k=&sheet.keyframes[d->source.container_index];
        if(d->source.section_index<k->stop_count) {
            const LpCssKeyframeStop *s=&k->stops[d->source.section_index];
            if(d->source.declaration_index<s->decl_count)decl=&s->decls[d->source.declaration_index];
        }
    }
    if(!decl||!d->original_property||!d->original_value||strcmp(decl->property,d->original_property)||strcmp(decl->raw_value,d->original_value))bad_source=true;
    if(d->code==LP_CSS_DIAG_RESOURCE_FAILURE) {
        resources++;
        if(d->source.kind!=resource_kind||!expected_property||strcmp(d->original_property,expected_property))bad_source=true;
    }
    if(d->code==LP_CSS_DIAG_INVALID_LITERAL)invalid++;
    if(d->code==LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED)substitution++;
    if(d->code==LP_CSS_DIAG_UNSUPPORTED_LOWERING) {
        unsupported++;
        if(d->source.kind!=resource_kind)bad_source=true;
    }
}
static LpCssDiagnosticOptions options={.sink=diagnostic,.target="animation-timing-limits"};
static void reset(const char *name,LpCssSourceKind kind,const char *property) {
    subject=name;resources=invalid=substitution=unsupported=0;bad_source=false;resource_kind=kind;expected_property=property;
}
static LpCssComputeStatus compute(const char *name,LpComputedStyle *out) {
    char *classes[]={(char*)name};LpNodeStyle record={.classes=classes,.class_count=1};
    LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record};
    return lpcss_cascade_compute_checked(&sheet,&node,NULL,viewport,out,&options);
}
static LpCssComputeStatus inline_timing(const char *value,LpComputedStyle *out) {
    char *classes[]={"huge-var"};LpKeyVal variables[]={{"--timing",(char*)value}};
    LpNodeStyle record={.classes=classes,.class_count=1,.vars=variables,.var_count=1};
    LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record};
    return lpcss_cascade_compute_checked(&sheet,&node,NULL,viewport,out,&options);
}
static LpComputedStyle safe_style(void) {
    LpComputedStyle out={0};reset("safe",LP_CSS_SOURCE_RULE,NULL);
    check(compute("safe",&out)==LP_CSS_COMPUTE_OK,"owned control style computes");
    check(out.anim_timing.kind==LP_TF_STEPS&&out.anim_timing.steps==4,"control animation has exact steps count");
    return out;
}
static void refused(const char *name,const char *property) {
    LpComputedStyle out=safe_style();unsigned char before[sizeof(out)];memcpy(before,&out,sizeof(out));
    reset(name,LP_CSS_SOURCE_RULE,property);
    check(compute(name,&out)==LP_CSS_COMPUTE_RESOURCE_FAILURE,"unrepresentable positive CSS integer refuses as resource failure");
    check(!memcmp(before,&out,sizeof(out)),"failed compute preserves complete destination and owning pointers");
    check(out.font_family&&strstr(out.font_family,"Ahem"),"previous owned font remains readable");
    check(out.anim_name&&!strcmp(out.anim_name,"fade"),"previous owned animation name remains readable");
    check(resources==1&&!invalid&&!substitution&&!bad_source,"one resource diagnostic retains exact authored rule declaration");
    lp_computed_style_free(&out);
}
static void sampled_failure(const char *name,bool initial_resolved) {
    LpComputedStyle style={0};reset(name,LP_CSS_SOURCE_RULE,NULL);
    check(compute(name,&style)==LP_CSS_COMPUTE_OK,"oversized keyframe-only timing does not corrupt base cascade");
    unsigned char style_before[sizeof(style)];memcpy(style_before,&style,sizeof(style));
    LpAnimSample sample;memset(&sample,0,sizeof(sample));sample.applies=true;sample.has_opacity=true;sample.opacity=.375f;
    unsigned char before[sizeof(sample)];memcpy(before,&sample,sizeof(sample));bool resolved=initial_resolved;
    reset(name,LP_CSS_SOURCE_KEYFRAME,"animation-timing-function");
    check(lpcss_animation_sample_checked(&sheet,&style,viewport,100,100,500,&sample,&resolved,&options)==LP_CSS_COMPUTE_RESOURCE_FAILURE,"checked keyframe timing refuses before narrowing");
    check(!memcmp(before,&sample,sizeof(sample))&&resolved==initial_resolved,"failed sample preserves sample and independent resolved output");
    check(!memcmp(style_before,&style,sizeof(style)),"sampling failure preserves owning computed style");
    check(resources==1&&!invalid&&!bad_source,"resource diagnostic identifies exact keyframe timing declaration");
    lp_computed_style_free(&style);
}
int main(int argc,char **argv) {
    if(argc!=2)return 2;
    FILE *f=fopen(argv[1],"rb");if(!f)return 2;
    if(fseek(f,0,SEEK_END))return 2;
    long size=ftell(f);if(size<=0||fseek(f,0,SEEK_SET))return 2;
    unsigned char *bytes=malloc((size_t)size);if(!bytes)return 2;
    if(fread(bytes,1,(size_t)size,f)!=(size_t)size)return 2;
    fclose(f);char error[256]={0};bool parsed=lpcss_parse(bytes,(size_t)size,&sheet,error,sizeof(error));free(bytes);
    if(!parsed){fprintf(stderr,"%s\n",error);return 2;}
    viewport=lp_viewport_make(800,600,1,1,false);
    const char *longhands[]={"huge","huge-plus","huge-long","huge-var"};
    for(size_t i=0;i<sizeof(longhands)/sizeof(longhands[0]);i++)refused(longhands[i],"animation-timing-function");
    refused("huge-shorthand","animation");refused("huge-shorthand-var","animation");
    refused("transition-huge","transition");
    const char *invalids[]={"fraction","exponent","junk","zero","negative","none-one"};
    for(size_t i=0;i<sizeof(invalids)/sizeof(invalids[0]);i++) {
        LpComputedStyle out={0};reset(invalids[i],LP_CSS_SOURCE_RULE,NULL);
        check(compute(invalids[i],&out)==LP_CSS_COMPUTE_OK,"invalid integer syntax/range is distinct from resource exhaustion");
        check(out.anim_timing.kind==LP_TF_STEPS&&out.anim_timing.steps==3,"invalid literal does not erase earlier valid declaration");
        check(invalid==1&&!resources&&!bad_source,"invalid literal has exact admission diagnostic");lp_computed_style_free(&out);
    }
    LpComputedStyle out={0};reset("bad-substitution",LP_CSS_SOURCE_RULE,NULL);
    check(compute("bad-substitution",&out)==LP_CSS_COMPUTE_OK,"invalid substitution follows unset semantics");
    check(out.anim_timing.kind==LP_TF_CUBIC&&out.anim_timing.x1==.25f&&out.anim_timing.y1==.1f,"invalid winning substitution uses initial ease instead of reviving lower value");
    check(substitution==1&&!resources&&!bad_source,"invalid substitution is diagnosed at its original declaration");lp_computed_style_free(&out);
    const char *valids[]={"limit","plus","keyframe-limit","transition-limit"};
    for(size_t i=0;i<sizeof(valids)/sizeof(valids[0]);i++) {
        reset(valids[i],LP_CSS_SOURCE_RULE,NULL);memset(&out,0,sizeof(out));
        check(compute(valids[i],&out)==LP_CSS_COMPUTE_OK,"representable boundary computes after prior resource failures");
        if(i<2)check(out.anim_timing.kind==LP_TF_STEPS&&out.anim_timing.steps==(i==0?INT32_MAX:4),"positive sign/leading zeros and int32 maximum retain exact counts");
        if(i==3) {LpCssTransitionItem item={0};check(lpcss_transition_item_at(&out,0,&item)&&item.timing.kind==LP_TF_STEPS&&item.timing.steps==INT32_MAX,"transition path shares the same checked integer domain");}
        else {
            LpAnimSample sample={0};bool resolved=false;
            check(lpcss_animation_sample_checked(&sheet,&out,viewport,100,100,500,&sample,&resolved,&options)==LP_CSS_COMPUTE_OK&&resolved,"representable animation timing samples");
            check(sample.applies&&sample.has_opacity&&isfinite(sample.opacity),"valid timing produces finite active opacity");
        }
        check(!resources&&!bad_source,"no stale resource state or invalid provenance leaks across calls");lp_computed_style_free(&out);
    }
    sampled_failure("keyframe-huge",false);sampled_failure("keyframe-huge",true);
    sampled_failure("keyframe-var",false);sampled_failure("keyframe-var",true);
    const char *comments[]={"steps(3/**/, end)","steps(3, end/**/)","/**/steps(3, end)/**/"};
    for(size_t i=0;i<sizeof(comments)/sizeof(comments[0]);i++) {
        memset(&out,0,sizeof(out));reset(comments[i],LP_CSS_SOURCE_RULE,NULL);
        check(inline_timing(comments[i],&out)==LP_CSS_COMPUTE_OK,"runtime custom-property comments remain valid CSS trivia");
        check(out.anim_timing.kind==LP_TF_STEPS&&out.anim_timing.steps==3&&out.anim_timing.step_pos==0,"comment-aware animation parsing retains exact steps and position");
        check(!resources&&!invalid&&!substitution&&!bad_source,"valid runtime trivia has no invalid or resource diagnostic");lp_computed_style_free(&out);
    }
    memset(&out,0,sizeof(out));reset("runtime cubic comments",LP_CSS_SOURCE_RULE,NULL);
    check(inline_timing("cubic-bezier(.2/**/, .3, .7, .8)",&out)==LP_CSS_COMPUTE_OK,"runtime cubic arguments accept comment trivia");
    check(out.anim_timing.kind==LP_TF_CUBIC&&out.anim_timing.x1==.2f&&out.anim_timing.y1==.3f&&out.anim_timing.x2==.7f&&out.anim_timing.y2==.8f,"runtime cubic control points are parsed without fallback ease");lp_computed_style_free(&out);
    memset(&out,0,sizeof(out));reset("runtime comment token boundary",LP_CSS_SOURCE_RULE,NULL);
    check(inline_timing("steps(3/**/0, end)",&out)==LP_CSS_COMPUTE_OK,"invalid comment-separated integer follows unset semantics");
    check(out.anim_timing.kind==LP_TF_CUBIC&&out.anim_timing.x1==.25f&&out.anim_timing.y1==.1f,"comment does not join separate integer tokens");
    check(substitution==1&&!resources&&!bad_source,"invalid runtime token boundary retains substitution diagnostic");lp_computed_style_free(&out);
    memset(&out,0,sizeof(out));reset("unmodeled-linear",LP_CSS_SOURCE_RULE,NULL);
    check(compute("unmodeled-linear",&out)==LP_CSS_COMPUTE_OK,"linear(0, 1) easing computes natively since M8r");
    check(out.anim_timing.kind==LP_TF_LINEAR_FN&&out.anim_timing.linear_count==2&&!unsupported&&!invalid&&!resources&&!bad_source,"linear(0, 1) parses cleanly without unsupported diagnostic");
    lp_computed_style_free(&out);
    const char *unmodeled[]={"unmodeled-step-math","unmodeled-cubic-math"};
    for(size_t i=0;i<sizeof(unmodeled)/sizeof(unmodeled[0]);i++) {
        memset(&out,0,sizeof(out));reset(unmodeled[i],LP_CSS_SOURCE_RULE,NULL);
        check(compute(unmodeled[i],&out)==LP_CSS_COMPUTE_OK,"unmodeled easing is separate from invalid CSS/resource failure");
        check(unsupported==1&&!invalid&&!resources&&!bad_source,"fallback easing has an exact authored unsupported diagnostic");
        if(i==1)check(out.anim_timing.kind!=LP_TF_STEPS,"unmodeled winning math does not revive an earlier declaration");
        lp_computed_style_free(&out);
    }
    memset(&out,0,sizeof(out));reset("keyframe-unmodeled",LP_CSS_SOURCE_RULE,NULL);
    check(compute("keyframe-unmodeled",&out)==LP_CSS_COMPUTE_OK,"base style computes for keyframe linear() easing");
    LpAnimSample unresolved_sample={0};bool unresolved_resolved=false;
    reset("keyframe-unmodeled",LP_CSS_SOURCE_KEYFRAME,NULL);
    check(lpcss_animation_sample_checked(&sheet,&out,viewport,100,100,500,&unresolved_sample,&unresolved_resolved,&options)==LP_CSS_COMPUTE_OK,"keyframe linear(0, 1) samples cleanly since M8r");
    check(unresolved_resolved&&unresolved_sample.applies&&!unsupported&&!invalid&&!resources&&!bad_source,"keyframe linear(0, 1) resolves without unsupported diagnostic");
    lp_computed_style_free(&out);
    lpcss_stylesheet_free(&sheet);printf("1..%u\n",checks);return failures?1:0;
}
