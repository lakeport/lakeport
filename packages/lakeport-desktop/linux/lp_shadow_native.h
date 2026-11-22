#ifndef LP_SHADOW_NATIVE_H
#define LP_SHADOW_NATIVE_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
/* Corners TL,TR,BR,BL; borders T,R,B,L. Phase is the fractional physical-pixel
 * translation of the local origin. Colour/element opacity belong to the painter. */
typedef struct {
    double width, height, rx[4], ry[4], border[4];
    double dx, dy, blur, spread, scale, phase_x, phase_y;
    int inset;
} LpShadowRequest;
typedef struct {
    uint8_t *alpha;
    uint32_t width, height, stride;
    double x, y, scale;
} LpShadowMask;
typedef enum { LP_SHADOW_OK, LP_SHADOW_EMPTY, LP_SHADOW_INVALID,
    LP_SHADOW_RESOURCE, LP_SHADOW_OOM } LpShadowStatus;
/* Bounded: 4096/axis, 4M pixels, scale <=8, 128M convolution multiply-adds.
 * Gaussian sigma=blur/2, kernel cutoff 4 sigma; two float buffers + A8 output.
 * Errors produce no mask and must be diagnosed by the consumer; no ring fallback. */
LpShadowStatus lp_shadow_mask_build(const LpShadowRequest *request, LpShadowMask *out);
void lp_shadow_mask_free(LpShadowMask *mask);
#ifdef __cplusplus
}
#endif
#endif
