
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d,float s){LpTextMeasurer *tm=NULL;assert(lp_measurer_create(d,s,NULL,&tm,NULL)==LP_PANGO_READY);return tm;}
#include "placeholder_test_support.h"

static int checks, failures;
#define CHECK(v, name) do { checks++; if (!(v)) { failures++; fprintf(stderr, "not ok %d - %s\n", checks, name); } else printf("ok %d - %s\n", checks, name); } while (0)
static LpLayoutNode *layout_node(LpStyledDocument *doc, int id) { return lp_styled_doc_find_by_id(doc, id); }

int main(void) {
    LpViewMirror mirror; lp_mirror_init(&mirror);
    CHECK(ph_add(&mirror, LC_CONTAINER, 1, -1, NULL) &&
          ph_add(&mirror, LC_BUTTON, 2, 1, NULL) &&
          ph_add(&mirror, LC_CONTAINER, 3, 1, NULL) &&
          ph_add(&mirror, LC_TEXT, 4, 2, "Label"), "construct actual mirror with raw-text button child and sibling");
    ph_style(&mirror, 1, LP_TAG_KIND_DIV, "outer", "", NULL, 0);
    ph_style(&mirror, 2, LP_TAG_KIND_BUTTON, "probe", "", NULL, 0);
    ph_style(&mirror, 3, LP_TAG_KIND_DIV, "sibling", "", NULL, 0);
    const char *css = "div,button {background-color:white;color:black;border-style:solid;border-width:0px}"
        ".outer:hover {background-color:red}.probe:hover {background-color:green}"
        ".sibling:hover {background-color:blue}.outer:active {opacity:.6}.probe:active {opacity:.5}"
        ".outer:focus {color:red}.probe:focus {color:blue}"
        "@media (hover:hover) {.probe:hover {border-width:2px}}";
    LpCssStylesheet sheet = {0}; CHECK(lpcss_supplement_from_css(&sheet, css, strlen(css)), "compile independent interaction controls");
    LpTextMeasurer *measurer = test_pango_create(1, 1); CHECK(measurer != NULL, "create native text measurer");
    LpStyledDocument doc; lp_styled_doc_init(&doc);
    LpViewport vp = lp_viewport_make(640, 240, 1, 1, false);
    LpInteractionState inter = {4, 4, 2, -1, -1, NULL, 0, 0};
    lp_styled_doc_build_and_layout(&doc, &mirror, &sheet, measurer, vp, &inter);
    CHECK(layout_node(&doc, 1) && layout_node(&doc, 2) && layout_node(&doc, 3), "materialize all semantic nodes");
    if (!layout_node(&doc, 1) || !layout_node(&doc, 2) || !layout_node(&doc, 3)) return 1;
    CHECK(layout_node(&doc, 1)->style.background_color == 0xffff0000u, "raw-text hover designates outer ancestor");
    CHECK(layout_node(&doc, 2)->style.background_color == 0xff008000u, "raw-text hover designates button ancestor");
    CHECK(layout_node(&doc, 3)->style.background_color == 0xffffffffu, "hover does not designate sibling");
    CHECK(fabsf(layout_node(&doc, 1)->style.opacity - .6f) < .000001f && fabsf(layout_node(&doc, 2)->style.opacity - .5f) < .000001f, "active designates ancestor elements");
    CHECK(layout_node(&doc, 1)->style.color == 0xff000000u && layout_node(&doc, 2)->style.color == 0xff0000ffu, "focus stays on its own element");
    CHECK(layout_node(&doc, 2)->style.border_top == 2, "hover capability admits media guard");
    lp_viewport_set_media_environment(&vp, LP_MEDIA_REQ_SCREEN);
    lp_styled_doc_build_and_layout(&doc, &mirror, &sheet, measurer, vp, &inter);
    CHECK(layout_node(&doc, 2)->style.border_top == 0 && layout_node(&doc, 2)->style.background_color == 0xff008000u, "pointer state cannot invent media capability");
    inter.hover_id = 3; inter.active_id = -1; inter.focus_id = -1;
    lp_styled_doc_build_and_layout(&doc, &mirror, &sheet, measurer, vp, &inter);
    CHECK(layout_node(&doc, 2)->style.background_color == 0xffffffffu && layout_node(&doc, 3)->style.background_color == 0xff0000ffu, "moving to sibling removes previous subtree hover");
    CHECK(layout_node(&doc, 1)->style.background_color == 0xffff0000u && layout_node(&doc, 1)->style.opacity == 1, "shared ancestor remains hovered while released activation clears");
    inter.hover_id = -1;
    lp_styled_doc_build_and_layout(&doc, &mirror, &sheet, measurer, vp, &inter);
    CHECK(layout_node(&doc, 1)->style.background_color == 0xffffffffu && layout_node(&doc, 3)->style.background_color == 0xffffffffu, "leaving tree clears ancestor hover");
    lp_styled_doc_free(&doc); lp_measurer_destroy(measurer); cairo_debug_reset_static_data(); lp_pango_global_shutdown(); lpcss_stylesheet_free(&sheet); lp_mirror_free(&mirror);
    printf("1..%d\n", checks); return failures ? 1 : 0;
}
