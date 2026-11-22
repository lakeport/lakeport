/* Independent callback/provenance controls over actual compiled LPCS.
 * Usage: test cases.lpcss; test --inventory any.lpcss. RETAINED is not support. */
#include "lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    LpCssDiagnosticCode code;
    LpCssDiagnosticPhase phase;
    LpCssDeclarationRef source;
    char *original_property,*original_value,*property,*value,*target;
    bool conditions_evaluated,node_present,node_matches;
} Record;
typedef struct Collector Collector;
struct Collector {
    Record *records;
    size_t count,capacity;
    const LpStyleQueryNode *expected_node;
    bool nested_enabled,nested_fired;
    const LpCssStylesheet *sheet;
    const LpStyleQueryNode *nested_node;
    LpViewport viewport;
    Collector *nested;
};
static int checks,failures;
#define CHECK(ok,label) do { checks++;if(!(ok)){failures++;printf("not ok %d - %s\n",checks,label);}else printf("ok %d - %s\n",checks,label); } while(0)
static char *copy_string(const char *s) {
    if(!s)return NULL;
    size_t size=strlen(s)+1;char *out=malloc(size);
    if(!out){fprintf(stderr,"test collector OOM\n");exit(2);}memcpy(out,s,size);return out;
}
static bool same(const char *a,const char *b) {return (!a&&!b)||(a&&b&&!strcmp(a,b));}
static void collect(const LpCssDiagnostic *d,void *context) {
    Collector *c=context;
    if(c->count==c->capacity){size_t cap=c->capacity?c->capacity*2:32;Record *r=realloc(c->records,cap*sizeof(*r));if(!r)exit(2);c->records=r;c->capacity=cap;}
    Record *r=&c->records[c->count++];
    *r=(Record){.code=d->code,.phase=d->phase,.source=d->source,.original_property=copy_string(d->original_property),.original_value=copy_string(d->original_value),.property=copy_string(d->property),.value=copy_string(d->value),.target=copy_string(d->target),.conditions_evaluated=d->conditions_evaluated,.node_present=d->node!=NULL,.node_matches=d->node==c->expected_node};
    /* No borrowed diagnostic/string/node pointers are retained in Record. */
    if(c->nested_enabled&&!c->nested_fired){
        c->nested_fired=true;
        LpCssDiagnosticOptions options={.sink=collect,.context=c->nested,.target="nested-target"};
        LpComputedStyle style;lpcss_cascade_compute_diagnostics(c->sheet,c->nested_node,NULL,c->viewport,&style,&options);lp_computed_style_free(&style);
    }
}
static void clear(Collector *c) {
    for(size_t i=0;i<c->count;i++){Record*r=&c->records[i];free(r->original_property);free(r->original_value);free(r->property);free(r->value);free(r->target);}free(c->records);*c=(Collector){0};
}
static bool load(const char *path,LpCssStylesheet *out) {
    FILE*f=fopen(path,"rb");if(!f)return false;
    if(fseek(f,0,SEEK_END)){fclose(f);return false;}long size=ftell(f);rewind(f);if(size<=0){fclose(f);return false;}
    unsigned char*b=malloc((size_t)size);if(!b){fclose(f);return false;}bool ok=fread(b,1,(size_t)size,f)==(size_t)size;fclose(f);char error[256]={0};if(ok)ok=lpcss_parse(b,(size_t)size,out,error,sizeof(error));free(b);if(!ok)fprintf(stderr,"decode: %s\n",error);return ok;
}
static bool has_class(const LpCssRule *r,const char *name) {
    if(!r->chain_len)return false;
    for(uint8_t i=0;i<r->chain[0].class_count;i++)if(!strcmp(r->chain[0].classes[i],name))return true;
    return false;
}
static uint32_t rule_for(const LpCssStylesheet *s,const char *cls,const char *property,const char *value,uint32_t *di) {
    for(uint32_t i=0;i<s->rule_count;i++)if(has_class(&s->rules[i],cls))for(uint16_t j=0;j<s->rules[i].decl_count;j++)if(same(s->rules[i].decls[j].property,property)&&same(s->rules[i].decls[j].raw_value,value)){*di=j;return i;}
    fprintf(stderr,"missing independent fixture rule %s/%s/%s\n",cls,property,value);exit(2);
}
static bool is_ref(const Record *r,uint32_t ri,uint32_t di) {return r->source.kind==LP_CSS_SOURCE_RULE&&r->source.container_index==ri&&r->source.section_index==UINT32_MAX&&r->source.declaration_index==di;}
static size_t count_event(const Collector *c,LpCssDiagnosticCode code,LpCssDiagnosticPhase phase,uint32_t ri,uint32_t di,const char *property) {
    size_t count=0;for(size_t i=0;i<c->count;i++){const Record*r=&c->records[i];if(r->code==code&&r->phase==phase&&is_ref(r,ri,di)&&(!property||same(r->property,property)))count++;}return count;
}
static LpComputedStyle compute(const LpCssStylesheet *sheet,const char *cls,Collector *c,LpViewport vp) {
    char *classes[]={(char*)cls};LpNodeStyle record={.classes=classes,.class_count=1};LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record};c->expected_node=&node;
    char target[]="observer-target";LpCssDiagnosticOptions options={.sink=collect,.context=c,.target=target};LpComputedStyle style;lpcss_cascade_compute_diagnostics(sheet,&node,NULL,vp,&style,&options);target[0]='X';c->expected_node=NULL;return style;
}
static void inventory(const LpCssStylesheet *s,Collector *out) {
    size_t expected=s->prop_def_count;
    for(uint32_t i=0;i<s->rule_count;i++)expected+=s->rules[i].decl_count;
    for(uint32_t i=0;i<s->keyframes_count;i++)for(uint16_t j=0;j<s->keyframes[i].stop_count;j++)expected+=s->keyframes[i].stops[j].decl_count;
    size_t returned=lpcss_audit_declarations(s,collect,out);CHECK(returned==expected&&out->count==expected,"inventory count includes all rule/stop/registration records");
    for(size_t n=0;n<out->count;n++){
        const Record*r=&out->records[n];CHECK(r->code==LP_CSS_DIAG_RETAINED&&r->phase==LP_CSS_PHASE_INVENTORY&&!r->conditions_evaluated&&!r->node_present,"inventory is retained-only and conditions not evaluated");
        if(r->source.kind==LP_CSS_SOURCE_RULE){uint32_t i=r->source.container_index,j=r->source.declaration_index;bool valid=i<s->rule_count&&j<s->rules[i].decl_count&&r->source.section_index==UINT32_MAX;CHECK(valid,"inventory rule identity uses valid array positions");if(valid)CHECK(same(r->original_property,s->rules[i].decls[j].property)&&same(r->original_value,s->rules[i].decls[j].raw_value),"inventory rule original tokens match referenced record");}
        else if(r->source.kind==LP_CSS_SOURCE_KEYFRAME){uint32_t k=r->source.container_index,st=r->source.section_index,d=r->source.declaration_index;bool valid=k<s->keyframes_count&&st<s->keyframes[k].stop_count&&d<s->keyframes[k].stops[st].decl_count;CHECK(valid,"inventory keyframe stop/declaration positions valid");if(valid)CHECK(same(r->original_property,s->keyframes[k].stops[st].decls[d].property)&&same(r->original_value,s->keyframes[k].stops[st].decls[d].raw_value),"inventory keyframe original tokens match referenced record");}
        else if(r->source.kind==LP_CSS_SOURCE_REGISTRATION){uint32_t i=r->source.container_index;bool valid=i<s->prop_def_count&&r->source.section_index==UINT32_MAX&&r->source.declaration_index==UINT32_MAX;CHECK(valid,"inventory registration identity positions valid");if(valid)CHECK(same(r->original_property,s->prop_defs[i].name)&&same(r->original_value,s->prop_defs[i].initial_value),"registration reports registered name/initial value");}
        else CHECK(false,"inventory source kind must be rule/keyframe/registration");
        bool duplicate=false;for(size_t j=0;j<n;j++)if(r->source.kind==out->records[j].source.kind&&r->source.container_index==out->records[j].source.container_index&&r->source.section_index==out->records[j].source.section_index&&r->source.declaration_index==out->records[j].source.declaration_index)duplicate=true;CHECK(!duplicate,"inventory reference is not duplicated");
    }
}
static void runtime_tests(LpCssStylesheet *s,LpViewport vp) {
    const struct {const char *cls,*prop,*raw,*canonical;LpCssDiagnosticCode code;LpCssDiagnosticPhase phase;} cases[]={
        {"filter-winner","filter","blur(2px)","filter",LP_CSS_DIAG_NO_SHARED_CONSUMER,LP_CSS_PHASE_WINNER},
        {"mask-winner","mask-image","linear-gradient(black, transparent)","mask-image",LP_CSS_DIAG_NO_SHARED_CONSUMER,LP_CSS_PHASE_WINNER},
        {"value-unresolved","width","65ch","width",LP_CSS_DIAG_VALUE_UNRESOLVED,LP_CSS_PHASE_WINNER},
        {"missing-var","width","var(--missing)",NULL,LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED,LP_CSS_PHASE_WINNER},
        {"short-missing","margin","var(--missing)",NULL,LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED,LP_CSS_PHASE_WINNER},
        {"layered","width","65ch","width",LP_CSS_DIAG_VALUE_UNRESOLVED,LP_CSS_PHASE_WINNER},
        {"important","width","65ch","width",LP_CSS_DIAG_VALUE_UNRESOLVED,LP_CSS_PHASE_WINNER},
        {"font-lowering","font","italic 700 32px/2 serif",NULL,LP_CSS_DIAG_UNSUPPORTED_LOWERING,LP_CSS_PHASE_ADMISSION},
        {"invalid-literal","width","not-a-length",NULL,LP_CSS_DIAG_INVALID_LITERAL,LP_CSS_PHASE_ADMISSION}};
    for(size_t i=0;i<sizeof(cases)/sizeof(*cases);i++){
        Collector c={0};LpComputedStyle style=compute(s,cases[i].cls,&c,vp);uint32_t di,ri=rule_for(s,cases[i].cls,cases[i].prop,cases[i].raw,&di);
        if(!strcmp(cases[i].cls,"font-lowering")) {
            CHECK(c.count==0,"modeled font does not emit unsupported diagnostics");
            CHECK(style.font_size==32,"font shorthand lowers exact size");
            CHECK(style.font_weight==700&&style.italic,"font shorthand lowers weight and style");
            CHECK(style.line_height_kind==LP_LH_NUMBER&&style.line_height==2,"font shorthand lowers unitless line height");
            CHECK(style.font_family&&!strcmp(style.font_family,"serif"),"font shorthand owns the exact family");
        } else CHECK(count_event(&c,cases[i].code,cases[i].phase,ri,di,cases[i].canonical)>0,"expected phase/code preserves original declaration array reference");
        for(size_t j=0;j<c.count;j++){Record*r=&c.records[j];CHECK(same(r->target,"observer-target")&&r->node_matches&&r->conditions_evaluated,"runtime callback copies target and observes current node/conditions");if(is_ref(r,ri,di))CHECK(same(r->original_property,cases[i].prop)&&same(r->original_value,cases[i].raw),"runtime original tokens survive lowering and substitution");}
        if(!strcmp(cases[i].cls,"missing-var"))CHECK(style.width.kind==LP_LEN_AUTO,"unresolved important substitution keeps unset winner over lower declarations");
        if(!strcmp(cases[i].cls,"invalid-literal"))CHECK(style.width.kind==LP_LEN_VALUE&&fabsf(style.width.px-10)<.001f,"invalid literal is rejected before winner selection");
        if(!strcmp(cases[i].cls,"short-missing"))CHECK(lp_len_resolve_or(style.margin_left,320,-999)==0,"missing shorthand keeps unset priority over earlier longhand");
        if(!strcmp(cases[i].cls,"filter-winner")){uint32_t losing_di,losing_ri=rule_for(s,"filter-winner","filter","blur(1px)",&losing_di);size_t losing=0;for(size_t j=0;j<c.count;j++)if(c.records[j].phase==LP_CSS_PHASE_WINNER&&is_ref(&c.records[j],losing_ri,losing_di))losing++;CHECK(losing==0,"losing same-property unknown declaration has no runtime winner diagnostic");}
        lp_computed_style_free(&style);clear(&c);
    }
    Collector c={0};LpComputedStyle style=compute(s,"short-vars",&c,vp);uint32_t di,ri=rule_for(s,"short-vars","margin","var(--size)",&di);const char *longhands[]={"margin-top","margin-right","margin-bottom","margin-left"};for(size_t i=0;i<4;i++)CHECK(count_event(&c,LP_CSS_DIAG_VALUE_UNRESOLVED,LP_CSS_PHASE_WINNER,ri,di,longhands[i])>0,"expanded unresolved longhand keeps shorthand source reference");for(size_t i=0;i<c.count;i++)if(is_ref(&c.records[i],ri,di)&&c.records[i].code==LP_CSS_DIAG_VALUE_UNRESOLVED)CHECK(same(c.records[i].original_property,"margin")&&same(c.records[i].original_value,"var(--size)")&&same(c.records[i].value,"65ch"),"variable/shorthand diagnostic retains original and substituted tokens");lp_computed_style_free(&style);clear(&c);
    style=compute(s,"losing-value",&c,vp);CHECK(c.count==0&&style.width.kind==LP_LEN_VALUE&&fabsf(style.width.px-20)<.001f,"losing unsupported value does not emit winner diagnostics");lp_computed_style_free(&style);clear(&c);
}
static void json_string(const char*s){if(!s){fputs("null",stdout);return;}putchar('"');for(const unsigned char*p=(const unsigned char*)s;*p;p++){if(*p=='"'||*p=='\\'){putchar('\\');putchar(*p);}else if(*p<32)printf("\\u%04x",*p);else putchar(*p);}putchar('"');}
static int inventory_json(const char *path){LpCssStylesheet s={0};if(!load(path,&s))return 2;Collector c={0};size_t count=lpcss_audit_declarations(&s,collect,&c);printf("{\"schema\":\"lakeport.css-declaration-inventory.v1\",\"scope\":\"retained records only; no support or rendering claim\",\"returnedCount\":%zu,\"records\":[",count);for(size_t i=0;i<c.count;i++){Record*r=&c.records[i];if(i)putchar(',');printf("{\"code\":%d,\"phase\":%d,\"source\":{\"kind\":%d,\"container\":%u,\"section\":%u,\"declaration\":%u},\"conditionsEvaluated\":%s,\"originalProperty\":",r->code,r->phase,r->source.kind,r->source.container_index,r->source.section_index,r->source.declaration_index,r->conditions_evaluated?"true":"false");json_string(r->original_property);fputs(",\"originalValue\":",stdout);json_string(r->original_value);fputs(",\"property\":",stdout);json_string(r->property);fputs(",\"value\":",stdout);json_string(r->value);fputs(",\"target\":",stdout);json_string(r->target);putchar('}');}puts("]}");clear(&c);lpcss_stylesheet_free(&s);return 0;}
int main(int argc,char **argv){
    if(argc==3&&!strcmp(argv[1],"--inventory"))return inventory_json(argv[2]);
    if(argc!=2){fprintf(stderr,"usage: css_declaration_diagnostics_test cases.lpcss | --inventory any.lpcss\n");return 2;}
    LpCssStylesheet s={0};if(!load(argv[1],&s))return 2;LpViewport vp=lp_viewport_make(800,600,1,1,false);Collector all={0};inventory(&s,&all);
    uint32_t di,ri=rule_for(&s,"inactive-media","filter","blur(9px)",&di);CHECK(!lpcss_media_matches(&s.rules[ri],vp),"inventory includes false media guard");ri=rule_for(&s,"inactive-supports","mask-image","linear-gradient(black, transparent)",&di);CHECK(!lpcss_supports_matches(&s.rules[ri]),"inventory includes false supports guard");
    /* Poison only priority metadata, retaining relative order and original arrays. */
    for(uint32_t i=0;i<s.rule_count;i++){s.rules[i].rule_index=700+i*13;for(uint16_t j=0;j<s.rules[i].decl_count;j++)s.rules[i].decls[j].decl_index=(uint16_t)(500+j*7);}
    for(uint32_t k=0;k<s.keyframes_count;k++)for(uint16_t st=0;st<s.keyframes[k].stop_count;st++)for(uint16_t d=0;d<s.keyframes[k].stops[st].decl_count;d++)s.keyframes[k].stops[st].decls[d].decl_index=(uint16_t)(300+d*5);
    Collector poisoned_inventory={0};inventory(&s,&poisoned_inventory);clear(&poisoned_inventory);
    runtime_tests(&s,vp);
    Collector nested={0},outer={0};char *classes[]={"value-unresolved"};LpNodeStyle rec={.classes=classes,.class_count=1};LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&rec};nested.expected_node=&node;outer.nested_enabled=true;outer.sheet=&s;outer.nested_node=&node;outer.viewport=vp;outer.nested=&nested;LpComputedStyle style=compute(&s,"filter-winner",&outer,vp);CHECK(outer.nested_fired&&nested.count>0&&outer.count>0,"callback can reenter diagnostics with isolated context");for(size_t i=0;i<nested.count;i++)CHECK(same(nested.records[i].target,"nested-target")&&nested.records[i].node_matches,"nested callbacks keep nested target/node");for(size_t i=0;i<outer.count;i++)CHECK(same(outer.records[i].target,"observer-target")&&outer.records[i].node_matches,"outer callbacks survive nested compute context");lp_computed_style_free(&style);clear(&nested);clear(&outer);
    Collector clean={0};style=compute(&s,"clean",&clean,vp);LpComputedStyle legacy;char *clean_classes[]={"clean"};LpNodeStyle clean_rec={.classes=clean_classes,.class_count=1};LpStyleQueryNode clean_node={.tag_kind=LP_TAG_KIND_DIV,.record=&clean_rec};lpcss_cascade_compute(&s,&clean_node,NULL,vp,&legacy);CHECK(clean.count==0&&style.width.kind==legacy.width.kind&&style.width.px==legacy.width.px&&style.opacity==legacy.opacity,"old cascade API remains behaviorally equivalent on clean fixture");lp_computed_style_free(&style);lp_computed_style_free(&legacy);clear(&clean);
    char *first_copy=all.count?copy_string(all.records[0].original_property):NULL;lpcss_stylesheet_free(&s);CHECK(all.count>0&&same(all.records[0].original_property,first_copy),"callback copies remain valid after stylesheet ownership ends");free(first_copy);clear(&all);printf("# %d checks, %d failures\n",checks,failures);return failures?1:0;
}
