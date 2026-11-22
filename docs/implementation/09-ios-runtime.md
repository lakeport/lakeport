# iOS runtime cross-link probe

2026-11-10. **Passed simulator cross-link and bundle packaging for x86_64 iOS; runtime execution remains unobserved because the approved device tool rejected installation due to an existing session claim.** **Passed separate arm64 iOS device cross-link and bundle packaging as well.** No simulator or device app launch has occurred. This extends the successful macOS probe in [06](06-native-runtime.md), without using its macOS object files for iOS.

## Reproducible inputs and boundary

Task directory on `macos-vm`: `/Users/russell/lakeport-native-runtime/ios435`. At entry the VM had 24 GiB RAM, 8 CPUs and 112 GiB free. Builds use at most two parallel jobs, existing Xcode 26.6 and SDKs 26.5. No global tools/settings or signing account were changed, and no bare-metal access occurred.

The checked-in recipes are under `experiments/native-runtime/`: `prepare-ios.sh`, `emit-init.py`, `CMakeLists-ios.txt`, `patch-ios-source.py`, `verify-init.py`, `build-ios.sh`, `package-ios.sh`, `receipt-ios.sh`, and `ios-app.m`. Preparation runs on macOS with `LEAN_RELEASE_INCLUDE` pointing at the verified stock 4.35 release `include/` directory; it verifies all downloaded archive hashes before extraction. Copy recipe `CMakeLists-ios.txt` to task `CMakeLists.txt`. Run `emit-init.py LEAN_RELEASE_ROOT OUTPUT_DIRECTORY` with the verified Linux release, then sync its output to task `generated/`. Run `bash build-ios.sh simulator` and `bash build-ios.sh device` sequentially, followed by the corresponding `package-ios.sh` only after a successful build.

Lean source is pinned to `eb6cafb7290e8bd5f2937522d8d804f58f02bafc` (4.35). All 653 Init C modules were freshly emitted using that actual stock 4.35 compiler, with zero emission failures. All 653 Lean sources were also hash-compared against the pinned source archive, and all emitted C files against the manifest, with zero mismatches (`verify-init.py`). No previous-stage bootstrap C or macOS Init object archive is used. The emission manifest hashes both each Lean source and its emitted C; its SHA256 is `25839d1311543a7569dfac2d8f33bee71c8fb5463018cff42fc66d761cc8e68d`. The same `Transition.c` and `driver.c` as the macOS probe form the handler and runtime/init/allocation checks.

| Input | SHA256 |
|---|---|
| CMake 3.31.6 macOS universal archive | `330b9514f5112e5ed4fb08b8b05803b776fd9b539a6ae12927d14dcc0ee2ba8d` |
| Lean source commit archive | `a947ac7d535edf26ca5a2542615f8ba4b50756e099cd6c8913f789de96b6b92c` |
| libuv 1.48.0 source archive | `8c253adb0f800926a6cbd1c6576abae0bc8eb86a4f891049b72f9e5b7dc58f33` |

CMake's archive hash was independently matched to Kitware's published release SHA256 list. Source URLs and fixed digests are in the preparation script. libuv 1.48.0 is the version pinned by this Lean source's upstream build. Each target compiles its own libuv, runtime, Init, handler and harness objects. Simulator target is `x86_64-apple-ios18.0-simulator`; physical-device target is `arm64-apple-ios18.0`. Target-specific version metadata and the pinned source hash are generated in each build directory.

## Runtime choices and diagnosed restrictions

The runtime source list is taken from pinned upstream `src/runtime/CMakeLists.txt`. Multithreading is enabled using `LEAN_MULTI_THREAD`; upstream built-in bignum and the ordinary allocator are selected by leaving `LEAN_USE_GMP` and `LEAN_MIMALLOC` undefined. This avoids transporting incompatible GMP/mimalloc binaries; no threadless or fake runtime is substituted. Runtime/module initialization and actual string allocation remain in the harness.

The only omitted runtime translation unit is `openssl.cpp`. At this pin it defines no-op initialization/finalization and the `lean_openssl_version` query. Init and the harness do not reference that export; no implementation is substituted. This build provides no OpenSSL/TLS capability. Using full Std networking/TLS later requires a real matching dependency build and expanded link/runtime validation.

The first runtime compilation exposed `debug.cpp`'s optional external GDB launcher calling `system()`, unavailable in the iOS SDK. The recorded patch includes `TargetConditionals.h` on Apple and excludes only the G/g external-launcher branch when `TARGET_OS_IPHONE` is true. Assertions, debugging state, runtime initialization and failure paths remain. This is an explicit source adaptation, not stock unmodified iOS support. Earlier generated-header omissions (`LEAN_IS_STAGE0`, `githash.h`) were diagnosed and supplied with pinned values; failure logs remain remote for inspection.

Apple's `__APPLE__` branch also reports `System.Platform.osx` true on iOS at this source pin. Subprocess, file, signal, stack-guard, task-thread and libuv availability require actual target evidence; a successful link alone cannot establish their sandbox behavior. No capability is inferred from macOS or another Apple target.

## Launch boundary

`ios-app.m` is a small UIKit shell that runs the existing probe on the main thread and displays its result in an accessibility-identified label. Packaging creates a bundle with identifier `org.lakeport.RuntimeProbe`; the simulator bundle receives only ad-hoc local signing. The device bundle has no provisioning profile or signing-account configuration.

No simulator boot, install, launch or interaction is performed through SSH/simctl. After successful packaging, use the linked macOS environment's approved `device_list`, `device_open` and returned `agent-device` command to install/launch the simulator bundle and inspect `lakeport-runtime-result`. A device-tool attempt opened the specifically approved iPhone 17e (iOS 26.5, device ID `9DB68F25-E924-4093-8BEE-B20493AA16A3`) and installation used only its returned bound command. Installation was rejected with `DEVICE_IN_USE`: the device is owned by session `gratin-council-ios-20261105` in workspace `/Users/russell`. Following the suggested `device status` through that same command once returned that remote device claims cannot be read through it and instructed quoting the original error. Device work stopped; no alternate session, device, SSH launch or simulator driving was used. Exact tool responses are retained in `ios-simulator-install.txt` and `ios-simulator-device-status.txt`. The parent owns resolution of that existing claim and any later device-tool step. Device launch additionally requires an authorized matching signing/provisioning path. Until observed launch evidence exists, initialization/allocation/handler checks are compiled checks only on these targets.

## Simulator build result

Both `transition-ios.app/transition-ios` and `LakeportRuntimeProbe.app/LakeportRuntimeProbe` linked with target-built runtime, Init and libuv. The actual load command identifies `IOSSIMULATOR`, minimum OS 18.0, SDK 26.5, x86_64. The simulator bundle passed plist validation and ad-hoc codesigning. Full build and package receipts are `ios-simulator-build-receipt.txt` and `ios-simulator-package-receipt.txt`.

The packaged app executable SHA256 is `5bbdc95037339b18daef611a11cffa119eb4b5596f3c7a14c72943ce344a562a`; the command-line harness SHA256 is `106a02226aad274f4a1e2324bcf631bacb81b3f96726ba8988be5f9969beb7e8`. The initial UIKit link exposed missing explicit Foundation/Objective-C runtime libraries; adding those genuine SDK libraries resolved it. Its diagnostic is retained in `ios-failed-framework-link.txt`. Neither successful link nor this simple UIKit wrapper establishes a Lakeport native UI framework, accessibility/input conformance, mobile task behavior or runtime support across iOS versions.

## Device build result and disposition

The separate arm64 build successfully compiled its own libuv, Lean runtime and 653-module Init archive and linked both harnesses. Actual Mach-O metadata is `IOS`, arm64, minimum OS 18.0, SDK 26.5. The app executable SHA256 is `b32038ba9ab5fd32a1690923622bca878c367d855992e0949789e20192bd578e`; the command-line executable SHA256 is `b474ab73e7c1e69b30dd1f23068533eb72fab58976804a3f155c91342473140d`. Device build/package receipts are `ios-device-build-receipt.txt` and `ios-device-package-receipt.txt`. No provisioning profile, account, install or physical-device execution was involved.

Final repeat runs of the canonical scripts verified source correspondence, configured, linked/checked existing targets and repackaged both bundles successfully without recompiling Init/runtime. Their output is retained as `ios-simulator-rebuild.txt` and `ios-device-rebuild.txt`. Exact linker commands, runtime/Init/libuv archive hashes, target metadata, modified-source hash and dynamic dependencies are in the full target receipts. No background build remains.

This passes the narrow simulator/device **cross-link** experiment for these exact configurations. Runtime initialization/allocation/handler execution on iOS remains **unobserved**, because the intended simulator install was rejected before launch. The earlier macOS execution is separate evidence. The next step is to resolve the existing simulator ownership through its owner, then use the approved device tool's returned command to install/open the already-built bundle and inspect the result label. Physical-device execution additionally requires a permitted signing/provisioning route. F06, S4 and mobile production support remain unpassed.
