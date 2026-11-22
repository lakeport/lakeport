/* All supplied independent real Tailwind computed-style scenarios; no native exclusions. */
#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
static JmVal *json(const char *p){size_t len=0;char *s=jm_read_file(p,&len),error[100];JmVal *v=s?jm_parse(s,len,error,sizeof(error)):NULL;free(s);return v;}
static LpAttributeAvailability standard(const LpStyleQueryNode *n,const char *name,const char **value,size_t *length,void *context){(void)n;const JmVal *node=context;if(!strcmp(name,"id")){const JmVal *id=jm_get(node,"name");*value=jm_str(id);*length=id->str_len;return LP_ATTRIBUTE_PRESENT;}const JmVal *attrs=jm_get(node,"attributes");if(attrs)for(size_t i=0;i<attrs->count;i++)if(!strcmp(attrs->keys[i],name)){*value=jm_str(attrs->items[i]);*length=attrs->items[i]->str_len;return LP_ATTRIBUTE_PRESENT;}return LP_ATTRIBUTE_ABSENT;}
static void set_data(LpNodeStyle *record,const char *name,const char *value){for(size_t i=0;i<record->attr_count;i++)if(!strcmp(record->attrs[i].key,name)){record->attrs[i].val=(char *)value;return;}record->attrs[record->attr_count++]=(LpKeyVal){(char *)name,(char *)value};}
int main(int argc,char **argv) {
 if(argc!=6)return 2;
 JmVal *tree=json(argv[1]),*scenarios=json(argv[2]),*reference=json(argv[3]);const JmVal *defs=jm_get(tree,"nodes"),*expected=jm_get(jm_get(reference,"modes"),argv[4]);if(!defs||!scenarios||!expected||expected->count!=23||scenarios->count!=23)return 2;
 size_t size=0;char *bytes=jm_read_file(argv[5],&size),error[128];LpCssStylesheet sheet={0};bool ok=bytes&&lpcss_parse((uint8_t *)bytes,size,&sheet,error,sizeof(error));free(bytes);CHECK(ok,"actual immutable controlled Tailwind binary decodes");if(!ok)return 1;
 for(size_t row=0;row<scenarios->count;row++) {
  const JmVal *scenario=scenarios->items[row],*want=expected->items[row],*states=jm_get(want,"pseudoStates");const char *id=jm_get_str(scenario,"id"),*candidate=jm_get_str(scenario,"candidate"),*target=jm_get_str(scenario,"target"),*property=jm_get_str(scenario,"property");CHECK(!strcmp(id,jm_get_str(want,"id")),"scenario and immutable expected row identities agree");
  size_t count=defs->count,slot=count;LpStyleQueryNode *nodes=calloc(count+1,sizeof(*nodes));LpNodeStyle *records=calloc(count,sizeof(*records));const LpStyleQueryNode **children=calloc((count+1)*count,sizeof(*children));LpComputedStyle *computed=calloc(count+1,sizeof(*computed));if(!nodes||!records||!children||!computed)return 2;
  nodes[count].tag_kind=LP_TAG_KIND_DOCUMENT;nodes[count].children=children+count*count;
  for(size_t i=0;i<count;i++) {
   const JmVal *def=defs->items[i];const char *tag=jm_get_str(def,"tag"),*name=jm_get_str(def,"name");bool is_target=!strcmp(name,target);if(is_target)slot=i;
   nodes[i].tag_kind=!strcmp(tag,"#text")?LP_TAG_KIND_RAW_TEXT:(!strcmp(tag,"span")?LP_TAG_KIND_SPAN:(!strcmp(tag,"button")?LP_TAG_KIND_BUTTON:LP_TAG_KIND_DIV));nodes[i].record=&records[i];nodes[i].children=children+i*count;nodes[i].standard_attribute_query=standard;nodes[i].standard_attribute_context=(void *)def;
   char key[32];snprintf(key,sizeof(key),"%zu",i+1);nodes[i].pseudo_flags=(uint8_t)jm_get_num(states,key,0);
   const JmVal *classes=jm_get(def,"classes"),*data=jm_get(def,"data"),*add=is_target?jm_get(scenario,"addClasses"):NULL,*extra=is_target?jm_get(scenario,"targetData"):NULL;
   records[i].classes=calloc((classes?classes->count:0)+(add?add->count:0)+2,sizeof(char *));if(classes)for(size_t j=0;j<classes->count;j++)records[i].classes[records[i].class_count++]=(char *)jm_str(classes->items[j]);if(is_target){records[i].classes[records[i].class_count++]="comparison-target";records[i].classes[records[i].class_count++]=(char *)candidate;if(add)for(size_t j=0;j<add->count;j++)records[i].classes[records[i].class_count++]=(char *)jm_str(add->items[j]);}
   records[i].attrs=calloc((data?data->count:0)+(extra?extra->count:0)+1,sizeof(LpKeyVal));if(data)for(size_t j=0;j<data->count;j++)set_data(&records[i],data->keys[j],jm_str(data->items[j]));if(extra)for(size_t j=0;j<extra->count;j++)set_data(&records[i],extra->keys[j],jm_str(extra->items[j]));if(!strcmp(name,"root")&&jm_get_str(scenario,"rootTheme"))set_data(&records[i],"theme",jm_get_str(scenario,"rootTheme"));
   const JmVal *parent=jm_get(def,"parent");size_t p=parent&&parent->type==JM_NUMBER?(size_t)parent->num-1:count;nodes[i].style_parent=&nodes[p];children[p*count+nodes[p].child_count++]=&nodes[i];
  }
  if(slot==count)return 2;
  LpViewport vp=lp_viewport_make(1280,800,1,1,false);lpcss_cascade_compute(&sheet,&nodes[count],NULL,vp,&computed[count]);for(size_t i=0;i<count;i++)if(nodes[i].tag_kind!=LP_TAG_KIND_RAW_TEXT)lpcss_cascade_compute(&sheet,&nodes[i],&computed[nodes[i].style_parent-nodes],vp,&computed[i]);
  const LpComputedStyle *actual=&computed[slot];const JmVal *rgba=jm_get(want,"rgba"),*numeric=jm_get(want,"numeric");bool equal=false;
  if(rgba&&rgba->type==JM_ARRAY){LpColor color=!strcmp(property,"color")?actual->color:actual->background_color;int delta=0;for(int c=0;c<4;c++){int shift=c==3?24:16-c*8;int d=abs((int)((color>>shift)&255)-(int)rgba->items[c]->num);if(d>delta)delta=d;}equal=delta<=1;printf("# %s %s %s actualARGB=%08x maxChannelDelta=%d fixedTolerance=1\n",argv[4],id,property,color,delta);}
  else if(numeric&&numeric->type==JM_NUMBER){double value=!strcmp(property,"opacity")?actual->opacity:(!strcmp(property,"font-weight")?actual->font_weight:actual->border_top);double delta=fabs(value-numeric->num);equal=delta<=.000001;printf("# %s %s %s actual=%.9g expected=%.9g delta=%.9g fixedTolerance=.000001\n",argv[4],id,property,value,numeric->num,delta);}
  CHECK(equal,"all actual production cascade scenario values agree with independent browser reference");
  for(size_t i=0;i<count;i++){free(records[i].classes);free(records[i].attrs);}for(size_t i=0;i<=count;i++)lp_computed_style_free(&computed[i]);free(nodes);free(records);free(children);free(computed);
 }
 lpcss_stylesheet_free(&sheet);jm_free(tree);jm_free(scenarios);jm_free(reference);printf("1..%d\n",checks);return failures?1:0;
}
