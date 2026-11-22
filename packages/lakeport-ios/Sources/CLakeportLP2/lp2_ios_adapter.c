/*
 * Lakeport LP2 iOS/macOS 64-bit PIE/PIC pointer adapter (glue ABI 4, wire schema 2).
 *
 * Compiles the frozen shim (packages/lakeport-web/host/lp2_shim.c) unchanged in this translation
 * unit and adds 64-bit native pointer accessors + token-checked copy-in/copy-out helpers using the
 * exact validity predicate of the frozen shim.
 */
#include "../../../lakeport-web/host/lp2_shim.c"

#include "lp2_ios_adapter.h"

#include <string.h>

_Static_assert(sizeof(void *) == 8, "64-bit ABI (arm64 / x86_64)");

uint8_t *lp2i_input_ptr(void) {
    return g_input_buf;
}

uint32_t lp2i_write_input(const uint8_t *src, uint32_t len) {
    if (len == 0u) return 0u;
    if (len > LP2_IN_CAP_BYTES || src == (const uint8_t *)0) return UINT32_MAX;
    memcpy(g_input_buf, src, (size_t)len);
    return len;
}

const uint8_t *lp2i_public_ptr(uint32_t token) {
    return lp2_packet_valid(token) ? g_pub_buf : (const uint8_t *)0;
}

const uint8_t *lp2i_held_ptr(uint32_t token) {
    return (lp2_packet_valid(token) && g_held_len != 0u) ? g_held_buf : (const uint8_t *)0;
}

uint32_t lp2_read_public(uint32_t token, uint8_t *dst, uint32_t cap) {
    const uint8_t *src = lp2i_public_ptr(token);
    uint32_t n;
    if (src == (const uint8_t *)0) return UINT32_MAX;
    n = lp2_public_len(token);
    if (n > cap || (n != 0u && dst == (uint8_t *)0)) return UINT32_MAX;
    if (n != 0u) memcpy(dst, src, (size_t)n);
    return n;
}

uint32_t lp2_read_held(uint32_t token, uint8_t *dst, uint32_t cap) {
    uint32_t n;
    if (!lp2_packet_valid(token)) return UINT32_MAX;
    n = lp2_held_len(token);
    if (n == 0u) return 0u;
    if (n > cap || dst == (uint8_t *)0) return UINT32_MAX;
    memcpy(dst, lp2i_held_ptr(token), (size_t)n);
    return n;
}
