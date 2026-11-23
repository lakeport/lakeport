/*
 * Lakeport Desktop (Linux C11) — Zero-GtkText Redacting GTK4 Accessible Surface for Password Inputs
 *
 * Security rationale (verified live against installed Ubuntu 24.04 GTK 4.14.5 + AT-SPI2):
 *   - Bare `GtkText` with a visible accessible role leaks the raw UTF-8 password buffer over
 *     AT-SPI2 `Text.GetText` because `gtk_text_accessible_text_get_contents()` reads
 *     `gtk_editable_get_text()` without checking `gtk_text_get_visibility()`.
 *   - Even an internal `GtkText` child with `accessible-role = GTK_ACCESSIBLE_ROLE_NONE` and
 *     hidden from `get_first_accessible_child()` STILL has its `GtkAtSpiContext` realized by
 *     GTK 4.14.5 during focus/edit and broadcasts every raw plaintext character over AT-SPI2
 *     `object:text-changed:insert` and `object:text-changed:delete` (verified empirically on
 *     the live private AT-SPI2 bus).
 *   - Any widget implementing `GtkEditable` on GTK 4.14.5 also connects raw plaintext
 *     `insert-text`/`delete-text` AT-SPI2 signals (`gtkatspitext.c`) and exposes
 *     `org.a11y.atspi.EditableText` (`CopyText`/`CutText` bypassing `visibility=FALSE`).
 *   - `GtkPasswordEntry` is final (non-derivable) and implements `GtkEditable`, and
 *     `ATSPI_ROLE_PASSWORD_TEXT` is hardcoded solely to `GTK_IS_PASSWORD_ENTRY()` in
 *     `gtkatspiutils.c` (GTK 4.14 has no `GTK_ACCESSIBLE_ROLE_PASSWORD` enum value).
 *
 * Mitigation using strictly public GTK 4.10/4.14 APIs:
 *   - `LpPasswordSurface` subclasses `GtkWidget` directly with `GTK_ACCESSIBLE_ROLE_TEXT_BOX`
 *     (plus public `GTK_ACCESSIBLE_PROPERTY_ROLE_DESCRIPTION = "password text"`), implements
 *     `GtkAccessible` + `GtkAccessibleText`, does NOT implement `GtkEditable`, and owns ZERO
 *     child `GtkText` widgets.
 *   - Plaintext UTF-8 bytes live solely inside a private C buffer on `LpPasswordSurface`
 *     (zero-scrubbed before release) and are NEVER passed to `GtkText`, `GtkEntryBuffer`,
 *     `PangoLayout`, AT-SPI2, IME surrounding-text queries, or clipboard copy/cut.
 *   - Keyboard input & IME composition use `GtkEventControllerKey` + `GtkIMMulticontext`
 *     (`GTK_INPUT_PURPOSE_PASSWORD`, no surrounding-text exposure); paste reads `GdkClipboard`
 *     asynchronously with a `GCancellable`; copy/cut are explicitly refused.
 *   - `GtkAccessibleTextInterface` serves only UTF-8 bullets (U+2022) matching codepoint
 *     counts for `get_contents`, `get_contents_at`, and `gtk_accessible_text_update_contents`.
 */

#define LP_TYPE_PASSWORD_SURFACE (lp_password_surface_get_type())
#define LP_PASSWORD_SURFACE(obj) \
    (G_TYPE_CHECK_INSTANCE_CAST((obj), LP_TYPE_PASSWORD_SURFACE, LpPasswordSurface))
#define LP_IS_PASSWORD_SURFACE(obj) \
    (G_TYPE_CHECK_INSTANCE_TYPE((obj), LP_TYPE_PASSWORD_SURFACE))

typedef struct _LpPasswordSurface LpPasswordSurface;
typedef struct _LpPasswordSurfaceClass LpPasswordSurfaceClass;

enum {
    LP_PW_SIG_CHANGED = 0,
    LP_PW_SIG_ACTIVATE,
    LP_PW_SIG_LAST
};

static guint lp_pw_signals[LP_PW_SIG_LAST] = {0};

struct _LpPasswordSurface {
    GtkWidget      parent_instance;
    char          *secret;              /* Private UTF-8 plaintext (NEVER exposed to GTK/AT-SPI) */
    size_t         secret_bytes;
    size_t         secret_cap;
    unsigned int   char_len;            /* Exact UTF-8 codepoint count */
    unsigned int   caret;               /* Caret offset in UTF-8 codepoints [0..char_len] */
    unsigned int   sel_bound;           /* Selection anchor in codepoints [0..char_len] */
    gboolean       editable;            /* FALSE when readOnly */
    char          *placeholder;         /* Optional placeholder text */
    GtkIMContext  *im_context;          /* Public GtkIMMulticontext (PASSWORD purpose) */
    unsigned int   preedit_chars;       /* Active IME preedit codepoint count (drawn as bullets) */
    gboolean       override_len_active; /* Active only during REMOVE notification */
    unsigned int   override_char_len;
    int            scroll_x;            /* Horizontal pixel scroll offset */
    gboolean       dragging;
    unsigned int   drag_anchor;
    GCancellable  *paste_cancellable;
    uint64_t       paste_epoch;
    gboolean       unrooted;
    gboolean       resetting_im;
    gboolean       has_caret_color;
    uint32_t       caret_color_argb;
    gboolean       disposed;
};

typedef struct {
    LpPasswordSurface *self;
    GCancellable      *cancellable;
    uint64_t           epoch;
} LpPasswordPasteReq;

struct _LpPasswordSurfaceClass {
    GtkWidgetClass parent_class;
};

GType lp_password_surface_get_type(void);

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

static void lp_password_secure_zero(void *ptr, size_t n) {
    if (!ptr || n == 0u) return;
    volatile unsigned char *p = (volatile unsigned char *)ptr;
    while (n--) *p++ = 0u;
}

static size_t lp_password_char_to_byte(const char *s, size_t bytes, unsigned int char_idx) {
    if (!s || bytes == 0u || char_idx == 0u) return 0u;
    const char *p = s;
    const char *end = s + bytes;
    unsigned int i = 0u;
    while (p < end && i < char_idx) {
        const char *next = g_utf8_find_next_char(p, end);
        if (!next || next <= p) {
            p++;
        } else {
            p = next;
        }
        i++;
    }
    return (size_t)(p - s);
}

static gboolean lp_password_ensure_cap(LpPasswordSurface *self, size_t needed_bytes) {
    if (!self || needed_bytes >= SIZE_MAX) return FALSE;
    size_t want = needed_bytes + 1u;
    if (want <= self->secret_cap && self->secret != NULL) return TRUE;
    size_t nc = self->secret_cap ? self->secret_cap : 64u;
    while (nc < want) {
        if (nc > (SIZE_MAX / 2u)) {
            nc = want;
            break;
        }
        nc *= 2u;
    }
    char *nb = (char *)g_malloc(nc);
    if (!nb) return FALSE;
    if (self->secret && self->secret_bytes > 0u) {
        memcpy(nb, self->secret, self->secret_bytes);
    }
    nb[self->secret_bytes] = '\0';
    if (self->secret) {
        lp_password_secure_zero(self->secret, self->secret_cap);
        g_free(self->secret);
    }
    self->secret = nb;
    self->secret_cap = nc;
    return TRUE;
}

static char *lp_password_make_bullets_str(unsigned int count, size_t *out_bytes) {
    const unsigned int max_count = ((unsigned int)G_MAXINT - 1u) / 3u;
    if (count > max_count) count = max_count;
    size_t byte_len = (size_t)count * 3u;
    char *buf = (char *)g_malloc(byte_len + 1u);
    for (unsigned int i = 0u; i < count; i++) {
        buf[(size_t)i * 3u + 0u] = '\xE2';
        buf[(size_t)i * 3u + 1u] = '\x80';
        buf[(size_t)i * 3u + 2u] = '\xA2';
    }
    buf[byte_len] = '\0';
    if (out_bytes) *out_bytes = byte_len;
    return buf;
}

#if GTK_CHECK_VERSION(4, 14, 0)
static unsigned int lp_password_surface_char_len(LpPasswordSurface *self) {
    if (!self) return 0u;
    if (self->override_len_active) return self->override_char_len;
    return self->char_len;
}

static GBytes *lp_password_surface_make_bullets(unsigned int count) {
    size_t byte_len = 0u;
    char *buf = lp_password_make_bullets_str(count, &byte_len);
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
    /* WORD / SENTENCE / LINE / PARAGRAPH: treat masked buffer as one opaque token
     * so word/whitespace boundaries inside the secret are never leaked. */
    if (start) *start = 0u;
    if (end) *end = len;
    return lp_password_surface_make_bullets(len);
}

static unsigned int lp_password_surface_get_caret_position(GtkAccessibleText *accessible) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(accessible);
    if (!self) return 0u;
    return self->caret <= self->char_len ? self->caret : self->char_len;
}

static gboolean lp_password_surface_get_selection(GtkAccessibleText *accessible,
                                                  gsize *n_ranges,
                                                  GtkAccessibleTextRange **ranges) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(accessible);
    if (!self || self->caret == self->sel_bound) {
        if (n_ranges) *n_ranges = 0u;
        if (ranges) *ranges = NULL;
        return FALSE;
    }
    unsigned int s = self->caret < self->sel_bound ? self->caret : self->sel_bound;
    unsigned int e = self->caret < self->sel_bound ? self->sel_bound : self->caret;
    if (s > self->char_len) s = self->char_len;
    if (e > self->char_len) e = self->char_len;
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
#endif /* GTK_CHECK_VERSION(4, 14, 0) */

static GtkAccessible *lp_password_surface_get_first_accessible_child(GtkAccessible *accessible) {
    (void)accessible;
    return NULL;
}

static void lp_password_surface_accessible_init(GtkAccessibleInterface *iface) {
    iface->get_first_accessible_child = lp_password_surface_get_first_accessible_child;
}

static void lp_password_notify_caret_selection(LpPasswordSurface *self) {
#if GTK_CHECK_VERSION(4, 14, 0)
    if (!self || self->disposed) return;
    gtk_accessible_text_update_caret_position(GTK_ACCESSIBLE_TEXT(self));
    gtk_accessible_text_update_selection_bound(GTK_ACCESSIBLE_TEXT(self));
#else
    (void)self;
#endif
}

static void lp_password_update_im_cursor(LpPasswordSurface *self) {
    if (!self || self->disposed || !self->im_context) return;
    int w = gtk_widget_get_width(GTK_WIDGET(self));
    int h = gtk_widget_get_height(GTK_WIDGET(self));
    GdkRectangle area = { .x = 0, .y = 0, .width = 1, .height = h > 0 ? h : 16 };
    if (self->char_len > 0u) {
        size_t bbytes = 0u;
        char *bullets = lp_password_make_bullets_str(self->char_len, &bbytes);
        PangoLayout *layout = gtk_widget_create_pango_layout(GTK_WIDGET(self), bullets);
        unsigned int c = self->caret <= self->char_len ? self->caret : self->char_len;
        PangoRectangle strong = {0};
        pango_layout_get_cursor_pos(layout, (int)(c * 3u), &strong, NULL);
        int cx = PANGO_PIXELS(strong.x) - self->scroll_x;
        if (cx < 0) cx = 0;
        if (w > 0 && cx > w) cx = w;
        area.x = cx;
        g_object_unref(layout);
        g_free(bullets);
    }
    gtk_im_context_set_cursor_location(self->im_context, &area);
}

static void lp_password_emit_changed_safe(LpPasswordSurface *self) {
    if (!self || self->disposed) return;
    g_object_ref(self);
    g_signal_emit(self, lp_pw_signals[LP_PW_SIG_CHANGED], 0);
    g_object_unref(self);
}

static void lp_password_emit_activate_safe(LpPasswordSurface *self) {
    if (!self || self->disposed) return;
    g_object_ref(self);
    g_signal_emit(self, lp_pw_signals[LP_PW_SIG_ACTIVATE], 0);
    g_object_unref(self);
}

static void lp_password_cancel_pending_paste(LpPasswordSurface *self) {
    if (!self) return;
    self->paste_epoch++;
    if (self->paste_cancellable) {
        g_cancellable_cancel(self->paste_cancellable);
        g_object_unref(self->paste_cancellable);
        self->paste_cancellable = NULL;
    }
}

static void lp_password_reset_im_safe(LpPasswordSurface *self) {
    if (!self || self->disposed) return;
    g_object_ref(self);
    if (self->im_context && !self->resetting_im) {
        self->resetting_im = TRUE;
        gtk_im_context_reset(self->im_context);
        self->resetting_im = FALSE;
    }
    if (!self->disposed && self->preedit_chars != 0u) {
        self->preedit_chars = 0u;
        gtk_widget_queue_draw(GTK_WIDGET(self));
    }
    g_object_unref(self);
}

static gboolean lp_password_delete_range_internal(LpPasswordSurface *self,
                                                  unsigned int start,
                                                  unsigned int end,
                                                  gboolean emit_changed) {
    if (!self || self->disposed) return FALSE;
    if (start > self->char_len) start = self->char_len;
    if (end > self->char_len) end = self->char_len;
    if (end <= start) return FALSE;

    lp_password_cancel_pending_paste(self);
    unsigned int prev_len = self->char_len;
    size_t b0 = lp_password_char_to_byte(self->secret, self->secret_bytes, start);
    size_t b1 = lp_password_char_to_byte(self->secret, self->secret_bytes, end);
    if (b1 > self->secret_bytes) b1 = self->secret_bytes;
    if (b0 > b1) b0 = b1;
    size_t tail = self->secret_bytes - b1;
    if (tail > 0u) {
        memmove(self->secret + b0, self->secret + b1, tail);
    }
    size_t new_bytes = b0 + tail;
    if (self->secret_bytes > new_bytes) {
        lp_password_secure_zero(self->secret + new_bytes, self->secret_bytes - new_bytes);
    }
    self->secret_bytes = new_bytes;
    self->secret[new_bytes] = '\0';
    self->char_len = prev_len - (end - start);
    self->caret = start;
    self->sel_bound = start;
    if (self->drag_anchor > self->char_len) self->drag_anchor = self->char_len;
    if (self->char_len == 0u) self->dragging = FALSE;

#if GTK_CHECK_VERSION(4, 14, 0)
    self->override_len_active = TRUE;
    self->override_char_len = prev_len;
    gtk_accessible_text_update_contents(GTK_ACCESSIBLE_TEXT(self),
                                        GTK_ACCESSIBLE_TEXT_CONTENT_CHANGE_REMOVE,
                                        start, end);
    self->override_len_active = FALSE;
#endif
    lp_password_notify_caret_selection(self);
    lp_password_update_im_cursor(self);
    gtk_widget_queue_draw(GTK_WIDGET(self));
    if (emit_changed) lp_password_emit_changed_safe(self);
    return TRUE;
}

static gboolean lp_password_insert_at_internal(LpPasswordSurface *self,
                                               unsigned int pos,
                                               const char *utf8,
                                               gboolean strip_newlines,
                                               gboolean emit_changed) {
    if (!self || self->disposed || !utf8 || !*utf8) return FALSE;
    if (pos > self->char_len) pos = self->char_len;

    const char *src = utf8;
    char *cleaned = NULL;
    size_t in_bytes = strlen(utf8);
    if (!g_utf8_validate(utf8, (gssize)in_bytes, NULL)) {
        cleaned = g_utf8_make_valid(utf8, (gssize)in_bytes);
        src = cleaned;
        in_bytes = strlen(src);
    }
    if (strip_newlines && (memchr(src, '\n', in_bytes) || memchr(src, '\r', in_bytes))) {
        char *stripped = (char *)g_malloc(in_bytes + 1u);
        size_t out_i = 0u;
        for (size_t i = 0u; i < in_bytes; i++) {
            if (src[i] != '\n' && src[i] != '\r') stripped[out_i++] = src[i];
        }
        stripped[out_i] = '\0';
        if (cleaned) {
            lp_password_secure_zero(cleaned, strlen(cleaned));
            g_free(cleaned);
        }
        cleaned = stripped;
        src = cleaned;
        in_bytes = out_i;
    }
    /* Copy aliased input before secret reallocation/memmove to avoid UAF/overlap UB. */
    if (!cleaned && self->secret && self->secret_cap > 0u &&
        src >= self->secret && src < self->secret + self->secret_cap) {
        cleaned = (char *)g_malloc(in_bytes + 1u);
        memcpy(cleaned, src, in_bytes);
        cleaned[in_bytes] = '\0';
        src = cleaned;
    }
    if (in_bytes == 0u) {
        if (cleaned) g_free(cleaned);
        return FALSE;
    }
    glong n_chars_l = g_utf8_strlen(src, (gssize)in_bytes);
    unsigned int n_chars = n_chars_l > 0 ? (unsigned int)n_chars_l : 0u;
    const unsigned int max_count = ((unsigned int)G_MAXINT - 1u) / 3u;
    if (n_chars == 0u || n_chars > max_count || self->char_len > max_count - n_chars ||
        in_bytes > SIZE_MAX - self->secret_bytes - 1u) {
        if (cleaned) {
            lp_password_secure_zero(cleaned, in_bytes);
            g_free(cleaned);
        }
        return FALSE;
    }

    if (!lp_password_ensure_cap(self, self->secret_bytes + in_bytes)) {
        if (cleaned) {
            lp_password_secure_zero(cleaned, in_bytes);
            g_free(cleaned);
        }
        return FALSE;
    }

    lp_password_cancel_pending_paste(self);
    size_t bpos = lp_password_char_to_byte(self->secret, self->secret_bytes, pos);
    size_t tail = self->secret_bytes - bpos;
    if (tail > 0u) {
        memmove(self->secret + bpos + in_bytes, self->secret + bpos, tail);
    }
    memcpy(self->secret + bpos, src, in_bytes);
    self->secret_bytes += in_bytes;
    self->secret[self->secret_bytes] = '\0';
    self->char_len += n_chars;
    self->caret = pos + n_chars;
    self->sel_bound = self->caret;

    if (cleaned) {
        lp_password_secure_zero(cleaned, in_bytes);
        g_free(cleaned);
    }

#if GTK_CHECK_VERSION(4, 14, 0)
    gtk_accessible_text_update_contents(GTK_ACCESSIBLE_TEXT(self),
                                        GTK_ACCESSIBLE_TEXT_CONTENT_CHANGE_INSERT,
                                        pos, pos + n_chars);
#endif
    lp_password_notify_caret_selection(self);
    lp_password_update_im_cursor(self);
    gtk_widget_queue_draw(GTK_WIDGET(self));
    if (emit_changed) lp_password_emit_changed_safe(self);
    return TRUE;
}

static void lp_password_replace_selection_and_insert(LpPasswordSurface *self,
                                                     const char *utf8,
                                                     gboolean strip_newlines) {
    if (!self || self->disposed || self->unrooted || !self->editable || !gtk_widget_get_sensitive(GTK_WIDGET(self))) return;
    gboolean changed = FALSE;
    if (self->caret != self->sel_bound) {
        unsigned int s = self->caret < self->sel_bound ? self->caret : self->sel_bound;
        unsigned int e = self->caret < self->sel_bound ? self->sel_bound : self->caret;
        if (lp_password_delete_range_internal(self, s, e, FALSE)) changed = TRUE;
    }
    if (utf8 && *utf8) {
        if (lp_password_insert_at_internal(self, self->caret, utf8, strip_newlines, FALSE)) changed = TRUE;
    }
    if (changed) lp_password_emit_changed_safe(self);
}

static void lp_password_surface_set_caret_internal(LpPasswordSurface *self,
                                                   unsigned int next_caret,
                                                   gboolean extend_selection) {
    if (!self || self->disposed) return;
    if (next_caret > self->char_len) next_caret = self->char_len;
    unsigned int prev_caret = self->caret;
    unsigned int prev_bound = self->sel_bound;
    self->caret = next_caret;
    if (!extend_selection) self->sel_bound = next_caret;
    if (self->caret != prev_caret || self->sel_bound != prev_bound) {
        lp_password_cancel_pending_paste(self);
        lp_password_notify_caret_selection(self);
        lp_password_update_im_cursor(self);
        gtk_widget_queue_draw(GTK_WIDGET(self));
    }
}

/* ---- IME Callbacks --------------------------------------------------------------------------- */

static void lp_password_on_im_commit(GtkIMContext *im, const char *str, gpointer user_data) {
    (void)im;
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self || self->disposed || self->unrooted || self->resetting_im || !str || !*str) return;
    if (!self->editable || !gtk_widget_get_sensitive(GTK_WIDGET(self))) return;
    self->preedit_chars = 0u;
    lp_password_replace_selection_and_insert(self, str, TRUE);
}

static void lp_password_on_im_preedit_changed(GtkIMContext *im, gpointer user_data) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self || self->disposed || self->unrooted) return;
    char *pre = NULL;
    PangoAttrList *attrs = NULL;
    int cursor_pos = 0;
    gtk_im_context_get_preedit_string(im, &pre, &attrs, &cursor_pos);
    unsigned int n = 0u;
    if (pre && *pre && self->editable && gtk_widget_get_sensitive(GTK_WIDGET(self))) {
        glong l = g_utf8_strlen(pre, -1);
        const unsigned int max_count = ((unsigned int)G_MAXINT - 1u) / 3u;
        unsigned int avail = self->char_len < max_count ? (max_count - self->char_len) : 0u;
        if (l > 0) n = (unsigned long)l > (unsigned long)avail ? avail : (unsigned int)l;
    }
    if (pre) {
        lp_password_secure_zero(pre, strlen(pre));
        g_free(pre);
    }
    if (attrs) pango_attr_list_unref(attrs);
    if (self->preedit_chars != n) {
        self->preedit_chars = n;
        gtk_widget_queue_draw(GTK_WIDGET(self));
    }
}

static void lp_password_on_im_preedit_end(GtkIMContext *im, gpointer user_data) {
    (void)im;
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self || self->disposed) return;
    if (self->preedit_chars != 0u) {
        self->preedit_chars = 0u;
        gtk_widget_queue_draw(GTK_WIDGET(self));
    }
}

/* ---- Async Clipboard Paste (Copy/Cut Explicitly Refused) ------------------------------------- */

static void lp_password_on_paste_ready(GObject *source, GAsyncResult *res, gpointer user_data) {
    LpPasswordPasteReq *req = (LpPasswordPasteReq *)user_data;
    LpPasswordSurface *self = req ? req->self : NULL;
    GError *err = NULL;
    char *text = gdk_clipboard_read_text_finish(GDK_CLIPBOARD(source), res, &err);
    if (err) g_error_free(err);
    if (text) {
        if (self && !self->disposed && !self->unrooted &&
            req->epoch == self->paste_epoch &&
            (!req->cancellable || !g_cancellable_is_cancelled(req->cancellable)) &&
            self->editable && gtk_widget_get_sensitive(GTK_WIDGET(self))) {
            lp_password_replace_selection_and_insert(self, text, TRUE);
        }
        lp_password_secure_zero(text, strlen(text));
        g_free(text);
    }
    if (req) {
        if (req->cancellable) g_object_unref(req->cancellable);
        if (req->self) g_object_unref(req->self);
        g_free(req);
    }
}

static void lp_password_trigger_paste(LpPasswordSurface *self) {
    if (!self || self->disposed || self->unrooted || !self->editable || !gtk_widget_get_sensitive(GTK_WIDGET(self))) return;
    GdkDisplay *dpy = gtk_widget_get_display(GTK_WIDGET(self));
    if (!dpy) dpy = gdk_display_get_default();
    if (!dpy) return;
    GdkClipboard *cb = gdk_display_get_clipboard(dpy);
    if (!cb) return;
    lp_password_cancel_pending_paste(self);
    self->paste_cancellable = g_cancellable_new();
    LpPasswordPasteReq *req = g_new0(LpPasswordPasteReq, 1);
    req->self = g_object_ref(self);
    req->cancellable = g_object_ref(self->paste_cancellable);
    req->epoch = self->paste_epoch;
    gdk_clipboard_read_text_async(cb, self->paste_cancellable,
                                  lp_password_on_paste_ready, req);
}

/* ---- Keyboard & Pointer Controllers ---------------------------------------------------------- */

static gboolean lp_password_on_key_pressed(GtkEventControllerKey *ctrl,
                                           guint keyval,
                                           guint keycode,
                                           GdkModifierType state,
                                           gpointer user_data) {
    (void)ctrl;
    (void)keycode;
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self || self->disposed || self->unrooted) return FALSE;

    gboolean mod_ctrl = (state & GDK_CONTROL_MASK) != 0;
    gboolean mod_shift = (state & GDK_SHIFT_MASK) != 0;
    gboolean mod_alt = (state & GDK_ALT_MASK) != 0;
    guint lower = gdk_keyval_to_lower(keyval);

    /* Explicitly refuse Copy and Cut to uphold password clipboard confidentiality. */
    if ((mod_ctrl && !mod_alt && (lower == GDK_KEY_c || lower == GDK_KEY_x)) ||
        (mod_ctrl && keyval == GDK_KEY_Insert) ||
        (mod_shift && keyval == GDK_KEY_Delete)) {
        return TRUE;
    }
    if (mod_ctrl && !mod_alt && lower == GDK_KEY_a) {
        lp_password_cancel_pending_paste(self);
        self->sel_bound = 0u;
        self->caret = self->char_len;
        lp_password_notify_caret_selection(self);
        gtk_widget_queue_draw(GTK_WIDGET(self));
        return TRUE;
    }
    if ((mod_ctrl && !mod_alt && lower == GDK_KEY_v) ||
        (mod_shift && !mod_ctrl && !mod_alt && keyval == GDK_KEY_Insert)) {
        lp_password_trigger_paste(self);
        return TRUE;
    }
    if (keyval == GDK_KEY_Return || keyval == GDK_KEY_KP_Enter) {
        if (!gtk_widget_get_sensitive(GTK_WIDGET(self))) return TRUE;
        lp_password_emit_activate_safe(self);
        return TRUE;
    }
    if (keyval == GDK_KEY_BackSpace) {
        if (!self->editable || !gtk_widget_get_sensitive(GTK_WIDGET(self))) return TRUE;
        if (self->caret != self->sel_bound) {
            unsigned int s = self->caret < self->sel_bound ? self->caret : self->sel_bound;
            unsigned int e = self->caret < self->sel_bound ? self->sel_bound : self->caret;
            lp_password_delete_range_internal(self, s, e, TRUE);
        } else if (self->caret > 0u) {
            unsigned int start = mod_ctrl ? 0u : (self->caret - 1u);
            lp_password_delete_range_internal(self, start, self->caret, TRUE);
        }
        return TRUE;
    }
    if (keyval == GDK_KEY_Delete || keyval == GDK_KEY_KP_Delete) {
        if (!self->editable || !gtk_widget_get_sensitive(GTK_WIDGET(self))) return TRUE;
        if (self->caret != self->sel_bound) {
            unsigned int s = self->caret < self->sel_bound ? self->caret : self->sel_bound;
            unsigned int e = self->caret < self->sel_bound ? self->sel_bound : self->caret;
            lp_password_delete_range_internal(self, s, e, TRUE);
        } else if (self->caret < self->char_len) {
            unsigned int end = mod_ctrl ? self->char_len : (self->caret + 1u);
            lp_password_delete_range_internal(self, self->caret, end, TRUE);
        }
        return TRUE;
    }
    if (keyval == GDK_KEY_Left || keyval == GDK_KEY_KP_Left) {
        unsigned int target = self->caret;
        if (!mod_shift && self->caret != self->sel_bound) {
            target = self->caret < self->sel_bound ? self->caret : self->sel_bound;
        } else if (mod_ctrl) {
            target = 0u;
        } else if (target > 0u) {
            target--;
        }
        lp_password_surface_set_caret_internal(self, target, mod_shift);
        return TRUE;
    }
    if (keyval == GDK_KEY_Right || keyval == GDK_KEY_KP_Right) {
        unsigned int target = self->caret;
        if (!mod_shift && self->caret != self->sel_bound) {
            target = self->caret > self->sel_bound ? self->caret : self->sel_bound;
        } else if (mod_ctrl) {
            target = self->char_len;
        } else if (target < self->char_len) {
            target++;
        }
        lp_password_surface_set_caret_internal(self, target, mod_shift);
        return TRUE;
    }
    if (keyval == GDK_KEY_Home || keyval == GDK_KEY_KP_Home) {
        lp_password_surface_set_caret_internal(self, 0u, mod_shift);
        return TRUE;
    }
    if (keyval == GDK_KEY_End || keyval == GDK_KEY_KP_End) {
        lp_password_surface_set_caret_internal(self, self->char_len, mod_shift);
        return TRUE;
    }
    /* Fallback if IM context did not consume a printable scalar (no Ctrl/Alt/Super). */
    if (!mod_ctrl && !mod_alt && (state & (GDK_SUPER_MASK | GDK_META_MASK)) == 0) {
        guint32 cp = gdk_keyval_to_unicode(keyval);
        if (cp >= 0x20u && cp != 0x7Fu) {
            char utf8[8] = {0};
            int n = g_unichar_to_utf8(cp, utf8);
            if (n > 0) {
                utf8[n] = '\0';
                lp_password_replace_selection_and_insert(self, utf8, TRUE);
                lp_password_secure_zero(utf8, sizeof(utf8));
                return TRUE;
            }
        }
    }
    return FALSE;
}

static unsigned int lp_password_x_to_char_index(LpPasswordSurface *self, double x) {
    if (!self || self->char_len == 0u) return 0u;
    size_t bbytes = 0u;
    char *bullets = lp_password_make_bullets_str(self->char_len, &bbytes);
    PangoLayout *layout = gtk_widget_create_pango_layout(GTK_WIDGET(self), bullets);
    int idx = 0, trailing = 0;
    int px = (int)lround(x) + self->scroll_x;
    if (px < 0) px = 0;
    pango_layout_xy_to_index(layout, px * PANGO_SCALE, 0, &idx, &trailing);
    g_object_unref(layout);
    g_free(bullets);
    unsigned int col = (idx >= 0) ? ((unsigned int)idx / 3u) : 0u;
    if (trailing > 0) col++;
    if (col > self->char_len) col = self->char_len;
    return col;
}

static void lp_password_on_click_pressed(GtkGestureClick *gesture,
                                         int n_press,
                                         double x,
                                         double y,
                                         gpointer user_data) {
    (void)y;
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self || self->disposed || self->unrooted) return;
    g_object_ref(self);
    gtk_widget_grab_focus(GTK_WIDGET(self));
    if (self->disposed || self->unrooted) {
        g_object_unref(self);
        return;
    }
    lp_password_reset_im_safe(self);
    if (self->disposed || self->unrooted) {
        g_object_unref(self);
        return;
    }
    if (n_press >= 2) {
        lp_password_cancel_pending_paste(self);
        self->sel_bound = 0u;
        self->caret = self->char_len;
        self->dragging = FALSE;
        lp_password_notify_caret_selection(self);
        gtk_widget_queue_draw(GTK_WIDGET(self));
        g_object_unref(self);
        return;
    }
    GdkModifierType mods = gtk_event_controller_get_current_event_state(GTK_EVENT_CONTROLLER(gesture));
    unsigned int col = lp_password_x_to_char_index(self, x);
    self->dragging = TRUE;
    self->drag_anchor = (mods & GDK_SHIFT_MASK) ? self->sel_bound : col;
    if (self->drag_anchor > self->char_len) self->drag_anchor = self->char_len;
    lp_password_surface_set_caret_internal(self, col, (mods & GDK_SHIFT_MASK) != 0);
    g_object_unref(self);
}

static void lp_password_on_drag_update(GtkGestureDrag *gesture,
                                       double offset_x,
                                       double offset_y,
                                       gpointer user_data) {
    (void)offset_y;
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self || self->disposed || self->unrooted || !self->dragging) return;
    double sx = 0.0, sy = 0.0;
    if (!gtk_gesture_drag_get_start_point(gesture, &sx, &sy)) return;
    unsigned int col = lp_password_x_to_char_index(self, sx + offset_x);
    unsigned int anchor = self->drag_anchor <= self->char_len ? self->drag_anchor : self->char_len;
    unsigned int prev_caret = self->caret;
    unsigned int prev_bound = self->sel_bound;
    self->sel_bound = anchor;
    self->caret = col <= self->char_len ? col : self->char_len;
    if (self->caret != prev_caret || self->sel_bound != prev_bound) {
        lp_password_cancel_pending_paste(self);
        lp_password_notify_caret_selection(self);
        lp_password_update_im_cursor(self);
        gtk_widget_queue_draw(GTK_WIDGET(self));
    }
}

static void lp_password_on_drag_end(GtkGestureDrag *gesture,
                                    double offset_x,
                                    double offset_y,
                                    gpointer user_data) {
    (void)gesture;
    (void)offset_x;
    (void)offset_y;
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (self) self->dragging = FALSE;
}

static void lp_password_on_notify_has_focus(GObject *obj, GParamSpec *pspec, gpointer user_data) {
    (void)obj;
    (void)pspec;
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self || self->disposed) return;
    if (self->im_context) {
        if (gtk_widget_has_focus(GTK_WIDGET(self)) && !self->unrooted) {
            gtk_im_context_focus_in(self->im_context);
            lp_password_update_im_cursor(self);
        } else {
            lp_password_reset_im_safe(self);
            if (!self->disposed && self->im_context) {
                gtk_im_context_focus_out(self->im_context);
            }
        }
    }
    if (!self->disposed) gtk_widget_queue_draw(GTK_WIDGET(self));
}

static void lp_password_on_notify_sensitive(GObject *obj, GParamSpec *pspec, gpointer user_data) {
    (void)obj;
    (void)pspec;
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(user_data);
    if (!self || self->disposed) return;
    if (!gtk_widget_get_sensitive(GTK_WIDGET(self))) {
        self->dragging = FALSE;
        lp_password_cancel_pending_paste(self);
        lp_password_reset_im_safe(self);
    }
    if (!self->disposed) gtk_widget_queue_draw(GTK_WIDGET(self));
}

/* ---- GtkWidget Virtual Methods (measure, snapshot, dispose) ---------------------------------- */

static void lp_password_surface_measure(GtkWidget *widget,
                                        GtkOrientation orientation,
                                        int for_size,
                                        int *minimum,
                                        int *natural,
                                        int *minimum_baseline,
                                        int *natural_baseline) {
    (void)for_size;
    if (orientation == GTK_ORIENTATION_HORIZONTAL) {
        *minimum = 0;
        *natural = 120;
        *minimum_baseline = -1;
        *natural_baseline = -1;
        return;
    }
    PangoLayout *layout = gtk_widget_create_pango_layout(widget, "\xE2\x80\xA2");
    int w = 0, h = 0;
    pango_layout_get_pixel_size(layout, &w, &h);
    int baseline = PANGO_PIXELS(pango_layout_get_baseline(layout));
    g_object_unref(layout);
    if (h < 14) h = 14;
    *minimum = h;
    *natural = h;
    *minimum_baseline = baseline;
    *natural_baseline = baseline;
}

static void lp_password_surface_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(widget);
    if (!self || self->disposed) return;

    int width = gtk_widget_get_width(widget);
    int height = gtk_widget_get_height(widget);
    if (width <= 0 || height <= 0) return;

    GdkRGBA fg = { 0.06f, 0.09f, 0.16f, 1.0f };
    gtk_widget_get_color(widget, &fg);
    if (!gtk_widget_get_sensitive(widget)) {
        fg.alpha *= 0.55f;
    }

    const unsigned int max_count = ((unsigned int)G_MAXINT - 1u) / 3u;
    unsigned int total_bullets = (self->char_len <= max_count - self->preedit_chars)
                                     ? (self->char_len + self->preedit_chars)
                                     : max_count;
    gboolean show_placeholder = (total_bullets == 0u && self->placeholder && *self->placeholder);

    char *bullets = NULL;
    PangoLayout *layout = NULL;
    if (show_placeholder) {
        layout = gtk_widget_create_pango_layout(widget, self->placeholder);
    } else {
        size_t bbytes = 0u;
        bullets = lp_password_make_bullets_str(total_bullets, &bbytes);
        layout = gtk_widget_create_pango_layout(widget, bullets);
    }

    int text_w = 0, text_h = 0;
    pango_layout_get_pixel_size(layout, &text_w, &text_h);
    float y_off = (height > text_h) ? (float)(height - text_h) * 0.5f : 0.0f;

    /* Compute caret X and adjust horizontal scroll to keep caret visible */
    int caret_px = 0;
    if (!show_placeholder) {
        unsigned int c = self->caret <= self->char_len ? self->caret : self->char_len;
        unsigned int c_disp = (c <= total_bullets - self->preedit_chars)
                                  ? (c + self->preedit_chars)
                                  : total_bullets;
        if (c_disp > total_bullets) c_disp = total_bullets;
        PangoRectangle strong = {0};
        pango_layout_get_cursor_pos(layout, (int)(c_disp * 3u), &strong, NULL);
        caret_px = PANGO_PIXELS(strong.x);
    }
    if (caret_px - self->scroll_x > width - 3) {
        self->scroll_x = caret_px - (width - 3);
    }
    if (caret_px - self->scroll_x < 0) {
        self->scroll_x = caret_px;
    }
    if (text_w <= width - 2 || self->scroll_x < 0) {
        self->scroll_x = 0;
    }

    graphene_rect_t clip_rect = GRAPHENE_RECT_INIT(0.0f, 0.0f, (float)width, (float)height);
    gtk_snapshot_push_clip(snapshot, &clip_rect);

    /* Selection highlight */
    if (!show_placeholder && self->caret != self->sel_bound) {
        unsigned int s = self->caret < self->sel_bound ? self->caret : self->sel_bound;
        unsigned int e = self->caret < self->sel_bound ? self->sel_bound : self->caret;
        if (s > total_bullets) s = total_bullets;
        if (e > total_bullets) e = total_bullets;
        if (e > s) {
            PangoRectangle rs = {0}, re = {0};
            pango_layout_get_cursor_pos(layout, (int)(s * 3u), &rs, NULL);
            pango_layout_get_cursor_pos(layout, (int)(e * 3u), &re, NULL);
            float sx = (float)(PANGO_PIXELS(rs.x) - self->scroll_x);
            float ex = (float)(PANGO_PIXELS(re.x) - self->scroll_x);
            if (ex > sx) {
                GdkRGBA sel_bg = { 0.231f, 0.510f, 0.965f, 0.28f };
                graphene_rect_t sel_rect = GRAPHENE_RECT_INIT(
                    sx, y_off, ex - sx, (float)(text_h > 0 ? text_h : height));
                gtk_snapshot_append_color(snapshot, &sel_bg, &sel_rect);
            }
        }
    }

    /* Render masked bullets or muted placeholder */
    GdkRGBA draw_fg = fg;
    if (show_placeholder) draw_fg.alpha *= 0.55f;
    graphene_point_t pt = GRAPHENE_POINT_INIT((float)(-self->scroll_x), y_off);
    gtk_snapshot_save(snapshot);
    gtk_snapshot_translate(snapshot, &pt);
    gtk_snapshot_append_layout(snapshot, layout, &draw_fg);
    gtk_snapshot_restore(snapshot);

    /* Caret indicator when focused & editable (honors authored caret-color, including transparent) */
    if (gtk_widget_has_focus(widget) && self->editable && gtk_widget_get_sensitive(widget)) {
        GdkRGBA caret_rgba = fg;
        gboolean draw_caret = TRUE;
        if (self->has_caret_color) {
            uint32_t cc = self->caret_color_argb;
            unsigned ca = (cc >> 24) & 0xFFu;
            if (ca == 0u) {
                draw_caret = FALSE;
            } else {
                caret_rgba.red = (float)((cc >> 16) & 0xFFu) / 255.0f;
                caret_rgba.green = (float)((cc >> 8) & 0xFFu) / 255.0f;
                caret_rgba.blue = (float)(cc & 0xFFu) / 255.0f;
                caret_rgba.alpha = (float)ca / 255.0f;
            }
        }
        if (draw_caret) {
            float cx = (float)(caret_px - self->scroll_x);
            if (cx < 0.0f) cx = 0.0f;
            if (cx > (float)width - 2.0f) cx = (float)width - 2.0f;
            float ch = (float)(text_h > 0 ? text_h : height);
            graphene_rect_t caret_rect = GRAPHENE_RECT_INIT(cx, y_off, 1.5f, ch);
            gtk_snapshot_append_color(snapshot, &caret_rgba, &caret_rect);
        }
    }

    gtk_snapshot_pop(snapshot);
    g_object_unref(layout);
    if (bullets) g_free(bullets);
}

static void lp_password_surface_root(GtkWidget *widget) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(widget);
    if (self && !self->disposed) {
        self->unrooted = FALSE;
    }
    GTK_WIDGET_CLASS(lp_password_surface_parent_class)->root(widget);
}

static void lp_password_surface_unroot(GtkWidget *widget) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(widget);
    if (self) {
        self->unrooted = TRUE;
        self->dragging = FALSE;
        lp_password_cancel_pending_paste(self);
        lp_password_reset_im_safe(self);
    }
    GTK_WIDGET_CLASS(lp_password_surface_parent_class)->unroot(widget);
}

static void lp_password_surface_dispose(GObject *object) {
    LpPasswordSurface *self = LP_PASSWORD_SURFACE(object);
    self->disposed = TRUE;
    self->unrooted = TRUE;
    self->override_len_active = FALSE;
    lp_password_cancel_pending_paste(self);
    if (self->im_context) {
        g_signal_handlers_disconnect_by_data(self->im_context, self);
        gtk_im_context_set_client_widget(self->im_context, NULL);
        g_object_unref(self->im_context);
        self->im_context = NULL;
    }
    if (self->secret) {
        lp_password_secure_zero(self->secret, self->secret_cap);
        g_free(self->secret);
        self->secret = NULL;
    }
    self->secret_bytes = 0u;
    self->secret_cap = 0u;
    self->char_len = 0u;
    self->caret = 0u;
    self->sel_bound = 0u;
    if (self->placeholder) {
        g_free(self->placeholder);
        self->placeholder = NULL;
    }
    G_OBJECT_CLASS(lp_password_surface_parent_class)->dispose(object);
}

static void lp_password_surface_class_init(LpPasswordSurfaceClass *klass) {
    GObjectClass *object_class = G_OBJECT_CLASS(klass);
    GtkWidgetClass *widget_class = GTK_WIDGET_CLASS(klass);

    object_class->dispose = lp_password_surface_dispose;
    widget_class->measure = lp_password_surface_measure;
    widget_class->snapshot = lp_password_surface_snapshot;
    widget_class->root = lp_password_surface_root;
    widget_class->unroot = lp_password_surface_unroot;

    gtk_widget_class_set_css_name(widget_class, "lp-password-surface");
    gtk_widget_class_set_accessible_role(widget_class, GTK_ACCESSIBLE_ROLE_TEXT_BOX);

    lp_pw_signals[LP_PW_SIG_CHANGED] = g_signal_new(
        "changed", G_TYPE_FROM_CLASS(klass), G_SIGNAL_RUN_LAST,
        0, NULL, NULL, NULL, G_TYPE_NONE, 0);
    lp_pw_signals[LP_PW_SIG_ACTIVATE] = g_signal_new(
        "activate", G_TYPE_FROM_CLASS(klass), G_SIGNAL_RUN_LAST,
        0, NULL, NULL, NULL, G_TYPE_NONE, 0);
}

static void lp_password_surface_init(LpPasswordSurface *self) {
    self->editable = TRUE;
    self->unrooted = FALSE;
    self->resetting_im = FALSE;
    self->has_caret_color = FALSE;
    self->caret_color_argb = 0u;
    self->disposed = FALSE;
    lp_password_ensure_cap(self, 0u);

    gtk_widget_set_focusable(GTK_WIDGET(self), TRUE);
    gtk_widget_set_can_target(GTK_WIDGET(self), TRUE);
    gtk_widget_set_overflow(GTK_WIDGET(self), GTK_OVERFLOW_HIDDEN);
    gtk_widget_set_cursor_from_name(GTK_WIDGET(self), "text");
    gtk_accessible_update_property(GTK_ACCESSIBLE(self),
                                   GTK_ACCESSIBLE_PROPERTY_ROLE_DESCRIPTION,
                                   "password text",
                                   -1);

    self->im_context = gtk_im_multicontext_new();
    g_object_set(self->im_context,
                 "input-purpose", GTK_INPUT_PURPOSE_PASSWORD,
                 NULL);
    gtk_im_context_set_use_preedit(self->im_context, TRUE);
    gtk_im_context_set_client_widget(self->im_context, GTK_WIDGET(self));
    g_signal_connect(self->im_context, "commit",
                     G_CALLBACK(lp_password_on_im_commit), self);
    g_signal_connect(self->im_context, "preedit-changed",
                     G_CALLBACK(lp_password_on_im_preedit_changed), self);
    g_signal_connect(self->im_context, "preedit-end",
                     G_CALLBACK(lp_password_on_im_preedit_end), self);

    GtkEventController *key = gtk_event_controller_key_new();
    gtk_event_controller_key_set_im_context(GTK_EVENT_CONTROLLER_KEY(key), self->im_context);
    g_signal_connect(key, "key-pressed", G_CALLBACK(lp_password_on_key_pressed), self);
    gtk_widget_add_controller(GTK_WIDGET(self), key);

    GtkGesture *click = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click), GDK_BUTTON_PRIMARY);
    g_signal_connect(click, "pressed", G_CALLBACK(lp_password_on_click_pressed), self);
    gtk_widget_add_controller(GTK_WIDGET(self), GTK_EVENT_CONTROLLER(click));

    GtkGesture *drag = gtk_gesture_drag_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(drag), GDK_BUTTON_PRIMARY);
    g_signal_connect(drag, "drag-update", G_CALLBACK(lp_password_on_drag_update), self);
    g_signal_connect(drag, "drag-end", G_CALLBACK(lp_password_on_drag_end), self);
    gtk_widget_add_controller(GTK_WIDGET(self), GTK_EVENT_CONTROLLER(drag));

    g_signal_connect(self, "notify::has-focus",
                     G_CALLBACK(lp_password_on_notify_has_focus), self);
    g_signal_connect(self, "notify::sensitive",
                     G_CALLBACK(lp_password_on_notify_sensitive), self);
}

/* ---- Host-Only C API on LpPasswordSurface ---------------------------------------------------- */

static GtkWidget *lp_password_surface_new(void) {
    return GTK_WIDGET(g_object_new(LP_TYPE_PASSWORD_SURFACE, NULL));
}

static bool lp_password_surface_has_preedit(const LpPasswordSurface *self) {
    return self && !self->disposed && !self->unrooted &&
           self->editable && gtk_widget_get_sensitive(GTK_WIDGET(self)) &&
           self->preedit_chars != 0u;
}

static const char *lp_password_surface_get_text_utf8(LpPasswordSurface *self) {
    if (!self || self->disposed || !self->secret) return "";
    return self->secret;
}

static void lp_password_surface_set_text_utf8(LpPasswordSurface *self, const char *text) {
    if (!self || self->disposed) return;
    /* Any explicit programmatic text reconciliation invalidates in-flight async pastes. */
    lp_password_cancel_pending_paste(self);
    const char *want = text ? text : "";
    const char *cur = self->secret ? self->secret : "";
    if (strcmp(cur, want) == 0) return;

    char *aliased_copy = NULL;
    size_t aliased_len = 0u;
    if (self->secret && self->secret_cap > 0u &&
        want >= self->secret && want < self->secret + self->secret_cap) {
        aliased_len = strlen(want);
        aliased_copy = (char *)g_malloc(aliased_len + 1u);
        memcpy(aliased_copy, want, aliased_len + 1u);
        want = aliased_copy;
    }

    lp_password_reset_im_safe(self);

    gboolean changed = FALSE;
    if (self->char_len > 0u) {
        if (lp_password_delete_range_internal(self, 0u, self->char_len, FALSE)) changed = TRUE;
    }
    if (*want) {
        if (lp_password_insert_at_internal(self, 0u, want, FALSE, FALSE)) changed = TRUE;
    }
    if (aliased_copy) {
        lp_password_secure_zero(aliased_copy, aliased_len);
        g_free(aliased_copy);
    }
    if (changed) lp_password_emit_changed_safe(self);
}

static void lp_password_surface_set_editable(LpPasswordSurface *self, gboolean editable) {
    if (!self || self->disposed) return;
    gboolean want = editable ? TRUE : FALSE;
    if (self->editable != want) {
        self->editable = want;
        if (!want) {
            lp_password_cancel_pending_paste(self);
            lp_password_reset_im_safe(self);
        }
        gtk_widget_queue_draw(GTK_WIDGET(self));
    }
}

static void lp_password_surface_set_caret_color(LpPasswordSurface *self, uint32_t argb) {
    if (!self || self->disposed) return;
    if (!self->has_caret_color || self->caret_color_argb != argb) {
        self->has_caret_color = TRUE;
        self->caret_color_argb = argb;
        gtk_widget_queue_draw(GTK_WIDGET(self));
    }
}

G_GNUC_UNUSED static gboolean lp_password_surface_get_editable(LpPasswordSurface *self) {
    return (self && !self->disposed) ? self->editable : FALSE;
}

static void lp_password_surface_set_placeholder_text(LpPasswordSurface *self, const char *ph) {
    if (!self || self->disposed) return;
    const char *want = ph ? ph : "";
    if (self->placeholder && strcmp(self->placeholder, want) == 0) return;
    g_free(self->placeholder);
    self->placeholder = *want ? g_strdup(want) : NULL;
    gtk_widget_queue_draw(GTK_WIDGET(self));
}

G_GNUC_UNUSED static const char *lp_password_surface_get_placeholder_text(LpPasswordSurface *self) {
    if (!self || self->disposed || !self->placeholder) return "";
    return self->placeholder;
}

static int lp_password_surface_get_position(LpPasswordSurface *self) {
    if (!self || self->disposed) return 0;
    return (int)self->caret;
}

static void lp_password_surface_set_position(LpPasswordSurface *self, int pos) {
    if (!self || self->disposed) return;
    unsigned int p = (pos < 0 || (unsigned int)pos > self->char_len) ? self->char_len : (unsigned int)pos;
    lp_password_surface_set_caret_internal(self, p, FALSE);
}

static gboolean lp_password_surface_get_selection_bounds(LpPasswordSurface *self,
                                                         int *start,
                                                         int *end) {
    if (!self || self->disposed) {
        if (start) *start = 0;
        if (end) *end = 0;
        return FALSE;
    }
    unsigned int s = self->caret < self->sel_bound ? self->caret : self->sel_bound;
    unsigned int e = self->caret < self->sel_bound ? self->sel_bound : self->caret;
    if (s > self->char_len) s = self->char_len;
    if (e > self->char_len) e = self->char_len;
    if (start) *start = (int)s;
    if (end) *end = (int)e;
    return (e > s) ? TRUE : FALSE;
}

static void lp_password_surface_select_region(LpPasswordSurface *self, int start, int end) {
    if (!self || self->disposed) return;
    unsigned int s = (start < 0 || (unsigned int)start > self->char_len) ? self->char_len : (unsigned int)start;
    unsigned int e = (end < 0 || (unsigned int)end > self->char_len) ? self->char_len : (unsigned int)end;
    lp_password_cancel_pending_paste(self);
    self->sel_bound = s;
    self->caret = e;
    lp_password_notify_caret_selection(self);
    lp_password_update_im_cursor(self);
    gtk_widget_queue_draw(GTK_WIDGET(self));
}
