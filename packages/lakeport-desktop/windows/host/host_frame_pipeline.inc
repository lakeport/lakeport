/*
 * Lakeport Desktop (Windows) — Event-Driven Wakeup, Layout/Scroll/Paint Pipeline & Headless WIC
 *
 * Included by lakeport_windows_host.cpp (single-TU compatible).
 *
 * Architecture:
 *   - Eliminates the permanent 40 Hz (25 ms) `0x4c505746u` idle poll timer. Async effects,
 *     WebSockets, plugins, and background HTTP image decodes post coalesced window messages
 *     (`WM_APP+7`, `WM_APP+8`, `LPW_MSG_ASYNC_WAKE = WM_APP+9`) so idle CPU usage is 0%.
 *   - On-demand `FRAME_TIMER_ID` (16 ms) runs ONLY while smooth scrolling, animated images,
 *     or CSS animations/transitions are active, and kills itself immediately once settled.
 *   - `DEV_WATCH_TIMER_ID` is armed ONLY under `#ifdef LP_NATIVE_DEV` when `--dev-watch`
 *     is explicitly configured.
 *   - Separates layout/cascade rebuild (`LPW_DIRTY_LAYOUT`), scroll-only fast path
 *     (`host_apply_scroll_fast_path`), and paint-only redraw (`LPW_DIRTY_PAINT`), passing
 *     `PAINTSTRUCT.rcPaint` as a dirty rect and mounted native EDIT IDs to `render_d2d.cpp`.
 */

/* Forward declarations */
static void lpw_reconcile_native_edits(HostApp *app);
static void lpw_reposition_native_edits(HostApp *app);
static const int64_t *lpw_collect_native_edit_ids(HostApp *app, size_t *out_count);
static void lpw_a11y_apply_focus_commands(HostApp *app);
static void sync_native_hwnds(HostApp *app);
static size_t stage_native_mounts(HostApp *app, const LpViewMirror *snapshot, uint32_t *mounts);

static bool lpw_doc_has_scroll_driven_animations(const LpStyledDocument *doc) {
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

/* ---- Coalesced Event-Driven Wakeup (Zero Idle Poll Timer) ------------------------------------ */

static void lpw_request_async_wake(HostApp *app) {
    if (!app || !app->hwnd) return;
    if (InterlockedCompareExchange(&app->wake_pending, 1, 0) == 0) {
        PostMessageW(app->hwnd, LPW_MSG_ASYNC_WAKE, 0, 0);
    }
}

static void lpw_handle_async_wake(HostApp *app) {
    if (!app) return;
    InterlockedExchange(&app->wake_pending, 0);
    host_poll_completion_fault(app);
    if (app->terminal) return;
    /* Async HTTP image decodes post LPW_MSG_ASYNC_WAKE; repaint cached frame without layout */
    if (app->hwnd) {
        app->dirty_flags |= LPW_DIRTY_PAINT;
        InvalidateRect(app->hwnd, NULL, FALSE);
    }
}

static void ensure_frame_timer(HostApp *app) {
    if (!app || !app->hwnd) return;
    bool need = !app->terminal &&
                (app->smooth_on || app->has_anim_imgs ||
                 (app->frame && lp_native_frame_animations_running(app->frame)));
    if (need && !app->frame_timer_on) {
        SetTimer(app->hwnd, FRAME_TIMER_ID, 16, NULL);
        app->frame_timer_on = true;
    } else if (!need && app->frame_timer_on) {
        KillTimer(app->hwnd, FRAME_TIMER_ID);
        app->frame_timer_on = false;
    }
}

#ifdef LP_NATIVE_DEV
static void ensure_dev_watch_timer(HostApp *app) {
    if (!app || !app->hwnd) return;
    bool need = !app->terminal && (app->cfg.dev_manifest != NULL && app->cfg.dev_manifest[0] != '\0');
    if (need && !app->dev_watch_timer_on) {
        SetTimer(app->hwnd, DEV_WATCH_TIMER_ID, 250, NULL);
        app->dev_watch_timer_on = true;
    } else if (!need && app->dev_watch_timer_on) {
        KillTimer(app->hwnd, DEV_WATCH_TIMER_ID);
        app->dev_watch_timer_on = false;
    }
}
#endif

/* ---- Dirty Pipeline Separation: Layout vs Scroll-Only Fast Path vs Paint-Only ---------------- */

static void host_mark_layout_dirty(HostApp *app) {
    if (!app) return;
    app->dirty_flags |= (LPW_DIRTY_LAYOUT | LPW_DIRTY_PAINT);
}

static void host_mark_paint_dirty(HostApp *app) {
    if (!app) return;
    app->dirty_flags |= LPW_DIRTY_PAINT;
    if (!app->cfg.headless && app->hwnd) {
        InvalidateRect(app->hwnd, NULL, FALSE);
    }
}

struct LpwCssDiagCtx {
    HostApp *app;
    bool     log_enabled;
    size_t   logged;
};

static void lpw_css_diag_sink(const LpCssDiagnostic *d, void *ctx) {
    if (!d || !ctx) return;
    LpwCssDiagCtx *c = (LpwCssDiagCtx *)ctx;
    if (d->code == LP_CSS_DIAG_RETAINED) return;
    c->app->css_diagnostic_count++;
    if (d->code == LP_CSS_DIAG_UNSUPPORTED_LOWERING ||
        d->code == LP_CSS_DIAG_NO_SHARED_CONSUMER ||
        d->code == LP_CSS_DIAG_INVALID_LITERAL ||
        d->code == LP_CSS_DIAG_VALUE_UNRESOLVED ||
        d->code == LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED ||
        d->code == LP_CSS_DIAG_APPROXIMATION) {
        c->app->css_unsupported_count++;
    }
    if (c->log_enabled && c->logged < 16u) {
        c->logged++;
        fprintf(stderr,
                "[lakeport-win] css-diagnostic target=%s code=%s property=%s value=%s\n",
                d->target ? d->target : "windows-d2d",
                lpcss_diagnostic_code_name(d->code),
                d->property ? d->property : "(unknown)",
                d->value ? d->value : "");
    }
}

static void host_relayout(HostApp *app) {
    if (!app || app->terminal) return;
    if (app->measurer) {
        const LpCssStylesheet *css = app->styles ? lp_native_stylesheet_css(app->styles) : nullptr;
        size_t ff_n = css ? css->font_face_count : 0;
        uint64_t h = 14695981039346656037ULL;
        for (size_t i = 0; i < ff_n; i++) {
            uint64_t bit = (css->font_faces[i].parsed.valid && lpcss_font_face_matches(&css->font_faces[i], app->vp)) ? 1u : 0u;
            h = (h ^ ((uint64_t)i * 2u + bit)) * 1099511628211ULL;
        }
        if (css != app->ff_sheet || (ff_n > 0 && h != app->ff_match_hash)) {
            std::string base_dir;
            const char *dir = app->cfg.exe_dir;
            if (app->cfg.css_path && app->cfg.css_path[0]) {
                const char *s1 = strrchr(app->cfg.css_path, '/');
                const char *s2 = strrchr(app->cfg.css_path, '\\');
                const char *sl = (s1 && s2) ? (s1 > s2 ? s1 : s2) : (s1 ? s1 : s2);
                if (sl && sl > app->cfg.css_path) {
                    base_dir.assign(app->cfg.css_path, (size_t)(sl - app->cfg.css_path));
                    dir = base_dir.c_str();
                }
            }
            if (lp_measurer_register_font_faces(app->measurer, ff_n > 0 ? css : nullptr, app->vp, dir)) {
                app->ff_sheet = css;
                app->ff_match_hash = h;
            }
        }
    }
    LpNativeFrameRequest request = {};
    request.host_epoch = app->epoch;
    request.mirror = &app->mirror;
    request.stylesheet = app->styles;
    request.viewport = app->vp;
    request.interaction = &app->inter;
    request.scrolls = app->input_scrolls;
    request.scroll_count = app->input_scroll_count;
    request.sample_time_ms = app->cfg.headless ? 0 : now_ms();
    request.motion_policy = (app->cfg.headless && app->cfg.anim_ms < 0) ? LP_NATIVE_MOTION_AT_REST : LP_NATIVE_MOTION_LIVE;

    const LpCssStylesheet *cur_css = app->styles ? lp_native_stylesheet_css(app->styles) : nullptr;
    bool should_log_css_diag = !app->dev_staging &&
                               (app->css_diag_logged_sheet != cur_css ||
                                app->css_diag_logged_gen != app->mirror.generation);
    LpwCssDiagCtx diag_ctx = { app, should_log_css_diag, 0 };
    request.diagnostics.sink = lpw_css_diag_sink;
    request.diagnostics.context = &diag_ctx;
    request.diagnostics.target = "windows-d2d";

    uint32_t *mounts = (uint32_t *)calloc(app->mirror.bucket_cap ? app->mirror.bucket_cap : 1, sizeof(uint32_t));
    if (!mounts) { app->terminal = true; return; }
    LpViewMirror snapshot;
    lp_mirror_init(&snapshot);
    char clone_error[192];
    uint32_t stage_generation = app->generation, stage_seq = app->next_seq;
    LpEpoch stage_epoch = app->epoch;
    LpNativeFrame *stage_frame = app->frame;
    if (!lp_mirror_clone(&snapshot, &app->mirror, clone_error, sizeof(clone_error))) {
        free(mounts);
        app->terminal = true;
        return;
    }
    request.native_mount_count = stage_native_mounts(app, &snapshot, mounts);
    request.native_mounts = mounts;
    lp_mirror_free(&snapshot);
    if (stage_generation != app->generation || stage_seq != app->next_seq ||
        !lp_epoch_eq(stage_epoch, app->epoch) || stage_frame != app->frame || app->terminal) {
        free(mounts);
        app->terminal = true;
        snprintf(app->terminal_msg, sizeof(app->terminal_msg), "native mount staging reentered a new generation");
        return;
    }
    request.scrolls = app->input_scrolls;
    request.scroll_count = app->input_scroll_count;
    LpNativeError error = {};
    LpNativeFrameReport report = {};
    LpNativeStatus status = lp_native_frame_build(app->engine, &request, &app->frame, &report, &error);
    if (status == LP_NATIVE_READY && app->cfg.headless && app->cfg.anim_ms >= 0) {
        request.sample_time_ms = app->cfg.anim_ms;
        status = lp_native_frame_build(app->engine, &request, &app->frame, &report, &error);
    }
    free(mounts);
    if (status != LP_NATIVE_READY) {
        app->terminal = true;
        snprintf(app->terminal_msg, sizeof(app->terminal_msg), "native frame refused (%d): %s", status, error.message);
        return;
    }
    if (should_log_css_diag) {
        app->css_diag_logged_sheet = cur_css;
        app->css_diag_logged_gen = app->mirror.generation;
    }
    app->layout_build_count++;
    app->dirty_flags &= ~(LPW_DIRTY_LAYOUT | LPW_DIRTY_SCROLL);
    if (!app->dev_staging) {
        lpw_sync_window_title(app);
        sync_native_hwnds(app);
        lpw_reconcile_native_edits(app);
        lpw_a11y_apply_focus_commands(app);
    }
}

static void lpw_sync_window_title(HostApp *app) {
    if (!app || app->cfg.headless || !app->hwnd) return;
    const LpStyledDocument *doc = host_doc(app);
    const char *desired = (doc && doc->current_title && doc->current_title[0])
                              ? doc->current_title
                              : (app->cfg.title ? app->cfg.title : "");
    if (app->last_window_title && strcmp(app->last_window_title, desired) == 0) return;
    wchar_t *wtitle = lpw_utf8_to_wide(desired);
    if (wtitle) {
        SetWindowTextW(app->hwnd, wtitle);
        free(wtitle);
    }
    size_t n = strlen(desired);
    char *copy = (char *)malloc(n + 1);
    if (copy) {
        memcpy(copy, desired, n + 1);
        free(app->last_window_title);
        app->last_window_title = copy;
    }
}

static void host_relayout_and_redraw(HostApp *app) {
    if (!app) return;
    host_relayout(app);
    if (!app->cfg.headless && app->hwnd) {
        app->dirty_flags |= LPW_DIRTY_PAINT;
        InvalidateRect(app->hwnd, NULL, FALSE);
        ensure_frame_timer(app);
    }
}

/* Scroll-only fast path: mutates cached scroll offset in-place, repositions overlaid child
 * HWNDs (native EDIT controls & <native-view> hosts), and triggers D2D repaint without
 * invoking lp_native_frame_build (unless layout is dirty or scroll-driven animations run). */
static bool host_apply_scroll_fast_path(HostApp *app, int64_t node_id, float nx, float ny) {
    if (!app || app->terminal) return false;
    if (!host_set_scroll(app, node_id, nx, ny)) return false;

    if (!app->frame || (app->dirty_flags & LPW_DIRTY_LAYOUT) ||
        lp_native_frame_animations_running(app->frame)) {
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return false;
    }

    const LpStyledDocument *doc = lp_native_frame_document(app->frame);
    if (!doc || !doc->root || lpw_doc_has_scroll_driven_animations(doc)) {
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

    LpLayoutNode *mut_sc = (LpLayoutNode *)sc;
    mut_sc->scroll_offset_x = nx;
    mut_sc->scroll_offset_y = ny;

    app->scroll_fast_path_count++;
    app->dirty_flags &= ~LPW_DIRTY_SCROLL;

    sync_native_hwnds(app);
    lpw_reposition_native_edits(app);
    host_mark_paint_dirty(app);
    return true;
}

/* ---- Direct2D Context, Window Paint & Headless WIC Renderer ---------------------------------- */

static void fill_paint_ctx(HostApp *app, LpwPaintCtx *pc, ID2D1RenderTarget *rt, double t,
                           const RECT *dirty_px) {
    memset(pc, 0, sizeof(*pc));
    pc->factory = app->d2d;
    pc->rt = rt;
    pc->measurer = app->measurer;
    pc->frame = host_frame(app);
    pc->doc = lp_native_frame_document(pc->frame);
    pc->mirror = lp_native_frame_mirror(host_frame(app));
    pc->inter = &app->inter;
    pc->vp = app->vp;
    pc->headless = app->cfg.headless;
    pc->show_caret = !app->cfg.headless;
    pc->now_ms = t;

    pc->ghost_id = -1;
    pc->exe_dir = app->cfg.exe_dir;

    /* Pass mounted native Win32 EDIT IDs so D2D skips duplicate text/placeholder/caret inside them */
    if (!app->cfg.headless) {
        size_t n_native = 0;
        pc->native_input_ids = lpw_collect_native_edit_ids(app, &n_native);
        pc->native_input_count = n_native;
    }

    /* Optional dirty rect (in DIPs) for subtree culling on partial invalidations */
    if (dirty_px && dirty_px->right > dirty_px->left && dirty_px->bottom > dirty_px->top) {
        float sc = app->scale > 0.0f ? app->scale : 1.0f;
        pc->has_dirty_rect = true;
        pc->dirty_rect = D2D1::RectF(
            (float)dirty_px->left / sc,
            (float)dirty_px->top / sc,
            (float)dirty_px->right / sc,
            (float)dirty_px->bottom / sc
        );
    }

    if (!app->cfg.headless && app->edit_cursor_init && app->inter.focus_id == app->edit_node_id &&
        !lpw_native_edit_is_mounted(app, app->edit_node_id)) {
        pc->edit_active = true;
        pc->edit_node_id = app->edit_node_id;
        pc->edit_cursor = app->edit_cursor;
        pc->edit_anchor = app->edit_anchor;
        pc->ime_preedit = app->ime_preedit;
        pc->ime_preedit_cursor = app->ime_preedit_cursor;
    }
    if (!app->cfg.headless && app->inter.dragging_id >= 0) {
        pc->ghost_id = app->inter.dragging_id;
        pc->ghost_x = app->pointer_x - app->drag_grab_dx;
        pc->ghost_y = app->pointer_y - app->drag_grab_dy;
    }
}

static void discard_device_resources(HostApp *app) {
    if (app->hwnd_rt) {
        app->hwnd_rt->Release();
        app->hwnd_rt = NULL;
    }
    if (app->dc_rt) {
        app->dc_rt->Release();
        app->dc_rt = NULL;
    }
}

static void create_device_resources(HostApp *app) {
    if (app->hwnd_rt || app->dc_rt || !app->hwnd) return;
    RECT rc;
    GetClientRect(app->hwnd, &rc);
    UINT32 w = (rc.right > rc.left) ? (UINT32)(rc.right - rc.left) : 1u;
    UINT32 h = (rc.bottom > rc.top) ? (UINT32)(rc.bottom - rc.top) : 1u;
    D2D1_SIZE_U size = D2D1::SizeU(w, h);
    D2D1_RENDER_TARGET_PROPERTIES props = D2D1::RenderTargetProperties(
        D2D1_RENDER_TARGET_TYPE_DEFAULT, D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_IGNORE),
        (float)app->dpi, (float)app->dpi);
    D2D1_HWND_RENDER_TARGET_PROPERTIES hprops = D2D1::HwndRenderTargetProperties(app->hwnd, size);
    HRESULT hr = app->d2d->CreateHwndRenderTarget(props, hprops, &app->hwnd_rt);
    if (FAILED(hr) || !app->hwnd_rt) {
        props.type = D2D1_RENDER_TARGET_TYPE_SOFTWARE;
        HRESULT hr_sw = app->d2d->CreateHwndRenderTarget(props, hprops, &app->hwnd_rt);
        if (FAILED(hr_sw) || !app->hwnd_rt) {
            D2D1_RENDER_TARGET_PROPERTIES dc_props = D2D1::RenderTargetProperties(
                D2D1_RENDER_TARGET_TYPE_SOFTWARE,
                D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_IGNORE),
                (float)app->dpi, (float)app->dpi,
                D2D1_RENDER_TARGET_USAGE_GDI_COMPATIBLE,
                D2D1_FEATURE_LEVEL_DEFAULT);
            HRESULT hr_dc = app->d2d->CreateDCRenderTarget(&dc_props, &app->dc_rt);
            if (FAILED(hr_dc) || !app->dc_rt) {
                fprintf(stderr,
                        LPW_LOG_PREFIX "CreateHwndRenderTarget/CreateDCRenderTarget failed: default=0x%08lx software=0x%08lx dc=0x%08lx\n",
                        (unsigned long)hr, (unsigned long)hr_sw, (unsigned long)hr_dc);
            } else {
                fprintf(stderr,
                        LPW_LOG_PREFIX "CreateHwndRenderTarget unavailable (default=0x%08lx software=0x%08lx); using software ID2D1DCRenderTarget fallback\n",
                        (unsigned long)hr, (unsigned long)hr_sw);
            }
        }
    }
    if (app->hwnd_rt) {
        app->hwnd_rt->SetDpi((float)app->dpi, (float)app->dpi);
        lpw_configure_text_rendering(app->hwnd_rt, lp_dwrite_factory(app->measurer));
    } else if (app->dc_rt) {
        app->dc_rt->SetDpi((float)app->dpi, (float)app->dpi);
        lpw_configure_text_rendering(app->dc_rt, lp_dwrite_factory(app->measurer));
    }
}

static void on_paint(HostApp *app) {
    if (!app || !app->hwnd) return;
    if (!app->frame || (app->dirty_flags & LPW_DIRTY_LAYOUT)) {
        host_relayout(app);
    } else {
        app->paint_only_count++;
    }
    HOST_READ(app);
    if (!host_reader) return;
    PAINTSTRUCT ps;
    BeginPaint(app->hwnd, &ps);
    create_device_resources(app);
    ID2D1RenderTarget *rt = app->hwnd_rt ? (ID2D1RenderTarget *)app->hwnd_rt : (ID2D1RenderTarget *)app->dc_rt;
    bool rt_ready = (rt != NULL);
    HDC mem_dc = NULL;
    HBITMAP mem_bmp = NULL;
    HGDIOBJ old_bmp = NULL;
    RECT crc = {0, 0, 1, 1};
    if (rt_ready && !app->hwnd_rt && app->dc_rt) {
        GetClientRect(app->hwnd, &crc);
        if (crc.right <= crc.left) crc.right = crc.left + 1;
        if (crc.bottom <= crc.top) crc.bottom = crc.top + 1;
        BITMAPINFO bmi = {};
        bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bmi.bmiHeader.biWidth = crc.right - crc.left;
        bmi.bmiHeader.biHeight = -(crc.bottom - crc.top);
        bmi.bmiHeader.biPlanes = 1;
        bmi.bmiHeader.biBitCount = 32;
        bmi.bmiHeader.biCompression = BI_RGB;
        void *bits = NULL;
        mem_dc = CreateCompatibleDC(NULL);
        mem_bmp = mem_dc ? CreateDIBSection(mem_dc, &bmi, DIB_RGB_COLORS, &bits, NULL, 0) : NULL;
        if (!mem_dc || !mem_bmp) {
            fprintf(stderr, LPW_LOG_PREFIX "CreateDIBSection fallback failed (%lu)\n", (unsigned long)GetLastError());
            rt_ready = false;
        } else {
            old_bmp = SelectObject(mem_dc, mem_bmp);
            HRESULT hr_bind = app->dc_rt->BindDC(mem_dc, &crc);
            if (FAILED(hr_bind)) {
                fprintf(stderr, LPW_LOG_PREFIX "ID2D1DCRenderTarget::BindDC failed: 0x%08lx\n", (unsigned long)hr_bind);
                rt_ready = false;
            }
        }
    }
    if (rt_ready) {
        LpwPaintCtx pc;
        /* Full-window D2D clear is required by ID2D1HwndRenderTarget, but dirty_rect allows
         * render_d2d.cpp to clip/cull non-intersecting subtrees when partial updates arrive. */
        fill_paint_ctx(app, &pc, rt, now_ms(), NULL);
        rt->BeginDraw();
        const bool painted = lpw_render_scene(&pc, app->vp.width_px, app->vp.height_px);
        HRESULT hr = rt->EndDraw();
        app->has_anim_imgs = pc.has_animated_images;
        if (painted && SUCCEEDED(hr)) {
            if (mem_dc && ps.hdc) {
                BitBlt(ps.hdc, 0, 0, crc.right - crc.left, crc.bottom - crc.top, mem_dc, 0, 0, SRCCOPY);
            }
            app->frames_painted++;
            app->dirty_flags &= ~LPW_DIRTY_PAINT;
        }
        if (!painted || (FAILED(hr) && hr != (HRESULT)D2DERR_RECREATE_TARGET)) {
            app->terminal = true;
            snprintf(app->terminal_msg, sizeof(app->terminal_msg),
                     "native paint refused (preflight=%d, HRESULT=%08lx)", painted, (unsigned long)hr);
            fprintf(stderr, LPW_LOG_PREFIX "fatal: %s\n", app->terminal_msg);
        }
        if (hr == (HRESULT)D2DERR_RECREATE_TARGET) {
            discard_device_resources(app);
            InvalidateRect(app->hwnd, NULL, FALSE);
        }
    }
    if (mem_dc) {
        if (old_bmp) SelectObject(mem_dc, old_bmp);
        if (mem_bmp) DeleteObject(mem_bmp);
        DeleteDC(mem_dc);
    }
    EndPaint(app->hwnd, &ps);
    ensure_frame_timer(app);
}

static bool write_receipt(HostApp *app, const LpwPaintCtx *pc, double render_ms, double encode_ms, const char *png,
                          bool ok) {
    if (!app->cfg.receipt_path) return true;
    uint32_t na = lp_native_frame_animations_running(host_frame(app)) ? 1u : 0u;
    char *pjson = receipt_quote(png);
    char *ujson = receipt_quote(app->cfg.initial_url ? app->cfg.initial_url : "");
    if (!pjson || !ujson) { free(pjson); free(ujson); return config_error("receipt allocation"); }
    char *buf = receipt_format(
        "{\n  \"schema\": \"lakeport.windows-headless-render/1\",\n  \"ok\": %s,\n  \"png\": %s,\n"
        "  \"width\": %d,\n  \"height\": %d,\n  \"dark\": %s,\n  \"url\": %s,\n"
        "  \"renderer\": \"Direct2D WIC bitmap render target (96 DPI) + DirectWrite + WIC PNG encoder\",\n"
        "  \"dispatches\": %llu,\n  \"effects_executed\": %llu,\n  \"mirror_nodes\": %zu,\n"
        "  \"layout_nodes\": %zu,\n  \"painted_nodes\": %u,\n  \"culled_subtrees\": %u,\n"
        "  \"svg_shapes\": %u,\n  \"font_files\": %zu,\n  \"animations\": %u,\n  \"anim_ms\": %.1f,\n"
        "  \"render_ms\": %.2f,\n  \"encode_ms\": %.2f,\n  \"terminal\": %s\n}\n",
        ok ? "true" : "false", pjson, app->cfg.width, app->cfg.height, app->cfg.dark ? "true" : "false",
        ujson, (unsigned long long)app->dispatch_count,
        (unsigned long long)app->effects_executed, app->mirror.count, host_doc(app)->node_count,
        pc ? pc->painted_nodes : 0u, pc ? pc->culled_subtrees : 0u, pc ? pc->svg_shapes : 0u,
        app->font_files, na, app->cfg.anim_ms, render_ms, encode_ms, app->terminal ? "true" : "false");
    free(pjson);
    free(ujson);
    if (!buf) return config_error("receipt formatting allocation");
    bool written = lpw_write_file(app->cfg.receipt_path, (const uint8_t *)buf, strlen(buf));
    free(buf);
    return written || config_error("receipt write failed");
}

static int run_headless(HostApp *app) {
    host_relayout(app);
    if (app->terminal || !app->frame) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: headless frame unavailable: %s\n", app->terminal_msg);
        return 1;
    }
    HOST_READ(app);
    if (!host_reader) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: headless frame reader unavailable\n");
        return 1;
    }
    HRESULT hr = CoCreateInstance(CLSID_WICImagingFactory, NULL, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&app->wic));
    if (FAILED(hr) || !app->wic) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: WIC factory unavailable (0x%08lx)\n", (unsigned long)hr);
        return 1;
    }
    UINT w = (UINT)app->cfg.width, h = (UINT)app->cfg.height;
    IWICBitmap *bmp = NULL;
    hr = app->wic->CreateBitmap(w, h, GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnLoad, &bmp);
    if (FAILED(hr)) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: CreateBitmap failed (0x%08lx)\n", (unsigned long)hr);
        return 1;
    }
    ID2D1RenderTarget *rt = NULL;
    D2D1_RENDER_TARGET_PROPERTIES props = D2D1::RenderTargetProperties(
        D2D1_RENDER_TARGET_TYPE_DEFAULT, D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED),
        96.0f, 96.0f);
    hr = app->d2d->CreateWicBitmapRenderTarget(bmp, &props, &rt);
    if (FAILED(hr) || !rt) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: CreateWicBitmapRenderTarget failed (0x%08lx)\n", (unsigned long)hr);
        bmp->Release();
        return 1;
    }
    lpw_configure_text_rendering(rt, lp_dwrite_factory(app->measurer));
    LpwPaintCtx pc;
    fill_paint_ctx(app, &pc, rt, app->cfg.anim_ms >= 0.0 ? app->cfg.anim_ms : 0.0, NULL);
    double t0 = now_ms();
    rt->BeginDraw();
    const bool painted = lpw_render_scene(&pc, (float)w, (float)h);
    hr = rt->EndDraw();
    double t1 = now_ms();
    rt->Release();
    if (!painted || FAILED(hr)) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: native paint refused (preflight=%d, HRESULT=%08lx)\n",
                painted, (unsigned long)hr);
        bmp->Release();
        return 1;
    }

    char *out_dir = exact_copy(app->cfg.headless_png);
    if (!out_dir) { bmp->Release(); return config_error("PNG path") ? 0 : 1; }
    for (char *c = out_dir; *c; c++) if (*c == '/') *c = '\\';
    char *sl = strrchr(out_dir, '\\');
    if (sl && sl != out_dir) {
        *sl = '\0';
        lpw_ensure_dir_tree(out_dir);
    }
    free(out_dir);
    wchar_t *wpath = config_wide(app->cfg.headless_png);
    if (!wpath) { bmp->Release(); return 1; }
    IWICStream *stream = NULL;
    IWICBitmapEncoder *enc = NULL;
    IWICBitmapFrameEncode *frame = NULL;
    bool ok = false;
    if (SUCCEEDED(app->wic->CreateStream(&stream)) && SUCCEEDED(stream->InitializeFromFilename(wpath, GENERIC_WRITE)) &&
        SUCCEEDED(app->wic->CreateEncoder(GUID_ContainerFormatPng, NULL, &enc)) &&
        SUCCEEDED(enc->Initialize(stream, WICBitmapEncoderNoCache)) && SUCCEEDED(enc->CreateNewFrame(&frame, NULL)) &&
        SUCCEEDED(frame->Initialize(NULL)) && SUCCEEDED(frame->SetSize(w, h))) {
        WICPixelFormatGUID fmt = GUID_WICPixelFormat32bppBGRA;
        if (SUCCEEDED(frame->SetPixelFormat(&fmt)) && SUCCEEDED(frame->WriteSource(bmp, NULL)) &&
            SUCCEEDED(frame->Commit()) && SUCCEEDED(enc->Commit())) {
            ok = true;
        }
    }
    double t2 = now_ms();
    if (frame) frame->Release();
    if (enc) enc->Release();
    if (stream) stream->Release();
    bmp->Release();
    free(wpath);
    if (!write_receipt(app, &pc, t1 - t0, t2 - t1, app->cfg.headless_png, ok)) ok = false;
    if (!ok) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: PNG encode to %s failed\n", app->cfg.headless_png);
        return 1;
    }
    fprintf(stdout, LPW_LOG_PREFIX "wrote %s (%ux%u, painted=%u culled=%u svg=%u fonts=%zu terminal=%d)\n",
            app->cfg.headless_png, w, h, pc.painted_nodes, pc.culled_subtrees, pc.svg_shapes, app->font_files,
            app->terminal ? 1 : 0);
    return 0;
}
