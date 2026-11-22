# Android, Windows and Linux toolchains: inventory and next build routes

2026-11-10. Android has the local tools for a first runtime/Init cross-build.
Windows has a reachable native machine and MSVC tools, while the upstream-aligned
MinGW/LLVM toolchain remains unprovisioned in the locations checked. Linux has
native compilers and GTK development files. **No target runtime was built,
linked or executed in this inventory.** Tool availability is not platform support.
Web remains first priority and all six platform families remain in scope.
iOS execution remains pending; no Apple/device/emulator interaction was performed.

Evidence is under [platform-runtime-inventory](../../experiments/platform-runtime-inventory/README.md).
`local-receipt.json` records exact commands, paths, versions, target triples and
source hashes. `windows-receipt.json` and `windows-followup.json` record Windows
queries; `linked-windows.json` records the T3 identity check. The available T3
remote tools expose environment identity but no general remote shell operation;
read-only Windows queries used the existing direct `ssh windows-dev` alias after
checking it had no ProxyJump/ProxyCommand. No other linked machine was accessed,
no bare-metal route was used, and no credentials/configuration were printed.

## Actual tools

| Scope | Present | Missing or unestablished |
|---|---|---|
| Linux x86-64 t3-dev | `/usr/bin/gcc`, `g++` 13.3.0; `/usr/bin/clang`, `clang++` 18.1.3; GCC reports `x86_64-linux-gnu`, Clang reports `x86_64-pc-linux-gnu`; `/usr/bin/cmake` 3.28.3; Make 4.3; GTK4 4.14.5 and GTK3 3.24.41 through pkg-config | `ninja`, `ld.lld`, MinGW cross GCC/G++, Wine not on PATH; no `/usr/x86_64-w64-mingw32`; system `libuv`/`gmp` pkg-config development packages absent, although versioned runtime .so files exist |
| Local stock Lean | `/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux`, version 4.35.0, commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`; native Init/runtime archives and source/include tree present | These Linux archives are not Android or Windows artifacts |
| Android | `/home/ubuntu/Android/Sdk`; NDK `28.2.13676358` (r28c), Clang 19.0.1; SDK platforms android-35 and android-36; build-tools 35.0.0; command-line tools/sdkmanager 19.0; platform-tools/adb 37.0.1; OpenJDK/Javac 17.0.20.1 | No Android Lean runtime/Init link or executable receipt; APK/Gradle dependencies for a new probe were not resolved or built |
| Gradle | Cached distribution `/home/ubuntu/.gradle/wrapper/dists/gradle-8.14.3-all/10utluxaxniiv4wxiphsi49nj/gradle-8.14.3/bin/gradle` | No `gradle` on PATH; cached distribution presence is not a compatible Android Gradle Plugin/dependency resolution receipt; Gradle was not started |
| Linked Windows | T3 `windows-dev`, x64, reachable; Windows reports `10.0.26300`; PowerShell 5.1.26100.9711; VS Build Tools 2022 17.14.44 at `C:\BuildTools`; MSVC toolset directory 14.44.35207, cl file version 19.44.35229.0; Windows SDK 10.0.26100.0; CMake 3.31.6-msvc6 and Ninja 1.12.1 bundled in Build Tools | `cl`/CMake/Ninja are not in the non-developer shell PATH. No Lean/Lake, MSYS2, MinGW or standalone LLVM found in PATH and named standard/user roots; this is bounded discovery, not proof of whole-disk absence |

Windows compiler locations are
`C:\BuildTools\VC\Tools\MSVC\14.44.35207\bin\Hostx64\x64\cl.exe`
and the sibling `x86\cl.exe`. Only x64/x86 compiler directories were found;
no Windows ARM64 compiler was discovered. CMake is at
`C:\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe`;
Ninja is in the sibling `Ninja\ninja.exe`. Their exact paths are in the receipt.
The MSVC x64 ABI is conventionally described as `x86_64-pc-windows-msvc`; this
label was not obtained from a Clang target report because Clang was not found.

NDK root is `/home/ubuntu/Android/Sdk/ndk/28.2.13676358`. Its
`toolchains/llvm/prebuilt/linux-x86_64/bin` contains these actual API24 wrappers:

| Android ABI | Compiler wrapper stem | Reported `-print-target-triple` |
|---|---|---|
| arm64-v8a | `aarch64-linux-android24-clang++` | `aarch64-unknown-linux-android24` |
| armeabi-v7a | `armv7a-linux-androideabi24-clang++` | `armv7a-unknown-linux-android24` |
| x86 | `i686-linux-android24-clang++` | `i686-unknown-linux-android24` |
| x86_64 | `x86_64-linux-android24-clang++` | `x86_64-unknown-linux-android24` |

The installed NDK metadata gives API range 21–35 and four default ABIs above.
It also lists riscv64 as non-default with minimum API35; this inventory does not
promote that experimental entry to an Android app target. `clang --print-targets`
lists code generators, not SDK or runtime coverage. NDK toolchain/sysroot and
arm64 API24 libc/dl/log stubs were observed. The official NDK recommends its own
`build/cmake/android.toolchain.cmake`, with explicit ABI/API arguments, for CMake
cross-builds. [NDK CMake documentation](https://developer.android.com/ndk/guides/cmake)

## Common source and Init recipe

Use host Lean **4.35.0**, pin `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`, to emit
Init and the probe's Lean module as C. Keep source/import/compiler hashes and
emission receipts together. The existing `experiments/native-runtime/emit-init.py`
records the pinned binary (`bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`),
all 653 Init sources and available import artifacts; it must be run into a **new**
scratch directory for a new emission claim. Historical C archives/objects are
not a fresh emission or target-build receipt. No compiler is needed on Android;
Linux-generated C can be sent to a target C compiler.

Then compile all generated Init/probe C and matching runtime C++ **with the same
target toolchain, headers/configuration, pointer ABI and CRT**, build matching
libuv, and link a minimal initialization/allocation/pure-transition probe.
Extract runtime translation units from the pinned `src/runtime/CMakeLists.txt`
`RUNTIME_OBJS` list rather than guessing a small replacement runtime. Generate
`config.h`, `version.h`, and `githash.h` for the target; select C++20 and real
multithreading. For a small first probe use upstream built-in bignum
(`LEAN_USE_GMP` absent) and ordinary allocation (`LEAN_MIMALLOC` absent), avoiding
new GMP/mimalloc target dependencies. Do not copy Linux release `config.h`
unchanged: it defines `LEAN_MIMALLOC` and would contradict that selection.
A full upstream CMake configuration defaults to GMP and requires GMP ≥6.3.0;
`USE_GMP=OFF` is its supported built-in-bignum alternative.
[Pinned Lean build configuration](https://github.com/leanprover/lean4/blob/eb6cafb7290e8bd5f2937522d8d804f58f02bafc/src/CMakeLists.txt)

The local runtime source checkout is at `/dev/shm/lakeport-web-runtime/src/lean4`;
HEAD is the correct pin, but `src/runtime/uv/system.cpp` contains the disclosed
Wasm patch. Local libuv at its sibling `libuv` is commit
`e9f29cb984231524e3931aa0ae2c5dae1a32884e` (v1.48.0), but its CMakeLists carries
the Wasm patch. **Make isolated committed-source copies for new native probes**;
do not reset or reuse patched working files as if they were unmodified stock
sources. No source copy or build occurred here.

Full stock runtime configuration also requires matching OpenSSL 3 development
inputs. They were not found for Android/Windows. The bounded Init-only route
already used by the Apple probe omits `openssl.cpp` (an initialization no-op plus
version query at this pin); the current generated Init C contains no reference
to `lean_openssl_version`. A new target link/symbol inventory must confirm that
scope. If used, disclose **stock source with a restricted runtime source set,
no OpenSSL/TLS capability**, not a complete stock runtime build; no dummy export
or network fallback is acceptable. Full runtime/Std networking needs real
target OpenSSL and expanded tests. [Pinned runtime list](https://github.com/leanprover/lean4/blob/eb6cafb7290e8bd5f2937522d8d804f58f02bafc/src/runtime/CMakeLists.txt)

## Next Android build route

The first executable task can use **arm64-v8a, API24**, followed separately by
x86_64 API24; this is a proposed probe baseline, not a support floor. libuv 1.48.0
itself lists Android as Tier3 with an API24 example, so choosing API21 solely
because NDK wrappers exist would introduce an unnecessary untested combination.
[Pinned libuv platform table](https://github.com/libuv/libuv/blob/v1.48.0/SUPPORTED_PLATFORMS.md)

Prepare a new probe CMake project using the common recipe above, then its
concrete configure/build invocation is:

```sh
# TASK is a new isolated probe source directory, prepared by the next task.
cmake -S "$TASK" -B "$TASK/build-arm64-api24" \
  -DCMAKE_TOOLCHAIN_FILE=/home/ubuntu/Android/Sdk/ndk/28.2.13676358/build/cmake/android.toolchain.cmake \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-24 \
  -DANDROID_STL=c++_shared -DCMAKE_CXX_STANDARD=20 \
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DCMAKE_BUILD_TYPE=Release
cmake --build "$TASK/build-arm64-api24" --parallel 2
```

This is a recipe for the **next** project, not an existing runnable project or
successful configure. Include pinned libuv via `add_subdirectory`, with tests
and shared libuv disabled and PIC enabled. Its Android CMake branch supplies
Android/Linux source files and `dl`; pthread is part of Bionic libc, so do not
transplant a Linux `-lpthread` dependency. Compile runtime/Init with matching
NDK configuration and link the probe with the C++ driver. For an Android app,
place runtime/Init inside one JNI shared library, preserve PIC throughout, and
package the matching `libc++_shared.so`. A standalone probe executable may be a
first link artifact but does not establish that an APK can load it.
[NDK C++ runtime guidance](https://developer.android.com/ndk/guides/cpp-support)

Do **not** blindly copy Lean's static-executable `-ftls-model=local-exec` into a
JNI `.so`. Use the NDK's target/API-selected TLS model; Android has ELF TLS from
API29 and NDK r26+ uses emutls below that baseline. Test thread initialization,
foreign callbacks and cleanup on the real runtime later. Keep stack setup,
exceptions, signals, process/file interfaces, permissions and libuv failure
behavior visible; Android defines Linux platform macros but has its own sandbox.
`platform.cpp` at this Lean pin consequently reports Linux on Android; that is
not Android capability evidence. [Android linker/TLS rules](https://android.googlesource.com/platform/bionic/+/HEAD/android-changes-for-ndk-developers.md)

No NDK/JDK provisioning is needed for the initial restricted runtime link.
Full OpenSSL support and a new APK's AGP/artifact dependencies may require
provisioning. JNI reference/thread affinity, Activity recreation, main-thread
Views/IME/accessibility and packaged native-library loading remain subsequent
adapter obligations. No device/emulator was listed, opened, installed or driven.
[Official JNI guidance](https://developer.android.com/ndk/guides/jni-tips)

## Next Windows route: distinguish existing MSVC from stock GNU artifacts

Pinned Lean CI uses **MSYS2 clang64**, installs clang/CMake/GMP/libuv/OpenSSL and
uses Lean LLVM targeting `x86_64-w64-windows-gnu`. That is the upstream-aligned
route; MSVC's presence does not make stock GNU C++ archives interchangeable.
[Lean 4.35 CI setup](https://github.com/leanprover/lean4/blob/eb6cafb7290e8bd5f2937522d8d804f58f02bafc/.github/workflows/build-template.yml),
[pinned Windows matrix](https://github.com/leanprover/lean4/blob/eb6cafb7290e8bd5f2937522d8d804f58f02bafc/.github/workflows/ci.yml)

Two coherent next tasks are available, with different receipts:

1. **Use existing MSVC for a bounded source-runtime probe.** Sync freshly emitted
   C and isolated pinned runtime/libuv source to `windows-dev`. Use its existing
   `C:\BuildTools\VC\Auxiliary\Build\vcvars64.bat` in a process-local developer
   command prompt, the absolute CMake/Ninja paths above, C++20 and appropriate
   generated-C mode. Compile every C/C++ dependency and the probe consistently
   with the same MSVC CRT selection (`/MT` for the first static-runtime executable
   is consistent with Lean's MSVC branch). Build native libuv for Windows; use
   built-in bignum and ordinary allocation, generating Windows-specific headers
   and `LEAN_WINDOWS`, with the pinned Windows stack setting. Link real SDK
   dependencies (libuv's list includes ws2_32/iphlpapi/userenv/psapi/advapi32/
   user32/dbghelp/ole32/shell32; Lean adds bcrypt). Do not add Unix pthread flags.
   Audit compiler/link failures rather than assuming the full Lean build works
   under MSVC. No matching runtime/Init objects or MSVC compile/link receipt
   currently exists. A DLL/JNI-style embedding would require a separate CRT,
   export and ownership audit; this initial task is only an executable probe.
2. **Provision the upstream-aligned GNU route** if stock Windows release
   compatibility is required: matching Lean 4.35 Windows tools/headers and
   MSYS2 clang64 or the pinned Lean LLVM GNU target, plus target-built matching
   dependencies. These were not installed in this task. Rebuild generated
   Init/probe C for Windows; no Linux/macOS/Wasm archives can be reused. Native
   execution on the already linked Windows machine is available after a link;
   Linux Wine is absent and unnecessary for that path.

MSVC versus GNU is therefore a build/CRT compatibility choice, not evidence that
Windows is blocked or supported. All linked modules must agree on runtime
library settings and allocator/ownership boundaries.
[Microsoft CRT option requirements](https://learn.microsoft.com/en-us/cpp/build/reference/md-mt-ld-use-run-time-library?view=msvc-170)

## Linux adapter and evidence limits

Existing native 4.35 execution/proof receipts need not be repeated. The installed
release includes native `libInit.a` and `libleanrt.a`; use its own `leanc` and
matching headers for an initial host executable. A clean **runtime rebuild**
would still need explicit dependency/configuration receipts: local system
libuv/GMP development metadata was not found, and release archives are existing
binary inputs, not source-rebuild evidence. OpenSSL development metadata is
3.0.13. If rebuilding, use isolated pinned libuv, built-in bignum/ordinary
allocation or provision the exact chosen dependencies as above.

GTK4 dev headers/pkg-config are already present, enabling a bounded native
editable-control adapter task once the host protocol is stable. The required
work is main-loop/thread routing, exact object/handle ownership and callbacks,
accessible editable text with preedit/commit/surrounding-text/cursor contracts,
focus/layout, errors and lifecycle/disposal. Keep diff/state decisions in Lean.
Distribution dependencies, Wayland/X11 behavior, IME corpus, accessibility tree
and visible execution need separate evidence; installed headers prove none of
those. This is an available implementation route, not a new renderer decision.

| Platform | Existing receipt retained | New result from this inventory |
|---|---|---|
| Web | Compiled Lean Wasm pilot and its bounded browser/ABI evidence | No repeat or new claim; priority unchanged |
| Linux | Native 4.35 executable/proof work | Local build/UI tooling inventoried; no adapter execution |
| macOS | Prior bounded native-runtime evidence | No access/rebuild/execution |
| iOS | Device/simulator cross-link/package evidence; execution pending | No Apple/device work |
| Android | No runtime/Init target artifact established here | NDK/JDK/SDK available; cross-build unattempted |
| Windows | No Lakeport runtime/Init target artifact established here | Reachable x64 environment; native MSVC tools discovered; build unattempted |

Next work is bounded: prepare and cross-link the Android arm64/API24 restricted
runtime/Init probe; run the existing-tool MSVC source-runtime compatibility probe
or provision the stock GNU path; implement one Linux native-control host-protocol
consumer after interfaces settle. Keep artifact linking, packaged loading and
observed execution as separate gates. No full runtime build, installation,
download, global setting, commit or additional agent was used for this inventory.
