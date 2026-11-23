/*
 * Lakeport Desktop (Windows) — Hybrid Native Win32 Child EDIT Controls
 *
 * Mounts real Win32 `EDIT` child HWNDs (single-line and multiline) over the Direct2D
 * canvas, reconciled by canonical NodeId:
 *   - Native Win32 selection, Up/Down multiline navigation, drag-select, Ctrl+Z undo,
 *     native IMM32/TSF IME composition, system context menu, and native UIA text pattern
 *   - Password masking (ES_PASSWORD / EM_SETPASSWORDCHAR), cue banner placeholder
 *     (EM_SETCUEBANNER), readOnly (ES_READONLY / EM_SETREADONLY), disabled (EnableWindow)
 *   - CSS typography (CreateFontW) and color sync (WM_CTLCOLOREDIT / WM_CTLCOLORSTATIC)
 *   - Flicker-free batch positioning via BeginDeferWindowPos / DeferWindowPos / EndDeferWindowPos
 *   - Echo-suppressed EN_CHANGE -> canonical host_send_input
 *   - Subclassed via SetWindowLongPtrW(GWLP_WNDPROC) (zero comctl32.lib dependency)
 *   - Headless mode never creates child HWNDs; Direct2D renders full DirectWrite text.
 */

#ifndef EM_SETCUEBANNER
#define EM_SETCUEBANNER 0x1501
#endif

/* Forward declarations from host_uia.inc / host_frame_pipeline.inc */
static void host_mark_layout_dirty(HostApp *app);
static void host_relayout_and_redraw(HostApp *app);
static bool lpw_focus_step(HostApp *app, bool backwards);
static bool lpw_set_focus_node(HostApp *app, int64_t next_focus, bool keyboard_focus);

static bool lpw_input_is_text_control(const LpMirrorNode *mn) {
    if (!mn || mn->kind != LP_NODE_INPUT) return false;
    const char *itype = mn->element ? lp_element_attr(mn->element, "type") : NULL;
    if (!itype && mn->style) itype = lp_node_style_attr(mn->style, "type");
    if (itype) {
        if (!_stricmp(itype, "checkbox") || !_stricmp(itype, "radio") ||
            !_stricmp(itype, "range") || !_stricmp(itype, "color") ||
            !_stricmp(itype, "file") || !_stricmp(itype, "hidden") ||
            !_stricmp(itype, "button") || !_stricmp(itype, "submit") ||
            !_stricmp(itype, "reset")) {
            return false;
        }
    }
    return true;
}

static bool lpw_input_is_password(const LpMirrorNode *mn) {
    if (!mn || mn->kind != LP_NODE_INPUT) return false;
    if (mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                      mn->style->tag_kind == LP_TAG_KIND_TEXTAREA)) {
        return false;
    }
    const char *itype = mn->element ? lp_element_attr(mn->element, "type") : NULL;
    if (!itype && mn->style) itype = lp_node_style_attr(mn->style, "type");
    if (itype && !_stricmp(itype, "password")) return true;
    if (mn->element) {
        const LpElementValue *content = lp_element_value_at(mn->element, 0);
        if (content) {
            const LpElementValue *extras = lp_element_value_at(content, 5);
            if (extras && extras->kind == LP_ELEMENT_VECTOR) {
                uint32_t it_tag = 0;
                if (lp_element_value_tag(lp_element_value_at(extras, 0), &it_tag) && it_tag == 1u) {
                    return true;
                }
            }
        }
    }
    return false;
}

static bool lpw_input_is_read_only(const LpMirrorNode *mn) {
    if (!mn) return false;
    if (mn->element) {
        const LpElementValue *content = lp_element_value_at(mn->element, 0);
        if (content) {
            const LpElementValue *extras = lp_element_value_at(content, 5);
            if (extras && extras->kind == LP_ELEMENT_VECTOR) {
                const LpElementValue *ro = lp_element_value_at(extras, 7);
                if (ro && ro->kind == LP_ELEMENT_BOOL && ro->as.boolean) {
                    return true;
                }
            }
        }
        const char *ro_attr = lp_element_attr(mn->element, "readonly");
        if (ro_attr && (!_stricmp(ro_attr, "true") || strcmp(ro_attr, "1") == 0 || *ro_attr == '\0')) {
            return true;
        }
    }
    return false;
}

static MountedNativeEdit *lpw_native_edit_find(HostApp *app, int64_t node_id) {
    if (!app) return NULL;
    for (size_t i = 0; i < app->native_edit_count; i++) {
        if (app->native_edits[i].node_id == node_id) return &app->native_edits[i];
    }
    return NULL;
}

static bool lpw_native_edit_is_mounted(const HostApp *app, int64_t node_id) {
    if (!app || app->cfg.headless) return false;
    for (size_t i = 0; i < app->native_edit_count; i++) {
        if (app->native_edits[i].node_id == node_id &&
            app->native_edits[i].hwnd &&
            IsWindow(app->native_edits[i].hwnd)) {
            return true;
        }
    }
    return false;
}

static MountedNativeEdit *lpw_native_edit_find_hwnd(HostApp *app, HWND child) {
    if (!app || !child) return NULL;
    for (size_t i = 0; i < app->native_edit_count; i++) {
        if (app->native_edits[i].hwnd == child) return &app->native_edits[i];
    }
    return NULL;
}

/* Check a child HWND's own WS_VISIBLE style bit rather than IsWindowVisible(), which
 * returns FALSE in non-interactive Session 0 or when a top-level ancestor is hidden. */
static bool lpw_hwnd_has_visible_style(HWND hwnd) {
    return hwnd && ((GetWindowLongPtrW(hwnd, GWL_STYLE) & WS_VISIBLE) != 0);
}

static bool lpw_any_native_edit_ime_composing(const HostApp *app) {
    if (!app) return false;
    for (size_t i = 0; i < app->native_edit_count; i++) {
        if (app->native_edits[i].ime_composing &&
            app->native_edits[i].hwnd &&
            IsWindow(app->native_edits[i].hwnd)) {
            return true;
        }
    }
    return false;
}

static void lpw_native_edit_release_slot(MountedNativeEdit *slot) {
    if (!slot) return;
    if (slot->hwnd && IsWindow(slot->hwnd)) {
        SetWindowLongPtrW(slot->hwnd, GWLP_USERDATA, 0);
        if (slot->orig_proc) {
            SetWindowLongPtrW(slot->hwnd, GWLP_WNDPROC, (LONG_PTR)slot->orig_proc);
        }
        DestroyWindow(slot->hwnd);
    }
    slot->hwnd = NULL;
    slot->orig_proc = NULL;
    if (slot->font) {
        DeleteObject(slot->font);
        slot->font = NULL;
    }
    if (slot->bg_brush) {
        DeleteObject(slot->bg_brush);
        slot->bg_brush = NULL;
    }
    free(slot->last_font_family);
    slot->last_font_family = NULL;
    free(slot->last_value);
    slot->last_value = NULL;
    free(slot->last_placeholder);
    slot->last_placeholder = NULL;
}

/* Convert LF -> CRLF for Win32 multiline EDIT */
static char *lpw_lf_to_crlf(const char *s) {
    if (!s) return _strdup("");
    size_t len = strlen(s);
    size_t extra = 0;
    for (size_t i = 0; i < len; i++) {
        if (s[i] == '\n' && (i == 0 || s[i - 1] != '\r')) extra++;
    }
    char *out = (char *)malloc(len + extra + 1);
    if (!out) return NULL;
    size_t o = 0;
    for (size_t i = 0; i < len; i++) {
        if (s[i] == '\n' && (i == 0 || s[i - 1] != '\r')) out[o++] = '\r';
        out[o++] = s[i];
    }
    out[o] = '\0';
    return out;
}

/* Convert CRLF -> LF when reading from Win32 multiline EDIT */
static void lpw_crlf_to_lf_inplace(char *s) {
    if (!s) return;
    char *r = s, *w = s;
    while (*r) {
        if (r[0] == '\r' && r[1] == '\n') {
            r++;
        } else {
            *w++ = *r++;
        }
    }
    *w = '\0';
}

static char *lpw_read_edit_utf8(HWND hwnd, bool multiline) {
    int wlen = GetWindowTextLengthW(hwnd);
    if (wlen <= 0) return _strdup("");
    wchar_t *wbuf = (wchar_t *)calloc((size_t)wlen + 2u, sizeof(wchar_t));
    if (!wbuf) return NULL;
    GetWindowTextW(hwnd, wbuf, wlen + 1);
    char *u8 = lpw_wide_to_utf8(wbuf);
    free(wbuf);
    if (u8 && multiline) lpw_crlf_to_lf_inplace(u8);
    return u8;
}

static COLORREF lpw_color_to_colorref(LpColor c, COLORREF fallback) {
    if (((c >> 24) & 0xFFu) == 0u) return fallback;
    BYTE r = (BYTE)((c >> 16) & 0xFFu);
    BYTE g = (BYTE)((c >> 8) & 0xFFu);
    BYTE b = (BYTE)(c & 0xFFu);
    return RGB(r, g, b);
}

static void lpw_native_edit_sync_style(HostApp *app, MountedNativeEdit *slot, const LpComputedStyle *cs) {
    if (!app || !slot || !slot->hwnd || !cs) return;
    float sc = app->scale > 0.0f ? app->scale : 1.0f;
    float fsz = cs->font_size > 4.0f ? cs->font_size : 14.0f;
    int font_px = (int)lroundf(fsz * sc);
    if (font_px < 8) font_px = 8;
    int weight = (cs->font_weight >= 100 && cs->font_weight <= 900) ? cs->font_weight : FW_NORMAL;
    bool italic = cs->italic;

    /* Extract primary family token before first comma */
    char fam[64] = "Segoe UI";
    if (cs->font_family && *cs->font_family) {
        const char *p = cs->font_family;
        while (*p == ' ' || *p == '\'' || *p == '"') p++;
        size_t o = 0;
        while (*p && *p != ',' && *p != '\'' && *p != '"' && o + 1 < sizeof(fam)) {
            fam[o++] = *p++;
        }
        while (o > 0 && fam[o - 1] == ' ') o--;
        fam[o] = '\0';
        if (!fam[0] || !_stricmp(fam, "sans-serif") || !_stricmp(fam, "system-ui")) {
            snprintf(fam, sizeof(fam), "Segoe UI");
        } else if (!_stricmp(fam, "monospace") || !_stricmp(fam, "ui-monospace")) {
            snprintf(fam, sizeof(fam), "Consolas");
        } else if (!_stricmp(fam, "serif")) {
            snprintf(fam, sizeof(fam), "Georgia");
        }
    }

    if (!slot->font || slot->last_font_px != font_px || slot->last_font_weight != weight ||
        slot->last_font_italic != italic || !slot->last_font_family || strcmp(slot->last_font_family, fam) != 0) {
        wchar_t *wfam = lpw_utf8_to_wide(fam);
        HFONT nf = CreateFontW(-font_px, 0, 0, 0, weight, italic ? TRUE : FALSE, FALSE, FALSE,
                               DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
                               CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_DONTCARE,
                               wfam ? wfam : L"Segoe UI");
        free(wfam);
        if (nf) {
            SendMessageW(slot->hwnd, WM_SETFONT, (WPARAM)nf, TRUE);
            if (slot->font) DeleteObject(slot->font);
            slot->font = nf;
            slot->last_font_px = font_px;
            slot->last_font_weight = weight;
            slot->last_font_italic = italic;
            free(slot->last_font_family);
            slot->last_font_family = _strdup(fam);
        }
    }

    bool ctrl_dark = (cs->color_scheme_flags != LP_COLOR_SCHEME_NORMAL)
                         ? lp_style_used_color_scheme_is_dark(cs, app->vp.dark)
                         : app->vp.dark;
    COLORREF def_fg = ctrl_dark ? RGB(0xF1, 0xF5, 0xF9) : RGB(0x0F, 0x17, 0x2A);
    COLORREF def_bg = ctrl_dark ? RGB(0x1E, 0x29, 0x3B) : RGB(0xFF, 0xFF, 0xFF);
    COLORREF fg = lpw_color_to_colorref(cs->color, def_fg);
    COLORREF bg = lpw_color_to_colorref(cs->background_color, def_bg);
    if (!slot->bg_brush || slot->bg_color != bg || slot->fg_color != fg) {
        slot->fg_color = fg;
        slot->bg_color = bg;
        if (slot->bg_brush) DeleteObject(slot->bg_brush);
        slot->bg_brush = CreateSolidBrush(bg);
        InvalidateRect(slot->hwnd, NULL, TRUE);
    }
}

static LRESULT lpw_native_edit_handle_ctlcolor(HostApp *app, HDC hdc, HWND child) {
    MountedNativeEdit *slot = lpw_native_edit_find_hwnd(app, child);
    if (!slot || !slot->bg_brush) return 0;
    SetTextColor(hdc, slot->fg_color);
    SetBkColor(hdc, slot->bg_color);
    return (LRESULT)slot->bg_brush;
}

static LpModifiers lpw_current_modifiers(void) {
    LpModifiers m;
    m.shift = (GetKeyState(VK_SHIFT) & 0x8000) != 0;
    m.control = (GetKeyState(VK_CONTROL) & 0x8000) != 0;
    m.alt = (GetKeyState(VK_MENU) & 0x8000) != 0;
    m.meta = ((GetKeyState(VK_LWIN) | GetKeyState(VK_RWIN)) & 0x8000) != 0;
    return m;
}

static void lpw_native_edit_dispatch_key(HostApp *app, int64_t node_id, LpElementEventKind kind,
                                         WPARAM vk, bool repeat) {
    if (!app || app->terminal || node_id < 0) return;
    bool sent = false;
    {
        HOST_READ(app);
        if (!host_reader) return;
        const LpLayoutNode *start = lp_styled_doc_find_by_id(host_doc(app), node_id);
        const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
        int64_t target_id = -1;
        for (const LpLayoutNode *n = start; n && m; n = n->parent) {
            if (n->id < 0 || !n->enabled) continue;
            const LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, (uint32_t)n->id);
            if (mn && mn->enabled && mn->element && lp_element_props_subscribed(mn->element, kind)) {
                target_id = n->id;
                break;
            }
        }
        if (target_id < 0) return;
        char key_buf[32] = {0};
        char code_buf[32] = {0};
        const char *key_name = NULL;
        switch (vk) {
            case VK_RETURN: key_name = "Enter"; snprintf(code_buf, sizeof(code_buf), "Enter"); break;
            case VK_ESCAPE: key_name = "Escape"; snprintf(code_buf, sizeof(code_buf), "Escape"); break;
            case VK_TAB:    key_name = "Tab"; snprintf(code_buf, sizeof(code_buf), "Tab"); break;
            case VK_BACK:   key_name = "Backspace"; snprintf(code_buf, sizeof(code_buf), "Backspace"); break;
            case VK_DELETE: key_name = "Delete"; snprintf(code_buf, sizeof(code_buf), "Delete"); break;
            case VK_LEFT:   key_name = "ArrowLeft"; snprintf(code_buf, sizeof(code_buf), "ArrowLeft"); break;
            case VK_RIGHT:  key_name = "ArrowRight"; snprintf(code_buf, sizeof(code_buf), "ArrowRight"); break;
            case VK_UP:     key_name = "ArrowUp"; snprintf(code_buf, sizeof(code_buf), "ArrowUp"); break;
            case VK_DOWN:   key_name = "ArrowDown"; snprintf(code_buf, sizeof(code_buf), "ArrowDown"); break;
            case VK_HOME:   key_name = "Home"; snprintf(code_buf, sizeof(code_buf), "Home"); break;
            case VK_END:    key_name = "End"; snprintf(code_buf, sizeof(code_buf), "End"); break;
            default:
                if (vk >= 'A' && vk <= 'Z') {
                    bool shift = (GetKeyState(VK_SHIFT) & 0x8000) != 0;
                    key_buf[0] = (char)(shift ? vk : (vk + ('a' - 'A')));
                    key_name = key_buf;
                    snprintf(code_buf, sizeof(code_buf), "Key%c", (char)vk);
                } else if (vk >= '0' && vk <= '9') {
                    key_buf[0] = (char)vk;
                    key_name = key_buf;
                    snprintf(code_buf, sizeof(code_buf), "Digit%c", (char)vk);
                }
                break;
        }
        if (!key_name) return;
        LpElementEvent ev = {};
        ev.kind = kind;
        ev.data.key.key = key_name;
        ev.data.key.key_len = strlen(key_name);
        ev.data.key.code = code_buf[0] ? code_buf : key_name;
        ev.data.key.code_len = strlen(ev.data.key.code);
        ev.data.key.repeat = repeat;
        ev.data.key.modifiers = lpw_current_modifiers();
        sent = host_send_element_event(app, (uint32_t)target_id, lp_native_frame_generation(host_frame(app)), &ev);
    }
    if (sent) {
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
}

static bool lpw_native_edit_dispatch_submit(HostApp *app, uint32_t node_id) {
    if (!app || app->terminal) return false;
    bool sent = false;
    {
        HOST_READ(app);
        if (!host_reader) return false;
        const LpLayoutNode *start = lp_styled_doc_find_by_id(host_doc(app), (int64_t)node_id);
        const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
        uint32_t target = node_id;
        bool subscribed = false;
        for (const LpLayoutNode *n = start; n; n = n->parent) {
            if (n->id < 0 || !n->enabled) continue;
            const LpMirrorNode *mn = m ? lp_mirror_get(m, (uint32_t)n->id) : NULL;
            if (mn && mn->enabled && mn->element && lp_element_props_subscribed(mn->element, LP_EVENT_SUBMIT)) {
                target = (uint32_t)n->id;
                subscribed = true;
                break;
            }
        }
        if (!subscribed) return false;
        LpElementEvent sub = {};
        sub.kind = LP_EVENT_SUBMIT;
        sent = host_send_element_event(app, target, lp_native_frame_generation(host_frame(app)), &sub);
    }
    if (sent) {
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return true;
    }
    return false;
}

static LRESULT CALLBACK lpw_native_edit_subclass_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    MountedNativeEdit *slot = (MountedNativeEdit *)GetWindowLongPtrW(hwnd, GWLP_USERDATA);
    if (!slot || !slot->orig_proc) return DefWindowProcW(hwnd, msg, wp, lp);
    HostApp *app = slot->app;
    WNDPROC orig = slot->orig_proc;
    int64_t node_id = slot->node_id;
    bool multiline = slot->multiline;
    bool is_password = slot->password;
    bool is_read_only = slot->read_only;

    switch (msg) {
        case WM_COPY:
            if (is_password) return 0;
            break;
        case WM_CUT:
            if (is_password || is_read_only) return 0;
            break;
        case WM_PASTE:
        case WM_CLEAR:
            if (is_read_only) return 0;
            break;
        case WM_IME_STARTCOMPOSITION:
            slot->ime_composing = true;
            if (app) app->ime_composing = true;
            break;
        case WM_IME_ENDCOMPOSITION: {
            slot->ime_composing = false;
            LRESULT res = CallWindowProcW(orig, hwnd, msg, wp, lp);
            if (app && !app->terminal) {
                if (!lpw_any_native_edit_ime_composing(app) && !(app->ime_preedit && *app->ime_preedit)) {
                    app->ime_composing = false;
                }
#ifdef LP_NATIVE_DEV
                if (app->dev_hmr_deferred && !app->ime_composing) {
                    app->dev_hmr_deferred = false;
                    host_dev_poll(app);
                }
#endif
            }
            return res;
        }
        case WM_KEYDOWN: {
            bool shift = (GetKeyState(VK_SHIFT) & 0x8000) != 0;
            bool ctrl = (GetKeyState(VK_CONTROL) & 0x8000) != 0;
            bool repeat = (lp & (1LL << 30)) != 0;
            if (wp == VK_TAB && !ctrl && app) {
                lpw_focus_step(app, shift);
                return 0;
            }
            if (wp == VK_RETURN && !multiline && app) {
                lpw_native_edit_dispatch_key(app, node_id, LP_EVENT_KEY_DOWN, wp, repeat);
                if (!app->terminal) lpw_native_edit_dispatch_submit(app, (uint32_t)node_id);
                return 0;
            }
            if (wp == VK_ESCAPE && app) {
                lpw_native_edit_dispatch_key(app, node_id, LP_EVENT_KEY_DOWN, wp, repeat);
                if (!app->terminal) lpw_set_focus_node(app, -1, true);
                if (app->hwnd) SetFocus(app->hwnd);
                return 0;
            }
            if (wp == 'A' && ctrl) {
                SendMessageW(hwnd, EM_SETSEL, 0, -1);
                return 0;
            }
            if (app) {
                lpw_native_edit_dispatch_key(app, node_id, LP_EVENT_KEY_DOWN, wp, repeat);
                if (!IsWindow(hwnd)) return 0;
            }
            break;
        }
        case WM_CHAR:
            if (wp == VK_TAB || (wp == VK_RETURN && !multiline) || wp == VK_ESCAPE) {
                return 0; /* Suppress system beep on handled control keys */
            }
            break;
        case WM_KEYUP:
            if (app) {
                lpw_native_edit_dispatch_key(app, node_id, LP_EVENT_KEY_UP, wp, false);
                if (!IsWindow(hwnd)) return 0;
            }
            break;
        case WM_SETFOCUS:
            if (app && !app->native_edits_syncing_focus) {
                lpw_set_focus_node(app, node_id, false);
            }
            break;
        case WM_KILLFOCUS:
            slot->ime_composing = false;
            if (app && !lpw_any_native_edit_ime_composing(app) && !(app->ime_preedit && *app->ime_preedit)) {
                app->ime_composing = false;
            }
            if (app && !app->native_edits_syncing_focus && app->inter.focus_id == node_id) {
                HWND next_focus = (HWND)wp;
                if (!next_focus || !lpw_native_edit_find_hwnd(app, next_focus)) {
                    lpw_set_focus_node(app, -1, false);
                }
            }
            break;
        case WM_MOUSEWHEEL:
        case WM_MOUSEHWHEEL:
            if (!multiline && app && app->hwnd) {
                return SendMessageW(app->hwnd, msg, wp, lp);
            }
            break;
        default:
            break;
    }
    return CallWindowProcW(orig, hwnd, msg, wp, lp);
}

static void lpw_native_edit_handle_command(HostApp *app, WPARAM wp, LPARAM lp) {
    if (!app || app->terminal) return;
    WORD code = HIWORD(wp);
    HWND child = (HWND)lp;
    if (code != EN_CHANGE || !child) return;
    MountedNativeEdit *slot = lpw_native_edit_find_hwnd(app, child);
    if (!slot || slot->syncing || slot->read_only || !slot->enabled) return;

    char *u8 = lpw_read_edit_utf8(child, slot->multiline);
    if (!u8) return;
    if (slot->last_value && strcmp(slot->last_value, u8) == 0) {
        free(u8);
        return;
    }
    free(slot->last_value);
    slot->last_value = _strdup(u8);
    int64_t node_id = slot->node_id;

    if (host_send_input(app, (uint32_t)node_id, u8)) {
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
    free(u8);
}

static bool lpw_native_edit_create_slot(HostApp *app, MountedNativeEdit *slot, int64_t node_id,
                                        bool multiline, bool is_password, bool read_only) {
    if (!app || !app->hwnd || !slot) return false;
    DWORD style = WS_CHILD | WS_TABSTOP | ES_LEFT;
    if (multiline) {
        style |= ES_MULTILINE | ES_WANTRETURN | ES_AUTOVSCROLL | WS_VSCROLL;
    } else {
        style |= ES_AUTOHSCROLL;
        if (is_password) style |= ES_PASSWORD;
    }
    if (read_only) style |= ES_READONLY;

    HWND child = CreateWindowExW(0, L"EDIT", L"", style, 0, 0, 10, 10, app->hwnd,
                                 (HMENU)(UINT_PTR)(0x20000u + (uint32_t)node_id),
                                 GetModuleHandleW(NULL), NULL);
    if (!child) return false;

    slot->app = app;
    slot->node_id = node_id;
    slot->hwnd = child;
    slot->multiline = multiline;
    slot->password = is_password;
    slot->read_only = read_only;
    slot->enabled = true;
    slot->syncing = true;
    slot->placed = false;

    SetWindowLongPtrW(child, GWLP_USERDATA, (LONG_PTR)slot);
    slot->orig_proc = (WNDPROC)SetWindowLongPtrW(child, GWLP_WNDPROC, (LONG_PTR)lpw_native_edit_subclass_proc);
    slot->syncing = false;
    return true;
}

static void lpw_reconcile_native_edits(HostApp *app) {
    if (!app || app->cfg.headless || !app->hwnd || !app->frame) return;
    const LpStyledDocument *doc = lp_native_frame_document(app->frame);
    const LpViewMirror *mirror = lp_native_frame_mirror(app->frame);
    if (!doc || !mirror) return;

    for (size_t i = 0; i < app->native_edit_count; i++) {
        app->native_edits[i].seen = false;
    }

    float sc = app->scale > 0.0f ? app->scale : 1.0f;
    size_t to_position = 0;

    for (size_t i = 0; i < doc->node_count; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (!n || n->kind != LP_LN_INPUT || n->id < 0 || lp_layout_is_file_input(n)) continue;
        const LpMirrorNode *mn = lp_mirror_get(mirror, (uint32_t)n->id);
        if (!lpw_input_is_text_control(mn)) continue;

        bool multiline = n->multiline ||
                         (mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                                        mn->style->tag_kind == LP_TAG_KIND_TEXTAREA));
        bool is_password = (!multiline && lpw_input_is_password(mn));

        const char *ph = lp_layout_placeholder_text(n);
        char ph_buf[512] = {0};
        if (mn->element) {
            const LpElementValue *content = lp_element_value_at(mn->element, 0);
            if (content) {
                LpElementString ph_s = {0};
                if ((!ph || !*ph) &&
                    lp_element_value_string(lp_element_value_at(content, 3), &ph_s) &&
                    ph_s.length > 0) {
                    size_t copy_len = ph_s.length < sizeof(ph_buf) - 1 ? ph_s.length : sizeof(ph_buf) - 1;
                    memcpy(ph_buf, ph_s.data, copy_len);
                    ph_buf[copy_len] = '\0';
                    ph = ph_buf;
                }
            }
        }
        bool read_only = lpw_input_is_read_only(mn);
        bool enabled = mn->enabled;
        const char *val = mn->value ? mn->value : "";
        if (!ph) ph = "";

        MountedNativeEdit *slot = lpw_native_edit_find(app, n->id);
        bool is_new = (slot == NULL);
        if (slot && slot->multiline != multiline) {
            lpw_native_edit_release_slot(slot);
        }
        if (!slot) {
            if (app->native_edit_count == app->native_edit_cap) {
                size_t nc = app->native_edit_cap ? app->native_edit_cap * 2 : 8;
                MountedNativeEdit *arr = (MountedNativeEdit *)realloc(app->native_edits, nc * sizeof(MountedNativeEdit));
                if (!arr) continue;
                app->native_edits = arr;
                app->native_edit_cap = nc;
                /* Rebind GWLP_USERDATA after realloc moves MountedNativeEdit addresses */
                for (size_t k = 0; k < app->native_edit_count; k++) {
                    if (app->native_edits[k].hwnd && IsWindow(app->native_edits[k].hwnd)) {
                        SetWindowLongPtrW(app->native_edits[k].hwnd, GWLP_USERDATA, (LONG_PTR)&app->native_edits[k]);
                    }
                }
            }
            slot = &app->native_edits[app->native_edit_count++];
            memset(slot, 0, sizeof(*slot));
        }
        if (!slot->hwnd) {
            if (!lpw_native_edit_create_slot(app, slot, n->id, multiline, is_password, read_only)) {
                if (is_new) app->native_edit_count--;
                continue;
            }
        }
        slot->seen = true;
        slot->syncing = true;

        /* Sync text content only when Lean's canonical value diverges from the native EDIT,
         * and never clobber an active IME composition preedit session. */
        if (!slot->ime_composing) {
            char *cur_u8 = lpw_read_edit_utf8(slot->hwnd, multiline);
            if (!cur_u8 || strcmp(cur_u8, val) != 0) {
                DWORD sel_s = 0, sel_e = 0;
                SendMessageW(slot->hwnd, EM_GETSEL, (WPARAM)&sel_s, (LPARAM)&sel_e);
                char *win_txt = multiline ? lpw_lf_to_crlf(val) : _strdup(val);
                wchar_t *wval = lpw_utf8_to_wide(win_txt ? win_txt : "");
                free(win_txt);
                if (wval) {
                    SetWindowTextW(slot->hwnd, wval);
                    free(wval);
                }
                SendMessageW(slot->hwnd, EM_SETSEL, (WPARAM)sel_s, (LPARAM)sel_e);
                free(slot->last_value);
                slot->last_value = _strdup(val);
            }
            free(cur_u8);
        }

        if (!multiline && slot->password != is_password) {
            SendMessageW(slot->hwnd, EM_SETPASSWORDCHAR, is_password ? (WPARAM)0x25CFu : 0u, 0);
            InvalidateRect(slot->hwnd, NULL, TRUE);
            slot->password = is_password;
        }
        if (!multiline && (!slot->last_placeholder || strcmp(slot->last_placeholder, ph) != 0)) {
            wchar_t *wph = lpw_utf8_to_wide(ph);
            if (wph) {
                SendMessageW(slot->hwnd, EM_SETCUEBANNER, FALSE, (LPARAM)wph);
                free(wph);
            }
            free(slot->last_placeholder);
            slot->last_placeholder = _strdup(ph);
        }
        if (slot->read_only != read_only) {
            SendMessageW(slot->hwnd, EM_SETREADONLY, read_only ? TRUE : FALSE, 0);
            slot->read_only = read_only;
        }
        if (slot->enabled != enabled) {
            EnableWindow(slot->hwnd, enabled ? TRUE : FALSE);
            slot->enabled = enabled;
        }
        lpw_native_edit_sync_style(app, slot, &n->style);
        slot->last_synced_gen = app->generation;
        slot->syncing = false;
        to_position++;
    }

    /* Unmount removed edits cleanly */
    size_t keep = 0;
    bool compacted = false;
    for (size_t i = 0; i < app->native_edit_count; i++) {
        if (app->native_edits[i].seen) {
            if (keep != i) {
                app->native_edits[keep] = app->native_edits[i];
                compacted = true;
            }
            keep++;
        } else {
            lpw_native_edit_release_slot(&app->native_edits[i]);
            compacted = true;
        }
    }
    app->native_edit_count = keep;
    if (compacted) {
        for (size_t i = 0; i < app->native_edit_count; i++) {
            if (app->native_edits[i].hwnd && IsWindow(app->native_edits[i].hwnd)) {
                SetWindowLongPtrW(app->native_edits[i].hwnd, GWLP_USERDATA, (LONG_PTR)&app->native_edits[i]);
            }
        }
    }

    /* Batch reposition all mounted native edits via DeferWindowPos with SetWindowPos fallback */
    if (to_position > 0 && app->native_edit_count > 0) {
        HDWP hdwp = BeginDeferWindowPos((int)app->native_edit_count);
        bool batch_failed = (hdwp == NULL);
        for (size_t i = 0; i < app->native_edit_count; i++) {
            MountedNativeEdit *slot = &app->native_edits[i];
            if (!slot->hwnd) continue;
            const LpLayoutNode *n = lp_native_frame_find(app->frame, slot->node_id);
            bool visible = n && n->laid_out && lp_layout_used_display(n) != LP_DISP_NONE && lp_layout_used_visible(n);
            int rx = 0, ry = 0, rw = 0, rh = 0;
            if (visible) {
                float box_h = (n->error_height > 0.0f) ? fmaxf(0.0f, n->height - n->error_height) : n->height;
                float vx = 0.0f, vy = 0.0f;
                lp_styled_doc_viewport_origin(n, &vx, &vy);
                float cw = fmaxf(0.0f, n->width - n->pad_left - n->pad_right);
                float ch = fmaxf(0.0f, box_h - n->pad_top - n->pad_bottom);
                rx = (int)lroundf((vx + n->pad_left) * sc);
                ry = (int)lroundf((vy + n->pad_top) * sc);
                rw = (int)lroundf(cw * sc);
                rh = (int)lroundf(ch * sc);
                int cl = 0, ct = 0, cr = 0, cb = 0;
                if (rw < 2 || rh < 2 ||
                    !lpw_compute_ancestor_clip_px(app, n, &cl, &ct, &cr, &cb) ||
                    !lpw_apply_child_hwnd_clip(slot->hwnd, &slot->clip_rgn_active,
                                               rx, ry, rw, rh, cl, ct, cr, cb)) {
                    visible = false;
                }
            }
            UINT flags = SWP_NOZORDER | SWP_NOACTIVATE | (visible ? SWP_SHOWWINDOW : SWP_HIDEWINDOW);
            if (!visible) {
                if (lpw_hwnd_has_visible_style(slot->hwnd)) {
                    if (hdwp) {
                        hdwp = DeferWindowPos(hdwp, slot->hwnd, NULL, 0, 0, 0, 0,
                                              SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE | SWP_HIDEWINDOW);
                        if (!hdwp) batch_failed = true;
                    }
                    if (!hdwp) ShowWindow(slot->hwnd, SW_HIDE);
                }
            } else if (!slot->placed || slot->last_x != rx || slot->last_y != ry ||
                       slot->last_w != rw || slot->last_h != rh || !lpw_hwnd_has_visible_style(slot->hwnd)) {
                slot->last_x = rx;
                slot->last_y = ry;
                slot->last_w = rw;
                slot->last_h = rh;
                slot->placed = true;
                if (hdwp) {
                    hdwp = DeferWindowPos(hdwp, slot->hwnd, NULL, rx, ry, rw, rh, flags);
                    if (!hdwp) batch_failed = true;
                }
                if (!hdwp) SetWindowPos(slot->hwnd, NULL, rx, ry, rw, rh, flags);
            }
        }
        if (hdwp && !EndDeferWindowPos(hdwp)) batch_failed = true;
        if (batch_failed) {
            for (size_t i = 0; i < app->native_edit_count; i++) {
                MountedNativeEdit *slot = &app->native_edits[i];
                if (!slot->hwnd) continue;
                const LpLayoutNode *n = lp_native_frame_find(app->frame, slot->node_id);
                bool visible = n && n->laid_out && lp_layout_used_display(n) != LP_DISP_NONE && lp_layout_used_visible(n);
                if (visible) {
                    int cl = 0, ct = 0, cr = 0, cb = 0;
                    if (slot->last_w < 2 || slot->last_h < 2 ||
                        !lpw_compute_ancestor_clip_px(app, n, &cl, &ct, &cr, &cb) ||
                        !lpw_apply_child_hwnd_clip(slot->hwnd, &slot->clip_rgn_active,
                                                   slot->last_x, slot->last_y, slot->last_w, slot->last_h, cl, ct, cr, cb)) {
                        visible = false;
                    }
                }
                if (!visible) ShowWindow(slot->hwnd, SW_HIDE);
                else SetWindowPos(slot->hwnd, NULL, slot->last_x, slot->last_y, slot->last_w, slot->last_h,
                                  SWP_NOZORDER | SWP_NOACTIVATE | SWP_SHOWWINDOW);
            }
        }
    }
}

/* Fast scroll-only batch reposition without full layout rebuild */
static void lpw_reposition_native_edits(HostApp *app) {
    if (!app || app->cfg.headless || !app->hwnd || !app->frame || app->native_edit_count == 0) return;
    float sc = app->scale > 0.0f ? app->scale : 1.0f;
    HDWP hdwp = BeginDeferWindowPos((int)app->native_edit_count);
    bool batch_failed = (hdwp == NULL);
    for (size_t i = 0; i < app->native_edit_count; i++) {
        MountedNativeEdit *slot = &app->native_edits[i];
        if (!slot->hwnd) continue;
        const LpLayoutNode *n = lp_native_frame_find(app->frame, slot->node_id);
        bool visible = n && n->laid_out && lp_layout_used_display(n) != LP_DISP_NONE && lp_layout_used_visible(n);
        int rx = 0, ry = 0, rw = 0, rh = 0;
        if (visible) {
            float box_h = (n->error_height > 0.0f) ? fmaxf(0.0f, n->height - n->error_height) : n->height;
            float vx = 0.0f, vy = 0.0f;
            lp_styled_doc_viewport_origin(n, &vx, &vy);
            rx = (int)lroundf((vx + n->pad_left) * sc);
            ry = (int)lroundf((vy + n->pad_top) * sc);
            rw = (int)lroundf(fmaxf(0.0f, n->width - n->pad_left - n->pad_right) * sc);
            rh = (int)lroundf(fmaxf(0.0f, box_h - n->pad_top - n->pad_bottom) * sc);
            int cl = 0, ct = 0, cr = 0, cb = 0;
            if (rw < 2 || rh < 2 ||
                !lpw_compute_ancestor_clip_px(app, n, &cl, &ct, &cr, &cb) ||
                !lpw_apply_child_hwnd_clip(slot->hwnd, &slot->clip_rgn_active,
                                           rx, ry, rw, rh, cl, ct, cr, cb)) {
                visible = false;
            }
        }
        if (!visible) {
            if (lpw_hwnd_has_visible_style(slot->hwnd)) {
                if (hdwp) {
                    hdwp = DeferWindowPos(hdwp, slot->hwnd, NULL, 0, 0, 0, 0,
                                          SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE | SWP_HIDEWINDOW);
                    if (!hdwp) batch_failed = true;
                }
                if (!hdwp) ShowWindow(slot->hwnd, SW_HIDE);
            }
        } else if (!slot->placed || slot->last_x != rx || slot->last_y != ry ||
                   slot->last_w != rw || slot->last_h != rh || !lpw_hwnd_has_visible_style(slot->hwnd)) {
            slot->last_x = rx;
            slot->last_y = ry;
            slot->last_w = rw;
            slot->last_h = rh;
            slot->placed = true;
            UINT flags = SWP_NOZORDER | SWP_NOACTIVATE | SWP_SHOWWINDOW;
            if (hdwp) {
                hdwp = DeferWindowPos(hdwp, slot->hwnd, NULL, rx, ry, rw, rh, flags);
                if (!hdwp) batch_failed = true;
            }
            if (!hdwp) SetWindowPos(slot->hwnd, NULL, rx, ry, rw, rh, flags);
        }
    }
    if (hdwp && !EndDeferWindowPos(hdwp)) batch_failed = true;
    if (batch_failed) {
        for (size_t i = 0; i < app->native_edit_count; i++) {
            MountedNativeEdit *slot = &app->native_edits[i];
            if (!slot->hwnd) continue;
            const LpLayoutNode *n = lp_native_frame_find(app->frame, slot->node_id);
            bool visible = n && n->laid_out && lp_layout_used_display(n) != LP_DISP_NONE && lp_layout_used_visible(n);
            if (visible) {
                int cl = 0, ct = 0, cr = 0, cb = 0;
                if (slot->last_w < 2 || slot->last_h < 2 ||
                    !lpw_compute_ancestor_clip_px(app, n, &cl, &ct, &cr, &cb) ||
                    !lpw_apply_child_hwnd_clip(slot->hwnd, &slot->clip_rgn_active,
                                               slot->last_x, slot->last_y, slot->last_w, slot->last_h, cl, ct, cr, cb)) {
                    visible = false;
                }
            }
            if (!visible) ShowWindow(slot->hwnd, SW_HIDE);
            else SetWindowPos(slot->hwnd, NULL, slot->last_x, slot->last_y, slot->last_w, slot->last_h,
                              SWP_NOZORDER | SWP_NOACTIVATE | SWP_SHOWWINDOW);
        }
    }
}

static bool lpw_native_edit_focus_node(HostApp *app, int64_t node_id) {
    MountedNativeEdit *slot = lpw_native_edit_find(app, node_id);
    if (!slot || !slot->hwnd || !lpw_hwnd_has_visible_style(slot->hwnd) || !slot->enabled) return false;
    app->native_edits_syncing_focus = true;
    SetFocus(slot->hwnd);
    app->native_edits_syncing_focus = false;
    return true;
}

static const int64_t *lpw_collect_native_edit_ids(HostApp *app, size_t *out_count) {
    *out_count = 0;
    if (!app || app->cfg.headless || app->native_edit_count == 0) return NULL;
    if (app->native_edit_count > app->native_edit_id_scratch_cap) {
        int64_t *buf = (int64_t *)realloc(app->native_edit_id_scratch,
                                          app->native_edit_count * sizeof(int64_t));
        if (!buf) return NULL;
        app->native_edit_id_scratch = buf;
        app->native_edit_id_scratch_cap = app->native_edit_count;
    }
    size_t cnt = 0;
    for (size_t i = 0; i < app->native_edit_count; i++) {
        if (app->native_edits[i].hwnd && lpw_hwnd_has_visible_style(app->native_edits[i].hwnd)) {
            app->native_edit_id_scratch[cnt++] = app->native_edits[i].node_id;
        }
    }
    *out_count = cnt;
    return cnt > 0 ? app->native_edit_id_scratch : NULL;
}

static void lpw_native_edits_destroy(HostApp *app) {
    if (!app) return;
    for (size_t i = 0; i < app->native_edit_count; i++) {
        lpw_native_edit_release_slot(&app->native_edits[i]);
    }
    free(app->native_edits);
    app->native_edits = NULL;
    app->native_edit_count = 0;
    app->native_edit_cap = 0;
    free(app->native_edit_id_scratch);
    app->native_edit_id_scratch = NULL;
    app->native_edit_id_scratch_cap = 0;
}
