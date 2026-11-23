/*
 * Linux GTK4 Native View Plugin for the Compiled-Lean Conformance Fixture
 *
 * Registers `"lakeport.conformance.badge"` through the public typed C plugin
 * API (`lakeport_register_native_view`). All application state and property
 * values come from the compiled Lean `App` via `LpElementValue` (no JSON
 * parsing, no synthetic app state).
 */
#define _POSIX_C_SOURCE 200809L

#include "linux_conformance_badge_plugin.h"
#include "lakeport_plugin.h"

#include <pango/pangocairo.h>
#include <stdio.h>
#include <string.h>

static LinuxConformanceBadgeStats g_badge_stats;
static GtkCssProvider *g_badge_css = NULL;

typedef struct ParsedBadgeProps {
    bool ready;
    char status[256];
    char name[256];
} ParsedBadgeProps;

static void copy_elem_string(const LpElementValue *v, char *dst, size_t cap) {
    if (!dst || cap == 0) return;
    dst[0] = '\0';
    LpElementString s = {0};
    if (!lp_element_value_string(v, &s) || !s.data || s.length == 0) return;
    size_t n = s.length < cap - 1 ? s.length : cap - 1;
    memcpy(dst, s.data, n);
    dst[n] = '\0';
}

static void parse_badge_props(const LpElementValue *props, ParsedBadgeProps *out) {
    memset(out, 0, sizeof(*out));
    if (!props || props->kind != LP_ELEMENT_VECTOR) return;

    for (size_t i = 0; i < props->as.vector.count; i++) {
        const LpElementValue *pair = lp_element_value_at(props, i);
        if (!pair || pair->kind != LP_ELEMENT_VECTOR) continue;
        LpElementString key = {0};
        if (!lp_element_value_string(lp_element_value_at(pair, 0), &key) || !key.data) continue;
        const LpElementValue *val = lp_element_value_at(pair, 1);
        if (!val || val->kind != LP_ELEMENT_VECTOR) continue;

        uint32_t tag = 0;
        if (!lp_element_value_tag(lp_element_value_at(val, 0), &tag)) continue;
        const LpElementValue *payload = lp_element_value_at(val, 1);

        if (key.length == 6 && memcmp(key.data, "status", 6) == 0 && tag == 3u) {
            copy_elem_string(payload, out->status, sizeof(out->status));
        } else if (key.length == 4 && memcmp(key.data, "name", 4) == 0 && tag == 3u) {
            copy_elem_string(payload, out->name, sizeof(out->name));
        } else if (key.length == 5 && memcmp(key.data, "ready", 5) == 0 && tag == 1u &&
                   payload && payload->kind == LP_ELEMENT_BOOL) {
            out->ready = payload->as.boolean;
        }
    }
}

static void format_badge_label(const ParsedBadgeProps *p, uint32_t mounts, uint32_t updates,
                               char *buf, size_t cap) {
    snprintf(buf, cap, "NV#%u upd=%u ready=%s %s",
             mounts, updates, p->ready ? "true" : "false", p->status);
}

static void ensure_badge_css(GtkWidget *w) {
    if (g_badge_css || !w) return;
    g_badge_css = gtk_css_provider_new();
    if (!g_badge_css) return;
    const char *css =
        ".lp-conformance-badge {"
        "  background-color: #ecfdf5;"
        "  border-radius: 6px;"
        "  padding: 0 10px;"
        "}"
        ".lp-conformance-badge-label {"
        "  color: #065f46;"
        "  font-size: 12px;"
        "  font-weight: 700;"
        "}";
#if GTK_CHECK_VERSION(4, 12, 0)
    gtk_css_provider_load_from_string(g_badge_css, css);
#else
    gtk_css_provider_load_from_data(g_badge_css, css, -1);
#endif
    GdkDisplay *dpy = gtk_widget_get_display(w);
    if (!dpy) dpy = gdk_display_get_default();
    if (dpy) {
        gtk_style_context_add_provider_for_display(
            dpy, GTK_STYLE_PROVIDER(g_badge_css), GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    }
}

static void apply_badge_widget_text(GtkWidget *box, const ParsedBadgeProps *p) {
    GtkWidget *lbl = GTK_WIDGET(g_object_get_data(G_OBJECT(box), "lp-badge-label"));
    char text[512];
    format_badge_label(p, g_badge_stats.mount_count, g_badge_stats.update_count, text, sizeof(text));
    snprintf(g_badge_stats.last_status, sizeof(g_badge_stats.last_status), "%s", p->status);
    snprintf(g_badge_stats.last_name, sizeof(g_badge_stats.last_name), "%s", p->name);
    g_badge_stats.last_ready = p->ready;
    snprintf(g_badge_stats.last_label, sizeof(g_badge_stats.last_label), "%s", text);

    if (lbl && GTK_IS_LABEL(lbl)) {
        gtk_label_set_text(GTK_LABEL(lbl), text);
        gtk_accessible_update_property(GTK_ACCESSIBLE(lbl),
                                       GTK_ACCESSIBLE_PROPERTY_LABEL, text,
                                       -1);
    }
    gtk_accessible_update_property(GTK_ACCESSIBLE(box),
                                   GTK_ACCESSIBLE_PROPERTY_LABEL, text,
                                   -1);
}

static GtkWidget *badge_create_widget(const LpElementValue *properties, void *user_data) {
    (void)user_data;
    ParsedBadgeProps p;
    parse_badge_props(properties, &p);
    g_badge_stats.mount_count++;

    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
    gtk_widget_add_css_class(box, "lp-conformance-badge");
    gtk_widget_set_hexpand(box, TRUE);
    gtk_widget_set_vexpand(box, TRUE);
    gtk_widget_set_can_target(box, FALSE);

    GtkWidget *lbl = gtk_label_new("");
    gtk_widget_add_css_class(lbl, "lp-conformance-badge-label");
    gtk_label_set_xalign(GTK_LABEL(lbl), 0.0f);
    gtk_widget_set_valign(lbl, GTK_ALIGN_CENTER);
    gtk_widget_set_hexpand(lbl, TRUE);
    gtk_box_append(GTK_BOX(box), lbl);
    g_object_set_data(G_OBJECT(box), "lp-badge-label", lbl);

    ensure_badge_css(box);
    apply_badge_widget_text(box, &p);
    return box;
}

static void badge_update_widget(GtkWidget *widget, const LpElementValue *properties, void *user_data) {
    (void)user_data;
    if (!widget) return;
    ParsedBadgeProps p;
    parse_badge_props(properties, &p);
    g_badge_stats.update_count++;
    apply_badge_widget_text(widget, &p);
}

static void badge_draw_cairo(cairo_t *cr, double width, double height,
                             const LpElementValue *properties, void *user_data) {
    (void)user_data;
    if (!cr || width <= 1.0 || height <= 1.0) return;
    ParsedBadgeProps p;
    parse_badge_props(properties, &p);
    g_badge_stats.draw_count++;
    snprintf(g_badge_stats.last_status, sizeof(g_badge_stats.last_status), "%s", p.status);
    snprintf(g_badge_stats.last_name, sizeof(g_badge_stats.last_name), "%s", p.name);
    g_badge_stats.last_ready = p.ready;

    char text[512];
    format_badge_label(&p,
                       g_badge_stats.mount_count ? g_badge_stats.mount_count : 1u,
                       g_badge_stats.update_count,
                       text, sizeof(text));
    snprintf(g_badge_stats.last_label, sizeof(g_badge_stats.last_label), "%s", text);

    cairo_save(cr);
    cairo_set_source_rgb(cr, 0xEC / 255.0, 0xFD / 255.0, 0xF5 / 255.0);
    cairo_rectangle(cr, 0.0, 0.0, width, height);
    cairo_fill(cr);

    PangoLayout *pl = pango_cairo_create_layout(cr);
    PangoFontDescription *fd = pango_font_description_from_string("Sans Bold 10");
    pango_layout_set_font_description(pl, fd);
    pango_layout_set_text(pl, text, -1);
    int tw = 0, th = 0;
    pango_layout_get_pixel_size(pl, &tw, &th);
    cairo_set_source_rgb(cr, 0x06 / 255.0, 0x5F / 255.0, 0x46 / 255.0);
    cairo_move_to(cr, 10.0, (height - (double)th) * 0.5);
    pango_cairo_show_layout(cr, pl);
    pango_font_description_free(fd);
    g_object_unref(pl);
    cairo_restore(cr);
}

const LinuxConformanceBadgeStats *linux_conformance_badge_stats(void) {
    return &g_badge_stats;
}

void linux_conformance_badge_reset_stats(void) {
    memset(&g_badge_stats, 0, sizeof(g_badge_stats));
}

bool linux_conformance_badge_register(void) {
    return lakeport_register_native_view("lakeport.conformance.badge",
                                         badge_create_widget,
                                         badge_update_widget,
                                         badge_draw_cairo,
                                         NULL);
}

void lakeport_autolink_register_plugins(void) {
    (void)linux_conformance_badge_register();
}
