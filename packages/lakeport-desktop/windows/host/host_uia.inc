/*
 * Lakeport Desktop (Windows) — Real UI Automation Tree, Fragment Providers & Focus Traversal
 *
 * Included by lakeport_windows_host.cpp (single-TU compatible).
 *
 * Replaces the single-node stub provider with a full UI Automation tree:
 *   - LpwUiaRootProvider: IRawElementProviderSimple + IRawElementProviderFragment +
 *     IRawElementProviderFragmentRoot exposing child fragments, hit testing, and focus.
 *   - LpwUiaChildProvider: IRawElementProviderSimple + IRawElementProviderFragment +
 *     IInvokeProvider + IValueProvider + IToggleProvider populated from canonical
 *     ElementProps.a11y (all 67 Core.AriaRole ordinals, labels, states, bounds, runtime IDs).
 *   - Real Tab / Shift+Tab keyboard focus traversal with canonical focus/blur dispatch,
 *     declarative focusCommand execution, focus-visible state, and UIA focus events.
 *   - Zero extra .lib dependencies: loads uiautomationcore.dll & oleaut32.dll dynamically.
 */

/* Forward declarations from host_native_inputs.inc / host_events.inc / lakeport_windows_host.cpp */
static bool lpw_native_edit_is_mounted(const HostApp *app, int64_t node_id);
static bool lpw_native_edit_focus_node(HostApp *app, int64_t node_id);
static void lpw_ime_clear_preedit(HostApp *app);
static void lpw_ime_sync_caret(HostApp *app);
static void host_mark_layout_dirty(HostApp *app);
static void host_relayout_and_redraw(HostApp *app);
static bool host_apply_scroll_fast_path(HostApp *app, int64_t node_id, float nx, float ny);

/* ---- Canonical ElementProps.a11y accessors (mirrors Linux host_a11y.inc) --------------------- */

static bool lpw_a11y_opt_str(const LpElementValue *a11y, size_t idx, const char **out_ptr, size_t *out_len) {
    const LpElementValue *f = lp_element_value_at(a11y, idx);
    LpElementString s = {NULL, 0};
    if (!f || !lp_element_value_string(f, &s) || !s.data || s.length == 0) return false;
    *out_ptr = reinterpret_cast<const char *>(s.data);
    if (out_len) *out_len = s.length;
    return true;
}

static bool lpw_a11y_opt_bool(const LpElementValue *a11y, size_t idx, bool *out) {
    const LpElementValue *f = lp_element_value_at(a11y, idx);
    if (!f || f->kind != LP_ELEMENT_BOOL) return false;
    *out = f->as.boolean;
    return true;
}

static bool lpw_a11y_opt_tag(const LpElementValue *a11y, size_t idx, uint32_t *out) {
    const LpElementValue *f = lp_element_value_at(a11y, idx);
    if (!f) return false;
    return lp_element_value_tag(f, out);
}

static bool lpw_a11y_opt_int(const LpElementValue *a11y, size_t idx, int64_t *out) {
    const LpElementValue *f = lp_element_value_at(a11y, idx);
    if (!f || f->kind != LP_ELEMENT_INTEGER) return false;
    uint64_t mag = 0;
    if (!lp_nat_to_u64(f->as.span.ptr, f->as.span.len, &mag) || mag > INT64_MAX) return false;
    *out = f->as.span.negative ? -(int64_t)mag - 1 : (int64_t)mag;
    return true;
}

static const LpElementValue *lpw_a11y_for_mirror(const LpMirrorNode *mn) {
    if (!mn || !mn->element) return NULL;
    const LpElementValue *a11y = lp_element_props_a11y(mn->element);
    return (a11y && a11y->kind == LP_ELEMENT_VECTOR) ? a11y : NULL;
}

static bool lpw_a11y_node_is_hidden(const LpMirrorNode *mn) {
    const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
    bool hidden = false;
    if (a11y && lpw_a11y_opt_bool(a11y, 11, &hidden) && hidden) return true;
    uint32_t role_tag = 0;
    if (a11y && lpw_a11y_opt_tag(a11y, 1, &role_tag) && (role_tag == 56u || role_tag == 58u)) return true;
    return false;
}

static bool lpw_a11y_node_is_disabled(const LpLayoutNode *n, const LpMirrorNode *mn) {
    if (n && !n->enabled) return true;
    if (mn && !mn->enabled) return true;
    const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
    bool dis = false;
    if (a11y && lpw_a11y_opt_bool(a11y, 10, &dis) && dis) return true;
    return false;
}

static uint32_t lpw_a11y_heading_level(const LpMirrorNode *mn) {
    const LpElementValue *content = lp_element_value_at(mn->element, 0);
    uint32_t kind, tag;
    if (lp_element_value_tag(lp_element_value_at(content, 0), &kind) && kind == LP_CONTENT_TEXT &&
        lp_element_value_tag(lp_element_value_at(content, 1), &tag)) {
        // Canonical TextTag ordinals: span, h1, h2, h3, p, h4, h5, h6.
        if (tag >= 1 && tag <= 3) return tag;
        if (tag >= 5 && tag <= 7) return tag - 1;
    }
    if (mn->style && mn->style->tag_kind >= LP_TAG_KIND_H1 && mn->style->tag_kind <= LP_TAG_KIND_H3)
        return mn->style->tag_kind - LP_TAG_KIND_H1 + 1;
    return 0;
}

static const char *lpw_a11y_test_id(const LpMirrorNode *mn) {
    if (!mn) return NULL;
    const char *tid = mn->element ? lp_element_attr(mn->element, "data-testid") : NULL;
    if ((!tid || !*tid) && mn->style) tid = lp_node_style_attr(mn->style, "testid");
    return (tid && *tid) ? tid : NULL;
}

static bool lpw_a11y_node_is_accessible(const LpLayoutNode *n, const LpMirrorNode *mn) {
    if (!n || n->id < 0 || n->is_pseudo || !n->laid_out) return false;
    if (lp_layout_used_display(n) == LP_DISP_NONE || !lp_layout_used_visible(n)) return false;
    if (n->width < 1.0f || n->height < 1.0f) return false;
    if (!mn) return false;
    if (lpw_a11y_node_is_hidden(mn)) return false;
    if (lpw_a11y_test_id(mn)) return true;
    if (n->kind == LP_LN_BUTTON || n->kind == LP_LN_INPUT) return true;
    if (n->scroll_x || n->scroll_y) return true;
    const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
    if (a11y) {
        uint32_t role_tag = 0;
        const char *s = NULL;
        int64_t ti = -1;
        if (lpw_a11y_opt_tag(a11y, 1, &role_tag)) return true;
        if (lpw_a11y_opt_str(a11y, 3, &s, NULL)) return true;
        if (lpw_a11y_opt_int(a11y, 2, &ti) && ti >= 0) return true;
    }
    if (mn->element) {
        LpElementContentKind ck = LP_CONTENT_CONTAINER;
        if (lp_element_props_kind(mn->element, &ck)) {
            if (lpw_a11y_heading_level(mn) || ck == LP_CONTENT_LINK || ck == LP_CONTENT_IMAGE ||
                ck == LP_CONTENT_BUTTON || ck == LP_CONTENT_INPUT) return true;
        }
        if (lp_element_props_subscribed(mn->element, LP_EVENT_CLICK)) return true;
    }
    return false;
}

static bool lpw_node_is_focusable(const LpLayoutNode *n, const LpMirrorNode *mn) {
    if (!n || n->id < 0 || n->is_pseudo || !n->laid_out) return false;
    if (lp_layout_used_display(n) == LP_DISP_NONE || !lp_layout_used_visible(n)) return false;
    if (n->width < 1.0f || n->height < 1.0f) return false;
    if (!mn || lpw_a11y_node_is_hidden(mn) || lpw_a11y_node_is_disabled(n, mn)) return false;

    const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
    if (a11y) {
        int64_t ti = 0;
        if (lpw_a11y_opt_int(a11y, 2, &ti)) {
            return ti >= 0;
        }
    }
    if (n->kind == LP_LN_INPUT || n->kind == LP_LN_BUTTON) return true;
    if (mn->element) {
        LpElementContentKind ck = LP_CONTENT_CONTAINER;
        if (lp_element_props_kind(mn->element, &ck) && ck == LP_CONTENT_LINK) return true;
        if (lp_element_props_subscribed(mn->element, LP_EVENT_CLICK) ||
            lp_element_props_subscribed(mn->element, LP_EVENT_FOCUS) ||
            lp_element_props_subscribed(mn->element, LP_EVENT_KEY_DOWN)) return true;
    }
    if (a11y) {
        uint32_t role_tag = 0;
        if (lpw_a11y_opt_tag(a11y, 1, &role_tag)) {
            switch (role_tag) {
                case 10u: case 11u: case 12u: case 15u: case 19u: case 20u: case 21u:
                case 22u: case 24u: case 27u: case 29u: case 30u: case 32u: case 33u:
                case 36u: case 41u:
                    return true;
                default: break;
            }
        }
    }
    return false;
}

static void lpw_a11y_append_descendant_text(const LpViewMirror *m, const LpMirrorNode *mn,
                                            char *out, size_t out_cap, size_t *pos, int depth) {
    if (!m || !mn || !out || !pos || *pos + 1 >= out_cap || depth > 8) return;
    if (lpw_a11y_node_is_hidden(mn)) return;
    for (size_t i = 0; i < mn->child_count && *pos + 1 < out_cap; i++) {
        const LpMirrorNode *ch = lp_mirror_get((LpViewMirror *)m, mn->children[i]);
        if (!ch || lpw_a11y_node_is_hidden(ch)) continue;
        if (ch->kind == LP_NODE_TEXT && ch->value && *ch->value) {
            if (*pos > 0 && out[*pos - 1] != ' ' && *pos + 1 < out_cap) {
                out[(*pos)++] = ' ';
            }
            size_t avail = out_cap - 1 - *pos;
            size_t len = strlen(ch->value);
            if (len > avail) len = avail;
            memcpy(out + *pos, ch->value, len);
            *pos += len;
            out[*pos] = '\0';
        } else if (ch->child_count > 0) {
            lpw_a11y_append_descendant_text(m, ch, out, out_cap, pos, depth + 1);
        }
    }
}

/* Compute accessible name into caller buffer (fallback chain: ariaLabel -> ariaLabelledBy ->
 * mirror label -> display_text -> descendant text -> placeholder). */
static void lpw_a11y_compute_name(HostApp *app, const LpLayoutNode *n, const LpMirrorNode *mn,
                                  char *out, size_t out_cap) {
    if (!out || out_cap == 0) return;
    out[0] = '\0';
    const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
    const char *s = NULL;
    size_t slen = 0;
    if (a11y && lpw_a11y_opt_str(a11y, 3, &s, &slen)) {
        size_t cpy = slen < out_cap - 1 ? slen : out_cap - 1;
        memcpy(out, s, cpy);
        out[cpy] = '\0';
        return;
    }
    if (a11y && lpw_a11y_opt_str(a11y, 4, &s, &slen) && app->frame) {
        /* ariaLabelledBy: resolve matching a11y.id or HTML id in mirror */
        const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
        if (m) {
            for (size_t i = 0; i < m->bucket_cap; i++) {
                const LpMirrorNode *cand = m->buckets[i];
                if (!cand) continue;
                const LpElementValue *ca = lpw_a11y_for_mirror(cand);
                const char *cid = NULL;
                size_t clen = 0;
                bool matched = (ca && lpw_a11y_opt_str(ca, 0, &cid, &clen) && clen == slen && memcmp(cid, s, slen) == 0);
                if (!matched && cand->element) {
                    const char *hid = lp_element_attr(cand->element, "id");
                    if (hid && strlen(hid) == slen && memcmp(hid, s, slen) == 0) matched = true;
                }
                if (matched) {
                    if (cand->label && *cand->label) {
                        snprintf(out, out_cap, "%s", cand->label);
                        return;
                    }
                    if (cand->value && *cand->value && !lpw_input_is_password(cand)) {
                        snprintf(out, out_cap, "%s", cand->value);
                        return;
                    }
                    size_t pos = 0;
                    lpw_a11y_append_descendant_text(m, cand, out, out_cap, &pos, 0);
                    if (out[0]) return;
                }
            }
        }
    }
    if (mn && mn->label && *mn->label) {
        snprintf(out, out_cap, "%s", mn->label);
        return;
    }
    if (n && n->display_text && *n->display_text && (!mn || !lpw_input_is_password(mn))) {
        snprintf(out, out_cap, "%s", n->display_text);
        return;
    }
    if (n && n->kind == LP_LN_INPUT) {
        const char *ph = lp_layout_placeholder_text(n);
        if (ph && *ph) {
            snprintf(out, out_cap, "%s", ph);
            return;
        }
        snprintf(out, out_cap, (mn && lpw_input_is_password(mn)) ? "Password input" : "Text input");
        return;
    }
    /* Bounded recursive descendant text (handles nested spans/labels inside buttons or landmarks) */
    if (mn && app->frame) {
        const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
        size_t pos = 0;
        lpw_a11y_append_descendant_text(m, mn, out, out_cap, &pos, 0);
    }
}

static void lpw_a11y_compute_description(HostApp *app, const LpMirrorNode *mn, char *out, size_t out_cap) {
    if (!out || out_cap == 0) return;
    out[0] = '\0';
    const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
    const char *s = NULL;
    size_t slen = 0;
    if (!a11y || !lpw_a11y_opt_str(a11y, 5, &s, &slen) || !app->frame) return;
    const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
    if (!m) return;
    for (size_t i = 0; i < m->bucket_cap; i++) {
        const LpMirrorNode *cand = m->buckets[i];
        if (!cand) continue;
        const LpElementValue *ca = lpw_a11y_for_mirror(cand);
        const char *cid = NULL;
        size_t clen = 0;
        if (ca && lpw_a11y_opt_str(ca, 0, &cid, &clen) && clen == slen && memcmp(cid, s, slen) == 0) {
            if (cand->value && *cand->value && !lpw_input_is_password(cand)) { snprintf(out, out_cap, "%s", cand->value); return; }
            if (cand->label && *cand->label) { snprintf(out, out_cap, "%s", cand->label); return; }
        }
    }
}

/* ---- Dynamic UI Automation COM Interfaces & DLL Loader (zero extra .lib links) --------------- */

static const GUID LPW_IID_IUnknown                      = {0x00000000,0x0000,0x0000,{0xC0,0x00,0x00,0x00,0x00,0x00,0x00,0x46}};
static const GUID LPW_IID_IRawElementProviderSimple     = {0xD6DD68D1,0x86FD,0x4332,{0x86,0x66,0x9A,0xBE,0xDE,0xA2,0xD2,0x4C}};
static const GUID LPW_IID_IRawElementProviderFragment   = {0xF7063DA8,0x8359,0x439C,{0x92,0x97,0xBB,0xC5,0x29,0x9A,0x7D,0x87}};
static const GUID LPW_IID_IRawElementProviderFragmentRoot = {0x620CE2A5,0xAB8F,0x40A9,{0x86,0xCB,0xDE,0x3C,0x75,0x59,0x9B,0x58}};
static const GUID LPW_IID_IInvokeProvider               = {0x54FCB24B,0xE18E,0x47A2,{0xB4,0xD3,0xEC,0xCB,0xE7,0x75,0x99,0xA2}};
static const GUID LPW_IID_IValueProvider                = {0xC7935180,0x6FB3,0x4201,{0xB1,0x74,0x7D,0xF7,0x3A,0xDB,0xF6,0x4A}};
static const GUID LPW_IID_IToggleProvider               = {0x56D00BD0,0xC4F4,0x433C,{0xA8,0x36,0x1A,0x52,0xA5,0x7E,0x08,0x92}};
static const GUID LPW_IID_IScrollProvider               = {0xB38B8077,0x1FC3,0x42A5,{0x8C,0xAE,0xD4,0x0C,0x22,0x15,0x05,0x5A}};

typedef int      LPW_ProviderOptions;
typedef int      LPW_PROPERTYID;
typedef int      LPW_PATTERNID;
typedef int      LPW_EVENTID;
typedef wchar_t *LPW_BSTR;
typedef void     LPW_SAFEARRAY;

/* Exact x64 Windows VARIANT layout (24 bytes) without pulling oleauto.h / oleaut32.lib */
struct LPW_VARIANT_MIN {
    WORD vt;
    WORD r1;
    WORD r2;
    WORD r3;
    union {
        LONG     lVal;
        SHORT    boolVal;
        LPW_BSTR bstrVal;
        void    *ptr;
    };
    void *pad2;
};

struct LPW_UiaRect {
    double left;
    double top;
    double width;
    double height;
};

typedef enum {
    LPW_NavigateDirection_Parent          = 0,
    LPW_NavigateDirection_NextSibling     = 1,
    LPW_NavigateDirection_PreviousSibling = 2,
    LPW_NavigateDirection_FirstChild      = 3,
    LPW_NavigateDirection_LastChild       = 4
} LPW_NavigateDirection;

typedef enum {
    LPW_ToggleState_Off           = 0,
    LPW_ToggleState_On            = 1,
    LPW_ToggleState_Indeterminate = 2
} LPW_ToggleState;

typedef enum {
    LPW_ScrollAmount_LargeDecrement = 0,
    LPW_ScrollAmount_SmallDecrement = 1,
    LPW_ScrollAmount_NoAmount       = 2,
    LPW_ScrollAmount_LargeIncrement = 3,
    LPW_ScrollAmount_SmallIncrement = 4
} LPW_ScrollAmount;

#define LPW_ProviderOptions_ServerSideProvider 0x00000002
#define LPW_UiaRootObjectId                    (-25)
#define LPW_UiaAppendRuntimeId                 3
#define LPW_UIA_ScrollNoScroll                 (-1.0)
#define LPW_UIA_E_ELEMENTNOTENABLED            ((HRESULT)0x80040200L)

/* UIA Pattern IDs */
#define LPW_UIA_InvokePatternId                10000
#define LPW_UIA_ValuePatternId                 10002
#define LPW_UIA_ScrollPatternId                10004
#define LPW_UIA_TogglePatternId                10015

/* UIA Property IDs */
#define LPW_UIA_ControlTypePropertyId          30003
#define LPW_UIA_NamePropertyId                 30005
#define LPW_UIA_HasKeyboardFocusPropertyId     30008
#define LPW_UIA_IsKeyboardFocusablePropertyId  30009
#define LPW_UIA_IsEnabledPropertyId            30010
#define LPW_UIA_AutomationIdPropertyId         30011
#define LPW_UIA_HelpTextPropertyId             30013
#define LPW_UIA_IsControlElementPropertyId     30016
#define LPW_UIA_IsContentElementPropertyId     30017
#define LPW_UIA_IsPasswordPropertyId           30019
#define LPW_UIA_IsRequiredForFormPropertyId    30025
#define LPW_UIA_ValueValuePropertyId           30045
#define LPW_UIA_ValueIsReadOnlyPropertyId      30046
#define LPW_UIA_LiveSettingPropertyId          30135
#define LPW_UIA_LandmarkTypePropertyId         30157
#define LPW_UIA_HeadingLevelPropertyId         30173
#define LPW_UIA_IsDialogPropertyId             30174

/* UIA Event IDs */
#define LPW_UIA_AutomationFocusChangedEventId  20005
#define LPW_UIA_StructureChangedEventId        20002
#define LPW_UIA_LiveRegionChangedEventId       20024

/* UIA ControlType IDs */
#define LPW_UIA_ButtonControlTypeId            50000
#define LPW_UIA_CheckBoxControlTypeId          50002
#define LPW_UIA_ComboBoxControlTypeId          50003
#define LPW_UIA_EditControlTypeId              50004
#define LPW_UIA_HyperlinkControlTypeId         50005
#define LPW_UIA_ImageControlTypeId             50006
#define LPW_UIA_ListItemControlTypeId          50007
#define LPW_UIA_ListControlTypeId              50008
#define LPW_UIA_MenuControlTypeId              50009
#define LPW_UIA_MenuBarControlTypeId           50010
#define LPW_UIA_MenuItemControlTypeId          50011
#define LPW_UIA_ProgressBarControlTypeId       50012
#define LPW_UIA_RadioButtonControlTypeId       50013
#define LPW_UIA_ScrollBarControlTypeId         50014
#define LPW_UIA_SliderControlTypeId            50015
#define LPW_UIA_SpinnerControlTypeId           50016
#define LPW_UIA_StatusBarControlTypeId         50017
#define LPW_UIA_TabControlTypeId               50018
#define LPW_UIA_TabItemControlTypeId           50019
#define LPW_UIA_TextControlTypeId              50020
#define LPW_UIA_ToolBarControlTypeId           50021
#define LPW_UIA_ToolTipControlTypeId           50022
#define LPW_UIA_TreeControlTypeId              50023
#define LPW_UIA_TreeItemControlTypeId          50024
#define LPW_UIA_GroupControlTypeId             50026
#define LPW_UIA_DataGridControlTypeId          50028
#define LPW_UIA_DataItemControlTypeId          50029
#define LPW_UIA_DocumentControlTypeId          50030
#define LPW_UIA_WindowControlTypeId            50032
#define LPW_UIA_PaneControlTypeId              50033
#define LPW_UIA_HeaderControlTypeId            50034
#define LPW_UIA_HeaderItemControlTypeId        50035
#define LPW_UIA_TableControlTypeId             50036
#define LPW_UIA_SeparatorControlTypeId         50038

/* UIA LandmarkType IDs */
#define LPW_UIA_FormLandmarkTypeId             80001
#define LPW_UIA_MainLandmarkTypeId             80002
#define LPW_UIA_NavigationLandmarkTypeId       80003
#define LPW_UIA_SearchLandmarkTypeId           80004
#define LPW_UIA_CustomLandmarkTypeId           80000

/* UIA HeadingLevel IDs */
#define LPW_HeadingLevel_None                  80050
#define LPW_HeadingLevel1                      80051

#define LPW_VT_EMPTY 0
#define LPW_VT_I4    3
#define LPW_VT_BSTR  8
#define LPW_VT_BOOL  11

struct LpwIRawElementProviderSimple : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE get_ProviderOptions(LPW_ProviderOptions *pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetPatternProvider(LPW_PATTERNID patternId, IUnknown **pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetPropertyValue(LPW_PROPERTYID propertyId, LPW_VARIANT_MIN *pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_HostRawElementProvider(LpwIRawElementProviderSimple **pRetVal) = 0;
};

struct LpwIRawElementProviderFragmentRoot;

struct LpwIRawElementProviderFragment : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE Navigate(LPW_NavigateDirection direction, LpwIRawElementProviderFragment **pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetRuntimeId(LPW_SAFEARRAY **pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_BoundingRectangle(LPW_UiaRect *pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetEmbeddedFragmentRoots(LPW_SAFEARRAY **pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE SetFocus(void) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_FragmentRoot(LpwIRawElementProviderFragmentRoot **pRetVal) = 0;
};

struct LpwIRawElementProviderFragmentRoot : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE ElementProviderFromPoint(double x, double y, LpwIRawElementProviderFragment **pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetFocus(LpwIRawElementProviderFragment **pRetVal) = 0;
};

struct LpwIInvokeProvider : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE Invoke(void) = 0;
};

struct LpwIValueProvider : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE SetValue(LPCWSTR val) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Value(LPW_BSTR *pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsReadOnly(BOOL *pRetVal) = 0;
};

struct LpwIToggleProvider : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE Toggle(void) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ToggleState(LPW_ToggleState *pRetVal) = 0;
};

struct LpwIScrollProvider : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE Scroll(LPW_ScrollAmount horizontalAmount, LPW_ScrollAmount verticalAmount) = 0;
    virtual HRESULT STDMETHODCALLTYPE SetScrollPercent(double horizontalPercent, double verticalPercent) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_HorizontalScrollPercent(double *pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_VerticalScrollPercent(double *pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_HorizontalViewSize(double *pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_VerticalViewSize(double *pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_HorizontallyScrollable(BOOL *pRetVal) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_VerticallyScrollable(BOOL *pRetVal) = 0;
};

typedef LRESULT        (WINAPI *PFN_UiaReturnRawElementProvider)(HWND, WPARAM, LPARAM, LpwIRawElementProviderSimple *);
typedef HRESULT        (WINAPI *PFN_UiaHostProviderFromHwnd)(HWND, LpwIRawElementProviderSimple **);
typedef HRESULT        (WINAPI *PFN_UiaRaiseAutomationEvent)(LpwIRawElementProviderSimple *, LPW_EVENTID);
typedef LPW_BSTR       (WINAPI *PFN_SysAllocString)(const wchar_t *);
typedef LPW_SAFEARRAY *(WINAPI *PFN_SafeArrayCreateVector)(WORD, LONG, ULONG);
typedef HRESULT        (WINAPI *PFN_SafeArrayPutElement)(LPW_SAFEARRAY *, LONG *, void *);

struct LpwUiaApi {
    bool initialized;
    PFN_UiaReturnRawElementProvider return_provider;
    PFN_UiaHostProviderFromHwnd     host_from_hwnd;
    PFN_UiaRaiseAutomationEvent     raise_event;
    PFN_SysAllocString              sys_alloc_string;
    PFN_SafeArrayCreateVector       safe_array_create_vector;
    PFN_SafeArrayPutElement         safe_array_put_element;
};
static LpwUiaApi g_lpw_uia = {};

static void lpw_uia_load(void) {
    if (g_lpw_uia.initialized) return;
    g_lpw_uia.initialized = true;
    HMODULE uia = LoadLibraryW(L"uiautomationcore.dll");
    HMODULE ole = LoadLibraryW(L"oleaut32.dll");
    if (uia) {
        g_lpw_uia.return_provider = (PFN_UiaReturnRawElementProvider)(void *)GetProcAddress(uia, "UiaReturnRawElementProvider");
        g_lpw_uia.host_from_hwnd  = (PFN_UiaHostProviderFromHwnd)(void *)GetProcAddress(uia, "UiaHostProviderFromHwnd");
        g_lpw_uia.raise_event     = (PFN_UiaRaiseAutomationEvent)(void *)GetProcAddress(uia, "UiaRaiseAutomationEvent");
    }
    if (ole) {
        g_lpw_uia.sys_alloc_string         = (PFN_SysAllocString)(void *)GetProcAddress(ole, "SysAllocString");
        g_lpw_uia.safe_array_create_vector = (PFN_SafeArrayCreateVector)(void *)GetProcAddress(ole, "SafeArrayCreateVector");
        g_lpw_uia.safe_array_put_element   = (PFN_SafeArrayPutElement)(void *)GetProcAddress(ole, "SafeArrayPutElement");
    }
}

static LPW_SAFEARRAY *lpw_uia_make_runtime_id(int id_part) {
    if (!g_lpw_uia.safe_array_create_vector || !g_lpw_uia.safe_array_put_element) return NULL;
    LPW_SAFEARRAY *sa = g_lpw_uia.safe_array_create_vector(LPW_VT_I4, 0, 2);
    if (!sa) return NULL;
    LONG i0 = 0, i1 = 1;
    int v0 = LPW_UiaAppendRuntimeId;
    int v1 = id_part;
    g_lpw_uia.safe_array_put_element(sa, &i0, &v0);
    g_lpw_uia.safe_array_put_element(sa, &i1, &v1);
    return sa;
}

/* Map canonical Core.AriaRole ordinal (0..66) + node kind to UIA ControlTypeId */
static LONG lpw_uia_control_type_for(const LpLayoutNode *n, const LpMirrorNode *mn, LONG *out_landmark) {
    if (out_landmark) *out_landmark = 0;
    const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
    uint32_t role = 0;
    if (a11y && lpw_a11y_opt_tag(a11y, 1, &role)) {
        switch (role) {
            case 0u: /* banner */        if (out_landmark) *out_landmark = LPW_UIA_CustomLandmarkTypeId; return LPW_UIA_GroupControlTypeId;
            case 1u: /* complementary */ if (out_landmark) *out_landmark = LPW_UIA_CustomLandmarkTypeId; return LPW_UIA_GroupControlTypeId;
            case 2u: /* contentinfo */   if (out_landmark) *out_landmark = LPW_UIA_CustomLandmarkTypeId; return LPW_UIA_GroupControlTypeId;
            case 3u: /* form */          if (out_landmark) *out_landmark = LPW_UIA_FormLandmarkTypeId; return LPW_UIA_GroupControlTypeId;
            case 4u: /* main */          if (out_landmark) *out_landmark = LPW_UIA_MainLandmarkTypeId; return LPW_UIA_GroupControlTypeId;
            case 5u: /* navigation */    if (out_landmark) *out_landmark = LPW_UIA_NavigationLandmarkTypeId; return LPW_UIA_GroupControlTypeId;
            case 6u: /* region */        if (out_landmark) *out_landmark = LPW_UIA_CustomLandmarkTypeId; return LPW_UIA_GroupControlTypeId;
            case 7u: /* search */        if (out_landmark) *out_landmark = LPW_UIA_SearchLandmarkTypeId; return LPW_UIA_GroupControlTypeId;
            case 8u: /* alert */         return LPW_UIA_TextControlTypeId;
            case 9u: /* alertdialog */   return LPW_UIA_PaneControlTypeId;
            case 10u: /* button */       return LPW_UIA_ButtonControlTypeId;
            case 11u: /* checkbox */     return LPW_UIA_CheckBoxControlTypeId;
            case 12u: /* combobox */     return LPW_UIA_ComboBoxControlTypeId;
            case 13u: /* dialog */       return LPW_UIA_PaneControlTypeId;
            case 14u: /* gridcell */     return LPW_UIA_DataItemControlTypeId;
            case 15u: /* link */         return LPW_UIA_HyperlinkControlTypeId;
            case 16u: /* listbox */      return LPW_UIA_ListControlTypeId;
            case 17u: /* menu */         return LPW_UIA_MenuControlTypeId;
            case 18u: /* menubar */      return LPW_UIA_MenuBarControlTypeId;
            case 19u: /* menuitem */
            case 20u: /* menuitemcheckbox */
            case 21u: /* menuitemradio */ return LPW_UIA_MenuItemControlTypeId;
            case 22u: /* option */       return LPW_UIA_ListItemControlTypeId;
            case 23u: /* progressbar */  return LPW_UIA_ProgressBarControlTypeId;
            case 24u: /* radio */        return LPW_UIA_RadioButtonControlTypeId;
            case 25u: /* radiogroup */   return LPW_UIA_GroupControlTypeId;
            case 26u: /* scrollbar */    return LPW_UIA_ScrollBarControlTypeId;
            case 27u: /* searchbox */    return LPW_UIA_EditControlTypeId;
            case 28u: /* separator */    return LPW_UIA_SeparatorControlTypeId;
            case 29u: /* slider */       return LPW_UIA_SliderControlTypeId;
            case 30u: /* spinbutton */   return LPW_UIA_SpinnerControlTypeId;
            case 31u: /* status */       return LPW_UIA_StatusBarControlTypeId;
            case 32u: /* switch */       return LPW_UIA_CheckBoxControlTypeId;
            case 33u: /* tab */          return LPW_UIA_TabItemControlTypeId;
            case 34u: /* tablist */      return LPW_UIA_TabControlTypeId;
            case 35u: /* tabpanel */     return LPW_UIA_PaneControlTypeId;
            case 36u: /* textbox */      return LPW_UIA_EditControlTypeId;
            case 37u: /* timer */        return LPW_UIA_TextControlTypeId;
            case 38u: /* tooltip */      return LPW_UIA_ToolTipControlTypeId;
            case 39u: /* tree */
            case 40u: /* treegrid */     return LPW_UIA_TreeControlTypeId;
            case 41u: /* treeitem */     return LPW_UIA_TreeItemControlTypeId;
            case 42u: /* article */      return LPW_UIA_DocumentControlTypeId;
            case 43u: /* cell */         return LPW_UIA_DataItemControlTypeId;
            case 44u: /* columnheader */ return LPW_UIA_HeaderItemControlTypeId;
            case 45u: /* definition */   return LPW_UIA_TextControlTypeId;
            case 46u: /* directory */    return LPW_UIA_ListControlTypeId;
            case 47u: /* document */     return LPW_UIA_DocumentControlTypeId;
            case 48u: /* feed */         return LPW_UIA_GroupControlTypeId;
            case 49u: /* figure */       return LPW_UIA_GroupControlTypeId;
            case 50u: /* group */        return LPW_UIA_GroupControlTypeId;
            case 51u: /* heading */      return LPW_UIA_TextControlTypeId;
            case 52u: /* img */          return LPW_UIA_ImageControlTypeId;
            case 53u: /* list */         return LPW_UIA_ListControlTypeId;
            case 54u: /* listitem */     return LPW_UIA_ListItemControlTypeId;
            case 55u: /* math */         return LPW_UIA_TextControlTypeId;
            case 57u: /* note */         return LPW_UIA_TextControlTypeId;
            case 59u: /* row */          return LPW_UIA_DataItemControlTypeId;
            case 60u: /* rowgroup */     return LPW_UIA_GroupControlTypeId;
            case 61u: /* rowheader */    return LPW_UIA_HeaderItemControlTypeId;
            case 62u: /* table */        return LPW_UIA_TableControlTypeId;
            case 63u: /* term */         return LPW_UIA_TextControlTypeId;
            case 64u: /* toolbar */      return LPW_UIA_ToolBarControlTypeId;
            case 65u: /* log */          return LPW_UIA_GroupControlTypeId;
            case 66u: /* marquee */      return LPW_UIA_TextControlTypeId;
            default: break;
        }
    }
    if (n) {
        if (n->kind == LP_LN_INPUT) return LPW_UIA_EditControlTypeId;
        if (n->kind == LP_LN_BUTTON) return LPW_UIA_ButtonControlTypeId;
    }
    if (mn && mn->element) {
        LpElementContentKind ck = LP_CONTENT_CONTAINER;
        if (lp_element_props_kind(mn->element, &ck)) {
            if (ck == LP_CONTENT_LINK) return LPW_UIA_HyperlinkControlTypeId;
            if (ck == LP_CONTENT_IMAGE) return LPW_UIA_ImageControlTypeId;
            if (ck == LP_CONTENT_TEXT || lpw_a11y_heading_level(mn)) return LPW_UIA_TextControlTypeId;
        }
    }
    return LPW_UIA_GroupControlTypeId;
}

static bool lpw_uia_node_supports_toggle(const LpMirrorNode *mn) {
    const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
    if (!a11y) return false;
    uint32_t v = 0;
    if (lpw_a11y_opt_tag(a11y, 8, &v) || lpw_a11y_opt_tag(a11y, 9, &v)) return true;
    uint32_t role = 0;
    if (lpw_a11y_opt_tag(a11y, 1, &role) && (role == 11u || role == 32u || role == 20u)) return true;
    return false;
}

static bool lpw_uia_node_supports_invoke(const LpLayoutNode *n, const LpMirrorNode *mn) {
    if (n && n->kind == LP_LN_BUTTON) return true;
    if (mn && mn->element && lp_element_props_subscribed(mn->element, LP_EVENT_CLICK)) return true;
    if (lpw_mirror_is_link(mn)) {
        const char *href = lp_element_attr(mn->element, "href");
        if (lpw_href_is_safe_external(href)) return true;
    }
    return false;
}

/* Collect flat accessible node IDs in document order */
static size_t lpw_uia_collect_accessible_ids(HostApp *app, int64_t *out, size_t cap) {
    if (!app || !app->frame || !out || cap == 0) return 0;
    const LpStyledDocument *doc = host_doc(app);
    const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
    if (!doc || !m) return 0;
    size_t count = 0;
    for (size_t i = 0; i < doc->node_count && count < cap; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (!n || n->id < 0) continue;
        const LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, (uint32_t)n->id);
        if (lpw_a11y_node_is_accessible(n, mn)) {
            out[count++] = n->id;
        }
    }
    return count;
}

static bool lpw_set_focus_node(HostApp *app, int64_t next_focus, bool keyboard_focus);

class LpwUiaRootProvider;

class LpwUiaChildProvider final
    : public LpwIRawElementProviderSimple
    , public LpwIRawElementProviderFragment
    , public LpwIInvokeProvider
    , public LpwIValueProvider
    , public LpwIToggleProvider
    , public LpwIScrollProvider {
public:
    LpwUiaRootProvider *root;
    int64_t             node_id;
    volatile LONG       refs;

    LpwUiaChildProvider(LpwUiaRootProvider *r, int64_t nid);
    ~LpwUiaChildProvider();

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **ppv) override;
    ULONG   STDMETHODCALLTYPE AddRef() override { return (ULONG)InterlockedIncrement(&refs); }
    ULONG   STDMETHODCALLTYPE Release() override {
        LONG r = InterlockedDecrement(&refs);
        if (r == 0) {
            this->~LpwUiaChildProvider();
            free(this);
            return 0;
        }
        return (ULONG)r;
    }

    /* IRawElementProviderSimple */
    HRESULT STDMETHODCALLTYPE get_ProviderOptions(LPW_ProviderOptions *pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = LPW_ProviderOptions_ServerSideProvider;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetPatternProvider(LPW_PATTERNID patternId, IUnknown **pRetVal) override;
    HRESULT STDMETHODCALLTYPE GetPropertyValue(LPW_PROPERTYID prop, LPW_VARIANT_MIN *out) override;
    HRESULT STDMETHODCALLTYPE get_HostRawElementProvider(LpwIRawElementProviderSimple **pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = NULL;
        return S_OK;
    }

    /* IRawElementProviderFragment */
    HRESULT STDMETHODCALLTYPE Navigate(LPW_NavigateDirection direction, LpwIRawElementProviderFragment **pRetVal) override;
    HRESULT STDMETHODCALLTYPE GetRuntimeId(LPW_SAFEARRAY **pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = lpw_uia_make_runtime_id((int)(node_id & 0x7FFFFFFF));
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE get_BoundingRectangle(LPW_UiaRect *pRetVal) override;
    HRESULT STDMETHODCALLTYPE GetEmbeddedFragmentRoots(LPW_SAFEARRAY **pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = NULL;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE SetFocus(void) override;
    HRESULT STDMETHODCALLTYPE get_FragmentRoot(LpwIRawElementProviderFragmentRoot **pRetVal) override;

    /* IInvokeProvider */
    HRESULT STDMETHODCALLTYPE Invoke(void) override;

    /* IValueProvider */
    HRESULT STDMETHODCALLTYPE SetValue(LPCWSTR val) override;
    HRESULT STDMETHODCALLTYPE get_Value(LPW_BSTR *pRetVal) override;
    HRESULT STDMETHODCALLTYPE get_IsReadOnly(BOOL *pRetVal) override;

    /* IToggleProvider */
    HRESULT STDMETHODCALLTYPE Toggle(void) override;
    HRESULT STDMETHODCALLTYPE get_ToggleState(LPW_ToggleState *pRetVal) override;

    /* IScrollProvider */
    HRESULT STDMETHODCALLTYPE Scroll(LPW_ScrollAmount horizontalAmount, LPW_ScrollAmount verticalAmount) override;
    HRESULT STDMETHODCALLTYPE SetScrollPercent(double horizontalPercent, double verticalPercent) override;
    HRESULT STDMETHODCALLTYPE get_HorizontalScrollPercent(double *pRetVal) override;
    HRESULT STDMETHODCALLTYPE get_VerticalScrollPercent(double *pRetVal) override;
    HRESULT STDMETHODCALLTYPE get_HorizontalViewSize(double *pRetVal) override;
    HRESULT STDMETHODCALLTYPE get_VerticalViewSize(double *pRetVal) override;
    HRESULT STDMETHODCALLTYPE get_HorizontallyScrollable(BOOL *pRetVal) override;
    HRESULT STDMETHODCALLTYPE get_VerticallyScrollable(BOOL *pRetVal) override;
};

class LpwUiaRootProvider final
    : public LpwIRawElementProviderSimple
    , public LpwIRawElementProviderFragment
    , public LpwIRawElementProviderFragmentRoot {
public:
    HostApp      *app;
    volatile LONG refs;

    explicit LpwUiaRootProvider(HostApp *a) : app(a), refs(1) {}
    void detach() { app = NULL; }

    LpwUiaChildProvider *create_child(int64_t nid) {
        void *mem = malloc(sizeof(LpwUiaChildProvider));
        if (!mem) return NULL;
        return new (mem) LpwUiaChildProvider(this, nid);
    }

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **ppv) override {
        if (!ppv) return E_POINTER;
        if (IsEqualGUID(riid, LPW_IID_IUnknown) || IsEqualGUID(riid, LPW_IID_IRawElementProviderSimple)) {
            *ppv = static_cast<LpwIRawElementProviderSimple *>(this);
            AddRef();
            return S_OK;
        }
        if (IsEqualGUID(riid, LPW_IID_IRawElementProviderFragment)) {
            *ppv = static_cast<LpwIRawElementProviderFragment *>(this);
            AddRef();
            return S_OK;
        }
        if (IsEqualGUID(riid, LPW_IID_IRawElementProviderFragmentRoot)) {
            *ppv = static_cast<LpwIRawElementProviderFragmentRoot *>(this);
            AddRef();
            return S_OK;
        }
        *ppv = NULL;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return (ULONG)InterlockedIncrement(&refs); }
    ULONG STDMETHODCALLTYPE Release() override {
        LONG r = InterlockedDecrement(&refs);
        if (r == 0) { free(this); return 0; }
        return (ULONG)r;
    }

    /* IRawElementProviderSimple */
    HRESULT STDMETHODCALLTYPE get_ProviderOptions(LPW_ProviderOptions *pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = LPW_ProviderOptions_ServerSideProvider;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetPatternProvider(LPW_PATTERNID, IUnknown **pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = NULL;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetPropertyValue(LPW_PROPERTYID prop, LPW_VARIANT_MIN *out) override {
        if (!out) return E_POINTER;
        memset(out, 0, sizeof(*out));
        out->vt = LPW_VT_EMPTY;
        if (!app || app->terminal) return S_OK;
        if (prop == LPW_UIA_ControlTypePropertyId) {
            out->vt = LPW_VT_I4;
            out->lVal = LPW_UIA_DocumentControlTypeId;
            return S_OK;
        }
        if (prop == LPW_UIA_IsEnabledPropertyId ||
            prop == LPW_UIA_IsControlElementPropertyId ||
            prop == LPW_UIA_IsContentElementPropertyId ||
            prop == LPW_UIA_IsKeyboardFocusablePropertyId) {
            out->vt = LPW_VT_BOOL;
            out->boolVal = -1;
            return S_OK;
        }
        if (prop == LPW_UIA_HasKeyboardFocusPropertyId) {
            out->vt = LPW_VT_BOOL;
            out->boolVal = (app->hwnd && ::GetFocus() == app->hwnd && app->inter.focus_id < 0) ? -1 : 0;
            return S_OK;
        }
        if (prop == LPW_UIA_NamePropertyId && g_lpw_uia.sys_alloc_string) {
            const char *title = (app->cfg.title && *app->cfg.title) ? app->cfg.title : "Lakeport";
            wchar_t *w = lpw_utf8_to_wide(title);
            if (w) {
                out->vt = LPW_VT_BSTR;
                out->bstrVal = g_lpw_uia.sys_alloc_string(w);
                free(w);
            }
            return S_OK;
        }
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE get_HostRawElementProvider(LpwIRawElementProviderSimple **pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = NULL;
        if (!app || !app->hwnd || !g_lpw_uia.host_from_hwnd) return S_OK;
        return g_lpw_uia.host_from_hwnd(app->hwnd, pRetVal);
    }

    /* IRawElementProviderFragment */
    HRESULT STDMETHODCALLTYPE Navigate(LPW_NavigateDirection direction, LpwIRawElementProviderFragment **pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = NULL;
        if (!app || app->terminal || !app->frame) return S_OK;
        if (direction == LPW_NavigateDirection_FirstChild || direction == LPW_NavigateDirection_LastChild) {
            int64_t ids[512];
            size_t count = lpw_uia_collect_accessible_ids(app, ids, 512);
            if (count > 0) {
                int64_t target = (direction == LPW_NavigateDirection_FirstChild) ? ids[0] : ids[count - 1];
                LpwUiaChildProvider *ch = create_child(target);
                if (ch) *pRetVal = static_cast<LpwIRawElementProviderFragment *>(ch);
            }
        }
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetRuntimeId(LPW_SAFEARRAY **pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = NULL; /* Host HWND provides root runtime ID */
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE get_BoundingRectangle(LPW_UiaRect *pRetVal) override {
        if (!pRetVal) return E_POINTER;
        memset(pRetVal, 0, sizeof(*pRetVal));
        if (!app || !app->hwnd) return S_OK;
        RECT rc = {};
        if (GetClientRect(app->hwnd, &rc)) {
            POINT tl = {rc.left, rc.top};
            POINT br = {rc.right, rc.bottom};
            ClientToScreen(app->hwnd, &tl);
            ClientToScreen(app->hwnd, &br);
            pRetVal->left = (double)tl.x;
            pRetVal->top = (double)tl.y;
            pRetVal->width = (double)(br.x - tl.x);
            pRetVal->height = (double)(br.y - tl.y);
        }
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetEmbeddedFragmentRoots(LPW_SAFEARRAY **pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = NULL;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE SetFocus(void) override {
        if (app && app->hwnd) ::SetFocus(app->hwnd);
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE get_FragmentRoot(LpwIRawElementProviderFragmentRoot **pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = static_cast<LpwIRawElementProviderFragmentRoot *>(this);
        AddRef();
        return S_OK;
    }

    /* IRawElementProviderFragmentRoot */
    HRESULT STDMETHODCALLTYPE ElementProviderFromPoint(double x, double y, LpwIRawElementProviderFragment **pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = NULL;
        if (!app || app->terminal || !app->frame || !app->hwnd) return S_OK;
        POINT pt = {(LONG)lround(x), (LONG)lround(y)};
        ScreenToClient(app->hwnd, &pt);
        float sc = app->scale > 0.0f ? app->scale : 1.0f;
        float dip_x = (float)pt.x / sc;
        float dip_y = (float)pt.y / sc;
        const LpStyledDocument *doc = host_doc(app);
        const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
        if (!doc || !m) return S_OK;
        for (const LpLayoutNode *n = lp_styled_doc_hit_test(doc, dip_x, dip_y, false); n; n = n->parent) {
            if (n->id < 0) continue;
            const LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, (uint32_t)n->id);
            if (lpw_a11y_node_is_accessible(n, mn)) {
                LpwUiaChildProvider *ch = create_child(n->id);
                if (ch) *pRetVal = static_cast<LpwIRawElementProviderFragment *>(ch);
                return S_OK;
            }
        }
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetFocus(LpwIRawElementProviderFragment **pRetVal) override {
        if (!pRetVal) return E_POINTER;
        *pRetVal = NULL;
        if (!app || app->terminal || !app->frame) return S_OK;
        if (app->inter.focus_id >= 0) {
            const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), app->inter.focus_id);
            const LpMirrorNode *mn = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)app->inter.focus_id);
            if (n && mn && lpw_a11y_node_is_accessible(n, mn)) {
                LpwUiaChildProvider *ch = create_child(n->id);
                if (ch) {
                    *pRetVal = static_cast<LpwIRawElementProviderFragment *>(ch);
                    return S_OK;
                }
            }
        }
        return S_OK;
    }
};

inline LpwUiaChildProvider::LpwUiaChildProvider(LpwUiaRootProvider *r, int64_t nid)
    : root(r), node_id(nid), refs(1) {
    if (root) root->AddRef();
}

inline LpwUiaChildProvider::~LpwUiaChildProvider() {
    if (root) root->Release();
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::QueryInterface(REFIID riid, void **ppv) {
    if (!ppv) return E_POINTER;
    if (IsEqualGUID(riid, LPW_IID_IUnknown) || IsEqualGUID(riid, LPW_IID_IRawElementProviderSimple)) {
        *ppv = static_cast<LpwIRawElementProviderSimple *>(this);
        AddRef();
        return S_OK;
    }
    if (IsEqualGUID(riid, LPW_IID_IRawElementProviderFragment)) {
        *ppv = static_cast<LpwIRawElementProviderFragment *>(this);
        AddRef();
        return S_OK;
    }
    if (IsEqualGUID(riid, LPW_IID_IInvokeProvider)) {
        *ppv = static_cast<LpwIInvokeProvider *>(this);
        AddRef();
        return S_OK;
    }
    if (IsEqualGUID(riid, LPW_IID_IValueProvider)) {
        *ppv = static_cast<LpwIValueProvider *>(this);
        AddRef();
        return S_OK;
    }
    if (IsEqualGUID(riid, LPW_IID_IToggleProvider)) {
        *ppv = static_cast<LpwIToggleProvider *>(this);
        AddRef();
        return S_OK;
    }
    if (IsEqualGUID(riid, LPW_IID_IScrollProvider)) {
        *ppv = static_cast<LpwIScrollProvider *>(this);
        AddRef();
        return S_OK;
    }
    *ppv = NULL;
    return E_NOINTERFACE;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::GetPatternProvider(LPW_PATTERNID patternId, IUnknown **pRetVal) {
    if (!pRetVal) return E_POINTER;
    *pRetVal = NULL;
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    const LpMirrorNode *mn = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)node_id);
    if (!n || !mn) return S_OK;

    if (patternId == LPW_UIA_ValuePatternId && n->kind == LP_LN_INPUT) {
        *pRetVal = static_cast<LpwIValueProvider *>(this);
        AddRef();
        return S_OK;
    }
    if (patternId == LPW_UIA_TogglePatternId && lpw_uia_node_supports_toggle(mn)) {
        *pRetVal = static_cast<LpwIToggleProvider *>(this);
        AddRef();
        return S_OK;
    }
    if (patternId == LPW_UIA_InvokePatternId && lpw_uia_node_supports_invoke(n, mn)) {
        *pRetVal = static_cast<LpwIInvokeProvider *>(this);
        AddRef();
        return S_OK;
    }
    if (patternId == LPW_UIA_ScrollPatternId && (n->scroll_x || n->scroll_y)) {
        *pRetVal = static_cast<LpwIScrollProvider *>(this);
        AddRef();
        return S_OK;
    }
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::GetPropertyValue(LPW_PROPERTYID prop, LPW_VARIANT_MIN *out) {
    if (!out) return E_POINTER;
    memset(out, 0, sizeof(*out));
    out->vt = LPW_VT_EMPTY;
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    const LpMirrorNode *mn = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)node_id);
    if (!n || !mn) return S_OK;
    const LpElementValue *a11y = lpw_a11y_for_mirror(mn);

    if (prop == LPW_UIA_ControlTypePropertyId) {
        out->vt = LPW_VT_I4;
        out->lVal = lpw_uia_control_type_for(n, mn, NULL);
        return S_OK;
    }
    if (prop == LPW_UIA_LandmarkTypePropertyId) {
        LONG lm = 0;
        lpw_uia_control_type_for(n, mn, &lm);
        if (lm != 0) {
            out->vt = LPW_VT_I4;
            out->lVal = lm;
        }
        return S_OK;
    }
    if (prop == LPW_UIA_HeadingLevelPropertyId) {
        const uint32_t level = lpw_a11y_heading_level(mn);
        if (level) {
            out->vt = LPW_VT_I4;
            out->lVal = LPW_HeadingLevel1 + (LONG)level - 1;
        }
        return S_OK;
    }
    if (prop == LPW_UIA_IsEnabledPropertyId) {
        out->vt = LPW_VT_BOOL;
        out->boolVal = lpw_a11y_node_is_disabled(n, mn) ? 0 : -1;
        return S_OK;
    }
    if (prop == LPW_UIA_HasKeyboardFocusPropertyId) {
        out->vt = LPW_VT_BOOL;
        out->boolVal = (app->inter.focus_id == node_id) ? -1 : 0;
        return S_OK;
    }
    if (prop == LPW_UIA_IsKeyboardFocusablePropertyId) {
        out->vt = LPW_VT_BOOL;
        out->boolVal = lpw_node_is_focusable(n, mn) ? -1 : 0;
        return S_OK;
    }
    if (prop == LPW_UIA_IsControlElementPropertyId || prop == LPW_UIA_IsContentElementPropertyId) {
        out->vt = LPW_VT_BOOL;
        out->boolVal = -1;
        return S_OK;
    }
    if (prop == LPW_UIA_IsPasswordPropertyId) {
        bool is_pw = (n->kind == LP_LN_INPUT && mn->element && lpw_input_is_password(mn));
        out->vt = LPW_VT_BOOL;
        out->boolVal = is_pw ? -1 : 0;
        return S_OK;
    }
    if (prop == LPW_UIA_IsRequiredForFormPropertyId && mn->element && n->kind == LP_LN_INPUT) {
        const LpElementValue *content = lp_element_value_at(mn->element, 0);
        const LpElementValue *extras = lp_element_value_at(content, 5);
        const LpElementValue *required = lp_element_value_at(extras, 6);
        if (required && required->kind == LP_ELEMENT_BOOL && required->as.boolean) {
            out->vt = LPW_VT_BOOL;
            out->boolVal = -1;
        }
        return S_OK;
    }
    if (prop == LPW_UIA_LiveSettingPropertyId && a11y) {
        uint32_t lm = 0;
        if (lpw_a11y_opt_tag(a11y, 12, &lm) && lm <= 2u) {
            out->vt = LPW_VT_I4;
            out->lVal = (LONG)lm; /* 0=Off, 1=Polite, 2=Assertive */
        }
        return S_OK;
    }
    if (prop == LPW_UIA_IsDialogPropertyId && a11y) {
        uint32_t role = 0;
        bool modal = false;
        if ((lpw_a11y_opt_tag(a11y, 1, &role) && (role == 9u || role == 13u)) ||
            (lpw_a11y_opt_bool(a11y, 13, &modal) && modal)) {
            out->vt = LPW_VT_BOOL;
            out->boolVal = -1;
        }
        return S_OK;
    }
    if (prop == LPW_UIA_NamePropertyId && g_lpw_uia.sys_alloc_string) {
        char name[512];
        lpw_a11y_compute_name(app, n, mn, name, sizeof(name));
        wchar_t *w = lpw_utf8_to_wide(name);
        if (w) {
            out->vt = LPW_VT_BSTR;
            out->bstrVal = g_lpw_uia.sys_alloc_string(w);
            free(w);
        }
        return S_OK;
    }
    if (prop == LPW_UIA_HelpTextPropertyId && g_lpw_uia.sys_alloc_string) {
        char desc[512];
        lpw_a11y_compute_description(app, mn, desc, sizeof(desc));
        if (desc[0]) {
            wchar_t *w = lpw_utf8_to_wide(desc);
            if (w) {
                out->vt = LPW_VT_BSTR;
                out->bstrVal = g_lpw_uia.sys_alloc_string(w);
                free(w);
            }
        }
        return S_OK;
    }
    if (prop == LPW_UIA_AutomationIdPropertyId && g_lpw_uia.sys_alloc_string) {
        const char *tid = lpw_a11y_test_id(mn);
        const char *aid = NULL;
        size_t alen = 0;
        char buf[256];
        buf[0] = '\0';
        if (tid) {
            snprintf(buf, sizeof(buf), "%s", tid);
        } else if (a11y && lpw_a11y_opt_str(a11y, 0, &aid, &alen)) {
            size_t cpy = alen < sizeof(buf) - 1 ? alen : sizeof(buf) - 1;
            memcpy(buf, aid, cpy);
            buf[cpy] = '\0';
        } else if (mn->element) {
            const char *hid = lp_element_attr(mn->element, "id");
            if (hid && *hid) snprintf(buf, sizeof(buf), "%s", hid);
        }
        if (buf[0]) {
            wchar_t *w = lpw_utf8_to_wide(buf);
            if (w) {
                out->vt = LPW_VT_BSTR;
                out->bstrVal = g_lpw_uia.sys_alloc_string(w);
                free(w);
            }
        }
        return S_OK;
    }
    if (prop == LPW_UIA_ValueValuePropertyId && n->kind == LP_LN_INPUT && g_lpw_uia.sys_alloc_string) {
        const char *raw = (mn->value && *mn->value) ? mn->value : (n->text ? n->text : "");
        const char *val = lpw_input_is_password(mn) ? "" : raw;
        wchar_t *w = lpw_utf8_to_wide(val);
        if (w) {
            out->vt = LPW_VT_BSTR;
            out->bstrVal = g_lpw_uia.sys_alloc_string(w);
            free(w);
        }
        return S_OK;
    }
    if (prop == LPW_UIA_ValueIsReadOnlyPropertyId && n->kind == LP_LN_INPUT) {
        out->vt = LPW_VT_BOOL;
        out->boolVal = (lpw_input_is_read_only(mn) || lpw_a11y_node_is_disabled(n, mn)) ? -1 : 0;
        return S_OK;
    }
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::Navigate(LPW_NavigateDirection direction, LpwIRawElementProviderFragment **pRetVal) {
    if (!pRetVal) return E_POINTER;
    *pRetVal = NULL;
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    if (direction == LPW_NavigateDirection_Parent) {
        *pRetVal = static_cast<LpwIRawElementProviderFragment *>(root);
        root->AddRef();
        return S_OK;
    }
    if (direction == LPW_NavigateDirection_NextSibling || direction == LPW_NavigateDirection_PreviousSibling) {
        int64_t ids[512];
        size_t count = lpw_uia_collect_accessible_ids(app, ids, 512);
        for (size_t i = 0; i < count; i++) {
            if (ids[i] != node_id) continue;
            if (direction == LPW_NavigateDirection_NextSibling && i + 1 < count) {
                LpwUiaChildProvider *ch = root->create_child(ids[i + 1]);
                if (ch) *pRetVal = static_cast<LpwIRawElementProviderFragment *>(ch);
            } else if (direction == LPW_NavigateDirection_PreviousSibling && i > 0) {
                LpwUiaChildProvider *ch = root->create_child(ids[i - 1]);
                if (ch) *pRetVal = static_cast<LpwIRawElementProviderFragment *>(ch);
            }
            break;
        }
    }
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::get_BoundingRectangle(LPW_UiaRect *pRetVal) {
    if (!pRetVal) return E_POINTER;
    memset(pRetVal, 0, sizeof(*pRetVal));
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame || !app->hwnd) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    if (!n || !n->laid_out) return S_OK;
    float vx = 0.0f, vy = 0.0f;
    lp_styled_doc_viewport_origin(n, &vx, &vy);
    float sc = app->scale > 0.0f ? app->scale : 1.0f;
    POINT tl = {(LONG)lroundf(vx * sc), (LONG)lroundf(vy * sc)};
    POINT br = {(LONG)lroundf((vx + n->width) * sc), (LONG)lroundf((vy + n->height) * sc)};
    ClientToScreen(app->hwnd, &tl);
    ClientToScreen(app->hwnd, &br);
    pRetVal->left = (double)tl.x;
    pRetVal->top = (double)tl.y;
    pRetVal->width = (double)(br.x - tl.x);
    pRetVal->height = (double)(br.y - tl.y);
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::SetFocus(void) {
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    const LpMirrorNode *mn = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)node_id);
    if (!n || !mn || !lpw_node_is_focusable(n, mn)) return LPW_UIA_E_ELEMENTNOTENABLED;
    lpw_set_focus_node(app, node_id, true);
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::get_FragmentRoot(LpwIRawElementProviderFragmentRoot **pRetVal) {
    if (!pRetVal) return E_POINTER;
    *pRetVal = static_cast<LpwIRawElementProviderFragmentRoot *>(root);
    if (root) root->AddRef();
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::Invoke(void) {
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    bool sent = false;
    char *external_uri = NULL;
    {
        HOST_READ(app);
        if (!host_reader) return S_OK;
        const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
        const LpMirrorNode *mn = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)node_id);
        if (!n || !mn || lpw_a11y_node_is_disabled(n, mn) || !lpw_uia_node_supports_invoke(n, mn)) {
            return LPW_UIA_E_ELEMENTNOTENABLED;
        }
        if (mn->element && lp_element_props_subscribed(mn->element, LP_EVENT_CLICK)) {
            sent = host_send_press(app, (uint32_t)node_id);
        } else if (lpw_mirror_is_link(mn)) {
            const char *href = lp_element_attr(mn->element, "href");
            if (lpw_href_is_safe_external(href)) {
                size_t len = strlen(href);
                external_uri = (char *)malloc(len + 1);
                if (external_uri) memcpy(external_uri, href, len + 1);
            }
        } else {
            sent = host_send_press(app, (uint32_t)node_id);
        }
    }
    if (external_uri) {
        lpw_open_external_uri(app, external_uri);
        free(external_uri);
        return S_OK;
    }
    if (sent) {
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::SetValue(LPCWSTR val) {
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    bool ok = false;
    {
        HOST_READ(app);
        if (!host_reader) return S_OK;
        const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
        const LpMirrorNode *mn = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)node_id);
        if (!mn || mn->kind != LP_NODE_INPUT || lpw_a11y_node_is_disabled(n, mn) || lpw_input_is_read_only(mn)) {
            return LPW_UIA_E_ELEMENTNOTENABLED;
        }
        char *u8 = lpw_wide_to_utf8(val ? val : L"");
        if (!u8) return E_OUTOFMEMORY;
        ok = host_send_input(app, (uint32_t)node_id, u8);
        free(u8);
    }
    if (ok) {
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
    }
    return ok ? S_OK : E_FAIL;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::get_Value(LPW_BSTR *pRetVal) {
    if (!pRetVal) return E_POINTER;
    *pRetVal = NULL;
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame || !g_lpw_uia.sys_alloc_string) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    const LpMirrorNode *mn = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)node_id);
    const char *raw = (mn && mn->value && *mn->value) ? mn->value : ((n && n->text) ? n->text : "");
    const char *v = (mn && lpw_input_is_password(mn)) ? "" : raw;
    wchar_t *w = lpw_utf8_to_wide(v);
    if (w) {
        *pRetVal = g_lpw_uia.sys_alloc_string(w);
        free(w);
    }
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::get_IsReadOnly(BOOL *pRetVal) {
    if (!pRetVal) return E_POINTER;
    HostApp *app = root ? root->app : NULL;
    const LpLayoutNode *n = (app && app->frame) ? lp_styled_doc_find_by_id(host_doc(app), node_id) : NULL;
    const LpMirrorNode *mn = (app && app->frame)
                                 ? lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)node_id)
                                 : NULL;
    *pRetVal = (mn && (lpw_input_is_read_only(mn) || lpw_a11y_node_is_disabled(n, mn))) ? TRUE : FALSE;
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::Toggle(void) {
    return Invoke();
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::get_ToggleState(LPW_ToggleState *pRetVal) {
    if (!pRetVal) return E_POINTER;
    *pRetVal = LPW_ToggleState_Off;
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpMirrorNode *mn = lp_mirror_get(lp_native_frame_mirror(host_frame(app)), (uint32_t)node_id);
    const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
    uint32_t tri = 0;
    if (a11y && (lpw_a11y_opt_tag(a11y, 8, &tri) || lpw_a11y_opt_tag(a11y, 9, &tri))) {
        if (tri == 1u) *pRetVal = LPW_ToggleState_On;
        else if (tri == 2u) *pRetVal = LPW_ToggleState_Indeterminate;
        else *pRetVal = LPW_ToggleState_Off;
    }
    return S_OK;
}

/* ---- IScrollProvider implementation ---------------------------------------------------------- */

static float lpw_scroll_step_delta(LPW_ScrollAmount amt, float view_extent) {
    float small_step = 40.0f;
    float large_step = view_extent > 40.0f ? (view_extent * 0.85f) : 40.0f;
    switch (amt) {
        case LPW_ScrollAmount_LargeDecrement: return -large_step;
        case LPW_ScrollAmount_SmallDecrement: return -small_step;
        case LPW_ScrollAmount_LargeIncrement: return  large_step;
        case LPW_ScrollAmount_SmallIncrement: return  small_step;
        case LPW_ScrollAmount_NoAmount:
        default: return 0.0f;
    }
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::Scroll(LPW_ScrollAmount horizontalAmount,
                                                             LPW_ScrollAmount verticalAmount) {
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    if (!n || (!n->scroll_x && !n->scroll_y)) return E_FAIL;
    float max_x = fmaxf(0.0f, n->scroll_width - n->width);
    float max_y = fmaxf(0.0f, n->scroll_height - n->height);
    float nx = n->scroll_offset_x + (n->scroll_x ? lpw_scroll_step_delta(horizontalAmount, n->width) : 0.0f);
    float ny = n->scroll_offset_y + (n->scroll_y ? lpw_scroll_step_delta(verticalAmount, n->height) : 0.0f);
    if (nx < 0.0f) nx = 0.0f;
    if (nx > max_x) nx = max_x;
    if (ny < 0.0f) ny = 0.0f;
    if (ny > max_y) ny = max_y;
    host_apply_scroll_fast_path(app, node_id, nx, ny);
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::SetScrollPercent(double horizontalPercent,
                                                                       double verticalPercent) {
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    if (!n || (!n->scroll_x && !n->scroll_y)) return E_FAIL;
    bool h_no = (horizontalPercent == LPW_UIA_ScrollNoScroll);
    bool v_no = (verticalPercent == LPW_UIA_ScrollNoScroll);
    if ((!h_no && (horizontalPercent < 0.0 || horizontalPercent > 100.0)) ||
        (!v_no && (verticalPercent < 0.0 || verticalPercent > 100.0))) {
        return E_INVALIDARG;
    }
    float max_x = fmaxf(0.0f, n->scroll_width - n->width);
    float max_y = fmaxf(0.0f, n->scroll_height - n->height);
    if ((!h_no && (!n->scroll_x || max_x <= 0.0f)) ||
        (!v_no && (!n->scroll_y || max_y <= 0.0f))) {
        return E_INVALIDARG;
    }
    float nx = n->scroll_offset_x;
    float ny = n->scroll_offset_y;
    if (!h_no) {
        nx = (float)((horizontalPercent / 100.0) * (double)max_x);
    }
    if (!v_no) {
        ny = (float)((verticalPercent / 100.0) * (double)max_y);
    }
    host_apply_scroll_fast_path(app, node_id, nx, ny);
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::get_HorizontalScrollPercent(double *pRetVal) {
    if (!pRetVal) return E_POINTER;
    *pRetVal = LPW_UIA_ScrollNoScroll;
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    if (!n || !n->scroll_x || n->scroll_width <= n->width) return S_OK;
    double max_x = (double)(n->scroll_width - n->width);
    double pct = ((double)n->scroll_offset_x / max_x) * 100.0;
    if (pct < 0.0) pct = 0.0;
    if (pct > 100.0) pct = 100.0;
    *pRetVal = pct;
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::get_VerticalScrollPercent(double *pRetVal) {
    if (!pRetVal) return E_POINTER;
    *pRetVal = LPW_UIA_ScrollNoScroll;
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    if (!n || !n->scroll_y || n->scroll_height <= n->height) return S_OK;
    double max_y = (double)(n->scroll_height - n->height);
    double pct = ((double)n->scroll_offset_y / max_y) * 100.0;
    if (pct < 0.0) pct = 0.0;
    if (pct > 100.0) pct = 100.0;
    *pRetVal = pct;
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::get_HorizontalViewSize(double *pRetVal) {
    if (!pRetVal) return E_POINTER;
    *pRetVal = 100.0;
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    if (!n || !n->scroll_x || n->scroll_width <= 0.0f) return S_OK;
    double vs = ((double)n->width / (double)n->scroll_width) * 100.0;
    if (vs > 100.0) vs = 100.0;
    if (vs < 0.0) vs = 0.0;
    *pRetVal = vs;
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::get_VerticalViewSize(double *pRetVal) {
    if (!pRetVal) return E_POINTER;
    *pRetVal = 100.0;
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    if (!n || !n->scroll_y || n->scroll_height <= 0.0f) return S_OK;
    double vs = ((double)n->height / (double)n->scroll_height) * 100.0;
    if (vs > 100.0) vs = 100.0;
    if (vs < 0.0) vs = 0.0;
    *pRetVal = vs;
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::get_HorizontallyScrollable(BOOL *pRetVal) {
    if (!pRetVal) return E_POINTER;
    *pRetVal = FALSE;
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    if (n && n->scroll_x && n->scroll_width > n->width) *pRetVal = TRUE;
    return S_OK;
}

inline HRESULT STDMETHODCALLTYPE LpwUiaChildProvider::get_VerticallyScrollable(BOOL *pRetVal) {
    if (!pRetVal) return E_POINTER;
    *pRetVal = FALSE;
    HostApp *app = root ? root->app : NULL;
    if (!app || app->terminal || !app->frame) return S_OK;
    const LpLayoutNode *n = lp_styled_doc_find_by_id(host_doc(app), node_id);
    if (n && n->scroll_y && n->scroll_height > n->height) *pRetVal = TRUE;
    return S_OK;
}

/* ---- Provider Lifecycle & Notifications ------------------------------------------------------ */

static LpwUiaRootProvider *lpw_uia_get_provider(HostApp *app) {
    lpw_uia_load();
    if (!g_lpw_uia.return_provider) return NULL;
    if (!app->uia_provider) {
        void *mem = malloc(sizeof(LpwUiaRootProvider));
        if (!mem) return NULL;
        app->uia_provider = new (mem) LpwUiaRootProvider(app);
    }
    return (LpwUiaRootProvider *)app->uia_provider;
}

static void lpw_uia_notify_focus(HostApp *app) {
    if (!app || app->cfg.headless || !app->hwnd) return;
    lpw_uia_load();
    if (!g_lpw_uia.raise_event || !app->uia_provider) return;
    LpwUiaRootProvider *root = (LpwUiaRootProvider *)app->uia_provider;
    if (app->inter.focus_id >= 0 && app->frame) {
        LpwUiaChildProvider *ch = root->create_child(app->inter.focus_id);
        if (ch) {
            g_lpw_uia.raise_event(static_cast<LpwIRawElementProviderSimple *>(ch), LPW_UIA_AutomationFocusChangedEventId);
            ch->Release();
            return;
        }
    }
    g_lpw_uia.raise_event(static_cast<LpwIRawElementProviderSimple *>(root), LPW_UIA_AutomationFocusChangedEventId);
}

static void lpw_uia_notify_live_region(HostApp *app, int64_t node_id) {
    if (!app || app->cfg.headless || !app->hwnd) return;
    lpw_uia_load();
    if (!g_lpw_uia.raise_event || !app->uia_provider) return;
    LpwUiaRootProvider *root = (LpwUiaRootProvider *)app->uia_provider;
    LpwUiaChildProvider *ch = root->create_child(node_id);
    if (ch) {
        g_lpw_uia.raise_event(static_cast<LpwIRawElementProviderSimple *>(ch), LPW_UIA_LiveRegionChangedEventId);
        ch->Release();
    }
}

/* ---- Real Tab / Shift+Tab Focus Traversal & Declarative focusCommand ------------------------- */

static bool lpw_set_focus_node(HostApp *app, int64_t next_focus, bool keyboard_focus) {
    if (!app || app->terminal || !app->frame) return false;
    int64_t prev_focus = app->inter.focus_id;
    app->focus_visible = keyboard_focus && (next_focus >= 0);

    bool handed_to_native = false;
    if (!app->cfg.headless && next_focus >= 0 && lpw_native_edit_is_mounted(app, next_focus)) {
        handed_to_native = lpw_native_edit_focus_node(app, next_focus);
    }
    if (!handed_to_native && !app->cfg.headless && app->hwnd && GetFocus() != app->hwnd) {
        SetFocus(app->hwnd);
    }

    if (prev_focus != next_focus) {
        app->inter.focus_id = next_focus;
        lpw_ime_clear_preedit(app);
        uint32_t gen = lp_native_frame_generation(host_frame(app));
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
        lpw_ime_sync_caret(app);
        lpw_uia_notify_focus(app);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return true;
    }
    lpw_ime_sync_caret(app);
    return false;
}

static bool lpw_focus_step(HostApp *app, bool backwards) {
    if (!app || app->terminal || !app->frame) return false;
    const LpStyledDocument *doc = host_doc(app);
    const LpViewMirror *m = lp_native_frame_mirror(host_frame(app));
    if (!doc || !m) return false;

    int64_t focusable[512];
    size_t count = 0;
    for (size_t i = 0; i < doc->node_count && count < 512; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (!n || n->id < 0) continue;
        const LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, (uint32_t)n->id);
        if (lpw_node_is_focusable(n, mn)) {
            focusable[count++] = n->id;
        }
    }
    if (count == 0) return false;

    int cur_idx = -1;
    for (size_t i = 0; i < count; i++) {
        if (focusable[i] == app->inter.focus_id) {
            cur_idx = (int)i;
            break;
        }
    }
    int next_idx = 0;
    if (cur_idx < 0) {
        next_idx = backwards ? (int)(count - 1) : 0;
    } else if (backwards) {
        next_idx = (cur_idx == 0) ? (int)(count - 1) : (cur_idx - 1);
    } else {
        next_idx = (cur_idx + 1 >= (int)count) ? 0 : (cur_idx + 1);
    }
    lpw_set_focus_node(app, focusable[next_idx], true);
    return true;
}

static int64_t lpw_a11y_find_node_by_id_str(const LpStyledDocument *doc, const LpViewMirror *m,
                                            const char *id_ptr, size_t id_len) {
    if (!doc || !m || !id_ptr || id_len == 0) return -1;
    for (size_t i = 0; i < doc->node_count; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (!n || n->id < 0) continue;
        const LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, (uint32_t)n->id);
        if (!mn) continue;
        const LpElementValue *ca = lpw_a11y_for_mirror(mn);
        const char *cid = NULL;
        size_t clen = 0;
        if (ca && lpw_a11y_opt_str(ca, 0, &cid, &clen) && clen == id_len && memcmp(cid, id_ptr, id_len) == 0) {
            return n->id;
        }
        if (mn->element) {
            const char *hid = lp_element_attr(mn->element, "id");
            if (hid && strlen(hid) == id_len && memcmp(hid, id_ptr, id_len) == 0) {
                return n->id;
            }
        }
    }
    return -1;
}

/* Execute declarative ElementProps.a11y.focusCommand.
 * Wire2 schema (element_value.c:561): headed 2-item vector [tag (0=focus, 1=blur), [string(targetId)]].
 * Also retains tag-only fallback (focus=0, blur=1, moveNext=2, movePrev=3) on the declaring node. */
static void lpw_a11y_apply_focus_commands(HostApp *app) {
    if (!app || app->terminal || !app->frame) return;
    uint32_t gen = app->mirror.generation;
    if (gen == app->a11y_focus_cmd_gen) return;
    app->a11y_focus_cmd_gen = gen;

    const LpStyledDocument *doc = lp_native_frame_document(app->frame);
    const LpViewMirror *m = lp_native_frame_mirror(app->frame);
    if (!doc || !m) return;
    for (size_t i = 0; i < doc->node_count; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (!n || n->id < 0) continue;
        const LpMirrorNode *mn = lp_mirror_get((LpViewMirror *)m, (uint32_t)n->id);
        const LpElementValue *a11y = lpw_a11y_for_mirror(mn);
        if (!a11y) continue;
        const LpElementValue *fc = lp_element_value_at(a11y, 16);
        if (!fc || fc->kind == LP_ELEMENT_NONE) continue;

        uint32_t cmd = 0;
        if (fc->kind == LP_ELEMENT_VECTOR) {
            const LpElementValue *tag_v = lp_element_value_at(fc, 0);
            if (!tag_v || !lp_element_value_tag(tag_v, &cmd)) continue;
            const LpElementValue *payload = lp_element_value_at(fc, 1);
            const LpElementValue *str_v = (payload && payload->kind == LP_ELEMENT_VECTOR)
                                              ? lp_element_value_at(payload, 0)
                                              : payload;
            LpElementString tid = {NULL, 0};
            int64_t target_id = n->id;
            if (str_v && lp_element_value_string(str_v, &tid) && tid.data && tid.length > 0) {
                target_id = lpw_a11y_find_node_by_id_str(doc, m, reinterpret_cast<const char *>(tid.data), tid.length);
            }
            if (cmd == 0u && target_id >= 0) {
                lpw_set_focus_node(app, target_id, false);
            } else if (cmd == 1u && (target_id < 0 || app->inter.focus_id == target_id)) {
                lpw_set_focus_node(app, -1, false);
            } else if (cmd == 2u) {
                lpw_focus_step(app, false);
            } else if (cmd == 3u) {
                lpw_focus_step(app, true);
            }
            break;
        }
        if (lp_element_value_tag(fc, &cmd)) {
            if (cmd == 0u) lpw_set_focus_node(app, n->id, false);
            else if (cmd == 1u && app->inter.focus_id == n->id) lpw_set_focus_node(app, -1, false);
            else if (cmd == 2u) lpw_focus_step(app, false);
            else if (cmd == 3u) lpw_focus_step(app, true);
            break;
        }
    }
}
