/*
 * Lakeport Desktop (Linux C11) — Redacting GTK4 Accessible Surface for Password Inputs
 *
 * Security rationale (pinned against installed GTK 4.14.5):
 *   - Bare `GtkText` with a visible accessible role leaks the raw UTF-8 password buffer over
 *     AT-SPI2 `Text.GetText` because `gtk_text_accessible_text_get_contents()` reads
 *     `gtk_editable_get_text()` without checking `gtk_text_get_visibility()`.
 *   - Any widget implementing `GtkEditable` on GTK 4.14.5 also connects raw plaintext
 *     `insert-text`/`delete-text` AT-SPI2 `object:text-changed` signals (`gtkatspitext.c`)
 *     and exposes `org.a11y.atspi.EditableText` (`CopyText`/`CutText` via
 *     `gtk_editable_get_chars()`, bypassing `visibility=FALSE`).
 *   - `GtkPasswordEntry` is final (non-derivable) and implements `GtkEditable`, so it cannot
 *     suppress those GTK 4.14.5 AT-SPI2 leaks. `ATSPI_ROLE_PASSWORD_TEXT` is hardcoded solely
 *     to `GTK_IS_PASSWORD_ENTRY()` in `gtkatspiutils.c`, and GTK 4.14 has no
 *     `GTK_ACCESSIBLE_ROLE_PASSWORD` enum value.
 *
 * Mitigation using strictly public GTK 4.10/4.14 APIs:
 *   - `LpPasswordSurface` subclasses `GtkWidget` with `GTK_ACCESSIBLE_ROLE_TEXT_BOX` and
 *     implements `GtkAccessible` + `GtkAccessibleText` WITHOUT implementing `GtkEditable`.
 *   - It hosts an internal `GtkText` with `accessible-role = GTK_ACCESSIBLE_ROLE_NONE` and
 *     `visibility = FALSE` for normal keyboard editing, selection, IME, and rendering.
 *   - `GtkAccessibleInterface::get_first_accessible_child` returns `NULL`, preventing both
 *     child traversal and `Component.GetAccessibleAtPoint` from realizing or returning the
 *     internal `GtkText` AT-SPI2 object.
 *   - `GtkAccessibleInterface::get_platform_state` delegates `FOCUSABLE` and `FOCUSED` to the
 *     internal `GtkText`; GTK4's `gtk_accessible_platform_changed()` propagates focus changes
 *     from `ROLE_NONE` children to their accessible parent automatically.
 *   - `GtkAccessibleTextInterface` serves only UTF-8 bullets (U+2022) matching codepoint
 *     counts for `get_contents`, `get_contents_at`, and `gtk_accessible_text_update_contents`,
 *     never reading or forwarding plaintext characters. Empty NULL-terminated attribute arrays
 *     are returned from `get_attributes` / `get_default_attributes` to avoid GTK 4.14.5's
 *     NULL-GStrv dereference in `gtkatspitext.c`.
 */

#define LP_TYPE_PASSWORD_SURFACE (lp_password_surface_get_type())
#define LP_PASSWORD_SURFACE(obj) \
    (G_TYPE_CHECK_INSTANCE_CAST((obj), LP_TYPE_PASSWORD_SURFACE, LpPasswordSurface))
#define LP_IS_PASSWORD_SURFACE(obj) \
    (G_TYPE_CHECK_INSTANCE_TYPE((obj), LP_TYPE_PASSWORD_SURFACE))

typedef struct _LpPasswordSurface LpPasswordSurface;
typedef struct _LpPasswordSurfaceClass LpPasswordSurfaceClass;

struct _LpPasswordSurface {
    GtkWidget       parent_instance;
    GtkWidget      *text;                /* Internal GtkText (ROLE_NONE, visibility=FALSE) */
    GtkEntryBuffer *buffer;              /* Owned ref to text's GtkEntryBuffer */
    gboolean        override_len_active; /* Active only during pre-delete REMOVE notification */
    unsigned int    override_char_len;
};

struct _LpPasswordSurfaceClass {
    GtkWidgetClass parent_class;
};

GType lp_password_surface_get_type(void);

static GtkAccessibleInterface *lp_password_surface_parent_accessible_iface = NULL;

static void lp_password_surface_accessible_init(GtkAccessibleInterface *iface);
#if GTK_CHECK_VERSION(4, 14, 0)
static void lp_password_surface_accessible_text_init(GtkAccessibleTextInterface *iface);
#endif

#if GTK_CHECK_VERSION(4, 14, 0)
G_DEFINE_TYPE_WITH_CODE(LpPasswordSurface, lp_password_surface, GTK_TYPE_WIDGET,
                        G_IMPLEMENT_INTERFACE(GTK_TYPE_ACCESSIBLE, lp_password_surface_accessible_init)
                        G_IMPLEMENT_INTERFACE(GTK_TYPE_ACCESSIBLE_TEXT, lp_password_surface_accessible_text_init))
#else
G_DEFINE_TYPE_WITH_CODE(LpPasswordSurface, lp_password_surface, GTK_TYPE_WIDGET,
                        G_IMPLEMENT_INTERFACE(GTK_TYPE_ACCESSIBLE, lp_password_surface_accessible_init))
#endif

#if GTK_CHECK_VERSION(4, 14, 0)
static unsigned int lp_password_surface_char_len(LpPasswordSurface *self) {
    if (!self) return 0u;
    if (self->override_len_active) return self->override_char_len;
    if (!self->buffer) return 0u;
    return (unsigned int)gtk_entry_buffer_get_length(self->buffer);
}

static GBytes *lp_password_surface_make_bullets(unsigned int count) {
    /* UTF-8 bullet U+2022 = E2 80 A2 (3 bytes per code point) + trailing NUL. */
    const unsigned int max_count = ((unsigned int)G_MAXINT - 1u) / 3u;
    if (count > max_count) count = max_count;
    gsize byte_len = (gsize)count * 3u;
    char *buf = g_malloc(byte_len + 1u);
    for (unsigned int i = 0u; i < count; i++) {
        buf[(gsize)i * 3u + 0u] = '\xE2';
        buf[(gsize)i * 3u + 1u] = '\x80';
        buf[(gsize)i * 3u + 2u] = '\xA2';
    }
    buf[byte_len] = '\0';
    return g_bytes_new_take(buf, byte_len + 1u);
}

static GBytes *lp_password_surface_get_contents(GtkAccessibleText *accessible,
                                                unsigned int start,
                                                unsigned int end) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(accessible);
    unsigned int len = lp_password_surface_char_len(self);
    if (start > len) start = len;
    if (end > len) end = len;
    if (end <= start) return lp_password_surface_make_bullets(0u);
    return lp_password_surface_make_bullets(end - start);
}

static GBytes *lp_password_surface_get_contents_at(GtkAccessibleText *accessible,
                                                   unsigned int offset,
                                                   GtkAccessibleTextGranularity granularity,
                                                   unsigned int *start,
                                                   unsigned int *end) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(accessible);
    unsigned int len = lp_password_surface_char_len(self);
    if (len == 0u || offset >= len) {
        if (start) *start = len;
        if (end) *end = len;
        return lp_password_surface_make_bullets(0u);
    }
    if (granularity == GTK_ACCESSIBLE_TEXT_GRANULARITY_CHARACTER) {
        if (start) *start = offset;
        if (end) *end = offset + 1u;
        return lp_password_surface_make_bullets(1u);
    }
    /* WORD / SENTENCE / LINE / PARAGRAPH: treat masked buffer as a single opaque token
     * so word/whitespace boundaries inside the secret are never leaked. */
    if (start) *start = 0u;
    if (end) *end = len;
    return lp_password_surface_make_bullets(len);
}

static unsigned int lp_password_surface_get_caret_position(GtkAccessibleText *accessible) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(accessible);
    if (!self || !self->text) return 0u;
    int pos = gtk_editable_get_position(GTK_EDITABLE(self->text));
    return pos > 0 ? (unsigned int)pos : 0u;
}

static gboolean lp_password_surface_get_selection(GtkAccessibleText *accessible,
                                                  gsize *n_ranges,
                                                  GtkAccessibleTextRange **ranges) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(accessible);
    int s = 0, e = 0;
    if (!self || !self->text ||
        !gtk_editable_get_selection_bounds(GTK_EDITABLE(self->text), &s, &e)) {
        if (n_ranges) *n_ranges = 0u;
        if (ranges) *ranges = NULL;
        return FALSE;
    }
    if (e < s) {
        int tmp = s;
        s = e;
        e = tmp;
    }
    if (s < 0) s = 0;
    if (e <= s) {
        if (n_ranges) *n_ranges = 0u;
        if (ranges) *ranges = NULL;
        return FALSE;
    }
    if (n_ranges) *n_ranges = 1u;
    if (ranges) {
        *ranges = g_new(GtkAccessibleTextRange, 1);
        (*ranges)[0].start = (gsize)s;
        (*ranges)[0].length = (gsize)(e - s);
    }
    return TRUE;
}

static gboolean lp_password_surface_get_attributes(GtkAccessibleText *accessible,
                                                   unsigned int offset,
                                                   gsize *n_ranges,
                                                   GtkAccessibleTextRange **ranges,
                                                   char ***attribute_names,
                                                   char ***attribute_values) {
    (void)accessible;
    (void)offset;
    if (n_ranges) *n_ranges = 0u;
    if (ranges) *ranges = NULL;
    /* Return TRUE with non-NULL empty strvs so GTK 4.14.5 GetAttributeValue never
     * dereferences NULL and gtk_accessible_text_get_attributes_run always frees them. */
    if (attribute_names) *attribute_names = g_new0(char *, 1);
    if (attribute_values) *attribute_values = g_new0(char *, 1);
    return TRUE;
}

static void lp_password_surface_get_default_attributes(GtkAccessibleText *accessible,
                                                       char ***attribute_names,
                                                       char ***attribute_values) {
    (void)accessible;
    if (attribute_names) *attribute_names = g_new0(char *, 1);
    if (attribute_values) *attribute_values = g_new0(char *, 1);
}

static void lp_password_surface_accessible_text_init(GtkAccessibleTextInterface *iface) {
    iface->get_contents = lp_password_surface_get_contents;
    iface->get_contents_at = lp_password_surface_get_contents_at;
    iface->get_caret_position = lp_password_surface_get_caret_position;
    iface->get_selection = lp_password_surface_get_selection;
    iface->get_attributes = lp_password_surface_get_attributes;
    iface->get_default_attributes = lp_password_surface_get_default_attributes;
}

static void lp_password_surface_on_buf_inserted(GtkEntryBuffer *buf,
                                                guint position,
                                                const char *chars,
                                                guint n_chars,
                                                gpointer user_data) {
    (void)buf;
    (void)chars; /* Never read or forward plaintext characters. */
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self || n_chars == 0u) return;
    unsigned int cur_len = lp_password_surface_char_len(self);
    unsigned int end = (position <= G_MAXUINT - n_chars) ? (position + n_chars) : G_MAXUINT;
    if (end > cur_len) end = cur_len;
    if (end <= position) return;
    gtk_accessible_text_update_contents(GTK_ACCESSIBLE_TEXT(self),
                                        GTK_ACCESSIBLE_TEXT_CONTENT_CHANGE_INSERT,
                                        position,
                                        end);
}

static void lp_password_surface_on_buf_deleted(GtkEntryBuffer *buf,
                                               guint position,
                                               guint n_chars,
                                               gpointer user_data) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self || n_chars == 0u) return;
    unsigned int cur_len = (unsigned int)gtk_entry_buffer_get_length(buf);
    unsigned int prev_len = (cur_len <= G_MAXUINT - n_chars) ? (cur_len + n_chars) : G_MAXUINT;
    unsigned int end = (position <= G_MAXUINT - n_chars) ? (position + n_chars) : G_MAXUINT;
    if (end > prev_len) end = prev_len;
    if (end <= position) return;
    self->override_len_active = TRUE;
    self->override_char_len = prev_len;
    gtk_accessible_text_update_contents(GTK_ACCESSIBLE_TEXT(self),
                                        GTK_ACCESSIBLE_TEXT_CONTENT_CHANGE_REMOVE,
                                        position,
                                        end);
    self->override_len_active = FALSE;
}

static void lp_password_surface_on_notify_cursor(GObject *obj,
                                                 GParamSpec *pspec,
                                                 gpointer user_data) {
    (void)obj;
    (void)pspec;
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self) return;
    gtk_accessible_text_update_caret_position(GTK_ACCESSIBLE_TEXT(self));
}

static void lp_password_surface_on_notify_selection(GObject *obj,
                                                    GParamSpec *pspec,
                                                    gpointer user_data) {
    (void)obj;
    (void)pspec;
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self) return;
    gtk_accessible_text_update_selection_bound(GTK_ACCESSIBLE_TEXT(self));
}
#endif /* GTK_CHECK_VERSION(4, 14, 0) */

static GtkAccessible *lp_password_surface_get_first_accessible_child(GtkAccessible *accessible) {
    (void)accessible;
    /* Hide the internal GtkText editing delegate from AT-SPI2 child enumeration and
     * Component.GetAccessibleAtPoint hit-testing so its raw buffer is never reachable. */
    return NULL;
}

static gboolean lp_password_surface_get_platform_state(GtkAccessible *accessible,
                                                       GtkAccessiblePlatformState state) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(accessible);
    if (state == GTK_ACCESSIBLE_PLATFORM_STATE_FOCUSABLE) {
        return (self && self->text) ? gtk_widget_get_focusable(self->text) : FALSE;
    }
    if (state == GTK_ACCESSIBLE_PLATFORM_STATE_FOCUSED) {
        return (self && self->text) ? gtk_widget_has_focus(self->text) : FALSE;
    }
    if (lp_password_surface_parent_accessible_iface &&
        lp_password_surface_parent_accessible_iface->get_platform_state) {
        return lp_password_surface_parent_accessible_iface->get_platform_state(accessible, state);
    }
    return FALSE;
}

static void lp_password_surface_accessible_init(GtkAccessibleInterface *iface) {
    lp_password_surface_parent_accessible_iface = g_type_interface_peek_parent(iface);
    iface->get_first_accessible_child = lp_password_surface_get_first_accessible_child;
    iface->get_platform_state = lp_password_surface_get_platform_state;
}

static void lp_password_surface_measure(GtkWidget *widget,
                                        GtkOrientation orientation,
                                        int for_size,
                                        int *minimum,
                                        int *natural,
                                        int *minimum_baseline,
                                        int *natural_baseline) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(widget);
    if (self->text && gtk_widget_should_layout(self->text)) {
        gtk_widget_measure(self->text, orientation, for_size,
                           minimum, natural, minimum_baseline, natural_baseline);
    } else {
        *minimum = 0;
        *natural = 0;
        *minimum_baseline = -1;
        *natural_baseline = -1;
    }
}

static void lp_password_surface_size_allocate(GtkWidget *widget,
                                              int width,
                                              int height,
                                              int baseline) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(widget);
    if (self->text && gtk_widget_should_layout(self->text)) {
        gtk_widget_allocate(self->text, width, height, baseline, NULL);
    }
}

static gboolean lp_password_surface_grab_focus(GtkWidget *widget) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(widget);
    if (self->text) {
        return gtk_widget_grab_focus(self->text);
    }
    return FALSE;
}

static void lp_password_surface_dispose(GObject *object) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(object);
    self->override_len_active = FALSE;
    if (self->buffer) {
        GtkEntryBuffer *buf = self->buffer;
        self->buffer = NULL;
        g_signal_handlers_disconnect_by_data(buf, self);
        g_object_unref(buf);
    }
    if (self->text) {
        GtkWidget *child = self->text;
        self->text = NULL;
        g_signal_handlers_disconnect_by_data(child, self);
        gtk_widget_unparent(child);
    }
    G_OBJECT_CLASS(lp_password_surface_parent_class)->dispose(object);
}

static void lp_password_surface_class_init(LpPasswordSurfaceClass *klass) {
    GObjectClass *object_class = G_OBJECT_CLASS(klass);
    GtkWidgetClass *widget_class = GTK_WIDGET_CLASS(klass);

    object_class->dispose = lp_password_surface_dispose;
    widget_class->measure = lp_password_surface_measure;
    widget_class->size_allocate = lp_password_surface_size_allocate;
    widget_class->grab_focus = lp_password_surface_grab_focus;

    gtk_widget_class_set_css_name(widget_class, "lp-password-surface");
    gtk_widget_class_set_accessible_role(widget_class, GTK_ACCESSIBLE_ROLE_TEXT_BOX);
}

static void lp_password_surface_init(LpPasswordSurface *self) {
    gtk_widget_set_focusable(GTK_WIDGET(self), FALSE);

    self->text = GTK_WIDGET(g_object_new(GTK_TYPE_TEXT,
                                         "accessible-role", GTK_ACCESSIBLE_ROLE_NONE,
                                         NULL));
    gtk_text_set_visibility(GTK_TEXT(self->text), FALSE);
    gtk_text_set_propagate_text_width(GTK_TEXT(self->text), FALSE);
    gtk_widget_set_parent(self->text, GTK_WIDGET(self));

    GtkEntryBuffer *buf = gtk_text_get_buffer(GTK_TEXT(self->text));
    if (buf) {
        self->buffer = g_object_ref(buf);
#if GTK_CHECK_VERSION(4, 14, 0)
        g_signal_connect(self->buffer, "inserted-text",
                         G_CALLBACK(lp_password_surface_on_buf_inserted), self);
        g_signal_connect(self->buffer, "deleted-text",
                         G_CALLBACK(lp_password_surface_on_buf_deleted), self);
#endif
    }
#if GTK_CHECK_VERSION(4, 14, 0)
    g_signal_connect(self->text, "notify::cursor-position",
                     G_CALLBACK(lp_password_surface_on_notify_cursor), self);
    g_signal_connect(self->text, "notify::selection-bound",
                     G_CALLBACK(lp_password_surface_on_notify_selection), self);
#endif
}

static GtkWidget *lp_password_surface_new(void) {
    return GTK_WIDGET(g_object_new(LP_TYPE_PASSWORD_SURFACE, NULL));
}

static GtkWidget *lp_password_surface_get_text(LpPasswordSurface *self) {
    return self ? self->text : NULL;
}
