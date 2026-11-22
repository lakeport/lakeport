/*
 * Lakeport Desktop (Windows) — `data-lp-svg` vector icons via ID2D1PathGeometry / ID2D1GeometrySink
 *
 * Attribute contract (packages/lakeport-cli/src/LakeportCli/LpTsx.lean "SVG lowering"; LPST keys are
 * stored without the `data-` prefix, lp_node_style_attr() accepts both spellings):
 *   root  <div data-lp-svg="minX minY w h" [lp-svg-fill] [lp-svg-stroke] [lp-svg-stroke-width]>
 *   shape <span data-lp-svg-shape="path|circle|rect" ...>
 *           path   lp-d
 *           circle lp-cx lp-cy lp-r
 *           rect   lp-x lp-y lp-w lp-h [lp-rx]
 *         + lp-fill / lp-stroke / lp-stroke-width (inherit from the root's lp-svg-* when absent)
 * Paint defaults follow SVG 1.1: fill = black, stroke = none, stroke-width = 1; `currentColor`
 * resolves to the CSS `color` of the shape node. The viewBox maps into the root's content box with
 * preserveAspectRatio="xMidYMid meet" (the SVG default, which is what the web/Chromium oracle renders).
 *
 * Path grammar: M m L l H h V v C c S s Q q T t A a Z z (implicit repeats, comma/space separators,
 * exponent numbers, compact flag syntax "a8 8 0 1 1-2.34-5.66"). Arcs map 1:1 onto D2D1_ARC_SEGMENT.
 */
#ifndef LAKEPORT_SVG_D2D_H
#define LAKEPORT_SVG_D2D_H

#include <d2d1.h>
#include <stdbool.h>
#include <stdint.h>

#include "lpcss_native.h"

/* Parses "minX minY w h" (comma or space separated). Returns false on malformed / non-positive size. */
bool lpw_svg_parse_viewbox(const char *s, float out_vb[4]);

/* Parses an SVG paint: "none" -> *out_none = true; "currentColor" -> current; #rgb/#rgba/#rrggbb/
 * #rrggbbaa, rgb()/rgba(), transparent and the CSS basic named colors. Returns false if unparseable. */
bool lpw_svg_parse_paint(const char *s, LpColor current, LpColor *out, bool *out_none);

/* Builds a path geometry from SVG path data (new reference, NULL on empty/invalid data). */
ID2D1PathGeometry *lpw_svg_build_path(ID2D1Factory *factory, const char *d, bool filled);
ID2D1PathGeometry *lpw_svg_build_path_ex(ID2D1Factory *factory, const char *d, bool filled, D2D1_FILL_MODE fill_mode);

/* Builds a polyline (closed=false) or polygon (closed=true) geometry from SVG points="..." attribute. */
ID2D1PathGeometry *lpw_svg_build_poly(ID2D1Factory *factory, const char *points, bool closed,
                                      bool filled, D2D1_FILL_MODE fill_mode);

/* Builds an open line segment geometry from (x1, y1) to (x2, y2). */
ID2D1PathGeometry *lpw_svg_build_line(ID2D1Factory *factory, float x1, float y1, float x2, float y2);

#endif /* LAKEPORT_SVG_D2D_H */
