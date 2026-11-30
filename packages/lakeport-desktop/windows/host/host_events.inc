/*
 * Lakeport Desktop (Windows) — Pointer, Touch, Pen, Mouse, Wheel, Keyboard & Fallback IMM32 IME
 *
 * Included by lakeport_windows_host.cpp (single-TU compatible).
 *
 * Architecture:
 *   - Canonical LpElementEvent dispatch for pointer/touch/pen (via dynamic GetPointerInfo
 *     from user32.dll), right-click/context menu, double-click, scroll, hover/leave,
 *     and keyDown/keyUp.
 *   - Zero data-submit / data-hotkey DOM hacks: Enter dispatches canonical LP_EVENT_SUBMIT
 *     (or activates a focused clickable element via LP_EVENT_CLICK); Tab / Shift+Tab runs
 *     real focus traversal via host_uia.inc.
 *   - When a real Win32 child EDIT control is mounted for an input node, native Win32
 *     handles all text editing, selection, clipboard, context menu, and IME directly;
 *     the canvas UTF-8 editor + IMM32 path remains only as a headless/unmounted fallback.
 */

/* Forward declarations from host_frame_pipeline.inc / host_native_inputs.inc / host_uia.inc */
static void host_mark_layout_dirty(HostApp *app);
static void host_mark_paint_dirty(HostApp *app);
static void host_relayout_and_redraw(HostApp *app);
static bool host_apply_scroll_fast_path(HostApp *app, int64_t node_id, float nx, float ny);
static void ensure_frame_timer(HostApp *app);
static bool lpw_native_edit_dispatch_submit(HostApp *app, uint32_t node_id);
static bool lpw_native_edit_is_mounted(const HostApp *app, int64_t node_id);
static bool lpw_native_edit_focus_node(HostApp *app, int64_t node_id);

/* ---- Coordinate & Canonical Element Event Helpers -------------------------------------------- */

static void node_viewport_origin(const LpLayoutNode *n, float *ox, float *oy) {
    lp_styled_doc_viewport_origin(n, ox, oy);
}

static int64_t lpw_milli(HostApp *app, double v) {
    int64_t out = 0;
    if (lp_event_milli(v, &out)) return out;
    app->terminal = true;
    snprintf(app->terminal_msg, sizeof(app->terminal_msg), "event coordinate out of range");
    return 0;
}

static uint64_t lpw_mouse_buttons_mask(WPARAM wp) {
    uint64_t b = 0u;
    if (wp & MK_LBUTTON) b |= 1u;
    if (wp & MK_RBUTTON) b |= 2u;
    if (wp & MK_MBUTTON) b |= 4u;
    return b;
}

static int64_t lpw_event_target(HostApp *app, float x, float y, LpElementEventKind kind) {
    if (!app || !app->frame) return -1;
    const LpStyledDocument *doc = host_doc(app);
    const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
    if (!doc || !m) return -1;
    const LpLayoutNode *n = lp_styled_doc_hit_test(doc, x, y, false);
    if (!n) n = lp_styled_doc_hit_scroll_container(doc, x, y);
    for (; n; n = n->parent) {
        if (n->id < 0 || !n->enabled) continue;
        LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, (uint32_t)n->id);
        if (mn && mn->enabled && mn->element && lp_element_props_subscribed(mn->element, kind)) {
            return n->id;
        }
    }
    return -1;
}

static int64_t lpw_root_key_target(HostApp *app, LpElementEventKind kind) {
    if (!app || !app->frame) return -1;
    const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
    if (!m || m->root_count == 0 || m->count == 0) return -1;
    uint32_t *queue = (uint32_t *)malloc(m->count * sizeof(uint32_t));
    if (!queue) return -1;
    size_t head = 0, tail = 0;
    for (size_t i = 0; i < m->root_count && tail < m->count; i++) {
        queue[tail++] = m->root_ids[i];
    }
    int64_t found = -1;
    while (head < tail) {
        uint32_t id = queue[head++];
        LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, id);
        if (!mn) continue;
        if (mn->enabled && mn->element && lp_element_props_subscribed(mn->element, kind)) {
            found = (int64_t)id;
            break;
        }
        for (size_t c = 0; c < mn->child_count && tail < m->count; c++) {
            queue[tail++] = mn->children[c];
        }
    }
    free(queue);
    return found;
}

static int64_t lpw_key_target(HostApp *app, LpElementEventKind kind) {
    if (!app || !app->frame) return -1;
    if (app->inter.focus_id < 0) return lpw_root_key_target(app, kind);
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), app->inter.focus_id);
    const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
    if (!m) return -1;
    for (; n; n = n->parent) {
        if (n->id < 0 || !n->enabled) continue;
        LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, (uint32_t)n->id);
        if (mn && mn->enabled && mn->element && lp_element_props_subscribed(mn->element, kind)) {
            return n->id;
        }
    }
    return -1;
}

static bool lpw_deliver_at(HostApp *app, float x, float y, const LpElementEvent *ev, uint32_t gen) {
    if (!app || app->terminal || !ev) return false;
    int64_t id = lpw_event_target(app, x, y, ev->kind);
    if (id < 0) return false;
    if (host_send_element_event(app, (uint32_t)id, gen, ev)) {
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return true;
    }
    return false;
}

static bool lpw_ascii_prefix_ieq(const char *s, const char *prefix) {
    if (!s || !prefix) return false;
    while (*prefix) {
        unsigned char a = (unsigned char)*s++;
        unsigned char b = (unsigned char)*prefix++;
        if (a >= 'A' && a <= 'Z') a = (unsigned char)(a + ('a' - 'A'));
        if (a != b) return false;
    }
    return true;
}

static bool lpw_href_is_safe_external(const char *href) {
    if (!href || !href[0]) return false;
    return lpw_ascii_prefix_ieq(href, "http://") ||
           lpw_ascii_prefix_ieq(href, "https://") ||
           lpw_ascii_prefix_ieq(href, "mailto:");
}

static bool lpw_mirror_is_link(const LpMirrorNode *mn) {
    LpElementContentKind ck = LP_CONTENT_CONTAINER;
    return mn && mn->enabled && mn->element &&
           lp_element_props_kind(mn->element, &ck) && ck == LP_CONTENT_LINK;
}

static const LpLayoutNode *lpw_enclosing_link(HostApp *app, const LpLayoutNode *hit) {
    if (!app || !app->frame) return NULL;
    const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
    for (const LpLayoutNode *n = hit; n; n = n->parent) {
        if (n->id < 0 || !n->enabled) continue;
        const LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, (uint32_t)n->id);
        if (lpw_mirror_is_link(mn)) return n;
    }
    return NULL;
}

static void lpw_open_external_uri(HostApp *app, const char *href) {
    if (!app || app->cfg.headless || !lpw_href_is_safe_external(href)) return;
    wchar_t *wurl = lpw_utf8_to_wide(href);
    if (wurl) {
        ShellExecuteW(app->hwnd, L"open", wurl, NULL, NULL, SW_SHOWNORMAL);
        free(wurl);
    }
}

static const LpLayoutNode *lpw_click_target(HostApp *app, float x, float y, const char **out_external_href) {
    if (out_external_href) *out_external_href = NULL;
    if (!app || !app->frame) return NULL;
    const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
    for (const LpLayoutNode *n = lp_styled_doc_hit_test(host_doc(app), x, y, false); n; n = n->parent) {
        if (n->id < 0 || !n->enabled) continue;
        const LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, (uint32_t)n->id);
        if (!mn || !mn->enabled || !mn->element) continue;
        if (lp_element_props_subscribed(mn->element, LP_EVENT_CLICK)) {
            return n;
        }
        if (lpw_mirror_is_link(mn)) {
            const char *href = lp_element_attr(mn->element, "href");
            if (lpw_href_is_safe_external(href)) {
                if (out_external_href) *out_external_href = href;
                return n;
            }
        }
    }
    return NULL;
}

/* ---- Dynamic Win8+ Pointer Input (WM_POINTER* via user32.dll, zero SDK version requirement) -- */

#ifndef WM_POINTERUPDATE
#define WM_POINTERUPDATE          0x0245
#define WM_POINTERDOWN            0x0246
#define WM_POINTERUP              0x0247
#define WM_POINTERCAPTURECHANGED  0x024C
#endif

#define LPW_PT_POINTER  1u
#define LPW_PT_TOUCH    2u
#define LPW_PT_PEN      3u
#define LPW_PT_MOUSE    4u

#define LPW_POINTER_FLAG_FIRSTBUTTON  0x00000010u
#define LPW_POINTER_FLAG_SECONDBUTTON 0x00000020u
#define LPW_POINTER_FLAG_THIRDBUTTON  0x00000040u
#define LPW_POINTER_FLAG_CANCELED     0x00008000u

/* Exact Windows POINTER_INFO layout on x64 (96 bytes) */
struct LPW_POINTER_INFO {
    DWORD      pointerType;
    UINT32     pointerId;
    UINT32     frameId;
    UINT32     pointerFlags;
    HANDLE     sourceDevice;
    HWND       hwndTarget;
    POINT      ptPixelLocation;
    POINT      ptHimetricLocation;
    POINT      ptPixelLocationRaw;
    POINT      ptHimetricLocationRaw;
    DWORD      dwTime;
    UINT32     historyCount;
    INT32      InputData;
    DWORD      dwKeyStates;
    UINT64     PerformanceCount;
    INT32      ButtonChangeType;
};

typedef BOOL (WINAPI *PFN_GetPointerInfo)(UINT32 pointerId, LPW_POINTER_INFO *pointerInfo);

struct LpwPointerApi {
    bool initialized;
    PFN_GetPointerInfo get_pointer_info;
};
static LpwPointerApi g_lpw_pointer = {};

static void lpw_pointer_load(void) {
    if (g_lpw_pointer.initialized) return;
    g_lpw_pointer.initialized = true;
    HMODULE u32 = GetModuleHandleW(L"user32.dll");
    if (u32) {
        g_lpw_pointer.get_pointer_info = (PFN_GetPointerInfo)(void *)GetProcAddress(u32, "GetPointerInfo");
    }
}

/* Handles WM_POINTERDOWN / UPDATE / UP / CAPTURECHANGED for touch & pen (leaving PT_MOUSE to
 * standard mouse path so mouse events are never duplicated). Returns true if handled. */
static bool on_win_pointer(HostApp *app, UINT msg, WPARAM wp) {
    lpw_pointer_load();
    if (!g_lpw_pointer.get_pointer_info) return false;
    UINT32 pid = (UINT32)LOWORD(wp);
    LPW_POINTER_INFO pi = {};
    if (!g_lpw_pointer.get_pointer_info(pid, &pi)) return false;
    if (pi.pointerType == LPW_PT_MOUSE) return false;

    HOST_READ(app);
    if (!host_reader || app->terminal) return false;

    POINT pt = pi.ptPixelLocation;
    ScreenToClient(app->hwnd, &pt);
    float sc = app->scale > 0.0f ? app->scale : 1.0f;
    float x = (float)pt.x / sc;
    float y = (float)pt.y / sc;
    app->pointer_x = x;
    app->pointer_y = y;
    app->pointer_event_count++;

    uint64_t buttons = 0u;
    if (pi.pointerFlags & LPW_POINTER_FLAG_FIRSTBUTTON)  buttons |= 1u;
    if (pi.pointerFlags & LPW_POINTER_FLAG_SECONDBUTTON) buttons |= 2u;
    if (pi.pointerFlags & LPW_POINTER_FLAG_THIRDBUTTON)  buttons |= 4u;

    LpPointerData pd = {};
    pd.pointer_id = (uint64_t)pi.pointerId;
    pd.x = lpw_milli(app, x);
    pd.y = lpw_milli(app, y);
    pd.buttons = buttons;
    pd.pressure = (msg == WM_POINTERUP || msg == WM_POINTERCAPTURECHANGED) ? 0u : 500u;
    pd.modifiers = lpw_current_modifiers();

    uint32_t gen = lp_native_frame_generation(host_frame(app));
    LpElementEvent pev = {};
    if (msg == WM_POINTERDOWN) pev.kind = LP_EVENT_POINTER_DOWN;
    else if (msg == WM_POINTERUPDATE) pev.kind = LP_EVENT_POINTER_MOVE;
    else if (msg == WM_POINTERUP) pev.kind = (pi.pointerFlags & LPW_POINTER_FLAG_CANCELED)
                                                 ? LP_EVENT_POINTER_CANCEL
                                                 : LP_EVENT_POINTER_UP;
    else pev.kind = LP_EVENT_POINTER_CANCEL;
    pev.data.pointer = pd;
    lpw_deliver_at(app, x, y, &pev, gen);

    if (pi.pointerType == LPW_PT_TOUCH) {
        LpElementEvent tev = {};
        if (msg == WM_POINTERDOWN) tev.kind = LP_EVENT_TOUCH_START;
        else if (msg == WM_POINTERUPDATE) tev.kind = LP_EVENT_TOUCH_MOVE;
        else if (msg == WM_POINTERUP) tev.kind = (pi.pointerFlags & LPW_POINTER_FLAG_CANCELED)
                                                     ? LP_EVENT_TOUCH_CANCEL
                                                     : LP_EVENT_TOUCH_END;
        else tev.kind = LP_EVENT_TOUCH_CANCEL;
        tev.data.touch.contacts = &pd;
        tev.data.touch.count = 1u;
        lpw_deliver_at(app, x, y, &tev, gen);
    }

    /* Let Windows continue mouse promotion for standard click/focus behavior */
    return false;
}

/* ---- Mouse, Drag-and-Drop, Right-Click, Double-Click & Wheel --------------------------------- */

static void lpw_edit_click_position(HostApp *app, const LpLayoutNode *hit, float x, bool select_all);
static void lpw_ime_clear_preedit(HostApp *app);
static void lpw_ime_sync_caret(HostApp *app);

static void on_mouse_move(HostApp *app, float x, float y, WPARAM wp) {
    HOST_READ(app);
    if (!host_reader) return;
    app->pointer_x = x;
    app->pointer_y = y;
    if (!app->tracking_leave) {
        TRACKMOUSEEVENT tme = {sizeof(tme), TME_LEAVE, app->hwnd, 0};
        TrackMouseEvent(&tme);
        app->tracking_leave = true;
    }

    /* Deliver canonical LP_EVENT_POINTER_MOVE only if a node subscribes */
    if (lpw_event_target(app, x, y, LP_EVENT_POINTER_MOVE) >= 0) {
        LpElementEvent pev = {};
        pev.kind = LP_EVENT_POINTER_MOVE;
        pev.data.pointer.pointer_id = 1u;
        pev.data.pointer.x = lpw_milli(app, x);
        pev.data.pointer.y = lpw_milli(app, y);
        pev.data.pointer.buttons = lpw_mouse_buttons_mask(wp);
        pev.data.pointer.pressure = pev.data.pointer.buttons ? 500u : 0u;
        pev.data.pointer.modifiers = lpw_current_modifiers();
        lpw_deliver_at(app, x, y, &pev, lp_native_frame_generation(host_frame(app)));
    }

    if (app->mouse_down && app->drag_candidate) {
        float dx = x - app->drag_start_x, dy = y - app->drag_start_y;
        if (app->inter.dragging_id == -1 && hypotf(dx, dy) >= 6.0f) {
            app->inter.dragging_id = app->drag_source_id;
            app->inter.active_id = -1;
            host_mark_layout_dirty(app);
            host_relayout_and_redraw(app);
        }
        if (app->inter.dragging_id != -1) {
            const LpLayoutNode *dz = lp_styled_doc_hit_drop_zone(host_doc(app), x, y);
            int64_t next_over = dz ? dz->id : -1;
            if (next_over != app->inter.drop_over_id) {
                app->inter.drop_over_id = next_over;
                host_mark_layout_dirty(app);
                host_relayout_and_redraw(app);
            } else {
                host_mark_paint_dirty(app); /* paint-only ghost follow without layout */
            }
            return;
        }
    }
    const LpLayoutNode *hit = lp_styled_doc_hit_test(host_doc(app), x, y, false);
    int64_t next_hover = hit ? hit->id : -1;
    if (next_hover != app->inter.hover_id) {
        app->inter.hover_id = next_hover;
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
}

static void on_mouse_down(HostApp *app, float x, float y, bool dblclk, WPARAM wp) {
    HOST_READ(app);
    if (!host_reader) return;
    app->pointer_x = x;
    app->pointer_y = y;
    app->focus_visible = false;
    if (dblclk) app->dblclick_count++;

    const LpLayoutNode *hit = lp_styled_doc_hit_test(host_doc(app), x, y, true);
    int64_t next_focus = (hit && hit->kind == LP_LN_INPUT && hit->enabled) ? hit->id : -1;
    if (next_focus < 0) {
        const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
        for (const LpLayoutNode *n = lp_styled_doc_hit_test(host_doc(app), x, y, false); n && m; n = n->parent) {
            if (n->id < 0 || !n->enabled) continue;
            const LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, (uint32_t)n->id);
            if (mn && mn->enabled && mn->element &&
                (lp_element_props_subscribed(mn->element, LP_EVENT_FOCUS) ||
                 lp_element_props_subscribed(mn->element, LP_EVENT_KEY_DOWN) ||
                 lp_element_props_subscribed(mn->element, LP_EVENT_KEY_UP))) {
                next_focus = n->id;
                break;
            }
        }
    }

    bool handed_to_native = (!app->cfg.headless && next_focus >= 0 &&
                             lpw_native_edit_is_mounted(app, next_focus) &&
                             lpw_native_edit_focus_node(app, next_focus));
    if (!handed_to_native) {
        SetFocus(app->hwnd);
        SetCapture(app->hwnd);
        app->mouse_down = true;
    }

    const LpLayoutNode *click_hit = lpw_click_target(app, x, y, NULL);
    int64_t next_active = click_hit ? click_hit->id : -1;
    int64_t prev_focus = app->inter.focus_id;
    uint32_t gen = lp_native_frame_generation(host_frame(app));
    bool changed = (prev_focus != next_focus) || (app->inter.active_id != next_active);
    app->inter.focus_id = next_focus;
    app->inter.active_id = next_active;

    if (prev_focus != next_focus) {
        lpw_ime_clear_preedit(app);
        LpElementEvent ev = {};
        if (prev_focus >= 0) {
            ev.kind = LP_EVENT_BLUR;
            host_send_element_event(app, (uint32_t)prev_focus, gen, &ev);
        }
        if (next_focus >= 0) {
            ev.kind = LP_EVENT_FOCUS;
            host_send_element_event(app, (uint32_t)next_focus, gen, &ev);
        }
        host_process_queued_work(app, false);
    }

    if (!handed_to_native && hit && hit->kind == LP_LN_INPUT && hit->enabled && hit->id == next_focus) {
        lpw_edit_click_position(app, hit, x, dblclk);
        changed = true;
    }

    /* Canonical LP_EVENT_POINTER_DOWN */
    {
        LpElementEvent pev = {};
        pev.kind = LP_EVENT_POINTER_DOWN;
        pev.data.pointer.pointer_id = 1u;
        pev.data.pointer.x = lpw_milli(app, x);
        pev.data.pointer.y = lpw_milli(app, y);
        pev.data.pointer.buttons = lpw_mouse_buttons_mask(wp) | 1u;
        pev.data.pointer.pressure = 500u;
        pev.data.pointer.modifiers = lpw_current_modifiers();
        lpw_deliver_at(app, x, y, &pev, gen);
    }

    /* Drag candidate: nearest draggable ancestor of raw hit (never directly on a button/input) */
    app->drag_candidate = false;
    app->drag_source_id = -1;
    const LpLayoutNode *raw = lp_styled_doc_hit_test(host_doc(app), x, y, false);
    if (!handed_to_native && raw && raw->kind != LP_LN_BUTTON && raw->kind != LP_LN_INPUT) {
        for (const LpLayoutNode *cur = raw; cur; cur = cur->parent) {
            if (cur->draggable && cur->id >= 0) {
                app->drag_candidate = true;
                app->drag_source_id = cur->id;
                app->drag_payload_id = cur->drag_payload_id;
                app->drag_start_x = x;
                app->drag_start_y = y;
                float ox = 0, oy = 0;
                node_viewport_origin(cur, &ox, &oy);
                app->drag_grab_dx = x - ox;
                app->drag_grab_dy = y - oy;
                break;
            }
        }
    }
    lpw_ime_sync_caret(app);
    if (prev_focus != next_focus) lpw_uia_notify_focus(app);
    if (changed) {
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
}

static void on_mouse_up(HostApp *app, float x, float y, WPARAM wp) {
    char *pending_uri = NULL;
    {
        HOST_READ(app);
        if (!host_reader) return;
        if (GetCapture() == app->hwnd) ReleaseCapture();
        app->mouse_down = false;
        int64_t pressed_id = app->inter.active_id;
        app->inter.active_id = -1;

        uint32_t gen = lp_native_frame_generation(host_frame(app));
        {
            LpElementEvent pev = {};
            pev.kind = LP_EVENT_POINTER_UP;
            pev.data.pointer.pointer_id = 1u;
            pev.data.pointer.x = lpw_milli(app, x);
            pev.data.pointer.y = lpw_milli(app, y);
            pev.data.pointer.buttons = lpw_mouse_buttons_mask(wp);
            pev.data.pointer.pressure = 0u;
            pev.data.pointer.modifiers = lpw_current_modifiers();
            lpw_deliver_at(app, x, y, &pev, gen);
        }

        if (app->inter.dragging_id != -1) {
            const LpLayoutNode *dz = lp_styled_doc_hit_drop_zone(host_doc(app), x, y);
            uint32_t payload_id = app->drag_payload_id;
            app->inter.dragging_id = -1;
            app->inter.drop_over_id = -1;
            app->drag_candidate = false;
            if (dz) {
                LpByteBuf p;
                lp_buf_init(&p);
                if (lp_codec_encode_drag_drop(payload_id, dz->drop_zone_id, &p)) {
                    host_send_named(app, LP_NAMED_DRAG_DROP, p.data, p.len);
                    host_process_queued_work(app, false);
                }
                lp_buf_free(&p);
            }
        } else {
            app->drag_candidate = false;
            const char *external_href = NULL;
            const LpLayoutNode *hit = lpw_click_target(app, x, y, &external_href);
            if (hit && hit->enabled && hit->id >= 0 && (pressed_id == -1 || pressed_id == hit->id)) {
                if (external_href) {
                    size_t len = strlen(external_href);
                    pending_uri = (char *)malloc(len + 1);
                    if (pending_uri) memcpy(pending_uri, external_href, len + 1);
                } else {
                    host_send_press(app, (uint32_t)hit->id);
                    host_process_queued_work(app, false);
                }
            }
        }
    }
    if (pending_uri) {
        lpw_open_external_uri(app, pending_uri);
        free(pending_uri);
    }
    host_mark_layout_dirty(app);
    host_relayout_and_redraw(app);
}

static void on_right_button(HostApp *app, float x, float y, bool down, WPARAM wp) {
    HOST_READ(app);
    if (!host_reader) return;
    app->pointer_x = x;
    app->pointer_y = y;
    if (down) app->context_menu_count++;
    LpElementEvent pev = {};
    pev.kind = down ? LP_EVENT_POINTER_DOWN : LP_EVENT_POINTER_UP;
    pev.data.pointer.pointer_id = 1u;
    pev.data.pointer.x = lpw_milli(app, x);
    pev.data.pointer.y = lpw_milli(app, y);
    pev.data.pointer.buttons = down ? (lpw_mouse_buttons_mask(wp) | 2u) : lpw_mouse_buttons_mask(wp);
    pev.data.pointer.pressure = down ? 500u : 0u;
    pev.data.pointer.modifiers = lpw_current_modifiers();
    lpw_deliver_at(app, x, y, &pev, lp_native_frame_generation(host_frame(app)));
}

static void lpw_scroll_apply_and_notify(HostApp *app, const LpLayoutNode *sc, float nx, float ny) {
    if (!app || !sc || app->terminal) return;
    float old_x = sc->scroll_offset_x;
    float old_y = sc->scroll_offset_y;
    host_apply_scroll_fast_path(app, sc->id, nx, ny);
    const LpMirrorNode *mn = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)sc->id);
    if (mn && mn->enabled && mn->element && lp_element_props_subscribed(mn->element, LP_EVENT_SCROLL)) {
        LpElementEvent sev = {};
        sev.kind = LP_EVENT_SCROLL;
        sev.data.scroll.x = lpw_milli(app, nx);
        sev.data.scroll.y = lpw_milli(app, ny);
        sev.data.scroll.delta_x = lpw_milli(app, nx - old_x);
        sev.data.scroll.delta_y = lpw_milli(app, ny - old_y);
        if (host_send_element_event(app, (uint32_t)sc->id, lp_native_frame_generation(host_frame(app)), &sev)) {
            host_process_queued_work(app, false);
        }
    }
}

static void on_wheel(HostApp *app, float x, float y, float notches_y, float notches_x) {
    HOST_READ(app);
    if (!host_reader) return;
    if (notches_x == 0.0f && notches_y == 0.0f) return;
    UINT lines = 3;
    SystemParametersInfoW(SPI_GETWHEELSCROLLLINES, 0, &lines, 0);
    if (lines == 0 || lines == WHEEL_PAGESCROLL) lines = 3;
    float step = 12.0f * (float)lines;
    bool precision_touchpad = (fabsf(notches_x) > 0.0f && fabsf(notches_x) < 0.75f) ||
                              (fabsf(notches_y) > 0.0f && fabsf(notches_y) < 0.75f);
    float tx = 0.0f, ty = 0.0f;
    const LpLayoutNode *sc = lp_scroll_chain_step(host_doc(app), x, y, notches_x * step, notches_y * step, &tx, &ty);
    if (!sc) return;
    if (precision_touchpad) {
        app->smooth_on = false;
        lpw_scroll_apply_and_notify(app, sc, tx, ty);
        return;
    }
    if (!app->smooth_on || app->smooth_id != sc->id) {
        app->smooth_id = sc->id;
        app->smooth_tx = tx;
        app->smooth_ty = ty;
    } else {
        float raw_x = app->smooth_tx + notches_x * step;
        float raw_y = app->smooth_ty + notches_y * step;
        if (raw_x < 0.0f) raw_x = 0.0f;
        if (raw_y < 0.0f) raw_y = 0.0f;
        float sx = raw_x, sy = raw_y;
        lp_scroll_snap_resolve(sc, sc->scroll_offset_x, sc->scroll_offset_y, raw_x, raw_y, &sx, &sy);
        app->smooth_tx = sx;
        app->smooth_ty = sy;
    }
    if (app->smooth_tx < 0.0f) app->smooth_tx = 0.0f;
    if (app->smooth_ty < 0.0f) app->smooth_ty = 0.0f;
    app->smooth_on = true;
    ensure_frame_timer(app);
}

static void smooth_scroll_tick(HostApp *app) {
    HOST_READ(app);
    if (!host_reader || !app->smooth_on) return;
    const LpLayoutNode *sc = lp_styled_doc_find_by_id(host_doc(app), app->smooth_id);
    if (!sc) {
        app->smooth_on = false;
        return;
    }
    const LpOverflow ox = lp_layout_used_overflow_x(sc), oy = lp_layout_used_overflow_y(sc);
    const bool allow_x = ox == LP_OVERFLOW_AUTO || ox == LP_OVERFLOW_SCROLL;
    const bool allow_y = oy == LP_OVERFLOW_AUTO || oy == LP_OVERFLOW_SCROLL;
    if (!allow_x && !allow_y) { app->smooth_on = false; return; }
    float cx = sc->scroll_offset_x, cy = sc->scroll_offset_y;
    if (!allow_x) app->smooth_tx = cx;
    if (!allow_y) app->smooth_ty = cy;
    float nx = cx + (app->smooth_tx - cx) * 0.35f;
    float ny = cy + (app->smooth_ty - cy) * 0.35f;
    if (fabsf(app->smooth_tx - nx) < 0.5f && fabsf(app->smooth_ty - ny) < 0.5f) {
        nx = app->smooth_tx;
        ny = app->smooth_ty;
        app->smooth_on = false;
    }
    lpw_scroll_apply_and_notify(app, sc, nx, ny);
    sc = lp_native_frame_find(app->frame, app->smooth_id);
    if (!sc) { app->smooth_on = false; return; }
    if (fabsf(sc->scroll_offset_x - nx) > 0.01f) app->smooth_tx = sc->scroll_offset_x;
    if (fabsf(sc->scroll_offset_y - ny) > 0.01f) app->smooth_ty = sc->scroll_offset_y;
    if (fabsf(app->smooth_tx - sc->scroll_offset_x) <= 0.01f &&
        fabsf(app->smooth_ty - sc->scroll_offset_y) <= 0.01f) app->smooth_on = false;
}

/* ---- Thread-Safe Key Naming & Canonical Keyboard Events -------------------------------------- */

static const char *lpw_vk_key_name(WPARAM vk, char *buf, size_t cap) {
    switch (vk) {
        case VK_ESCAPE: return "Escape";
        case VK_RETURN: return "Enter";
        case VK_TAB:    return "Tab";
        case VK_DELETE: return "Delete";
        case VK_BACK:   return "Backspace";
        case VK_SPACE:  return " ";
        case VK_LEFT:   return "ArrowLeft";
        case VK_RIGHT:  return "ArrowRight";
        case VK_UP:     return "ArrowUp";
        case VK_DOWN:   return "ArrowDown";
        case VK_HOME:   return "Home";
        case VK_END:    return "End";
        case VK_PRIOR:  return "PageUp";
        case VK_NEXT:   return "PageDown";
        default: break;
    }
    if (vk >= VK_F1 && vk <= VK_F12) {
        snprintf(buf, cap, "F%d", (int)(vk - VK_F1 + 1));
        return buf;
    }
    if ((vk >= 'A' && vk <= 'Z') || (vk >= '0' && vk <= '9')) {
        bool shift = (GetKeyState(VK_SHIFT) & 0x8000) != 0;
        char c = (char)vk;
        if (vk >= 'A' && vk <= 'Z' && !shift) c = (char)(c - 'A' + 'a');
        snprintf(buf, cap, "%c", c);
        return buf;
    }
    {
        bool shift = (GetKeyState(VK_SHIFT) & 0x8000) != 0;
        switch (vk) {
            case VK_OEM_2:      return shift ? "?" : "/";
            case VK_OEM_1:      return shift ? ":" : ";";
            case VK_OEM_PLUS:   return shift ? "+" : "=";
            case VK_OEM_COMMA:  return shift ? "<" : ",";
            case VK_OEM_MINUS:  return shift ? "_" : "-";
            case VK_OEM_PERIOD: return shift ? ">" : ".";
            case VK_OEM_3:      return shift ? "~" : "`";
            case VK_OEM_4:      return shift ? "{" : "[";
            case VK_OEM_5:      return shift ? "|" : "\\";
            case VK_OEM_6:      return shift ? "}" : "]";
            case VK_OEM_7:      return shift ? "\"" : "'";
            default: break;
        }
    }
    return "Unidentified";
}

static void lpw_dispatch_key_event(HostApp *app, LpElementEventKind kind, WPARAM vk, LPARAM lparam) {
    int64_t id = lpw_key_target(app, kind);
    if (id < 0) return;
    char kbuf[16] = {};
    char cbuf[32] = {};
    const char *kname = lpw_vk_key_name(vk, kbuf, sizeof(kbuf));
    unsigned scancode = (unsigned)((lparam >> 16) & 0xFFu);
    snprintf(cbuf, sizeof(cbuf), "Hardware%u", scancode);
    LpElementEvent ev = {};
    ev.kind = kind;
    ev.data.key.key = kname;
    ev.data.key.key_len = strlen(kname);
    ev.data.key.code = cbuf;
    ev.data.key.code_len = strlen(cbuf);
    ev.data.key.repeat = (kind == LP_EVENT_KEY_DOWN) && ((lparam & 0x40000000L) != 0);
    ev.data.key.modifiers = lpw_current_modifiers();
    if (host_send_element_event(app, (uint32_t)id, lp_native_frame_generation(host_frame(app)), &ev)) {
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
}

/* ---- Fallback Canvas UTF-8 Caret, Selection & Dynamic IMM32 IME ------------------------------ */

static size_t lpw_utf8_clamp(const char *s, size_t off) {
    size_t n = strlen(s);
    if (off >= n) return n;
    while (off > 0 && ((unsigned char)s[off] & 0xC0u) == 0x80u) off--;
    return off;
}

static size_t lpw_utf8_prev_char(const char *s, size_t off) {
    off = lpw_utf8_clamp(s, off);
    if (off == 0) return 0;
    off--;
    while (off > 0 && ((unsigned char)s[off] & 0xC0u) == 0x80u) off--;
    return off;
}

static size_t lpw_utf8_next_char(const char *s, size_t off) {
    size_t n = strlen(s);
    off = lpw_utf8_clamp(s, off);
    if (off >= n) return n;
    off++;
    while (off < n && ((unsigned char)s[off] & 0xC0u) == 0x80u) off++;
    return off;
}

static bool lpw_is_word_byte(unsigned char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
           (c >= '0' && c <= '9') || c == '_' || c >= 0x80u;
}

static size_t lpw_utf8_prev_word(const char *s, size_t off) {
    off = lpw_utf8_clamp(s, off);
    while (off > 0 && !lpw_is_word_byte((unsigned char)s[lpw_utf8_prev_char(s, off)])) {
        off = lpw_utf8_prev_char(s, off);
    }
    while (off > 0 && lpw_is_word_byte((unsigned char)s[lpw_utf8_prev_char(s, off)])) {
        off = lpw_utf8_prev_char(s, off);
    }
    return off;
}

static size_t lpw_utf8_next_word(const char *s, size_t off) {
    size_t n = strlen(s);
    off = lpw_utf8_clamp(s, off);
    while (off < n && lpw_is_word_byte((unsigned char)s[off])) {
        off = lpw_utf8_next_char(s, off);
    }
    while (off < n && !lpw_is_word_byte((unsigned char)s[off])) {
        off = lpw_utf8_next_char(s, off);
    }
    return off;
}

static LpMirrorNode *focused_input(HostApp *app) {
    if (app->inter.focus_id < 0 || !app->frame) return NULL;
    LpMirrorNode *mn = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)app->inter.focus_id);
    if (!mn || mn->kind != LP_NODE_INPUT || !mn->enabled) return NULL;
    return mn;
}

static void lpw_edit_sync_for_node(HostApp *app, int64_t node_id, const char *val) {
    size_t n = strlen(val);
    if (!app->edit_cursor_init || app->edit_node_id != node_id || app->edit_last_len != n) {
        app->edit_node_id = node_id;
        app->edit_cursor = n;
        app->edit_anchor = n;
        app->edit_last_len = n;
        app->edit_cursor_init = true;
    } else {
        app->edit_cursor = lpw_utf8_clamp(val, app->edit_cursor);
        app->edit_anchor = lpw_utf8_clamp(val, app->edit_anchor);
    }
}

static void lpw_edit_click_position(HostApp *app, const LpLayoutNode *hit, float x, bool select_all) {
    if (!hit || hit->kind != LP_LN_INPUT) return;
    const char *val = hit->text ? hit->text : "";
    size_t n = strlen(val);
    app->edit_node_id = hit->id;
    app->edit_last_len = n;
    app->edit_cursor_init = true;
    if (select_all) {
        app->edit_anchor = 0;
        app->edit_cursor = n;
        return;
    }
    if (hit->multiline || n == 0 || !app->measurer) {
        app->edit_anchor = n;
        app->edit_cursor = n;
        return;
    }
    float ox = 0.0f, oy = 0.0f;
    node_viewport_origin(hit, &ox, &oy);
    float local_x = x - (ox + hit->pad_left);
    if (local_x < 0.0f) local_x = 0.0f;
    size_t best_off = n;
    float best_dist = 1e9f;
    size_t off = 0;
    for (;;) {
        float w = 0.0f;
        if (off > 0) {
            char *prefix = (char *)malloc(off + 1);
            if (prefix) {
                memcpy(prefix, val, off);
                prefix[off] = '\0';
                LpTextMetrics m = {};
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
        off = lpw_utf8_next_char(val, off);
    }
    app->edit_anchor = best_off;
    app->edit_cursor = best_off;
}

typedef HANDLE LPW_HIMC;
typedef struct { DWORD dwStyle; POINT ptCurrentPos; RECT rcArea; } LPW_COMPOSITIONFORM;
typedef struct { DWORD dwIndex; DWORD dwStyle; POINT ptCurrentPos; RECT rcArea; } LPW_CANDIDATEFORM;
#define LPW_CFS_POINT        0x0002u
#define LPW_CFS_CANDIDATEPOS 0x0040u
#define LPW_GCS_COMPSTR      0x0008u
#define LPW_GCS_CURSORPOS    0x0080u
#define LPW_GCS_RESULTSTR    0x0800u

typedef LPW_HIMC (WINAPI *PFN_ImmGetContext)(HWND);
typedef BOOL     (WINAPI *PFN_ImmReleaseContext)(HWND, LPW_HIMC);
typedef LONG     (WINAPI *PFN_ImmGetCompositionStringW)(LPW_HIMC, DWORD, LPVOID, DWORD);
typedef BOOL     (WINAPI *PFN_ImmSetCompositionWindow)(LPW_HIMC, LPW_COMPOSITIONFORM *);
typedef BOOL     (WINAPI *PFN_ImmSetCandidateWindow)(LPW_HIMC, LPW_CANDIDATEFORM *);

struct LpwImmApi {
    bool initialized;
    PFN_ImmGetContext            get_context;
    PFN_ImmReleaseContext        release_context;
    PFN_ImmGetCompositionStringW get_comp_str;
    PFN_ImmSetCompositionWindow  set_comp_window;
    PFN_ImmSetCandidateWindow    set_cand_window;
};
static LpwImmApi g_lpw_imm = {};

static void lpw_imm_load(void) {
    if (g_lpw_imm.initialized) return;
    g_lpw_imm.initialized = true;
    HMODULE mod = LoadLibraryW(L"imm32.dll");
    if (!mod) return;
    g_lpw_imm.get_context     = (PFN_ImmGetContext)(void *)GetProcAddress(mod, "ImmGetContext");
    g_lpw_imm.release_context = (PFN_ImmReleaseContext)(void *)GetProcAddress(mod, "ImmReleaseContext");
    g_lpw_imm.get_comp_str    = (PFN_ImmGetCompositionStringW)(void *)GetProcAddress(mod, "ImmGetCompositionStringW");
    g_lpw_imm.set_comp_window = (PFN_ImmSetCompositionWindow)(void *)GetProcAddress(mod, "ImmSetCompositionWindow");
    g_lpw_imm.set_cand_window = (PFN_ImmSetCandidateWindow)(void *)GetProcAddress(mod, "ImmSetCandidateWindow");
}

static void lpw_ime_clear_preedit(HostApp *app) {
    free(app->ime_preedit);
    app->ime_preedit = NULL;
    app->ime_preedit_cursor = 0;
    app->ime_composing = false;
}

static void lpw_ime_sync_caret(HostApp *app) {
    if (app->cfg.headless || !app->hwnd) return;
    /* Native Win32 EDIT owns its own system caret and IMM32 context */
    if (app->inter.focus_id >= 0 && lpw_native_edit_is_mounted(app, app->inter.focus_id)) {
        if (app->win_caret_created) {
            DestroyCaret();
            app->win_caret_created = false;
        }
        return;
    }
    const LpLayoutNode *n = (app->inter.focus_id >= 0 && app->frame)
                                ? lp_styled_doc_find_by_id(host_doc(app), app->inter.focus_id)
                                : NULL;
    if (!n || n->kind != LP_LN_INPUT || !n->enabled) {
        if (app->win_caret_created) {
            DestroyCaret();
            app->win_caret_created = false;
        }
        return;
    }
    float ox = 0.0f, oy = 0.0f;
    node_viewport_origin(n, &ox, &oy);
    const char *val = n->text ? n->text : "";
    size_t val_len = strlen(val);
    size_t cur_off = (app->edit_cursor_init && app->edit_node_id == n->id && app->edit_last_len == val_len)
                         ? (app->edit_cursor <= val_len ? app->edit_cursor : val_len)
                         : val_len;
    LpTextMetrics tm = {};
    if (cur_off > 0 && app->measurer) {
        char *prefix = (char *)malloc(cur_off + 1);
        if (prefix) {
            memcpy(prefix, val, cur_off);
            prefix[cur_off] = '\0';
            float cw = n->width - n->pad_left - n->pad_right;
            if (cw < 0.0f) cw = 0.0f;
            lp_measurer_measure(app->measurer, prefix, &n->style, n->multiline ? cw : INFINITY, 0, &tm);
            free(prefix);
        }
    }
    float lh = app->measurer ? lp_measurer_line_height(app->measurer, &n->style) : 16.0f;
    float ch = n->height - n->error_height - n->pad_top - n->pad_bottom;
    if (ch < 0.0f) ch = 0.0f;
    float cy = n->multiline ? n->pad_top : (n->pad_top + (ch > lh ? (ch - lh) * 0.5f : 0.0f));
    float sc = app->scale > 0.0f ? app->scale : 1.0f;
    int px = (int)((ox + n->pad_left + tm.width) * sc);
    int py = (int)((oy + cy) * sc);
    int ph = (int)((lh > 12.0f ? lh : 12.0f) * sc);
    if (GetFocus() == app->hwnd) {
        if (!app->win_caret_created) {
            CreateCaret(app->hwnd, NULL, 1, ph);
            app->win_caret_created = true;
        }
        SetCaretPos(px, py);
    }
    lpw_imm_load();
    if (g_lpw_imm.get_context && g_lpw_imm.release_context) {
        LPW_HIMC himc = g_lpw_imm.get_context(app->hwnd);
        if (himc) {
            if (g_lpw_imm.set_comp_window) {
                LPW_COMPOSITIONFORM cf = {};
                cf.dwStyle = LPW_CFS_POINT;
                cf.ptCurrentPos.x = px;
                cf.ptCurrentPos.y = py;
                g_lpw_imm.set_comp_window(himc, &cf);
            }
            if (g_lpw_imm.set_cand_window) {
                LPW_CANDIDATEFORM cand = {};
                cand.dwIndex = 0;
                cand.dwStyle = LPW_CFS_CANDIDATEPOS;
                cand.ptCurrentPos.x = px;
                cand.ptCurrentPos.y = py + ph;
                g_lpw_imm.set_cand_window(himc, &cand);
            }
            g_lpw_imm.release_context(app->hwnd, himc);
        }
    }
}

static bool lpw_edit_replace_range(HostApp *app, LpMirrorNode *mn,
                                   size_t from, size_t to,
                                   const char *insert, size_t insert_len) {
    if (!mn || mn->kind != LP_NODE_INPUT || !mn->enabled || lpw_input_is_read_only(mn)) return false;
    const char *cur = mn->value ? mn->value : "";
    size_t cur_len = strlen(cur);
    if (from > cur_len) from = cur_len;
    if (to > cur_len) to = cur_len;
    if (from > to) { size_t tmp = from; from = to; to = tmp; }
    size_t new_len = cur_len - (to - from) + insert_len;
    char *buf = (char *)malloc(new_len + 1);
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
    LpMirrorNode *after = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), id);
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
    lpw_ime_sync_caret(app);
    return true;
}

static void lpw_insert_text_at_selection(HostApp *app, LpMirrorNode *mn, const char *u8, bool multiline) {
    if (!mn || lpw_input_is_read_only(mn)) return;
    const char *cur = mn->value ? mn->value : "";
    lpw_edit_sync_for_node(app, mn->id, cur);
    size_t lo = app->edit_cursor < app->edit_anchor ? app->edit_cursor : app->edit_anchor;
    size_t hi = app->edit_cursor < app->edit_anchor ? app->edit_anchor : app->edit_cursor;
    size_t ulen = strlen(u8);
    char *clean = NULL;
    const char *ins = u8;
    size_t ins_len = ulen;
    if (!multiline && (memchr(u8, '\r', ulen) || memchr(u8, '\n', ulen))) {
        clean = (char *)malloc(ulen + 1);
        if (clean) {
            size_t o = 0;
            for (size_t i = 0; i < ulen; i++) {
                if (u8[i] != '\r' && u8[i] != '\n') clean[o++] = u8[i];
            }
            clean[o] = '\0';
            ins = clean;
            ins_len = o;
        }
    }
    lpw_edit_replace_range(app, mn, lo, hi, ins, ins_len);
    free(clean);
}

static bool on_ime_composition(HostApp *app, LPARAM lparam) {
    HOST_READ(app);
    if (!host_reader) return false;
    lpw_imm_load();
    if (!g_lpw_imm.get_context || !g_lpw_imm.release_context || !g_lpw_imm.get_comp_str) return false;
    LpMirrorNode *mn = focused_input(app);
    if (!mn || lpw_native_edit_is_mounted(app, mn->id) || lpw_input_is_read_only(mn)) return false;
    LPW_HIMC himc = g_lpw_imm.get_context(app->hwnd);
    if (!himc) return false;
    bool handled = false;
    bool multiline = mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                                   mn->style->tag_kind == LP_TAG_KIND_TEXTAREA);
    if (lparam & LPW_GCS_RESULTSTR) {
        LONG bytes = g_lpw_imm.get_comp_str(himc, LPW_GCS_RESULTSTR, NULL, 0);
        if (bytes > 0) {
            wchar_t *wbuf = (wchar_t *)calloc((size_t)(bytes / 2) + 2, sizeof(wchar_t));
            if (wbuf) {
                g_lpw_imm.get_comp_str(himc, LPW_GCS_RESULTSTR, wbuf, (DWORD)bytes);
                char *u8 = lpw_wide_to_utf8(wbuf);
                lpw_ime_clear_preedit(app);
                if (u8 && *u8) lpw_insert_text_at_selection(app, mn, u8, multiline);
                free(u8);
                free(wbuf);
                handled = true;
            }
        }
    }
    if (lparam & LPW_GCS_COMPSTR) {
        LONG bytes = g_lpw_imm.get_comp_str(himc, LPW_GCS_COMPSTR, NULL, 0);
        lpw_ime_clear_preedit(app);
        if (bytes > 0) {
            wchar_t *wbuf = (wchar_t *)calloc((size_t)(bytes / 2) + 2, sizeof(wchar_t));
            if (wbuf) {
                g_lpw_imm.get_comp_str(himc, LPW_GCS_COMPSTR, wbuf, (DWORD)bytes);
                app->ime_preedit = lpw_wide_to_utf8(wbuf);
                app->ime_composing = (app->ime_preedit && *app->ime_preedit);
                LONG cpos = g_lpw_imm.get_comp_str(himc, LPW_GCS_CURSORPOS, NULL, 0);
                app->ime_preedit_cursor = cpos >= 0 ? (int)(cpos & 0xFFFF) : 0;
                free(wbuf);
            }
        }
        lpw_ime_sync_caret(app);
        host_mark_paint_dirty(app);
        handled = true;
    }
    g_lpw_imm.release_context(app->hwnd, himc);
    return handled;
}

static bool on_key_down(HostApp *app, WPARAM vk, LPARAM lparam) {
    HOST_READ(app);
    if (!host_reader) return false;
    bool alt   = (GetKeyState(VK_MENU) & 0x8000) != 0;
    bool ctrl  = (GetKeyState(VK_CONTROL) & 0x8000) != 0;
    bool shift = (GetKeyState(VK_SHIFT) & 0x8000) != 0;

    /* Always deliver canonical LP_EVENT_KEY_DOWN to subscribed focused node/ancestors */
    lpw_dispatch_key_event(app, LP_EVENT_KEY_DOWN, vk, lparam);

    if (alt && vk == VK_LEFT && host_doc(app)->can_go_back) {
        LpByteBuf p;
        lp_buf_init(&p);
        if (lp_codec_encode_back(&p)) {
            host_send_named(app, LP_NAMED_BACK, p.data, p.len);
            host_process_queued_work(app, false);
            host_mark_layout_dirty(app);
            host_relayout_and_redraw(app);
        }
        lp_buf_free(&p);
        return true;
    }
    if (vk == VK_ESCAPE && app->inter.dragging_id != -1) {
        app->inter.dragging_id = -1;
        app->inter.drop_over_id = -1;
        app->drag_candidate = false;
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return true;
    }
    /* Real Tab / Shift+Tab focus traversal across all focusable elements */
    if (vk == VK_TAB && !ctrl && !alt) {
        return lpw_focus_step(app, shift);
    }

    LpMirrorNode *mn = focused_input(app);
    if (!mn) {
        /* Keyboard activation (Enter / Space) on focused button, link, checkbox, etc. */
        if ((vk == VK_RETURN || vk == VK_SPACE) && !ctrl && !alt && app->inter.focus_id >= 0) {
            const LpMirrorNode *fn = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)app->inter.focus_id);
            bool is_link = lpw_mirror_is_link(fn);
            if (is_link && vk == VK_SPACE) {
                return false;
            }
            if (fn && fn->enabled && fn->element && lp_element_props_subscribed(fn->element, LP_EVENT_CLICK)) {
                host_send_press(app, (uint32_t)app->inter.focus_id);
                host_process_queued_work(app, false);
                host_mark_layout_dirty(app);
                host_relayout_and_redraw(app);
                return true;
            }
            if (is_link) {
                const char *href = lp_element_attr(fn->element, "href");
                if (lpw_href_is_safe_external(href)) {
                    lpw_open_external_uri(app, href);
                    return true;
                }
            }
        }
        if (vk == VK_ESCAPE && app->inter.focus_id >= 0) {
            lpw_set_focus_node(app, -1, false);
            return true;
        }
        return false;
    }

    /* Native Win32 EDIT handles all text editing when mounted */
    if (lpw_native_edit_is_mounted(app, mn->id)) return false;

    /* Fallback canvas editor (only when native Win32 EDIT is not mounted) */
    bool multiline = mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                                   mn->style->tag_kind == LP_TAG_KIND_TEXTAREA);
    bool read_only = lpw_input_is_read_only(mn);
    bool is_password = lpw_input_is_password(mn);
    const char *cur = mn->value ? mn->value : "";
    size_t cur_len = strlen(cur);
    lpw_edit_sync_for_node(app, mn->id, cur);
    size_t sel_lo = app->edit_cursor < app->edit_anchor ? app->edit_cursor : app->edit_anchor;
    size_t sel_hi = app->edit_cursor < app->edit_anchor ? app->edit_anchor : app->edit_cursor;
    bool has_sel = sel_lo < sel_hi;

    if (ctrl && !alt && vk == 'A') {
        app->edit_anchor = 0;
        app->edit_cursor = cur_len;
        lpw_ime_sync_caret(app);
        host_mark_paint_dirty(app);
        return true;
    }
    if (ctrl && !alt && (vk == 'C' || vk == 'X')) {
        /* Never export password plaintext to clipboard or local buffer; refuse cut on readOnly */
        if (is_password || (vk == 'X' && read_only)) {
            return true;
        }
        if (has_sel) {
            size_t slen = sel_hi - sel_lo;
            char *clip = (char *)malloc(slen + 1);
            if (clip) {
                memcpy(clip, cur + sel_lo, slen);
                clip[slen] = '\0';
                free(app->clipboard_buf);
                app->clipboard_buf = clip;
                lpw_clipboard_write(app->hwnd, clip, slen);
                if (vk == 'X') lpw_edit_replace_range(app, mn, sel_lo, sel_hi, "", 0);
            }
        }
        return true;
    }
    if (ctrl && !alt && vk == 'V') {
        if (read_only) return true;
        char *clip = lpw_clipboard_read(app->hwnd);
        if (!clip && app->clipboard_buf) clip = _strdup(app->clipboard_buf);
        if (clip) {
            lpw_insert_text_at_selection(app, mn, clip, multiline);
            free(clip);
        }
        return true;
    }
    if (vk == VK_LEFT || vk == VK_RIGHT || vk == VK_HOME || vk == VK_END) {
        size_t next = app->edit_cursor;
        if (vk == VK_HOME) next = 0;
        else if (vk == VK_END) next = cur_len;
        else if (vk == VK_LEFT) {
            if (has_sel && !shift) next = sel_lo;
            else next = ctrl ? lpw_utf8_prev_word(cur, app->edit_cursor) : lpw_utf8_prev_char(cur, app->edit_cursor);
        } else if (vk == VK_RIGHT) {
            if (has_sel && !shift) next = sel_hi;
            else next = ctrl ? lpw_utf8_next_word(cur, app->edit_cursor) : lpw_utf8_next_char(cur, app->edit_cursor);
        }
        app->edit_cursor = next;
        if (!shift) app->edit_anchor = next;
        lpw_ime_sync_caret(app);
        host_mark_paint_dirty(app);
        return true;
    }
    if (vk == VK_BACK) {
        if (read_only) return true;
        if (has_sel) {
            lpw_edit_replace_range(app, mn, sel_lo, sel_hi, "", 0);
            return true;
        }
        size_t from = ctrl ? lpw_utf8_prev_word(cur, app->edit_cursor) : lpw_utf8_prev_char(cur, app->edit_cursor);
        lpw_edit_replace_range(app, mn, from, app->edit_cursor, "", 0);
        return true;
    }
    if (vk == VK_DELETE) {
        if (read_only) return true;
        if (has_sel) {
            lpw_edit_replace_range(app, mn, sel_lo, sel_hi, "", 0);
            return true;
        }
        size_t to = ctrl ? lpw_utf8_next_word(cur, app->edit_cursor) : lpw_utf8_next_char(cur, app->edit_cursor);
        if (to > app->edit_cursor) lpw_edit_replace_range(app, mn, app->edit_cursor, to, "", 0);
        return true;
    }
    if (vk == VK_RETURN) {
        if (multiline) {
            if (!read_only) lpw_edit_replace_range(app, mn, sel_lo, sel_hi, "\n", 1);
            return true;
        }
        lpw_native_edit_dispatch_submit(app, mn->id);
        lpw_set_focus_node(app, -1, false);
        return true;
    }
    if (vk == VK_ESCAPE) {
        lpw_set_focus_node(app, -1, false);
        return true;
    }
    return false;
}

static void on_key_up(HostApp *app, WPARAM vk, LPARAM lparam) {
    HOST_READ(app);
    if (!host_reader) return;
    lpw_dispatch_key_event(app, LP_EVENT_KEY_UP, vk, lparam);
}

static void on_char(HostApp *app, wchar_t ch) {
    HOST_READ(app);
    if (!host_reader) return;
    if (ch < 0x20 || ch == 0x7F) return;
    if (ch >= 0xD800 && ch <= 0xDBFF) {
        app->pending_high_surrogate = ch;
        return;
    }
    wchar_t w[3] = {0, 0, 0};
    if (ch >= 0xDC00 && ch <= 0xDFFF) {
        if (!app->pending_high_surrogate) return;
        w[0] = app->pending_high_surrogate;
        w[1] = ch;
    } else {
        w[0] = ch;
    }
    app->pending_high_surrogate = 0;
    if ((GetKeyState(VK_CONTROL) & 0x8000) && !(GetKeyState(VK_MENU) & 0x8000)) return;
    LpMirrorNode *mn = focused_input(app);
    if (!mn || lpw_native_edit_is_mounted(app, mn->id) || lpw_input_is_read_only(mn)) return;
    char *u8 = lpw_wide_to_utf8(w);
    if (u8) {
        bool multiline = mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                                       mn->style->tag_kind == LP_TAG_KIND_TEXTAREA);
        lpw_insert_text_at_selection(app, mn, u8, multiline);
        free(u8);
    }
}
