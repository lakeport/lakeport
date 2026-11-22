#ifndef LAKEPORT_EVENT_VALUE_H
#define LAKEPORT_EVENT_VALUE_H
#include <stdbool.h>
#include <stdint.h>
#include <math.h>

/* Logical pixels to thousandths, nearest with ties toward positive infinity.
 * Invalid or unrepresentable platform samples must never become valid payloads. */
static inline bool lp_event_milli(double value, int64_t *out) {
    double scaled=value*1000.0;
    if (!out || !isfinite(scaled) || scaled>=0x1p63 || scaled < -0x1p63) return false;
    *out=(int64_t)floor(scaled+0.5);
    return true;
}
#endif
