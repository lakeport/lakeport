/*
 * Lakeport Desktop (Linux C11) — Pointer, Keyboard, Scroll, Gesture Arena & Fallback IME
 *
 * Included by lakeport_linux_host.c (single-TU compatible).
 */

static int64_t native_milli(HostApp *app, double v);
static LpModifiers native_modifiers(GdkModifierType s);
static int64_t host_event_target(HostApp *app, double x, double y, LpElementEventKind kind);
static int64_t host_key_target(HostApp *app, LpElementEventKind kind);
static void host_deliver_at(HostApp *app, double x, double y, const LpElementEvent *event, uint32_t gen);

static bool host_mirror_is_link(const LpMirrorNode *mn) {
    LpElementContentKind ck = LP_CONTENT_CONTAINER;
    return mn && mn->enabled && mn->element &&
           lp_element_props_kind(mn->element, &ck) && ck == LP_CONTENT_LINK;
}

static const LpLayoutNode *host_enclosing_link(HostApp *app, const LpLayoutNode *hit) {
    for (const LpLayoutNode *n = hit; n; n = n->parent) {
        if (n->id < 0 || !n->enabled) continue;
        LpMirrorNode *mn = lp_mirror_get(host_mirror(app), (uint32_t)n->id);
        if (host_mirror_is_link(mn)) return n;
    }
    return NULL;
}

static bool host_href_is_safe_external(const char *href) {
    if (!href || !href[0]) return false;
    return g_ascii_strncasecmp(href, "http://", 7) == 0 ||
           g_ascii_strncasecmp(href, "https://", 8) == 0 ||
           g_ascii_strncasecmp(href, "mailto:", 7) == 0;
}

static void host_open_external_uri(HostApp *app, const char *href) {
    if (!app || app->cfg.headless || !host_href_is_safe_external(href)) return;
#if GTK_CHECK_VERSION(4, 10, 0)
    GtkUriLauncher *launcher = gtk_uri_launcher_new(href);
    if (launcher) {
        gtk_uri_launcher_launch(launcher,
                                app->window ? GTK_WINDOW(app->window) : NULL,
                                NULL, NULL, NULL);
        g_object_unref(launcher);
    }
#else
    g_app_info_launch_default_for_uri(href, NULL, NULL);
#endif
}

static void on_gtk_enter(GtkEventControllerMotion *ctrl, double x, double y, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    app->pointer_inside = true;
    on_gtk_motion(ctrl, x, y, user_data);
}

static void on_gtk_motion(GtkEventControllerMotion *ctrl, double x, double y, gpointer user_data) {
    (void)ctrl;
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return;
    app->pointer_x = (float)x;
    app->pointer_y = (float)y;
    app->has_pointer = true;
    app->pointer_inside = true;
    const LpLayoutNode *hit = lp_styled_doc_hit_test(host_doc(app), (float)x, (float)y, false);
    if (!app->cfg.headless && app->drawing_area) {
        const char *cname = hit ? lp_cursor_css_name(hit->style.cursor) : NULL;
        if (!cname && hit) {
            if (hit->kind == LP_LN_INPUT && hit->enabled) cname = "text";
            else if (hit->kind == LP_LN_BUTTON && hit->enabled) cname = "pointer";
            else if (host_enclosing_link(app, hit) != NULL) cname = "pointer";
            else cname = "default";
        }
        gtk_widget_set_cursor_from_name(app->drawing_area, cname ? cname : "default");
    }
    int64_t next_hover = hit ? hit->id : -1;
    if (next_hover != app->inter.hover_id) {
        app->inter.hover_id = next_hover;
        host_mark_layout_dirty(app);
        if (app->syncing_layout || app->native_inputs_syncing_focus) {
            host_mark_paint_dirty(app);
        } else {
            host_relayout_and_redraw(app);
        }
    }
}

static void on_gtk_leave(GtkEventControllerMotion *ctrl, gpointer user_data) {
    (void)ctrl;
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return;
    app->pointer_inside = false;
    if (!app->cfg.headless && app->drawing_area) {
        gtk_widget_set_cursor_from_name(app->drawing_area, "default");
    }
    if (app->inter.hover_id != -1) {
        app->inter.hover_id = -1;
        host_mark_layout_dirty(app);
        if (app->syncing_layout || app->native_inputs_syncing_focus) {
            host_mark_paint_dirty(app);
        } else {
            host_relayout_and_redraw(app);
        }
    }
}

static const LpLayoutNode *host_click_target(HostApp *app, double x, double y, const char **out_external_href) {
    if (out_external_href) *out_external_href = NULL;
    for (const LpLayoutNode *node = lp_styled_doc_hit_test(host_doc(app), (float)x, (float)y, false);
         node; node = node->parent) {
        if (node->id < 0 || !node->enabled) continue;
        LpMirrorNode *mounted = lp_mirror_get(host_mirror(app), (uint32_t)node->id);
        if (!mounted || !mounted->element) continue;
        if (lp_element_props_subscribed(mounted->element, LP_EVENT_CLICK)) return node;
        if (host_mirror_is_link(mounted)) {
            const char *href = lp_element_attr(mounted->element, "href");
            if (host_href_is_safe_external(href)) {
                if (out_external_href) *out_external_href = href;
                return node;
            }
        }
    }
    return NULL;
}

static void host_im_sync_focus(HostApp *app, int64_t prev_focus, int64_t next_focus);
static void host_im_update_cursor_location(HostApp *app);
static void host_edit_click_position(HostApp *app, const LpLayoutNode *hit, float x, int n_press);

static void on_gtk_pressed(GtkGestureClick *gesture, int n_press, double x, double y, gpointer user_data) {
    (void)gesture;
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return;
    app->suppress_click = false;
    app->focus_visible = false;
    if (n_press >= 2) {
        app->dblclick_count++;
    }

    const LpLayoutNode *hit = lp_styled_doc_hit_test(host_doc(app), (float)x, (float)y, true);
    int64_t next_focus = (hit && hit->kind == LP_LN_INPUT && hit->enabled) ? hit->id : -1;
    if (next_focus < 0) {
        for (const LpLayoutNode *n = lp_styled_doc_hit_test(host_doc(app), (float)x, (float)y, false);
             n; n = n->parent) {
            LpMirrorNode *m = n->id >= 0 ? lp_mirror_get(host_mirror(app), (uint32_t)n->id) : NULL;
            if (m && m->enabled && m->element &&
                (lp_element_props_subscribed(m->element, LP_EVENT_FOCUS) ||
                 lp_element_props_subscribed(m->element, LP_EVENT_KEY_DOWN) ||
                 lp_element_props_subscribed(m->element, LP_EVENT_KEY_UP))) {
                next_focus = n->id;
                break;
            }
        }
    }

    /* If targeting a mounted native GTK4 input, hand GTK focus directly to it; otherwise drawing_area */
    bool handed_to_native = (!app->cfg.headless && next_focus >= 0 &&
                             host_native_input_is_mounted(app, next_focus) &&
                             host_native_input_focus_node(app, next_focus));
    if (!handed_to_native && app->drawing_area) {
        gtk_widget_grab_focus(app->drawing_area);
    }

    const LpLayoutNode *click_target = host_click_target(app, x, y, NULL);
    int64_t next_active = click_target ? click_target->id : -1;

    int64_t old_focus = app->inter.focus_id;
    uint32_t focus_gen = host_frame_generation(app);
    bool changed = (app->inter.focus_id != next_focus) || (app->inter.active_id != next_active);
    app->inter.focus_id = next_focus;
    app->inter.active_id = next_active;
    if (!handed_to_native && hit && hit->kind == LP_LN_INPUT && hit->enabled && hit->id == next_focus) {
        host_edit_click_position(app, hit, (float)x, n_press);
        changed = true;
    }
    if (old_focus != next_focus) {
        host_im_sync_focus(app, old_focus, next_focus);
        LpElementEvent e = {.kind = LP_EVENT_BLUR};
        if (old_focus >= 0) host_send_element_event(app, (uint32_t)old_focus, focus_gen, &e);
        e.kind = LP_EVENT_FOCUS;
        if (next_focus >= 0) host_send_element_event(app, (uint32_t)next_focus, focus_gen, &e);
        host_process_queued_work(app, false);
    }
    host_im_update_cursor_location(app);
    host_a11y_sync_focus(app);
    if (changed) {
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
}

static void on_gtk_released(GtkGestureClick *gesture, int n_press, double x, double y, gpointer user_data) {
    (void)gesture;
    (void)n_press;
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return;
    int64_t pressed_id = app->inter.active_id;
    app->inter.active_id = -1;

    if (app->suppress_click || app->inter.dragging_id != -1 || app->drag.dragging) {
        app->suppress_click = false;
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return;
    }

    const char *external_href = NULL;
    const LpLayoutNode *hit = host_click_target(app, x, y, &external_href);
    if (hit && (pressed_id == -1 || pressed_id == hit->id)) {
        if (external_href) {
            host_open_external_uri(app, external_href);
        } else {
            host_send_press(app, (uint32_t)hit->id);
            host_process_queued_work(app, false);
        }
    }
    host_mark_layout_dirty(app);
    host_relayout_and_redraw(app);
}

static void on_gtk_secondary_pressed(GtkGestureClick *gesture, int n_press, double x, double y, gpointer user_data) {
    (void)n_press;
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return;
    app->pointer_x = (float)x;
    app->pointer_y = (float)y;
    app->has_pointer = true;
    app->context_menu_count++;

    GdkModifierType state = 0;
    if (gesture) {
        GdkEvent *ev = gtk_event_controller_get_current_event(GTK_EVENT_CONTROLLER(gesture));
        if (ev) state = gdk_event_get_modifier_state(ev);
    }
    LpElementEvent e = {.kind = LP_EVENT_POINTER_DOWN};
    e.data.pointer = (LpPointerData){
        .pointer_id = 1,
        .x = native_milli(app, x),
        .y = native_milli(app, y),
        .buttons = 2u, /* secondary / right button */
        .pressure = 500u,
        .modifiers = native_modifiers(state)
    };
    host_deliver_at(app, x, y, &e, host_frame_generation(app));
}

static void on_gtk_secondary_released(GtkGestureClick *gesture, int n_press, double x, double y, gpointer user_data) {
    (void)n_press;
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return;
    GdkModifierType state = 0;
    if (gesture) {
        GdkEvent *ev = gtk_event_controller_get_current_event(GTK_EVENT_CONTROLLER(gesture));
        if (ev) state = gdk_event_get_modifier_state(ev);
    }
    LpElementEvent e = {.kind = LP_EVENT_POINTER_UP};
    e.data.pointer = (LpPointerData){
        .pointer_id = 1,
        .x = native_milli(app, x),
        .y = native_milli(app, y),
        .buttons = 0u,
        .pressure = 0u,
        .modifiers = native_modifiers(state)
    };
    host_deliver_at(app, x, y, &e, host_frame_generation(app));
}

/* ---- Pointer drag-and-drop: GtkGestureDrag -> LpDragTracker -> Named dragDropId = 2 ----------- */

static const LpLayoutNode *host_find_drag_source(HostApp *app, float x, float y) {
    const LpLayoutNode *raw = lp_styled_doc_hit_test(host_doc(app), x, y, false);
    if (!raw || raw->kind == LP_LN_BUTTON || raw->kind == LP_LN_INPUT) return NULL;
    for (const LpLayoutNode *cur = raw; cur; cur = cur->parent) {
        if (cur->draggable && cur->id >= 0) return cur;
    }
    return NULL;
}

static void host_drag_begin_at(HostApp *app, const LpLayoutNode *src, float x, float y) {
    float vx = 0.0f, vy = 0.0f;
    lp_styled_doc_viewport_origin(src, &vx, &vy);
    lp_drag_begin(&app->drag, src->id, src->drag_payload_id, x, y, vx, vy);
}

static void host_drag_motion(HostApp *app, float x, float y) {
    const LpLayoutNode *dz = lp_styled_doc_hit_drop_zone(host_doc(app), x, y);
    bool restyle = lp_drag_update(&app->drag, x, y, dz ? dz->id : -1, dz ? dz->drop_zone_id : 0u);
    if (!app->drag.dragging) return;
    if (app->gesture_drag) {
        gtk_gesture_set_state(app->gesture_drag, GTK_EVENT_SEQUENCE_CLAIMED);
    }
    app->inter.dragging_id = app->drag.source_id;
    app->inter.active_id = -1;
    app->inter.drop_over_id = app->drag.over_zone_node;
    if (restyle) {
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app); /* [data-dragging] / [data-drag-over] restyle */
    } else {
        host_mark_paint_dirty(app); /* paint-only fast path: ghost follows pointer without layout */
    }
}

static bool host_drag_release(HostApp *app, float x, float y) {
    bool was_dragging = app->drag.dragging;
    const LpLayoutNode *dz = was_dragging ? lp_styled_doc_hit_drop_zone(host_doc(app), x, y) : NULL;
    uint32_t payload_id = 0, zone_id = 0;
    bool dispatch = lp_drag_end(&app->drag, dz ? dz->id : -1, dz ? dz->drop_zone_id : 0u, &payload_id, &zone_id);
    app->inter.dragging_id = -1;
    app->inter.drop_over_id = -1;
    if (was_dragging) app->suppress_click = true;
    if (dispatch) {
        LpByteBuf p;
        lp_buf_init(&p);
        if (lp_codec_encode_drag_drop(payload_id, zone_id, &p)) {
            if (app->cfg.headless || getenv("LAKEPORT_LINUX_TRACE_DND")) {
                fprintf(stderr, "[lakeport-linux] dragDrop dispatch: Named id=%u payload=%u zone=%u\n",
                        (unsigned)LP_NAMED_DRAG_DROP, payload_id, zone_id);
            }
            host_send_named(app, LP_NAMED_DRAG_DROP, p.data, p.len);
            host_process_queued_work(app, app->cfg.headless && app->cfg.flush_effects);
        } else {
            dispatch = false;
        }
        lp_buf_free(&p);
    }
    if (was_dragging) {
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
    return dispatch;
}

static void on_gtk_drag_begin(GtkGestureDrag *gesture, double start_x, double start_y, gpointer user_data) {
    (void)gesture;
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return;
    lp_drag_reset(&app->drag);
    const LpLayoutNode *src = host_find_drag_source(app, (float)start_x, (float)start_y);
    if (src) host_drag_begin_at(app, src, (float)start_x, (float)start_y);
}

static void on_gtk_drag_update(GtkGestureDrag *gesture, double offset_x, double offset_y, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return;
    if (!app->drag.candidate) return;
    double sx = 0.0, sy = 0.0;
    gtk_gesture_drag_get_start_point(gesture, &sx, &sy);
    host_drag_motion(app, (float)(sx + offset_x), (float)(sy + offset_y));
}

static void on_gtk_drag_end(GtkGestureDrag *gesture, double offset_x, double offset_y, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return;
    if (!app->drag.candidate) return;
    double sx = 0.0, sy = 0.0;
    gtk_gesture_drag_get_start_point(gesture, &sx, &sy);
    host_drag_release(app, (float)(sx + offset_x), (float)(sy + offset_y));
}

/* ---- Smooth & Kinetic Scrolling (routed through scroll-only fast path) ------------------------ */

static void host_scroll_apply_and_notify(HostApp *app, const LpLayoutNode *sc, float nx, float ny) {
    if (!sc) return;
    int64_t sc_id = sc->id;
    float old_x = sc->scroll_offset_x, old_y = sc->scroll_offset_y;
    uint32_t gen_before = app->mirror.generation;
    bool notified_mutation = false;

    host_apply_scroll_fast_path(app, sc_id, nx, ny);

    if (sc_id >= 0 && (old_x != nx || old_y != ny)) {
        LpMirrorNode *node = lp_mirror_get(host_mirror(app), (uint32_t)sc_id);
        if (node && node->element && lp_element_props_subscribed(node->element, LP_EVENT_SCROLL)) {
            LpElementEvent event = {.kind = LP_EVENT_SCROLL};
            event.data.scroll.x = native_milli(app, nx);
            event.data.scroll.y = native_milli(app, ny);
            event.data.scroll.delta_x = native_milli(app, nx - old_x);
            event.data.scroll.delta_y = native_milli(app, ny - old_y);
            uint32_t id = (uint32_t)sc_id, gen = host_frame_generation(app);
            if (!app->terminal && host_send_element_event(app, id, gen, &event)) {
                host_process_queued_work(app, false);
                if (app->mirror.generation != gen_before) {
                    notified_mutation = true;
                }
            }
        }
    }
    if (notified_mutation) {
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
}

static void host_smooth_scroll_stop(HostApp *app) {
    if (app->smooth_scroll_timer_id != 0) {
        g_source_remove(app->smooth_scroll_timer_id);
        app->smooth_scroll_timer_id = 0;
    }
    app->smooth_scroll_vx = 0.0f;
    app->smooth_scroll_vy = 0.0f;
    app->smooth_scroll_use_target = false;
}

static gboolean on_smooth_scroll_tick(gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    if (app->terminal) {
        app->smooth_scroll_timer_id = 0;
        return G_SOURCE_REMOVE;
    }
    HOST_READ(app);
    if (!host_reader.held) {
        app->smooth_scroll_timer_id = 0;
        return G_SOURCE_REMOVE;
    }
    const LpLayoutNode *sc = lp_styled_doc_find_by_id(host_doc(app), app->smooth_scroll_node);
    if (!sc) {
        app->smooth_scroll_timer_id = 0;
        return G_SOURCE_REMOVE;
    }
    float cur_x = sc->scroll_offset_x, cur_y = sc->scroll_offset_y;
    float max_x = fmaxf(0.0f, sc->scroll_width - sc->width);
    float max_y = fmaxf(0.0f, sc->scroll_height - sc->height);
    if (app->smooth_scroll_use_target) {
        float dx = app->smooth_scroll_target_x - cur_x;
        float dy = app->smooth_scroll_target_y - cur_y;
        if (fabsf(dx) < 0.75f && fabsf(dy) < 0.75f) {
            float fx = fminf(max_x, fmaxf(0.0f, app->smooth_scroll_target_x));
            float fy = fminf(max_y, fmaxf(0.0f, app->smooth_scroll_target_y));
            float sx = fx, sy = fy;
            if (lp_scroll_snap_resolve(sc, cur_x, cur_y, fx, fy, &sx, &sy)) {
                fx = sx;
                fy = sy;
            }
            host_scroll_apply_and_notify(app, sc, fx, fy);
            app->smooth_scroll_timer_id = 0;
            app->smooth_scroll_use_target = false;
            return G_SOURCE_REMOVE;
        }
        float nx = fminf(max_x, fmaxf(0.0f, cur_x + dx * 0.35f));
        float ny = fminf(max_y, fmaxf(0.0f, cur_y + dy * 0.35f));
        host_scroll_apply_and_notify(app, sc, nx, ny);
        return G_SOURCE_CONTINUE;
    }
    /* Kinetic deceleration (pixels/sec -> step over 16ms frame) */
    const float dt = 0.016f;
    float step_x = app->smooth_scroll_vx * dt;
    float step_y = app->smooth_scroll_vy * dt;
    float nx = fminf(max_x, fmaxf(0.0f, cur_x + step_x));
    float ny = fminf(max_y, fmaxf(0.0f, cur_y + step_y));
    app->smooth_scroll_vx *= 0.90f;
    app->smooth_scroll_vy *= 0.90f;
    if (nx == cur_x) app->smooth_scroll_vx = 0.0f;
    if (ny == cur_y) app->smooth_scroll_vy = 0.0f;
    bool done = (fabsf(app->smooth_scroll_vx) < 12.0f && fabsf(app->smooth_scroll_vy) < 12.0f);
    if (done) {
        float sx = nx, sy = ny;
        if (lp_scroll_snap_resolve(sc, cur_x, cur_y, nx, ny, &sx, &sy)) {
            nx = sx;
            ny = sy;
        }
    }
    if (nx != cur_x || ny != cur_y) {
        host_scroll_apply_and_notify(app, sc, nx, ny);
    }
    if (done) {
        app->smooth_scroll_timer_id = 0;
        app->smooth_scroll_vx = 0.0f;
        app->smooth_scroll_vy = 0.0f;
        return G_SOURCE_REMOVE;
    }
    return G_SOURCE_CONTINUE;
}

static void on_gtk_scroll_begin(GtkEventControllerScroll *ctrl, gpointer user_data) {
    (void)ctrl;
    host_smooth_scroll_stop((HostApp *)user_data);
}

static void on_gtk_scroll_end(GtkEventControllerScroll *ctrl, gpointer user_data) {
    (void)ctrl;
    HostApp *app = (HostApp *)user_data;
    if (app->smooth_scroll_timer_id != 0) return;
    HOST_READ(app);
    if (!host_reader.held) return;
    float px = app->has_pointer ? app->pointer_x : app->vp.width_px * 0.5f;
    float py = app->has_pointer ? app->pointer_y : app->vp.height_px * 0.5f;
    const LpLayoutNode *sc = lp_styled_doc_hit_scroll_container(host_doc(app), px, py);
    if (!sc) return;
    float sx = sc->scroll_offset_x, sy = sc->scroll_offset_y;
    if (lp_scroll_snap_resolve(sc, sc->scroll_offset_x, sc->scroll_offset_y,
                               sc->scroll_offset_x, sc->scroll_offset_y, &sx, &sy)) {
        if (fabsf(sx - sc->scroll_offset_x) > 0.5f || fabsf(sy - sc->scroll_offset_y) > 0.5f) {
            host_scroll_apply_and_notify(app, sc, sx, sy);
        }
    }
}

static void on_gtk_scroll_decelerate(GtkEventControllerScroll *ctrl, double vel_x, double vel_y, gpointer user_data) {
    (void)ctrl;
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return;
    if (!isfinite(vel_x) || !isfinite(vel_y)) return;
    if (fabs(vel_x) < 12.0 && fabs(vel_y) < 12.0) return;
    float px = app->has_pointer ? app->pointer_x : app->vp.width_px * 0.5f;
    float py = app->has_pointer ? app->pointer_y : app->vp.height_px * 0.5f;
    const LpLayoutNode *sc = lp_styled_doc_hit_scroll_container(host_doc(app), px, py);
    if (!sc) return;
    app->smooth_scroll_node = sc->id;
    app->smooth_scroll_vx = (float)vel_x;
    app->smooth_scroll_vy = (float)vel_y;
    app->smooth_scroll_use_target = false;
    if (!app->cfg.headless && app->smooth_scroll_timer_id == 0) {
        app->smooth_scroll_timer_id = g_timeout_add(16, on_smooth_scroll_tick, app);
    }
}

static gboolean on_gtk_scroll(GtkEventControllerScroll *ctrl, double dx, double dy, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return FALSE;
    if (!isfinite(dx) || !isfinite(dy)) {
        app->terminal = true;
        snprintf(app->terminal_msg, sizeof(app->terminal_msg), "invalid scroll delta");
        return FALSE;
    }
    float px = app->has_pointer ? app->pointer_x : app->vp.width_px * 0.5f;
    float py = app->has_pointer ? app->pointer_y : app->vp.height_px * 0.5f;
    bool is_surface = false;
    float scale = 36.0f;
#if GTK_CHECK_VERSION(4, 8, 0)
    if (ctrl && gtk_event_controller_scroll_get_unit(ctrl) == GDK_SCROLL_UNIT_SURFACE) {
        is_surface = true;
        scale = 1.0f;
    }
#else
    (void)ctrl;
#endif
    float delta_x = (float)dx * scale;
    float delta_y = (float)dy * scale;
    float nx = 0.0f, ny = 0.0f;
    const LpLayoutNode *sc = lp_scroll_chain_step(host_doc(app), px, py, delta_x, delta_y, &nx, &ny);
    if (!sc) {
        return lp_styled_doc_hit_scroll_container(host_doc(app), px, py) != NULL ? TRUE : FALSE;
    }
    if (!is_surface && !app->cfg.headless && app->drawing_area) {
        float max_x = fmaxf(0.0f, sc->scroll_width - sc->width);
        float max_y = fmaxf(0.0f, sc->scroll_height - sc->height);
        if (!app->smooth_scroll_use_target || app->smooth_scroll_node != sc->id) {
            app->smooth_scroll_node = sc->id;
            app->smooth_scroll_target_x = nx;
            app->smooth_scroll_target_y = ny;
        } else {
            app->smooth_scroll_target_x = fminf(max_x, fmaxf(0.0f, app->smooth_scroll_target_x + delta_x));
            app->smooth_scroll_target_y = fminf(max_y, fmaxf(0.0f, app->smooth_scroll_target_y + delta_y));
        }
        app->smooth_scroll_use_target = true;
        if (app->smooth_scroll_timer_id == 0) {
            app->smooth_scroll_timer_id = g_timeout_add(16, on_smooth_scroll_tick, app);
        }
        float step_x = sc->scroll_offset_x + (app->smooth_scroll_target_x - sc->scroll_offset_x) * 0.35f;
        float step_y = sc->scroll_offset_y + (app->smooth_scroll_target_y - sc->scroll_offset_y) * 0.35f;
        host_scroll_apply_and_notify(app, sc, step_x, step_y);
        return TRUE;
    }
    host_smooth_scroll_stop(app);
    host_scroll_apply_and_notify(app, sc, nx, ny);
    return TRUE;
}

/* ---- Headless/Fallback UTF-8 Caret, Selection, Word Navigation, Clipboard & IME -------------- */

static size_t utf8_clamp_boundary(const char *s, size_t off) {
    size_t n = strlen(s);
    if (off >= n) return n;
    while (off > 0 && ((unsigned char)s[off] & 0xC0u) == 0x80u) off--;
    return off;
}

static size_t utf8_prev_char(const char *s, size_t off) {
    off = utf8_clamp_boundary(s, off);
    if (off == 0) return 0;
    off--;
    while (off > 0 && ((unsigned char)s[off] & 0xC0u) == 0x80u) off--;
    return off;
}

static size_t utf8_next_char(const char *s, size_t off) {
    size_t n = strlen(s);
    off = utf8_clamp_boundary(s, off);
    if (off >= n) return n;
    off++;
    while (off < n && ((unsigned char)s[off] & 0xC0u) == 0x80u) off++;
    return off;
}

static bool ascii_is_word_byte(unsigned char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
           (c >= '0' && c <= '9') || c == '_' || c >= 0x80u;
}

static size_t utf8_prev_word(const char *s, size_t off) {
    off = utf8_clamp_boundary(s, off);
    while (off > 0 && !ascii_is_word_byte((unsigned char)s[utf8_prev_char(s, off)])) {
        off = utf8_prev_char(s, off);
    }
    while (off > 0 && ascii_is_word_byte((unsigned char)s[utf8_prev_char(s, off)])) {
        off = utf8_prev_char(s, off);
    }
    return off;
}

static size_t utf8_next_word(const char *s, size_t off) {
    size_t n = strlen(s);
    off = utf8_clamp_boundary(s, off);
    while (off < n && ascii_is_word_byte((unsigned char)s[off])) {
        off = utf8_next_char(s, off);
    }
    while (off < n && !ascii_is_word_byte((unsigned char)s[off])) {
        off = utf8_next_char(s, off);
    }
    return off;
}

static void host_edit_sync_for_node(HostApp *app, int64_t node_id, const char *val) {
    size_t n = strlen(val);
    if (!app->edit_cursor_init || app->edit_node_id != node_id || app->edit_last_len != n) {
        app->edit_node_id = node_id;
        app->edit_cursor = n;
        app->edit_anchor = n;
        app->edit_last_len = n;
        app->edit_cursor_init = true;
    } else {
        app->edit_cursor = utf8_clamp_boundary(val, app->edit_cursor);
        app->edit_anchor = utf8_clamp_boundary(val, app->edit_anchor);
    }
}

static void host_edit_click_position(HostApp *app, const LpLayoutNode *hit, float x, int n_press) {
    if (!hit || hit->kind != LP_LN_INPUT) return;
    const char *val = hit->text ? hit->text : "";
    size_t n = strlen(val);
    app->edit_node_id = hit->id;
    app->edit_last_len = n;
    app->edit_cursor_init = true;
    if (n_press >= 2) {
        app->edit_anchor = 0;
        app->edit_cursor = n;
        return;
    }
    if (hit->multiline || n == 0 || !app->measurer) {
        app->edit_anchor = n;
        app->edit_cursor = n;
        return;
    }
    float vx = 0.0f, vy = 0.0f;
    lp_styled_doc_viewport_origin(hit, &vx, &vy);
    float local_x = fmaxf(0.0f, x - (vx + hit->pad_left));
    size_t best_off = n;
    float best_dist = 1e9f;
    size_t off = 0;
    for (;;) {
        float w = 0.0f;
        if (off > 0) {
            char *prefix = strndup(val, off);
            if (prefix) {
                LpTextMetrics m = {0};
                lp_measurer_measure(app->measurer, prefix, &hit->style, INFINITY, 0, &m);
                w = m.width;
                free(prefix);
            }
        }
        float d = fabsf(w - local_x);
        if (d < best_dist) {
            best_dist = d;
            best_off = off;
        }
        if (off >= n) break;
        off = utf8_next_char(val, off);
    }
    app->edit_anchor = best_off;
    app->edit_cursor = best_off;
}

static bool host_edit_replace_range(HostApp *app, LpMirrorNode *mn,
                                    size_t from, size_t to,
                                    const char *insert, size_t insert_len) {
    if (!mn || mn->kind != LP_NODE_INPUT || !mn->enabled || host_input_is_readonly(mn)) return false;
    const char *cur = mn->value ? mn->value : "";
    size_t cur_len = strlen(cur);
    if (from > cur_len) from = cur_len;
    if (to > cur_len) to = cur_len;
    if (from > to) {
        size_t tmp = from;
        from = to;
        to = tmp;
    }
    size_t new_len = cur_len - (to - from) + insert_len;
    char *buf = malloc(new_len + 1);
    if (!buf) return false;
    memcpy(buf, cur, from);
    if (insert_len > 0 && insert) memcpy(buf + from, insert, insert_len);
    memcpy(buf + from + insert_len, cur + to, cur_len - to);
    buf[new_len] = '\0';
    uint32_t id = mn->id;
    size_t next_pos = from + insert_len;
    bool ok = host_send_input(app, id, buf);
    free(buf);
    if (!ok) return false;
    host_process_queued_work(app, false);
    LpMirrorNode *after = lp_mirror_get(&app->mirror, id);
    if (after && after->kind == LP_NODE_INPUT) {
        const char *av = after->value ? after->value : "";
        size_t alen = strlen(av);
        app->edit_node_id = (int64_t)id;
        app->edit_cursor_init = true;
        if (alen == new_len) {
            app->edit_cursor = next_pos;
            app->edit_anchor = next_pos;
        } else {
            app->edit_cursor = alen;
            app->edit_anchor = alen;
        }
        app->edit_last_len = alen;
    }
    host_mark_layout_dirty(app);
    host_relayout_and_redraw(app);
    host_im_update_cursor_location(app);
    host_a11y_sync_focus(app);
    return true;
}

static void host_im_clear_preedit(HostApp *app) {
    free(app->ime_preedit);
    app->ime_preedit = NULL;
    app->ime_preedit_cursor = 0;
    app->ime_composing = false;
}

static void host_im_update_cursor_location(HostApp *app) {
    if (!app->im_context || app->cfg.headless || app->inter.focus_id < 0 || !app->measurer) return;
    if (host_native_input_is_mounted(app, app->inter.focus_id)) return;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), app->inter.focus_id);
    if (!n || n->kind != LP_LN_INPUT) return;
    float vx = 0.0f, vy = 0.0f;
    lp_styled_doc_viewport_origin(n, &vx, &vy);
    const char *val = n->text ? n->text : "";
    size_t val_len = strlen(val);
    size_t cur_off = (app->edit_cursor_init && app->edit_node_id == n->id && app->edit_last_len == val_len)
                         ? (app->edit_cursor <= val_len ? app->edit_cursor : val_len)
                         : val_len;
    LpTextMetrics tm = {0};
    if (cur_off > 0) {
        char *prefix = strndup(val, cur_off);
        if (prefix) {
            lp_measurer_measure(app->measurer, prefix, &n->style,
                                n->multiline ? fmaxf(0.0f, n->width - n->pad_left - n->pad_right) : INFINITY, 0, &tm);
            free(prefix);
        }
    }
    float lh = lp_measurer_line_height(app->measurer, &n->style);
    float ch = fmaxf(0.0f, n->height - n->error_height - n->pad_top - n->pad_bottom);
    float cy = n->multiline ? n->pad_top : (n->pad_top + fmaxf(0.0f, (ch - lh) * 0.5f));
    GdkRectangle rect = {
        .x = (int)lrintf(vx + n->pad_left + tm.width),
        .y = (int)lrintf(vy + cy),
        .width = 2,
        .height = (int)lrintf(fmaxf(12.0f, lh))
    };
    gtk_im_context_set_cursor_location(app->im_context, &rect);
}

static void host_im_sync_focus(HostApp *app, int64_t prev_focus, int64_t next_focus) {
    if (prev_focus != next_focus) {
        host_im_clear_preedit(app);
    }
    if (!app->im_context || app->cfg.headless) return;
    LpMirrorNode *next_mn = next_focus >= 0 ? lp_mirror_get(host_mirror(app), (uint32_t)next_focus) : NULL;
    bool next_is_fallback_input = (next_mn && next_mn->kind == LP_NODE_INPUT && next_mn->enabled &&
                                   !host_native_input_is_mounted(app, next_focus));
    if (prev_focus >= 0 && (!next_is_fallback_input || prev_focus != next_focus)) {
        gtk_im_context_reset(app->im_context);
        gtk_im_context_focus_out(app->im_context);
    }
    if (next_is_fallback_input) {
        GtkInputPurpose purpose = host_input_purpose(next_mn);
        g_object_set(app->im_context, "input-purpose", purpose, NULL);
        gtk_im_context_focus_in(app->im_context);
        host_im_update_cursor_location(app);
    }
}

#ifdef LP_NATIVE_DEV
static gboolean host_dev_poll(gpointer data);
static void host_hmr_resume_if_deferred(HostApp *app) {
    if (app && app->dev_hmr_deferred && !host_hmr_ime_active(app) && app->cfg.dev_manifest) {
        app->dev_hmr_deferred = false;
        host_dev_poll(app);
    }
}
#endif

static void host_edit_insert_sanitized(HostApp *app, LpMirrorNode *mn, const char *str, bool multiline) {
    if (!mn || !str || !*str) return;
    const char *cur = mn->value ? mn->value : "";
    host_edit_sync_for_node(app, mn->id, cur);
    host_im_clear_preedit(app);

    size_t slen = strlen(str);
    char *sanitized = NULL;
    const char *ins = str;
    size_t ins_len = slen;
    if (!multiline && (memchr(str, '\n', slen) || memchr(str, '\r', slen))) {
        sanitized = malloc(slen + 1);
        if (!sanitized) return;
        size_t o = 0;
        for (size_t i = 0; i < slen; i++) {
            if (str[i] != '\n' && str[i] != '\r') sanitized[o++] = str[i];
        }
        sanitized[o] = '\0';
        ins = sanitized;
        ins_len = o;
    }
    size_t lo = app->edit_cursor < app->edit_anchor ? app->edit_cursor : app->edit_anchor;
    size_t hi = app->edit_cursor < app->edit_anchor ? app->edit_anchor : app->edit_cursor;
    host_edit_replace_range(app, mn, lo, hi, ins, ins_len);
    free(sanitized);
}

static void on_gtk_im_commit(GtkIMContext *ctx, const char *str, gpointer user_data) {
    (void)ctx;
    HostApp *app = (HostApp *)user_data;
    if (!str || !*str) return;
    {
        HOST_READ(app);
        if (!host_reader.held) return;
        if (app->inter.focus_id < 0) return;
        if (!app->cfg.headless && host_native_input_is_mounted(app, app->inter.focus_id)) return;
        LpMirrorNode *mn = lp_mirror_get(host_mirror(app), (uint32_t)app->inter.focus_id);
        if (!mn || mn->kind != LP_NODE_INPUT || !mn->enabled) return;
        bool multiline = mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                                       mn->style->tag_kind == LP_TAG_KIND_TEXTAREA);
        host_edit_insert_sanitized(app, mn, str, multiline);
    }
#ifdef LP_NATIVE_DEV
    host_hmr_resume_if_deferred(app);
#endif
}

static void on_gtk_im_preedit_start(GtkIMContext *ctx, gpointer user_data) {
    (void)ctx;
    HostApp *app = (HostApp *)user_data;
    app->ime_composing = true;
}

static void on_gtk_im_preedit_changed(GtkIMContext *ctx, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    if (!ctx) return;
    gchar *preedit = NULL;
    PangoAttrList *attrs = NULL;
    gint cursor_pos = 0;
    gtk_im_context_get_preedit_string(ctx, &preedit, &attrs, &cursor_pos);
    free(app->ime_preedit);
    app->ime_preedit = (preedit && *preedit) ? strdup(preedit) : NULL;
    app->ime_preedit_cursor = cursor_pos;
    app->ime_composing = (app->ime_preedit != NULL);
    g_free(preedit);
    if (attrs) pango_attr_list_unref(attrs);
    host_mark_paint_dirty(app);
}

static void on_gtk_im_preedit_end(GtkIMContext *ctx, gpointer user_data) {
    (void)ctx;
    HostApp *app = (HostApp *)user_data;
    host_im_clear_preedit(app);
#ifdef LP_NATIVE_DEV
    host_hmr_resume_if_deferred(app);
#endif
    host_mark_paint_dirty(app);
}

static gboolean on_gtk_im_retrieve_surrounding(GtkIMContext *ctx, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return FALSE;
    if (app->inter.focus_id < 0) return FALSE;
    LpMirrorNode *mn = lp_mirror_get(host_mirror(app), (uint32_t)app->inter.focus_id);
    if (!mn || mn->kind != LP_NODE_INPUT || !mn->enabled || host_input_is_password(mn)) return FALSE;
    const char *cur = mn->value ? mn->value : "";
    host_edit_sync_for_node(app, mn->id, cur);
    gtk_im_context_set_surrounding_with_selection(ctx, cur, (int)strlen(cur),
                                                  (int)app->edit_cursor, (int)app->edit_anchor);
    return TRUE;
}

static gboolean on_gtk_im_delete_surrounding(GtkIMContext *ctx, gint offset, gint n_chars, gpointer user_data) {
    (void)ctx;
    HostApp *app = (HostApp *)user_data;
    if (n_chars <= 0) return FALSE;
    HOST_READ(app);
    if (!host_reader.held) return FALSE;
    if (app->inter.focus_id < 0) return FALSE;
    LpMirrorNode *mn = lp_mirror_get(host_mirror(app), (uint32_t)app->inter.focus_id);
    if (!mn || mn->kind != LP_NODE_INPUT || !mn->enabled || host_input_is_readonly(mn)) return FALSE;
    const char *cur = mn->value ? mn->value : "";
    host_edit_sync_for_node(app, mn->id, cur);
    size_t start = app->edit_cursor;
    if (offset < 0) {
        for (gint i = 0; i < -offset && start > 0; i++) start = utf8_prev_char(cur, start);
    } else {
        for (gint i = 0; i < offset; i++) start = utf8_next_char(cur, start);
    }
    size_t end = start;
    for (gint i = 0; i < n_chars; i++) end = utf8_next_char(cur, end);
    return host_edit_replace_range(app, mn, start, end, "", 0) ? TRUE : FALSE;
}

static void on_gtk_clipboard_paste_ready(GObject *source, GAsyncResult *res, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    GError *err = NULL;
    char *text = gdk_clipboard_read_text_finish(GDK_CLIPBOARD(source), res, &err);
    if (err) g_error_free(err);
    if (!text) return;
    if (!app->terminal && *text) {
        on_gtk_im_commit(app->im_context, text, app);
    }
    g_free(text);
}

static gboolean on_gtk_key_pressed(GtkEventControllerKey *ctrl,
                                   guint keyval,
                                   guint keycode,
                                   GdkModifierType state,
                                   gpointer user_data) {
    (void)ctrl;
    (void)keycode;
    HostApp *app = (HostApp *)user_data;
    HOST_READ(app);
    if (!host_reader.held) return FALSE;

    if ((state & GDK_ALT_MASK) && keyval == GDK_KEY_Left && host_doc(app)->can_go_back) {
        LpByteBuf p;
        lp_buf_init(&p);
        if (lp_codec_encode_back(&p)) {
            host_send_named(app, LP_NAMED_BACK, p.data, p.len);
            host_process_queued_work(app, false);
            host_mark_layout_dirty(app);
            host_relayout_and_redraw(app);
        }
        lp_buf_free(&p);
        return TRUE;
    }

    /* Tab / Shift+Tab keyboard focus traversal across all focusable elements */
    if ((keyval == GDK_KEY_Tab || keyval == GDK_KEY_ISO_Left_Tab) &&
        !(state & (GDK_CONTROL_MASK | GDK_ALT_MASK | GDK_SUPER_MASK))) {
        bool backward = (keyval == GDK_KEY_ISO_Left_Tab) || ((state & GDK_SHIFT_MASK) != 0);
        return host_focus_step(app, backward) ? TRUE : FALSE;
    }

    if (app->inter.focus_id < 0) return FALSE;
    LpMirrorNode *mn = lp_mirror_get(host_mirror(app), (uint32_t)app->inter.focus_id);
    if (!mn || !mn->enabled) return FALSE;

    /* Keyboard activation (Enter / Space) for non-input focused interactive elements (buttons, links, checkboxes) */
    if (mn->kind != LP_NODE_INPUT) {
        if (keyval == GDK_KEY_Escape) {
            int64_t prev = app->inter.focus_id;
            uint32_t gen = host_frame_generation(app);
            app->inter.focus_id = -1;
            app->focus_visible = false;
            LpElementEvent ev = {.kind = LP_EVENT_BLUR};
            if (prev >= 0) host_send_element_event(app, (uint32_t)prev, gen, &ev);
            host_process_queued_work(app, false);
            host_a11y_sync_focus(app);
            host_mark_layout_dirty(app);
            host_relayout_and_redraw(app);
            return TRUE;
        }
        if ((keyval == GDK_KEY_Return || keyval == GDK_KEY_KP_Enter || keyval == GDK_KEY_space) &&
            !(state & (GDK_CONTROL_MASK | GDK_ALT_MASK | GDK_SUPER_MASK))) {
            bool is_link = host_mirror_is_link(mn);
            if (is_link && keyval == GDK_KEY_space) {
                return FALSE;
            }
            if (mn->element && lp_element_props_subscribed(mn->element, LP_EVENT_CLICK)) {
                host_send_press(app, mn->id);
                host_process_queued_work(app, false);
                host_mark_layout_dirty(app);
                host_relayout_and_redraw(app);
                return TRUE;
            }
            if (is_link) {
                const char *href = lp_element_attr(mn->element, "href");
                if (host_href_is_safe_external(href)) {
                    host_open_external_uri(app, href);
                    return TRUE;
                }
            }
        }
        return FALSE;
    }

    /* When a real native GTK4 text widget is mounted in interactive mode, let GTK handle text editing */
    if (!app->cfg.headless && host_native_input_is_mounted(app, mn->id)) {
        return FALSE;
    }

    if (keyval == GDK_KEY_Escape) {
        int64_t prev = app->inter.focus_id;
        app->inter.focus_id = -1;
        app->focus_visible = false;
        host_im_sync_focus(app, prev, -1);
        host_a11y_sync_focus(app);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return TRUE;
    }

    bool multiline = mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                                   mn->style->tag_kind == LP_TAG_KIND_TEXTAREA);
    const char *cur = mn->value ? mn->value : "";
    size_t cur_len = strlen(cur);
    host_edit_sync_for_node(app, mn->id, cur);
    size_t sel_lo = app->edit_cursor < app->edit_anchor ? app->edit_cursor : app->edit_anchor;
    size_t sel_hi = app->edit_cursor < app->edit_anchor ? app->edit_anchor : app->edit_cursor;
    bool has_sel = sel_lo < sel_hi;
    bool shift = (state & GDK_SHIFT_MASK) != 0;
    bool ctrl_mod = (state & GDK_CONTROL_MASK) != 0;

    if (ctrl_mod && !(state & (GDK_ALT_MASK | GDK_SUPER_MASK))) {
        guint lower = gdk_keyval_to_lower(keyval);
        if (lower == GDK_KEY_a) {
            app->edit_anchor = 0;
            app->edit_cursor = cur_len;
            host_mark_paint_dirty(app);
            host_im_update_cursor_location(app);
            return TRUE;
        }
        if (lower == GDK_KEY_c || lower == GDK_KEY_x) {
            if (host_input_is_password(mn)) {
                return TRUE;
            }
            if (has_sel) {
                char *clip = strndup(cur + sel_lo, sel_hi - sel_lo);
                if (clip) {
                    free(app->clipboard_buf);
                    app->clipboard_buf = clip;
                    if (!app->cfg.headless && app->drawing_area) {
                        GdkClipboard *cb = gtk_widget_get_clipboard(app->drawing_area);
                        if (cb) gdk_clipboard_set_text(cb, clip);
                    }
                    if (lower == GDK_KEY_x) {
                        host_edit_replace_range(app, mn, sel_lo, sel_hi, "", 0);
                    }
                }
            }
            return TRUE;
        }
        if (lower == GDK_KEY_v) {
            if (!app->cfg.headless && app->drawing_area) {
                GdkClipboard *cb = gtk_widget_get_clipboard(app->drawing_area);
                if (cb) {
                    gdk_clipboard_read_text_async(cb, NULL, on_gtk_clipboard_paste_ready, app);
                    return TRUE;
                }
            }
            if (app->clipboard_buf && *app->clipboard_buf) {
                host_edit_insert_sanitized(app, mn, app->clipboard_buf, multiline);
            }
            return TRUE;
        }
    }

    if (keyval == GDK_KEY_Left || keyval == GDK_KEY_Right ||
        keyval == GDK_KEY_Home || keyval == GDK_KEY_End) {
        size_t next = app->edit_cursor;
        if (keyval == GDK_KEY_Home) {
            next = 0;
        } else if (keyval == GDK_KEY_End) {
            next = cur_len;
        } else if (keyval == GDK_KEY_Left) {
            if (has_sel && !shift) next = sel_lo;
            else next = ctrl_mod ? utf8_prev_word(cur, app->edit_cursor) : utf8_prev_char(cur, app->edit_cursor);
        } else if (keyval == GDK_KEY_Right) {
            if (has_sel && !shift) next = sel_hi;
            else next = ctrl_mod ? utf8_next_word(cur, app->edit_cursor) : utf8_next_char(cur, app->edit_cursor);
        }
        app->edit_cursor = next;
        if (!shift) app->edit_anchor = next;
        host_im_update_cursor_location(app);
        host_mark_paint_dirty(app);
        return TRUE;
    }

    if (keyval == GDK_KEY_BackSpace) {
        if (has_sel) {
            return host_edit_replace_range(app, mn, sel_lo, sel_hi, "", 0) ? TRUE : FALSE;
        }
        size_t from = ctrl_mod ? utf8_prev_word(cur, app->edit_cursor) : utf8_prev_char(cur, app->edit_cursor);
        return host_edit_replace_range(app, mn, from, app->edit_cursor, "", 0) ? TRUE : FALSE;
    }

    if (keyval == GDK_KEY_Delete || keyval == GDK_KEY_KP_Delete) {
        if (has_sel) {
            return host_edit_replace_range(app, mn, sel_lo, sel_hi, "", 0) ? TRUE : FALSE;
        }
        size_t to = ctrl_mod ? utf8_next_word(cur, app->edit_cursor) : utf8_next_char(cur, app->edit_cursor);
        if (to == app->edit_cursor) return TRUE;
        return host_edit_replace_range(app, mn, app->edit_cursor, to, "", 0) ? TRUE : FALSE;
    }

    if (keyval == GDK_KEY_Return || keyval == GDK_KEY_KP_Enter) {
        if (multiline) {
            return host_edit_replace_range(app, mn, sel_lo, sel_hi, "\n", 1) ? TRUE : FALSE;
        }
        uint32_t id = mn->id;
        host_native_input_dispatch_submit(app, id);
        int64_t prev = app->inter.focus_id;
        app->inter.focus_id = -1;
        host_im_sync_focus(app, prev, -1);
        host_a11y_sync_focus(app);
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return TRUE;
    }

    if (state & (GDK_CONTROL_MASK | GDK_ALT_MASK | GDK_SUPER_MASK)) return FALSE;

    guint32 cp = gdk_keyval_to_unicode(keyval);
    if (cp >= 0x20u && cp != 0x7Fu) {
        char u8[8] = {0};
        int ulen = g_unichar_to_utf8(cp, u8);
        if (ulen > 0) {
            return host_edit_replace_range(app, mn, sel_lo, sel_hi, u8, (size_t)ulen) ? TRUE : FALSE;
        }
    }
    return FALSE;
}

/* ---- Canonical Element Event Delivery & Gesture Arena Callbacks ------------------------------- */

static int64_t host_event_target(HostApp *app, double x, double y, LpElementEventKind kind) {
    const LpLayoutNode *n = lp_styled_doc_hit_test(host_doc(app), (float)x, (float)y, false);
    if (!n) n = lp_styled_doc_hit_scroll_container(host_doc(app), (float)x, (float)y);
    for (; n; n = n->parent) {
        if (n->id < 0 || !n->enabled) continue;
        LpMirrorNode *m = lp_mirror_get(host_mirror(app), (uint32_t)n->id);
        if (m && m->enabled && m->element && lp_element_props_subscribed(m->element, kind)) return n->id;
    }
    return -1;
}

static int64_t host_root_key_target(HostApp *app, LpElementEventKind kind) {
    const LpViewMirror *mirror = host_mirror(app);
    if (!mirror || mirror->root_count == 0 || mirror->count == 0) return -1;
    uint32_t *queue = (uint32_t *)malloc(mirror->count * sizeof(uint32_t));
    if (!queue) return -1;
    size_t head = 0, tail = 0;
    for (size_t i = 0; i < mirror->root_count && tail < mirror->count; i++) {
        queue[tail++] = mirror->root_ids[i];
    }
    int64_t found = -1;
    while (head < tail) {
        uint32_t id = queue[head++];
        const LpMirrorNode *m = lp_mirror_get(mirror, id);
        if (!m) continue;
        if (m->enabled && m->element && lp_element_props_subscribed(m->element, kind)) {
            found = (int64_t)id;
            break;
        }
        for (size_t c = 0; c < m->child_count && tail < mirror->count; c++) {
            queue[tail++] = m->children[c];
        }
    }
    free(queue);
    return found;
}

static int64_t host_key_target(HostApp *app, LpElementEventKind kind) {
    if (app->inter.focus_id < 0) {
        return host_root_key_target(app, kind);
    }
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), app->inter.focus_id);
    for (; n; n = n->parent) {
        if (n->id < 0 || !n->enabled) continue;
        LpMirrorNode *m = lp_mirror_get(host_mirror(app), (uint32_t)n->id);
        if (m && m->enabled && m->element && lp_element_props_subscribed(m->element, kind)) return n->id;
    }
    return -1;
}

static int64_t native_milli(HostApp *app, double v) {
    int64_t out;
    if (lp_event_milli(v, &out)) return out;
    app->terminal = true;
    snprintf(app->terminal_msg, sizeof(app->terminal_msg), "event coordinate out of range");
    fprintf(stderr, "[lakeport-linux] event refused: coordinate out of range\n");
    return 0;
}

static LpModifiers native_modifiers(GdkModifierType s) {
    return (LpModifiers){
        !!(s & GDK_SHIFT_MASK),
        !!(s & GDK_CONTROL_MASK),
        !!(s & GDK_ALT_MASK),
        !!(s & GDK_SUPER_MASK)
    };
}

static void host_deliver_at(HostApp *app, double x, double y, const LpElementEvent *event, uint32_t gen) {
    if (app->terminal) return;
    int64_t id = host_event_target(app, x, y, event->kind);
    if (id >= 0 && host_send_element_event(app, (uint32_t)id, gen, event)) {
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
}

static gboolean on_native_event(GtkEventControllerLegacy *controller, GdkEvent *input, gpointer data) {
    (void)controller;
    HostApp *app = (HostApp *)data;
    HOST_READ(app);
    if (app->terminal) return FALSE;
    GdkEventType type = gdk_event_get_event_type(input);
    double x = app->pointer_x, y = app->pointer_y;
    gdk_event_get_position(input, &x, &y);
    LpElementEvent e = {0};
    uint32_t gen = host_frame_generation(app);
    GdkModifierType state = gdk_event_get_modifier_state(input);
    if (type == GDK_KEY_PRESS || type == GDK_KEY_RELEASE) {
        e.kind = type == GDK_KEY_PRESS ? LP_EVENT_KEY_DOWN : LP_EVENT_KEY_UP;
        guint val = gdk_key_event_get_keyval(input);
        const char *key = gdk_keyval_name(val);
        char unicode[8] = {0}, code[32];
        guint32 cp = gdk_keyval_to_unicode(val);
        if (cp >= 32 && cp != 127) {
            g_unichar_to_utf8(cp, unicode);
            key = unicode;
        }
        if (!key) key = "Unidentified";
        switch (val) {
            case GDK_KEY_Escape: key = "Escape"; break;
            case GDK_KEY_Return: case GDK_KEY_KP_Enter: key = "Enter"; break;
            case GDK_KEY_BackSpace: key = "Backspace"; break;
            case GDK_KEY_ISO_Left_Tab: key = "Tab"; break;
            case GDK_KEY_Left: key = "ArrowLeft"; break;
            case GDK_KEY_Right: key = "ArrowRight"; break;
            case GDK_KEY_Up: key = "ArrowUp"; break;
            case GDK_KEY_Down: key = "ArrowDown"; break;
            case GDK_KEY_Page_Up: key = "PageUp"; break;
            case GDK_KEY_Page_Down: key = "PageDown"; break;
            default: break;
        }
        snprintf(code, sizeof(code), "Hardware%u", gdk_key_event_get_keycode(input));
        if (app->native_keys) {
            gpointer token = GUINT_TO_POINTER(gdk_key_event_get_keycode(input) + 1);
            e.data.key.repeat = type == GDK_KEY_PRESS && g_hash_table_contains(app->native_keys, token);
            if (type == GDK_KEY_PRESS) g_hash_table_add(app->native_keys, token);
            else g_hash_table_remove(app->native_keys, token);
        }
        e.data.key.key = key;
        e.data.key.key_len = strlen(key);
        e.data.key.code = code;
        e.data.key.code_len = strlen(code);
        e.data.key.modifiers = native_modifiers(state);
        int64_t id = host_key_target(app, e.kind);
        if (id >= 0 && host_send_element_event(app, (uint32_t)id, gen, &e)) {
            host_process_queued_work(app, false);
            host_mark_layout_dirty(app);
            host_relayout_and_redraw(app);
        }
        return FALSE;
    }
    if (type == GDK_BUTTON_PRESS || type == GDK_BUTTON_RELEASE || type == GDK_MOTION_NOTIFY ||
        type == GDK_TOUCH_BEGIN || type == GDK_TOUCH_UPDATE || type == GDK_TOUCH_END || type == GDK_TOUCH_CANCEL) {
        LpPointerData point = {
            .pointer_id = 1,
            .x = native_milli(app, x),
            .y = native_milli(app, y),
            .buttons = (uint64_t)((!!(state & GDK_BUTTON1_MASK)) |
                                  (!!(state & GDK_BUTTON3_MASK) << 1) |
                                  (!!(state & GDK_BUTTON2_MASK) << 2)),
            .modifiers = native_modifiers(state)
        };
        double pressure = 0;
        if (gdk_event_get_axis(input, GDK_AXIS_PRESSURE, &pressure)) {
            if (pressure < 0) {
                app->terminal = true;
                snprintf(app->terminal_msg, sizeof(app->terminal_msg), "negative pointer pressure");
                return FALSE;
            }
            point.pressure = (uint64_t)native_milli(app, pressure);
        }
        if (app->terminal) return FALSE;
        if (type == GDK_TOUCH_BEGIN || type == GDK_TOUCH_UPDATE || type == GDK_TOUCH_END || type == GDK_TOUCH_CANCEL) {
            point.pointer_id = (uint64_t)(uintptr_t)gdk_event_get_event_sequence(input);
            e.kind = type == GDK_TOUCH_BEGIN ? LP_EVENT_TOUCH_START
                   : type == GDK_TOUCH_UPDATE ? LP_EVENT_TOUCH_MOVE
                   : type == GDK_TOUCH_END ? LP_EVENT_TOUCH_END
                   : LP_EVENT_TOUCH_CANCEL;
            GdkEventSequence *seq = gdk_event_get_event_sequence(input);
            if (app->native_touches) {
                LpPointerData *saved = g_try_new(LpPointerData, 1);
                if (!saved) return FALSE;
                *saved = point;
                g_hash_table_replace(app->native_touches, seq, saved);
                e.data.touch.contacts = &point;
                e.data.touch.count = 1;
                if (type == GDK_TOUCH_END || type == GDK_TOUCH_CANCEL) g_hash_table_remove(app->native_touches, seq);
                host_deliver_at(app, x, y, &e, gen);
            }
            e.kind = type == GDK_TOUCH_BEGIN ? LP_EVENT_POINTER_DOWN
                   : type == GDK_TOUCH_UPDATE ? LP_EVENT_POINTER_MOVE
                   : type == GDK_TOUCH_END ? LP_EVENT_POINTER_UP
                   : LP_EVENT_POINTER_CANCEL;
        } else {
            e.kind = type == GDK_BUTTON_PRESS ? LP_EVENT_POINTER_DOWN
                   : type == GDK_BUTTON_RELEASE ? LP_EVENT_POINTER_UP
                   : LP_EVENT_POINTER_MOVE;
        }
        e.data.pointer = point;
    } else {
        return FALSE;
    }
    host_deliver_at(app, x, y, &e, gen);
    return FALSE;
}

static void on_native_gesture_begin(GtkGesture *gesture, GdkEventSequence *seq, gpointer data) {
    (void)seq;
    HostApp *app = (HostApp *)data;
    HOST_READ(app);
    if (!host_reader.held) return;
    gtk_gesture_get_bounding_box_center(gesture, &app->native_gesture_x, &app->native_gesture_y);
}

static void on_native_gesture_cancel(GtkGesture *gesture, GdkEventSequence *seq, gpointer data) {
    HostApp *app = (HostApp *)data;
    HOST_READ(app);
    if (!host_reader.held) return;
    double x = app->native_gesture_x, y = app->native_gesture_y;
    (void)gesture;
    LpPointerData p = {.pointer_id = seq ? (uint64_t)(uintptr_t)seq : 1, .x = native_milli(app, x), .y = native_milli(app, y)};
    LpElementEvent e = {.kind = LP_EVENT_POINTER_CANCEL, .data.pointer = p};
    uint32_t gen = host_frame_generation(app);
    host_deliver_at(app, x, y, &e, gen);
    if (seq) {
        e.kind = LP_EVENT_TOUCH_CANCEL;
        e.data.touch.contacts = &p;
        e.data.touch.count = 1;
        host_deliver_at(app, x, y, &e, gen);
    }
}

static void on_native_pan(GtkGestureDrag *gesture, double dx, double dy, gpointer data) {
    HostApp *app = (HostApp *)data;
    HOST_READ(app);
    if (!host_reader.held) return;
    if (app->drag.dragging) return; /* D&D claimed this sequence */
    (void)gesture;
    LpElementEvent e = {.kind = LP_EVENT_PAN};
    e.data.gesture.x = native_milli(app, app->native_gesture_x + dx);
    e.data.gesture.y = native_milli(app, app->native_gesture_y + dy);
    e.data.gesture.delta_x = native_milli(app, dx);
    e.data.gesture.delta_y = native_milli(app, dy);
    e.data.gesture.scale = 1000;
    host_deliver_at(app, app->native_gesture_x, app->native_gesture_y, &e, host_frame_generation(app));
}

static void on_native_pinch(GtkGestureZoom *gesture, double scale, gpointer data) {
    HostApp *app = (HostApp *)data;
    HOST_READ(app);
    if (!host_reader.held) return;
    (void)gesture;
    if (scale < 0) {
        app->terminal = true;
        snprintf(app->terminal_msg, sizeof(app->terminal_msg), "negative pinch scale");
        return;
    }
    LpElementEvent e = {.kind = LP_EVENT_PINCH};
    e.data.gesture.x = native_milli(app, app->native_gesture_x);
    e.data.gesture.y = native_milli(app, app->native_gesture_y);
    e.data.gesture.scale = (uint64_t)native_milli(app, scale);
    host_deliver_at(app, app->native_gesture_x, app->native_gesture_y, &e, host_frame_generation(app));
}

static void on_native_rotate(GtkGestureRotate *gesture, double angle, double angle_delta, gpointer data) {
    HostApp *app = (HostApp *)data;
    HOST_READ(app);
    if (!host_reader.held) return;
    if (!isfinite(angle) || !isfinite(angle_delta)) return;
    app->rotate_angle_rad = angle;
    app->rotate_delta_rad = angle_delta;
    app->rotate_event_count++;
    double cx = app->native_gesture_x, cy = app->native_gesture_y;
    if (gesture) {
        gtk_gesture_get_bounding_box_center(GTK_GESTURE(gesture), &cx, &cy);
        app->native_gesture_x = cx;
        app->native_gesture_y = cy;
    }
    /* Surface rotation delta via canonical pinch/gesture channel (angle_delta in milliradians in delta_x) */
    LpElementEvent e = {.kind = LP_EVENT_PINCH};
    e.data.gesture.x = native_milli(app, cx);
    e.data.gesture.y = native_milli(app, cy);
    e.data.gesture.delta_x = native_milli(app, angle_delta);
    e.data.gesture.delta_y = native_milli(app, angle);
    e.data.gesture.scale = 1000;
    host_deliver_at(app, cx, cy, &e, host_frame_generation(app));
}

static void on_native_swipe(GtkGestureSwipe *gesture, double velocity_x, double velocity_y, gpointer data) {
    HostApp *app = (HostApp *)data;
    HOST_READ(app);
    if (!host_reader.held) return;
    if (app->drag.dragging) return; /* D&D claimed this sequence */
    (void)velocity_x;
    (void)velocity_y;
    double x = 0.0, y = 0.0;
    if (!gtk_gesture_get_point(GTK_GESTURE(gesture),
                               gtk_gesture_get_last_updated_sequence(GTK_GESTURE(gesture)), &x, &y)) {
        fprintf(stderr, "[lakeport-linux] swipe refused: final position unavailable\n");
        return;
    }
    LpElementEvent e = {.kind = LP_EVENT_SWIPE};
    e.data.gesture.x = native_milli(app, x);
    e.data.gesture.y = native_milli(app, y);
    e.data.gesture.delta_x = native_milli(app, x - app->native_gesture_x);
    e.data.gesture.delta_y = native_milli(app, y - app->native_gesture_y);
    e.data.gesture.scale = 1000;
    host_deliver_at(app, app->native_gesture_x, app->native_gesture_y, &e, host_frame_generation(app));
}

static bool host_focus_is_on_native_input(HostApp *app) {
    if (!app || !app->window) return false;
    GtkWidget *fw = gtk_window_get_focus(GTK_WINDOW(app->window));
    if (!fw) return false;
    for (size_t i = 0; i < app->native_input_count; i++) {
        if (app->native_inputs[i].editor == fw || app->native_inputs[i].container == fw) {
            return true;
        }
    }
    return false;
}

static void on_native_focus_leave(GtkEventControllerFocus *controller, gpointer data) {
    (void)controller;
    HostApp *app = (HostApp *)data;
    HOST_READ(app);
    if (!host_reader.held) return;
    /* If focus moved into one of our mounted native GTK4 inputs inside this window, keep Lakeport focus intact */
    if (app->native_inputs_syncing_focus || host_focus_is_on_native_input(app)) {
        return;
    }
    int64_t id = app->inter.focus_id;
    uint32_t gen = host_frame_generation(app);
    LpElementEvent e = {.kind = LP_EVENT_POINTER_CANCEL};
    e.data.pointer.pointer_id = 1;
    e.data.pointer.x = native_milli(app, app->pointer_x);
    e.data.pointer.y = native_milli(app, app->pointer_y);
    host_deliver_at(app, app->pointer_x, app->pointer_y, &e, gen);
    if (app->native_touches) {
        size_t count = g_hash_table_size(app->native_touches);
        LpPointerData *snapshot = count ? g_try_new(LpPointerData, count) : NULL;
        if (snapshot) {
            GHashTableIter iter;
            gpointer value;
            size_t i = 0;
            g_hash_table_iter_init(&iter, app->native_touches);
            while (g_hash_table_iter_next(&iter, NULL, &value)) snapshot[i++] = *(LpPointerData *)value;
            e.kind = LP_EVENT_TOUCH_CANCEL;
            e.data.touch.contacts = snapshot;
            e.data.touch.count = count;
            host_deliver_at(app, (double)snapshot[0].x / 1000, (double)snapshot[0].y / 1000, &e, gen);
            g_free(snapshot);
        }
        g_hash_table_remove_all(app->native_touches);
    }
    e.kind = LP_EVENT_BLUR;
    if (id >= 0 && host_send_element_event(app, (uint32_t)id, gen, &e)) host_process_queued_work(app, false);
    if (app->native_keys) g_hash_table_remove_all(app->native_keys);
    app->inter.focus_id = -1;
    app->focus_visible = false;
    host_im_sync_focus(app, id, -1);
    host_a11y_sync_focus(app);
}
