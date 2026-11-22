/* Exercises the shared Linux/Windows colour evaluator and LPST custom-property path.
 * These numeric checks do not constitute native visual conformance. */
#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

static int failures, checks;
static void check(int ok, const char *name) {
    checks++;
    printf("%s %d - %s\n", ok ? "ok" : "not ok", checks, name);
    if (!ok) failures++;
}
static int near_color(LpColor a, LpColor b, int tolerance) {
    for (int k=0;k<4;k++) if(abs((int)((a>>(k*8))&255)-(int)((b>>(k*8))&255))>tolerance) return 0;
    return 1;
}
static void color(const char *css, LpColor expected, int tolerance) {
    LpColor got=0;
    int ok=lpcss_parse_color(css,0xff123456,&got) && near_color(got,expected,tolerance);
    if(!ok) fprintf(stderr,"%s: got %08x expected %08x\n",css,got,expected);
    check(ok,css);
}
static void specified_color_cascade(void) {
    const struct { const char *css; LpColor expected; const char *name; } cases[] = {
        {".x{color:blue}.x{color:not-a-color!important}",0xff0000ff,
         "invalid literal important declaration does not enter cascade"},
        {".x{color:blue}.x.x{color:20px}",0xff0000ff,
         "higher-specificity invalid literal leaves earlier color"},
        {".x{color:blue;color:var(--bad);color:not-a-color}",0xff123456,
         "discarding invalid literal preserves variable winner with unset semantics"},
        {".x{color:blue;color:var(--missing,red);color:#gggggg}",0xffff0000,
         "discarding invalid hex preserves valid variable fallback"},
        {".x{color:blue;color:initial}",0xff000000,
         "CSS-wide initial remains a valid winning color"},
        {".x{color:blue;color:currentColor}",0xff123456,
         "currentColor remains valid and inherits owner color"}
    };
    for (size_t i=0;i<sizeof(cases)/sizeof(*cases);i++) {
        LpCssStylesheet sheet={0};
        lpcss_supplement_from_css(&sheet,cases[i].css,strlen(cases[i].css));
        char *classes[]={"x"};LpKeyVal vars[]={{"--bad","20px"}};
        LpNodeStyle rec={0};rec.classes=classes;rec.class_count=1;rec.vars=vars;rec.var_count=1;
        LpStyleQueryNode node={0};node.tag_kind=LP_TAG_KIND_DIV;node.record=&rec;
        LpComputedStyle parent,style;lp_computed_style_init(&parent);parent.color=0xff123456;
        lpcss_cascade_compute(&sheet,&node,&parent,lp_viewport_make(800,600,1,1,false),&style);
        check(style.color==cases[i].expected,cases[i].name);
        lp_computed_style_free(&style);lp_computed_style_free(&parent);lpcss_stylesheet_free(&sheet);
    }
}
static void individual_transforms(void) {
    const char *css=".transform { scale: 150% 50%; transform: translateY(3px); rotate: var(--angle); translate: 25% -8px; } .t3d { translate: 1px 2px 3px; rotate: x 10deg; scale: 1 2 3; } .invalid { translate: 1px 2px 3px 4px; rotate: x y 10deg; scale: 1 2 3 4; }";
    LpCssStylesheet sheet={0};lpcss_supplement_from_css(&sheet,css,strlen(css));
    char *classes[]={"transform"}; LpKeyVal vars[]={{"--angle","6deg"}};
    LpNodeStyle rec={0};rec.classes=classes;rec.class_count=1;rec.vars=vars;rec.var_count=1;
    LpStyleQueryNode node={0};node.tag_kind=LP_TAG_KIND_DIV;node.record=&rec;
    LpViewport vp = lp_viewport_make(800,600,1,1,false);LpComputedStyle style;
    lpcss_cascade_compute(&sheet,&node,NULL,vp,&style);
    check(style.transform.count==4 && style.transform.ops[0].kind==LP_TF_TRANSLATE &&
          style.transform.ops[1].kind==LP_TF_ROTATE && style.transform.ops[2].kind==LP_TF_SCALE &&
          style.transform.ops[3].kind==LP_TF_TRANSLATE,"individual transforms precede list in T R S order");
    float tx,ty,sx,sy,deg;lp_transform_resolve(&style.transform,200,100,&tx,&ty,&sx,&sy,&deg);
    check(tx==50 && ty== -5 && sx==1.5f && sy==.5f && deg==6,"individual percent translate, scale, variable angle and list resolve");
    lp_computed_style_free(&style);classes[0]="t3d";
    lpcss_cascade_compute(&sheet,&node,NULL,vp,&style);
    check(style.transform.count==3 && style.transform.ops[0].kind==LP_TF_TRANSLATE && style.transform.ops[0].tz==3.0f &&
          style.transform.ops[1].kind==LP_TF_ROTATE3D && style.transform.ops[1].ax==1.0f && style.transform.ops[1].deg==10.0f &&
          style.transform.ops[2].kind==LP_TF_SCALE && style.transform.ops[2].sz==3.0f,"individual 3D transforms parse and compose");
    lp_computed_style_free(&style);classes[0]="invalid";
    lpcss_cascade_compute(&sheet,&node,NULL,vp,&style);
    check(style.transform.count==0,"invalid individual transform forms remain rejected");
    lp_computed_style_free(&style);lpcss_stylesheet_free(&sheet);
}
static void sample_binary(const char *path) {
    FILE *f=fopen(path,"rb");if(!f){check(0,"open actual Tailwind sample binary");return;}
    fseek(f,0,SEEK_END);long size=ftell(f);rewind(f);uint8_t *bytes=malloc((size_t)size);
    if(!bytes || fread(bytes,1,(size_t)size,f)!=(size_t)size){fclose(f);free(bytes);check(0,"read sample binary");return;}fclose(f);
    LpCssStylesheet sheet={0};char error[256];
    int parsed=lpcss_parse(bytes,(size_t)size,&sheet,error,sizeof(error));free(bytes);
    check(parsed,"decode actual Tailwind emitted LPCSS binary");if(!parsed)return;
    LpViewport vp = lp_viewport_make(800,600,1,1,false);LpStyleQueryNode root={0};root.tag_kind=LP_TAG_KIND_DOCUMENT;
    LpComputedStyle base;lpcss_cascade_compute(&sheet,&root,NULL,vp,&base);
    LpKeyVal attrs[]={{"theme","dark"},{"active","true"}};
    LpNodeStyle parentrec={0};parentrec.attrs=attrs;parentrec.attr_count=1;
    LpStyleQueryNode parent={0};parent.tag_kind=LP_TAG_KIND_MAIN;parent.record=&parentrec;parent.style_parent=&root;
    LpComputedStyle parentstyle;lpcss_cascade_compute(&sheet,&parent,&base,vp,&parentstyle);
    char *classes[]={"bg-linear-to-r","from-teal-500","to-sky-500","shadow-lg"};
    LpNodeStyle rec={0};rec.classes=classes;rec.class_count=4;
    LpStyleQueryNode node={0};node.tag_kind=LP_TAG_KIND_DIV;node.record=&rec;node.style_parent=&parent;
    LpComputedStyle style;lpcss_cascade_compute(&sheet,&node,&parentstyle,vp,&style);
    LpPreparedGradient *prepared=NULL;LpColorValue first,last,teal,sky;
    bool precise=style.has_gradient&&lp_gradient_prepare(style.precise_gradient,256,96,&prepared)==LP_VALUE_OK;
    precise=precise&&lp_gradient_sample(prepared,-1,&first)==LP_VALUE_OK&&lp_gradient_sample(prepared,2,&last)==LP_VALUE_OK&&
        lp_color_value_convert(&first,LP_COLOR_OKLCH,&teal)==LP_VALUE_OK&&lp_color_value_convert(&last,LP_COLOR_OKLCH,&sky)==LP_VALUE_OK;
    check(precise&&fabs(teal.c[0]-.704)<1e-6&&fabs(teal.c[1]-.14)<1e-6&&fabs(teal.c[2]-182.503)<1e-3&&
          fabs(sky.c[0]-.685)<1e-6&&fabs(sky.c[1]-.169)<1e-6&&fabs(sky.c[2]-237.323)<1e-3,
          "sample gradient retains independently specified precise OKLCH palette vectors");
    lp_gradient_prepared_free(prepared);
    bool shadow=false;for(int i=0;i<style.shadow_count;i++)if(style.shadows[i].blur==15 && style.shadows[i].offset_y==10 && (style.shadows[i].color>>24)>0)shadow=true;
    check(shadow,"sample shadow-lg computes native blur, offset and alpha");lp_computed_style_free(&style);
    classes[0]="ring-2";classes[1]="ring-teal-600/20";rec.class_count=2;
    lpcss_cascade_compute(&sheet,&node,&parentstyle,vp,&style);
    bool ring=false;for(int i=0;i<style.shadow_count;i++)if(style.shadows[i].spread>=2 && (style.shadows[i].color>>24)>0)ring=true;
    check(ring,"sample ring utility computes spread and nonzero palette alpha");lp_computed_style_free(&style);
    classes[0]="translate-x-2";classes[1]="rotate-6";
    lpcss_cascade_compute(&sheet,&node,&parentstyle,vp,&style);float tx,ty,sx,sy,deg;
    lp_transform_resolve(&style.transform,256,100,&tx,&ty,&sx,&sy,&deg);
    check(tx==8 && deg==6,"sample individual Tailwind translate and rotate execute");lp_computed_style_free(&style);
    classes[0]="bg-white";classes[1]="dark:bg-stone-900";
    lpcss_cascade_compute(&sheet,&node,&parentstyle,vp,&style);
    check(style.background_color!=0xffffffff && (style.background_color>>24)==255,"sample ancestor data-theme dark variant matches");lp_computed_style_free(&style);
    classes[0]="text-stone-900";classes[1]="data-[active=true]:text-teal-700";rec.attrs=&attrs[1];rec.attr_count=1;
    lpcss_cascade_compute(&sheet,&node,&parentstyle,vp,&style);LpColor expected;
    lpcss_parse_color("oklch(51.1% .096 186.391)",0,&expected);
    check(near_color(style.color,expected,1),"sample escaped data-active class matches attribute");lp_computed_style_free(&style);
    classes[0]="shadow-sm";classes[1]="hover:shadow-lg";node.pseudo_flags=LP_PSEUDO_HOVER;
    lpcss_cascade_compute(&sheet,&node,&parentstyle,vp,&style);
    check(style.shadow_count>0 && style.shadows[style.shadow_count-1].blur>=6,"sample hover variant computes larger shadow");lp_computed_style_free(&style);
    lp_computed_style_free(&parentstyle);lp_computed_style_free(&base);lpcss_stylesheet_free(&sheet);
}
int main(int argc,char **argv) {
    specified_color_cascade();
    individual_transforms();
    if(argc>1)sample_binary(argv[1]);
    color("oklch(62.3% 0.214 259.815)",0xff2b7fff,1); /* Tailwind blue-500 */
    color("oklab(0.6279553606 0.2248630611 0.1258462985 / 50%)",0x80ff0000,1);
    color("oklch(62.79553606% .2576833077 29.23388519deg)",0xffff0000,1);
    color("lab(54.29054295% 80.80492033 69.89098826)",0xffff0000,1);
    color("lch(54.29054295 106.837191 40.852613deg)",0xffff0000,1);
    color("lab(100% 0 0 / .25)",0x40ffffff,1);
    color("color(srgb-linear 0.21404114 0 1 / 25%)",0x408000ff,1);
    color("color(display-p3 1 .5 0)",0xffff7600,1);
    color("color(srgb 100% 0% 0%/.5)",0x80ff0000,0);
    color("color-mix(in srgb, red, transparent)",0x80ff0000,0);
    color("color-mix(in srgb, red 20%, blue 20%)",0x66800080,0);
    color("color-mix(in srgb, red 25%, blue)",0xff4000bf,0);
    color("color-mix(in srgb-linear, black, white)",0xffbcbcbc,0);
    color("color-mix(in oklab, red, blue)",0xff8c53a2,1);
    color("color-mix(in oklch, red, blue)",0xffba00c2,1);
    color("color-mix(in oklch longer hue, red, blue)",0xff009300,1);
    /* Exact double-precision nested color-mix: (0.5 + 1.0)/2 = 0.75 -> round(191.25) = 191 = 0xbf */
    color("color-mix(in srgb, color-mix(in srgb, red, transparent), red)",0xbfff0000,0);
    color("color-mix(in srgb, currentColor 50%, transparent)",0x80123456,0);
    color("papayawhip",0xffffefd5,0);
    const char *invalid[]={"oklch(60% .2)","lab(50% 0 0 0)","oklab(nan 0 0)","oklab(1 1e300 0)",
        "color(unknown 1 0 0)","color-mix(in unknown, red, blue)","color-mix(in srgb longer hue, red, blue)",
        "color-mix(in srgb, red -10%, blue)","color-mix(in srgb, red 110%, blue)",
        "color-mix(in srgb, red 0%, blue 0%)","color-mix(in srgb, red nonsense, blue)",
        "color-mix(in srgb, red 20% 30%, blue)","oklch(50% .2 20%)"};
    for(size_t i=0;i<sizeof(invalid)/sizeof(*invalid);i++) { LpColor c;check(!lpcss_parse_color(invalid[i],0,&c),invalid[i]); }
    char nested[4096]="red";
    for(int i=0;i<40;i++) {
        char next[4096];
        if (strlen(nested)+32 >= sizeof(next)) return 2;
        strcpy(next,"color-mix(in srgb, ");strcat(next,nested);strcat(next,", blue)");strcpy(nested,next);
    }
    LpColor c;check(!lpcss_parse_color(nested,0,&c),"colour nesting budget rejects deep dynamic values");
    LpCssStylesheet sheet={0};
    const char *css=".token { color: var(--ink); background-color: color-mix(in oklab, var(--ink) 50%, transparent); border-color: var(--edge, lab(54.29054295 80.80492033 69.89098826)); }";
    check(lpcss_supplement_from_css(&sheet,css,strlen(css)),"compile variable colour fixture");
    LpKeyVal vars[]={{"--ink","oklch(62.3% .214 259.815)"}};
    char *classes[]={"token"};
    LpNodeStyle rec={0};rec.class_name="token";rec.classes=classes;rec.class_count=1;rec.vars=vars;rec.var_count=1;
    LpStyleQueryNode node={0};node.tag_kind=LP_TAG_KIND_DIV;node.record=&rec;
    LpViewport viewport = lp_viewport_make(800,600,1,1,false);LpComputedStyle first;
    lpcss_cascade_compute(&sheet,&node,NULL,viewport,&first);
    check(near_color(first.color,0xff2b7fff,1),"LPST inline variable resolves Tailwind OKLCH");
    check(near_color(first.background_color,0x802b7fff,1),"nested var resolves inside premultiplied colour mix");
    check(near_color(first.border_top_color,0xffff0000,1),"missing custom property resolves Lab fallback");
    lp_computed_style_free(&first);
    vars[0].val="lab(54.29054295 80.80492033 69.89098826)";
    lpcss_cascade_compute(&sheet,&node,NULL,viewport,&first);
    check(near_color(first.color,0xffff0000,1) && near_color(first.background_color,0x80ff0000,1),"LPST dynamic value replacement recomputes modern colour and mix");
    lp_computed_style_free(&first);lpcss_stylesheet_free(&sheet);
    printf("1..%d\n",checks);return failures ? 1 : 0;
}
