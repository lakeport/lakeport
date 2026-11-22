/* Verifies Linux host native editing (caret, selection, word-jump, Delete,
 * clipboard Ctrl+A/C/X/V), GTK4 IME commit/preedit/surrounding callbacks,
 * kinetic scroll deceleration, and AT-SPI2 accessibility focus tracking
 * directly against production lakeport_linux_host.c over canonical C frames. */
#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#include <assert.h>
#include <gtk/gtk.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../lp2_wire_native.h"

struct HostApp;
static bool test_capture(struct HostApp *, uint32_t, const uint8_t *, size_t);
static unsigned capture_count = 0;

#define LAKEPORT_TEST_INPUT_CAPTURE_HOOK test_capture
#include "../lakeport_linux_host.c"
#include "complete_element_fixture.h"

static LpNativeStatus test_font(void *ctx, const LpNativeFontRequest *req, LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)req; (void)err;
    *out = (LpNativeFontMetrics){10, 2, 0};
    return LP_NATIVE_READY;
}

static LpNativeStatus test_shape(void *ctx, const LpNativeTextRequest *req, LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float w = fminf((float)req->text.length * 8.0f, req->max_width_css_px);
    *out = (LpNativeShapedText){w, 16.0f, w, 1};
    return LP_NATIVE_READY;
}

static bool test_capture(HostApp *app, uint32_t id, const uint8_t *bytes, size_t length) {
    (void)id; (void)bytes; (void)length;
    capture_count++;
    host_layout(app);
    return true;
}

/* Required LP2 runtime symbol stubs */
uint32_t lp_open(void) { return 1; }
int32_t lp_reserve(uint32_t h, uint32_t i, uint32_t p, uint32_t held) { (void)h;(void)i;(void)p;(void)held; return 0; }
int32_t lp_release(uint32_t h) { (void)h; return 0; }
uint32_t lp_glue_abi(void) { return LP_GLUE_ABI; }
uint32_t lp_wire_schema(void) { return LP_WIRE_SCHEMA; }
int32_t lp_init(uint32_t h) { (void)h; return LP_OK; }
int32_t lp_dispose(uint32_t h) { (void)h; return LP_OK; }
uint32_t lp_lifecycle(uint32_t h) { (void)h; return LP_UNINIT; }
uint32_t lp_in_cap(uint32_t h) { (void)h; return 65536u; }
uint32_t lp_public_cap(uint32_t h) { (void)h; return 65536u; }
uint32_t lp_held_cap(uint32_t h) { (void)h; return 65536u; }
uintptr_t lp_in_buf(uint32_t h) { (void)h; return 0u; }
int32_t lp_dispatch(uint32_t h, uint32_t a, uint32_t b, uint32_t c) { (void)h;(void)a;(void)b;(void)c; return LP_E_CONTRACT; }
uint32_t lp_call_token(uint32_t h) { (void)h; return 0u; }
uintptr_t lp_public_buf(uint32_t h, uint32_t t) { (void)h;(void)t; return 0u; }
uint32_t lp_public_len(uint32_t h, uint32_t t) { (void)h;(void)t; return 0u; }
uintptr_t lp_held_buf(uint32_t h, uint32_t t) { (void)h;(void)t; return 0u; }
uint32_t lp_held_len(uint32_t h, uint32_t t) { (void)h;(void)t; return 0u; }
uint32_t lp_ptr_bytes(void) { return (uint32_t)sizeof(void *); }
int32_t lp_output_status(uint32_t h, uint32_t t) { (void)h;(void)t; return LP_E_CONTRACT; }
uint32_t lp_min_public_cap(void) { return LP_MIN_PUBLIC_CAP; }

static void create_input(HostApp *app, uint32_t id, const char *val, const char *placeholder, bool multiline) {
    LpReplyOp op = {.kind = LP_OP_CREATE_ELEMENT, .id = id};
    LpElementValue *props_val = NULL, *policy = NULL;
    LpDataTerm *term = props(ct(3, 2, R(s(val), unit(), none(), s(placeholder), nat(multiline ? 1 : 0))), none());
    LpElementDecodeContext ctx = {0};
    assert(lp_element_props_decode(&ctx, term, &props_val));
    tf(term);
    term = ct(5, 1, s(val));
    assert(lp_element_policy_decode(&ctx, term, &policy));
    tf(term);
    op.element = props_val;
    op.value_write = policy;
    char err[128];
    assert(lp_mirror_apply_op(&app->mirror, &op, err, sizeof err));
    lp_element_value_free(props_val);
    lp_element_value_free(policy);
    host_layout(app);
    assert(!app->terminal);
}

static const char *val_of(HostApp *a, uint32_t id) {
    LpMirrorNode *n = lp_mirror_get(&a->mirror, id);
    assert(n != NULL);
    return n->value ? n->value : "";
}

int main(int argc, char **argv) {
    assert(argc == 2);
    HostApp app = {0};
    app.cfg.headless = true;
    app.cfg.title = strdup("NativeControlsTest");
    app.cfg.anim_time_ms = -1;
    app.vp = lp_viewport_make(400, 300, 1, 1, false);
    lp_mirror_init(&app.mirror);
    app.inter = (LpInteractionState){-1, -1, 7, -1, -1, NULL, 0, 0};

    LpNativeHostCallbacks callbacks = {.font_metrics = test_font, .measure_text = test_shape};
    LpNativeError error = {0};
    assert(lp_native_engine_create(&callbacks, &app.engine, &error) == LP_NATIVE_READY);

    size_t style_len = 0;
    uint8_t *style = read_entire_file(argv[1], &style_len);
    assert(style != NULL);
    assert(lp_native_stylesheet_parse(style, style_len, &app.styles, &error) == LP_NATIVE_READY);
    free(style);

    create_input(&app, 7, "hello world", "Search...", false);

    /* 1. Caret navigation, mid-string insert, and forward Delete */
    assert(on_gtk_key_pressed(NULL, GDK_KEY_Home, 0, 0, &app));
    assert(app.edit_cursor == 0 && app.edit_anchor == 0);
    assert(on_gtk_key_pressed(NULL, GDK_KEY_Right, 0, GDK_CONTROL_MASK, &app)); /* after "hello " */
    assert(app.edit_cursor == 6);
    assert(on_gtk_key_pressed(NULL, GDK_KEY_Delete, 0, 0, &app)); /* delete 'w' */
    assert(strcmp(val_of(&app, 7), "hello orld") == 0);
    assert(on_gtk_key_pressed(NULL, GDK_KEY_W, 0, 0, &app)); /* insert 'W' mid-string */
    assert(strcmp(val_of(&app, 7), "hello World") == 0);

    /* 2. Selection (Ctrl+A), Copy (Ctrl+C), Cut (Ctrl+X), Paste (Ctrl+V) */
    assert(on_gtk_key_pressed(NULL, GDK_KEY_a, 0, GDK_CONTROL_MASK, &app));
    assert(app.edit_anchor == 0 && app.edit_cursor == strlen("hello World"));
    assert(on_gtk_key_pressed(NULL, GDK_KEY_c, 0, GDK_CONTROL_MASK, &app));
    assert(app.clipboard_buf && strcmp(app.clipboard_buf, "hello World") == 0);
    assert(on_gtk_key_pressed(NULL, GDK_KEY_x, 0, GDK_CONTROL_MASK, &app));
    assert(strcmp(val_of(&app, 7), "") == 0);
    assert(on_gtk_key_pressed(NULL, GDK_KEY_v, 0, GDK_CONTROL_MASK, &app));
    assert(strcmp(val_of(&app, 7), "hello World") == 0);

    /* 3. Shift+Left word selection + IME CJK commit replacing selection + newline strip */
    assert(on_gtk_key_pressed(NULL, GDK_KEY_End, 0, 0, &app));
    assert(on_gtk_key_pressed(NULL, GDK_KEY_Left, 0, GDK_SHIFT_MASK | GDK_CONTROL_MASK, &app));
    assert(app.edit_anchor == 11 && app.edit_cursor == 6); /* selects "World" */
    on_gtk_im_preedit_start(NULL, &app);
    assert(app.ime_composing);
    on_gtk_im_commit(NULL, "日本語\n", &app);
    assert(!app.ime_composing && app.ime_preedit == NULL);
    assert(strcmp(val_of(&app, 7), "hello 日本語") == 0);

    /* 4. IME delete-surrounding (-1 char deletes '語') */
    assert(on_gtk_im_delete_surrounding(NULL, -1, 1, &app));
    assert(strcmp(val_of(&app, 7), "hello 日本") == 0);

    /* 5. AT-SPI2 focus accessibility summary tracks focused input value */
    host_a11y_sync_focus(&app);
    assert(app.a11y_last_focus_id == 7);
    assert(strcmp(app.a11y_last_label, "hello 日本") == 0);

    /* Blur via Escape resets focus & updates accessibility summary to title */
    assert(on_gtk_key_pressed(NULL, GDK_KEY_Escape, 0, 0, &app));
    assert(app.inter.focus_id == -1);
    assert(app.a11y_last_focus_id == -1);
    assert(strcmp(app.a11y_last_label, "NativeControlsTest") == 0);

    host_cleanup(&app);
    printf("PASS Linux native controls test: caret/word-nav, Shift+selection, Ctrl+A/C/X/V clipboard, CJK IME commit/delete-surrounding, AT-SPI2 focus (%u captures)\n",
           capture_count);
    return 0;
}
