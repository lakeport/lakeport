#include "../layout_native.h"
#include "../text_pango_native.h"
#include "../lp_shadow_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif
#define M_PI_F 3.14159265358979323846f
/* Extract the production paint helpers; do not reproduce their algorithm. */
#include "gradient_cairo.inc"

/* A CSS-consumption/paint probe of the authored sample, not a layout oracle or
 * a substitute for building its current Lean application closure. */
int main(int argc, char **argv) {
    if (argc != 3) return 2;
    size_t length = 0;
    char *bytes = jm_read_file(argv[1], &length), error[256];
    LpCssStylesheet sheet = {0};
    if (!bytes || !lpcss_parse((uint8_t *)bytes, length, &sheet, error, sizeof(error))) {
        free(bytes); return 2;
    }
    free(bytes);
    char *main_classes[] = {"min-h-screen", "bg-stone-100", "p-8"};
    char *section_classes[] = {"flex", "flex-col", "gap-6", "rounded-xl", "bg-white", "p-6", "shadow-md", "dark:bg-stone-900"};
    char *gradient_classes[] = {"h-24", "w-64", "rounded-xl", "bg-linear-to-r", "from-teal-500", "to-sky-500", "shadow-lg"};
    LpKeyVal attrs[] = {{"theme", "light"}};
    LpNodeStyle records[4] = {0};
    records[1].classes = main_classes; records[1].class_count = 3;
    records[1].attrs = attrs; records[1].attr_count = 1;
    records[2].classes = section_classes; records[2].class_count = 8;
    records[3].classes = gradient_classes; records[3].class_count = 7;
    LpStyleQueryNode nodes[4] = {0};
    const int tags[] = {LP_TAG_KIND_DOCUMENT, LP_TAG_KIND_MAIN, LP_TAG_KIND_SECTION, LP_TAG_KIND_DIV};
    const LpStyleQueryNode *children[] = {&nodes[1], &nodes[2], &nodes[3]};
    LpComputedStyle styles[4] = {0};
    LpViewport viewport = lp_viewport_make(640, 640, 1, 1, false);
    for (size_t i = 0; i < 4; i++) {
        nodes[i].tag_kind = tags[i]; nodes[i].record = &records[i];
        nodes[i].style_parent = i ? &nodes[i-1] : NULL;
        if (i < 3) { nodes[i].children = &children[i]; nodes[i].child_count = 1; }
    }
    for (size_t i = 0; i < 4; i++)
        lpcss_cascade_compute(&sheet, &nodes[i], i ? &styles[i-1] : NULL, viewport, &styles[i]);
    int result = 2;
    if (!styles[3].has_gradient || !styles[3].precise_gradient) {
        fprintf(stderr, "Tailwind sample gradient failed actual CSS cascade\n");
    } else {
        cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 512, 192);
        cairo_t *cr = cairo_create(surface);
        cairo_set_source_rgb(cr, 1, 1, 1); cairo_paint(cr); cairo_scale(cr, 2, 2);
        float radii[4]; resolve_corner_radii(&styles[3], 256, 96, radii);
        paint_background(cr, &styles[3], 256, 96, radii);
        result = cairo_status(cr) == CAIRO_STATUS_SUCCESS &&
            cairo_surface_write_to_png(surface, argv[2]) == CAIRO_STATUS_SUCCESS ? 0 : 2;
        cairo_destroy(cr); cairo_surface_destroy(surface);
    }
    for (size_t i = 0; i < 4; i++) lp_computed_style_free(&styles[i]);
    lpcss_stylesheet_free(&sheet);
    return result;
}
