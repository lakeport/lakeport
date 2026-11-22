/* Full independent browser corpus comparison with explicitly complete semantic attribute context. */
#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
static JmVal *read_json(const char *path){size_t n=0;char *s=jm_read_file(path,&n),error[100];JmVal *v=s?jm_parse(s,n,error,sizeof(error)):NULL;free(s);return v;}
static bool ascii_same(const char *a,const char *b){while(*a&&*b){unsigned char x=(unsigned char)*a++,y=(unsigned char)*b++;if(x>='A'&&x<='Z')x+=32;if(y>='A'&&y<='Z')y+=32;if(x!=y)return false;}return !*a&&!*b;}
static LpAttributeAvailability standard(const LpStyleQueryNode *n,const char *name,const char **value,size_t *length,void *context){(void)n;const JmVal *node=context;if(ascii_same(name,"id")){const JmVal *id=jm_get(node,"name");*value=jm_str(id);*length=id->str_len;return LP_ATTRIBUTE_PRESENT;}const JmVal *attrs=jm_get(node,"attributes");if(attrs)for(size_t i=0;i<attrs->count;i++)if(ascii_same(attrs->keys[i],name)){*value=jm_str(attrs->items[i]);*length=attrs->items[i]->str_len;return LP_ATTRIBUTE_PRESENT;}return LP_ATTRIBUTE_ABSENT;}
static const char *custom(const LpComputedStyle *s,const char *name){for(size_t i=0;i<s->custom.count;i++)if(!strcmp(s->custom.entries[i].key,name))return s->custom.entries[i].val;return "";}
int main(int argc,char **argv) {
    if(argc!=3&&argc!=4)return 2;
    JmVal *input=read_json(argv[1]),*reference=read_json(argv[2]);const JmVal *defs=jm_get(input,"nodes"),*queries=jm_get(reference,"queries");if(!defs||!queries)return 2;
    size_t count=defs->count;LpStyleQueryNode *nodes=calloc(count,sizeof(*nodes));LpNodeStyle *records=calloc(count,sizeof(*records));const LpStyleQueryNode **children=calloc(count*count,sizeof(*children));LpComputedStyle *computed=calloc(count,sizeof(*computed));if(!nodes||!records||!children||!computed)return 2;
    for(size_t i=0;i<count;i++) {
        const JmVal *def=defs->items[i];const char *tag=jm_get_str(def,"tag");nodes[i].tag_kind=!strcmp(tag,"#text")?LP_TAG_KIND_RAW_TEXT:(!strcmp(tag,"span")?LP_TAG_KIND_SPAN:(!strcmp(tag,"button")?LP_TAG_KIND_BUTTON:LP_TAG_KIND_DIV));nodes[i].record=&records[i];nodes[i].children=children+i*count;nodes[i].standard_attribute_query=standard;nodes[i].standard_attribute_context=(void *)def;
        if(!jm_get_bool(def,"enabled",true))nodes[i].pseudo_flags|=LP_PSEUDO_DISABLED;
        const JmVal *classes=jm_get(def,"classes"),*data=jm_get(def,"data");
        if(classes){records[i].classes=calloc(classes->count,sizeof(char *));records[i].class_count=classes->count;for(size_t j=0;j<classes->count;j++)records[i].classes[j]=(char *)jm_str(classes->items[j]);}
        if(data){records[i].attrs=calloc(data->count,sizeof(LpKeyVal));records[i].attr_count=data->count;for(size_t j=0;j<data->count;j++){records[i].attrs[j].key=data->keys[j];records[i].attrs[j].val=(char *)jm_str(data->items[j]);}}
        const JmVal *parent=jm_get(def,"parent");if(parent&&parent->type==JM_NUMBER){size_t p=(size_t)parent->num-1;if(p>=count)return 2;nodes[i].style_parent=&nodes[p];children[p*count+nodes[p].child_count++]=&nodes[i];}
    }
    LpCssStylesheet wire={0};bool use_wire=argc>3;
    if(use_wire){size_t size=0;char *bytes=jm_read_file(argv[3],&size),error[128];bool ok=bytes&&lpcss_parse((const uint8_t *)bytes,size,&wire,error,sizeof(error));free(bytes);CHECK(ok,"decode actual Lean extended selector oracle bytes");if(!ok)return 1;CHECK(wire.prop_def_count==67&&wire.has_placeholder_rules,"wire oracle composes predicates with registrations/media/supports/structural/placeholder");}
    unsigned valid=0,invalid=0,sensitive=0;
    for(size_t q=0;q<queries->count;q++) {
        const JmVal *row=queries->items[q],*expected=jm_get(row,"matches"),*error=jm_get(row,"error");const char *selector=jm_get_str(row,"selector");size_t n=strlen(selector)+20;char *css=malloc(n);snprintf(css,n,"%s{color:red;}",selector);LpCssStylesheet sheet={0};lpcss_supplement_from_css(&sheet,css,strlen(css));free(css);
        char marker[40];snprintf(marker,sizeof(marker),"--case-%zu",q);unsigned wire_rules=0;
        if(use_wire)for(uint32_t ri=0;ri<wire.rule_count;ri++)for(uint16_t di=0;di<wire.rules[ri].decl_count;di++)if(!strcmp(wire.rules[ri].decls[di].property,marker)){wire_rules++;break;}
        if(use_wire)CHECK(error&&error->type!=JM_NULL&&!strstr(selector," s]")?wire_rules==0:wire_rules>0,"actual emitted marker availability matches browser case classification");
        if(error&&error->type!=JM_NULL){if(strstr(selector," s]")){CHECK(sheet.rule_count==1,"spec-sensitive attr flag retained as native-only control; Chrome unsupported");
            if(use_wire){bool same=true;for(size_t ni=0;ni<count;ni++)if(nodes[ni].tag_kind!=LP_TAG_KIND_RAW_TEXT){bool actual=false;for(uint32_t ri=0;ri<wire.rule_count;ri++)for(uint16_t di=0;di<wire.rules[ri].decl_count;di++)if(!strcmp(wire.rules[ri].decls[di].property,marker)&&lpcss_selector_evaluate(&wire.rules[ri],&nodes[ni])==LP_SELECTOR_TRUE)actual=true;if(actual!=(strcmp(jm_get_str(defs->items[ni],"name"),"anchor")==0))same=false;}CHECK(same,"actual wire explicit-sensitive flag native-only control matches exact AbC anchor");}
            sensitive++;}else{CHECK(sheet.rule_count==0,"all invalid NOT/HAS/nested-HAS browser cases explicitly gated");invalid++;}lpcss_stylesheet_free(&sheet);continue;}
        valid++;bool same=sheet.rule_count==1;size_t got=0;
        printf("# browser query %zu %s\n",q,selector);
        for(size_t i=0;i<count;i++)if(nodes[i].tag_kind!=LP_TAG_KIND_RAW_TEXT){const char *name=jm_get_str(defs->items[i],"name");bool want=false;for(size_t e=0;expected&&e<expected->count;e++)if(!strcmp(jm_str(expected->items[e]),name))want=true;
            LpSelectorResult r=sheet.rule_count?lpcss_selector_evaluate(&sheet.rules[0],&nodes[i]):LP_SELECTOR_UNKNOWN;
            if(use_wire){r=LP_SELECTOR_FALSE;for(uint32_t ri=0;ri<wire.rule_count;ri++)for(uint16_t di=0;di<wire.rules[ri].decl_count;di++)if(!strcmp(wire.rules[ri].decls[di].property,marker)){LpSelectorResult x=lpcss_selector_evaluate(&wire.rules[ri],&nodes[i]);if(x==LP_SELECTOR_TRUE)r=LP_SELECTOR_TRUE;else if(x==LP_SELECTOR_UNKNOWN&&r!=LP_SELECTOR_TRUE)r=x;break;}}
            bool actual=r==LP_SELECTOR_TRUE;if(actual)got++;if(actual!=want||r==LP_SELECTOR_UNKNOWN){same=false;printf("# mismatch node=%s actual=%d browser=%d state=%d\n",name,actual,want,r);}}
        CHECK(same&&expected&&got==expected->count,"entire browser match set agrees, no excluded valid cases");lpcss_stylesheet_free(&sheet);
    }
    CHECK(valid==61&&invalid==4&&sensitive==1,"all66 browser cases accounted for independently");
    const char *css=jm_get_str(input,"stylesheet");LpCssStylesheet sheet={0};if(use_wire){sheet=wire;memset(&wire,0,sizeof(wire));}else lpcss_supplement_from_css(&sheet,css,strlen(css));LpViewport vp=lp_viewport_make(1280,800,1,1,false);
    for(size_t i=0;i<count;i++)if(nodes[i].tag_kind!=LP_TAG_KIND_RAW_TEXT){const LpComputedStyle *parent=NULL;if(nodes[i].style_parent)parent=&computed[nodes[i].style_parent-nodes];lpcss_cascade_compute(&sheet,&nodes[i],parent,vp,&computed[i]);}
    const JmVal *values=jm_get(reference,"computed");for(size_t v=0;v<values->count;v++){const JmVal *row=values->items[v],*props=jm_get(row,"properties");const char *name=jm_get_str(row,"node");size_t i=0;while(i<count&&strcmp(jm_get_str(defs->items[i],"name"),name))i++;if(i==count)return 2;
        bool same=true;for(size_t j=0;j<props->count;j++)if(strcmp(custom(&computed[i],props->keys[j]),jm_str(props->items[j])))same=false;CHECK(same,"original logical-selector max/WHERE specificity matches independent browser custom properties");
        const JmVal *before=jm_get(row,"before");LpStyleQueryNode pseudo=nodes[i];pseudo.pseudo_flags|=LP_PSEUDO_BEFORE;pseudo.style_parent=&nodes[i];pseudo.originating_element=&nodes[i];pseudo.suppress_inline_vars=true;LpComputedStyle style;lpcss_cascade_compute(&sheet,&pseudo,&computed[i],vp,&style);const char *content=jm_get_str(before,"content");LpColor color=0;bool parsed=lpcss_parse_color(jm_get_str(before,"color"),0xff000000,&color);
        CHECK(parsed&&style.color==color&&(!strcmp(content,"none")?!style.content:style.content&&!strcmp(style.content,"M")),"originating-element logical pseudo content/colour matches browser computed reference");lp_computed_style_free(&style);
    }
    for(size_t i=0;i<count;i++){lp_computed_style_free(&computed[i]);free(records[i].classes);free(records[i].attrs);}free(nodes);free(records);free(children);free(computed);lpcss_stylesheet_free(&sheet);jm_free(input);jm_free(reference);printf("1..%d\n",checks);return failures?1:0;
}
