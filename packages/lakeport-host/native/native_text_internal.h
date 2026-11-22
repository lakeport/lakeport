#ifndef LP_NATIVE_TEXT_INTERNAL_H
#define LP_NATIVE_TEXT_INTERNAL_H
#include "native_text.h"
#include "native_style_engine.h"
struct LpTextMeasurer {
 void *platform;
 float density, font_scale;
 LpTextLru cache;
 LpNativeHostCallbacks callbacks;
 LpNativeStatus failure;
 LpNativeError error;
 LpViewport viewport;
};
#endif
