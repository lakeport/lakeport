#ifndef LAKEPORT_WEB_CODEC_VALUES_H
#define LAKEPORT_WEB_CODEC_VALUES_H
#include "web_codec.h"
/* Indexed, instance-owned typed trees. Children are consumed on successful
 * construction, so neither cycles nor aliasing can enter the canonical writer.
 * Zero is always invalid. Indices are never reused during an arena lifetime. */
typedef struct LpWebValues LpWebValues;
LpWebValues *lp_web_values_new(void);
void lp_web_values_free(LpWebValues *);
uint32_t lp_web_values_code(LpWebValues *, uint32_t tag, uint32_t a, uint32_t b,
                           const uint8_t *magnitude, size_t length);
uint32_t lp_web_values_term(LpWebValues *, uint32_t tag, uint32_t a, uint32_t b,
                           uint32_t code, const uint8_t *bytes, size_t length,
                           const uint8_t *second, size_t second_length);
uint32_t lp_web_values_handle(LpWebValues *, uint32_t code,
 const uint8_t *const magnitudes[6], const size_t lengths[6]);
/* Read-only indexed access; owned copies, never foreign pointers, are used by
 * the runtime adapter. Consumed children remain readable until arena release. */
const LpDataCode *lp_web_values_get_code(const LpWebValues *, uint32_t);
const LpDataTerm *lp_web_values_get_term(const LpWebValues *, uint32_t);
#endif
