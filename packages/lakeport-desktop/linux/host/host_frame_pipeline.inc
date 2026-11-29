/*
 * Lakeport Desktop (Linux C11) — Frame Pipeline, Layout/Paint Separation & GTK4 Window Setup
 *
 * Included by lakeport_linux_host.c (single-TU compatible).
 *
 * Architecture:
 *   - Separates layout/cascade rebuild (`HOST_DIRTY_LAYOUT`) from scroll-only updates
 *     (`HOST_DIRTY_SCROLL`) and paint-only redraws (`HOST_DIRTY_PAINT`).
 *   - Scroll-only updates mutate the cached LpLayoutNode scroll offsets in place,
 *     reposition overlaid native controls & a11y proxies, and queue a Cairo repaint
 *     without running `lp_native_frame_build` (falling back to full layout only when
 *     scroll-driven CSS animations are active).
 *   - Interactive GTK4 mode wraps `GtkDrawingArea` inside `GtkOverlay` with:
 *       1. `a11y_fixed`: non-targetable child accessible proxies for AT-SPI2
 *       2. `native_fixed`: hybrid native GTK4 text controls (`GtkText` / `GtkTextView`)
 *       3. Grouped GTK4 gesture controllers (`gtk_gesture_group`) for clean
 *          drag/pan/swipe and zoom/rotate disambiguation.
 */

static void host_layout(HostApp *app);
static void host_relayout_and_redraw(HostApp *app);
static void on_gtk_enter(GtkEventControllerMotion *ctrl, double x, double y, gpointer user_data);
static void on_gtk_motion(GtkEventControllerMotion *ctrl, double x, double y, gpointer user_data);
static void on_gtk_leave(GtkEventControllerMotion *ctrl, gpointer user_data);
static void on_gtk_pressed(GtkGestureClick *gesture, int n_press, double x, double y, gpointer user_data);
static void on_gtk_released(GtkGestureClick *gesture, int n_press, double x, double y, gpointer user_data);
static void on_gtk_secondary_pressed(GtkGestureClick *gesture, int n_press, double x, double y, gpointer user_data);
static void on_gtk_secondary_released(GtkGestureClick *gesture, int n_press, double x, double y, gpointer user_data);
static void on_gtk_drag_begin(GtkGestureDrag *gesture, double start_x, double start_y, gpointer user_data);
static void on_gtk_drag_update(GtkGestureDrag *gesture, double offset_x, double offset_y, gpointer user_data);
static void on_gtk_drag_end(GtkGestureDrag *gesture, double offset_x, double offset_y, gpointer user_data);
static void on_gtk_scroll_begin(GtkEventControllerScroll *ctrl, gpointer user_data);
static void on_gtk_scroll_end(GtkEventControllerScroll *ctrl, gpointer user_data);
static void on_gtk_scroll_decelerate(GtkEventControllerScroll *ctrl, double vel_x, double vel_y, gpointer user_data);
static gboolean on_gtk_scroll(GtkEventControllerScroll *ctrl, double dx, double dy, gpointer user_data);
static gboolean on_gtk_key_pressed(GtkEventControllerKey *ctrl, guint keyval, guint keycode,
                                   GdkModifierType state, gpointer user_data);
static void on_gtk_im_commit(GtkIMContext *ctx, const char *str, gpointer user_data);
static void on_gtk_im_preedit_start(GtkIMContext *ctx, gpointer user_data);
static void on_gtk_im_preedit_changed(GtkIMContext *ctx, gpointer user_data);
static void on_gtk_im_preedit_end(GtkIMContext *ctx, gpointer user_data);
static gboolean on_gtk_im_retrieve_surrounding(GtkIMContext *ctx, gpointer user_data);
static gboolean on_gtk_im_delete_surrounding(GtkIMContext *ctx, gint offset, gint n_chars, gpointer user_data);
static gboolean on_native_event(GtkEventControllerLegacy *controller, GdkEvent *input, gpointer data);
static void on_native_gesture_begin(GtkGesture *gesture, GdkEventSequence *seq, gpointer data);
static void on_native_gesture_cancel(GtkGesture *gesture, GdkEventSequence *seq, gpointer data);
static void on_native_pan(GtkGestureDrag *gesture, double dx, double dy, gpointer data);
static void on_native_pinch(GtkGestureZoom *gesture, double scale, gpointer data);
static void on_native_rotate(GtkGestureRotate *gesture, double angle, double angle_delta, gpointer data);
static void on_native_swipe(GtkGestureSwipe *gesture, double velocity_x, double velocity_y, gpointer data);
static void on_native_focus_leave(GtkEventControllerFocus *controller, gpointer data);
static void gtk_refresh_media_environment(HostApp *app);
static void on_gtk_media_settings_changed(GObject *settings, GParamSpec *property, gpointer data);
static void on_gtk_media_device_changed(GdkSeat *seat, GdkDevice *device, gpointer data);

static void host_mark_layout_dirty(HostApp *app) {
    if (!app) return;
    app->dirty_flags |= (HOST_DIRTY_LAYOUT | HOST_DIRTY_PAINT);
    app->layout_cache.valid = false;
}

static void host_mark_paint_dirty(HostApp *app) {
    if (!app) return;
    app->dirty_flags |= HOST_DIRTY_PAINT;
    if (!app->cfg.headless && app->drawing_area) {
        gtk_widget_queue_draw(app->drawing_area);
    }
}

static bool host_doc_has_scroll_driven_animations(const LpStyledDocument *doc) {
    if (!doc) return false;
    for (size_t i = 0; i < doc->node_count; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (!n || !n->style.anim_list) continue;
        for (uint8_t a = 0; a < n->style.anim_list->count; a++) {
            if (n->style.anim_list->layers[a].timeline_kind != LP_ANIM_TIMELINE_AUTO) return true;
        }
    }
    return false;
}

static uint64_t host_hash_native_mounts(const uint32_t *mounts, size_t count) {
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < count; i++) {
        h ^= (uint64_t)mounts[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static bool host_layout_cache_matches(const HostApp *app, uint64_t native_mounts_hash) {
    if (!app || !app->frame || !app->layout_cache.valid) return false;
    if (app->dirty_flags & (HOST_DIRTY_LAYOUT | HOST_DIRTY_ANIM)) return false;
    if (lp_native_frame_animations_running(app->frame)) return false;
    const HostLayoutCacheKey *k = &app->layout_cache;
    return k->mirror_generation == app->mirror.generation &&
           k->mirror_count == app->mirror.count &&
           k->styles == app->styles &&
           k->ff_match_hash == app->ff_match_hash &&
           k->native_mounts_hash == native_mounts_hash &&
           k->vp_width == app->vp.width_px &&
           k->vp_height == app->vp.height_px &&
           k->vp_density == app->vp.density &&
           k->vp_font_scale == app->vp.font_scale &&
           k->vp_dark == app->vp.dark &&
           k->vp_media_env == app->vp.media_environment &&
           k->inter_hover == app->inter.hover_id &&
           k->inter_active == app->inter.active_id &&
           k->inter_focus == app->inter.focus_id &&
           k->inter_dragging == app->inter.dragging_id &&
           k->inter_drop_over == app->inter.drop_over_id;
}

static void host_layout_cache_store(HostApp *app, uint64_t native_mounts_hash) {
    if (!app) return;
    HostLayoutCacheKey *k = &app->layout_cache;
    k->valid = true;
    k->mirror_generation = app->mirror.generation;
    k->mirror_count = app->mirror.count;
    k->styles = app->styles;
    k->ff_match_hash = app->ff_match_hash;
    k->native_mounts_hash = native_mounts_hash;
    k->vp_width = app->vp.width_px;
    k->vp_height = app->vp.height_px;
    k->vp_density = app->vp.density;
    k->vp_font_scale = app->vp.font_scale;
    k->vp_dark = app->vp.dark;
    k->vp_media_env = app->vp.media_environment;
    k->inter_hover = app->inter.hover_id;
    k->inter_active = app->inter.active_id;
    k->inter_focus = app->inter.focus_id;
    k->inter_dragging = app->inter.dragging_id;
    k->inter_drop_over = app->inter.drop_over_id;
}

static gboolean on_gtk_anim_tick(GtkWidget *widget, GdkFrameClock *clock, gpointer data) {
    (void)clock;
    HostApp *app = (HostApp *)data;
    app->dirty_flags |= HOST_DIRTY_ANIM;
    host_layout(app);
    if (app->terminal || !lp_native_frame_animations_running(app->frame)) {
        app->anim_tick_id = 0;
        return G_SOURCE_REMOVE;
    }
    gtk_widget_queue_draw(widget);
    return G_SOURCE_CONTINUE;
}

static void host_sync_native_view_geometry(HostApp *app) {
    if (!app || app->cfg.headless || !app->overlay) return;
    for (size_t i = 0; i < app->native_view_count; i++) {
        HostNativeViewInst *inst = &app->native_views[i];
        if (!inst->widget) continue;
        const LpLayoutNode *n = lp_native_frame_find(app->frame, inst->node_id);
        if (!n || !n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE || !lp_layout_used_visible(n)) {
            gtk_widget_set_visible(inst->widget, FALSE);
            continue;
        }
        float vx = 0.0f, vy = 0.0f;
        lp_styled_doc_viewport_origin(n, &vx, &vy);
        float cw = fmaxf(0.0f, n->width - n->pad_left - n->pad_right);
        float ch = fmaxf(0.0f, n->height - n->pad_top - n->pad_bottom);
        if (cw < 1.0f || ch < 1.0f) {
            gtk_widget_set_visible(inst->widget, FALSE);
            continue;
        }
        gtk_widget_set_margin_start(inst->widget, (int)lroundf(vx + n->pad_left));
        gtk_widget_set_margin_top(inst->widget, (int)lroundf(vy + n->pad_top));
        gtk_widget_set_size_request(inst->widget, (int)lroundf(cw), (int)lroundf(ch));
        gtk_widget_set_visible(inst->widget, TRUE);
    }
}

static void host_apply_native_views(HostApp *app) {
    for (size_t i = 0; i < app->native_view_count; i++) {
        app->native_views[i].seen = false;
    }

    for (size_t ni = 0; ni < app->mirror.bucket_cap; ni++) {
        const LpMirrorNode *n = app->mirror.buckets[ni];
        if (!n || !n->element) continue;
        const char *vt = lp_element_attr(n->element, "viewType");
        if (!vt || !*vt) continue;

        RegisteredNativeView reg = {0};
        if (!lookup_native_view_entry(vt, &reg)) {
            continue;
        }

        if (app->cfg.headless || !app->overlay || !reg.create_widget) continue;

        const LpElementValue *props = lp_element_native_properties(n->element);
        if (!props) continue;

        HostNativeViewInst *inst = NULL;
        for (size_t j = 0; j < app->native_view_count; j++) {
            if (app->native_views[j].node_id == n->id &&
                strcmp(app->native_views[j].view_type, vt) == 0) {
                inst = &app->native_views[j];
                break;
            }
        }
        if (!inst) {
            if (app->native_view_count == app->native_view_cap) {
                size_t nc = app->native_view_cap ? app->native_view_cap * 2 : 8;
                HostNativeViewInst *arr = realloc(app->native_views, nc * sizeof(HostNativeViewInst));
                if (!arr) continue;
                app->native_views = arr;
                app->native_view_cap = nc;
            }
            char *view_type = strdup(vt);
            if (!view_type) continue;
            inst = &app->native_views[app->native_view_count++];
            memset(inst, 0, sizeof(*inst));
            inst->node_id = n->id;
            inst->view_type = view_type;
            inst->props_generation = app->generation;
            inst->widget = reg.create_widget(props, reg.user_data);
            if (inst->widget) {
                gtk_widget_set_halign(inst->widget, GTK_ALIGN_START);
                gtk_widget_set_valign(inst->widget, GTK_ALIGN_START);
                gtk_overlay_add_overlay(GTK_OVERLAY(app->overlay), inst->widget);
            }
        } else if (inst->props_generation != app->generation) {
            inst->props_generation = app->generation;
            if (inst->widget && reg.update_widget) {
                reg.update_widget(inst->widget, props, reg.user_data);
            }
        }
        inst->seen = true;
    }

    size_t keep = 0;
    for (size_t i = 0; i < app->native_view_count; i++) {
        HostNativeViewInst *inst = &app->native_views[i];
        if (inst->seen) {
            app->native_views[keep++] = *inst;
        } else {
            if (inst->widget && app->overlay) {
                gtk_overlay_remove_overlay(GTK_OVERLAY(app->overlay), inst->widget);
            }
            free(inst->view_type);
        }
    }
    app->native_view_count = keep;
}

/* Scroll-only fast path: updates cached LpLayoutNode scroll offsets, repositions
 * overlaid native widgets and a11y proxies, and queues repaint without calling
 * lp_native_frame_build (unless scroll-driven animations or dirty layout require it). */
static bool host_apply_scroll_fast_path(HostApp *app, int64_t node_id, float nx, float ny) {
    if (!app || app->terminal) return false;
    if (!host_set_scroll(app, node_id, nx, ny)) return false;

    if (!app->frame || (app->dirty_flags & HOST_DIRTY_LAYOUT) ||
        lp_native_frame_animations_running(app->frame)) {
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return false;
    }

    const LpStyledDocument *doc = lp_native_frame_document(app->frame);
    if (!doc || !doc->root || host_doc_has_scroll_driven_animations(doc)) {
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return false;
    }

    const LpLayoutNode *sc = lp_styled_doc_find_by_id(doc, node_id);
    if (!sc) {
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return false;
    }

    /* Mutate cached scroll offset in-place on the retained frame document. */
    LpLayoutNode *mut_sc = (LpLayoutNode *)sc;
    mut_sc->scroll_offset_x = nx;
    mut_sc->scroll_offset_y = ny;

    app->scroll_fast_path_count++;
    app->dirty_flags &= ~HOST_DIRTY_SCROLL;

    host_sync_native_view_geometry(app);
    host_reposition_native_inputs(app);
    host_reposition_a11y_proxies(app);
    host_mark_paint_dirty(app);
    return true;
}

static void host_sync_window_title(HostApp *app) {
    if (!app || app->cfg.headless || !app->window) return;
    const LpStyledDocument *doc = host_doc(app);
    const char *desired = (doc && doc->current_title && doc->current_title[0])
                              ? doc->current_title
                              : (app->cfg.title ? app->cfg.title : "");
    const char *current = gtk_window_get_title(GTK_WINDOW(app->window));
    if (!current || strcmp(current, desired) != 0) {
        gtk_window_set_title(GTK_WINDOW(app->window), desired);
    }
}

static void host_layout(HostApp *app) {
    if (app->terminal) return;
    /* Platform allocation precedes candidate construction. Terminal failure below
     * prevents presenting partially updated external widget state as a frame.
     * Staging candidates (dev_staging) reuse staged native_views metadata without
     * mutating live GTK overlay widgets prior to HMR cutover. */
    if (!app->dev_staging) {
        host_apply_native_views(app);
    }
    if (app->measurer && app->styles) {
        const LpCssStylesheet *css = lp_native_stylesheet_css(app->styles);
        uint32_t ff_n = css ? css->font_face_count : 0;
        uint64_t h = 14695981039346656037ULL;
        for (uint32_t i = 0; i < ff_n; i++) {
            uint64_t bit = (css->font_faces[i].parsed.valid && lpcss_font_face_matches(&css->font_faces[i], app->vp)) ? 1u : 0u;
            h = (h ^ ((uint64_t)i * 2u + bit)) * 1099511628211ULL;
        }
        if (css != app->ff_sheet || (ff_n > 0 && h != app->ff_match_hash)) {
            char base_dir[PATH_MAX];
            const char *dir = app->cfg.exe_dir;
            if (app->cfg.css_path && app->cfg.css_path[0]) {
                const char *sl = strrchr(app->cfg.css_path, '/');
                if (sl && (size_t)(sl - app->cfg.css_path) < sizeof(base_dir)) {
                    size_t dl = (size_t)(sl - app->cfg.css_path);
                    memcpy(base_dir, app->cfg.css_path, dl);
                    base_dir[dl] = '\0';
                    if (dl > 0) dir = base_dir;
                }
            }
            if (lp_measurer_register_font_faces(app->measurer, ff_n > 0 ? css : NULL, app->vp, dir) == LP_PANGO_READY) {
                app->ff_sheet = css;
                app->ff_match_hash = h;
                host_mark_layout_dirty(app);
            }
        }
    }

    uint32_t *mounts = calloc(app->mirror.bucket_cap ? app->mirror.bucket_cap : 1, sizeof(*mounts));
    if (!mounts) {
        app->terminal = true;
        snprintf(app->terminal_msg, sizeof(app->terminal_msg), "native availability allocation failed");
        return;
    }
    size_t count = 0;
    for (size_t i = 0; i < app->mirror.bucket_cap; i++) {
        const LpMirrorNode *m = app->mirror.buckets[i];
        RegisteredNativeView reg = {0};
        const char *vt = m && m->element ? lp_element_attr(m->element, "viewType") : NULL;
        if (!vt || !lookup_native_view_entry(vt, &reg)) continue;
        bool available = app->cfg.headless && reg.draw_cairo;
        for (size_t j = 0; j < app->native_view_count; j++) {
            if (app->native_views[j].node_id == m->id && app->native_views[j].widget) available = true;
        }
        if (available) mounts[count++] = m->id;
    }

    uint64_t mounts_hash = host_hash_native_mounts(mounts, count);

    double now = (double)g_get_monotonic_time() / 1000.0;
    if (!app->clock_origin_ms) app->clock_origin_ms = now;
    LpNativeFrameRequest request = {
        .host_epoch = app->epoch,
        .mirror = &app->mirror,
        .stylesheet = app->styles,
        .viewport = app->vp,
        .interaction = &app->inter,
        .scrolls = app->input_scrolls,
        .scroll_count = app->input_scroll_count,
        .native_mounts = mounts,
        .native_mount_count = count,
        .sample_time_ms = app->cfg.headless ? 0 : now - app->clock_origin_ms,
        .motion_policy = (app->cfg.headless && app->cfg.anim_time_ms < 0)
                             ? LP_NATIVE_MOTION_AT_REST
                             : LP_NATIVE_MOTION_LIVE
    };
    LpNativeError error = {0};
    LpNativeFrameReport report = {0};
    LpNativeStatus status = lp_native_frame_build(app->engine, &request, &app->frame, &report, &error);
    if (status == LP_NATIVE_READY && app->cfg.headless && app->cfg.anim_time_ms >= 0) {
        request.sample_time_ms = app->cfg.anim_time_ms;
        status = lp_native_frame_build(app->engine, &request, &app->frame, &report, &error);
    }
    free(mounts);
    if (status != LP_NATIVE_READY) {
        app->terminal = true;
        snprintf(app->terminal_msg, sizeof(app->terminal_msg), "frame build failed (%d): %.190s", status, error.message);
        fprintf(stderr, "[lakeport-linux] %s\n", app->terminal_msg);
        if (app->gtk_app) g_application_quit(G_APPLICATION(app->gtk_app));
        return;
    }

    app->layout_build_count++;
    app->dirty_flags &= ~(HOST_DIRTY_LAYOUT | HOST_DIRTY_SCROLL | HOST_DIRTY_ANIM);
    host_layout_cache_store(app, mounts_hash);

    if (!app->dev_staging) {
        bool prev_syncing_layout = app->syncing_layout;
        app->syncing_layout = true;
        host_sync_window_title(app);
        host_sync_native_view_geometry(app);
        host_sync_native_inputs(app);
        host_sync_a11y_tree(app);
        host_a11y_sync_focus(app);
        app->syncing_layout = prev_syncing_layout;
        if (!app->cfg.headless && app->drawing_area && !app->anim_tick_id && lp_native_frame_animations_running(app->frame)) {
            app->anim_tick_id = gtk_widget_add_tick_callback(app->drawing_area, on_gtk_anim_tick, app, NULL);
        }
    }
}

static void host_relayout_and_redraw(HostApp *app) {
    if (app->syncing_layout) {
        host_mark_layout_dirty(app);
        host_mark_paint_dirty(app);
        return;
    }
    if (!app->frame || !app->layout_cache.valid ||
        (app->dirty_flags & (HOST_DIRTY_LAYOUT | HOST_DIRTY_ANIM)) != 0u ||
        !host_layout_cache_matches(app, app->layout_cache.native_mounts_hash)) {
        host_layout(app);
    }
    host_mark_paint_dirty(app);
}

static void on_gtk_draw(GtkDrawingArea *area, cairo_t *cr, int width, int height, gpointer user_data) {
    (void)area;
    HostApp *app = (HostApp *)user_data;
    bool need_layout = ((int)app->vp.width_px != width ||
                        (int)app->vp.height_px != height ||
                        !app->frame ||
                        host_doc(app)->root == NULL ||
                        (app->dirty_flags & HOST_DIRTY_LAYOUT) != 0u);
    if (need_layout) {
        app->vp.width_px = (float)(width > 0 ? width : 1);
        app->vp.height_px = (float)(height > 0 ? height : 1);
        host_mark_layout_dirty(app);
        host_layout(app);
    } else {
        app->paint_only_count++;
    }
    app->dirty_flags &= ~HOST_DIRTY_PAINT;
    if (!render_scene(app, cr, width, height)) app->terminal = true;
}

static void on_gtk_resize(GtkDrawingArea *area, int width, int height, gpointer user_data) {
    (void)area;
    HostApp *app = (HostApp *)user_data;
    if (width > 0 && height > 0) {
        if ((int)app->vp.width_px != width || (int)app->vp.height_px != height) {
            app->vp.width_px = (float)width;
            app->vp.height_px = (float)height;
            host_mark_layout_dirty(app);
            host_relayout_and_redraw(app);
        }
    }
}

#ifdef LP_NATIVE_DEV
static void host_dev_watch_start(HostApp *app);
#endif

static void host_attach_gtk_controllers(HostApp *app, GtkWidget *area) {
    app->native_keys = g_hash_table_new(g_direct_hash, g_direct_equal);
    app->native_touches = g_hash_table_new_full(g_direct_hash, g_direct_equal, NULL, g_free);
    g_object_set_data_full(G_OBJECT(area), "lakeport-native-keys", app->native_keys, (GDestroyNotify)g_hash_table_unref);
    g_object_set_data_full(G_OBJECT(area), "lakeport-native-touches", app->native_touches, (GDestroyNotify)g_hash_table_unref);

    GtkEventController *focus = gtk_event_controller_focus_new();
    g_signal_connect(focus, "leave", G_CALLBACK(on_native_focus_leave), app);
    gtk_widget_add_controller(area, focus);

    GtkEventController *events = gtk_event_controller_legacy_new();
    gtk_event_controller_set_propagation_phase(events, GTK_PHASE_CAPTURE);
    g_signal_connect(events, "event", G_CALLBACK(on_native_event), app);
    gtk_widget_add_controller(area, events);

    /* Primary pointer click (single + double click) */
    GtkGesture *click = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click), GDK_BUTTON_PRIMARY);
    g_signal_connect(click, "pressed", G_CALLBACK(on_gtk_pressed), app);
    g_signal_connect(click, "released", G_CALLBACK(on_gtk_released), app);
    gtk_widget_add_controller(area, GTK_EVENT_CONTROLLER(click));
    app->gesture_primary_click = click;

    /* Secondary pointer click (right-click / context menu) */
    GtkGesture *secondary_click = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(secondary_click), GDK_BUTTON_SECONDARY);
    g_signal_connect(secondary_click, "pressed", G_CALLBACK(on_gtk_secondary_pressed), app);
    g_signal_connect(secondary_click, "released", G_CALLBACK(on_gtk_secondary_released), app);
    gtk_widget_add_controller(area, GTK_EVENT_CONTROLLER(secondary_click));
    app->gesture_secondary_click = secondary_click;

    /* Grouped single-pointer drag / pan / swipe arena (clean disambiguation via gtk_gesture_group) */
    GtkGesture *drag = gtk_gesture_drag_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(drag), GDK_BUTTON_PRIMARY);
    g_signal_connect(drag, "drag-begin", G_CALLBACK(on_gtk_drag_begin), app);
    g_signal_connect(drag, "drag-update", G_CALLBACK(on_gtk_drag_update), app);
    g_signal_connect(drag, "drag-end", G_CALLBACK(on_gtk_drag_end), app);
    gtk_widget_add_controller(area, GTK_EVENT_CONTROLLER(drag));
    app->gesture_drag = drag;

    GtkGesture *semantic_pan = gtk_gesture_drag_new();
    GtkGesture *swipe = gtk_gesture_swipe_new();
    g_signal_connect(semantic_pan, "begin", G_CALLBACK(on_native_gesture_begin), app);
    g_signal_connect(semantic_pan, "cancel", G_CALLBACK(on_native_gesture_cancel), app);
    g_signal_connect(semantic_pan, "drag-update", G_CALLBACK(on_native_pan), app);
    gtk_widget_add_controller(area, GTK_EVENT_CONTROLLER(semantic_pan));
    app->gesture_pan = semantic_pan;

    g_signal_connect(swipe, "begin", G_CALLBACK(on_native_gesture_begin), app);
    g_signal_connect(swipe, "cancel", G_CALLBACK(on_native_gesture_cancel), app);
    g_signal_connect(swipe, "swipe", G_CALLBACK(on_native_swipe), app);
    gtk_widget_add_controller(area, GTK_EVENT_CONTROLLER(swipe));
    app->gesture_swipe = swipe;

    gtk_gesture_group(semantic_pan, drag);
    gtk_gesture_group(swipe, drag);

    /* Grouped two-finger pinch-zoom & rotate arena */
    GtkGesture *zoom = gtk_gesture_zoom_new();
    GtkGesture *rotate = gtk_gesture_rotate_new();
    g_signal_connect(zoom, "begin", G_CALLBACK(on_native_gesture_begin), app);
    g_signal_connect(zoom, "cancel", G_CALLBACK(on_native_gesture_cancel), app);
    g_signal_connect(zoom, "scale-changed", G_CALLBACK(on_native_pinch), app);
    gtk_widget_add_controller(area, GTK_EVENT_CONTROLLER(zoom));
    app->gesture_zoom = zoom;

    g_signal_connect(rotate, "begin", G_CALLBACK(on_native_gesture_begin), app);
    g_signal_connect(rotate, "cancel", G_CALLBACK(on_native_gesture_cancel), app);
    g_signal_connect(rotate, "angle-changed", G_CALLBACK(on_native_rotate), app);
    gtk_widget_add_controller(area, GTK_EVENT_CONTROLLER(rotate));
    app->gesture_rotate = rotate;

    gtk_gesture_group(rotate, zoom);

    /* Pointer enter / motion / leave */
    GtkEventController *motion = gtk_event_controller_motion_new();
    g_signal_connect(motion, "enter", G_CALLBACK(on_gtk_enter), app);
    g_signal_connect(motion, "motion", G_CALLBACK(on_gtk_motion), app);
    g_signal_connect(motion, "leave", G_CALLBACK(on_gtk_leave), app);
    gtk_widget_add_controller(area, motion);

    /* Smooth & kinetic scrolling */
    GtkEventController *scroll = gtk_event_controller_scroll_new(
        GTK_EVENT_CONTROLLER_SCROLL_BOTH_AXES | GTK_EVENT_CONTROLLER_SCROLL_KINETIC);
    g_signal_connect(scroll, "scroll-begin", G_CALLBACK(on_gtk_scroll_begin), app);
    g_signal_connect(scroll, "scroll", G_CALLBACK(on_gtk_scroll), app);
    g_signal_connect(scroll, "scroll-end", G_CALLBACK(on_gtk_scroll_end), app);
    g_signal_connect(scroll, "decelerate", G_CALLBACK(on_gtk_scroll_decelerate), app);
    gtk_widget_add_controller(area, scroll);

    /* Keyboard + fallback IME controller */
    GtkEventController *key = gtk_event_controller_key_new();
    app->im_context = gtk_im_multicontext_new();
    if (app->im_context) {
        gtk_im_context_set_client_widget(app->im_context, area);
        gtk_im_context_set_use_preedit(app->im_context, TRUE);
        g_signal_connect(app->im_context, "commit", G_CALLBACK(on_gtk_im_commit), app);
        g_signal_connect(app->im_context, "preedit-start", G_CALLBACK(on_gtk_im_preedit_start), app);
        g_signal_connect(app->im_context, "preedit-changed", G_CALLBACK(on_gtk_im_preedit_changed), app);
        g_signal_connect(app->im_context, "preedit-end", G_CALLBACK(on_gtk_im_preedit_end), app);
        g_signal_connect(app->im_context, "retrieve-surrounding", G_CALLBACK(on_gtk_im_retrieve_surrounding), app);
        g_signal_connect(app->im_context, "delete-surrounding", G_CALLBACK(on_gtk_im_delete_surrounding), app);
        gtk_event_controller_key_set_im_context(GTK_EVENT_CONTROLLER_KEY(key), app->im_context);
    }
    g_signal_connect(key, "key-pressed", G_CALLBACK(on_gtk_key_pressed), app);
    gtk_widget_add_controller(area, key);
}

static void on_gtk_window_destroy(GtkWidget *win, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    if (!app) return;
    GtkSettings *settings = gtk_settings_get_default();
    if (settings) g_signal_handlers_disconnect_by_data(settings, app);
    GdkDisplay *dpy = GTK_IS_WIDGET(win) ? gtk_widget_get_display(win) : gdk_display_get_default();
    GdkSeat *seat = dpy ? gdk_display_get_default_seat(dpy) : NULL;
    if (seat) g_signal_handlers_disconnect_by_data(seat, app);
    if (app->anim_tick_id != 0 && app->drawing_area && GTK_IS_WIDGET(app->drawing_area)) {
        gtk_widget_remove_tick_callback(app->drawing_area, app->anim_tick_id);
        app->anim_tick_id = 0;
    }
    /* GtkWindow::destroy runs after GTK4 has already unparented/disposed its child hierarchy;
     * clear container pointers before freeing our host tables so we never touch disposed widgets. */
    app->drawing_area = NULL;
    app->overlay = NULL;
    app->a11y_fixed = NULL;
    app->native_fixed = NULL;
    app->window = NULL;
    for (size_t i = 0; i < app->native_view_count; i++) {
        app->native_views[i].widget = NULL;
    }
    host_native_inputs_destroy(app);
    host_a11y_destroy(app);
}

static void host_setup_gtk_surface(HostApp *app, GtkWidget *win) {
    app->window = win;
    g_signal_connect(win, "destroy", G_CALLBACK(on_gtk_window_destroy), app);
    GtkWidget *area = gtk_drawing_area_new();
    gtk_widget_set_hexpand(area, TRUE);
    gtk_widget_set_vexpand(area, TRUE);
    gtk_widget_set_focusable(area, TRUE);
    gtk_drawing_area_set_draw_func(GTK_DRAWING_AREA(area), on_gtk_draw, app, NULL);
    g_signal_connect(area, "resize", G_CALLBACK(on_gtk_resize), app);
    app->drawing_area = area;

    GtkSettings *settings = gtk_settings_get_default();
    if (settings) {
        g_signal_connect(settings, "notify::gtk-enable-animations", G_CALLBACK(on_gtk_media_settings_changed), app);
        if (g_object_class_find_property(G_OBJECT_GET_CLASS(settings), "gtk-interface-reduced-motion")) {
            g_signal_connect(settings, "notify::gtk-interface-reduced-motion", G_CALLBACK(on_gtk_media_settings_changed), app);
        }
    }
    GdkSeat *seat = gdk_display_get_default_seat(gtk_widget_get_display(win));
    if (seat) {
        g_signal_connect(seat, "device-added", G_CALLBACK(on_gtk_media_device_changed), app);
        g_signal_connect(seat, "device-removed", G_CALLBACK(on_gtk_media_device_changed), app);
    }
    gtk_refresh_media_environment(app);

    host_attach_gtk_controllers(app, area);

    GtkWidget *overlay = gtk_overlay_new();
    gtk_overlay_set_child(GTK_OVERLAY(overlay), area);
    g_signal_connect(overlay, "get-child-position", G_CALLBACK(on_overlay_get_child_position), app);
    app->overlay = overlay;

    /* Non-targetable child accessible proxies for AT-SPI2 (can_target=FALSE never blocks canvas clicks) */
    GtkWidget *a11y_fixed = gtk_fixed_new();
    gtk_widget_set_can_target(a11y_fixed, FALSE);
    gtk_widget_set_focusable(a11y_fixed, FALSE);
    gtk_overlay_add_overlay(GTK_OVERLAY(overlay), a11y_fixed);
    gtk_overlay_set_measure_overlay(GTK_OVERLAY(overlay), a11y_fixed, FALSE);
    gtk_overlay_set_clip_overlay(GTK_OVERLAY(overlay), a11y_fixed, TRUE);
    app->a11y_fixed = a11y_fixed;
    app->native_fixed = NULL;

    gtk_window_set_child(GTK_WINDOW(win), overlay);

    /* Perform initial layout + native control & a11y tree reconciliation */
    host_layout(app);
    host_a11y_sync_focus(app);
}

static void on_gtk_activate(GtkApplication *gtk_app, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    GtkWidget *win = gtk_application_window_new(gtk_app);
    gtk_window_set_title(GTK_WINDOW(win), app->cfg.title);
    gtk_window_set_default_size(GTK_WINDOW(win), app->cfg.width, app->cfg.height);
    host_setup_gtk_surface(app, win);
    gtk_window_present(GTK_WINDOW(win));
    if (app->inter.focus_id < 0 && app->drawing_area) {
        gtk_widget_grab_focus(app->drawing_area);
    }
#ifdef LP_NATIVE_DEV
    host_dev_watch_start(app);
#endif
}
