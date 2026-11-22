/* Standards-derived computed CSS-wide defaulting and ownership cases.
 * Actual compiled fixture: packages/lakeport-cli/tests/fixtures/css-wide-keywords/cases.css
 * CSS Cascade 5 sections7.2/7.3; Backgrounds3 computed border width is zero for none.
 * This is shared C computed-value/lifetime evidence, not layout or paint proof.
 */
#include "lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int checks,failures;static size_t diagnostics;static const char *case_name;
static void check(const char *property,bool ok){checks++;if(!ok)failures++;printf("%s %d - %s: %s\n",ok?"ok":"not ok",checks,case_name,property);}
static bool close_value(float a,float b){return fabsf(a-b)<.0001f;}
static bool length_equal(LpCssLength a,LpCssLength b){return a.kind==b.kind&&close_value(a.px,b.px)&&close_value(a.pct,b.pct)&&a.kind!=LP_LEN_CLAMP;}
static void diagnostic(const LpCssDiagnostic *d,void *unused){(void)unused;diagnostics++;fprintf(stderr,"%s: %s/%s\n",case_name,lpcss_diagnostic_code_name(d->code),d->original_property?d->original_property:"unknown");}
static bool load(const char *path,LpCssStylesheet *sheet){FILE*f=fopen(path,"rb");if(!f)return false;if(fseek(f,0,SEEK_END)){fclose(f);return false;}long n=ftell(f);if(n<=0||fseek(f,0,SEEK_SET)){fclose(f);return false;}unsigned char*b=malloc((size_t)n);if(!b){fclose(f);return false;}bool ok=fread(b,1,(size_t)n,f)==(size_t)n;fclose(f);char error[256]={0};if(ok)ok=lpcss_parse(b,(size_t)n,sheet,error,sizeof(error));free(b);if(!ok)fprintf(stderr,"fixture: %s\n",error);return ok;}
static LpComputedStyle compute(const LpCssStylesheet *sheet,const char *cls,const LpComputedStyle *parent){
 char*classes[]={(char*)cls};LpNodeStyle record={.classes=classes,.class_count=1};
 LpStyleQueryNode ancestor={.tag_kind=LP_TAG_KIND_DIV};
 LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record,.style_parent=parent?&ancestor:NULL};
 LpComputedStyle out={0};LpCssDiagnosticOptions opts={.sink=diagnostic,.target="shared-c-css-wide-test"};
 check("checked compute succeeds",lpcss_cascade_compute_checked(sheet,&node,parent,lp_viewport_make(800,600,1,1,false),&out,&opts)==LP_CSS_COMPUTE_OK);return out;
}
/* Independently selected initial-value expectations. sans-serif/16px and medium
 * 3px are Lakeport's existing UA policies, not universal CSS-mandated metrics. */
static LpComputedStyle initial_expected(void){
 LpComputedStyle e={0};e.display=LP_DISP_INLINE;e.position=LP_POS_STATIC;
 e.width=lp_len_auto();e.height=lp_len_auto();e.min_width=lp_len_auto();e.max_width=lp_len_none();
 e.margin_left=lp_len_px(0);e.padding_right=lp_len_px(0);e.radii[0]=lp_len_px(0);e.top=lp_len_auto();
 e.z_index_auto=true;e.flex_direction=LP_FLEX_ROW;e.justify_content=LP_ALIGN_NORMAL;e.align_items=LP_ALIGN_NORMAL;
 e.flex_shrink=1;e.flex_basis=lp_len_auto();e.overflow_x=LP_OVERFLOW_VISIBLE;e.opacity=1;e.visible=true;
 e.color=0xff000000u;e.border_top_color=e.border_right_color=e.border_bottom_color=e.border_left_color=e.color;
 e.font_size=16;e.font_weight=400;e.font_family=(char*)"sans-serif";e.line_height_kind=LP_LH_NORMAL;
 e.text_align=LP_TA_START;e.text_transform=LP_TT_NONE;e.white_space=LP_WS_NORMAL;return e;
}
static void inherit_expected(LpComputedStyle *e,const LpComputedStyle *p){
 e->color=p->color;e->font_size=p->font_size;e->font_weight=p->font_weight;e->italic=p->italic;e->font_family=p->font_family;
 e->line_height_kind=p->line_height_kind;e->line_height=p->line_height;e->letter_spacing=p->letter_spacing;e->word_spacing=p->word_spacing;
 e->text_align=p->text_align;e->text_transform=p->text_transform;e->white_space=p->white_space;e->white_space_collapse=p->white_space_collapse;e->text_wrap_mode=p->text_wrap_mode;e->text_wrap_style=p->text_wrap_style;e->visible=p->visible;e->pointer_events_none=p->pointer_events_none;
 e->border_top_color=e->border_right_color=e->border_bottom_color=e->border_left_color=e->color;
}
#define LENGTH(label,field) check(label,length_equal(child.field,parent.field))
#define FLOAT(label,field) check(label,close_value(child.field,parent.field))
#define SCALAR(label,field) check(label,child.field==parent.field)
static void compare(LpComputedStyle child,LpComputedStyle parent){
    LENGTH("width",width); LENGTH("height",height); LENGTH("min-width",min_width); LENGTH("max-width",max_width);
    LENGTH("margin-left",margin_left); LENGTH("padding-right",padding_right);
    FLOAT("border-top-width",border_top); FLOAT("border-right-width",border_right);
    FLOAT("border-bottom-width",border_bottom); FLOAT("border-left-width",border_left);
    SCALAR("border-top-style",border_top_style); SCALAR("border-right-style",border_right_style);
    SCALAR("border-bottom-style",border_bottom_style); SCALAR("border-left-style",border_left_style);
    SCALAR("border-top-color",border_top_color); SCALAR("border-right-color",border_right_color);
    SCALAR("border-bottom-color",border_bottom_color); SCALAR("border-left-color",border_left_color);
    LENGTH("border-top-left-radius",radii[0]); LENGTH("top",top);
    check("z-index",child.z_index==parent.z_index&&child.z_index_auto==parent.z_index_auto);
    SCALAR("display",display); SCALAR("position",position); SCALAR("box-sizing",border_box);
    SCALAR("flex-direction",flex_direction); SCALAR("flex-wrap",flex_wrap);
    SCALAR("justify-content",justify_content); SCALAR("align-items",align_items);
    FLOAT("flex-grow",flex_grow); FLOAT("flex-shrink",flex_shrink); LENGTH("flex-basis",flex_basis); SCALAR("order",order);
    check("row-gap",child.has_row_gap==parent.has_row_gap&&(!child.has_row_gap||length_equal(child.row_gap,parent.row_gap)));
    check("column-gap",child.has_column_gap==parent.has_column_gap&&(!child.has_column_gap||length_equal(child.column_gap,parent.column_gap)));
    SCALAR("overflow-x",overflow_x); FLOAT("opacity",opacity); SCALAR("visibility",visible); SCALAR("pointer-events",pointer_events_none);
    SCALAR("background-color",background_color); SCALAR("color",color); FLOAT("font-size",font_size);
    SCALAR("font-weight",font_weight); SCALAR("font-style",italic);
    check("font-family",child.font_family&&parent.font_family&&!strcmp(child.font_family,parent.font_family));
    check("line-height",child.line_height_kind==parent.line_height_kind&&close_value(child.line_height,parent.line_height));
    FLOAT("letter-spacing",letter_spacing); FLOAT("word-spacing",word_spacing);
    SCALAR("text-align",text_align); SCALAR("text-transform",text_transform); SCALAR("white-space",white_space);SCALAR("white-space-collapse",white_space_collapse);SCALAR("text-wrap-mode",text_wrap_mode);SCALAR("text-wrap-style",text_wrap_style);SCALAR("white-space-trim",white_space_trim);
}

int main(int argc,char **argv){
 if(argc!=2){fprintf(stderr,"usage: css_wide_keywords_test cases.lpcss\n");return 2;}
 LpCssStylesheet sheet={0};if(!load(argv[1],&sheet))return 2;
 case_name="parent-positive-controls";LpComputedStyle parent=compute(&sheet,"parent",NULL);
 check("fixed dimensions and opacity",parent.width.kind==LP_LEN_VALUE&&close_value(parent.width.px,100)&&close_value(parent.height.px,80)&&close_value(parent.opacity,.25f));
 check("typography and solid border",close_value(parent.font_size,20)&&parent.font_weight==700&&parent.italic&&parent.font_family&&!strcmp(parent.font_family,"serif")&&close_value(parent.border_top,7));
 case_name="explicit-inherit";LpComputedStyle inherited=compute(&sheet,"inherit",&parent);compare(inherited,parent);
 case_name="explicit-initial";LpComputedStyle initial=compute(&sheet,"initial",&parent);compare(initial,initial_expected());
 case_name="explicit-unset";LpComputedStyle expected_unset=initial_expected();inherit_expected(&expected_unset,&parent);
 LpComputedStyle unset=compute(&sheet,"unset",&parent);compare(unset,expected_unset);
 case_name="inherit-without-parent";LpComputedStyle root=compute(&sheet,"inherit",NULL);compare(root,initial_expected());

 case_name="border-none-computed-zero";LpComputedStyle border_parent=compute(&sheet,"border-parent-none",NULL);
 check("none parent computed width zero",close_value(border_parent.border_top,0));
 LpComputedStyle border_child=compute(&sheet,"border-none-child",&border_parent);
 check("solid child inherits parent zero",border_child.border_top_style==LP_BORDER_SOLID&&close_value(border_child.border_top,0));
 case_name="native-medium-policy";LpComputedStyle border_medium=compute(&sheet,"border-default-solid",NULL);
 check("solid with initial medium uses native3px policy",close_value(border_medium.border_top,3));

 case_name="owned-parent";LpComputedStyle owned_parent=compute(&sheet,"owned-parent",NULL);
 check("parent owns strings, templates, areas, gradient",owned_parent.font_family&&owned_parent.content&&owned_parent.anim_name&&owned_parent.grid_cols.count==2&&owned_parent.grid_rows.count==2&&owned_parent.grid_area_count==2&&owned_parent.grid_area&&owned_parent.precise_gradient);
 case_name="owned-inherit";LpComputedStyle owned=compute(&sheet,"owned-inherit",&owned_parent);
 check("font family exact and independently owned",owned.font_family&&owned_parent.font_family&&owned.font_family!=owned_parent.font_family&&!strcmp(owned.font_family,owned_parent.font_family));
 check("content exact and independently owned",owned.content&&owned_parent.content&&owned.content!=owned_parent.content&&!strcmp(owned.content,owned_parent.content));
 check("animation name exact and independently owned",owned.anim_name&&owned_parent.anim_name&&owned.anim_name!=owned_parent.anim_name&&!strcmp(owned.anim_name,owned_parent.anim_name));
 check("animation metadata inherits",close_value(owned.anim_duration_ms,1200)&&close_value(owned.anim_delay_ms,30)&&close_value(owned.anim_iterations,3)&&owned.anim_direction==owned_parent.anim_direction&&owned.anim_fill==owned_parent.anim_fill);
 check("column template deep copy",owned.grid_cols.count==2&&owned.grid_cols.tracks&&owned.grid_cols.tracks!=owned_parent.grid_cols.tracks&&close_value(owned.grid_cols.tracks[0].len.px,30));
 check("row template deep copy",owned.grid_rows.count==2&&owned.grid_rows.tracks&&owned.grid_rows.tracks!=owned_parent.grid_rows.tracks&&close_value(owned.grid_rows.tracks[1].len.px,60));
 check("areas and area-name deep copy",owned.grid_area_count==2&&owned.grid_areas&&owned.grid_areas!=owned_parent.grid_areas&&owned.grid_areas[0].name!=owned_parent.grid_areas[0].name&&owned.grid_area&&owned.grid_area!=owned_parent.grid_area&&!strcmp(owned.grid_area,"main"));
 check("gradient independently owned",owned.has_gradient&&owned.precise_gradient&&owned.precise_gradient!=owned_parent.precise_gradient);
 check("shadow inherits",owned.shadow_count==1&&owned_parent.shadow_count==1&&close_value(owned.shadows[0].offset_x,2)&&close_value(owned.shadows[0].offset_y,3)&&close_value(owned.shadows[0].blur,4)&&owned.shadows[0].color==0xff000000u&&!owned.shadows[0].inset);
 check("transform property excludes parent individual transforms",owned.transform.count==2&&owned.transform.ops[0].kind==LP_TF_TRANSLATE&&close_value(owned.transform.ops[0].tx.px,10)&&owned.transform.ops[1].kind==LP_TF_ROTATE&&close_value(owned.transform.ops[1].deg,20));
 check("transform origin inherits",length_equal(owned.transform_origin_x,owned_parent.transform_origin_x)&&length_equal(owned.transform_origin_y,owned_parent.transform_origin_y));
 case_name="transform-and-individual-inherit";LpComputedStyle all=compute(&sheet,"owned-inherit-all",&owned_parent);
 check("individual transforms composed exactly once",all.transform.count==5&&all.individual_transform_set[0]&&all.individual_transform_set[1]&&all.individual_transform_set[2]);
 case_name="owned-initial";LpComputedStyle owned_initial=compute(&sheet,"owned-initial",&owned_parent);
 check("owned values reset",owned_initial.font_family&&!strcmp(owned_initial.font_family,"sans-serif")&&!owned_initial.content&&!owned_initial.anim_name&&!owned_initial.grid_cols.count&&!owned_initial.grid_rows.count&&!owned_initial.grid_area_count&&!owned_initial.grid_area&&!owned_initial.precise_gradient&&!owned_initial.has_gradient);
 check("effects reset",owned_initial.transform.count==0&&owned_initial.shadow_count==0&&close_value(owned_initial.transform_origin_x.pct,50)&&close_value(owned_initial.transform_origin_y.pct,50));
 check("animation reset",close_value(owned_initial.anim_duration_ms,0)&&close_value(owned_initial.anim_delay_ms,0)&&close_value(owned_initial.anim_iterations,1));

 case_name="wrap-and-break-independent";LpComputedStyle wrap_parent=compute(&sheet,"wrap-parent",NULL),break_parent=compute(&sheet,"break-parent",NULL);
 check("both positive wrapping controls",wrap_parent.break_anywhere&&break_parent.break_anywhere);
 LpComputedStyle wrap_child=compute(&sheet,"wrap-child",&wrap_parent),break_child=compute(&sheet,"break-child",&break_parent),clear=compute(&sheet,"wrap-clear",&break_parent);
 check("word-break initial preserves inherited overflow-wrap",wrap_child.break_anywhere);
 check("overflow-wrap initial preserves inherited word-break",break_child.break_anywhere);
 check("explicit normal clears both",!clear.break_anywhere);

 case_name="legacy-alias-winner-priority";
 const char *alias_names[]={"alias-standard-last","alias-legacy-last","alias-standard-important","alias-legacy-important","alias-keyword-early","alias-keyword-late"};
 for(size_t i=0;i<sizeof(alias_names)/sizeof(alias_names[0]);i++){
  LpComputedStyle alias=compute(&sheet,alias_names[i],NULL);
  check(alias_names[i],alias.break_anywhere==(i!=5));lp_computed_style_free(&alias);
 }

 lp_computed_style_free(&parent);lp_computed_style_free(&owned_parent);lpcss_stylesheet_free(&sheet);
 case_name="owned-values-after-parent-and-sheet-free";
 check("strings remain usable",owned.font_family&&strstr(owned.font_family,"Audit Serif")&&owned.content&&!strcmp(owned.content,"owned content")&&owned.anim_name&&strstr(owned.anim_name,"audit-animation-name"));
 check("grid data remains usable",owned.grid_cols.count==2&&owned.grid_cols.tracks&&close_value(owned.grid_cols.tracks[1].len.px,40)&&owned.grid_area_count==2&&owned.grid_areas[1].name&&!strcmp(owned.grid_areas[1].name,"side"));
 LpPreciseGradient *gradient_copy=owned.precise_gradient?lp_gradient_value_clone(owned.precise_gradient):NULL;
 check("gradient usable after owner inputs freed",gradient_copy!=NULL);lp_gradient_value_free(gradient_copy);
 case_name="diagnostic-controls";check("supported keyword cases emit no unavailable diagnostic",diagnostics==0);
 lp_computed_style_free(&inherited);lp_computed_style_free(&initial);lp_computed_style_free(&unset);lp_computed_style_free(&root);
 lp_computed_style_free(&border_parent);lp_computed_style_free(&border_child);lp_computed_style_free(&border_medium);
 lp_computed_style_free(&owned);lp_computed_style_free(&all);lp_computed_style_free(&owned_initial);
 lp_computed_style_free(&wrap_parent);lp_computed_style_free(&break_parent);lp_computed_style_free(&wrap_child);lp_computed_style_free(&break_child);lp_computed_style_free(&clear);
 printf("# %d checks, %d failures\n",checks,failures);return failures?1:0;
}
