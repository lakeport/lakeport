/*
 * Lakeport Desktop (Linux C11) — Inline SVG, Async Image Cache & 3D/Filter Scene Painter
 * Included by lakeport_linux_host.c (single-TU compatible).
 */

static bool host_native_input_is_mounted(HostApp *app, int64_t node_id);
static bool host_input_is_password(const LpMirrorNode *mn);

/* ---- Complete Inline <svg> Cairo Vector Renderer -------------------------------------------- */

typedef struct {
    char                id[128];
    const LpLayoutNode *node;
} SvgDefEntry;

typedef struct {
    SvgDefEntry *defs;
    size_t       def_count;
    size_t       def_cap;
    float        vb[4];
} SvgDocCtx;

static float svg_num_attr(HostApp *app, const LpLayoutNode *rec, const char *name, float def) {
    const char *v = rec ? host_element_property(app, rec, name) : NULL;
    float f = def;
    if (v && lp_svg_parse_number(v, &f)) return f;
    return def;
}

static float svg_num_attr2(HostApp *app, const LpLayoutNode *rec, const char *primary, const char *fallback, float def) {
    const char *v = rec ? host_element_property(app, rec, primary) : NULL;
    if ((!v || !*v) && rec && fallback) v = host_element_property(app, rec, fallback);
    float f = def;
    if (v && lp_svg_parse_number(v, &f)) return f;
    return def;
}

static bool svg_coord_or_pct_attr(HostApp *app, const LpLayoutNode *rec, const char *name, float *out_val, bool *out_is_pct) {
    const char *v = rec ? host_element_property(app, rec, name) : NULL;
    if (!v) return false;
    while (*v == ' ' || *v == '\t') v++;
    char *end = NULL;
    float f = strtof(v, &end);
    if (end == v || !isfinite(f)) return false;
    while (*end == ' ' || *end == '\t') end++;
    if (*end == '%') {
        *out_val = f * 0.01f;
        *out_is_pct = true;
        return true;
    }
    *out_val = f;
    *out_is_pct = false;
    return true;
}

static float svg_resolve_grad_coord(HostApp *app, const LpLayoutNode *rec, const char *name, float def_val,
                                    bool user_space, float vb_origin, float vb_span) {
    float v = 0.0f;
    bool is_pct = false;
    if (!svg_coord_or_pct_attr(app, rec, name, &v, &is_pct)) return def_val;
    if (is_pct && user_space) return vb_origin + v * vb_span;
    return v;
}

static float svg_resolve_grad_coord2(HostApp *app, const LpLayoutNode *rec, const char *primary, const char *fallback,
                                     float def_val, bool user_space, float vb_origin, float vb_span) {
    float v = 0.0f;
    bool is_pct = false;
    if (!svg_coord_or_pct_attr(app, rec, primary, &v, &is_pct) &&
        (!fallback || !svg_coord_or_pct_attr(app, rec, fallback, &v, &is_pct))) {
        return def_val;
    }
    if (is_pct && user_space) return vb_origin + v * vb_span;
    return v;
}

static cairo_fill_rule_t svg_parse_fillrule(const char *v, cairo_fill_rule_t def_rule) {
    if (!v) return def_rule;
    while (*v == ' ' || *v == '\t') v++;
    if (strncasecmp(v, "evenodd", 7) == 0) return CAIRO_FILL_RULE_EVEN_ODD;
    if (strncasecmp(v, "nonzero", 7) == 0) return CAIRO_FILL_RULE_WINDING;
    return def_rule;
}

static void svg_collect_defs_rec(HostApp *app, SvgDocCtx *ctx, const LpLayoutNode *n) {
    if (!n) return;
    if (n) {
        const char *id = host_element_property(app, n, "id");
        if (id && *id) {
            if (ctx->def_count == ctx->def_cap) {
                size_t nc = ctx->def_cap ? ctx->def_cap * 2 : 16;
                SvgDefEntry *arr = realloc(ctx->defs, nc * sizeof(SvgDefEntry));
                if (arr) {
                    ctx->defs = arr;
                    ctx->def_cap = nc;
                }
            }
            if (ctx->def_count < ctx->def_cap) {
                snprintf(ctx->defs[ctx->def_count].id, sizeof(ctx->defs[ctx->def_count].id), "%s", id);
                ctx->defs[ctx->def_count].node = n;
                ctx->def_count++;
            }
        }
    }
    for (size_t i = 0; i < n->child_count; i++) {
        svg_collect_defs_rec(app, ctx, n->children[i]);
    }
}

static const LpLayoutNode *svg_find_def(const SvgDocCtx *ctx, const char *id) {
    if (!ctx || !id || !*id) return NULL;
    for (size_t i = 0; i < ctx->def_count; i++) {
        if (strcmp(ctx->defs[i].id, id) == 0) return ctx->defs[i].node;
    }
    return NULL;
}

static void svg_apply_transform_attr(HostApp *app, cairo_t *cr, const LpLayoutNode *rec) {
    const char *tf = rec ? host_element_property(app, rec, "transform") : NULL;
    if (!tf || !*tf) return;
    float m[6];
    if (lp_svg_parse_transform(tf, m)) {
        cairo_matrix_t cm;
        cairo_matrix_init(&cm, m[0], m[1], m[2], m[3], m[4], m[5]);
        cairo_transform(cr, &cm);
    }
}

static void svg_append_path(cairo_t *cr, const LpSvgPath *p) {
    for (size_t i = 0; i < p->count; i++) {
        const LpSvgSeg *s = &p->segs[i];
        switch (s->kind) {
        case LP_SVG_MOVE:  cairo_move_to(cr, s->x, s->y); break;
        case LP_SVG_LINE:  cairo_line_to(cr, s->x, s->y); break;
        case LP_SVG_CUBIC: cairo_curve_to(cr, s->x1, s->y1, s->x2, s->y2, s->x, s->y); break;
        case LP_SVG_CLOSE: cairo_close_path(cr); break;
        }
    }
}

static void svg_append_elliptical_rect(cairo_t *cr, double x, double y, double w, double h, double rx, double ry) {
    if (w <= 0.0 || h <= 0.0) return;
    if (rx <= 0.0 || ry <= 0.0) {
        cairo_rectangle(cr, x, y, w, h);
        return;
    }
    if (rx > w * 0.5) rx = w * 0.5;
    if (ry > h * 0.5) ry = h * 0.5;
    cairo_new_sub_path(cr);
    cairo_move_to(cr, x + rx, y);
    cairo_line_to(cr, x + w - rx, y);
    cairo_save(cr);
    cairo_translate(cr, x + w - rx, y + ry);
    cairo_scale(cr, rx, ry);
    cairo_arc(cr, 0.0, 0.0, 1.0, -M_PI * 0.5, 0.0);
    cairo_restore(cr);

    cairo_line_to(cr, x + w, y + h - ry);
    cairo_save(cr);
    cairo_translate(cr, x + w - rx, y + h - ry);
    cairo_scale(cr, rx, ry);
    cairo_arc(cr, 0.0, 0.0, 1.0, 0.0, M_PI * 0.5);
    cairo_restore(cr);

    cairo_line_to(cr, x + rx, y + h);
    cairo_save(cr);
    cairo_translate(cr, x + rx, y + h - ry);
    cairo_scale(cr, rx, ry);
    cairo_arc(cr, 0.0, 0.0, 1.0, M_PI * 0.5, M_PI);
    cairo_restore(cr);

    cairo_line_to(cr, x, y + ry);
    cairo_save(cr);
    cairo_translate(cr, x + rx, y + ry);
    cairo_scale(cr, rx, ry);
    cairo_arc(cr, 0.0, 0.0, 1.0, M_PI, M_PI * 1.5);
    cairo_restore(cr);
    cairo_close_path(cr);
}

static bool svg_build_leaf_path(HostApp *app, cairo_t *cr, const char *shape, const LpLayoutNode *rec, bool *out_can_fill) {
    *out_can_fill = true;
    if (strcmp(shape, "path") == 0) {
        const char *d = host_element_property(app, rec, "d");
        LpSvgPath path;
        lp_svg_path_init(&path);
        if (d) lp_svg_parse_path(d, &path);
        bool ok = path.count > 0;
        if (ok) svg_append_path(cr, &path);
        lp_svg_path_free(&path);
        return ok;
    }
    if (strcmp(shape, "circle") == 0) {
        float r = svg_num_attr(app, rec, "r", 0.0f);
        if (r <= 0.0f) return false;
        cairo_new_sub_path(cr);
        cairo_arc(cr, svg_num_attr(app, rec, "cx", 0.0f), svg_num_attr(app, rec, "cy", 0.0f), r, 0.0, 2.0 * M_PI);
        cairo_close_path(cr);
        return true;
    }
    if (strcmp(shape, "ellipse") == 0) {
        float rx = svg_num_attr(app, rec, "rx", 0.0f);
        float ry = svg_num_attr(app, rec, "ry", 0.0f);
        if (rx <= 0.0f || ry <= 0.0f) return false;
        float cx = svg_num_attr(app, rec, "cx", 0.0f);
        float cy = svg_num_attr(app, rec, "cy", 0.0f);
        cairo_new_sub_path(cr);
        cairo_save(cr);
        cairo_translate(cr, cx, cy);
        cairo_scale(cr, rx, ry);
        cairo_arc(cr, 0.0, 0.0, 1.0, 0.0, 2.0 * M_PI);
        cairo_restore(cr);
        cairo_close_path(cr);
        return true;
    }
    if (strcmp(shape, "rect") == 0) {
        float x = svg_num_attr(app, rec, "x", 0.0f), y = svg_num_attr(app, rec, "y", 0.0f);
        float w = svg_num_attr(app, rec, "width", 0.0f), h = svg_num_attr(app, rec, "height", 0.0f);
        if (w <= 0.0f || h <= 0.0f) return false;
        const char *rx_s = host_element_property(app, rec, "rx");
        const char *ry_s = host_element_property(app, rec, "ry");
        float rx = 0.0f, ry = 0.0f;
        bool has_rx = rx_s && lp_svg_parse_number(rx_s, &rx) && rx > 0.0f;
        bool has_ry = ry_s && lp_svg_parse_number(ry_s, &ry) && ry > 0.0f;
        if (has_rx && !has_ry) ry = rx;
        else if (has_ry && !has_rx) rx = ry;
        svg_append_elliptical_rect(cr, x, y, w, h, fmaxf(0.0f, rx), fmaxf(0.0f, ry));
        return true;
    }
    if (strcmp(shape, "line") == 0) {
        float x1 = svg_num_attr2(app, rec, "x1", "lp-x1", 0.0f), y1 = svg_num_attr2(app, rec, "y1", "lp-y1", 0.0f);
        float x2 = svg_num_attr2(app, rec, "x2", "lp-x2", 0.0f), y2 = svg_num_attr2(app, rec, "y2", "lp-y2", 0.0f);
        cairo_move_to(cr, x1, y1);
        cairo_line_to(cr, x2, y2);
        *out_can_fill = false;
        return true;
    }
    if (strcmp(shape, "polyline") == 0 || strcmp(shape, "polygon") == 0) {
        const char *pts_str = host_element_property(app, rec, "points");
        float *pts = NULL;
        size_t npts = 0;
        if (!pts_str || !lp_svg_parse_points(pts_str, &pts, &npts) || npts < 2) {
            free(pts);
            return false;
        }
        cairo_move_to(cr, pts[0], pts[1]);
        for (size_t i = 1; i < npts; i++) {
            cairo_line_to(cr, pts[i * 2], pts[i * 2 + 1]);
        }
        if (strcmp(shape, "polygon") == 0) cairo_close_path(cr);
        free(pts);
        return true;
    }
    return false;
}

static void svg_append_clip_children_rec(HostApp *app, cairo_t *cr, const LpLayoutNode *node, cairo_fill_rule_t *io_rule) {
    for (size_t i = 0; i < node->child_count; i++) {
        const LpLayoutNode *c = node->children[i];
        if (!c || c->style.display == LP_DISP_NONE || !c->style.visible) continue;
        const char *shape = host_element_property(app, c, "svgKind");
        if (!shape) continue;
        const char *cr_attr = host_element_property(app, c, "clipRule");
        if (!cr_attr) cr_attr = host_element_property(app, c, "fillRule");
        if (cr_attr) *io_rule = svg_parse_fillrule(cr_attr, *io_rule);

        cairo_save(cr);
        svg_apply_transform_attr(app, cr, c);
        if (strcmp(shape, "group") == 0 || strcmp(shape, "g") == 0) {
            svg_append_clip_children_rec(app, cr, c, io_rule);
        } else {
            bool dummy_fill = true;
            (void)svg_build_leaf_path(app, cr, shape, c, &dummy_fill);
        }
        cairo_restore(cr);
    }
}

static void svg_apply_clip_url(HostApp *app, cairo_t *cr, const SvgDocCtx *ctx, const char *clip_attr,
                               double bx, double by, double bw, double bh, int depth) {
    if (!clip_attr || !*clip_attr || depth > 4) return;
    char id[128];
    if (!lp_svg_parse_url_id(clip_attr, id, sizeof(id))) return;
    const LpLayoutNode *cp = svg_find_def(ctx, id);
    if (!cp || !cp) return;
    const char *cp_shape = host_element_property(app, cp, "svgKind");
    if (!cp_shape || strcmp(cp_shape, "clipPath") != 0) return;

    const char *units = host_element_property(app, cp, "clipPathUnits");
    bool obj_bbox = units && strcmp(units, "objectBoundingBox") == 0;

    cairo_fill_rule_t rule = svg_parse_fillrule(host_element_property(app, cp, "clipRule"), CAIRO_FILL_RULE_WINDING);
    cairo_new_path(cr);
    cairo_save(cr);
    if (obj_bbox) {
        cairo_translate(cr, bx, by);
        cairo_scale(cr, fmax(1e-4, bw), fmax(1e-4, bh));
    }
    svg_apply_transform_attr(app, cr, cp);
    svg_append_clip_children_rec(app, cr, cp, &rule);
    cairo_restore(cr);

    cairo_set_fill_rule(cr, rule);
    cairo_clip(cr);
    cairo_set_fill_rule(cr, CAIRO_FILL_RULE_WINDING);
}

static cairo_pattern_t *svg_create_gradient_pattern(HostApp *app, const SvgDocCtx *ctx, const char *id,
                                                    double bx, double by, double bw, double bh,
                                                    float alpha_mul) {
    const LpLayoutNode *gn = svg_find_def(ctx, id);
    if (!gn || !gn) return NULL;
    const char *gkind = host_element_property(app, gn, "svgKind");
    if (!gkind) return NULL;
    bool is_linear = strcmp(gkind, "linearGradient") == 0;
    bool is_radial = strcmp(gkind, "radialGradient") == 0;
    if (!is_linear && !is_radial) return NULL;

    const char *units = host_element_property(app, gn, "gradientUnits");
    bool user_space = units && strcmp(units, "userSpaceOnUse") == 0;

    cairo_pattern_t *pat = NULL;
    if (is_linear) {
        float x1 = svg_resolve_grad_coord2(app, gn, "x1", "lp-x1", user_space ? ctx->vb[0] : 0.0f, user_space, ctx->vb[0], ctx->vb[2]);
        float y1 = svg_resolve_grad_coord2(app, gn, "y1", "lp-y1", user_space ? ctx->vb[1] : 0.0f, user_space, ctx->vb[1], ctx->vb[3]);
        float x2 = svg_resolve_grad_coord2(app, gn, "x2", "lp-x2", user_space ? (ctx->vb[0] + ctx->vb[2]) : 1.0f, user_space, ctx->vb[0], ctx->vb[2]);
        float y2 = svg_resolve_grad_coord2(app, gn, "y2", "lp-y2", user_space ? ctx->vb[1] : 0.0f, user_space, ctx->vb[1], ctx->vb[3]);
        pat = cairo_pattern_create_linear(x1, y1, x2, y2);
    } else {
        float cx = svg_resolve_grad_coord(app, gn, "cx", user_space ? (ctx->vb[0] + ctx->vb[2] * 0.5f) : 0.5f, user_space, ctx->vb[0], ctx->vb[2]);
        float cy = svg_resolve_grad_coord(app, gn, "cy", user_space ? (ctx->vb[1] + ctx->vb[3] * 0.5f) : 0.5f, user_space, ctx->vb[1], ctx->vb[3]);
        float diag = hypotf(ctx->vb[2], ctx->vb[3]) / 1.41421356f;
        float r  = svg_resolve_grad_coord(app, gn, "r",  user_space ? (diag * 0.5f) : 0.5f, user_space, 0.0f, diag);
        float fx = svg_resolve_grad_coord(app, gn, "fx", cx, user_space, ctx->vb[0], ctx->vb[2]);
        float fy = svg_resolve_grad_coord(app, gn, "fy", cy, user_space, ctx->vb[1], ctx->vb[3]);
        pat = cairo_pattern_create_radial(fx, fy, 0.0, cx, cy, fmax(1e-5, (double)r));
    }
    if (!pat) return NULL;

    float prev_off = 0.0f;
    size_t stop_added = 0;
    for (size_t i = 0; i < gn->child_count; i++) {
        const LpLayoutNode *sn = gn->children[i];
        if (!sn) continue;
        const char *sshape = host_element_property(app, sn, "svgKind");
        if (!sshape || strcmp(sshape, "stop") != 0) continue;

        float off = 0.0f;
        bool dummy_pct = false;
        if (svg_coord_or_pct_attr(app, sn, "offset", &off, &dummy_pct)) {
            if (off < 0.0f) off = 0.0f;
            if (off > 1.0f) off = 1.0f;
        }
        if (off < prev_off) off = prev_off;
        prev_off = off;

        LpColor scol = 0xFF000000u;
        const char *sc_str = host_element_property(app, sn, "stopColor");
        if (sc_str) (void)lpcss_parse_color(sc_str, sn->style.color, &scol);
        float sop = fminf(1.0f, fmaxf(0.0f, svg_num_attr(app, sn, "stopOpacity", 1.0f)));
        double a = ((double)((scol >> 24) & 0xFFu) / 255.0) * (double)sop * (double)alpha_mul;
        cairo_pattern_add_color_stop_rgba(
            pat, (double)off,
            (double)((scol >> 16) & 0xFFu) / 255.0,
            (double)((scol >> 8) & 0xFFu) / 255.0,
            (double)(scol & 0xFFu) / 255.0,
            a);
        stop_added++;
    }
    if (stop_added == 0) {
        cairo_pattern_destroy(pat);
        return NULL;
    }

    /* Build grad_to_user = BBox * gradientTransform, then invert for cairo_pattern_set_matrix */
    double ba = user_space ? 1.0 : fmax(1e-4, bw);
    double bd = user_space ? 1.0 : fmax(1e-4, bh);
    double be = user_space ? 0.0 : bx;
    double bf = user_space ? 0.0 : by;
    float gt[6] = { 1.0f, 0.0f, 0.0f, 1.0f, 0.0f, 0.0f };
    const char *gt_str = host_element_property(app, gn, "gradientTransform");
    if (gt_str && *gt_str) (void)lp_svg_parse_transform(gt_str, gt);

    double ma = ba * (double)gt[0];
    double mb = bd * (double)gt[1];
    double mc = ba * (double)gt[2];
    double md = bd * (double)gt[3];
    double me = ba * (double)gt[4] + be;
    double mf = bd * (double)gt[5] + bf;

    cairo_matrix_t cm;
    cairo_matrix_init(&cm, ma, mb, mc, md, me, mf);
    if (cairo_matrix_invert(&cm) == CAIRO_STATUS_SUCCESS) {
        cairo_pattern_set_matrix(pat, &cm);
    }
    cairo_pattern_set_extend(pat, CAIRO_EXTEND_PAD);
    return pat;
}

static void svg_compute_subtree_bbox(HostApp *app, cairo_t *cr, const LpLayoutNode *n, double *bx, double *by, double *bw, double *bh) {
    *bx = 0.0; *by = 0.0; *bw = 1.0; *bh = 1.0;
    cairo_save(cr);
    cairo_identity_matrix(cr);
    cairo_new_path(cr);
    if (n) {
        const char *shape = host_element_property(app, n, "svgKind");
        if (shape && (strcmp(shape, "group") == 0 || strcmp(shape, "g") == 0)) {
            cairo_fill_rule_t dummy = CAIRO_FILL_RULE_WINDING;
            svg_append_clip_children_rec(app, cr, n, &dummy);
        } else if (shape) {
            bool dummy_fill = true;
            (void)svg_build_leaf_path(app, cr, shape, n, &dummy_fill);
        }
    }
    double x1 = 0, y1 = 0, x2 = 0, y2 = 0;
    cairo_path_extents(cr, &x1, &y1, &x2, &y2);
    cairo_new_path(cr);
    cairo_restore(cr);
    if (x2 > x1 || y2 > y1) {
        *bx = x1;
        *by = y1;
        *bw = fmax(1e-4, x2 - x1);
        *bh = fmax(1e-4, y2 - y1);
    }
}

static void svg_paint_node_rec(HostApp *app, cairo_t *cr, const SvgDocCtx *ctx, const LpLayoutNode *c, int depth) {
    if (!c || !c->svg_shape || c->style.display == LP_DISP_NONE || depth > 32) return;
    const LpLayoutNode *rec = c;
    const char *shape = rec ? host_element_property(app, rec, "svgKind") : NULL;
    if (!shape) return;

    /* Non-rendered definition containers, stops, masks & filter primitives */
    if (strcmp(shape, "defs") == 0 || strcmp(shape, "linearGradient") == 0 ||
        strcmp(shape, "radialGradient") == 0 || strcmp(shape, "clipPath") == 0 ||
        strcmp(shape, "stop") == 0 || strcmp(shape, "mask") == 0 ||
        strcmp(shape, "filter") == 0 || strncmp(shape, "fe", 2) == 0) {
        return;
    }

    float attr_op = fminf(1.0f, fmaxf(0.0f, svg_num_attr(app, rec, "opacity", 1.0f)));
    float elem_op = c->style.opacity * attr_op;
    if (elem_op <= 0.002f) return;

    cairo_save(cr);
    svg_apply_transform_attr(app, cr, rec);

    const char *clip_attr = host_element_property(app, rec, "clipPath");
    if (clip_attr && *clip_attr) {
        double bx, by, bw, bh;
        svg_compute_subtree_bbox(app, cr, c, &bx, &by, &bw, &bh);
        svg_apply_clip_url(app, cr, ctx, clip_attr, bx, by, bw, bh, 0);
    }

    bool isolated = elem_op < 0.999f;
    if (isolated) cairo_push_group(cr);

    if (strcmp(shape, "group") == 0 || strcmp(shape, "g") == 0) {
        for (size_t i = 0; i < c->child_count; i++) {
            svg_paint_node_rec(app, cr, ctx, c->children[i], depth + 1);
        }
    } else if (c->style.visible) {
        const LpSvgPaint *fill = &c->style.svg_fill;
        const LpSvgPaint *stroke = &c->style.svg_stroke;
        float fill_opacity = c->style.svg_fill_opacity;
        float stroke_opacity = c->style.svg_stroke_opacity;
        float stroke_width = lpcss_resolve_svg_stroke_width(c->style.svg_stroke_width, ctx->vb);
        cairo_fill_rule_t fill_rule = (c->style.svg_fill_rule == LP_SVG_FILL_RULE_EVENODD)
            ? CAIRO_FILL_RULE_EVEN_ODD : CAIRO_FILL_RULE_WINDING;
        cairo_line_cap_t line_cap = (c->style.svg_stroke_linecap == LP_SVG_LINECAP_ROUND)
            ? CAIRO_LINE_CAP_ROUND
            : (c->style.svg_stroke_linecap == LP_SVG_LINECAP_SQUARE) ? CAIRO_LINE_CAP_SQUARE : CAIRO_LINE_CAP_BUTT;
        cairo_line_join_t line_join = (c->style.svg_stroke_linejoin == LP_SVG_LINEJOIN_ROUND)
            ? CAIRO_LINE_JOIN_ROUND
            : (c->style.svg_stroke_linejoin == LP_SVG_LINEJOIN_BEVEL) ? CAIRO_LINE_JOIN_BEVEL : CAIRO_LINE_JOIN_MITER;
        double miter_limit = (c->style.svg_stroke_miterlimit >= 1.0f && isfinite(c->style.svg_stroke_miterlimit))
            ? (double)c->style.svg_stroke_miterlimit : 4.0;

        cairo_new_path(cr);
        bool can_fill = true;
        if (svg_build_leaf_path(app, cr, shape, rec, &can_fill)) {
            double x1 = 0, y1 = 0, x2 = 0, y2 = 0;
            cairo_path_extents(cr, &x1, &y1, &x2, &y2);
            double bx = x1, by = y1, bw = fmax(1e-4, x2 - x1), bh = fmax(1e-4, y2 - y1);

            if (can_fill && fill->kind != LP_SVG_PAINT_NONE && fill_opacity > 0.0f) {
                cairo_set_fill_rule(cr, fill_rule);
                if (fill->kind == LP_SVG_PAINT_COLOR || fill->kind == LP_SVG_PAINT_CURRENT_COLOR) {
                    LpColor col = (fill->kind == LP_SVG_PAINT_CURRENT_COLOR) ? c->style.color : fill->color;
                    if (((col >> 24) & 0xFFu) > 0) {
                        cairo_set_argb(cr, col, fill_opacity);
                        cairo_fill_preserve(cr);
                    }
                } else if (fill->kind == LP_SVG_PAINT_URL) {
                    cairo_pattern_t *pat = svg_create_gradient_pattern(app, ctx, fill->url_id, bx, by, bw, bh, fill_opacity);
                    if (pat) {
                        cairo_set_source(cr, pat);
                        cairo_fill_preserve(cr);
                        cairo_pattern_destroy(pat);
                    } else if (fill->has_fallback) {
                        LpColor col = fill->fallback_current_color ? c->style.color : fill->color;
                        if (((col >> 24) & 0xFFu) > 0) {
                            cairo_set_argb(cr, col, fill_opacity);
                            cairo_fill_preserve(cr);
                        }
                    }
                }
            }

            if (stroke->kind != LP_SVG_PAINT_NONE && stroke_width > 0.0f && stroke_opacity > 0.0f) {
                cairo_set_line_width(cr, stroke_width);
                cairo_set_line_cap(cr, line_cap);
                cairo_set_line_join(cr, line_join);
                cairo_set_miter_limit(cr, miter_limit);
                if (stroke->kind == LP_SVG_PAINT_COLOR || stroke->kind == LP_SVG_PAINT_CURRENT_COLOR) {
                    LpColor col = (stroke->kind == LP_SVG_PAINT_CURRENT_COLOR) ? c->style.color : stroke->color;
                    if (((col >> 24) & 0xFFu) > 0) {
                        cairo_set_argb(cr, col, stroke_opacity);
                        cairo_stroke_preserve(cr);
                    }
                } else if (stroke->kind == LP_SVG_PAINT_URL) {
                    cairo_pattern_t *pat = svg_create_gradient_pattern(app, ctx, stroke->url_id, bx, by, bw, bh, stroke_opacity);
                    if (pat) {
                        cairo_set_source(cr, pat);
                        cairo_stroke_preserve(cr);
                        cairo_pattern_destroy(pat);
                    } else if (stroke->has_fallback) {
                        LpColor col = stroke->fallback_current_color ? c->style.color : stroke->color;
                        if (((col >> 24) & 0xFFu) > 0) {
                            cairo_set_argb(cr, col, stroke_opacity);
                            cairo_stroke_preserve(cr);
                        }
                    }
                }
            }
            cairo_new_path(cr);
        }
    }

    if (isolated) {
        cairo_pop_group_to_source(cr);
        cairo_paint_with_alpha(cr, elem_op);
    }
    cairo_restore(cr);
}

static void paint_svg_shapes(HostApp *app, cairo_t *cr, const LpLayoutNode *n, float box_h) {
    (void)app;
    float cx = n->pad_left, cy = n->pad_top;
    float cw = fmaxf(0.0f, n->width - n->pad_left - n->pad_right);
    float ch = fmaxf(0.0f, box_h - n->pad_top - n->pad_bottom);
    if (cw <= 0.0f || ch <= 0.0f) return;

    float svg_op = fminf(1.0f, fmaxf(0.0f, svg_num_attr(app, n, "opacity", 1.0f)));
    if (svg_op <= 0.002f) return;

    float scale = 1.0f, tx = cx, ty = cy;
    SvgDocCtx ctx = {0};
    if (n->svg_viewbox[2] > 0.0f && n->svg_viewbox[3] > 0.0f) {
        lp_svg_meet_transform(n->svg_viewbox, cx, cy, cw, ch, &scale, &tx, &ty);
        memcpy(ctx.vb, n->svg_viewbox, sizeof(ctx.vb));
    } else {
        float eff_zoom = (n->style.effective_zoom > 0.0f && isfinite(n->style.effective_zoom))
                       ? n->style.effective_zoom : 1.0f;
        scale = eff_zoom;
        tx = cx;
        ty = cy;
        ctx.vb[0] = 0.0f;
        ctx.vb[1] = 0.0f;
        ctx.vb[2] = cw / eff_zoom;
        ctx.vb[3] = ch / eff_zoom;
    }
    svg_collect_defs_rec(app, &ctx, n);

    cairo_save(cr);
    cairo_rectangle(cr, cx, cy, cw, ch);
    cairo_clip(cr);
    bool root_iso = svg_op < 0.999f;
    if (root_iso) cairo_push_group(cr);
    cairo_translate(cr, tx, ty);
    cairo_scale(cr, scale, scale);

    for (size_t i = 0; i < n->child_count; i++) {
        svg_paint_node_rec(app, cr, &ctx, n->children[i], 0);
    }

    if (root_iso) {
        cairo_pop_group_to_source(cr);
        cairo_paint_with_alpha(cr, svg_op);
    }
    cairo_restore(cr);
    free(ctx.defs);
}

/* ---- Async Disk-Backed Raster & Animated <img> Pipeline (`lp-img`) --------------------------- */

static void host_img_ensure_lock(HostApp *app) {
    if (!app->img_lock_inited) {
        g_mutex_init(&app->img_lock);
        app->img_lock_inited = true;
    }
}

static void host_img_cache_dir(char out_dir[PATH_MAX]) {
    const char *xdg = getenv("XDG_CACHE_HOME");
    if (xdg && *xdg) {
        snprintf(out_dir, PATH_MAX, "%s/lakeport-img-cache", xdg);
    } else {
        const char *home = getenv("HOME");
        if (!home || !*home) home = "/tmp";
        snprintf(out_dir, PATH_MAX, "%s/.cache/lakeport-img-cache", home);
    }
    ensure_dir_tree(out_dir);
}

static GdkPixbuf *pixbuf_apply_exif_orientation(GdkPixbuf *pb, int ori) {
    if (!pb || ori <= 1 || ori > 8) return pb;
    GdkPixbuf *cur = pb;
    if (ori == 2 || ori == 5 || ori == 7) {
        GdkPixbuf *flipped = gdk_pixbuf_flip(cur, TRUE);
        if (flipped) {
            if (cur != pb) g_object_unref(cur);
            cur = flipped;
        }
    } else if (ori == 4) {
        GdkPixbuf *flipped = gdk_pixbuf_flip(cur, FALSE);
        if (flipped) cur = flipped;
    }
    GdkPixbufRotation rot = GDK_PIXBUF_ROTATE_NONE;
    if (ori == 3) rot = GDK_PIXBUF_ROTATE_UPSIDEDOWN;
    else if (ori == 6 || ori == 7) rot = GDK_PIXBUF_ROTATE_CLOCKWISE;
    else if (ori == 5 || ori == 8) rot = GDK_PIXBUF_ROTATE_COUNTERCLOCKWISE;

    if (rot != GDK_PIXBUF_ROTATE_NONE) {
        GdkPixbuf *rotated = gdk_pixbuf_rotate_simple(cur, rot);
        if (rotated) {
            if (cur != pb) g_object_unref(cur);
            cur = rotated;
        }
    }
    if (cur != pb) g_object_unref(pb);
    return cur;
}

static cairo_surface_t *pixbuf_to_cairo_surface(GdkPixbuf *pb) {
    if (!pb) return NULL;
    int w = gdk_pixbuf_get_width(pb);
    int h = gdk_pixbuf_get_height(pb);
    if (w <= 0 || h <= 0) return NULL;
    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
    if (!surf || cairo_surface_status(surf) != CAIRO_STATUS_SUCCESS) {
        if (surf) cairo_surface_destroy(surf);
        return NULL;
    }
    cairo_t *icr = cairo_create(surf);
    gdk_cairo_set_source_pixbuf(icr, pb, 0.0, 0.0);
    cairo_paint(icr);
    cairo_destroy(icr);
    cairo_surface_flush(surf);
    return surf;
}

#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
static bool decode_image_bytes(const uint8_t *bytes, size_t len, bool apply_exif,
                               cairo_surface_t **out_surf,
                               GdkPixbufAnimation **out_anim,
                               GdkPixbufAnimationIter **out_iter,
                               bool *out_animated,
                               int *out_w, int *out_h) {
    *out_surf = NULL;
    *out_anim = NULL;
    *out_iter = NULL;
    *out_animated = false;
    *out_w = *out_h = 0;
    if (!bytes || len == 0) return false;

    int exif_ori = apply_exif ? lp_img_parse_exif_orientation(bytes, len) : 1;

    /* Probe via GdkPixbufAnimation first so multi-frame GIF / WebP / APNG animations are preserved */
    GInputStream *anim_stream = g_memory_input_stream_new_from_data(bytes, (gssize)len, NULL);
    GdkPixbufAnimation *anim = gdk_pixbuf_animation_new_from_stream(anim_stream, NULL, NULL);
    g_object_unref(anim_stream);

    if (anim && !gdk_pixbuf_animation_is_static_image(anim)) {
        GdkPixbufAnimationIter *iter = gdk_pixbuf_animation_get_iter(anim, NULL);
        GdkPixbuf *frame = iter ? gdk_pixbuf_animation_iter_get_pixbuf(iter) : NULL;
        cairo_surface_t *surf = pixbuf_to_cairo_surface(frame);
        if (surf) {
            *out_surf = surf;
            *out_anim = anim;
            *out_iter = iter;
            *out_animated = true;
            *out_w = cairo_image_surface_get_width(surf);
            *out_h = cairo_image_surface_get_height(surf);
            return true;
        }
        if (iter) g_object_unref(iter);
        g_object_unref(anim);
        return false;
    }
    if (anim) g_object_unref(anim);

    GInputStream *pb_stream = g_memory_input_stream_new_from_data(bytes, (gssize)len, NULL);
    GdkPixbuf *pb = gdk_pixbuf_new_from_stream(pb_stream, NULL, NULL);
    g_object_unref(pb_stream);
    if (!pb) return false;

    if (apply_exif) {
        if (exif_ori <= 1) {
            const char *opt = gdk_pixbuf_get_option(pb, "orientation");
            if (opt && opt[0] >= '2' && opt[0] <= '8' && opt[1] == '\0') {
                exif_ori = opt[0] - '0';
            }
        }
        pb = pixbuf_apply_exif_orientation(pb, exif_ori);
    }
    cairo_surface_t *surf = pixbuf_to_cairo_surface(pb);
    g_object_unref(pb);
    if (!surf) return false;

    *out_surf = surf;
    *out_w = cairo_image_surface_get_width(surf);
    *out_h = cairo_image_surface_get_height(surf);
    return true;
}

static gboolean on_img_anim_timer(gpointer user_data);

static void host_schedule_img_anim_timer_locked(HostApp *app) {
    if (app->cfg.headless || app->img_anim_timer_id != 0) return;
    int min_delay = -1;
    for (size_t i = 0; i < app->img_cache_count; i++) {
        HostImgEntry *e = &app->img_cache[i];
        if (e->state == 1 && e->animated && e->iter) {
            int d = gdk_pixbuf_animation_iter_get_delay_time(e->iter);
            if (d >= 0) {
                if (d < 16) d = 100; /* standard browser clamp for 0/1cs GIF frame delays */
                if (min_delay < 0 || d < min_delay) min_delay = d;
            }
        }
    }
    if (min_delay >= 0) {
        app->img_anim_timer_id = g_timeout_add((guint)min_delay, on_img_anim_timer, app);
    }
}

/* Advances animated images to `now_tv` (NULL = current wall-clock time); returns true if any frame changed */
static bool host_img_advance_animations(HostApp *app, const GTimeVal *now_tv) {
    if (!app || !app->img_lock_inited) return false;
    bool changed = false;
    g_mutex_lock(&app->img_lock);
    for (size_t i = 0; i < app->img_cache_count; i++) {
        HostImgEntry *e = &app->img_cache[i];
        if (e->state == 1 && e->animated && e->iter) {
            if (gdk_pixbuf_animation_iter_advance(e->iter, now_tv)) {
                GdkPixbuf *pb = gdk_pixbuf_animation_iter_get_pixbuf(e->iter);
                cairo_surface_t *ns = pixbuf_to_cairo_surface(pb);
                if (ns) {
                    if (e->surf) cairo_surface_destroy(e->surf);
                    e->surf = ns;
                    e->w = cairo_image_surface_get_width(ns);
                    e->h = cairo_image_surface_get_height(ns);
                    changed = true;
                }
            }
        }
    }
    g_mutex_unlock(&app->img_lock);
    return changed;
}

static gboolean on_img_anim_timer(gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    g_mutex_lock(&app->img_lock);
    app->img_anim_timer_id = 0;
    g_mutex_unlock(&app->img_lock);

    if (host_img_advance_animations(app, NULL) && app->drawing_area) {
        gtk_widget_queue_draw(app->drawing_area);
    }

    g_mutex_lock(&app->img_lock);
    host_schedule_img_anim_timer_locked(app);
    g_mutex_unlock(&app->img_lock);
    return G_SOURCE_REMOVE;
}
#pragma GCC diagnostic pop

static uint8_t *load_raw_img_source(const char *src, const char *exe_dir, size_t *out_len) {
    *out_len = 0;
    if (!src || !*src) return NULL;

    /* 1. Inline data:image/...;base64,... or percent-encoded data: URI */
    if (strncmp(src, "data:", 5) == 0) {
        const char *comma = strchr(src + 5, ',');
        if (!comma) return NULL;
        bool is_b64 = false;
        for (const char *p = src + 5; p + 7 <= comma; p++) {
            if (strncasecmp(p, ";base64", 7) == 0) { is_b64 = true; break; }
        }
        if (is_b64) {
            uint8_t *b64_out = NULL;
            if (!lp_base64_decode(comma + 1, strlen(comma + 1), &b64_out, out_len)) {
                free(b64_out);
                *out_len = 0;
                return NULL;
            }
            return b64_out;
        }
        char *unesc = g_uri_unescape_string(comma + 1, NULL);
        if (!unesc) return NULL;
        *out_len = strlen(unesc);
        return (uint8_t *)unesc;
    }

    /* 2. Remote http(s):// with SHA-256 disk cache in $XDG_CACHE_HOME/lakeport-img-cache */
    if (strncmp(src, "http://", 7) == 0 || strncmp(src, "https://", 8) == 0) {
        char cdir[PATH_MAX];
        host_img_cache_dir(cdir);
        char *sha = g_compute_checksum_for_string(G_CHECKSUM_SHA256, src, -1);
        char cpath[PATH_MAX + 128];
        snprintf(cpath, sizeof(cpath), "%s/%s.img", cdir, sha ? sha : "fallback");
        g_free(sha);

        size_t cached_len = 0;
        uint8_t *cached = read_entire_file(cpath, &cached_len);
        if (cached && cached_len > 0) {
            *out_len = cached_len;
            return cached;
        }
        free(cached);

        uint64_t status = 0;
        uint8_t *net_bytes = NULL;
        size_t net_len = 0;
        if (gio_http_exchange("GET", src, NULL, 0, NULL, 0, NULL, NULL,
                              &status, NULL, NULL, &net_bytes, &net_len, NULL, 0) &&
            status >= 200 && status < 300 && net_bytes && net_len > 0) {
            char tmp_path[PATH_MAX + 192];
            snprintf(tmp_path, sizeof(tmp_path), "%s.tmp.%d.%lu",
                     cpath, (int)getpid(), (unsigned long)(uintptr_t)pthread_self());
            FILE *fp = fopen(tmp_path, "wb");
            if (fp) {
                if (fwrite(net_bytes, 1, net_len, fp) == net_len) {
                    fclose(fp);
                    rename(tmp_path, cpath);
                } else {
                    fclose(fp);
                    unlink(tmp_path);
                }
            }
            *out_len = net_len;
            return net_bytes;
        }
        g_free(net_bytes);
        return NULL;
    }

    /* 3. Local file:// or bundled assets/... */
    if (strncmp(src, "file://", 7) == 0) {
        char *f_unesc = g_uri_unescape_string(src + 7, NULL);
        if (!f_unesc) return NULL;
        uint8_t *raw = read_entire_file(f_unesc, out_len);
        g_free(f_unesc);
        return raw;
    }

    if (strstr(src, "..") != NULL) return NULL;
    if (src[0] == '/' && access(src, R_OK) == 0) {
        return read_entire_file(src, out_len);
    }
    const char *rel = src;
    while (*rel == '/') rel++;
    if (strncmp(rel, "assets/", 7) == 0) rel += 7;

    char cand[PATH_MAX * 2];
    snprintf(cand, sizeof(cand), "%s/assets/%s", exe_dir, rel);
    if (access(cand, R_OK) != 0) {
        snprintf(cand, sizeof(cand), "%s/%s", exe_dir, rel);
    }
    if (access(cand, R_OK) != 0) return NULL;
    return read_entire_file(cand, out_len);
}

typedef struct {
    HostApp *app;
    char    *key;
    bool     apply_exif;
    char     exe_dir[PATH_MAX];
} ImgLoadTask;

static gboolean on_img_loaded_idle(gpointer data) {
    HostApp *app = (HostApp *)data;
    g_mutex_lock(&app->img_lock);
    host_schedule_img_anim_timer_locked(app);
    g_mutex_unlock(&app->img_lock);
    host_relayout_and_redraw(app);
    return G_SOURCE_REMOVE;
}

static void *img_loader_worker(void *arg) {
    ImgLoadTask *task = (ImgLoadTask *)arg;
    HostApp *app = task->app;

    size_t raw_len = 0;
    uint8_t *raw = load_raw_img_source(task->key, task->exe_dir, &raw_len);
    cairo_surface_t *surf = NULL;
    GdkPixbufAnimation *anim = NULL;
    GdkPixbufAnimationIter *iter = NULL;
    bool animated = false;
    int iw = 0, ih = 0;
    bool ok = raw && decode_image_bytes(raw, raw_len, task->apply_exif, &surf, &anim, &iter, &animated, &iw, &ih);
    free(raw);

    g_mutex_lock(&app->img_lock);
    for (size_t i = 0; i < app->img_cache_count; i++) {
        if (strcmp(app->img_cache[i].key, task->key) == 0 &&
            app->img_cache[i].no_exif == !task->apply_exif) {
            app->img_cache[i].surf = surf;
            app->img_cache[i].anim = anim;
            app->img_cache[i].iter = iter;
            app->img_cache[i].animated = animated;
            app->img_cache[i].w = iw;
            app->img_cache[i].h = ih;
            app->img_cache[i].state = ok ? 1 : -1;
            surf = NULL;
            anim = NULL;
            iter = NULL;
            break;
        }
    }
    g_mutex_unlock(&app->img_lock);

    if (surf) cairo_surface_destroy(surf);
    if (iter) g_object_unref(iter);
    if (anim) g_object_unref(anim);

    if (!app->cfg.headless) {
        g_idle_add(on_img_loaded_idle, app);
    }
    free(task->key);
    free(task);
    return NULL;
}

/* Looks up or initiates loading `raw_img`; when `sync_wait` is true (headless PNG or unit tests),
 * decodes synchronously so deterministic headless captures render on frame 0. */
static int host_img_acquire_ex(HostApp *app, const char *raw_img, bool apply_exif, bool sync_wait,
                               cairo_surface_t **out_surf, int *out_w, int *out_h) {
    *out_surf = NULL;
    *out_w = *out_h = 0;
    if (!raw_img || !*raw_img) return -1;

    host_img_ensure_lock(app);
    g_mutex_lock(&app->img_lock);
    for (size_t i = 0; i < app->img_cache_count; i++) {
        HostImgEntry *e = &app->img_cache[i];
        if (strcmp(e->key, raw_img) == 0 && e->no_exif == !apply_exif) {
            if (e->state == 0 && sync_wait && e->thread_started) {
                pthread_t th = e->thread;
                e->thread_started = false;
                g_mutex_unlock(&app->img_lock);
                pthread_join(th, NULL);
                g_mutex_lock(&app->img_lock);
                e = &app->img_cache[i];
            }
            int st = e->state;
            if (st == 1 && e->surf) {
                *out_surf = cairo_surface_reference(e->surf);
                *out_w = e->w;
                *out_h = e->h;
            }
            g_mutex_unlock(&app->img_lock);
            return st;
        }
    }

    if (app->img_cache_count == app->img_cache_cap) {
        size_t ncap = app->img_cache_cap ? app->img_cache_cap * 2 : 16;
        HostImgEntry *grown = realloc(app->img_cache, ncap * sizeof(*app->img_cache));
        if (!grown) {
            g_mutex_unlock(&app->img_lock);
            return -1;
        }
        app->img_cache = grown;
        app->img_cache_cap = ncap;
    }

    size_t idx = app->img_cache_count++;
    memset(&app->img_cache[idx], 0, sizeof(HostImgEntry));
    app->img_cache[idx].key = strdup(raw_img);
    app->img_cache[idx].no_exif = !apply_exif;
    app->img_cache[idx].state = 0;

    if (sync_wait) {
        g_mutex_unlock(&app->img_lock);
        size_t raw_len = 0;
        uint8_t *raw = load_raw_img_source(raw_img, app->cfg.exe_dir, &raw_len);
        cairo_surface_t *surf = NULL;
        GdkPixbufAnimation *anim = NULL;
        GdkPixbufAnimationIter *iter = NULL;
        bool animated = false;
        int iw = 0, ih = 0;
        bool ok = raw && decode_image_bytes(raw, raw_len, apply_exif, &surf, &anim, &iter, &animated, &iw, &ih);
        free(raw);

        g_mutex_lock(&app->img_lock);
        app->img_cache[idx].surf = surf;
        app->img_cache[idx].anim = anim;
        app->img_cache[idx].iter = iter;
        app->img_cache[idx].animated = animated;
        app->img_cache[idx].w = iw;
        app->img_cache[idx].h = ih;
        app->img_cache[idx].state = ok ? 1 : -1;
        if (ok && surf) {
            *out_surf = cairo_surface_reference(surf);
            *out_w = iw;
            *out_h = ih;
        }
        host_schedule_img_anim_timer_locked(app);
        g_mutex_unlock(&app->img_lock);
        return ok ? 1 : -1;
    }

    ImgLoadTask *task = calloc(1, sizeof(ImgLoadTask));
    if (!task) {
        app->img_cache[idx].state = -1;
        g_mutex_unlock(&app->img_lock);
        return -1;
    }
    task->app = app;
    task->key = strdup(raw_img);
    task->apply_exif = apply_exif;
    snprintf(task->exe_dir, sizeof(task->exe_dir), "%s", app->cfg.exe_dir);
    if (pthread_create(&app->img_cache[idx].thread, NULL, img_loader_worker, task) == 0) {
        app->img_cache[idx].thread_started = true;
    } else {
        app->img_cache[idx].state = -1;
        free(task->key);
        free(task);
    }
    g_mutex_unlock(&app->img_lock);
    return 0;
}

static void lp_cairo_subtree_bounds_rec(const LpLayoutNode *n, double ox, double oy,
                                        double *min_x, double *min_y, double *max_x, double *max_y, int depth) {
    if (!n || !n->laid_out || n->style.display == LP_DISP_NONE || depth > 32) return;
    double x0 = ox, y0 = oy, x1 = ox + (double)n->width, y1 = oy + (double)n->height;
    for (uint8_t i = 0; i < n->style.shadow_count; i++) {
        const LpCssShadow *sh = &n->style.shadows[i];
        if (sh->inset || !(sh->color >> 24)) continue;
        double pad = (double)sh->blur * 2.0 + fabs((double)sh->spread) + 4.0;
        double sx0 = ox + (double)sh->offset_x - pad;
        double sy0 = oy + (double)sh->offset_y - pad;
        double sx1 = ox + (double)n->width + (double)sh->offset_x + pad;
        double sy1 = oy + (double)n->height + (double)sh->offset_y + pad;
        if (sx0 < x0) x0 = sx0;
        if (sy0 < y0) y0 = sy0;
        if (sx1 > x1) x1 = sx1;
        if (sy1 > y1) y1 = sy1;
    }
    double oout = fmax((double)lp_outline_outset(&n->style), (double)lp_text_shadow_outset(&n->style));
    double biout = (double)lp_border_image_outset(&n->style);
    if (biout > oout) oout = biout;
    if (oout > 0.0) {
        if (ox - oout < x0) x0 = ox - oout;
        if (oy - oout < y0) y0 = oy - oout;
        if (ox + (double)n->width + oout > x1) x1 = ox + (double)n->width + oout;
        if (oy + (double)n->height + oout > y1) y1 = oy + (double)n->height + oout;
    }
    if (x0 < *min_x) *min_x = x0;
    if (y0 < *min_y) *min_y = y0;
    if (x1 > *max_x) *max_x = x1;
    if (y1 > *max_y) *max_y = y1;
    if (n->paint_facts.clip_x && n->paint_facts.clip_y) return;
    for (size_t i = 0; i < n->host_child_count; i++) {
        const LpLayoutNode *c = n->host_children[i];
        if (!c) continue;
        double cx = ox + (double)c->x - (double)n->scroll_offset_x;
        double cy = oy + (double)c->y - (double)n->scroll_offset_y;
        lp_cairo_subtree_bounds_rec(c, cx, cy, min_x, min_y, max_x, max_y, depth + 1);
    }
}

static cairo_surface_t *lp_cairo_capture_backdrop(cairo_t *cr, const LpFilterList *bf,
                                                  float w, float h,
                                                  int32_t *out_px0, int32_t *out_py0,
                                                  double *out_dsx, double *out_dsy) {
    if (!bf || bf->count == 0 || w <= 0.0f || h <= 0.0f) return NULL;
    cairo_surface_t *target = cairo_get_group_target(cr);
    if (!target || cairo_surface_status(target) != CAIRO_STATUS_SUCCESS) return NULL;
    double dsx = 1.0, dsy = 1.0;
    cairo_surface_get_device_scale(target, &dsx, &dsy);
    if (dsx <= 0.0) dsx = 1.0;
    if (dsy <= 0.0) dsy = 1.0;
    cairo_matrix_t m;
    cairo_get_matrix(cr, &m);
    double scale = fmax(hypot(m.xx * dsx, m.yx * dsy), hypot(m.xy * dsx, m.yy * dsy));
    if (!isfinite(scale) || scale <= 0.0) scale = 1.0;

    double corners[4][2] = {{0.0, 0.0}, {(double)w, 0.0}, {(double)w, (double)h}, {0.0, (double)h}};
    double min_x = 1e30, min_y = 1e30, max_x = -1e30, max_y = -1e30;
    for (int i = 0; i < 4; i++) {
        double ux = corners[i][0], uy = corners[i][1];
        cairo_user_to_device(cr, &ux, &uy);
        double px = ux * dsx, py = uy * dsy;
        if (px < min_x) min_x = px;
        if (py < min_y) min_y = py;
        if (px > max_x) max_x = px;
        if (py > max_y) max_y = py;
    }

    LpFilterOutset outset = lp_filter_compute_outset(bf, scale);
    int32_t px0 = (int32_t)floor(min_x) - outset.left;
    int32_t py0 = (int32_t)floor(min_y) - outset.top;
    int32_t px1 = (int32_t)ceil(max_x) + outset.right;
    int32_t py1 = (int32_t)ceil(max_y) + outset.bottom;

    bool is_img = (cairo_surface_get_type(target) == CAIRO_SURFACE_TYPE_IMAGE &&
                   cairo_image_surface_get_format(target) == CAIRO_FORMAT_ARGB32);
    if (is_img) {
        int32_t sw = cairo_image_surface_get_width(target);
        int32_t sh = cairo_image_surface_get_height(target);
        if (px0 < 0) px0 = 0;
        if (py0 < 0) py0 = 0;
        if (px1 > sw) px1 = sw;
        if (py1 > sh) py1 = sh;
    }
    int32_t pw = px1 - px0, ph = py1 - py0;
    if (pw <= 0 || ph <= 0 || pw > 8192 || ph > 8192) return NULL;

    cairo_surface_t *bd = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pw, ph);
    if (cairo_surface_status(bd) != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy(bd);
        return NULL;
    }
    cairo_surface_flush(target);
    uint8_t *dst_data = cairo_image_surface_get_data(bd);
    int dst_stride = cairo_image_surface_get_stride(bd);
    if (is_img) {
        const uint8_t *src_data = cairo_image_surface_get_data(target);
        int src_stride = cairo_image_surface_get_stride(target);
        for (int32_t y = 0; y < ph; y++) {
            memcpy(dst_data + (size_t)y * (size_t)dst_stride,
                   src_data + (size_t)(py0 + y) * (size_t)src_stride + (size_t)px0 * 4u,
                   (size_t)pw * 4u);
        }
    } else {
        cairo_t *bcr = cairo_create(bd);
        cairo_scale(bcr, dsx, dsy);
        cairo_set_source_surface(bcr, target, -(double)px0 / dsx, -(double)py0 / dsy);
        cairo_set_operator(bcr, CAIRO_OPERATOR_SOURCE);
        cairo_paint(bcr);
        cairo_destroy(bcr);
        cairo_surface_flush(bd);
    }

    if (!lp_filter_apply_buffer(bf, dst_data, (uint32_t)pw, (uint32_t)ph,
                                (uint32_t)dst_stride, LP_FILTER_FMT_BGRA8_PREMUL, scale, true)) {
        cairo_surface_destroy(bd);
        return NULL;
    }
    cairo_surface_mark_dirty(bd);
    *out_px0 = px0; *out_py0 = py0;
    *out_dsx = dsx; *out_dsy = dsy;
    return bd;
}

static bool lp_cairo_apply_clip_path(cairo_t *cr, const LpLayoutNode *n,
                                     const LpComputedStyle *cs, float box_h,
                                     const float radii[4]) {
    if (!cs || !cs->clip_path.active) return true;
    LpClipMetrics cm;
    lp_layout_clip_metrics(n, box_h, radii, &cm);
    LpClipCmdList list;
    if (!lp_clip_path_build_commands(&cs->clip_path, &cm, 0.0, 0.0, &list)) return false;
    if (list.count == 0) {
        lp_clip_path_cmd_list_free(&list);
        return false;
    }
    cairo_new_path(cr);
    cairo_set_fill_rule(cr, list.fill_rule == LP_CLIP_FILL_EVENODD
                                ? CAIRO_FILL_RULE_EVEN_ODD
                                : CAIRO_FILL_RULE_WINDING);
    for (size_t i = 0; i < list.count; i++) {
        const LpClipCmd *c = &list.cmds[i];
        switch (c->kind) {
            case LP_CLIP_CMD_MOVE_TO:
                cairo_move_to(cr, c->x, c->y);
                break;
            case LP_CLIP_CMD_LINE_TO:
                cairo_line_to(cr, c->x, c->y);
                break;
            case LP_CLIP_CMD_CUBIC_TO:
                cairo_curve_to(cr, c->x1, c->y1, c->x2, c->y2, c->x, c->y);
                break;
            case LP_CLIP_CMD_CLOSE:
                cairo_close_path(cr);
                break;
        }
    }
    cairo_clip(cr);
    cairo_set_fill_rule(cr, CAIRO_FILL_RULE_WINDING);
    lp_clip_path_cmd_list_free(&list);
    return true;
}

static void lp_cairo_build_node_local_mat4(const LpLayoutNode *n, LpMat4 *out) {
    lp_mat4_identity(out);
    const LpComputedStyle *cs = &n->style;
    bool has_tf = (n->visual.mask & LP_CSS_TRANSITION_TRANSFORM) || cs->transform.count > 0;
    if (!has_tf) return;
    float rx = 0.0f, ry = 0.0f, rw = n->width, rh = n->height;
    lp_layout_transform_ref_box(n, &rx, &ry, &rw, &rh);
    float ox = lp_len_resolve(cs->transform_origin_x, rw);
    float oy = lp_len_resolve(cs->transform_origin_y, rh);
    if (isnan(ox)) ox = rw * 0.5f;
    if (isnan(oy)) oy = rh * 0.5f;
    float cx = rx + ox;
    float cy = ry + oy;
    if (n->visual.mask & LP_CSS_TRANSITION_TRANSFORM) {
        lp_mat4_from_trs_2d(n->visual.tx, n->visual.ty, n->visual.sx, n->visual.sy, n->visual.deg,
                            cx, cy, out);
    } else {
        lp_transform_build_mat4(&cs->transform, cx, cy, cs->transform_origin_z,
                                rw, rh, out);
    }
}

static void lp_cairo_build_node_total_mat4(const LpLayoutNode *n, const LpMat4 *parent_3d, LpMat4 *out) {
    float sdx = 0.0f, sdy = 0.0f;
    lp_styled_doc_sticky_offset(n, &sdx, &sdy);
    LpMat4 pos_m, local_m;
    lp_mat4_translate((double)(n->x + sdx), (double)(n->y + sdy), 0.0, &pos_m);
    lp_cairo_build_node_local_mat4(n, &local_m);
    lp_mat4_mul(&pos_m, &local_m, out);
    if (parent_3d && !lp_mat4_is_identity(parent_3d)) {
        lp_mat4_mul(parent_3d, out, out);
    }
}

typedef struct {
    const LpLayoutNode *child;
    double              z;
    size_t              order;
} Lp3dChildOrder;

static int lp_3d_child_cmp(const void *a, const void *b) {
    const Lp3dChildOrder *ca = (const Lp3dChildOrder *)a;
    const Lp3dChildOrder *cb = (const Lp3dChildOrder *)b;
    if (ca->z < cb->z - 1e-5) return -1;
    if (ca->z > cb->z + 1e-5) return 1;
    return (ca->order < cb->order) ? -1 : (ca->order > cb->order ? 1 : 0);
}

static void lp_cairo_apply_node_mask(HostApp *app, const LpLayoutNode *n,
                                     double box_x, double box_y, double box_h, double scale,
                                     cairo_surface_t *surf) {
    if (!n || !n->style.mask.active || !surf) return;
    const LpComputedStyle *cs = &n->style;
    LpMaskMetrics mm;
    memset(&mm, 0, sizeof(mm));
    mm.box_x = box_x;
    mm.box_y = box_y;
    mm.box_w = (double)n->width;
    mm.box_h = box_h;
    double bt = (cs->border_top_style != LP_BORDER_NONE) ? (double)cs->border_top : 0.0;
    double br = (cs->border_right_style != LP_BORDER_NONE) ? (double)cs->border_right : 0.0;
    double bb = (cs->border_bottom_style != LP_BORDER_NONE) ? (double)cs->border_bottom : 0.0;
    double bl = (cs->border_left_style != LP_BORDER_NONE) ? (double)cs->border_left : 0.0;
    mm.border_top = bt;
    mm.border_right = br;
    mm.border_bottom = bb;
    mm.border_left = bl;
    mm.padding_top = fmax(0.0, (double)n->pad_top - bt);
    mm.padding_right = fmax(0.0, (double)n->pad_right - br);
    mm.padding_bottom = fmax(0.0, (double)n->pad_bottom - bb);
    mm.padding_left = fmax(0.0, (double)n->pad_left - bl);
    for (int i = 0; i < 4; i++) mm.radii[i] = (double)n->paint_facts.radii[i];
    mm.scale = scale;
    mm.image_pixelated = (cs->image_rendering == LP_IR_PIXELATED || cs->image_rendering == LP_IR_CRISP_EDGES);

    LpMaskExternalImage ext[LP_MASK_MAX_LAYERS];
    cairo_surface_t *ext_surfs[LP_MASK_MAX_LAYERS];
    size_t ext_cnt = 0;
    memset(ext, 0, sizeof(ext));
    memset(ext_surfs, 0, sizeof(ext_surfs));
    bool apply_exif = (cs->image_orientation != LP_IO_NONE);
    for (uint8_t i = 0; i < cs->mask.image_count && i < LP_MASK_MAX_LAYERS; i++) {
        if (cs->mask.images[i].kind == LP_MASK_IMG_URL && cs->mask.images[i].url &&
            cs->mask.images[i].url[0] != '#' && app) {
            cairo_surface_t *isurf = NULL;
            int iw = 0, ih = 0;
            if (host_img_acquire_ex(app, cs->mask.images[i].url, apply_exif, app->cfg.headless, &isurf, &iw, &ih) == 1 &&
                isurf && cairo_surface_get_type(isurf) == CAIRO_SURFACE_TYPE_IMAGE &&
                cairo_image_surface_get_format(isurf) == CAIRO_FORMAT_ARGB32 && iw > 0 && ih > 0) {
                cairo_surface_flush(isurf);
                ext_surfs[ext_cnt] = isurf;
                ext[ext_cnt].layer_index = i;
                ext[ext_cnt].pixels = cairo_image_surface_get_data(isurf);
                ext[ext_cnt].width = (uint32_t)iw;
                ext[ext_cnt].height = (uint32_t)ih;
                ext[ext_cnt].stride = (uint32_t)cairo_image_surface_get_stride(isurf);
                ext[ext_cnt].format = LP_FILTER_FMT_BGRA8_PREMUL;
                ext_cnt++;
            } else if (isurf) {
                cairo_surface_destroy(isurf);
            }
        }
    }

    cairo_surface_flush(surf);
    lp_mask_apply_buffer(&cs->mask, &mm, ext, ext_cnt,
                         cairo_image_surface_get_data(surf),
                         (uint32_t)cairo_image_surface_get_width(surf),
                         (uint32_t)cairo_image_surface_get_height(surf),
                         (uint32_t)cairo_image_surface_get_stride(surf),
                         LP_FILTER_FMT_BGRA8_PREMUL);
    cairo_surface_mark_dirty(surf);
    for (size_t i = 0; i < ext_cnt; i++) {
        if (ext_surfs[i]) cairo_surface_destroy(ext_surfs[i]);
    }
}

static cairo_operator_t lp_cairo_blend_operator(LpBlendMode mode) {
    switch (mode) {
        case LP_BLEND_MULTIPLY:     return CAIRO_OPERATOR_MULTIPLY;
        case LP_BLEND_SCREEN:       return CAIRO_OPERATOR_SCREEN;
        case LP_BLEND_OVERLAY:      return CAIRO_OPERATOR_OVERLAY;
        case LP_BLEND_DARKEN:       return CAIRO_OPERATOR_DARKEN;
        case LP_BLEND_LIGHTEN:      return CAIRO_OPERATOR_LIGHTEN;
        case LP_BLEND_COLOR_DODGE:  return CAIRO_OPERATOR_COLOR_DODGE;
        case LP_BLEND_COLOR_BURN:   return CAIRO_OPERATOR_COLOR_BURN;
        case LP_BLEND_HARD_LIGHT:   return CAIRO_OPERATOR_HARD_LIGHT;
        case LP_BLEND_SOFT_LIGHT:   return CAIRO_OPERATOR_SOFT_LIGHT;
        case LP_BLEND_DIFFERENCE:   return CAIRO_OPERATOR_DIFFERENCE;
        case LP_BLEND_EXCLUSION:    return CAIRO_OPERATOR_EXCLUSION;
        case LP_BLEND_HUE:          return CAIRO_OPERATOR_HSL_HUE;
        case LP_BLEND_SATURATION:   return CAIRO_OPERATOR_HSL_SATURATION;
        case LP_BLEND_COLOR:        return CAIRO_OPERATOR_HSL_COLOR;
        case LP_BLEND_LUMINOSITY:   return CAIRO_OPERATOR_HSL_LUMINOSITY;
        case LP_BLEND_PLUS_LIGHTER: return CAIRO_OPERATOR_ADD;
        case LP_BLEND_PLUS_DARKER:  return CAIRO_OPERATOR_DARKEN; /* image-surface path uses exact CPU blend */
        default:                    return CAIRO_OPERATOR_OVER;
    }
}

static void lp_cairo_paint_text_mask_rec(HostApp *app, cairo_t *cr, const LpLayoutNode *n, int depth) {
    if (!n || !n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE || depth > 16) return;
    const LpComputedStyle *cs = &n->style;
    float w = n->width;
    float box_h = (n->kind == LP_LN_INPUT && n->error_height > 0.0f)
        ? fmaxf(0.0f, n->height - n->error_height) : n->height;
    float cw = fmaxf(0.0f, w - n->pad_left - n->pad_right);
    float ch = fmaxf(0.0f, box_h - n->pad_top - n->pad_bottom);

    if (lp_layout_used_visible(n)) {
        LpComputedStyle mask_cs = *cs;
        mask_cs.text_shadow_count = 0;
        mask_cs.color = 0xFFFFFFFFu;
        mask_cs.text_decoration_color = 0xFFFFFFFFu;
        mask_cs.decorations_color_in_effect = 0xFFFFFFFFu;
        if (n->kind == LP_LN_TEXT && n->display_text && *n->display_text) {
            paint_pango_text_ex(app, cr, n->display_text, &mask_cs, 0xFFFFFFFFu,
                                n->pad_left, n->pad_top, cw, ch,
                                n->paint_facts.text_wrap_width,
                                n->paint_facts.effective_line_clamp, false);
        } else if (n->kind == LP_LN_BUTTON && n->display_text && *n->display_text && n->host_child_count == 0) {
            paint_pango_text_ex(app, cr, n->display_text, &mask_cs, 0xFFFFFFFFu,
                                n->pad_left, n->pad_top, cw, ch,
                                n->paint_facts.text_wrap_width,
                                n->paint_facts.effective_line_clamp, true);
        }
    }
    for (size_t i = 0; i < n->host_child_count; i++) {
        const LpLayoutNode *c = n->host_children[i];
        if (!c || !c->laid_out || lp_layout_used_display(c) == LP_DISP_NONE) continue;
        cairo_save(cr);
        cairo_translate(cr, c->x - n->scroll_offset_x, c->y - n->scroll_offset_y);
        lp_cairo_paint_text_mask_rec(app, cr, c, depth + 1);
        cairo_restore(cr);
    }
}

static void lp_cairo_paint_custom_background(HostApp *app, cairo_t *cr, const LpLayoutNode *n,
                                             const LpComputedStyle *cs, float w, float h,
                                             const float radii[4]) {
    if (!cs || w <= 0.0f || h <= 0.0f) return;
    bool has_bg_col = ((cs->background_color >> 24) & 0xFFu) > 0;
    if (!has_bg_col && cs->bg.image_count == 0) return;

    cairo_matrix_t matrix;
    cairo_get_matrix(cr, &matrix);
    double dsx = 1.0, dsy = 1.0;
    cairo_surface_get_device_scale(cairo_get_group_target(cr), &dsx, &dsy);
    if (dsx <= 0.0) dsx = 1.0;
    if (dsy <= 0.0) dsy = 1.0;
    double scale = fmax(hypot(matrix.xx * dsx, matrix.yx * dsy),
                        hypot(matrix.xy * dsx, matrix.yy * dsy));
    if (!isfinite(scale) || scale < 1.0) scale = 1.0;
    if (scale > 8.0) scale = 8.0;
    double max_dim = fmax((double)w * scale, (double)h * scale);
    if (max_dim > 4096.0) scale *= 4096.0 / max_dim;

    int32_t pw = (int32_t)ceil((double)w * scale);
    int32_t ph = (int32_t)ceil((double)h * scale);
    if (pw <= 0 || ph <= 0 || pw > 8192 || ph > 8192) return;

    cairo_surface_t *bg_surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pw, ph);
    if (cairo_surface_status(bg_surf) != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy(bg_surf);
        return;
    }

    LpMaskMetrics mm;
    memset(&mm, 0, sizeof(mm));
    mm.box_x = 0.0;
    mm.box_y = 0.0;
    mm.box_w = (double)w;
    mm.box_h = (double)h;
    double bt = (cs->border_top_style != LP_BORDER_NONE) ? (double)cs->border_top : 0.0;
    double br = (cs->border_right_style != LP_BORDER_NONE) ? (double)cs->border_right : 0.0;
    double bb = (cs->border_bottom_style != LP_BORDER_NONE) ? (double)cs->border_bottom : 0.0;
    double bl = (cs->border_left_style != LP_BORDER_NONE) ? (double)cs->border_left : 0.0;
    mm.border_top = bt;
    mm.border_right = br;
    mm.border_bottom = bb;
    mm.border_left = bl;
    if (n) {
        mm.padding_top = fmax(0.0, (double)n->pad_top - bt);
        mm.padding_right = fmax(0.0, (double)n->pad_right - br);
        mm.padding_bottom = fmax(0.0, (double)n->pad_bottom - bb);
        mm.padding_left = fmax(0.0, (double)n->pad_left - bl);
        mm.scroll_x = (double)n->scroll_offset_x;
        mm.scroll_y = (double)n->scroll_offset_y;
        mm.scroll_w = (double)n->scroll_width;
        mm.scroll_h = (double)n->scroll_height;
        lp_layout_node_viewport_origin(n, &mm.viewport_x, &mm.viewport_y, &mm.viewport_w, &mm.viewport_h);
    }
    for (int i = 0; i < 4; i++) mm.radii[i] = (double)radii[i];
    mm.scale = scale;
    mm.image_pixelated = (cs->image_rendering == LP_IR_PIXELATED || cs->image_rendering == LP_IR_CRISP_EDGES);

    LpMaskExternalImage ext[LP_BG_MAX_LAYERS];
    cairo_surface_t *ext_surfs[LP_BG_MAX_LAYERS];
    size_t ext_cnt = 0;
    memset(ext, 0, sizeof(ext));
    memset(ext_surfs, 0, sizeof(ext_surfs));
    bool apply_exif = (cs->image_orientation != LP_IO_NONE);
    for (uint8_t i = 0; i < cs->bg.image_count && i < LP_BG_MAX_LAYERS; i++) {
        if (cs->bg.images[i].kind == LP_MASK_IMG_URL && cs->bg.images[i].url && app) {
            cairo_surface_t *isurf = NULL;
            int iw = 0, ih = 0;
            if (host_img_acquire_ex(app, cs->bg.images[i].url, apply_exif, app->cfg.headless, &isurf, &iw, &ih) == 1 &&
                isurf && cairo_surface_get_type(isurf) == CAIRO_SURFACE_TYPE_IMAGE &&
                cairo_image_surface_get_format(isurf) == CAIRO_FORMAT_ARGB32 && iw > 0 && ih > 0) {
                cairo_surface_flush(isurf);
                ext_surfs[ext_cnt] = isurf;
                ext[ext_cnt].layer_index = i;
                ext[ext_cnt].pixels = cairo_image_surface_get_data(isurf);
                ext[ext_cnt].width = (uint32_t)iw;
                ext[ext_cnt].height = (uint32_t)ih;
                ext[ext_cnt].stride = (uint32_t)cairo_image_surface_get_stride(isurf);
                ext[ext_cnt].format = LP_FILTER_FMT_BGRA8_PREMUL;
                ext_cnt++;
            } else if (isurf) {
                cairo_surface_destroy(isurf);
            }
        }
    }

    cairo_surface_flush(bg_surf);
    bool ok = lp_background_render_buffer(&cs->bg, cs->background_color, &mm, ext, ext_cnt,
                                          cairo_image_surface_get_data(bg_surf),
                                          (uint32_t)pw, (uint32_t)ph,
                                          (uint32_t)cairo_image_surface_get_stride(bg_surf),
                                          LP_FILTER_FMT_BGRA8_PREMUL);
    for (size_t i = 0; i < ext_cnt; i++) {
        if (ext_surfs[i]) cairo_surface_destroy(ext_surfs[i]);
    }
    if (ok && lp_bg_is_clip_text(&cs->bg) && n) {
        cairo_surface_t *text_surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pw, ph);
        if (cairo_surface_status(text_surf) == CAIRO_STATUS_SUCCESS) {
            cairo_t *tcr = cairo_create(text_surf);
            cairo_scale(tcr, scale, scale);
            lp_cairo_paint_text_mask_rec(app, tcr, n, 0);
            cairo_destroy(tcr);
            cairo_surface_flush(text_surf);
            lp_bg_apply_text_clip_mask(cairo_image_surface_get_data(bg_surf),
                                       cairo_image_surface_get_data(text_surf),
                                       (uint32_t)pw, (uint32_t)ph,
                                       (uint32_t)cairo_image_surface_get_stride(bg_surf),
                                       (uint32_t)cairo_image_surface_get_stride(text_surf));
        }
        cairo_surface_destroy(text_surf);
    }
    if (ok) {
        cairo_surface_mark_dirty(bg_surf);
        cairo_save(cr);
        cairo_scale(cr, 1.0 / scale, 1.0 / scale);
        cairo_set_source_surface(cr, bg_surf, 0.0, 0.0);
        cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_NEAREST);
        cairo_paint(cr);
        cairo_restore(cr);
    }
    cairo_surface_destroy(bg_surf);
}

static bool lp_cairo_paint_border_image(HostApp *app, cairo_t *cr, const LpComputedStyle *cs, float w, float h) {
    if (!cs || !lp_border_image_is_active(&cs->border_image)) return false;
    if (w < 0.0f || h < 0.0f) return false;

    double bt = (cs->border_top_style != LP_BORDER_NONE && cs->border_top_style != LP_BORDER_HIDDEN) ? (double)cs->border_top : 0.0;
    double br = (cs->border_right_style != LP_BORDER_NONE && cs->border_right_style != LP_BORDER_HIDDEN) ? (double)cs->border_right : 0.0;
    double bb = (cs->border_bottom_style != LP_BORDER_NONE && cs->border_bottom_style != LP_BORDER_HIDDEN) ? (double)cs->border_bottom : 0.0;
    double bl = (cs->border_left_style != LP_BORDER_NONE && cs->border_left_style != LP_BORDER_HIDDEN) ? (double)cs->border_left : 0.0;

    double out[4];
    lp_border_image_resolved_outsets(&cs->border_image, bt, br, bb, bl, out);
    double area_w = (double)w + out[3] + out[1];
    double area_h = (double)h + out[0] + out[2];
    if (area_w <= 0.0 || area_h <= 0.0) return true;

    LpMaskExternalImage ext;
    memset(&ext, 0, sizeof(ext));
    cairo_surface_t *isurf = NULL;
    bool has_ext = false;
    if (cs->border_image.source.kind == LP_MASK_IMG_URL) {
        if (!cs->border_image.source.url || !app) return false;
        int iw = 0, ih = 0;
        bool apply_exif = (cs->image_orientation != LP_IO_NONE);
        if (host_img_acquire_ex(app, cs->border_image.source.url, apply_exif, app->cfg.headless, &isurf, &iw, &ih) == 1 &&
            isurf && cairo_surface_get_type(isurf) == CAIRO_SURFACE_TYPE_IMAGE &&
            cairo_image_surface_get_format(isurf) == CAIRO_FORMAT_ARGB32 && iw > 0 && ih > 0) {
            cairo_surface_flush(isurf);
            ext.layer_index = 0;
            ext.pixels = cairo_image_surface_get_data(isurf);
            ext.width = (uint32_t)iw;
            ext.height = (uint32_t)ih;
            ext.stride = (uint32_t)cairo_image_surface_get_stride(isurf);
            ext.format = LP_FILTER_FMT_BGRA8_PREMUL;
            has_ext = true;
        } else {
            if (isurf) cairo_surface_destroy(isurf);
            return false; /* Unloaded URL: fall back to standard CSS border */
        }
    }

    cairo_surface_t *target = cairo_get_group_target(cr);
    double dsx = 1.0, dsy = 1.0;
    if (target) cairo_surface_get_device_scale(target, &dsx, &dsy);
    if (dsx <= 0.0) dsx = 1.0;
    if (dsy <= 0.0) dsy = 1.0;
    cairo_matrix_t m;
    cairo_get_matrix(cr, &m);
    double scale = fmax(hypot(m.xx * dsx, m.yx * dsy), hypot(m.xy * dsx, m.yy * dsy));
    if (!isfinite(scale) || scale < 1.0) scale = 1.0;
    if (scale > 4.0) scale = 4.0;
    double max_dim = fmax(area_w * scale, area_h * scale);
    if (max_dim > 4096.0) scale *= 4096.0 / max_dim;
    int32_t pw = (int32_t)ceil(area_w * scale);
    int32_t ph = (int32_t)ceil(area_h * scale);
    if (pw <= 0 || ph <= 0 || pw > 8192 || ph > 8192) {
        if (isurf) cairo_surface_destroy(isurf);
        return false;
    }

    cairo_surface_t *bi_surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pw, ph);
    if (cairo_surface_status(bi_surf) != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy(bi_surf);
        if (isurf) cairo_surface_destroy(isurf);
        return false;
    }

    LpMaskMetrics mm;
    memset(&mm, 0, sizeof(mm));
    mm.box_x = out[3];
    mm.box_y = out[0];
    mm.box_w = (double)w;
    mm.box_h = (double)h;
    mm.border_top = bt;
    mm.border_right = br;
    mm.border_bottom = bb;
    mm.border_left = bl;
    mm.scale = scale;
    mm.image_pixelated = (cs->image_rendering == LP_IR_PIXELATED || cs->image_rendering == LP_IR_CRISP_EDGES);

    cairo_surface_flush(bi_surf);
    bool ok = lp_border_image_render_buffer(&cs->border_image, &mm, has_ext ? &ext : NULL,
                                            cairo_image_surface_get_data(bi_surf),
                                            (uint32_t)pw, (uint32_t)ph,
                                            (uint32_t)cairo_image_surface_get_stride(bi_surf),
                                            LP_FILTER_FMT_BGRA8_PREMUL);
    if (isurf) cairo_surface_destroy(isurf);
    if (ok) {
        cairo_surface_mark_dirty(bi_surf);
        cairo_save(cr);
        cairo_translate(cr, -out[3], -out[0]);
        cairo_scale(cr, 1.0 / scale, 1.0 / scale);
        cairo_set_source_surface(cr, bi_surf, 0.0, 0.0);
        cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_NEAREST);
        cairo_paint(cr);
        cairo_restore(cr);
    }
    cairo_surface_destroy(bi_surf);
    return ok;
}

static bool lp_cairo_composite_plus_darker_image(cairo_t *cr, cairo_surface_t *src_surf,
                                                 int32_t dst_x0, int32_t dst_y0, float opacity) {
    cairo_surface_t *target = cairo_get_group_target(cr);
    if (!target || cairo_surface_get_type(target) != CAIRO_SURFACE_TYPE_IMAGE ||
        cairo_image_surface_get_format(target) != CAIRO_FORMAT_ARGB32) {
        return false;
    }
    if (!src_surf || cairo_surface_get_type(src_surf) != CAIRO_SURFACE_TYPE_IMAGE ||
        cairo_image_surface_get_format(src_surf) != CAIRO_FORMAT_ARGB32) {
        return false;
    }
    cairo_surface_flush(target);
    cairo_surface_flush(src_surf);
    int tw = cairo_image_surface_get_width(target);
    int th = cairo_image_surface_get_height(target);
    int tstride = cairo_image_surface_get_stride(target);
    int sw = cairo_image_surface_get_width(src_surf);
    int sh = cairo_image_surface_get_height(src_surf);
    int sstride = cairo_image_surface_get_stride(src_surf);
    uint8_t *tdata = cairo_image_surface_get_data(target);
    uint8_t *sdata = cairo_image_surface_get_data(src_surf);
    if (opacity < 0.999f) {
        uint32_t a = (uint32_t)lroundf(fmaxf(0.0f, fminf(1.0f, opacity)) * 255.0f);
        for (int y = 0; y < sh; y++) {
            uint8_t *row = sdata + (size_t)y * (size_t)sstride;
            for (int x = 0; x < sw * 4; x++) {
                row[x] = (uint8_t)((row[x] * a + 127u) / 255u);
            }
        }
    }
    int x0 = dst_x0 < 0 ? 0 : dst_x0;
    int y0 = dst_y0 < 0 ? 0 : dst_y0;
    int x1 = dst_x0 + sw; if (x1 > tw) x1 = tw;
    int y1 = dst_y0 + sh; if (y1 > th) y1 = th;
    if (x1 > x0 && y1 > y0) {
        int sx0 = x0 - dst_x0;
        int sy0 = y0 - dst_y0;
        lp_blend_composite_buffer(LP_BLEND_PLUS_DARKER,
                                  sdata + (size_t)sy0 * (size_t)sstride + (size_t)sx0 * 4u,
                                  tdata + (size_t)y0 * (size_t)tstride + (size_t)x0 * 4u,
                                  (uint32_t)(x1 - x0), (uint32_t)(y1 - y0),
                                  (uint32_t)sstride, (uint32_t)tstride,
                                  LP_FILTER_FMT_BGRA8_PREMUL);
        cairo_surface_mark_dirty(target);
    }
    return true;
}

static void paint_node_rec_3d(HostApp *app, cairo_t *cr, const LpLayoutNode *n,
                              const LpMat4 *parent_3d, bool paint_children, bool local_flat_pass) {
    if (!n || !n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE) return;

    const LpComputedStyle *cs = &n->style;
    float opacity = (n->visual.mask & LP_CSS_TRANSITION_OPACITY) ? n->visual.opacity : cs->opacity;
    if (opacity <= 0.002f) return;
    /* visibility: hidden paints nothing of its own but descendants may be visible again */
    bool self_visible = lp_layout_used_visible(n);
    float w = n->width;
    float h = n->height;
    float box_h = (n->kind == LP_LN_INPUT && n->error_height > 0.0f) ? fmaxf(0.0f, h - n->error_height) : h;

    if (!local_flat_pass) {
        LpMat4 total_m;
        lp_cairo_build_node_total_mat4(n, parent_3d, &total_m);
        if (!lp_mat4_finite(&total_m)) return;

        bool clip_x = lp_layout_used_overflow_x(n) != LP_OVERFLOW_VISIBLE;
        bool clip_y = lp_layout_used_overflow_y(n) != LP_OVERFLOW_VISIBLE;
        const char *nv_t = host_plugin_type(app, n->id);
        RegisteredNativeView nv_r = {0};
        bool nv_m = nv_t && lookup_native_view_entry(nv_t, &nv_r);

        bool eff_preserve_3d = paint_children && cs->preserve_3d && opacity >= 0.999f &&
                               cs->filter.count == 0 && cs->backdrop_filter.count == 0 &&
                               !cs->mask.active && !cs->clip_path.active && !cs->isolation_isolate &&
                               (lp_style_effective_contain(cs) & (LP_CONTAIN_LAYOUT | LP_CONTAIN_PAINT)) == 0 &&
                               cs->mix_blend_mode == LP_BLEND_NORMAL &&
                               !(clip_x || clip_y) && !nv_m && n->host_child_count > 0;
        if (eff_preserve_3d) {
            LpMat4 child_3d = total_m;
            if (cs->has_perspective) {
                float pox = lp_len_resolve(cs->perspective_origin_x, w);
                float poy = lp_len_resolve(cs->perspective_origin_y, h);
                if (isnan(pox)) pox = w * 0.5f;
                if (isnan(poy)) poy = h * 0.5f;
                LpMat4 pm;
                lp_mat4_perspective_origin((double)cs->perspective, (double)pox, (double)poy, &pm);
                lp_mat4_mul(&child_3d, &pm, &child_3d);
            }
            if (n->scroll_offset_x != 0.0f || n->scroll_offset_y != 0.0f) {
                LpMat4 sc;
                lp_mat4_translate(-(double)n->scroll_offset_x, -(double)n->scroll_offset_y, 0.0, &sc);
                lp_mat4_mul(&child_3d, &sc, &child_3d);
            }
            double z_self = lp_mat4_project_z(&total_m, (double)w * 0.5, (double)box_h * 0.5);
            Lp3dChildOrder *ord = (Lp3dChildOrder *)malloc(n->host_child_count * sizeof(Lp3dChildOrder));
            if (ord) {
                for (size_t i = 0; i < n->host_child_count; i++) {
                    const LpLayoutNode *c = n->host_children[i];
                    LpMat4 cm;
                    lp_cairo_build_node_total_mat4(c, &child_3d, &cm);
                    ord[i].child = c;
                    ord[i].z = lp_mat4_project_z(&cm, (double)c->width * 0.5, (double)c->height * 0.5);
                    ord[i].order = i;
                }
                qsort(ord, n->host_child_count, sizeof(Lp3dChildOrder), lp_3d_child_cmp);
                size_t split = 0;
                while (split < n->host_child_count && ord[split].z < z_self - 1e-4) split++;
                for (size_t i = 0; i < split; i++) {
                    paint_node_rec_3d(app, cr, ord[i].child, &child_3d, true, false);
                }
                paint_node_rec_3d(app, cr, n, parent_3d, false, false);
                for (size_t i = split; i < n->host_child_count; i++) {
                    paint_node_rec_3d(app, cr, ord[i].child, &child_3d, true, false);
                }
                free(ord);
                return;
            }
        }

        if (cs->backface_hidden && lp_mat4_is_backface(&total_m)) return;

        double aff2d[6];
        bool vis = true;
        if (!lp_mat4_is_plane_affine(&total_m, aff2d, &vis)) {
            /* Projective 3D transform: render locally into offscreen surface, warp via shared C engine */
            cairo_surface_t *target = cairo_get_group_target(cr);
            if (!target || cairo_surface_status(target) != CAIRO_STATUS_SUCCESS) return;
            double dsx = 1.0, dsy = 1.0;
            cairo_surface_get_device_scale(target, &dsx, &dsy);
            if (dsx <= 0.0) dsx = 1.0;
            if (dsy <= 0.0) dsy = 1.0;
            cairo_matrix_t base_m;
            cairo_get_matrix(cr, &base_m);

            /* Build m_phys = S(dsx, dsy) * base_m * total_m */
            LpMat4 ctm_m;
            lp_mat4_identity(&ctm_m);
            ctm_m.m[0] = base_m.xx * dsx; ctm_m.m[1] = base_m.yx * dsy;
            ctm_m.m[4] = base_m.xy * dsx; ctm_m.m[5] = base_m.yy * dsy;
            ctm_m.m[12] = base_m.x0 * dsx; ctm_m.m[13] = base_m.y0 * dsy;
            LpMat4 m_phys;
            lp_mat4_mul(&ctm_m, &total_m, &m_phys);

            double ux0 = 0.0, uy0 = 0.0, ux1 = (double)w, uy1 = (double)box_h;
            if (paint_children) {
                lp_cairo_subtree_bounds_rec(n, 0.0, 0.0, &ux0, &uy0, &ux1, &uy1, 0);
            } else {
                for (uint8_t si = 0; si < cs->shadow_count; si++) {
                    const LpCssShadow *sh = &cs->shadows[si];
                    if (sh->inset) continue;
                    double pad = (double)sh->blur * 2.0 + fmax(0.0, (double)sh->spread) + 4.0;
                    if ((double)sh->offset_x - pad < ux0) ux0 = (double)sh->offset_x - pad;
                    if ((double)sh->offset_y - pad < uy0) uy0 = (double)sh->offset_y - pad;
                    if ((double)w + (double)sh->offset_x + pad > ux1) ux1 = (double)w + (double)sh->offset_x + pad;
                    if ((double)box_h + (double)sh->offset_y + pad > uy1) uy1 = (double)box_h + (double)sh->offset_y + pad;
                }
                double oout = fmax((double)lp_outline_outset(cs), (double)lp_text_shadow_outset(cs));
                double biout = (double)lp_border_image_outset(cs);
                if (biout > oout) oout = biout;
                if (oout > 0.0) {
                    if (-oout < ux0) ux0 = -oout;
                    if (-oout < uy0) uy0 = -oout;
                    if ((double)w + oout > ux1) ux1 = (double)w + oout;
                    if ((double)box_h + oout > uy1) uy1 = (double)box_h + oout;
                }
            }
            double base_scale = fmax(hypot(base_m.xx * dsx, base_m.yx * dsy),
                                     hypot(base_m.xy * dsx, base_m.yy * dsy));
            if (!isfinite(base_scale) || base_scale < 1.0) base_scale = 1.0;
            if (base_scale > 4.0) base_scale = 4.0;
            if (cs->filter.count > 0) {
                LpFilterOutset fo = lp_filter_compute_outset(&cs->filter, base_scale);
                ux0 -= (double)fo.left / base_scale;
                uy0 -= (double)fo.top / base_scale;
                ux1 += (double)fo.right / base_scale;
                uy1 += (double)fo.bottom / base_scale;
            }
            ux0 -= 1.0; uy0 -= 1.0; ux1 += 1.0; uy1 += 1.0;
            double lw = ux1 - ux0, lh = uy1 - uy0;
            if (lw <= 0.0 || lh <= 0.0) return;

            double src_scale = base_scale;
            double max_dim = fmax(lw * src_scale, lh * src_scale);
            if (max_dim > 4096.0) src_scale *= 4096.0 / max_dim;
            int32_t src_w = (int32_t)ceil(lw * src_scale);
            int32_t src_h = (int32_t)ceil(lh * src_scale);
            if (src_w <= 0 || src_h <= 0 || src_w > 8192 || src_h > 8192) return;

            int32_t clip_x0 = 0, clip_y0 = 0, clip_x1 = 0, clip_y1 = 0;
            if (cairo_surface_get_type(target) == CAIRO_SURFACE_TYPE_IMAGE) {
                clip_x1 = cairo_image_surface_get_width(target);
                clip_y1 = cairo_image_surface_get_height(target);
            }
            LpTransformBounds dst_b;
            if (!lp_transform3d_project_bounds(&m_phys, ux0, uy0, ux1, uy1,
                                               clip_x0, clip_y0, clip_x1, clip_y1, &dst_b)) {
                return;
            }

            cairo_surface_t *src_surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, src_w, src_h);
            if (cairo_surface_status(src_surf) != CAIRO_STATUS_SUCCESS) {
                cairo_surface_destroy(src_surf);
                return;
            }
            cairo_t *src_cr = cairo_create(src_surf);
            cairo_scale(src_cr, src_scale, src_scale);
            cairo_translate(src_cr, -ux0, -uy0);
            paint_node_rec_3d(app, src_cr, n, NULL, paint_children, true);
            cairo_destroy(src_cr);
            cairo_surface_flush(src_surf);

            if (cs->filter.count > 0) {
                lp_filter_apply_buffer(&cs->filter, cairo_image_surface_get_data(src_surf),
                                       (uint32_t)src_w, (uint32_t)src_h,
                                       (uint32_t)cairo_image_surface_get_stride(src_surf),
                                       LP_FILTER_FMT_BGRA8_PREMUL, src_scale, false);
                cairo_surface_mark_dirty(src_surf);
            }
            if (cs->mask.active) {
                lp_cairo_apply_node_mask(app, n, -ux0, -uy0, (double)box_h, src_scale, src_surf);
            }

            cairo_surface_t *warped = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, dst_b.width, dst_b.height);
            if (cairo_surface_status(warped) == CAIRO_STATUS_SUCCESS) {
                bool warped_ok = lp_transform3d_warp_buffer(
                    cairo_image_surface_get_data(src_surf),
                    (uint32_t)src_w, (uint32_t)src_h, (uint32_t)cairo_image_surface_get_stride(src_surf),
                    ux0, uy0, src_scale,
                    &m_phys,
                    cairo_image_surface_get_data(warped),
                    dst_b.x0, dst_b.y0, (uint32_t)dst_b.width, (uint32_t)dst_b.height,
                    (uint32_t)cairo_image_surface_get_stride(warped),
                    LP_TF3D_FMT_BGRA8_PREMUL);
                if (warped_ok) {
                    cairo_surface_mark_dirty(warped);
                    cairo_save(cr);
                    if (cs->mix_blend_mode == LP_BLEND_PLUS_DARKER &&
                        lp_cairo_composite_plus_darker_image(cr, warped, dst_b.x0, dst_b.y0, opacity)) {
                        /* composited directly onto target image surface */
                    } else {
                        cairo_identity_matrix(cr);
                        cairo_scale(cr, 1.0 / dsx, 1.0 / dsy);
                        cairo_set_source_surface(cr, warped, (double)dst_b.x0, (double)dst_b.y0);
                        if (cs->mix_blend_mode != LP_BLEND_NORMAL) {
                            cairo_set_operator(cr, lp_cairo_blend_operator(cs->mix_blend_mode));
                        }
                        if (opacity < 0.999f) cairo_paint_with_alpha(cr, opacity);
                        else cairo_paint(cr);
                    }
                    cairo_restore(cr);
                }
            }
            cairo_surface_destroy(warped);
            cairo_surface_destroy(src_surf);
            return;
        }

        if (!vis) return;
        cairo_save(cr);
        cairo_matrix_t cm = { aff2d[0], aff2d[1], aff2d[2], aff2d[3], aff2d[4], aff2d[5] };
        cairo_transform(cr, &cm);
    } else {
        cairo_save(cr);
    }

    /* Capture backdrop-filter BEFORE pushing any filter or opacity group surface. */
    cairo_surface_t *bd_surf = NULL;
    int32_t bd_px0 = 0, bd_py0 = 0;
    double bd_dsx = 1.0, bd_dsy = 1.0;
    if (!local_flat_pass && self_visible && cs->backdrop_filter.count > 0 && w > 0.0f && box_h > 0.0f) {
        bd_surf = lp_cairo_capture_backdrop(cr, &cs->backdrop_filter, w, box_h,
                                            &bd_px0, &bd_py0, &bd_dsx, &bd_dsy);
    }

    /* Offscreen surface for CSS `mask` (local element space so mask transforms with element),
     * CSS `filter`, or `mix-blend-mode: plus-darker` (exact W3C CPU composite). */
    cairo_t *orig_cr = cr;
    cairo_surface_t *filter_surf = NULL;
    cairo_t *filter_cr = NULL;
    bool local_mask_surf = false;
    double m_ux0 = 0.0, m_uy0 = 0.0;
    int32_t f_px0 = 0, f_py0 = 0;
    double f_dsx = 1.0, f_dsy = 1.0, f_scale = 1.0;
    if (!local_flat_pass && (cs->mask.active || cs->filter.count > 0 ||
                             cs->mix_blend_mode == LP_BLEND_PLUS_DARKER)) {
        cairo_surface_t *target = cairo_get_group_target(orig_cr);
        if (target && cairo_surface_status(target) == CAIRO_STATUS_SUCCESS) {
            cairo_surface_get_device_scale(target, &f_dsx, &f_dsy);
            if (f_dsx <= 0.0) f_dsx = 1.0;
            if (f_dsy <= 0.0) f_dsy = 1.0;
            cairo_matrix_t m;
            cairo_get_matrix(orig_cr, &m);
            f_scale = fmax(hypot(m.xx * f_dsx, m.yx * f_dsy), hypot(m.xy * f_dsx, m.yy * f_dsy));
            if (!isfinite(f_scale) || f_scale <= 0.0) f_scale = 1.0;
            double ux0 = 0.0, uy0 = 0.0, ux1 = (double)w, uy1 = (double)box_h;
            lp_cairo_subtree_bounds_rec(n, 0.0, 0.0, &ux0, &uy0, &ux1, &uy1, 0);
            if (cs->mask.active) {
                double m_scale = f_scale;
                if (m_scale < 1.0) m_scale = 1.0;
                if (m_scale > 8.0) m_scale = 8.0;
                if (cs->filter.count > 0) {
                    LpFilterOutset fo = lp_filter_compute_outset(&cs->filter, m_scale);
                    ux0 -= (double)fo.left / m_scale;
                    uy0 -= (double)fo.top / m_scale;
                    ux1 += (double)fo.right / m_scale;
                    uy1 += (double)fo.bottom / m_scale;
                }
                double pad = 2.0 / m_scale;
                ux0 -= pad; uy0 -= pad; ux1 += pad; uy1 += pad;
                double lw = ux1 - ux0, lh = uy1 - uy0;
                double max_dim = fmax(lw * m_scale, lh * m_scale);
                if (max_dim > 4096.0) m_scale *= 4096.0 / max_dim;
                int32_t mw = (int32_t)ceil(lw * m_scale);
                int32_t mh = (int32_t)ceil(lh * m_scale);
                if (mw > 0 && mh > 0 && mw <= 8192 && mh <= 8192) {
                    filter_surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, mw, mh);
                    if (cairo_surface_status(filter_surf) == CAIRO_STATUS_SUCCESS) {
                        filter_cr = cairo_create(filter_surf);
                        cairo_scale(filter_cr, m_scale, m_scale);
                        cairo_translate(filter_cr, -ux0, -uy0);
                        cr = filter_cr;
                        f_scale = m_scale;
                        m_ux0 = ux0; m_uy0 = uy0;
                        local_mask_surf = true;
                    } else {
                        cairo_surface_destroy(filter_surf);
                        filter_surf = NULL;
                    }
                }
            } else {
                double corners[4][2] = {{ux0, uy0}, {ux1, uy0}, {ux1, uy1}, {ux0, uy1}};
                double min_x = 1e30, min_y = 1e30, max_x = -1e30, max_y = -1e30;
                for (int i = 0; i < 4; i++) {
                    double cx = corners[i][0], cy = corners[i][1];
                    cairo_user_to_device(orig_cr, &cx, &cy);
                    double px = cx * f_dsx, py = cy * f_dsy;
                    if (px < min_x) min_x = px;
                    if (py < min_y) min_y = py;
                    if (px > max_x) max_x = px;
                    if (py > max_y) max_y = py;
                }
                LpFilterOutset outset = cs->filter.count > 0
                    ? lp_filter_compute_outset(&cs->filter, f_scale)
                    : (LpFilterOutset){0, 0, 0, 0};
                f_px0 = (int32_t)floor(min_x) - outset.left - 2;
                f_py0 = (int32_t)floor(min_y) - outset.top - 2;
                int32_t f_px1 = (int32_t)ceil(max_x) + outset.right + 2;
                int32_t f_py1 = (int32_t)ceil(max_y) + outset.bottom + 2;
                int32_t fw = f_px1 - f_px0, fh = f_py1 - f_py0;
                if (fw > 0 && fh > 0 && fw <= 8192 && fh <= 8192) {
                    filter_surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, fw, fh);
                    if (cairo_surface_status(filter_surf) == CAIRO_STATUS_SUCCESS) {
                        cairo_surface_set_device_scale(filter_surf, f_dsx, f_dsy);
                        filter_cr = cairo_create(filter_surf);
                        cairo_matrix_t fm = m;
                        fm.x0 -= (double)f_px0 / f_dsx;
                        fm.y0 -= (double)f_py0 / f_dsy;
                        cairo_set_matrix(filter_cr, &fm);
                        cr = filter_cr;
                    } else {
                        cairo_surface_destroy(filter_surf);
                        filter_surf = NULL;
                    }
                }
            }
        }
    }

    bool group_opacity = (!local_flat_pass && !filter_cr &&
                          (opacity < 0.999f || cs->isolation_isolate ||
                           (lp_style_effective_contain(cs) & (LP_CONTAIN_LAYOUT | LP_CONTAIN_PAINT)) != 0 ||
                           cs->mix_blend_mode != LP_BLEND_NORMAL));
    if (group_opacity) cairo_push_group(cr);

    /* Default fallback control paint when unstyled; live background-color override */
    LpComputedStyle paint_copy;
    const LpComputedStyle *paint_cs = cs;
    if ((n->kind == LP_LN_BUTTON || (n->kind == LP_LN_INPUT && !lp_layout_is_file_input(n))) && !cs->author_paint && cs->appearance != LP_APPEARANCE_NONE) {
        bool ctrl_dark = (cs->color_scheme_flags != LP_COLOR_SCHEME_NORMAL)
            ? lp_style_used_color_scheme_is_dark(cs, app->vp.dark)
            : app->vp.dark;
        paint_copy = *cs;
        paint_copy.radii[0] = paint_copy.radii[1] = paint_copy.radii[2] = paint_copy.radii[3] = lp_len_px(8.0f);
        if (n->kind == LP_LN_BUTTON) {
            paint_copy.background_color = ctrl_dark ? 0xFF334155u : 0xFFE2E8F0u;
        } else {
            paint_copy.background_color = ctrl_dark ? 0xFF1E293Bu : 0xFFFFFFFFu;
            paint_copy.border_top = paint_copy.border_right = paint_copy.border_bottom = paint_copy.border_left = 1.0f;
            paint_copy.border_top_style = paint_copy.border_right_style = paint_copy.border_bottom_style = paint_copy.border_left_style = LP_BORDER_SOLID;
            LpColor bcol = ctrl_dark ? 0xFF475569u : 0xFFCBD5E1u;
            LpColor acc = 0;
            if (app->inter.focus_id == n->id && lp_style_resolve_accent_color(cs, &acc)) bcol = acc;
            paint_copy.border_top_color = paint_copy.border_right_color = paint_copy.border_bottom_color = paint_copy.border_left_color = bcol;
        }
        paint_cs = &paint_copy;
    }
    if (n->visual.mask) {
        if (paint_cs != &paint_copy) paint_copy = *cs;
        if (n->visual.mask & LP_CSS_TRANSITION_BACKGROUND_COLOR) paint_copy.background_color = n->visual.background_color;
        if (n->visual.mask & LP_CSS_TRANSITION_COLOR) paint_copy.color = n->visual.color;
        if (n->visual.mask & LP_CSS_TRANSITION_BORDER_TOP_COLOR) paint_copy.border_top_color = n->visual.border_colors[0];
        if (n->visual.mask & LP_CSS_TRANSITION_BORDER_RIGHT_COLOR) paint_copy.border_right_color = n->visual.border_colors[1];
        if (n->visual.mask & LP_CSS_TRANSITION_BORDER_BOTTOM_COLOR) paint_copy.border_bottom_color = n->visual.border_colors[2];
        if (n->visual.mask & LP_CSS_TRANSITION_BORDER_LEFT_COLOR) paint_copy.border_left_color = n->visual.border_colors[3];
        if (n->visual.mask & LP_CSS_TRANSITION_VISIBILITY) paint_copy.visible = n->visual.visible;
        if (n->visual.mask & LP_CSS_TRANSITION_DISPLAY) paint_copy.display = n->visual.display;
        if (n->visual.mask & LP_CSS_TRANSITION_BORDER_TOP_STYLE) paint_copy.border_top_style = n->visual.border_styles[0];
        if (n->visual.mask & LP_CSS_TRANSITION_BORDER_RIGHT_STYLE) paint_copy.border_right_style = n->visual.border_styles[1];
        if (n->visual.mask & LP_CSS_TRANSITION_BORDER_BOTTOM_STYLE) paint_copy.border_bottom_style = n->visual.border_styles[2];
        if (n->visual.mask & LP_CSS_TRANSITION_BORDER_LEFT_STYLE) paint_copy.border_left_style = n->visual.border_styles[3];
        paint_cs = &paint_copy;
        cs = paint_cs;
    }
    if (n->suppress_background || n->suppress_borders) {
        if (paint_cs != &paint_copy) paint_copy = *cs;
        if (n->suppress_background) {
            paint_copy.background_color = 0;
            paint_copy.has_gradient = false;
            paint_copy.precise_gradient = NULL;
            paint_copy.bg.image_count = 0;
        }
        if (n->suppress_borders) {
            paint_copy.border_top = paint_copy.border_right = paint_copy.border_bottom = paint_copy.border_left = 0.0f;
            paint_copy.border_top_style = paint_copy.border_right_style = paint_copy.border_bottom_style = paint_copy.border_left_style = LP_BORDER_NONE;
        }
        paint_cs = &paint_copy;
        cs = paint_cs;
    }

    float radii[4];
    resolve_corner_radii(paint_cs, w, box_h, radii);

    float cw = fmaxf(0.0f, w - n->pad_left - n->pad_right);
    float ch = fmaxf(0.0f, box_h - n->pad_top - n->pad_bottom);

    RegisteredNativeView nv_reg = {0};
    const char *nv_type = host_plugin_type(app,n->id);
    bool nv_mounted = n->native_mounted && nv_type && lookup_native_view_entry(nv_type, &nv_reg);

    bool clip_path_pushed = false;
    bool clip_path_empty = false;
    if (paint_cs->clip_path.active) {
        cairo_save(cr);
        clip_path_pushed = true;
        if (!lp_cairo_apply_clip_path(cr, n, paint_cs, box_h, radii)) {
            clip_path_empty = true;
        }
    }

    if (!clip_path_empty) {
    if (self_visible) {
        paint_outer_shadows(cr, paint_cs, w, box_h, radii);
        if (bd_surf) {
            cairo_save(cr);
            cairo_new_path(cr);
            append_rounded_rect_path(cr, 0.0, 0.0, w, box_h, radii);
            cairo_clip(cr);
            if (local_mask_surf) {
                cairo_matrix_t inv_m;
                cairo_get_matrix(orig_cr, &inv_m);
                if (cairo_matrix_invert(&inv_m) == CAIRO_STATUS_SUCCESS) {
                    cairo_transform(cr, &inv_m);
                    cairo_scale(cr, 1.0 / bd_dsx, 1.0 / bd_dsy);
                    cairo_set_source_surface(cr, bd_surf, (double)bd_px0, (double)bd_py0);
                    cairo_paint(cr);
                }
            } else {
                cairo_identity_matrix(cr);
                cairo_scale(cr, 1.0 / bd_dsx, 1.0 / bd_dsy);
                cairo_set_source_surface(cr, bd_surf,
                                         (double)(bd_px0 - (filter_cr ? f_px0 : 0)),
                                         (double)(bd_py0 - (filter_cr ? f_py0 : 0)));
                cairo_paint(cr);
            }
            cairo_restore(cr);
            cairo_surface_destroy(bd_surf);
            bd_surf = NULL;
        }
        LpNativeCanvasView canvas={0};
        bool canvas_ok=lp_native_frame_canvas(host_frame(app),&canvas)==LP_NATIVE_READY;
        bool canvas_source=canvas_ok&&((canvas.suppress_html_background&&n==canvas.positioning_box)||
            (canvas.suppress_body_background&&n==lp_native_frame_find(host_frame(app),-3)));
        if (!canvas_source) {
            if (lp_bg_needs_custom_render(&paint_cs->bg)) {
                lp_cairo_paint_custom_background(app, cr, n, paint_cs, w, box_h, radii);
            } else {
                paint_background(cr, paint_cs, w, box_h, radii);
            }
        }
        if (n) {
            const char *raw_img = host_element_property(app, n, "src");
            if (raw_img && *raw_img && w > 0.5f && box_h > 0.5f) {
                cairo_surface_t *isurf = NULL;
                int iw = 0, ih = 0;
                bool apply_exif = (cs->image_orientation != LP_IO_NONE);
                int ist = host_img_acquire_ex(app, raw_img, apply_exif, app->cfg.headless, &isurf, &iw, &ih);
                if (ist == 1 && isurf && iw > 0 && ih > 0) {
                    bool is_img_el = true;
                    const char *fit_attr = host_element_property(app, n, "fit");
                    float dst_x = is_img_el ? n->pad_left : 0.0f;
                    float dst_y = is_img_el ? n->pad_top  : 0.0f;
                    float dst_w = is_img_el ? cw          : w;
                    float dst_h = is_img_el ? ch          : box_h;
                    float sx = 0.0f, sy = 0.0f, ox = 0.0f, oy = 0.0f;
                    lp_img_object_fit_pos((int)cs->object_fit, cs->object_fit_set,
                                          cs->object_position.x.px, cs->object_position.x.pct, cs->object_position.from_right,
                                          cs->object_position.y.px, cs->object_position.y.pct, cs->object_position.from_bottom,
                                          fit_attr, is_img_el, (float)iw, (float)ih,
                                          dst_x, dst_y, dst_w, dst_h, &sx, &sy, &ox, &oy);
                    if (sx > 0.0f && sy > 0.0f) {
                        cairo_save(cr);
                        cairo_new_path(cr);
                        append_rounded_rect_path(cr, 0.0f, 0.0f, w, box_h, radii);
                        cairo_clip(cr);
                        if (is_img_el) {
                            cairo_rectangle(cr, dst_x, dst_y, dst_w, dst_h);
                            cairo_clip(cr);
                        }
                        cairo_translate(cr, ox, oy);
                        cairo_scale(cr, (double)sx, (double)sy);
                        cairo_set_source_surface(cr, isurf, 0.0, 0.0);
                        cairo_filter_t filt = (cs->image_rendering == LP_IR_PIXELATED ||
                                               cs->image_rendering == LP_IR_CRISP_EDGES)
                                              ? CAIRO_FILTER_NEAREST : CAIRO_FILTER_GOOD;
                        cairo_pattern_set_filter(cairo_get_source(cr), filt);
                        cairo_pattern_set_extend(cairo_get_source(cr), CAIRO_EXTEND_PAD);
                        cairo_rectangle(cr, 0.0, 0.0, (double)iw, (double)ih);
                        cairo_fill(cr);
                        cairo_restore(cr);
                    }
                    cairo_surface_destroy(isurf);
                } else {
                    if (isurf) cairo_surface_destroy(isurf);
                    if (ist == -1) {
                        const char *alt = host_element_property(app, n, "alt");
                        if (alt && *alt && cw > 1.0f && ch > 1.0f) {
                            LpColor alt_col = (cs->color & 0x00FFFFFFu) | 0xAA000000u;
                            paint_pango_text(app, cr, alt, cs, alt_col, n->pad_left, n->pad_top, cw, ch, true);
                        }
                    }
                }
            }
        }
        if (nv_mounted && nv_reg.draw_cairo) {
            const LpElementValue *props = host_plugin_props(app,n->id);
            cairo_save(cr);
            cairo_new_path(cr);
            append_rounded_rect_path(cr, 0.0f, 0.0f, w, box_h, radii);
            cairo_clip(cr);
            cairo_translate(cr, n->pad_left, n->pad_top);
            nv_reg.draw_cairo(cr, (double)cw, (double)ch, props, nv_reg.user_data);
            cairo_restore(cr);
        }
        paint_inset_shadows(cr, paint_cs, w, box_h, radii);
        if (!lp_cairo_paint_border_image(app, cr, paint_cs, w, box_h)) {
            paint_borders(cr, paint_cs, w, box_h, radii);
        }
        if (n->col_rule_count > 0) paint_column_rules(cr, n, paint_cs);
    }

    if (!self_visible) {
        /* no own content */
    } else if (n->kind == LP_LN_TEXT) {
        paint_pango_text_sel(app, cr, n->display_text, cs, cs->color, n->pad_left, n->pad_top, cw, ch,
                             n->paint_facts.text_wrap_width, n->paint_facts.effective_line_clamp, false, n);
    } else if (n->kind == LP_LN_BUTTON) {
        /* Note: styled buttons may contain child elements OR direct label text */
        if (n->display_text && *n->display_text && n->host_child_count == 0) {
            paint_pango_text_sel(app, cr, n->display_text, cs, cs->color, n->pad_left, n->pad_top, cw, ch,
                                 n->paint_facts.text_wrap_width, n->paint_facts.effective_line_clamp, true, n);
        }
    } else if (n->kind == LP_LN_INPUT && n->host_child_count == 0) {
        bool native_mounted = (!app->cfg.headless && host_native_input_is_mounted(app, n->id));
        if (!native_mounted) {
        cairo_save(cr);
        cairo_rectangle(cr, n->pad_left, n->pad_top, cw, ch);
        cairo_clip(cr);

        const LpMirrorNode *in_mn = n->id >= 0 ? lp_mirror_get(host_mirror(app), (uint32_t)n->id) : NULL;
        bool is_pw = host_input_is_password(in_mn);
        const char *raw_val = n->text ? n->text : "";
        size_t raw_len = strlen(raw_val);
        char *masked_val = NULL;
        const char *val = raw_val;
        size_t val_len = raw_len;
        bool focused = (app->inter.focus_id == n->id);
        const char *preedit = (focused && !is_pw && app->ime_preedit && *app->ime_preedit) ? app->ime_preedit : NULL;
        size_t preedit_len = preedit ? strlen(preedit) : 0;

        size_t cur_off = raw_len;
        size_t anc_off = raw_len;
        if (focused && app->edit_cursor_init && app->edit_node_id == n->id && app->edit_last_len == raw_len) {
            cur_off = app->edit_cursor <= raw_len ? app->edit_cursor : raw_len;
            anc_off = app->edit_anchor <= raw_len ? app->edit_anchor : raw_len;
        }
        if (is_pw && raw_len > 0) {
            size_t cp_total = 0, cp_cur = 0, cp_anc = 0;
            for (size_t i = 0; i < raw_len; i++) {
                if (((unsigned char)raw_val[i] & 0xC0u) != 0x80u) {
                    if (i < cur_off) cp_cur++;
                    if (i < anc_off) cp_anc++;
                    cp_total++;
                }
            }
            masked_val = malloc(cp_total * 3 + 1);
            if (masked_val) {
                for (size_t i = 0; i < cp_total; i++) {
                    masked_val[i * 3 + 0] = '\xE2';
                    masked_val[i * 3 + 1] = '\x80';
                    masked_val[i * 3 + 2] = '\xA2';
                }
                masked_val[cp_total * 3] = '\0';
                val = masked_val;
                val_len = cp_total * 3;
                cur_off = cp_cur * 3;
                anc_off = cp_anc * 3;
            } else {
                val = "";
                val_len = 0;
                cur_off = 0;
                anc_off = 0;
            }
        }
        size_t sel_lo = cur_off < anc_off ? cur_off : anc_off;
        size_t sel_hi = cur_off < anc_off ? anc_off : cur_off;

        float lh = lp_measurer_line_height(app->measurer, cs);
        float cy = n->multiline ? n->pad_top : (n->pad_top + fmaxf(0.0f, (ch - lh) * 0.5f));

        /* Paint selection highlight behind text when focused and a range is selected */
        if (focused && !app->cfg.headless && sel_lo < sel_hi && !preedit) {
            float x0 = 0.0f, x1 = 0.0f;
            if (sel_lo > 0) {
                char *p0 = strndup(val, sel_lo);
                if (p0) {
                    LpTextMetrics m0 = {0};
                    lp_measurer_measure(app->measurer, p0, cs, n->multiline ? cw : INFINITY, 0, &m0);
                    x0 = m0.width;
                    free(p0);
                }
            }
            char *p1 = strndup(val, sel_hi);
            if (p1) {
                LpTextMetrics m1 = {0};
                lp_measurer_measure(app->measurer, p1, cs, n->multiline ? cw : INFINITY, 0, &m1);
                x1 = m1.width;
                free(p1);
            }
            if (x1 > x0) {
                LpColor sel_bg = 0x553B82F6u, sel_fg = 0;
                if (!lp_layout_selection_colors(n, &sel_bg, &sel_fg)) {
                    if (cs->accent_color_mode == LP_COLOR_MODE_COLOR) {
                        sel_bg = (cs->accent_color & 0x00FFFFFFu) | 0x55000000u;
                    } else {
                        sel_bg = 0x553B82F6u;
                    }
                }
                cairo_set_argb(cr, sel_bg, 1.0f);
                cairo_rectangle(cr, n->pad_left + x0, cy + 1.0f, x1 - x0, fmaxf(10.0f, lh - 2.0f));
                cairo_fill(cr);
            }
        }

        char *composed = NULL;
        const char *draw_str = val;
        if (preedit) {
            composed = malloc(val_len - (sel_hi - sel_lo) + preedit_len + 1);
            if (composed) {
                memcpy(composed, val, sel_lo);
                memcpy(composed + sel_lo, preedit, preedit_len);
                memcpy(composed + sel_lo + preedit_len, val + sel_hi, val_len - sel_hi);
                composed[val_len - (sel_hi - sel_lo) + preedit_len] = '\0';
                draw_str = composed;
            }
        }

        if (*draw_str) {
            paint_pango_text_sel(app, cr, draw_str, cs, cs->color, n->pad_left, n->pad_top, cw, ch, 0.0f, 0, !n->multiline, n);
        } else if (lp_layout_placeholder_text(n)) {
            paint_input_placeholder(app,cr,n,cw,ch);
        }

        /* Underline active IME preedit span */
        if (focused && preedit && !app->cfg.headless) {
            float px0 = 0.0f, px1 = 0.0f;
            if (sel_lo > 0) {
                char *b0 = strndup(val, sel_lo);
                if (b0) {
                    LpTextMetrics m0 = {0};
                    lp_measurer_measure(app->measurer, b0, cs, n->multiline ? cw : INFINITY, 0, &m0);
                    px0 = m0.width;
                    free(b0);
                }
            }
            char *b1 = malloc(sel_lo + preedit_len + 1);
            if (b1) {
                memcpy(b1, val, sel_lo);
                memcpy(b1 + sel_lo, preedit, preedit_len);
                b1[sel_lo + preedit_len] = '\0';
                LpTextMetrics m1 = {0};
                lp_measurer_measure(app->measurer, b1, cs, n->multiline ? cw : INFINITY, 0, &m1);
                px1 = m1.width;
                free(b1);
            }
            if (px1 > px0) {
                cairo_set_argb(cr, cs->color, 0.85f);
                cairo_set_line_width(cr, 1.25);
                float uy = cy + fmaxf(10.0f, lh - 1.5f);
                cairo_move_to(cr, n->pad_left + px0, uy);
                cairo_line_to(cr, n->pad_left + px1, uy);
                cairo_stroke(cr);
            }
        }

        if (focused && !app->cfg.headless) {
            /* Draw crisp caret at exact UTF-8 cursor offset (including IME preedit offset) */
            LpColor caret_col = lp_style_resolve_caret_color(cs);
            if (((caret_col >> 24) & 0xFFu) > 0u) {
                size_t caret_bytes = cur_off;
                const char *measure_src = val;
                if (preedit && composed) {
                    size_t p_byte = 0;
                    int chars = app->ime_preedit_cursor > 0 ? app->ime_preedit_cursor : 0;
                    while (chars > 0 && p_byte < preedit_len) {
                        p_byte++;
                        while (p_byte < preedit_len && ((unsigned char)preedit[p_byte] & 0xC0u) == 0x80u) p_byte++;
                        chars--;
                    }
                    caret_bytes = sel_lo + p_byte;
                    measure_src = composed;
                }
                LpTextMetrics tm_m = {0};
                if (caret_bytes > 0) {
                    char *prefix = strndup(measure_src, caret_bytes);
                    if (prefix) {
                        lp_measurer_measure(app->measurer, prefix, cs, n->multiline ? cw : INFINITY, 0, &tm_m);
                        free(prefix);
                    }
                }
                float cx = fminf(n->pad_left + cw - 1.5f, n->pad_left + tm_m.width + 1.0f);
                cairo_set_argb(cr, caret_col, cs->caret_color_mode == LP_COLOR_MODE_COLOR ? 1.0f : 0.9f);
                cairo_set_line_width(cr, 1.5);
                cairo_move_to(cr, cx, cy + 2.0f);
                cairo_line_to(cr, cx, cy + fmaxf(10.0f, lh - 2.0f));
                cairo_stroke(cr);
            }
        }
        free(composed);
        free(masked_val);
        cairo_restore(cr);
        }

        if (n->error_height > 0.0f && n->error_text && *n->error_text) {
            LpComputedStyle es;
            lp_computed_style_init(&es);
            es.font_size = cs->font_size * 0.8125f;
            es.font_weight = 400;
            es.line_height_kind = LP_LH_NUMBER;
            es.line_height = 1.3f;
            free(es.font_family);
            es.font_family = cs->font_family ? strdup(cs->font_family) : NULL;
            paint_pango_text(app, cr, n->error_text, &es, 0xFFDC2626u, 0.0f, box_h + 3.0f, w, fmaxf(0.0f, n->error_height - 3.0f), false);
            lp_computed_style_free(&es);
        }
    }

    if (self_visible && n->svg_container) {
        paint_svg_shapes(app, cr, n, box_h);
    }

    /* Paint z-sorted host children (suppressed when a registered <native-view> is mounted) */
    if (paint_children && !nv_mounted && n->host_child_count > 0) {
        cairo_save(cr);
        bool clip_x=lp_layout_used_overflow_x(n)!=LP_OVERFLOW_VISIBLE;
        bool clip_y=lp_layout_used_overflow_y(n)!=LP_OVERFLOW_VISIBLE;
        if ((clip_x||clip_y) && n->parent != NULL) {
            float ix = cs->border_left, iy = cs->border_top;
            float iw = fmaxf(0.0f, w - cs->border_left - cs->border_right);
            float ih = fmaxf(0.0f, box_h - cs->border_top - cs->border_bottom);
            float ir[4] = {
                fmaxf(0.0f, radii[0] - ix), fmaxf(0.0f, radii[1] - cs->border_right),
                fmaxf(0.0f, radii[2] - cs->border_right), fmaxf(0.0f, radii[3] - ix)
            };
            cairo_new_path(cr);
            if(clip_x&&clip_y){
                append_rounded_rect_path(cr, ix, iy, iw, ih, ir);
            }else{
                /* Mixed visible/clip axes do not round the clipping edge.
                 * Reuse the existing clip bounds for the unbounded axis. */
                double x0,y0,x1,y1;cairo_clip_extents(cr,&x0,&y0,&x1,&y1);
                if(clip_x){x0=ix;x1=ix+iw;}
                if(clip_y){y0=iy;y1=iy+ih;}
                cairo_rectangle(cr,x0,y0,fmax(0,x1-x0),fmax(0,y1-y0));
            }
            cairo_clip(cr);
        }
        LpMat4 child_p3d;
        const LpMat4 *child_p3d_ptr = NULL;
        if (cs->has_perspective) {
            float pox = lp_len_resolve(cs->perspective_origin_x, w);
            float poy = lp_len_resolve(cs->perspective_origin_y, h);
            if (isnan(pox)) pox = w * 0.5f;
            if (isnan(poy)) poy = h * 0.5f;
            lp_mat4_perspective_origin((double)cs->perspective, (double)pox, (double)poy, &child_p3d);
            if (n->scroll_offset_x != 0.0f || n->scroll_offset_y != 0.0f) {
                LpMat4 sc;
                lp_mat4_translate(-(double)n->scroll_offset_x, -(double)n->scroll_offset_y, 0.0, &sc);
                lp_mat4_mul(&child_p3d, &sc, &child_p3d);
            }
            child_p3d_ptr = &child_p3d;
        } else if (n->scroll_offset_x != 0.0f || n->scroll_offset_y != 0.0f) {
            cairo_translate(cr, -n->scroll_offset_x, -n->scroll_offset_y);
        }
        size_t *idx = NULL;
        size_t cnt = n->host_child_count;
        if (!cs->has_perspective && n->host_child_count > LP_CULL_MIN_CHILDREN) {
            idx = malloc(n->host_child_count * sizeof(size_t));
            if (idx) cnt = lp_styled_doc_cull_children(n, idx, n->host_child_count);
        }
        for (size_t i = 0; i < cnt; i++) {
            paint_node_rec_3d(app, cr, n->host_children[idx ? idx[i] : i], child_p3d_ptr, true, false);
        }
        if (idx) {
            app->paint_culled += n->host_child_count - cnt;
            free(idx);
        }
        cairo_restore(cr);
    }
    if (self_visible) {
        paint_scrollbars(cr, n, w, box_h, radii);
        paint_outline(cr, paint_cs, w, box_h, radii);
        if (app->focus_visible && n->id >= 0 && app->inter.focus_id == n->id &&
            paint_cs->outline_style == LP_OUTLINE_NONE) {
            float fr[4] = {0};
            outline_expand_radii(radii, 2.0f, w + 4.0f, box_h + 4.0f, fr);
            cairo_save(cr);
            LpColor ring_col = (paint_cs->accent_color_mode == LP_COLOR_MODE_COLOR)
                                   ? ((paint_cs->accent_color & 0x00FFFFFFu) | 0xE6000000u)
                                   : 0xE62563EBu;
            cairo_set_argb(cr, ring_col, 1.0f);
            cairo_set_line_width(cr, 2.0);
            cairo_new_path(cr);
            append_rounded_rect_path(cr, -2.0, -2.0, (double)w + 4.0, (double)box_h + 4.0, fr);
            cairo_stroke(cr);
            cairo_restore(cr);
        }
    }
    }
    if (clip_path_pushed) {
        cairo_restore(cr);
    }
    app->paint_painted++;

    if (bd_surf) {
        cairo_surface_destroy(bd_surf);
        bd_surf = NULL;
    }

    if (group_opacity) {
        cairo_pop_group_to_source(cr);
        if (cs->mix_blend_mode != LP_BLEND_NORMAL) {
            cairo_save(cr);
            cairo_set_operator(cr, lp_cairo_blend_operator(cs->mix_blend_mode));
            if (opacity < 0.999f) cairo_paint_with_alpha(cr, opacity);
            else cairo_paint(cr);
            cairo_restore(cr);
        } else {
            if (opacity < 0.999f) cairo_paint_with_alpha(cr, opacity);
            else cairo_paint(cr);
        }
    }

    if (filter_cr && filter_surf) {
        cairo_destroy(filter_cr);
        cairo_surface_flush(filter_surf);
        int fw = cairo_image_surface_get_width(filter_surf);
        int fh = cairo_image_surface_get_height(filter_surf);
        int fstride = cairo_image_surface_get_stride(filter_surf);
        uint8_t *fdata = cairo_image_surface_get_data(filter_surf);
        if (n->style.filter.count > 0) {
            lp_filter_apply_buffer(&n->style.filter, fdata, (uint32_t)fw, (uint32_t)fh,
                                   (uint32_t)fstride, LP_FILTER_FMT_BGRA8_PREMUL, f_scale, false);
            cairo_surface_mark_dirty(filter_surf);
        }
        if (local_mask_surf) {
            lp_cairo_apply_node_mask(app, n, -m_ux0, -m_uy0, (double)box_h, f_scale, filter_surf);
            cairo_save(orig_cr);
            cairo_translate(orig_cr, m_ux0, m_uy0);
            cairo_scale(orig_cr, 1.0 / f_scale, 1.0 / f_scale);
            cairo_set_source_surface(orig_cr, filter_surf, 0.0, 0.0);
            if (cs->mix_blend_mode != LP_BLEND_NORMAL) {
                cairo_set_operator(orig_cr, lp_cairo_blend_operator(cs->mix_blend_mode));
            }
            if (opacity < 0.999f) cairo_paint_with_alpha(orig_cr, opacity);
            else cairo_paint(orig_cr);
            cairo_restore(orig_cr);
        } else if (cs->mix_blend_mode == LP_BLEND_PLUS_DARKER &&
                   lp_cairo_composite_plus_darker_image(orig_cr, filter_surf, f_px0, f_py0, opacity)) {
            /* composited directly onto target image surface */
        } else {
            cairo_surface_set_device_scale(filter_surf, 1.0, 1.0);
            cairo_save(orig_cr);
            cairo_identity_matrix(orig_cr);
            cairo_scale(orig_cr, 1.0 / f_dsx, 1.0 / f_dsy);
            cairo_set_source_surface(orig_cr, filter_surf, (double)f_px0, (double)f_py0);
            if (cs->mix_blend_mode != LP_BLEND_NORMAL) {
                cairo_set_operator(orig_cr, lp_cairo_blend_operator(cs->mix_blend_mode));
            }
            if (opacity < 0.999f) cairo_paint_with_alpha(orig_cr, opacity);
            else cairo_paint(orig_cr);
            cairo_restore(orig_cr);
        }
        cairo_surface_destroy(filter_surf);
        cr = orig_cr;
    }

    cairo_restore(cr);
}

static void paint_node_rec(HostApp *app, cairo_t *cr, const LpLayoutNode *n) {
    paint_node_rec_3d(app, cr, n, NULL, true, false);
}

/* Translucent drag ghost of the payload node following the pointer */
static void paint_drag_ghost(HostApp *app, cairo_t *cr) {
    if (!app->drag.dragging) return;
    const LpLayoutNode *src = lp_styled_doc_find_by_id(host_doc(app), app->drag.source_id);
    if (!src || !src->laid_out) return;
    float gx = app->drag.cur_x - app->drag.grab_dx;
    float gy = app->drag.cur_y - app->drag.grab_dy;
    float sdx = 0.0f, sdy = 0.0f;
    lp_styled_doc_sticky_offset(src, &sdx, &sdy);
    cairo_save(cr);
    cairo_translate(cr, gx - src->x - sdx, gy - src->y - sdy);
    cairo_push_group(cr);
    paint_node_rec(app, cr, src);
    cairo_pop_group_to_source(cr);
    cairo_paint_with_alpha(cr, 0.6);
    cairo_restore(cr);
}

static bool render_scene(HostApp *app, cairo_t *cr, int width, int height) {
    if(app->terminal || !app->frame)return false;
    HOST_READ(app);
    if(!host_reader.held)return false;
    app->paint_painted = 0;
    app->paint_culled = 0;
    LpNativeCanvasView canvas={0};
    if(lp_native_frame_canvas(host_frame(app),&canvas)!=LP_NATIVE_READY||
       !lp_cairo_paint_canvas(cr,canvas,width,height)) {
        fprintf(stderr,"Lakeport: canvas background paint refused\n");return false;
    }

    if (host_doc(app)->root) {
        paint_node_rec(app, cr, host_doc(app)->root);
    }
    for (size_t i = 0; i < host_doc(app)->fixed_count; i++) {
        paint_node_rec(app, cr, host_doc(app)->fixed_layer[i]);
    }
    paint_drag_ghost(app, cr);
    return cairo_status(cr)==CAIRO_STATUS_SUCCESS;
}

