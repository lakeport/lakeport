> Superseded build recipe: the LP2 singleton adapter described below has been
> deleted for pre-release ABI5/schema3. Current builds compile
> `packages/lakeport-web/host/lakeport_runtime.c` directly with the real UCRT
> and Lean headers. Public pointers are `uintptr_t`; each HostApp owns its
> handle. No 32-bit pointer adapter or low-address linking is supported.
> `../run_schema3_native_test.sh` records canonical decoder/mirror execution
> and full production translation-unit compilation on Windows. This does not
> establish production-root linking or native interactive conformance.
> The remainder documents the historical toolchain investigation only.

# Lakeport Windows x64 — Lean 4.35 runtime closure: compile & link contract

The 2026-11-13 results below remain historical accepted evidence. The application
packager gained an explicit dynamic MSVC STL route on 2026-11-16 (section 7).
Its bundled non-system VC DLLs are counted separately from unresolved imports;
the original runtime cache, Lean archives and baseline receipts were not replaced.

Status (2026-11-13, windows-dev, Windows 10.0.26300, built from Linux by
`build_windows_runtime.sh` + `runtime/run_link_test.sh`):

| Gate | Result |
|---|---|
| Entry2 closure (177 Lean-emitted modules) compiles with the official Lean 4.35.0 Windows clang | **pass** (0 failures, 73 s at `-P 2`) |
| Explicit clang flags == `leanc.exe -c -O3 -DNDEBUG -w` | **byte-identical object** (probe `CodecExact.c`) |
| Content-keyed cache reuse | **pass** (rerun = HIT, 8 s, nothing rebuilt; `--check` exit 0) |
| Standalone Win64 `.exe` with frozen shim + workspace-board app C + closure + Std/Init/leanrt | **pass**: `lp2_init` OK, initialize Request2 → `LP2_FRAME_INSTALLED`, Reply2 decoded (413 ops, LPST 200 ops), `lp2_dispose` OK |
| DLL imports | **only OS DLLs / UCRT API sets**, 0 non-system |
| Clean dir + `PATH=C:\Windows\System32` rerun | **pass** (both exes exit 0) |
| MSVC-target C++ TU using D2D1 + DirectWrite + WIC + DWM + WinHTTP links with the Lean clang/lld | **pass** (all HRESULTs 0 at runtime) |
| `-mwindows` GUI-subsystem link | **pass** (subsystem 2, `main()` entry still works) |
| Real Direct2D window rendering | **not tested here** (Child 2B) |
| Custom application manifest (DPI awareness) in place of Lean's | **not tested** (see §6) |

## 1. Cache (windows-dev)

```
C:/Users/russell/Lakeport/windows-runtime-435-cache/
  libComponentEntry2Closure.a   177 members, llvm-ar --format=gnu rcsD (deterministic), byte-order member order
  libStd.a                      verified copy of <tc>/lib/lean/libStd.a (the toolchain ships it; no rebuild needed)
  manifest.json                 schema lakeport.windows-runtime-cache/1
  inputs.sha256                 "sha256  file.c" per input, byte-order sorted (sha256sum format)
  src/closure-c/*.c, src/vars.env   last synced sources (hash-verified on the VM after sync)
```

Toolchain: `C:/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows`
(`Lean (version 4.35.0, x86_64-w64-windows-gnu, commit eb6cafb7…bafc, Release)`, `clang version 23.1.0`).

Current build (cache key `5131cb0743b62fd4e58a63c1fa12e4dbcf0e572aac2e1831e907f401589c1951`):

| Output | sha256 | bytes |
|---|---|---|
| libComponentEntry2Closure.a | `af696746bb76b5eb92ef665b7bdd7c4247b885170e6bc8a63c1e8f8eb4560f8e` | 9541466 |
| libStd.a | `d0371b1fdd5aee864b7eb9e13e1427f14a27fd5bcc51b65588bac333cd0210d2` | 30155666 |
| inputs.sha256 (= inputs_digest) | `b6aacf1484f3c9172cb39e37eb617274006f9c8f73663c48f9729ca0d3c2a201` | |

Inputs: `experiments/component-view-producer/entry2-root/closure-c` (178 files, the same closure the
Linux packager links via `DesktopPackager.ensureLinuxClosureArchive`) minus `ComponentEntry2Root.c`
(the demo root; its `lakeport_lp2_create/step` exports belong to the app being linked). Add
`--exclude-stem <Stem>` for any app/SDK module that the app's own generated C also defines (none for
workspace-board or css-conformance-gallery: their 24/32 modules do not overlap the closure; all their
external `initialize_*` references resolve to closure modules or `initialize_Init`).

Cache key = sha256 over: schema, `inputs_digest`, excluded stems, the compile-flag template, and the
remote toolchain identity (path, clang version/target, lean version, sha256 of `clang.exe`,
`llvm-ar.exe`, digest of `include/{lean,clang}`, sha256 of libStd/libInit/libleanrt/libuv/libgmp/
libc++/libc++abi/libunwind/libpthread). A HIT requires the key to match **and** the archive, libStd
copy and inputs list to still hash to the recorded values **and** the toolchain libStd to be unchanged.

`manifest.json` keys: `schema, cache_key, created_utc, build_host, cache_dir, toolchain_path,
lean_version, clang_version, clang_target, clang_sha256, llvm_ar_sha256, toolchain_include_digest,
toolchain_archive_sha256{LIBSTD,LIBINIT,LIBLEANRT,LIBUV,LIBGMP,LIBC__,LIBC__ABI,LIBUNWIND,LIBPTHREAD},
compile_flags[], leanc_equivalence, leanc_equivalence_probe, jobs, source_dir_local, excluded_stems[],
inputs_count, inputs_digest, inputs_list, inputs_list_sha256, objects_digest, closure_archive,
closure_archive_sha256, closure_archive_bytes, closure_archive_members, libstd, libstd_source,
libstd_sha256, libstd_bytes, frozen_lp2_h_sha256, frozen_lp2_shim_c_sha256, timings_seconds{sync,compile,archive}`.
A local copy is written to `$LAKEPORT_WIN_RUNTIME_TMP/windows-runtime-cache-manifest.json`.

```bash
packages/lakeport-desktop/windows/build_windows_runtime.sh            # build or reuse; prints the two archive paths
packages/lakeport-desktop/windows/build_windows_runtime.sh --check    # exit 0 = HIT, 3 = miss/stale
packages/lakeport-desktop/windows/build_windows_runtime.sh --force    # rebuild
packages/lakeport-desktop/windows/runtime/run_link_test.sh            # standalone link test (evidence in $LAKEPORT_WIN_RUNTIME_TMP/link-test)
```

## 2. The toolchain has no C library headers

The Lean Windows toolchain ships only freestanding headers (`include/clang`: stddef, stdint,
stdatomic, limits, float, …) plus `include/lean`. `leanc.exe` compiles with
`-nostdsysteminc -nobuiltininc -isystem <tc>/include/clang -isysroot <tc>` (seen via `leanc -###`).
Lean-emitted C needs nothing else; **anything including `<stdio.h>`, `<string.h>`, `<windows.h>`
fails** under that target. There are no mingw-w64 headers or libc++ headers on windows-dev
(Git-for-Windows `/ucrt64` has none either). Hence two TU classes:

### 2a. Lean-ABI TUs (generated app `.c`, the closure, `lp2_win_adapter.c`)

```
LEAN_CFLAGS = --target=x86_64-w64-windows-gnu -O3 -DNDEBUG -w -nostdinc --sysroot=$TC
              -isystem $TC/include/clang -I $TC/include -pthread -fstack-clash-protection
              -ffp-contract=off -mno-incremental-linker-compatible -fdata-sections -ffunction-sections
```
(`$TC` in Windows form, e.g. `C:/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows`;
`$TC/bin/clang.exe`.) This is byte-identical to `leanc.exe -c -O3 -DNDEBUG -w`.

The frozen shim is compiled **unmodified** through `runtime/lp2_win_adapter.c` (which
`#include "lp2_shim.c"` exactly like the Linux packager's adapter and iOS/macOS `lp2_ios_adapter.c`):
```
clang $LEAN_CFLAGS -isystem packages/lakeport-desktop/windows/runtime/crt-min \
      -I packages/lakeport-web/host -I packages/lakeport-desktop/windows/runtime \
      -DLP2_ROOT_INIT=initialize_LakeportAppRoot -c lp2_win_adapter.c -o lp2_win_adapter.o
```
`runtime/crt-min/string.h` only declares `memcpy/memmove/memset/memcmp/strlen` (UCRT exports) so the
shim's `#include <string.h>` resolves under `-nostdinc`.

**Do not use `lp2_in_buf()/lp2_public_buf()/lp2_held_buf()` on Win64.** They are 32-bit offsets;
the PE image is mapped above 4 GiB (observed image base `0x7ff7…` with ASLR + high-entropy VA,
default preferred base `0x140000000`), and the shim returns `0` for any address > `UINT32_MAX`
(observed `lp2_in_buf() == 0`). Use `lp2_win_adapter.h`: `lp2i_write_input`, `lp2a_input_ptr`,
`lp2_read_public`, `lp2_read_held`, `lp2a_public_ptr`, `lp2a_held_ptr`. (Linux's `-no-pie` trick has
no safe Windows equivalent; `--image-base` below 4 GiB + `--disable-dynamicbase` was not pursued.)

### 2b. Host TUs (Win32 / Direct2D / DirectWrite / CRT users) — MSVC target, SDK headers

```
K=C:/Program Files (x86)/Windows Kits/10 ; KI=$K/Include/10.0.26100.0 ; KL=$K/Lib/10.0.26100.0/um/x64
MSVC=C:/BuildTools/VC/Tools/MSVC/14.44.35207
HOST_CFLAGS = --target=x86_64-pc-windows-msvc -O2 -D_CRT_SECURE_NO_WARNINGS
              -isystem $MSVC/include -isystem $KI/ucrt -isystem $KI/um -isystem $KI/shared
C:    clang $HOST_CFLAGS -std=c11 ...
C++:  clang $HOST_CFLAGS -std=c++17 -fno-exceptions -fno-rtti ...
```
Same `clang.exe` (it is multi-target). These objects are COFF and link fine in the MinGW-mode lld
link below (C ABI is identical on x64; CRT calls bind to the same UCRT). Requirements found:

* Link `runtime/lp2_win_msvc_compat.c` (defines `_fltused`; clang's MSVC target references it from
  any TU using floating point, and MinGW startup does not define it).
* SDK headers embed `/DEFAULTLIB:uuid.lib` → pass `-L "$KL"` so lld finds `Uuid.Lib`. No libcmt/
  oldnames directives are emitted by the gcc-style driver, so no MSVC CRT gets pulled.
* C++: no C++ runtime is available for the MSVC ABI (no msvcprt/vcruntime in this link, and the
  toolchain's libc++ is Itanium-ABI/mingw with no headers shipped). So: no STL, no exceptions, no RTTI,
  and **define MSVC-mangled `operator new/delete`** yourself if you use `new`
  (verified: without them lld reports `operator new(unsigned __int64)` / `operator delete(void*, unsigned __int64)`
  undefined; with a 4-line malloc/free definition it links and runs). COM-only DirectWrite/D2D code
  needs none of this (`d2d_dwrite_link_check.cpp`).
* C (COBJMACROS) alternative: the SDK `d2d1.h` has C definitions only via `D2D_USE_C_DEFINITIONS`
  and lacks `ID2D1Factory_Release`-style macros (call `p->lpVtbl->Release(p)`); IIDs in C need
  `INITGUID` or dxguid; SDK `dwrite.h` is C++-only. **Recommendation: write the D2D/DirectWrite
  host in C++ (MSVC target, rules above); keep everything that includes `lean.h` in 2a.**
* Host TUs must not include `lean/lean.h` (keep Lean object handling inside the adapter/shim).
  They include `lp2.h` (stdint only) + `lp2_win_adapter.h`.

## 3. Link line (exact, as used by the passing link test)

```
$TC/bin/clang.exe --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread \
  -Wl,--gc-sections -Wl,--stack,104857600 \
  [-mwindows]                                   # GUI exe: subsystem 2 (verified); omit for console
  -o <app>.exe \
  <host objs (2b)> lp2_win_msvc_compat.o lp2_win_adapter.o <app generated objs (2a)> \
  C:/Users/russell/Lakeport/windows-runtime-435-cache/libComponentEntry2Closure.a \
  C:/Users/russell/Lakeport/windows-runtime-435-cache/libStd.a \
  -Wl,--start-group $TC/lib/lean/libInit.a $TC/lib/lean/libleanrt.a -Wl,--end-group \
  -L $TC/lib -lc++ -lc++abi -lunwind -luv -lgmp \
  -lpsapi -luser32 -ladvapi32 -liphlpapi -luserenv -lws2_32 -ldbghelp -lole32 -lshell32 -lgdi32 -lbcrypt -licu -lm \
  -Wl,--whole-archive -L $TC/lib/lean -lleanmanifest -Wl,--no-whole-archive \
  -L "$KL" -ld2d1 -ldwrite -lwindowscodecs -ldwmapi -lwinhttp     # host-only SDK import libs (D2D host)
```
Notes:
* Order: objects → closure → libStd → {libInit, libleanrt} group → libc++/abi/unwind, libuv, gmp →
  system import libs. This mirrors `leanc --print-ldflags` (`-lStd --start-group -lInit -lleanrt
  --end-group -lc++ -lc++abi … -luv … -licu --gc-sections -lm -lbcrypt -pthread --whole-archive
  -lleanmanifest`) minus `-lleancpp -lLean -lLake -lLeanExport -lssl -lcrypto -lcrypt32` (unused by
  LP2 apps; nothing undefined without them).
* `-static` is required: without it `-lpthread` resolves to `libpthread.dll.a` →
  `libwinpthread-1.dll` (not an OS DLL). With `-static` libc++, libc++abi, libunwind, winpthread are
  linked statically. The MinGW driver appends crt2.o/crtbegin/crtend, `-lmingw32 -lmingwex
  -lmoldname -lucrtbase -lkernel32 …` and compiler-rt builtins itself; the CRT is UCRT.
* `-licu` binds to the OS `C:\Windows\System32\icu.dll` (libleanrt's timezone code needs
  `ucal_*`/`u_strFromUTF8`; omitting it fails the link). Requires Windows 10 1903+.
* `--stack,104857600` = Lean's 100 MiB main-thread stack (as leanc).
* Entry point: `int main(int, char**)` works for both console and `-mwindows` (MinGW crt2 calls
  `main`); use `-municode` for `wmain`/`wWinMain`. Under `-mwindows` there is no console: stdout is
  discarded unless redirected (exit code still observable).
* MSVC SDK import libs (`d2d1.lib` …) are consumed directly by lld; `-l<name>` finds `<name>.lib`
  via `-L "$KL"`.

## 4. Import-library availability

| Library | Lean toolchain `lib/` (mingw `.a`) | Windows SDK `um/x64` (`.lib`) |
|---|---|---|
| kernel32, user32, gdi32, ole32, shell32, advapi32, ws2_32, userenv, iphlpapi, psapi, dbghelp, bcrypt, crypt32 | yes | yes |
| ucrtbase / msvcrt (UCRT `api-ms-win-crt-*`) | yes (`libucrtbase.a`, `libmsvcrt.a` = UCRT flavour) | (ucrt.lib, not used) |
| icu (`icu.dll`) | yes (`libicu.a`) | — |
| **d2d1, dwrite, windowscodecs, dwmapi, winhttp, uuid** | **no** | yes (`d2d1.lib`, `dwrite.lib`, `windowscodecs.lib`, `dwmapi.lib`, `winhttp.lib`, `Uuid.Lib`) |
| oleaut32, comctl32, imm32, shcore, uxtheme, winmm, version, comdlg32 | no | yes (SDK; not exercised) |

## 5. Observed import lists (dumpbin /dependents)

`lp2_link_test.exe` (6426112 B): KERNEL32, ADVAPI32, USER32, SHELL32, ole32, WS2_32, IPHLPAPI,
USERENV, bcrypt, dbghelp, icu.dll (all `C:\Windows\System32`) + api-ms-win-crt-{stdio, runtime,
locale, heap, private, string, convert, environment, math, filesystem, time, multibyte,
utility}-l1-1-0 (API sets, files in `System32\downlevel`). **0 non-system DLLs.**

`d2d_dwrite_link_check.exe` (115712 B): d2d1, DWrite, dwmapi, WINHTTP, ole32, USER32, GDI32,
SHELL32, KERNEL32 + api-ms-win-crt-{stdio, runtime, locale, heap, private, string, math,
environment}. **0 non-system DLLs.** UCRT API sets mean Windows 10+ (or the UCRT redistributable).

## 6. Open / unknown

* GUI rendering, input, DPI and message-loop behaviour of the real D2D host: Child 2B.
* App manifest: `-lleanmanifest` embeds Lean's RT_MANIFEST (asInvoker, `activeCodePage`,
  supportedOS Vista…Win10). A host wanting DPI awareness must replace it (drop `-lleanmanifest`,
  link its own `.res`, e.g. from the SDK `rc.exe`, carrying those settings plus `dpiAwareness`);
  linking two RT_MANIFEST resources is expected to collide. Untested.
* `DwmIsCompositionEnabled` returned S_OK with FALSE in the ssh (non-interactive) session; not a
  link issue.
* Only workspace-board's app C was linked; other apps should link the same way if their modules
  do not duplicate closure modules (else pass `--exclude-stem`).
* The closure C is the Linux-emitted Lean C (`closure-c`, receipt-hashed); it compiled for the
  Windows target without changes. No Windows-run conformance of the closure beyond this one
  initialize round trip is claimed.

## 7. Continuation audit: exact inventory and trust (2026-11-13)

The requested **840 closure files are not the inventory of this cache**. The
available generated closure directory contains 178 C translation units; excluding
`ComponentEntry2Root.c` yields exactly 177 input hashes and 177 archive members.
The continuation audit compares the ordered archive member names against every
input stem, not just the member count. The separate toolchain-owned `libStd.a`
has 494 members and is copied byte-for-byte, not compiled by this script. These
counts must not be added or presented as 840 compiled project modules. This
bounded app link establishes resolution of its selected symbols, not coverage
of an absent 840-file closure or all possible apps.

Trust includes the existing Linux-emitted C, the pinned upstream Windows Lean
compiler/headers/static libraries and startup objects, bundled clang/lld/ar,
MSVC/SDK headers and import libraries, frozen shim, handwritten adapter, borrowed
native Wire2 codec, and Windows loader/system DLLs. Cache hashes bind bytes and
recorded identities; they do not replay Lean checking or prove C/runtime
correspondence. DLL auditing covers direct PE imports; it does not enumerate
all dynamically loaded or transitive modules. Clean-directory execution tests
runtime availability on this Windows installation only.

The continuation hardens the standalone check to reject truncated public frames,
nonproductive initialization replies, empty dependency listings and unexpected
clean-run PATH. Local scratch resolves under `wave2-thread2`, the SSH target is
restricted to `windows-dev`, and remote link scratch is restricted to
`wave2-win`. The link test now checks the cache without rebuilding on a miss.
No compile lock is created, moved, replaced or removed by these checks.

Continuation receipts and exact inventories: `evidence/windows-runtime-audit-20261113/`.
Existing cache build receipts retain their original paths and timestamps.
GUI rendering, DPI/IME/accessibility, packaging/signing/installation, other app
closures, full runtime conformance and proof-to-runtime correspondence remain
outside this standalone runtime gate.

## 7. Application plugins using MSVC STL (2026-11-16)

`build_windows_app.sh` compiles host/plugin objects with
`--target=x86_64-pc-windows-msvc -fms-runtime-lib=dll`. Lean-emitted C and its
GNU/libc++ runtime route remain unchanged. The plugin interface is C only:
borrowed UTF-8 buffers and opaque native pointers/callbacks, not C++ containers,
CRT FILE objects, exceptions or ownership requiring another runtime to free it.
The MSVC STL and GNU libc++ types are not ABI-compatible and are not exchanged.

The MSVC 14.44.35207 x64 import-library directory is included in the final GNU
link, with `-lvcruntime` and the existing Lean toolchain's explicit
`libmsvcrt.a`, `libucrtbase.a`, and `libmingwex.a` compatibility archives. This
preserves MinGW startup compatibility while satisfying the MSVC DLL runtime's
imports. No `/NODEFAULTLIB`, suppressed default-library directive, static MSVC
CRT or pretend `liblibcpmt.a` is used. The app builder defines
`LAKEPORT_MSVC_STL_RUNTIME=1`, disabling the old malloc-backed operator shims;
real MSVC new/delete semantics come from the runtime. The old standalone link
fixture still has its earlier contract and receipts.

`runtime/stage_msvc_runtime.sh` walks the actual PE import closure. Recognized
VC runtime DLLs must come from the versioned installed redistributable directory
`VC/Redist/MSVC/14.44.35112/x64/Microsoft.VC143.CRT`, even when System32 already
contains copies. Required DLLs are copied beside the executable and recursively
inspected; source/copy hashes must match. Missing VC files, unsafe dependency
names and unknown non-system imports reject. The existing OS/API-set import
policy is retained. The receipt records per-DLL origins/hashes, runtime link
library origins/hashes, actual non-system count and unresolved count. The CLI
verifies those DLL hashes and copies exactly the audited DLL entries to its final
distribution. UCRT remains an OS dependency; GNU libc++/abi/unwind stay static.

Observed with the frozen production WinHTTP/WinRT JSON transport consumer:
Clang/GNU final link and normal CLI package pass; three VC DLLs stage; loaded-module
inspection confirms app-local MSVCP/VCRUNTIME and a single System32 UCRT. Real
scoped HTTP/admission/expiry and C-compiled Lean 524291-byte transfer pass under
this route. Missing redistributable and an actual PE's undeclared DLL reject.
The packaged existing workspace-board renders a native headless frame. Its SSH
interactive smoke opened an invisible window and painted zero frames: that GUI
gate failed and is retained, not inferred from the headless result. No interactive
transport UI flow or universal C++ binary compatibility is claimed.

App-local redistribution uses the installed Visual Studio redistributable inputs,
subject to its license; no global runtime install or copying from PATH occurs.
Microsoft documents [app-local deployment](https://learn.microsoft.com/en-us/cpp/windows/choosing-a-deployment-method)
and [CRT ownership boundaries](https://learn.microsoft.com/en-us/cpp/c-runtime-library/potential-errors-passing-crt-objects-across-dll-boundaries).
See `evidence/windows-package-runtime-20261116/verification.json` for exact source,
artifact and retained failure hashes. New remote application builds default to
unique directories under `~/.cache/lakeport/tasks/windows-apps`.
