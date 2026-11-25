#ifndef LP_TEXT_PANGO_NATIVE_H
#define LP_TEXT_PANGO_NATIVE_H
#include <pango/pangocairo.h>
#include "../../lakeport-host/native/native_text.h"
typedef enum { LP_PANGO_READY=0, LP_PANGO_INVALID_INPUT, LP_PANGO_MISSING_DIRECTORY,
 LP_PANGO_IO_FAILURE, LP_PANGO_INVALID_FONT, LP_PANGO_OVERFLOW, LP_PANGO_RESOURCE_FAILURE } LpPangoStatus;
typedef struct { const char *path; bool optional_missing; } LpPangoFontDirectory;
typedef struct { bool load_system_fonts; const LpPangoFontDirectory *directories; size_t directory_count; } LpPangoFontConfig;
/* NULL config explicitly loads default system fonts without bundle directories. */
LpPangoStatus lp_measurer_create(float, float, const LpPangoFontConfig *, LpTextMeasurer **, size_t *missing_directories);
/* Registers stylesheet @font-face rules matching viewport into this measurer's private Fontconfig.
 * Passing NULL sheet clears stylesheet faces and restores the base bundled/system font set. */
LpPangoStatus lp_measurer_register_font_faces(LpTextMeasurer *tm,
                                              const LpCssStylesheet *sheet,
                                              LpViewport viewport,
                                              const char *base_dir);
PangoLayout *lp_measurer_pango_layout(LpTextMeasurer *);
void            lp_measurer_destroy(LpTextMeasurer *tm);
/* Releases process-global Fontconfig caches once all Lakeport measurers are destroyed. */
void            lp_pango_global_shutdown(void);
/* Full Linux text-stack teardown: releases Cairo static caches and Fontconfig global state
 * once all Lakeport measurers and Cairo surfaces/contexts have been destroyed. Idempotent. */
void            lp_native_text_shutdown(void);
/* Chromium-compatible tracking paint offset; does not mutate layout. */
float lp_measurer_pango_tracking_offset(const LpComputedStyle *);
/* Engine creation retains this Pango provider independently of the caller.
 * Calls remain serialized on the owning thread. */
LpNativeHostCallbacks lp_measurer_pango_callbacks(LpTextMeasurer *tm);
LpNativeStatus lp_measurer_configure_pango(LpTextMeasurer *tm,
                                  PangoLayout *pl,
                                  const char *utf8_transformed, size_t text_length,
                                  const LpComputedStyle *cs,
                                  float max_width_px,
                                  int32_t max_lines,
                                  float *out_half_leading,
                                  float *out_line_height, LpNativeError *error);
bool lp_pango_apply_font_palette(PangoLayout *pl,
                                 cairo_t *cr,
                                 const LpComputedStyle *cs,
                                 cairo_font_options_t **out_saved_ctx_opts);
void lp_pango_restore_font_palette(PangoLayout *pl,
                                   cairo_font_options_t *saved_ctx_opts);
#endif
