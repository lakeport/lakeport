
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d,float s){LpTextMeasurer *tm=NULL;assert(lp_measurer_create(d,s,NULL,&tm,NULL)==LP_PANGO_READY);return tm;}
/* Compare actual native placeholder paint inputs to independent Chromium sRGB references.
 * This is a numerical comparison, not a glyph-rendering parity claim. */
#include "placeholder_test_support.h"
static void quote(const char *text) {
    putchar('"');for(const unsigned char *p=(const unsigned char *)text;*p;p++) {
        if(*p=='"'||*p=='\\')printf("\\%c",*p);else if(*p<32)printf("\\u%04x",*p);else putchar(*p);
    }putchar('"');
}
static void channels(LpColor color,int out[4]) {out[0]=(int)((color>>16)&255);out[1]=(int)((color>>8)&255);out[2]=(int)(color&255);out[3]=(int)(color>>24);}
static bool array_rgba(const JmVal *row,const char *name,int out[4]) {
    const JmVal *value=jm_get(row,name);if(!value || value->type!=JM_ARRAY || value->count!=4)return false;
    for(int i=0;i<4;i++){if(value->items[i]->type!=JM_NUMBER || value->items[i]->num<0 || value->items[i]->num>255)return false;out[i]=(int)value->items[i]->num;}return true;
}
static void rgba(const int c[4]) {printf("[%d,%d,%d,%d]",c[0],c[1],c[2],c[3]);}
int main(int argc,char **argv) {
    if(argc!=3){fprintf(stderr,"usage: placeholder_census_probe emitted.lpcss browser-reference.json\n");return 2;}
#ifdef _WIN32
    CoInitializeEx(NULL,COINIT_MULTITHREADED);
#endif
    LpCssStylesheet sheet,control;memset(&sheet,0,sizeof(sheet));memset(&control,0,sizeof(control));
    if(!ph_load_sheet(argv[1],&sheet) || !ph_owner_control_css(&sheet,&control))return 2;
    size_t length;char *json=jm_read_file(argv[2],&length);char error[128];JmVal *reference=json?jm_parse(json,length,error,sizeof(error)):NULL;free(json);
    const JmVal *rows=jm_get(reference,"rows");if(!rows || rows->type!=JM_ARRAY || rows->count!=582)return 2;
    LpTextMeasurer *measurer=test_pango_create(1,1);if(!measurer)return 2;LpViewMirror mirror;if(!ph_make_tree(&mirror,LP_TAG_KIND_INPUT,"",""))return 2;LpStyledDocument doc;lp_styled_doc_init(&doc);
    size_t exact=0,within=0,outside=0,flow_failures=0;
    printf("{\"schema\":\"lakeport.native-placeholder-colour-comparison/1\",\"tolerancePerChannel\":1,\"scope\":\"Actual emitted LPCS through native input layout and placeholder paint inputs; not glyph parity\",\"ownerControl\":\"Unlayered input,textarea{color:#123456} appended to native cascade as browser inline-control equivalent\",\"rows\":[\n");
    for(size_t i=0;i<rows->count;i++) {
        const JmVal *row=rows->items[i];const char *candidate=jm_get_str(row,"candidate"),*tag=jm_get_str(row,"tag");int expected[4],expected_effective[4];
        if(!candidate || !tag || !array_rgba(row,"rgba",expected) || !array_rgba(row,"effectiveRgba",expected_effective))return 2;
        int kind=!strcmp(tag,"input")?LP_TAG_KIND_INPUT:(!strcmp(tag,"textarea")?LP_TAG_KIND_TEXTAREA:-1);if(kind<0)return 2;
        ph_style(&mirror,2,kind,candidate,"MMMM",NULL,0);LpLayoutNode *node=ph_build(&doc,&mirror,&sheet,measurer,false,false);if(!node)return 2;
        int actual[4],effective[4];channels(lp_layout_placeholder_style(node)->color,actual);channels(lp_layout_placeholder_color(node),effective);
        bool class_reference=false;
        for(uint32_t r=0;r<sheet.rule_count;r++)if((sheet.rules[r].chain[0].pseudo_flags&LP_PSEUDO_ELEMENT_MASK)==LP_PSEUDO_PLACEHOLDER)
            for(uint8_t c=0;c<sheet.rules[r].chain[0].class_count;c++)if(!strcmp(sheet.rules[r].chain[0].classes[c],candidate))class_reference=true;
        bool flow=class_reference && node->placeholder_style && node->placeholder_style->author_color && node->style.color==0xff123456 && lp_layout_placeholder_text(node) && node->text && !*node->text;
        if(!flow)flow_failures++;
        int delta=0;for(int c=0;c<4;c++){int d=abs(actual[c]-expected[c]);if(d>delta)delta=d;d=abs(effective[c]-expected_effective[c]);if(d>delta)delta=d;}
        if(delta==0)exact++;
        if(delta<=1)within++;else outside++;
        if(i)printf(",\n");
        printf("{\"candidate\":");quote(candidate);printf(",\"tag\":");quote(tag);printf(",\"nativeRaw\":");rgba(actual);printf(",\"browserRaw\":");rgba(expected);
        printf(",\"nativeEffective\":");rgba(effective);printf(",\"browserEffective\":");rgba(expected_effective);printf(",\"maxChannelDelta\":%d,\"nativeDataflow\":%s}",delta,flow?"true":"false");
    }
    printf("\n],\"summary\":{\"rows\":%zu,\"exact\":%zu,\"withinTolerance\":%zu,\"outsideTolerance\":%zu,\"dataflowFailures\":%zu}}\n",rows->count,exact,within,outside,flow_failures);
    lp_styled_doc_free(&doc);lp_mirror_free(&mirror);lp_measurer_destroy(measurer);lpcss_stylesheet_free(&sheet);lpcss_stylesheet_free(&control);jm_free(reference);
#ifdef _WIN32
    CoUninitialize();
#endif
    return outside || flow_failures ? 1 : 0;
}
