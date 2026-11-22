
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d,float s){LpTextMeasurer *tm=NULL;assert(lp_measurer_create(d,s,NULL,&tm,NULL)==LP_PANGO_READY);return tm;}
#include "placeholder_test_support.h"
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
static void binary(LpByteBuf *b,uint16_t flags,uint8_t pseudo,uint8_t ancestor) {
    lp_buf_init(b);lp_buf_push_u32(b,LPCSS_MAGIC);lp_buf_push_u16(b,1);lp_buf_push_u16(b,flags);
    lp_buf_push_u32(b,0);lp_buf_push_u32(b,1);lp_buf_push_u32(b,0);lp_buf_push_u32(b,0);
    lp_buf_push_u16(b,0xffff);lp_buf_push_u32(b,0);lp_buf_push_u32(b,0);lp_buf_push_u8(b,0);lp_buf_push_u32(b,0);lp_buf_push_u32(b,0);lp_buf_push_u8(b,ancestor?2:1);
    for(int i=0;i<(ancestor?2:1);i++) {
        lp_buf_push_u8(b,i?2:0);lp_buf_push_u8(b,i?LP_TAG_KIND_DIV:LP_TAG_KIND_INPUT);lp_buf_push_u8(b,i?ancestor:pseudo);lp_buf_push_u8(b,0);lp_buf_push_u8(b,0);
        if(flags&4)lp_buf_push_u8(b,0);
    }
    lp_buf_push_u16(b,0);if(flags&2)lp_buf_push_u32(b,0);
}
static void binary_tests(void) {
    const struct{uint16_t flags;uint8_t pseudo,ancestor;bool valid;} cases[]={
        {8,0x40,0,true},{8,0x42,0,true},{15,0x40,0,true},{12,0x40,0,true},{0,0,0,true},{0,0x10,0,true},{0,0x20,0,true},
        {0,0x40,0,false},{7,0x40,0,false},{8,0x50,0,false},{8,0x60,0,false},{8,0x70,0,false},{8,0x30,0,false},{8,0x80,0,false},
        {8,0x40,0x40,false},{8,0x40,0x10,false},{8,0x40,0x20,false},{64,0x40,0,false},{8,0,0,true}};
    for(size_t i=0;i<sizeof(cases)/sizeof(*cases);i++) {
        LpByteBuf b;binary(&b,cases[i].flags,cases[i].pseudo,cases[i].ancestor);LpCssStylesheet sheet;char error[128];bool ok=lpcss_parse(b.data,b.len,&sheet,error,sizeof(error));
        CHECK(ok==cases[i].valid,"placeholder flag/no-bytes/one-hot/state/ancestor/unknown-bit contract");
        if(ok){CHECK(sheet.has_placeholder_rules==((cases[i].pseudo&LP_PSEUDO_PLACEHOLDER)!=0),"reader retains placeholder rule availability");lpcss_stylesheet_free(&sheet);}lp_buf_free(&b);
    }
    LpByteBuf b;binary(&b,8,0x40,0);LpCssStylesheet sheet;char error[128];
    for(size_t n=0;n<b.len;n++)CHECK(!lpcss_parse(b.data,n,&sheet,error,sizeof(error)),"truncated placeholder file rejected with safe rollback");
    lp_buf_free(&b);
}
static bool equal_color(LpColor a,LpColor b,int tolerance) {
    for(int channel=0;channel<4;channel++)if(abs((int)((a>>(channel*8))&255)-(int)((b>>(channel*8))&255))>tolerance)return false;
    return true;
}
static void native_fixture(const char *path,LpTextMeasurer *measurer) {
    LpCssStylesheet sheet;CHECK(ph_load_sheet(path,&sheet),"actual Lean placeholder fixture decodes");if(!sheet.rule_count)return;
    CHECK(sheet.rule_count==8 && sheet.has_placeholder_rules && sheet.prop_def_count==1,"actual fixture retains registered variable and placeholder rules");
    LpViewMirror mirror;CHECK(ph_make_tree(&mirror,LP_TAG_KIND_INPUT,"hint",""),"create real input-origin fixture");
    LpStyledDocument doc;lp_styled_doc_init(&doc);LpLayoutNode *input=ph_build(&doc,&mirror,&sheet,measurer,false,false);
    CHECK(input && input->placeholder_style && lp_layout_placeholder_text(input),"actual empty input has separately computed placeholder paint style");if(!input || !input->placeholder_style)return;
    /* Independent Chromium156 sRGB-canvas reference for the unchanged fixture. */
    LpColor teal=0xff00bca2,blue=0xff2b7fff,purple=0xff8c53a2;
    CHECK(input->style.color==0xff111111 && input->style.font_size==16 && !input->style.italic && input->style.font_weight==400,"placeholder colour/font leaves body style unchanged");
    CHECK(input->placeholder_style->author_color && equal_color(input->placeholder_style->color,teal,1),"registered non-inherited hint initial reaches actual placeholder");
    CHECK(input->placeholder_style->italic && input->placeholder_style->font_weight==600 && input->placeholder_style->letter_spacing==1,"placeholder font and first-child origin properties reach paint style");
    CHECK((lp_layout_placeholder_color(input)>>24)==191,"placeholder author opacity multiplies glyph alpha");
    CHECK(doc.node_count==3 && input->child_count==0 && input->host_child_count==0,"placeholder creates no layout child or sibling");
    LpKeyVal vars[]={{"--hint","red"}};ph_style(&mirror,2,LP_TAG_KIND_INPUT,"hint","MMMM",vars,1);input=ph_build(&doc,&mirror,&sheet,measurer,false,false);
    CHECK(equal_color(input->placeholder_style->color,teal,1),"input inline registered inherits:false hint is not reapplied to pseudo");
    input=ph_build(&doc,&mirror,&sheet,measurer,true,false);
    CHECK(equal_color(input->placeholder_style->color,purple,1),"focus + parent child axes + origin select colour-mix on actual placeholder");
    CHECK(input->style.color==0xff111111 && input->text && !*input->text,"focused pseudo leaves input actual value/body colour intact");
    CHECK(ph_set_value(&mirror,"typed value"),"set real input value");input=ph_build(&doc,&mirror,&sheet,measurer,true,false);
    CHECK(!lp_layout_placeholder_text(input) && !strcmp(input->text,"typed value") && input->style.color==0xff111111,"entered value suppresses placeholder without overwriting body state");
    CHECK(ph_set_value(&mirror,""),"clear input value");input=ph_build(&doc,&mirror,&sheet,measurer,false,true);
    CHECK(equal_color(input->placeholder_style->color,0xff123456,0),"print media placeholder declaration selects independently of placement semantics");
    ph_style(&mirror,2,LP_TAG_KIND_INPUT,"palette","MMMM",NULL,0);input=ph_build(&doc,&mirror,&sheet,measurer,false,false);
    CHECK(equal_color(input->placeholder_style->color,blue,1),"document palette custom property inherits through actual input into placeholder");
    LpKeyVal palette[]={{"--palette","#ff0000"}};ph_style(&mirror,2,LP_TAG_KIND_INPUT,"palette","MMMM",palette,1);input=ph_build(&doc,&mirror,&sheet,measurer,false,false);
    CHECK(input->placeholder_style->color==0xffff0000 && input->style.color==0xff111111,"dynamic unregistered input variable updates placeholder without changing value colour");
    lp_mirror_free(&mirror);CHECK(ph_make_tree(&mirror,LP_TAG_KIND_TEXTAREA,"",""),"remount changed input mode");input=ph_build(&doc,&mirror,&sheet,measurer,false,false);
    CHECK(input->multiline && input->placeholder_style->color==0xffabcdef && (lp_layout_placeholder_color(input)>>24)==128,"textarea placeholder follows separate style and opacity path");
    lp_styled_doc_free(&doc);lp_mirror_free(&mirror);lpcss_stylesheet_free(&sheet);
}
static void defaults_and_fonts(LpTextMeasurer *measurer) {
    const struct{const char *declaration;LpColor color;bool author;} cases[]={
        {"font-size:48px;opacity:.5;",0x44123456,false},{"color:inherit;",0xff123456,true},
        {"color:currentColor;",0xff123456,true},
        {"color:not-a-color;",0x88123456,false},
        {"color:blue;color:not-a-color;",0xff0000ff,true},
        {"color:blue;color:20px!important;",0xff0000ff,true},
        {"color:blue;color:#12;",0xff0000ff,true},
        {"color:blue;color:#gggggg;",0xff0000ff,true},
        {"color:blue;color:;",0xff0000ff,true},
        {"color:blue;color:ReBeCcApUrPlE;",0xff663399,true},
        {"color:red;color:var(--missing);",0xff123456,true},{"--bad:20px;color:red;color:var(--bad);",0xff123456,true},
        {"--bad:not-a-color;color:blue;color:var(--bad);",0xff123456,true},
        {"--bad:20px;color:var(--bad,blue);",0xff123456,true},
        {"color:var(--missing,red);",0xffff0000,true},{"color:transparent;",0,true},{"color:red;opacity:.5;",0x80ff0000,true}};
    for(size_t i=0;i<sizeof(cases)/sizeof(*cases);i++) {
        char css[1024];snprintf(css,sizeof(css),"input {color:#123456;font-size:14px;height:80px;width:400px;} input::placeholder {%s}",cases[i].declaration);
        LpCssStylesheet sheet={0};lpcss_supplement_from_css(&sheet,css,strlen(css));LpViewMirror mirror;ph_make_tree(&mirror,LP_TAG_KIND_INPUT,"","");LpStyledDocument doc;lp_styled_doc_init(&doc);
        LpLayoutNode *input=ph_build(&doc,&mirror,&sheet,measurer,false,false);
        CHECK(input->placeholder_style && input->placeholder_style->author_color==cases[i].author && lp_layout_placeholder_color(input)==cases[i].color,"absent author colour differs from explicit inherit/currentColor/transparent");
        CHECK(input->style.color==0xff123456 && input->style.font_size==14 && input->style.opacity==1,"placeholder declarations leave body typography and opacity unchanged");
        if(i==0)CHECK(input->placeholder_style->font_size==48,"author placeholder font size reaches independent paint style");
        lp_styled_doc_free(&doc);lp_mirror_free(&mirror);lpcss_stylesheet_free(&sheet);
    }
    const char *css="input{color:#123456;text-transform:uppercase;}";LpCssStylesheet sheet={0};lpcss_supplement_from_css(&sheet,css,strlen(css));LpViewMirror mirror;ph_make_tree(&mirror,LP_TAG_KIND_INPUT,"","");ph_style(&mirror,2,LP_TAG_KIND_INPUT,"","hint",NULL,0);
    LpStyledDocument doc;lp_styled_doc_init(&doc);LpLayoutNode *input=ph_build(&doc,&mirror,&sheet,measurer,false,false);
    CHECK(!input->placeholder_style && lp_layout_placeholder_color(input)==0x88123456,"unspecified placeholder keeps prior native default faded colour");
    CHECK(!strcmp(lp_layout_placeholder_text(input),"HINT") && !strcmp(input->placeholder,"hint"),"inherited text transform changes glyph string without mutating placeholder source");
    lp_styled_doc_free(&doc);lp_mirror_free(&mirror);lpcss_stylesheet_free(&sheet);
}
int main(int argc,char **argv) {
#ifdef _WIN32
    CoInitializeEx(NULL,COINIT_MULTITHREADED);
#endif
    binary_tests();LpTextMeasurer *measurer=test_pango_create(1,1);CHECK(measurer!=NULL,"actual platform text measurer available");
    if(measurer){defaults_and_fonts(measurer);if(argc>1)native_fixture(argv[1],measurer);lp_measurer_destroy(measurer);}
#ifdef _WIN32
    CoUninitialize();
#else
    cairo_debug_reset_static_data();
    lp_pango_global_shutdown();
#endif
    printf("1..%d\n",checks);return failures?1:0;
}
