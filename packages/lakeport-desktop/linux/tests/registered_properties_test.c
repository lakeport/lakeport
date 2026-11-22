/* Registration defaults are computed values, below every own cascade declaration. */
#include "../lpcss_native.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static void u32(uint8_t *b, size_t *n, uint32_t v) {
    for (int i = 0; i < 4; i++) b[(*n)++] = (uint8_t)(v >> (i * 8));
}
static const char *get(const LpComputedStyle *s, const char *key) {
    for (size_t i = 0; i < s->custom.count; i++)
        if (strcmp(s->custom.entries[i].key, key) == 0) return s->custom.entries[i].val;
    return NULL;
}
int main(void) {
    uint8_t b[256] = {0}; size_t n = 0;
    u32(b, &n, LPCSS_MAGIC); b[n++] = 1; b[n++] = 0; b[n++] = 1; b[n++] = 0;
    u32(b, &n, 5); u32(b, &n, 0); u32(b, &n, 0); u32(b, &n, 2);
    const char *strings[] = {"--tw-x", "<length>", "0px", "--theme", "4px"};
    for (size_t i = 0; i < 5; i++) {
        size_t z = strlen(strings[i]); b[n++] = (uint8_t)z; b[n++] = 0;
        memcpy(b + n, strings[i], z); n += z;
    }
    u32(b, &n, 0); u32(b, &n, 1); b[n++] = 0; u32(b, &n, 2);
    u32(b, &n, 3); u32(b, &n, 1); b[n++] = 1; u32(b, &n, 4);
    LpCssStylesheet sheet; char err[128];
    assert(lpcss_parse(b, n, &sheet, err, sizeof(err)));
    assert(sheet.prop_def_count == 2);
    LpKeyVal vars[] = {{"--tw-x", "30px"}, {"--theme", "12px"}};
    LpNodeStyle record = {.vars = vars, .var_count = 2};
    LpStyleQueryNode parent = {.tag_kind = LP_TAG_KIND_DIV, .record = &record};
    LpViewport vp = {.width_px = 800, .height_px = 600, .density = 1, .font_scale = 1};
    LpComputedStyle p, c; lpcss_cascade_compute(&sheet, &parent, NULL, vp, &p);
    assert(strcmp(get(&p, "--tw-x"), "30px") == 0);
    LpKeyVal refs[] = {{"--ref", "var(--tw-x)"}};
    LpNodeStyle child_record = {.vars = refs, .var_count = 1};
    LpStyleQueryNode child = {.tag_kind = LP_TAG_KIND_DIV, .record = &child_record, .style_parent = &parent};
    lpcss_cascade_compute(&sheet, &child, &p, vp, &c);
    assert(strcmp(get(&c, "--tw-x"), "0px") == 0);
    assert(strcmp(get(&c, "--ref"), "0px") == 0);
    assert(strcmp(get(&c, "--theme"), "12px") == 0);
    lp_computed_style_free(&c); lp_computed_style_free(&p); lpcss_stylesheet_free(&sheet);
    assert(!lpcss_parse(b, n - 1, &sheet, err, sizeof(err)));
    b[6] = 2; assert(!lpcss_parse(b, n, &sheet, err, sizeof(err)));
    puts("registered properties: binary/defaults/own cascade/inheritance/ref/truncation/flags PASS");
    return 0;
}
