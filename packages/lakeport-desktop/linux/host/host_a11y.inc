/*
 * Lakeport Desktop (Linux C11) — Real GTK4 / AT-SPI2 Accessibility Tree & Tab Focus Traversal
 *
 * Populates real child GtkAccessible widgets (and applies canonical A11yProps directly onto
 * mounted native GTK4 text controls) from ElementProps.a11y, exposing full ARIA roles,
 * properties (LABEL, DESCRIPTION, VALUE_NOW/MIN/MAX, REQUIRED, READ_ONLY, MULTI_LINE, MODAL,
 * PLACEHOLDER, LEVEL), and states (DISABLED, CHECKED, EXPANDED, SELECTED, INVALID, PRESSED,
 * HIDDEN). Also implements Tab / Shift+Tab keyboard focus traversal across all focusable
 * controls with focus/blur dispatch and focus-visible outlines.
 */

static void host_im_sync_focus(HostApp *app, int64_t prev_focus, int64_t next_focus);
static void host_im_update_cursor_location(HostApp *app);

typedef struct {
    GtkAccessibleRole role;
    bool              include_in_tree;
    bool              focusable;
    bool              has_tab_index;
    int32_t           tab_index;
    bool              disabled;
    bool              hidden;
    bool              invalid;
    bool              required;
    bool              read_only;
    bool              multiline;
    bool              modal;
    int8_t            expanded;   /* -1 unset, 0 false, 1 true */
    int8_t            selected;   /* -1 unset, 0 false, 1 true */
    int8_t            checked;    /* -1 unset, 0 false, 1 true, 2 mixed */
    int8_t            pressed;    /* -1 unset, 0 false, 1 true, 2 mixed */
    int8_t            live_mode;  /* 0 off, 1 polite, 2 assertive */
    bool              has_val_now;
    bool              has_val_min;
    bool              has_val_max;
    double            val_now;
    double            val_min;
    double            val_max;
    uint32_t          heading_level;
    char              label[512];
    char              description[512];
    char              placeholder[256];
    char              test_id[256];
} HostA11yInfo;

/*
 * GtkBox subclass for AT-SPI2 proxy nodes that exposes `data-testid` through
 * `GtkBuildable.get_id()` (without modifying AT-SPI Name, Description, or Role).
 *
 * NOTE on GTK 4.14.x (verified empirically against Ubuntu 24.04 GTK 4.14.5):
 *   - GTK 4.14's `gtkatspicontext.c` hardcodes `org.a11y.atspi.Accessible.AccessibleId`
 *     to `""` and `GetAttributes` to `toolkit` (+ `placeholder-text`, `colindextext`,
 *     `rowindextext`), with no public API for custom AT-SPI attributes.
 *   - Upstream GTK added `GtkAccessible` ID bridging starting in GTK 4.22.
 *   - We populate both `GtkBuildable.get_id()` and `gtk_widget_set_name()` so GTK >= 4.22
 *     and GTK Inspector can observe `data-testid` without polluting spoken labels, while
 *     documenting Linux GTK 4.14 AT-SPI test IDs as UNSUPPORTED.
 */
#define LP_TYPE_A11Y_PROXY_BOX (lp_a11y_proxy_box_get_type())
#define LP_A11Y_PROXY_BOX(obj) \
    (G_TYPE_CHECK_INSTANCE_CAST((obj), LP_TYPE_A11Y_PROXY_BOX, LpA11yProxyBox))
#define LP_IS_A11Y_PROXY_BOX(obj) \
    (G_TYPE_CHECK_INSTANCE_TYPE((obj), LP_TYPE_A11Y_PROXY_BOX))

typedef struct _LpA11yProxyBox {
    GtkBox parent_instance;
    char  *test_id;
} LpA11yProxyBox;

typedef struct _LpA11yProxyBoxClass {
    GtkBoxClass parent_class;
} LpA11yProxyBoxClass;

static GtkBuildableIface *lp_a11y_proxy_box_parent_buildable = NULL;

static const char *lp_a11y_proxy_box_get_id(GtkBuildable *buildable) {
    LpA11yProxyBox *self = LP_A11Y_PROXY_BOX(buildable);
    if (self->test_id && self->test_id[0]) return self->test_id;
    if (lp_a11y_proxy_box_parent_buildable && lp_a11y_proxy_box_parent_buildable->get_id) {
        return lp_a11y_proxy_box_parent_buildable->get_id(buildable);
    }
    return NULL;
}

static void lp_a11y_proxy_box_buildable_init(GtkBuildableIface *iface) {
    lp_a11y_proxy_box_parent_buildable = g_type_interface_peek_parent(iface);
    iface->get_id = lp_a11y_proxy_box_get_id;
}

static GType lp_a11y_proxy_box_get_type(void);

G_DEFINE_TYPE_WITH_CODE(LpA11yProxyBox, lp_a11y_proxy_box, GTK_TYPE_BOX,
                        G_IMPLEMENT_INTERFACE(GTK_TYPE_BUILDABLE, lp_a11y_proxy_box_buildable_init))

static void lp_a11y_proxy_box_finalize(GObject *obj) {
    LpA11yProxyBox *self = LP_A11Y_PROXY_BOX(obj);
    g_clear_pointer(&self->test_id, g_free);
    G_OBJECT_CLASS(lp_a11y_proxy_box_parent_class)->finalize(obj);
}

static void lp_a11y_proxy_box_class_init(LpA11yProxyBoxClass *klass) {
    G_OBJECT_CLASS(klass)->finalize = lp_a11y_proxy_box_finalize;
}

static void lp_a11y_proxy_box_init(LpA11yProxyBox *self) {
    self->test_id = NULL;
}

static void lp_a11y_proxy_box_set_test_id(LpA11yProxyBox *self, const char *test_id) {
    if (!self) return;
    const char *next = (test_id && test_id[0]) ? test_id : NULL;
    if (g_strcmp0(self->test_id, next) == 0) return;
    g_free(self->test_id);
    self->test_id = next ? g_strdup(next) : NULL;
}

static bool host_a11y_decode_int(const LpElementValue *v, int32_t *out) {
    if (!v || !out || v->kind != LP_ELEMENT_INTEGER) return false;
    uint64_t mag = 0;
    if (!lp_nat_to_u64(v->as.span.ptr, v->as.span.len, &mag)) return false;
    if (v->as.span.negative) {
        if (mag > (uint64_t)INT32_MAX) return false;
        *out = -(int32_t)mag - 1;
    } else {
        if (mag > (uint64_t)INT32_MAX) return false;
        *out = (int32_t)mag;
    }
    return true;
}

static bool host_a11y_parse_double(const char *s, double *out) {
    if (!s || !*s || !out) return false;
    char *end = NULL;
    double v = strtod(s, &end);
    if (!end || end == s || !isfinite(v)) return false;
    *out = v;
    return true;
}

/* Strictly parse integer ARIA heading level in 1..6 (rejects fractions, trailing text, signs). */
static bool host_a11y_parse_heading_level(const char *s, uint32_t *out) {
    if (!s || !out) return false;
    const unsigned char *p = (const unsigned char *)s;
    while (*p && isspace(*p)) p++;
    if (*p == '+') p++;
    if (!(*p >= '1' && *p <= '6')) return false;
    uint32_t level = (uint32_t)(*p - '0');
    p++;
    while (*p && isspace(*p)) p++;
    if (*p != '\0') return false;
    *out = level;
    return true;
}

/* Map canonical Core.AriaRole ordinal (0..66, matching semantic_aria_roles) to GtkAccessibleRole */
static GtkAccessibleRole host_a11y_map_aria_role(uint32_t role_tag) {
    switch (role_tag) {
        case 0:  return GTK_ACCESSIBLE_ROLE_BANNER;
        case 1:  return GTK_ACCESSIBLE_ROLE_REGION;          /* complementary */
        case 2:  return GTK_ACCESSIBLE_ROLE_REGION;          /* contentinfo */
        case 3:  return GTK_ACCESSIBLE_ROLE_FORM;
        case 4:  return GTK_ACCESSIBLE_ROLE_MAIN;
        case 5:  return GTK_ACCESSIBLE_ROLE_NAVIGATION;
        case 6:  return GTK_ACCESSIBLE_ROLE_REGION;
        case 7:  return GTK_ACCESSIBLE_ROLE_SEARCH;
        case 8:  return GTK_ACCESSIBLE_ROLE_ALERT;
        case 9:  return GTK_ACCESSIBLE_ROLE_ALERT_DIALOG;
        case 10: return GTK_ACCESSIBLE_ROLE_BUTTON;
        case 11: return GTK_ACCESSIBLE_ROLE_CHECKBOX;
        case 12: return GTK_ACCESSIBLE_ROLE_COMBO_BOX;
        case 13: return GTK_ACCESSIBLE_ROLE_DIALOG;
        case 14: return GTK_ACCESSIBLE_ROLE_GRID_CELL;
        case 15: return GTK_ACCESSIBLE_ROLE_LINK;
        case 16: return GTK_ACCESSIBLE_ROLE_LIST_BOX;
        case 17: return GTK_ACCESSIBLE_ROLE_MENU;
        case 18: return GTK_ACCESSIBLE_ROLE_MENU_BAR;
        case 19: return GTK_ACCESSIBLE_ROLE_MENU_ITEM;
        case 20: return GTK_ACCESSIBLE_ROLE_MENU_ITEM_CHECKBOX;
        case 21: return GTK_ACCESSIBLE_ROLE_MENU_ITEM_RADIO;
        case 22: return GTK_ACCESSIBLE_ROLE_OPTION;
        case 23: return GTK_ACCESSIBLE_ROLE_PROGRESS_BAR;
        case 24: return GTK_ACCESSIBLE_ROLE_RADIO;
        case 25: return GTK_ACCESSIBLE_ROLE_RADIO_GROUP;
        case 26: return GTK_ACCESSIBLE_ROLE_SCROLLBAR;
        case 27: return GTK_ACCESSIBLE_ROLE_SEARCH_BOX;
        case 28: return GTK_ACCESSIBLE_ROLE_SEPARATOR;
        case 29: return GTK_ACCESSIBLE_ROLE_SLIDER;
        case 30: return GTK_ACCESSIBLE_ROLE_SPIN_BUTTON;
        case 31: return GTK_ACCESSIBLE_ROLE_STATUS;
        case 32: return GTK_ACCESSIBLE_ROLE_SWITCH;
        case 33: return GTK_ACCESSIBLE_ROLE_TAB;
        case 34: return GTK_ACCESSIBLE_ROLE_TAB_LIST;
        case 35: return GTK_ACCESSIBLE_ROLE_TAB_PANEL;
        case 36: return GTK_ACCESSIBLE_ROLE_TEXT_BOX;
        case 37: return GTK_ACCESSIBLE_ROLE_TIMER;
        case 38: return GTK_ACCESSIBLE_ROLE_TOOLTIP;
        case 39: return GTK_ACCESSIBLE_ROLE_TREE;
        case 40: return GTK_ACCESSIBLE_ROLE_TREE_GRID;
        case 41: return GTK_ACCESSIBLE_ROLE_TREE_ITEM;
        case 42:
#if GTK_CHECK_VERSION(4, 14, 0)
            return GTK_ACCESSIBLE_ROLE_ARTICLE;
#else
            return GTK_ACCESSIBLE_ROLE_DOCUMENT;
#endif
        case 43: return GTK_ACCESSIBLE_ROLE_CELL;
        case 44: return GTK_ACCESSIBLE_ROLE_COLUMN_HEADER;
        case 45: return GTK_ACCESSIBLE_ROLE_GROUP;           /* definition */
        case 46: return GTK_ACCESSIBLE_ROLE_LIST;            /* directory */
        case 47: return GTK_ACCESSIBLE_ROLE_DOCUMENT;
        case 48: return GTK_ACCESSIBLE_ROLE_FEED;
        case 49: return GTK_ACCESSIBLE_ROLE_GROUP;           /* figure */
        case 50: return GTK_ACCESSIBLE_ROLE_GROUP;
        case 51: return GTK_ACCESSIBLE_ROLE_HEADING;
        case 52: return GTK_ACCESSIBLE_ROLE_IMG;
        case 53: return GTK_ACCESSIBLE_ROLE_LIST;
        case 54: return GTK_ACCESSIBLE_ROLE_LIST_ITEM;
        case 55: return GTK_ACCESSIBLE_ROLE_MATH;
        case 56: return GTK_ACCESSIBLE_ROLE_NONE;
        case 57: return GTK_ACCESSIBLE_ROLE_NOTE;
        case 58: return GTK_ACCESSIBLE_ROLE_PRESENTATION;
        case 59: return GTK_ACCESSIBLE_ROLE_ROW;
        case 60: return GTK_ACCESSIBLE_ROLE_ROW_GROUP;
        case 61: return GTK_ACCESSIBLE_ROLE_ROW_HEADER;
        case 62: return GTK_ACCESSIBLE_ROLE_TABLE;
        case 63: return GTK_ACCESSIBLE_ROLE_GROUP;           /* term */
        case 64: return GTK_ACCESSIBLE_ROLE_TOOLBAR;
        case 65: return GTK_ACCESSIBLE_ROLE_LOG;
        case 66: return GTK_ACCESSIBLE_ROLE_MARQUEE;
        default: return GTK_ACCESSIBLE_ROLE_GENERIC;
    }
}

static void host_a11y_collect_subtree_text(const LpViewMirror *mirror, const LpMirrorNode *mn,
                                           char *dst, size_t cap, int depth) {
    if (!mirror || !mn || !dst || cap < 2 || depth > 8) return;
    if (mn->kind == LP_NODE_TEXT && mn->value && *mn->value) {
        size_t cur = strlen(dst);
        if (cur > 0 && cur + 1 < cap) { dst[cur++] = ' '; dst[cur] = '\0'; }
        snprintf(dst + cur, cap - cur, "%s", mn->value);
        return;
    }
    if (mn->label && *mn->label && mn->child_count == 0) {
        size_t cur = strlen(dst);
        if (cur > 0 && cur + 1 < cap) { dst[cur++] = ' '; dst[cur] = '\0'; }
        snprintf(dst + cur, cap - cur, "%s", mn->label);
        return;
    }
    for (size_t i = 0; i < mn->child_count; i++) {
        const LpMirrorNode *ch = lp_mirror_get(mirror, mn->children[i]);
        if (ch) host_a11y_collect_subtree_text(mirror, ch, dst, cap, depth + 1);
    }
}

static const LpMirrorNode *host_a11y_find_by_dom_id(const LpViewMirror *mirror, const char *dom_id) {
    if (!mirror || !dom_id || !*dom_id) return NULL;
    for (size_t i = 0; i < mirror->bucket_cap; i++) {
        const LpMirrorNode *m = mirror->buckets[i];
        if (!m || !m->element) continue;
        const char *mid = lp_element_attr(m->element, "id");
        if (mid && strcmp(mid, dom_id) == 0) return m;
    }
    return NULL;
}

/* Canonical constructors in Lakeport/Core/Element.lean; p is not a heading. */
static uint32_t host_a11y_canonical_heading_level(uint32_t content_kind, uint32_t tag) {
    if (content_kind == LP_CONTENT_TEXT) {
        if (tag >= 1u && tag <= 3u) return tag;
        if (tag >= 5u && tag <= 7u) return tag - 1u;
    } else if (content_kind == LP_CONTENT_CONTAINER) {
        if (tag >= 8u && tag <= 10u) return tag - 7u;
        if (tag >= 23u && tag <= 25u) return tag - 19u;
    }
    return 0u;
}

static void host_a11y_extract_info(const LpViewMirror *mirror, const LpMirrorNode *mn,
                                   const LpLayoutNode *ln, HostA11yInfo *out) {
    memset(out, 0, sizeof(*out));
    out->role = GTK_ACCESSIBLE_ROLE_GENERIC;
    out->expanded = -1;
    out->selected = -1;
    out->checked = -1;
    out->pressed = -1;
    if (!mn) return;

    LpElementContentKind ckind = LP_CONTENT_CONTAINER;
    bool has_ckind = mn->element && lp_element_props_kind(mn->element, &ckind);
    const LpElementValue *a11y = mn->element ? lp_element_props_a11y(mn->element) : NULL;
    const LpElementValue *content = mn->element ? lp_element_value_at(mn->element, 0) : NULL;

    /* 1. Determine role (explicit a11y.role wins, else semantic element kind) */
    bool explicit_role = false;
    uint32_t role_tag = 0;
    if (a11y && a11y->kind == LP_ELEMENT_VECTOR &&
        lp_element_value_tag(lp_element_value_at(a11y, 1), &role_tag)) {
        out->role = host_a11y_map_aria_role(role_tag);
        explicit_role = true;
    } else if (has_ckind) {
        switch (ckind) {
            case LP_CONTENT_BUTTON:
                out->role = GTK_ACCESSIBLE_ROLE_BUTTON;
                break;
            case LP_CONTENT_LINK:
                out->role = GTK_ACCESSIBLE_ROLE_LINK;
                break;
            case LP_CONTENT_IMAGE:
                out->role = GTK_ACCESSIBLE_ROLE_IMG;
                break;
            case LP_CONTENT_DIALOG:
                out->role = GTK_ACCESSIBLE_ROLE_DIALOG;
                out->modal = true;
                break;
            case LP_CONTENT_SELECT:
                out->role = GTK_ACCESSIBLE_ROLE_COMBO_BOX;
                break;
            case LP_CONTENT_OPTION:
                out->role = GTK_ACCESSIBLE_ROLE_OPTION;
                break;
            case LP_CONTENT_FORM:
                out->role = GTK_ACCESSIBLE_ROLE_FORM;
                break;
            case LP_CONTENT_HR:
                out->role = GTK_ACCESSIBLE_ROLE_SEPARATOR;
                break;
            case LP_CONTENT_LABEL:
                out->role = GTK_ACCESSIBLE_ROLE_LABEL;
                break;
            case LP_CONTENT_INPUT: {
                const char *itype = lp_element_attr(mn->element, "type");
                if (itype && !strcasecmp(itype, "checkbox")) out->role = GTK_ACCESSIBLE_ROLE_CHECKBOX;
                else if (itype && !strcasecmp(itype, "radio")) out->role = GTK_ACCESSIBLE_ROLE_RADIO;
                else if (itype && !strcasecmp(itype, "range")) out->role = GTK_ACCESSIBLE_ROLE_SLIDER;
                else if (itype && !strcasecmp(itype, "search")) out->role = GTK_ACCESSIBLE_ROLE_SEARCH_BOX;
                else if (itype && !strcasecmp(itype, "number")) out->role = GTK_ACCESSIBLE_ROLE_SPIN_BUTTON;
                else out->role = GTK_ACCESSIBLE_ROLE_TEXT_BOX;
                break;
            }
            case LP_CONTENT_TEXT: {
                uint32_t text_tag = 0;
                if (lp_element_value_tag(lp_element_value_at(content, 1), &text_tag)) {
                    uint32_t level = host_a11y_canonical_heading_level(LP_CONTENT_TEXT, text_tag);
                    if (level != 0u) {
                        out->role = GTK_ACCESSIBLE_ROLE_HEADING;
                        out->heading_level = level;
                    } else {
                        out->role = GTK_ACCESSIBLE_ROLE_LABEL;
                    }
                } else {
                    out->role = GTK_ACCESSIBLE_ROLE_LABEL;
                }
                break;
            }
            case LP_CONTENT_CONTAINER: {
                uint8_t tk = mn->style ? mn->style->tag_kind : 0;
                uint32_t container_tag = 0;
                uint32_t level = 0;
                if (lp_element_value_tag(lp_element_value_at(content, 1), &container_tag)) {
                    level = host_a11y_canonical_heading_level(LP_CONTENT_CONTAINER, container_tag);
                }
                if (level != 0u) {
                    out->role = GTK_ACCESSIBLE_ROLE_HEADING;
                    out->heading_level = level;
                } else if (tk == LP_TAG_KIND_NAV) out->role = GTK_ACCESSIBLE_ROLE_NAVIGATION;
                else if (tk == LP_TAG_KIND_MAIN) out->role = GTK_ACCESSIBLE_ROLE_MAIN;
                else if (tk == LP_TAG_KIND_HEADER) out->role = GTK_ACCESSIBLE_ROLE_BANNER;
                else if (tk == LP_TAG_KIND_ASIDE) out->role = GTK_ACCESSIBLE_ROLE_REGION;
                else if (tk == LP_TAG_KIND_FOOTER) out->role = GTK_ACCESSIBLE_ROLE_REGION;
                else if (tk == LP_TAG_KIND_SECTION) out->role = GTK_ACCESSIBLE_ROLE_REGION;
                else if (tk == LP_TAG_KIND_H1 || tk == LP_TAG_KIND_H2 || tk == LP_TAG_KIND_H3) {
                    out->role = GTK_ACCESSIBLE_ROLE_HEADING;
                    out->heading_level = (tk == LP_TAG_KIND_H1) ? 1u : (tk == LP_TAG_KIND_H2 ? 2u : 3u);
                }
                break;
            }
            default:
                break;
        }
    } else {
        if (mn->kind == LP_NODE_BUTTON) out->role = GTK_ACCESSIBLE_ROLE_BUTTON;
        else if (mn->kind == LP_NODE_INPUT) out->role = GTK_ACCESSIBLE_ROLE_TEXT_BOX;
        else if (mn->kind == LP_NODE_TEXT) out->role = GTK_ACCESSIBLE_ROLE_LABEL;
    }

    if (out->role == GTK_ACCESSIBLE_ROLE_HEADING) {
        const char *alev = mn->element ? lp_element_attr(mn->element, "aria-level") : NULL;
        if (!alev && mn->style) alev = lp_node_style_attr(mn->style, "aria-level");
        uint32_t explicit_level = 0;
        if (host_a11y_parse_heading_level(alev, &explicit_level)) {
            out->heading_level = explicit_level;
        } else if (out->heading_level == 0 && has_ckind) {
            uint32_t canonical_tag = 0;
            if (lp_element_value_tag(lp_element_value_at(content, 1), &canonical_tag)) {
                out->heading_level = host_a11y_canonical_heading_level(ckind, canonical_tag);
            }
        }
        if (out->heading_level == 0 && mn->style) {
            uint8_t tk = mn->style->tag_kind;
            if (tk == LP_TAG_KIND_H1) out->heading_level = 1u;
            else if (tk == LP_TAG_KIND_H2) out->heading_level = 2u;
            else if (tk == LP_TAG_KIND_H3) out->heading_level = 3u;
        }
    }

    /* 2. Input extras (checked, indeterminate, min/max, required, readOnly, multiline) */
    if (mn->kind == LP_NODE_INPUT) {
        out->multiline = (ln && ln->multiline) ||
                         (mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                                        mn->style->tag_kind == LP_TAG_KIND_TEXTAREA));
        const char *ph = ln ? lp_layout_placeholder_text(ln) : (mn->style ? mn->style->placeholder : NULL);
        if (ph && *ph) snprintf(out->placeholder, sizeof(out->placeholder), "%s", ph);
        const LpElementValue *extras = lp_element_value_at(content, 5);
        if (extras && extras->kind == LP_ELEMENT_VECTOR) {
            const LpElementValue *chk = lp_element_value_at(extras, 1);
            const LpElementValue *ind = lp_element_value_at(extras, 2);
            const LpElementValue *req = lp_element_value_at(extras, 6);
            const LpElementValue *ro  = lp_element_value_at(extras, 7);
            if (ind && ind->kind == LP_ELEMENT_BOOL && ind->as.boolean) out->checked = 2;
            else if (chk && chk->kind == LP_ELEMENT_BOOL &&
                     (out->role == GTK_ACCESSIBLE_ROLE_CHECKBOX || out->role == GTK_ACCESSIBLE_ROLE_RADIO ||
                      out->role == GTK_ACCESSIBLE_ROLE_SWITCH)) {
                out->checked = chk->as.boolean ? 1 : 0;
            }
            if (req && req->kind == LP_ELEMENT_BOOL) out->required = req->as.boolean;
            if (ro && ro->kind == LP_ELEMENT_BOOL) out->read_only = ro->as.boolean;
            const char *smin = lp_element_attr(mn->element, "min");
            const char *smax = lp_element_attr(mn->element, "max");
            if (host_a11y_parse_double(smin, &out->val_min)) out->has_val_min = true;
            if (host_a11y_parse_double(smax, &out->val_max)) out->has_val_max = true;
            if (!host_input_is_password(mn) &&
                (out->has_val_min || out->has_val_max || out->role == GTK_ACCESSIBLE_ROLE_SLIDER ||
                 out->role == GTK_ACCESSIBLE_ROLE_SPIN_BUTTON || out->role == GTK_ACCESSIBLE_ROLE_PROGRESS_BAR) &&
                mn->value && host_a11y_parse_double(mn->value, &out->val_now)) {
                out->has_val_now = true;
            }
        }
        if (mn->error && *mn->error) {
            out->invalid = true;
            snprintf(out->description, sizeof(out->description), "%s", mn->error);
        } else if (ln && ln->error_height > 0.0f && ln->error_text && *ln->error_text) {
            out->invalid = true;
            snprintf(out->description, sizeof(out->description), "%s", ln->error_text);
        }
    }

    /* 3. Canonical A11yProps fields (indices 0..16) */
    out->disabled = !mn->enabled;
    bool has_explicit_a11y = false;
    if (a11y && a11y->kind == LP_ELEMENT_VECTOR) {
        int32_t ti = 0;
        if (host_a11y_decode_int(lp_element_value_at(a11y, 2), &ti)) {
            out->has_tab_index = true;
            out->tab_index = ti;
            has_explicit_a11y = true;
        }
        const LpElementValue *v_exp = lp_element_value_at(a11y, 6);
        if (v_exp && v_exp->kind == LP_ELEMENT_BOOL) { out->expanded = v_exp->as.boolean ? 1 : 0; has_explicit_a11y = true; }
        const LpElementValue *v_sel = lp_element_value_at(a11y, 7);
        if (v_sel && v_sel->kind == LP_ELEMENT_BOOL) { out->selected = v_sel->as.boolean ? 1 : 0; has_explicit_a11y = true; }
        uint32_t tri = 0;
        if (lp_element_value_tag(lp_element_value_at(a11y, 8), &tri) && tri <= 2) {
            out->checked = (int8_t)tri;
            has_explicit_a11y = true;
        }
        if (lp_element_value_tag(lp_element_value_at(a11y, 9), &tri) && tri <= 2) {
            out->pressed = (int8_t)tri;
            has_explicit_a11y = true;
        }
        const LpElementValue *v_dis = lp_element_value_at(a11y, 10);
        if (v_dis && v_dis->kind == LP_ELEMENT_BOOL) { out->disabled = v_dis->as.boolean; has_explicit_a11y = true; }
        const LpElementValue *v_hid = lp_element_value_at(a11y, 11);
        if (v_hid && v_hid->kind == LP_ELEMENT_BOOL) { out->hidden = v_hid->as.boolean; }
        uint32_t live = 0;
        if (lp_element_value_tag(lp_element_value_at(a11y, 12), &live) && live <= 2) {
            out->live_mode = (int8_t)live;
            has_explicit_a11y = true;
        }
        const LpElementValue *v_mod = lp_element_value_at(a11y, 13);
        if (v_mod && v_mod->kind == LP_ELEMENT_BOOL) { out->modal = v_mod->as.boolean; has_explicit_a11y = true; }

        /* aria-label -> aria-labelledby */
        const char *alabel = lp_element_attr(mn->element, "aria-label");
        if (alabel && *alabel) {
            snprintf(out->label, sizeof(out->label), "%s", alabel);
            has_explicit_a11y = true;
        } else {
            const char *lby = lp_element_attr(mn->element, "aria-labelledby");
            const LpMirrorNode *ref = host_a11y_find_by_dom_id(mirror, lby);
            if (ref) {
                host_a11y_collect_subtree_text(mirror, ref, out->label, sizeof(out->label), 0);
                if (out->label[0]) has_explicit_a11y = true;
            }
        }
        const char *dby = lp_element_attr(mn->element, "aria-describedby");
        const LpMirrorNode *dref = host_a11y_find_by_dom_id(mirror, dby);
        if (dref && !out->description[0]) {
            host_a11y_collect_subtree_text(mirror, dref, out->description, sizeof(out->description), 0);
        }
    }

    /* Fallback label resolution */
    if (!out->label[0]) {
        if (has_ckind && ckind == LP_CONTENT_IMAGE) {
            const char *alt = lp_element_attr(mn->element, "alt");
            if (alt && *alt) snprintf(out->label, sizeof(out->label), "%s", alt);
        } else if (mn->kind == LP_NODE_INPUT) {
            bool is_pw = host_input_is_password(mn);
            const char *txt = NULL;
            if (mn->label && *mn->label) {
                txt = mn->label;
            } else if (is_pw) {
                txt = out->placeholder[0] ? out->placeholder : "Password input";
            } else {
                txt = (mn->value && *mn->value) ? mn->value : (out->placeholder[0] ? out->placeholder : "Text input");
            }
            snprintf(out->label, sizeof(out->label), "%s", txt);
        } else if (mn->label && *mn->label) {
            snprintf(out->label, sizeof(out->label), "%s", mn->label);
        } else if (ln && ln->display_text && *ln->display_text) {
            snprintf(out->label, sizeof(out->label), "%s", ln->display_text);
        } else if (mn->kind == LP_NODE_TEXT && mn->value && *mn->value) {
            snprintf(out->label, sizeof(out->label), "%s", mn->value);
        } else if (out->role == GTK_ACCESSIBLE_ROLE_BUTTON || out->role == GTK_ACCESSIBLE_ROLE_LINK ||
                   out->role == GTK_ACCESSIBLE_ROLE_HEADING || out->role == GTK_ACCESSIBLE_ROLE_LIST_ITEM ||
                   out->role == GTK_ACCESSIBLE_ROLE_TAB || out->role == GTK_ACCESSIBLE_ROLE_MENU_ITEM) {
            host_a11y_collect_subtree_text(mirror, mn, out->label, sizeof(out->label), 0);
        }
    }

    /* 3b. Extract data-testid without altering accessible name, description, or role */
    const char *test_id = mn->element ? lp_element_attr(mn->element, "data-testid") : NULL;
    if ((!test_id || !*test_id) && mn->style) {
        test_id = lp_node_style_attr(mn->style, "testid");
    }
    if (test_id && *test_id) {
        snprintf(out->test_id, sizeof(out->test_id), "%s", test_id);
    }

    /* 4. Focusability rules */
    bool naturally_focusable = (mn->kind == LP_NODE_INPUT) || (mn->kind == LP_NODE_BUTTON) ||
                               (has_ckind && (ckind == LP_CONTENT_LINK || ckind == LP_CONTENT_SELECT ||
                                              ckind == LP_CONTENT_BUTTON || ckind == LP_CONTENT_INPUT)) ||
                               (mn->element && (lp_element_props_subscribed(mn->element, LP_EVENT_FOCUS) ||
                                                lp_element_props_subscribed(mn->element, LP_EVENT_KEY_DOWN)));
    if (out->disabled || out->hidden) {
        out->focusable = false;
    } else if (out->has_tab_index) {
        out->focusable = (out->tab_index >= 0);
    } else {
        out->focusable = naturally_focusable;
    }

    /* 5. Include in accessibility tree? */
    if (out->hidden || out->role == GTK_ACCESSIBLE_ROLE_NONE || out->role == GTK_ACCESSIBLE_ROLE_PRESENTATION) {
        out->include_in_tree = false;
    } else if (explicit_role || has_explicit_a11y || out->focusable ||
               out->role != GTK_ACCESSIBLE_ROLE_GENERIC || out->test_id[0] != '\0') {
        out->include_in_tree = true;
    }

    /*
     * GTK 4.14 enforces WAI-ARIA 1.2 "Name Prohibited" on GTK_ACCESSIBLE_ROLE_GENERIC,
     * causing its AT-SPI2 backend to suppress Name and Description (exporting "" even
     * when GTK_ACCESSIBLE_PROPERTY_LABEL is set). Promote included generic containers
     * carrying an accessible name or description to GTK_ACCESSIBLE_ROLE_GROUP so
     * AT-SPI2 exposes them as named panels, matching Windows UIA GroupControlTypeId,
     * Android contentDescription, and web DOM aria-label.
     */
    if (out->include_in_tree && out->role == GTK_ACCESSIBLE_ROLE_GENERIC &&
        (out->label[0] != '\0' || out->description[0] != '\0')) {
        out->role = GTK_ACCESSIBLE_ROLE_GROUP;
    }
}

static void host_a11y_apply_to_accessible(GtkAccessible *acc, const HostA11yInfo *info) {
    if (!acc || !info) return;
    gtk_accessible_update_property(acc,
                                   GTK_ACCESSIBLE_PROPERTY_LABEL, info->label,
                                   GTK_ACCESSIBLE_PROPERTY_DESCRIPTION, info->description,
                                   -1);
    if (info->placeholder[0]) {
        gtk_accessible_update_property(acc, GTK_ACCESSIBLE_PROPERTY_PLACEHOLDER, info->placeholder, -1);
    } else {
        gtk_accessible_reset_property(acc, GTK_ACCESSIBLE_PROPERTY_PLACEHOLDER);
    }
    if (info->heading_level > 0) {
        gtk_accessible_update_property(acc, GTK_ACCESSIBLE_PROPERTY_LEVEL, (int)info->heading_level, -1);
    } else {
        gtk_accessible_reset_property(acc, GTK_ACCESSIBLE_PROPERTY_LEVEL);
    }
    if (info->required) {
        gtk_accessible_update_property(acc, GTK_ACCESSIBLE_PROPERTY_REQUIRED, TRUE, -1);
    } else {
        gtk_accessible_reset_property(acc, GTK_ACCESSIBLE_PROPERTY_REQUIRED);
    }
    if (info->read_only) {
        gtk_accessible_update_property(acc, GTK_ACCESSIBLE_PROPERTY_READ_ONLY, TRUE, -1);
    } else {
        gtk_accessible_reset_property(acc, GTK_ACCESSIBLE_PROPERTY_READ_ONLY);
    }
    if (info->multiline) {
        gtk_accessible_update_property(acc, GTK_ACCESSIBLE_PROPERTY_MULTI_LINE, TRUE, -1);
    } else {
        gtk_accessible_reset_property(acc, GTK_ACCESSIBLE_PROPERTY_MULTI_LINE);
    }
    if (info->modal) {
        gtk_accessible_update_property(acc, GTK_ACCESSIBLE_PROPERTY_MODAL, TRUE, -1);
    } else {
        gtk_accessible_reset_property(acc, GTK_ACCESSIBLE_PROPERTY_MODAL);
    }
    if (info->has_val_now) {
        gtk_accessible_update_property(acc, GTK_ACCESSIBLE_PROPERTY_VALUE_NOW, info->val_now, -1);
    } else {
        gtk_accessible_reset_property(acc, GTK_ACCESSIBLE_PROPERTY_VALUE_NOW);
    }
    if (info->has_val_min) {
        gtk_accessible_update_property(acc, GTK_ACCESSIBLE_PROPERTY_VALUE_MIN, info->val_min, -1);
    } else {
        gtk_accessible_reset_property(acc, GTK_ACCESSIBLE_PROPERTY_VALUE_MIN);
    }
    if (info->has_val_max) {
        gtk_accessible_update_property(acc, GTK_ACCESSIBLE_PROPERTY_VALUE_MAX, info->val_max, -1);
    } else {
        gtk_accessible_reset_property(acc, GTK_ACCESSIBLE_PROPERTY_VALUE_MAX);
    }

    gtk_accessible_update_state(acc,
                                GTK_ACCESSIBLE_STATE_DISABLED, info->disabled ? TRUE : FALSE,
                                GTK_ACCESSIBLE_STATE_HIDDEN, info->hidden ? TRUE : FALSE,
                                GTK_ACCESSIBLE_STATE_INVALID,
                                info->invalid ? GTK_ACCESSIBLE_INVALID_TRUE : GTK_ACCESSIBLE_INVALID_FALSE,
                                -1);
    if (info->checked >= 0) {
        GtkAccessibleTristate st = info->checked == 2 ? GTK_ACCESSIBLE_TRISTATE_MIXED
                                 : (info->checked == 1 ? GTK_ACCESSIBLE_TRISTATE_TRUE
                                                       : GTK_ACCESSIBLE_TRISTATE_FALSE);
        gtk_accessible_update_state(acc, GTK_ACCESSIBLE_STATE_CHECKED, st, -1);
    } else {
        gtk_accessible_reset_state(acc, GTK_ACCESSIBLE_STATE_CHECKED);
    }
    if (info->pressed >= 0) {
        GtkAccessibleTristate st = info->pressed == 2 ? GTK_ACCESSIBLE_TRISTATE_MIXED
                                 : (info->pressed == 1 ? GTK_ACCESSIBLE_TRISTATE_TRUE
                                                       : GTK_ACCESSIBLE_TRISTATE_FALSE);
        gtk_accessible_update_state(acc, GTK_ACCESSIBLE_STATE_PRESSED, st, -1);
    } else {
        gtk_accessible_reset_state(acc, GTK_ACCESSIBLE_STATE_PRESSED);
    }
    if (info->expanded >= 0) {
        gtk_accessible_update_state(acc, GTK_ACCESSIBLE_STATE_EXPANDED, info->expanded ? TRUE : FALSE, -1);
    } else {
        gtk_accessible_reset_state(acc, GTK_ACCESSIBLE_STATE_EXPANDED);
    }
    if (info->selected >= 0) {
        gtk_accessible_update_state(acc, GTK_ACCESSIBLE_STATE_SELECTED, info->selected ? TRUE : FALSE, -1);
    } else {
        gtk_accessible_reset_state(acc, GTK_ACCESSIBLE_STATE_SELECTED);
    }
}

static HostA11yProxy *host_a11y_find_proxy(HostApp *app, uint32_t node_id) {
    if (!app) return NULL;
    for (size_t i = 0; i < app->a11y_proxy_count; i++) {
        if (app->a11y_proxies[i].node_id == node_id) return &app->a11y_proxies[i];
    }
    return NULL;
}

static void host_a11y_release_proxy(HostApp *app, HostA11yProxy *p) {
    if (!p) return;
    if (p->widget && app && app->a11y_fixed &&
        gtk_widget_get_parent(p->widget) == app->a11y_fixed) {
        gtk_fixed_remove(GTK_FIXED(app->a11y_fixed), p->widget);
    }
    p->widget = NULL;
}

/* Reconcile child AT-SPI2 / GTK4 accessible proxies + declarative focusCommand */
static void host_sync_a11y_tree(HostApp *app) {
    if (!app || !app->frame) return;
    const LpStyledDocument *doc = lp_native_frame_document(app->frame);
    const LpViewMirror *mirror = lp_native_frame_mirror(app->frame);
    if (!doc || !mirror) return;

    /* Apply declarative a11y.focusCommand once per committed generation */
    if (app->a11y_focus_cmd_gen != app->generation) {
        app->a11y_focus_cmd_gen = app->generation;
        for (size_t i = 0; i < doc->node_count; i++) {
            const LpLayoutNode *n = doc->all_nodes[i];
            if (!n || n->id < 0) continue;
            const LpMirrorNode *mn = lp_mirror_get(mirror, (uint32_t)n->id);
            const LpElementValue *a11y = (mn && mn->element) ? lp_element_props_a11y(mn->element) : NULL;
            const LpElementValue *fc = lp_element_value_at(a11y, 16);
            uint32_t cmd_tag = 0;
            LpElementString target_id = {0};
            if (fc && fc->kind == LP_ELEMENT_VECTOR &&
                lp_element_value_tag(lp_element_value_at(fc, 0), &cmd_tag) &&
                lp_element_value_string(lp_element_value_at(fc, 1), &target_id) &&
                target_id.length > 0) {
                char tid[256];
                size_t clen = target_id.length < sizeof(tid) - 1 ? target_id.length : sizeof(tid) - 1;
                memcpy(tid, target_id.data, clen);
                tid[clen] = '\0';
                const LpMirrorNode *target = host_a11y_find_by_dom_id(mirror, tid);
                if (target) {
                    if (cmd_tag == 0) {
                        app->inter.focus_id = (int64_t)target->id;
                        if (!app->cfg.headless && host_native_input_is_mounted(app, (int64_t)target->id)) {
                            host_native_input_focus_node(app, (int64_t)target->id);
                        }
                    } else if (cmd_tag == 1 && app->inter.focus_id == (int64_t)target->id) {
                        app->inter.focus_id = -1;
                        if (!app->cfg.headless && app->drawing_area) {
                            gtk_widget_grab_focus(app->drawing_area);
                        }
                    }
                }
            }
        }
    }

    if (app->cfg.headless || !app->a11y_fixed) return;

    for (size_t i = 0; i < app->a11y_proxy_count; i++) {
        app->a11y_proxies[i].seen = false;
    }

    for (size_t i = 0; i < doc->node_count; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (!n || n->id < 0 || !n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE || !lp_layout_used_visible(n)) {
            continue;
        }
        const LpMirrorNode *mn = lp_mirror_get(mirror, (uint32_t)n->id);
        if (!mn) continue;

        HostA11yInfo info;
        host_a11y_extract_info(mirror, mn, n, &info);
        if (!info.include_in_tree) continue;

        /* If a native GTK4 input widget is mounted for this node, update its exposed
         * accessible surface directly (LpPasswordSurface for password, editor otherwise). */
        HostNativeInputInst *ni = host_native_input_find(app, n->id);
        if (ni && (ni->accessible || ni->editor)) {
            GtkWidget *acc_w = ni->accessible ? ni->accessible : ni->editor;
            host_a11y_apply_to_accessible(GTK_ACCESSIBLE(acc_w), &info);
            gtk_widget_set_name(acc_w, info.test_id[0] ? info.test_id : NULL);
            continue;
        }

        HostA11yProxy *p = host_a11y_find_proxy(app, (uint32_t)n->id);
        if (p && p->role != info.role) {
            host_a11y_release_proxy(app, p);
            p->role = info.role;
            p->placed = false;
        }
        if (!p) {
            if (app->a11y_proxy_count == app->a11y_proxy_cap) {
                size_t nc = app->a11y_proxy_cap ? app->a11y_proxy_cap * 2 : 16;
                HostA11yProxy *arr = realloc(app->a11y_proxies, nc * sizeof(HostA11yProxy));
                if (!arr) continue;
                app->a11y_proxies = arr;
                app->a11y_proxy_cap = nc;
            }
            p = &app->a11y_proxies[app->a11y_proxy_count++];
            memset(p, 0, sizeof(*p));
            p->node_id = (uint32_t)n->id;
            p->role = info.role;
        }
        if (!p->widget) {
            p->widget = GTK_WIDGET(g_object_new(LP_TYPE_A11Y_PROXY_BOX,
                                                "accessible-role", info.role,
                                                NULL));
            gtk_widget_set_can_target(p->widget, FALSE);
            gtk_widget_set_focusable(p->widget, FALSE);
            gtk_widget_set_opacity(p->widget, 0.0);
            gtk_fixed_put(GTK_FIXED(app->a11y_fixed), p->widget, 0.0, 0.0);
            p->placed = true;
        }
        p->seen = true;

        if (LP_IS_A11Y_PROXY_BOX(p->widget)) {
            lp_a11y_proxy_box_set_test_id(LP_A11Y_PROXY_BOX(p->widget), info.test_id);
        }
        gtk_widget_set_name(p->widget, info.test_id[0] ? info.test_id : NULL);
        host_a11y_apply_to_accessible(GTK_ACCESSIBLE(p->widget), &info);

#if GTK_CHECK_VERSION(4, 14, 0)
        if (info.live_mode > 0 && info.label[0] &&
            strncmp(p->last_live_text, info.label, sizeof(p->last_live_text) - 1) != 0) {
            snprintf(p->last_live_text, sizeof(p->last_live_text), "%.255s", info.label);
            gtk_accessible_announce(GTK_ACCESSIBLE(p->widget), info.label,
                                    info.live_mode == 2
                                        ? GTK_ACCESSIBLE_ANNOUNCEMENT_PRIORITY_HIGH
                                        : GTK_ACCESSIBLE_ANNOUNCEMENT_PRIORITY_MEDIUM);
        }
#endif

        float vx = 0.0f, vy = 0.0f;
        lp_styled_doc_viewport_origin(n, &vx, &vy);
        int rx = (int)lroundf(vx), ry = (int)lroundf(vy);
        int rw = (int)lroundf(fmaxf(1.0f, n->width));
        int rh = (int)lroundf(fmaxf(1.0f, n->height));
        if (!p->placed || p->last_x != rx || p->last_y != ry) {
            gtk_fixed_move(GTK_FIXED(app->a11y_fixed), p->widget, (double)rx, (double)ry);
            p->last_x = rx;
            p->last_y = ry;
            p->placed = true;
        }
        if (p->last_w != rw || p->last_h != rh) {
            gtk_widget_set_size_request(p->widget, rw, rh);
            p->last_w = rw;
            p->last_h = rh;
        }
        gtk_widget_set_visible(p->widget, TRUE);
    }

    size_t keep = 0;
    for (size_t i = 0; i < app->a11y_proxy_count; i++) {
        if (app->a11y_proxies[i].seen) {
            if (keep != i) app->a11y_proxies[keep] = app->a11y_proxies[i];
            keep++;
        } else {
            host_a11y_release_proxy(app, &app->a11y_proxies[i]);
        }
    }
    app->a11y_proxy_count = keep;
}

static void host_reposition_a11y_proxies(HostApp *app) {
    if (!app || app->cfg.headless || !app->a11y_fixed || !app->frame) return;
    for (size_t i = 0; i < app->a11y_proxy_count; i++) {
        HostA11yProxy *p = &app->a11y_proxies[i];
        if (!p->widget) continue;
        const LpLayoutNode *n = lp_native_frame_find(app->frame, (int64_t)p->node_id);
        if (!n || !n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE || !lp_layout_used_visible(n)) {
            gtk_widget_set_visible(p->widget, FALSE);
            continue;
        }
        float vx = 0.0f, vy = 0.0f;
        lp_styled_doc_viewport_origin(n, &vx, &vy);
        int rx = (int)lroundf(vx), ry = (int)lroundf(vy);
        int rw = (int)lroundf(fmaxf(1.0f, n->width));
        int rh = (int)lroundf(fmaxf(1.0f, n->height));
        if (!p->placed || p->last_x != rx || p->last_y != ry) {
            gtk_fixed_move(GTK_FIXED(app->a11y_fixed), p->widget, (double)rx, (double)ry);
            p->last_x = rx;
            p->last_y = ry;
            p->placed = true;
        }
        if (p->last_w != rw || p->last_h != rh) {
            gtk_widget_set_size_request(p->widget, rw, rh);
            p->last_w = rw;
            p->last_h = rh;
        }
        gtk_widget_set_visible(p->widget, TRUE);
    }
}

static void host_a11y_destroy(HostApp *app) {
    if (!app) return;
    for (size_t i = 0; i < app->a11y_proxy_count; i++) {
        host_a11y_release_proxy(app, &app->a11y_proxies[i]);
    }
    free(app->a11y_proxies);
    app->a11y_proxies = NULL;
    app->a11y_proxy_count = 0;
    app->a11y_proxy_cap = 0;
}

static void host_a11y_sync_focus(HostApp *app) {
    const LpStyledDocument *doc = app->frame ? lp_native_frame_document(app->frame) : host_doc(app);
    const LpViewMirror *mirror = app->frame ? lp_native_frame_mirror(app->frame) : &app->mirror;
    const LpLayoutNode *n = (app->inter.focus_id >= 0 && doc)
                                ? lp_styled_doc_find_by_id(doc, app->inter.focus_id)
                                : NULL;
    const LpMirrorNode *mn = (n && n->id >= 0 && mirror) ? lp_mirror_get(mirror, (uint32_t)n->id) : NULL;

    HostA11yInfo info;
    memset(&info, 0, sizeof(info));
    if (mn) {
        host_a11y_extract_info(mirror, mn, n, &info);
    }
    char label_buf[512];
    if (n && n->kind == LP_LN_INPUT && !host_native_input_is_mounted(app, n->id) &&
        !host_input_is_password(mn) && n->text && *n->text) {
        snprintf(label_buf, sizeof(label_buf), "%s", n->text);
    } else if (info.label[0]) {
        snprintf(label_buf, sizeof(label_buf), "%s", info.label);
    } else if (n) {
        const char *primary = NULL;
        if (n->kind == LP_LN_INPUT) {
            bool is_pw = host_input_is_password(mn);
            primary = (!is_pw && n->text && *n->text) ? n->text : lp_layout_placeholder_text(n);
            if (!primary || !*primary) primary = is_pw ? "Password input" : "Text input";
        } else if (n->display_text && *n->display_text) {
            primary = n->display_text;
        } else {
            primary = app->cfg.title ? app->cfg.title : "Lakeport";
        }
        snprintf(label_buf, sizeof(label_buf), "%s", primary);
    } else {
        snprintf(label_buf, sizeof(label_buf), "%s", app->cfg.title ? app->cfg.title : "Lakeport");
    }

    int64_t next_id = n ? n->id : -1;
    if (strcmp(app->a11y_last_label, label_buf) != 0 || app->a11y_last_focus_id != next_id) {
        snprintf(app->a11y_last_label, sizeof(app->a11y_last_label), "%s", label_buf);
        app->a11y_last_focus_id = next_id;
    }
    if (!app->cfg.headless && app->drawing_area) {
        gtk_accessible_update_property(GTK_ACCESSIBLE(app->drawing_area),
                                       GTK_ACCESSIBLE_PROPERTY_LABEL, label_buf,
                                       GTK_ACCESSIBLE_PROPERTY_DESCRIPTION, info.description,
                                       -1);
        gtk_accessible_update_state(GTK_ACCESSIBLE(app->drawing_area),
                                    GTK_ACCESSIBLE_STATE_INVALID,
                                    info.invalid ? GTK_ACCESSIBLE_INVALID_TRUE : GTK_ACCESSIBLE_INVALID_FALSE,
                                    GTK_ACCESSIBLE_STATE_DISABLED,
                                    info.disabled ? TRUE : FALSE,
                                    -1);
        HostA11yProxy *p = (n && n->id >= 0) ? host_a11y_find_proxy(app, (uint32_t)n->id) : NULL;
        if (p && p->widget) {
            gtk_accessible_update_relation(GTK_ACCESSIBLE(app->drawing_area),
                                           GTK_ACCESSIBLE_RELATION_ACTIVE_DESCENDANT,
                                           GTK_ACCESSIBLE(p->widget),
                                           -1);
        } else {
            gtk_accessible_reset_relation(GTK_ACCESSIBLE(app->drawing_area),
                                          GTK_ACCESSIBLE_RELATION_ACTIVE_DESCENDANT);
        }
    }
}

/* ---- Tab / Shift+Tab Keyboard Focus Traversal ------------------------------------------------ */

typedef struct {
    int64_t id;
    int32_t tab_index;
    size_t  order;
} HostFocusCandidate;

static int host_focus_cand_cmp(const void *a, const void *b) {
    const HostFocusCandidate *fa = (const HostFocusCandidate *)a;
    const HostFocusCandidate *fb = (const HostFocusCandidate *)b;
    bool a_pos = fa->tab_index > 0;
    bool b_pos = fb->tab_index > 0;
    if (a_pos != b_pos) return a_pos ? -1 : 1;
    if (a_pos && fa->tab_index != fb->tab_index) return fa->tab_index < fb->tab_index ? -1 : 1;
    return fa->order < fb->order ? -1 : (fa->order > fb->order ? 1 : 0);
}

static size_t host_collect_focusable_nodes(HostApp *app, int64_t *out_ids, size_t cap) {
    if (!app || !app->frame || !out_ids || cap == 0) return 0;
    const LpStyledDocument *doc = lp_native_frame_document(app->frame);
    const LpViewMirror *mirror = lp_native_frame_mirror(app->frame);
    if (!doc || !mirror) return 0;

    HostFocusCandidate *cands = calloc(doc->node_count ? doc->node_count : 1, sizeof(*cands));
    if (!cands) return 0;
    size_t count = 0;

    for (size_t i = 0; i < doc->node_count; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (!n || n->id < 0 || !n->laid_out ||
            lp_layout_used_display(n) == LP_DISP_NONE || !lp_layout_used_visible(n)) {
            continue;
        }
        const LpMirrorNode *mn = lp_mirror_get(mirror, (uint32_t)n->id);
        if (!mn || !mn->enabled) continue;
        HostA11yInfo info;
        host_a11y_extract_info(mirror, mn, n, &info);
        if (!info.focusable) continue;
        cands[count++] = (HostFocusCandidate){
            .id = n->id,
            .tab_index = info.has_tab_index ? info.tab_index : 0,
            .order = i
        };
    }

    if (count > 1) qsort(cands, count, sizeof(*cands), host_focus_cand_cmp);
    size_t n_out = count < cap ? count : cap;
    for (size_t i = 0; i < n_out; i++) out_ids[i] = cands[i].id;
    free(cands);
    return n_out;
}

static bool host_focus_step(HostApp *app, bool backward) {
    if (!app || app->terminal || !app->frame) return false;
    HOST_READ(app);
    if (!host_reader.held) return false;

    int64_t ids[512];
    size_t count = host_collect_focusable_nodes(app, ids, 512);
    if (count == 0) return false;

    int64_t old_focus = app->inter.focus_id;
    int64_t next_focus = -1;
    ssize_t cur_idx = -1;
    for (size_t i = 0; i < count; i++) {
        if (ids[i] == old_focus) { cur_idx = (ssize_t)i; break; }
    }
    if (cur_idx < 0) {
        next_focus = backward ? ids[count - 1] : ids[0];
    } else if (backward) {
        next_focus = ids[(size_t)(cur_idx == 0 ? (ssize_t)count - 1 : cur_idx - 1)];
    } else {
        next_focus = ids[(size_t)((size_t)(cur_idx + 1) % count)];
    }

    uint32_t gen = host_frame_generation(app);
    app->inter.focus_id = next_focus;
    app->focus_visible = true;

    if (old_focus != next_focus) {
        host_im_sync_focus(app, old_focus, next_focus);
        LpElementEvent ev = { .kind = LP_EVENT_BLUR };
        if (old_focus >= 0) host_send_element_event(app, (uint32_t)old_focus, gen, &ev);
        ev.kind = LP_EVENT_FOCUS;
        if (next_focus >= 0) host_send_element_event(app, (uint32_t)next_focus, gen, &ev);
        host_process_queued_work(app, false);
    }

    if (!app->cfg.headless) {
        if (!host_native_input_focus_node(app, next_focus) && app->drawing_area) {
            app->native_inputs_syncing_focus = true;
            gtk_widget_grab_focus(app->drawing_area);
            app->native_inputs_syncing_focus = false;
        }
    }
    host_im_update_cursor_location(app);
    host_a11y_sync_focus(app);
    host_mark_layout_dirty(app);
    host_relayout_and_redraw(app);
    return true;
}
