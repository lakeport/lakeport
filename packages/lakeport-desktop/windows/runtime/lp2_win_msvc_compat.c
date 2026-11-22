/*
 * Lakeport Windows x64 — support symbols for MSVC-target (x86_64-pc-windows-msvc) host objects
 * linked by the Lean toolchain's ld.lld in MinGW mode.
 *
 * clang's MSVC target emits a reference to `_fltused` from any TU that uses floating point
 * (MSVC's CRT normally defines it in libcmt/msvcrt startup objects, which a MinGW link does not
 * use). Defining it here satisfies the reference; it carries no behaviour.
 *
 * Compile with either target; link exactly one copy into every .exe containing MSVC-target TUs.
 */
int _fltused = 0x9875;

/* clang's MSVC target emits `__chkstk` stack probes for frames > 4 KiB; the MinGW-mode link has no
 * MSVC CRT. MinGW's compiler-rt `___chkstk_ms` has the identical x64 contract (probe RAX bytes below
 * RSP page by page, clobber only R10/R11/flags, leave RSP unchanged), so forward to it. */
#if defined(__clang__) || !defined(_MSC_VER)
__asm__(".text\n.globl __chkstk\n__chkstk:\n    jmp ___chkstk_ms\n");
#endif
