/*
 * Lakeport Windows runtime — minimal <string.h> for Lean-ABI translation units.
 *
 * The official Lean 4.35.0 Windows toolchain ships only freestanding headers (include/clang)
 * and NO C library headers. Lean-emitted C needs nothing else, but the frozen LP2 glue
 * (packages/lakeport-web/host/lp2_shim.c, used unmodified) includes <string.h> for
 * memcpy/memset. This header declares exactly the UCRT string functions; they resolve at link
 * time through the toolchain's libmsvcrt.a / libucrtbase.a import libraries
 * (api-ms-win-crt-string-l1-1-0.dll / ucrtbase.dll), the same CRT libleanrt.a links against.
 *
 * Use it ONLY with the Lean gnu-target flags (-nostdinc --target=x86_64-w64-windows-gnu), via
 * `-isystem packages/lakeport-desktop/windows/runtime/crt-min`. Host TUs that need a real CRT
 * or Win32 headers are compiled with --target=x86_64-pc-windows-msvc against MSVC + Windows SDK
 * headers instead (see LINK.md).
 */
#ifndef LAKEPORT_WIN_CRT_MIN_STRING_H
#define LAKEPORT_WIN_CRT_MIN_STRING_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

void *memcpy(void *__restrict dst, const void *__restrict src, size_t n);
void *memmove(void *dst, const void *src, size_t n);
void *memset(void *dst, int c, size_t n);
int memcmp(const void *a, const void *b, size_t n);
size_t strlen(const char *s);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_WIN_CRT_MIN_STRING_H */
