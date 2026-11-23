/*
 * Lakeport Desktop (Linux C11) — Hybrid Native GTK4 Text Controls
 *
 * Mounts real native GtkText (single-line) and GtkScrolledWindow + GtkTextView
 * (multiline) widgets inside GtkFixed overlaid on GtkDrawingArea via GtkOverlay.
 * Reconciled by canonical NodeId with echo-suppression guards, native IME,
 * spellcheck, selection, undo/redo, and context menus.
 *
 * In --headless-png mode (app->cfg.headless == true), zero GTK widgets are created
 * and PangoCairo paints full input text/placeholder/errors deterministically.
 */

static bool host_focus_step(HostApp *app, bool backward);
static void host_a11y_sync_focus(HostApp *app);
static void host_mark_layout_dirty(HostApp *app);
static LpModifiers native_modifiers(GdkModifierType s);
static int64_t host_key_target(HostApp *app, LpElementEventKind kind);

static bool host_input_is_text_control(const LpMirrorNode *mn) {
    if (!mn || mn->kind != LP_NODE_INPUT) return false;
    const char *itype = mn->element ? lp_element_attr(mn->element, "type") : NULL;
    if (!itype && mn->style) itype = lp_node_style_attr(mn->style, "type");
    if (itype && (!strcasecmp(itype, "checkbox") || !strcasecmp(itype, "radio") ||
                  !strcasecmp(itype, "range") || !strcasecmp(itype, "file"))) {
        return false;
    }
    return true;
}

static bool host_input_is_readonly(const LpMirrorNode *mn) {
    if (!mn || !mn->element) return false;
    const LpElementValue *content = lp_element_value_at(mn->element, 0);
    const LpElementValue *extras = lp_element_value_at(content, 5);
    const LpElementValue *ro = lp_element_value_at(extras, 7);
    return ro && ro->kind == LP_ELEMENT_BOOL && ro->as.boolean;
}

static bool host_input_is_password(const LpMirrorNode *mn) {
    if (!mn || mn->kind != LP_NODE_INPUT) return false;
    bool multiline = mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                                   mn->style->tag_kind == LP_TAG_KIND_TEXTAREA);
    if (multiline) return false;
    const char *itype = mn->element ? lp_element_attr(mn->element, "type") : NULL;
    if (!itype && mn->style) itype = lp_node_style_attr(mn->style, "type");
    if (itype && !strcasecmp(itype, "password")) return true;
    if (mn->element) {
        const LpElementValue *content = lp_element_value_at(mn->element, 0);
        const LpElementValue *extras = lp_element_value_at(content, 5);
        uint32_t it_tag = 0;
        if (extras && extras->kind == LP_ELEMENT_VECTOR &&
            lp_element_value_tag(lp_element_value_at(extras, 0), &it_tag) && it_tag == 1u) {
            return true;
        }
    }
    return false;
}

static GtkInputPurpose host_input_purpose(const LpMirrorNode *mn) {
    if (host_input_is_password(mn)) return GTK_INPUT_PURPOSE_PASSWORD;
    const char *itype = (mn && mn->element) ? lp_element_attr(mn->element, "type") : NULL;
    if (!itype && mn && mn->style) itype = lp_node_style_attr(mn->style, "type");
    if (!itype) return GTK_INPUT_PURPOSE_FREE_FORM;
    if (!strcasecmp(itype, "password")) return GTK_INPUT_PURPOSE_PASSWORD;
    if (!strcasecmp(itype, "email")) return GTK_INPUT_PURPOSE_EMAIL;
    if (!strcasecmp(itype, "number")) return GTK_INPUT_PURPOSE_NUMBER;
    if (!strcasecmp(itype, "tel")) return GTK_INPUT_PURPOSE_PHONE;
    if (!strcasecmp(itype, "url")) return GTK_INPUT_PURPOSE_URL;
    return GTK_INPUT_PURPOSE_FREE_FORM;
}

static HostNativeInputInst *host_native_input_find(HostApp *app, int64_t node_id) {
    if (!app || node_id < 0) return NULL;
    for (size_t i = 0; i < app->native_input_count; i++) {
        if ((int64_t)app->native_inputs[i].node_id == node_id) {
            return &app->native_inputs[i];
        }
    }
    return NULL;
}

static bool host_native_input_is_mounted(HostApp *app, int64_t node_id) {
    if (!app || app->cfg.headless || !app->overlay) return false;
    HostNativeInputInst *inst = host_native_input_find(app, node_id);
    return inst && inst->container != NULL && inst->editor != NULL;
}

static void host_native_input_dispatch_submit(HostApp *app, uint32_t node_id) {
    if (!app || app->terminal || !app->frame) return;
    HOST_READ(app);
    if (!host_reader.held) return;
    uint32_t gen = host_frame_generation(app);
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), (int64_t)node_id);
    if (!n || !n->enabled) return;
    for (const LpLayoutNode *cur = n; cur; cur = cur->parent) {
        if (cur->id < 0 || !cur->enabled) continue;
        LpMirrorNode *m = lp_mirror_get(host_mirror(app), (uint32_t)cur->id);
        if (m && m->enabled && m->element && lp_element_props_subscribed(m->element, LP_EVENT_SUBMIT)) {
            LpElementEvent ev = { .kind = LP_EVENT_SUBMIT };
            if (host_send_element_event(app, (uint32_t)cur->id, gen, &ev)) {
                host_process_queued_work(app, false);
                host_relayout_and_redraw(app);
            }
            return;
        }
    }
}

static const char *host_native_singleline_get_text(GObject *widget) {
    if (!widget) return "";
    if (LP_IS_PASSWORD_SURFACE(widget)) {
        return lp_password_surface_get_text_utf8(LP_PASSWORD_SURFACE(widget));
    }
    const char *t = gtk_editable_get_text(GTK_EDITABLE(widget));
    return t ? t : "";
}

static void host_native_singleline_set_text(GObject *widget, const char *text) {
    if (!widget) return;
    const char *s = text ? text : "";
    if (LP_IS_PASSWORD_SURFACE(widget)) {
        lp_password_surface_set_text_utf8(LP_PASSWORD_SURFACE(widget), s);
    } else {
        gtk_editable_set_text(GTK_EDITABLE(widget), s);
    }
}

static void host_native_handle_singleline_changed(GObject *widget, HostApp *app) {
    if (!app || app->terminal || !widget) return;
    uint32_t node_id = GPOINTER_TO_UINT(g_object_get_data(widget, "lp-node-id"));
    HostNativeInputInst *inst = host_native_input_find(app, (int64_t)node_id);
    if (!inst || inst->editor != GTK_WIDGET(widget) || inst->syncing) return;
    if (inst->read_only || !inst->enabled) {
        const LpMirrorNode *mn = lp_mirror_get(&app->mirror, node_id);
        const char *canonical = (mn && mn->value) ? mn->value : "";
        const char *cur = host_native_singleline_get_text(widget);
        if (!cur || strcmp(cur, canonical) != 0) {
            inst->syncing = true;
            host_native_singleline_set_text(widget, canonical);
            inst = host_native_input_find(app, (int64_t)node_id);
            if (inst && inst->editor == GTK_WIDGET(widget)) inst->syncing = false;
        }
        return;
    }

    bool is_pw = LP_IS_PASSWORD_SURFACE(widget) ? true : false;
    const char *text = host_native_singleline_get_text(widget);
    if (!text) text = "";
    char *copy = strdup(text);
    if (!copy) return;

    if (host_send_input(app, node_id, copy)) {
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
    if (is_pw) {
        lp_password_secure_zero(copy, strlen(copy));
    }
    free(copy);
}

static void on_native_text_changed(GtkEditable *editable, gpointer user_data) {
    host_native_handle_singleline_changed(G_OBJECT(editable), (HostApp *)user_data);
}

static void on_native_password_changed(LpPasswordSurface *surface, gpointer user_data) {
    host_native_handle_singleline_changed(G_OBJECT(surface), (HostApp *)user_data);
}

static void on_native_text_activate(GtkWidget *text_widget, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    if (!app || app->terminal || !text_widget) return;
    uint32_t node_id = GPOINTER_TO_UINT(g_object_get_data(G_OBJECT(text_widget), "lp-node-id"));
    HostNativeInputInst *inst = host_native_input_find(app, (int64_t)node_id);
    if (!inst || inst->editor != text_widget || !inst->enabled) return;
    host_native_input_dispatch_submit(app, node_id);
}

static void on_native_textbuf_changed(GtkTextBuffer *buf, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    if (!app || app->terminal) return;
    uint32_t node_id = GPOINTER_TO_UINT(g_object_get_data(G_OBJECT(buf), "lp-node-id"));
    HostNativeInputInst *inst = host_native_input_find(app, (int64_t)node_id);
    if (!inst || !inst->multiline || !inst->editor ||
        gtk_text_view_get_buffer(GTK_TEXT_VIEW(inst->editor)) != buf || inst->syncing) return;
    if (inst->read_only || !inst->enabled) {
        const LpMirrorNode *mn = lp_mirror_get(&app->mirror, node_id);
        const char *canonical = (mn && mn->value) ? mn->value : "";
        GtkTextIter start, end;
        gtk_text_buffer_get_bounds(buf, &start, &end);
        char *cur = gtk_text_buffer_get_text(buf, &start, &end, FALSE);
        if (!cur || strcmp(cur, canonical) != 0) {
            inst->syncing = true;
            gtk_text_buffer_set_text(buf, canonical, -1);
            inst = host_native_input_find(app, (int64_t)node_id);
            if (inst && inst->multiline && inst->editor &&
                gtk_text_view_get_buffer(GTK_TEXT_VIEW(inst->editor)) == buf) {
                inst->syncing = false;
            }
        }
        g_free(cur);
        return;
    }

    GtkTextIter start, end;
    gtk_text_buffer_get_bounds(buf, &start, &end);
    char *text = gtk_text_buffer_get_text(buf, &start, &end, FALSE);
    if (!text) return;

    if (host_send_input(app, node_id, text)) {
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
    g_free(text);
}

static void on_native_input_focus_enter(GtkEventControllerFocus *ctrl, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    if (!app || app->terminal || app->native_inputs_syncing_focus) return;
    GtkWidget *w = gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(ctrl));
    if (!w) return;
    uint32_t node_id = GPOINTER_TO_UINT(g_object_get_data(G_OBJECT(w), "lp-node-id"));
    HostNativeInputInst *inst = host_native_input_find(app, (int64_t)node_id);
    if (!inst || inst->editor != w) return;
    if (app->inter.focus_id == (int64_t)node_id) return;

    HOST_READ(app);
    if (!host_reader.held) return;
    int64_t old_focus = app->inter.focus_id;
    uint32_t gen = host_frame_generation(app);
    app->inter.focus_id = (int64_t)node_id;
    LpElementEvent ev = { .kind = LP_EVENT_BLUR };
    if (old_focus >= 0) host_send_element_event(app, (uint32_t)old_focus, gen, &ev);
    ev.kind = LP_EVENT_FOCUS;
    host_send_element_event(app, node_id, gen, &ev);
    host_process_queued_work(app, false);
    host_a11y_sync_focus(app);
    host_mark_layout_dirty(app);
    host_relayout_and_redraw(app);
}

static void on_native_input_focus_leave(GtkEventControllerFocus *ctrl, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    if (!app || app->terminal || app->native_inputs_syncing_focus) return;
    GtkWidget *w = gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(ctrl));
    if (!w) return;
    uint32_t node_id = GPOINTER_TO_UINT(g_object_get_data(G_OBJECT(w), "lp-node-id"));
    HostNativeInputInst *inst = host_native_input_find(app, (int64_t)node_id);
    if (!inst || inst->editor != w) return;
    if (app->inter.focus_id != (int64_t)node_id) return;

    HOST_READ(app);
    if (!host_reader.held) return;
    uint32_t gen = host_frame_generation(app);
    app->inter.focus_id = -1;
    LpElementEvent ev = { .kind = LP_EVENT_BLUR };
    host_send_element_event(app, node_id, gen, &ev);
    host_process_queued_work(app, false);
    host_a11y_sync_focus(app);
    host_mark_layout_dirty(app);
    host_relayout_and_redraw(app);
}

static void host_native_input_forward_key(HostApp *app, uint32_t node_id, LpElementEventKind kind,
                                          guint keyval, guint keycode, GdkModifierType state) {
    if (!app || app->terminal || !app->frame) return;
    HOST_READ(app);
    if (!host_reader.held) return;
    uint32_t gen = host_frame_generation(app);
    const char *key = gdk_keyval_name(keyval);
    char unicode[8] = {0}, code[32];
    guint32 cp = gdk_keyval_to_unicode(keyval);
    if (cp >= 32 && cp != 127) {
        g_unichar_to_utf8(cp, unicode);
        key = unicode;
    }
    if (!key) key = "Unidentified";
    switch (keyval) {
        case GDK_KEY_Return: case GDK_KEY_KP_Enter: key = "Enter"; break;
        case GDK_KEY_BackSpace: key = "Backspace"; break;
        case GDK_KEY_ISO_Left_Tab: case GDK_KEY_Tab: key = "Tab"; break;
        case GDK_KEY_Escape: key = "Escape"; break;
        case GDK_KEY_Left: key = "ArrowLeft"; break;
        case GDK_KEY_Right: key = "ArrowRight"; break;
        case GDK_KEY_Up: key = "ArrowUp"; break;
        case GDK_KEY_Down: key = "ArrowDown"; break;
        default: break;
    }
    snprintf(code, sizeof(code), "Hardware%u", keycode);
    LpElementEvent ev = { .kind = kind };
    ev.data.key.key = key;
    ev.data.key.key_len = strlen(key);
    ev.data.key.code = code;
    ev.data.key.code_len = strlen(code);
    ev.data.key.modifiers = native_modifiers(state);
    int64_t target = host_key_target(app, kind);
    if (target < 0) target = (int64_t)node_id;
    if (host_send_element_event(app, (uint32_t)target, gen, &ev)) {
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
}

static gboolean on_native_input_key_pressed(GtkEventControllerKey *ctrl, guint keyval,
                                            guint keycode, GdkModifierType state, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    if (!app || app->terminal) return FALSE;
    GtkWidget *w = gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(ctrl));
    if (!w) return FALSE;
    uint32_t node_id = GPOINTER_TO_UINT(g_object_get_data(G_OBJECT(w), "lp-node-id"));
    HostNativeInputInst *inst = host_native_input_find(app, (int64_t)node_id);
    if (!inst || inst->editor != w) return FALSE;

    if (keyval == GDK_KEY_Tab || keyval == GDK_KEY_ISO_Left_Tab) {
        bool backward = (keyval == GDK_KEY_ISO_Left_Tab) || ((state & GDK_SHIFT_MASK) != 0);
        host_focus_step(app, backward);
        return TRUE;
    }
    host_native_input_forward_key(app, node_id, LP_EVENT_KEY_DOWN, keyval, keycode, state);
    if (keyval == GDK_KEY_Escape) {
        if (app->drawing_area) gtk_widget_grab_focus(app->drawing_area);
        return TRUE;
    }
    return FALSE;
}

static void on_native_input_key_released(GtkEventControllerKey *ctrl, guint keyval,
                                         guint keycode, GdkModifierType state, gpointer user_data) {
    HostApp *app = (HostApp *)user_data;
    if (!app || app->terminal) return;
    GtkWidget *w = gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(ctrl));
    if (!w) return;
    uint32_t node_id = GPOINTER_TO_UINT(g_object_get_data(G_OBJECT(w), "lp-node-id"));
    HostNativeInputInst *inst = host_native_input_find(app, (int64_t)node_id);
    if (!inst || inst->editor != w) return;
    host_native_input_forward_key(app, node_id, LP_EVENT_KEY_UP, keyval, keycode, state);
}

static void host_native_input_apply_css(HostNativeInputInst *inst, const LpComputedStyle *cs) {
    if (!inst || !inst->editor || !cs) return;
    uint32_t c = cs->color;
    uint32_t caret = lp_style_resolve_caret_color(cs);
    if (LP_IS_PASSWORD_SURFACE(inst->editor)) {
        lp_password_surface_set_caret_color(LP_PASSWORD_SURFACE(inst->editor), caret);
    }
    int font_px = (int)lroundf(fmaxf(8.0f, cs->font_size));
    int font_w = cs->font_weight > 0 ? (int)cs->font_weight : 400;
    const char *fam = (cs->font_family && *cs->font_family) ? cs->font_family : "sans-serif";
    uint64_t h = 14695981039346656037ULL;
    h = (h ^ (uint64_t)c) * 1099511628211ULL;
    h = (h ^ (uint64_t)caret) * 1099511628211ULL;
    h = (h ^ (uint64_t)font_px) * 1099511628211ULL;
    h = (h ^ (uint64_t)font_w) * 1099511628211ULL;
    h = (h ^ (uint64_t)(cs->italic ? 1 : 0)) * 1099511628211ULL;
    for (const char *p = fam; *p; p++) h = (h ^ (uint8_t)*p) * 1099511628211ULL;
    if (inst->css_provider && inst->style_hash == h) return;

    char cls[48];
    snprintf(cls, sizeof(cls), "lp-native-input-%u", inst->node_id);
    if (!inst->css_provider) {
        inst->css_provider = gtk_css_provider_new();
        if (!inst->css_provider) return;
        gtk_widget_add_css_class(inst->editor, cls);
        if (inst->container && inst->container != inst->editor) {
            gtk_widget_add_css_class(inst->container, cls);
        }
        GdkDisplay *dpy = gtk_widget_get_display(inst->editor);
        if (!dpy) dpy = gdk_display_get_default();
        if (dpy) {
            gtk_style_context_add_provider_for_display(dpy,
                                                       GTK_STYLE_PROVIDER(inst->css_provider),
                                                       GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
        }
    }
    unsigned a = (c >> 24) & 0xFFu, r = (c >> 16) & 0xFFu, g = (c >> 8) & 0xFFu, b = c & 0xFFu;
    unsigned ca = (caret >> 24) & 0xFFu, cr = (caret >> 16) & 0xFFu, cg = (caret >> 8) & 0xFFu, cb = caret & 0xFFu;
    char css[1024];
    snprintf(css, sizeof(css),
             ".%s, .%s text {"
             " background: transparent; background-color: transparent;"
             " border: none; box-shadow: none; outline: none; margin: 0; padding: 0;"
             " color: rgba(%u,%u,%u,%.3f);"
             " caret-color: rgba(%u,%u,%u,%.3f);"
             " font-size: %dpx; font-weight: %d; font-style: %s;"
             "}",
             cls, cls,
             r, g, b, (double)a / 255.0,
             cr, cg, cb, (double)ca / 255.0,
             font_px, font_w, cs->italic ? "italic" : "normal");
#if GTK_CHECK_VERSION(4, 12, 0)
    gtk_css_provider_load_from_string(inst->css_provider, css);
#else
    gtk_css_provider_load_from_data(inst->css_provider, css, -1);
#endif
    inst->style_hash = h;
}

static void host_native_input_clear_ime_flag(GtkWidget *editor);
static void host_native_input_detach_ime_signals(GtkWidget *editor);

static void host_native_input_release_slot(HostApp *app, HostNativeInputInst *inst) {
    if (!inst) return;
    inst->syncing = true;
    bool widgets_live = (app && app->overlay != NULL);
    GdkDisplay *dpy = (widgets_live && inst->editor)
                          ? gtk_widget_get_display(inst->editor)
                          : gdk_display_get_default();
    GtkWidget *container = inst->container;
    GtkWidget *editor = inst->editor;
    if (widgets_live && editor) {
        if (LP_IS_PASSWORD_SURFACE(editor)) {
            lp_password_cancel_pending_paste(LP_PASSWORD_SURFACE(editor));
        } else {
            host_native_input_clear_ime_flag(editor);
            host_native_input_detach_ime_signals(editor);
        }
        g_signal_handlers_disconnect_by_data(editor, app);
        GListModel *ctrls = gtk_widget_observe_controllers(editor);
        if (ctrls) {
            guint n_ctrls = g_list_model_get_n_items(ctrls);
            for (guint ci = 0; ci < n_ctrls; ci++) {
                GObject *ctrl = (GObject *)g_list_model_get_item(ctrls, ci);
                if (ctrl) {
                    g_signal_handlers_disconnect_by_data(ctrl, app);
                    g_object_unref(ctrl);
                }
            }
            g_object_unref(ctrls);
        }
        if (inst->multiline) {
            GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(editor));
            if (buf) g_signal_handlers_disconnect_by_data(buf, app);
        }
    }
    if (widgets_live && container && container != editor) {
        g_signal_handlers_disconnect_by_data(container, app);
    }
    inst->container = NULL;
    inst->editor = NULL;
    inst->accessible = NULL;
    if (widgets_live && container &&
        gtk_widget_get_parent(container) == app->overlay) {
        bool prev_syncing_focus = app->native_inputs_syncing_focus;
        bool prev_syncing_layout = app->syncing_layout;
        app->native_inputs_syncing_focus = true;
        app->syncing_layout = true;
        gtk_overlay_remove_overlay(GTK_OVERLAY(app->overlay), container);
        app->syncing_layout = prev_syncing_layout;
        app->native_inputs_syncing_focus = prev_syncing_focus;
    }
    if (inst->css_provider) {
        if (dpy) {
            gtk_style_context_remove_provider_for_display(dpy, GTK_STYLE_PROVIDER(inst->css_provider));
        }
        g_object_unref(inst->css_provider);
        inst->css_provider = NULL;
    }
    free(inst->last_placeholder);
    inst->last_placeholder = NULL;
}

static gboolean on_overlay_get_child_position(GtkOverlay *overlay, GtkWidget *widget,
                                              GdkRectangle *allocation, gpointer user_data) {
    (void)overlay;
    HostApp *app = (HostApp *)user_data;
    if (!app || !widget || !allocation) return FALSE;
    for (size_t i = 0; i < app->native_input_count; i++) {
        const HostNativeInputInst *inst = &app->native_inputs[i];
        if (inst->container == widget) {
            allocation->x = inst->last_x;
            allocation->y = inst->last_y;
            allocation->width = inst->last_w > 0 ? inst->last_w : 1;
            allocation->height = inst->last_h > 0 ? inst->last_h : 1;
            return TRUE;
        }
    }
    return FALSE;
}

/* Keep only a boolean; never retain IME text in host object metadata.
 * Callbacks intentionally carry no HostApp pointer and never reenter HMR;
 * existing manifest polling resumes after composition clears. */
static void host_native_input_clear_ime_flag(GtkWidget *editor) {
    if (!editor) return;
    g_object_set_data(G_OBJECT(editor), "lp-native-ime-active", NULL);
}

static bool host_native_input_editor_is_editable(GtkWidget *editor) {
    if (!editor || !gtk_widget_get_sensitive(editor)) return false;
    if (GTK_IS_TEXT_VIEW(editor)) {
        return gtk_text_view_get_editable(GTK_TEXT_VIEW(editor)) ? true : false;
    }
    if (GTK_IS_EDITABLE(editor)) {
        return gtk_editable_get_editable(GTK_EDITABLE(editor)) ? true : false;
    }
    return false;
}

static void on_native_input_preedit_changed(GtkWidget *editor, const char *preedit,
                                            gpointer unused) {
    (void)unused;
    bool active = preedit && *preedit && host_native_input_editor_is_editable(editor);
    g_object_set_data(G_OBJECT(editor), "lp-native-ime-active",
                      GINT_TO_POINTER(active ? 1 : 0));
}

static void on_native_input_ime_notify_has_focus(GObject *obj, GParamSpec *pspec,
                                                 gpointer unused) {
    (void)pspec; (void)unused;
    GtkWidget *editor = GTK_WIDGET(obj);
    if (!gtk_widget_has_focus(editor)) {
        host_native_input_clear_ime_flag(editor);
    }
}

static void on_native_input_ime_notify_sensitive(GObject *obj, GParamSpec *pspec,
                                                 gpointer unused) {
    (void)pspec; (void)unused;
    GtkWidget *editor = GTK_WIDGET(obj);
    if (!gtk_widget_get_sensitive(editor)) {
        host_native_input_clear_ime_flag(editor);
    }
}

static void on_native_input_ime_notify_editable(GObject *obj, GParamSpec *pspec,
                                                gpointer unused) {
    (void)pspec; (void)unused;
    GtkWidget *editor = GTK_WIDGET(obj);
    if (!host_native_input_editor_is_editable(editor)) {
        host_native_input_clear_ime_flag(editor);
    }
}

static void on_native_input_ime_unmap(GtkWidget *editor, gpointer unused) {
    (void)unused;
    host_native_input_clear_ime_flag(editor);
}

static void host_native_input_attach_ime_signals(GtkWidget *editor) {
    if (!editor || LP_IS_PASSWORD_SURFACE(editor)) return;
    g_signal_connect(editor, "preedit-changed",
                     G_CALLBACK(on_native_input_preedit_changed), NULL);
    g_signal_connect(editor, "notify::has-focus",
                     G_CALLBACK(on_native_input_ime_notify_has_focus), NULL);
    g_signal_connect(editor, "notify::sensitive",
                     G_CALLBACK(on_native_input_ime_notify_sensitive), NULL);
    g_signal_connect(editor, "notify::editable",
                     G_CALLBACK(on_native_input_ime_notify_editable), NULL);
    g_signal_connect(editor, "unmap",
                     G_CALLBACK(on_native_input_ime_unmap), NULL);
}

static void host_native_input_detach_ime_signals(GtkWidget *editor) {
    if (!editor || LP_IS_PASSWORD_SURFACE(editor)) return;
    g_signal_handlers_disconnect_by_func(editor, (gpointer)(uintptr_t)on_native_input_preedit_changed, NULL);
    g_signal_handlers_disconnect_by_func(editor, (gpointer)(uintptr_t)on_native_input_ime_notify_has_focus, NULL);
    g_signal_handlers_disconnect_by_func(editor, (gpointer)(uintptr_t)on_native_input_ime_notify_sensitive, NULL);
    g_signal_handlers_disconnect_by_func(editor, (gpointer)(uintptr_t)on_native_input_ime_notify_editable, NULL);
    g_signal_handlers_disconnect_by_func(editor, (gpointer)(uintptr_t)on_native_input_ime_unmap, NULL);
}

static bool G_GNUC_UNUSED host_native_input_ime_active(const HostApp *app) {
    if (!app) return false;
    for (size_t i = 0; i < app->native_input_count; ++i) {
        GtkWidget *editor = app->native_inputs[i].editor;
        if (!editor) continue;
        if (LP_IS_PASSWORD_SURFACE(editor)) {
            if (lp_password_surface_has_preedit(LP_PASSWORD_SURFACE(editor))) return true;
        } else if (host_native_input_editor_is_editable(editor) &&
                   g_object_get_data(G_OBJECT(editor), "lp-native-ime-active")) {
            return true;
        }
    }
    return false;
}

static bool host_native_input_create_slot(HostApp *app, HostNativeInputInst *inst,
                                          uint32_t node_id, bool multiline, bool is_password) {
    memset(inst, 0, sizeof(*inst));
    inst->node_id = node_id;
    inst->multiline = multiline;
    inst->is_password = (!multiline && is_password);
    inst->app = app;
    inst->syncing = true;

    if (multiline) {
        GtkWidget *scroller = gtk_scrolled_window_new();
        GtkWidget *tv = gtk_text_view_new();
        gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(scroller),
                                       GTK_POLICY_AUTOMATIC, GTK_POLICY_AUTOMATIC);
        gtk_scrolled_window_set_has_frame(GTK_SCROLLED_WINDOW(scroller), FALSE);
        gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scroller), tv);
        gtk_text_view_set_wrap_mode(GTK_TEXT_VIEW(tv), GTK_WRAP_WORD_CHAR);
        gtk_text_view_set_accepts_tab(GTK_TEXT_VIEW(tv), FALSE);
        gtk_widget_set_hexpand(tv, TRUE);
        gtk_widget_set_vexpand(tv, TRUE);

        GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(tv));
        g_object_set_data(G_OBJECT(tv), "lp-node-id", GUINT_TO_POINTER(node_id));
        g_object_set_data(G_OBJECT(buf), "lp-node-id", GUINT_TO_POINTER(node_id));
        g_signal_connect(buf, "changed", G_CALLBACK(on_native_textbuf_changed), app);
        inst->container = scroller;
        inst->editor = tv;
        inst->accessible = tv;
    } else if (inst->is_password) {
        GtkWidget *surface = lp_password_surface_new();
        g_object_set_data(G_OBJECT(surface), "lp-node-id", GUINT_TO_POINTER(node_id));
        g_signal_connect(surface, "changed", G_CALLBACK(on_native_password_changed), app);
        g_signal_connect(surface, "activate", G_CALLBACK(on_native_text_activate), app);
        inst->container = surface;
        inst->editor = surface;
        inst->accessible = surface;
    } else {
        GtkWidget *text = GTK_WIDGET(g_object_new(GTK_TYPE_TEXT,
                                                  "accessible-role", GTK_ACCESSIBLE_ROLE_TEXT_BOX,
                                                  NULL));
        gtk_text_set_propagate_text_width(GTK_TEXT(text), FALSE);
        g_object_set_data(G_OBJECT(text), "lp-node-id", GUINT_TO_POINTER(node_id));
        g_signal_connect(text, "changed", G_CALLBACK(on_native_text_changed), app);
        g_signal_connect(text, "activate", G_CALLBACK(on_native_text_activate), app);
        inst->container = text;
        inst->editor = text;
        inst->accessible = text;
    }

    if (!inst->is_password) {
        host_native_input_attach_ime_signals(inst->editor);
    }

    GtkEventController *focus = gtk_event_controller_focus_new();
    g_signal_connect(focus, "enter", G_CALLBACK(on_native_input_focus_enter), app);
    g_signal_connect(focus, "leave", G_CALLBACK(on_native_input_focus_leave), app);
    gtk_widget_add_controller(inst->editor, focus);

    GtkEventController *key = gtk_event_controller_key_new();
    gtk_event_controller_set_propagation_phase(key, GTK_PHASE_CAPTURE);
    g_signal_connect(key, "key-pressed", G_CALLBACK(on_native_input_key_pressed), app);
    g_signal_connect(key, "key-released", G_CALLBACK(on_native_input_key_released), app);
    gtk_widget_add_controller(inst->editor, key);

    gtk_widget_set_halign(inst->container, GTK_ALIGN_START);
    gtk_widget_set_valign(inst->container, GTK_ALIGN_START);
    gtk_overlay_add_overlay(GTK_OVERLAY(app->overlay), inst->container);
    gtk_overlay_set_measure_overlay(GTK_OVERLAY(app->overlay), inst->container, FALSE);
    gtk_overlay_set_clip_overlay(GTK_OVERLAY(app->overlay), inst->container, TRUE);
    inst->placed = false;
    inst->syncing = false;
    return true;
}

/* Reconcile native GTK4 text inputs against current mirror & layout frame. */
static void host_sync_native_inputs(HostApp *app) {
    if (!app || app->cfg.headless || !app->overlay || !app->frame) return;

    for (size_t i = 0; i < app->native_input_count; i++) {
        app->native_inputs[i].seen = false;
    }

    const LpStyledDocument *doc = lp_native_frame_document(app->frame);
    const LpViewMirror *mirror = lp_native_frame_mirror(app->frame);
    if (!doc || !mirror) return;

    bool prev_syncing_layout = app->syncing_layout;
    app->syncing_layout = true;

    for (size_t i = 0; i < doc->node_count; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (!n || n->kind != LP_LN_INPUT || n->id < 0 || lp_layout_is_file_input(n)) continue;
        const LpMirrorNode *mn = lp_mirror_get(mirror, (uint32_t)n->id);
        if (!host_input_is_text_control(mn)) continue;

        bool multiline = n->multiline ||
                         (mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                                        mn->style->tag_kind == LP_TAG_KIND_TEXTAREA));
        bool is_password = !multiline && host_input_is_password(mn);
        const char *ph = lp_layout_placeholder_text(n);
        char ph_buf[512] = {0};
        if (mn->element) {
            const LpElementValue *content = lp_element_value_at(mn->element, 0);
            if (content) {
                LpElementString ph_s = {0};
                if ((!ph || !*ph) && lp_element_value_string(lp_element_value_at(content, 3), &ph_s) && ph_s.length > 0) {
                    size_t copy_len = ph_s.length < sizeof(ph_buf) - 1 ? ph_s.length : sizeof(ph_buf) - 1;
                    memcpy(ph_buf, ph_s.data, copy_len);
                    ph_buf[copy_len] = '\0';
                    ph = ph_buf;
                }
            }
        }
        bool read_only = host_input_is_readonly(mn);
        bool enabled = mn->enabled;
        const char *val = mn->value ? mn->value : "";
        if (!ph) ph = "";

        bool recreated = false;
        bool restore_focus = false;
        int saved_pos = -1;
        bool has_saved_sel = false;
        int saved_sel_s = 0, saved_sel_e = 0;
        HostNativeInputInst *inst = host_native_input_find(app, n->id);
        if (inst && (inst->multiline != multiline || inst->is_password != is_password)) {
            restore_focus = (app->inter.focus_id == n->id) ||
                            (inst->editor && gtk_widget_has_focus(inst->editor));
            if (!inst->multiline && !multiline && inst->editor) {
                if (LP_IS_PASSWORD_SURFACE(inst->editor)) {
                    saved_pos = lp_password_surface_get_position(LP_PASSWORD_SURFACE(inst->editor));
                    has_saved_sel = lp_password_surface_get_selection_bounds(
                        LP_PASSWORD_SURFACE(inst->editor), &saved_sel_s, &saved_sel_e) ? true : false;
                } else {
                    saved_pos = gtk_editable_get_position(GTK_EDITABLE(inst->editor));
                    has_saved_sel = gtk_editable_get_selection_bounds(
                        GTK_EDITABLE(inst->editor), &saved_sel_s, &saved_sel_e) ? true : false;
                }
            }
            host_native_input_release_slot(app, inst);
            host_native_input_create_slot(app, inst, (uint32_t)n->id, multiline, is_password);
            recreated = true;
        } else if (!inst) {
            if (app->native_input_count == app->native_input_cap) {
                size_t nc = app->native_input_cap ? app->native_input_cap * 2 : 8;
                HostNativeInputInst *arr = realloc(app->native_inputs, nc * sizeof(HostNativeInputInst));
                if (!arr) continue;
                app->native_inputs = arr;
                app->native_input_cap = nc;
            }
            inst = &app->native_inputs[app->native_input_count++];
            host_native_input_create_slot(app, inst, (uint32_t)n->id, multiline, is_password);
        }

        inst->seen = true;
        inst->is_password = is_password;
        inst->read_only = read_only;
        inst->enabled = enabled;
        inst->syncing = true;

        if (multiline) {
            GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(inst->editor));
            GtkTextIter s, e;
            gtk_text_buffer_get_bounds(buf, &s, &e);
            char *cur = gtk_text_buffer_get_text(buf, &s, &e, FALSE);
            if (!cur || strcmp(cur, val) != 0) {
                host_native_input_clear_ime_flag(inst->editor);
                gtk_text_buffer_set_text(buf, val, -1);
            }
            g_free(cur);
            gtk_text_view_set_editable(GTK_TEXT_VIEW(inst->editor), !read_only);
            gtk_text_view_set_input_purpose(GTK_TEXT_VIEW(inst->editor), host_input_purpose(mn));
        } else if (is_password && LP_IS_PASSWORD_SURFACE(inst->editor)) {
            LpPasswordSurface *pw = LP_PASSWORD_SURFACE(inst->editor);
            const char *cur = lp_password_surface_get_text_utf8(pw);
            if (!cur || strcmp(cur, val) != 0) {
                lp_password_surface_set_text_utf8(pw, val);
            }
            if (!inst->last_placeholder || strcmp(inst->last_placeholder, ph) != 0) {
                lp_password_surface_set_placeholder_text(pw, ph);
                free(inst->last_placeholder);
                inst->last_placeholder = strdup(ph);
            }
            lp_password_surface_set_editable(pw, !read_only);
        } else {
            const char *cur = gtk_editable_get_text(GTK_EDITABLE(inst->editor));
            if (!cur || strcmp(cur, val) != 0) {
                host_native_input_clear_ime_flag(inst->editor);
                gtk_editable_set_text(GTK_EDITABLE(inst->editor), val);
            }
            gtk_text_set_visibility(GTK_TEXT(inst->editor), TRUE);
            if (!inst->last_placeholder || strcmp(inst->last_placeholder, ph) != 0) {
                gtk_text_set_placeholder_text(GTK_TEXT(inst->editor), ph);
                free(inst->last_placeholder);
                inst->last_placeholder = strdup(ph);
            }
            gtk_editable_set_editable(GTK_EDITABLE(inst->editor), !read_only);
            gtk_text_set_input_purpose(GTK_TEXT(inst->editor), host_input_purpose(mn));
        }
        {
            /* Disabling or hiding a focused widget synchronously emits focus-leave in GTK4;
             * suppress re-entrant Lean blur/relayout while reconciling native slots. */
            bool prev_syncing_focus = app->native_inputs_syncing_focus;
            app->native_inputs_syncing_focus = true;
            gtk_widget_set_sensitive(inst->editor, enabled ? TRUE : FALSE);
            if (inst->accessible && inst->accessible != inst->editor) {
                gtk_widget_set_sensitive(inst->accessible, enabled ? TRUE : FALSE);
            }
            app->native_inputs_syncing_focus = prev_syncing_focus;
        }
        host_native_input_apply_css(inst, &n->style);
        inst->last_synced_gen = app->generation;

        /* Geometry synchronization */
        bool visible = n->laid_out && lp_layout_used_display(n) != LP_DISP_NONE && lp_layout_used_visible(n);
        float box_h = (n->error_height > 0.0f) ? fmaxf(0.0f, n->height - n->error_height) : n->height;
        float vx = 0.0f, vy = 0.0f;
        lp_styled_doc_viewport_origin(n, &vx, &vy);
        float cw = fmaxf(0.0f, n->width - n->pad_left - n->pad_right);
        float ch = fmaxf(0.0f, box_h - n->pad_top - n->pad_bottom);
        int rx = (int)lroundf(vx + n->pad_left);
        int ry = (int)lroundf(vy + n->pad_top);
        int rw = (int)lroundf(cw);
        int rh = (int)lroundf(ch);
        bool any_moved = false;
        if (!visible || rw < 2 || rh < 2 ||
            rx + rw < 0 || ry + rh < 0 ||
            rx > (int)ceilf(app->vp.width_px) || ry > (int)ceilf(app->vp.height_px)) {
            bool prev_syncing_focus = app->native_inputs_syncing_focus;
            app->native_inputs_syncing_focus = true;
            gtk_widget_set_visible(inst->container, FALSE);
            app->native_inputs_syncing_focus = prev_syncing_focus;
        } else {
            if (!inst->placed || inst->last_x != rx || inst->last_y != ry) {
                inst->last_x = rx;
                inst->last_y = ry;
                inst->placed = true;
                any_moved = true;
            }
            if (inst->last_w != rw || inst->last_h != rh) {
                gtk_widget_set_size_request(inst->container, rw, rh);
                inst->last_w = rw;
                inst->last_h = rh;
                any_moved = true;
            }
            gtk_widget_set_visible(inst->container, TRUE);
            if (any_moved) {
                gtk_widget_queue_allocate(app->overlay);
            }
        }
        if (recreated && restore_focus && enabled && visible && gtk_widget_get_visible(inst->container)) {
            bool prev_syncing_focus = app->native_inputs_syncing_focus;
            app->native_inputs_syncing_focus = true;
            gtk_widget_grab_focus(inst->editor);
            if (!multiline) {
                if (LP_IS_PASSWORD_SURFACE(inst->editor)) {
                    if (has_saved_sel) {
                        lp_password_surface_select_region(LP_PASSWORD_SURFACE(inst->editor), saved_sel_s, saved_sel_e);
                    } else if (saved_pos >= 0) {
                        lp_password_surface_set_position(LP_PASSWORD_SURFACE(inst->editor), saved_pos);
                    }
                } else {
                    if (has_saved_sel) {
                        gtk_editable_select_region(GTK_EDITABLE(inst->editor), saved_sel_s, saved_sel_e);
                    } else if (saved_pos >= 0) {
                        gtk_editable_set_position(GTK_EDITABLE(inst->editor), saved_pos);
                    }
                }
            }
            app->native_inputs_syncing_focus = prev_syncing_focus;
        }
        inst->syncing = false;
    }

    /* Unmount removed inputs cleanly */
    size_t keep = 0;
    for (size_t i = 0; i < app->native_input_count; i++) {
        if (app->native_inputs[i].seen) {
            if (keep != i) app->native_inputs[keep] = app->native_inputs[i];
            keep++;
        } else {
            host_native_input_release_slot(app, &app->native_inputs[i]);
        }
    }
    app->native_input_count = keep;
    app->syncing_layout = prev_syncing_layout;
}

/* Fast scroll-only geometry reposition of mounted native inputs without full layout rebuild */
static void host_reposition_native_inputs(HostApp *app) {
    if (!app || app->cfg.headless || !app->overlay || !app->frame) return;
    bool any_moved = false;
    bool prev_syncing_focus = app->native_inputs_syncing_focus;
    app->native_inputs_syncing_focus = true;
    for (size_t i = 0; i < app->native_input_count; i++) {
        HostNativeInputInst *inst = &app->native_inputs[i];
        if (!inst->container) continue;
        const LpLayoutNode *n = lp_native_frame_find(app->frame, (int64_t)inst->node_id);
        if (!n || !n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE || !lp_layout_used_visible(n)) {
            gtk_widget_set_visible(inst->container, FALSE);
            continue;
        }
        float box_h = (n->error_height > 0.0f) ? fmaxf(0.0f, n->height - n->error_height) : n->height;
        float vx = 0.0f, vy = 0.0f;
        lp_styled_doc_viewport_origin(n, &vx, &vy);
        int rx = (int)lroundf(vx + n->pad_left);
        int ry = (int)lroundf(vy + n->pad_top);
        int rw = (int)lroundf(fmaxf(0.0f, n->width - n->pad_left - n->pad_right));
        int rh = (int)lroundf(fmaxf(0.0f, box_h - n->pad_top - n->pad_bottom));
        if (rw < 2 || rh < 2 ||
            rx + rw < 0 || ry + rh < 0 ||
            rx > (int)ceilf(app->vp.width_px) || ry > (int)ceilf(app->vp.height_px)) {
            gtk_widget_set_visible(inst->container, FALSE);
        } else {
            if (!inst->placed || inst->last_x != rx || inst->last_y != ry) {
                inst->last_x = rx;
                inst->last_y = ry;
                inst->placed = true;
                any_moved = true;
            }
            if (inst->last_w != rw || inst->last_h != rh) {
                gtk_widget_set_size_request(inst->container, rw, rh);
                inst->last_w = rw;
                inst->last_h = rh;
                any_moved = true;
            }
            gtk_widget_set_visible(inst->container, TRUE);
        }
    }
    app->native_inputs_syncing_focus = prev_syncing_focus;
    if (any_moved) {
        gtk_widget_queue_allocate(app->overlay);
    }
}

static bool host_native_input_focus_node(HostApp *app, int64_t node_id) {
    HostNativeInputInst *inst = host_native_input_find(app, node_id);
    if (!inst || !inst->editor || !gtk_widget_get_visible(inst->container)) return false;
    bool prev_syncing_focus = app->native_inputs_syncing_focus;
    app->native_inputs_syncing_focus = true;
    gtk_widget_grab_focus(inst->editor);
    app->native_inputs_syncing_focus = prev_syncing_focus;
    return true;
}

static void host_native_inputs_destroy(HostApp *app) {
    if (!app) return;
    for (size_t i = 0; i < app->native_input_count; i++) {
        host_native_input_release_slot(app, &app->native_inputs[i]);
    }
    free(app->native_inputs);
    app->native_inputs = NULL;
    app->native_input_count = 0;
    app->native_input_cap = 0;
}
