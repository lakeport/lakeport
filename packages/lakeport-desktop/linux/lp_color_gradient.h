#ifndef LP_COLOR_GRADIENT_H
#define LP_COLOR_GRADIENT_H
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef enum { LP_VALUE_OK,LP_VALUE_INVALID,LP_VALUE_UNSUPPORTED,LP_VALUE_RESOURCE,LP_VALUE_OOM } LpValueStatus;
typedef enum { LP_COLOR_SRGB,LP_COLOR_LINEAR_SRGB,LP_COLOR_OKLAB,LP_COLOR_LAB,LP_COLOR_OKLCH,LP_COLOR_LCH,LP_COLOR_P3 } LpColorSpace;
typedef struct { double c[3],alpha;LpColorSpace space;uint8_t missing;bool legacy_srgb; } LpColorValue;
typedef struct { double em,rem,viewport_width,viewport_height; } LpGradientUnits;
/* Immutable single allocation, owns all parsed data; no borrowed CSS strings.
 * Default interpolation preserves legacy-sRGB versus modern source provenance. */
typedef struct LpPreciseGradient LpPreciseGradient;
typedef struct LpPreparedGradient LpPreparedGradient;
typedef struct { uint32_t *pixels;uint32_t width,height,stride;double scale,x,y; } LpGradientRaster;
LpColorValue lp_color_value_from_argb(uint32_t argb);
LpValueStatus lp_color_value_parse(const char *utf8,size_t length,const LpColorValue *current,LpColorValue *out);
LpValueStatus lp_color_value_convert(const LpColorValue *value,LpColorSpace space,LpColorValue *out);
LpValueStatus lp_color_value_argb(const LpColorValue *value,uint32_t *out);
LpValueStatus lp_gradient_value_parse(const char *utf8,size_t length,const LpColorValue *current,LpGradientUnits units,LpPreciseGradient **out);
LpPreciseGradient *lp_gradient_value_clone(const LpPreciseGradient *value);
void lp_gradient_value_free(LpPreciseGradient *value);
LpValueStatus lp_gradient_prepare(const LpPreciseGradient *value,double width,double height,LpPreparedGradient **out);
void lp_gradient_prepared_free(LpPreparedGradient *value);
size_t lp_gradient_prepared_stop_count(const LpPreparedGradient *value);
LpValueStatus lp_gradient_prepared_stop(const LpPreparedGradient *value,size_t index,LpColorValue *color,double *position);
LpValueStatus lp_gradient_sample(const LpPreparedGradient *value,double t,LpColorValue *out);
double lp_gradient_parameter(const LpPreparedGradient *value,double x,double y);
/* sRGB output uses CSS Color4 local-MINDE gamut mapping, then a single final
 * premultiplied BGRA8 quantization. Bounds: scale<=8,4096/axis,4M pixels and
 *128M actual logical work units per call: stop probes, interpolations (including
 * hints), output conversion/gamut checks, initial clip-delta checks and mapping
 * iterations. No platform reinterpolation. Output must not own a prior raster;
 * on failure it is empty and any unpublished partial pixel buffer is freed. */
LpValueStatus lp_gradient_raster(const LpPreparedGradient *value,double scale,double phase_x,double phase_y,LpGradientRaster *out);
void lp_gradient_raster_free(LpGradientRaster *value);
/* Evaluates a prepared gradient at CSS coordinates (x, y) into unpremultiplied sRGB [r,g,b,a] in [0,1]. */
bool lp_gradient_eval_srgb(const LpPreparedGradient *value,double x,double y,double out_rgba[4]);
#ifdef __cplusplus
}
#endif
#endif
