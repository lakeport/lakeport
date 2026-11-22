/* Windows consumes the portable layout model; DirectWrite is a host callback provider. */
#ifndef LAKEPORT_LAYOUT_WIN_H
#define LAKEPORT_LAYOUT_WIN_H
#include "../linux/layout_native.h"
#ifdef __cplusplus
extern "C" {
#endif
LpTextMeasurer *lp_measurer_create(float density,float font_scale);
void lp_measurer_destroy(LpTextMeasurer *);
size_t lp_measurer_register_fonts_dir(LpTextMeasurer *,const char *);
LpNativeHostCallbacks lp_measurer_dwrite_callbacks(LpTextMeasurer *);
#ifdef __cplusplus
}
#endif
#endif
