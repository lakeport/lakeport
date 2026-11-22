# Native build provenance remedies

2026-11-10. Addresses the build-recipe findings in [review 16](16-native-runtime-review.md), preserving the parent's complete-inventory verifier, manifest-driven CMake inputs and harness failure cleanup. Corrected configuration and small harness builds passed. **iOS execution remains pending at the user's explicit request: “Leave iOS execution pending for now.”** This task performed no device opening, installation, launch, claim inspection or simulator interaction.

## Emitter identity and environment

[emit-init.py](../../experiments/native-runtime/emit-init.py) now rejects any emitter whose binary SHA256 is not `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`, before executing it. It also requires the exact stock 4.35 compiler string/commit and checks the reported sysroot. All checks use explicit failures, including under Python `-O`.

Each new emission uses a small explicit environment: release `bin/` plus `/usr/bin:/bin` in PATH, `LANG/LC_ALL=C.UTF-8`, task-local temporary directory, `LEAN_SYSROOT` set to the release, and `LEAN_PATH` set only to its `lib/lean`. Commands run with the release as their working directory and an explicit source root. Inherited Lean paths, loader paths and unrelated environment variables are not forwarded. Emission requires a new output directory, preserving earlier evidence. New manifests bind a provenance-file hash.

[Current prospective provenance](../../experiments/native-runtime/emitter-provenance-complete.json) records the exact binary, environment, command template, source hashes, 2546 available `.olean` files and 7629 available `.olean` companions/IR files. It also records the retained Linux release archive SHA256 `7289597a44543246c9227b8cae501767e095ce17f6d448b95fc4a8dc97268f6d`. This was an **inventory-only** invocation: no Init C was regenerated. The earlier smaller inventory remains separately retained as `emitter-provenance-current.json`.

This inventories available imports; it is not a syscall trace identifying exactly which files the historical emitter accessed. It does not retroactively bind the original 653-module emission to this environment, independently authenticate the release, or inventory every dynamically loaded compiler dependency. Those historical causal/provenance gaps remain explicit.

A separate [tiny clean-environment emission](../../experiments/native-runtime/transition-clean-emission.json) regenerated only `Transition.c` with the pinned binary. Its bytes equal the historical C, SHA256 `d2cf5ab997fffc4e2c5cc8fe8758610dcc73a0632e8e930d2d2e26452e298ab8`. This verifies the small fixture under the corrected environment, not the full Init emission.

## Apple toolchain and cache guards

[apple-toolchain.sh](../../experiments/native-runtime/apple-toolchain.sh) fixes `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`, requires Xcode 26.6/17F113 and SDK 26.5, obtains actual C/C++/Objective-C paths through that Xcode's `xcrun`, and records all paths and version output. Compiler/configuration subprocesses receive a clean whitelist environment. No global Xcode selection changes occur.

[build-ios.sh](../../experiments/native-runtime/build-ios.sh) pins all three compiler paths and target triples, SDK path, architecture, Release mode and minimum iOS 18.0. [apple-build-guard.py](../../experiments/native-runtime/apple-build-guard.py) rejects inherited compiler/include/linker/toolchain overrides and incompatible reused cache selections, flags or injected toolchain/launcher files. It never silently clears a cache. The historical cache was correctly rejected; new, explicitly named `build-simulator-remedy` and `build-device-remedy` directories configured successfully, including the parent's complete 653-input verification. Matching-cache reconfiguration also passed. No full target build was requested from those directories.

Apple's `/usr/bin/python3` launcher was found to inject SDKROOT/include/library environment settings even when invoked through `env -i`. The corrected recipe uses the selected Xcode's actual Python executable directly, avoiding that launcher. The initial rejection and subsequent selected-toolchain records are retained in [remedies](../../experiments/native-runtime/remedies/).

[build-macos.sh](../../experiments/native-runtime/build-macos.sh) uses the same selected toolchain and explicitly targets `x86_64-apple-macos26.0`, matching the historical executable's observed minimum. It records the actual compiler paths/versions, SDK and Mach-O metadata. No older macOS support is inferred.

## New builds, preserved history and results

A read-only process check found no relevant remote build before sync. Original iOS recipes, sources, receipts, caches and executable bundles were archived under `ios435/remedy-backup-20261110/`; original macOS sources, objects and executable were copied under `20261110-stock435/remedy-backup-20261110/`. Existing checked-in historical receipts were not overwritten.

[relink-ios-harness.sh](../../experiments/native-runtime/relink-ios-harness.sh) verified the complete source/generated inventory and exact historical runtime/Init/libuv archive hashes, then compiled only the revised driver, unchanged handler and UIKit shell with explicit toolpaths/targets. Outputs occupy separate `remedy-artifacts-simulator` and `remedy-artifacts-device` directories. These are new executable links using **reused runtime archives**, not clean runtime builds or newly packaged/signed apps.

| New artifact | Result / executable SHA256 |
|---|---|
| macOS command-line harness | Executed successfully: runtime/module init, string allocation/release, 40+2 and UInt32 wrap. `4ad73050462efb5e3f94845e5388542358bbb8b9bb5541652f0037b5ae5aabc8` |
| Simulator command-line / UIKit harness | Linked x86_64, IOSSIMULATOR, minimum 18.0, SDK 26.5. `901d7e6c5331af466515f310737b6bf607ce9eb53afb0ca264732a17bfe3f6c1` / `a9c92fa8823564c84f7d8258bdc9ad542e8bedd6dbf0ece7f2fa1f0fde04b3c6` |
| Device command-line / UIKit harness | Linked arm64, IOS, minimum 18.0, SDK 26.5. `667f728da29c672970dc094de4c3222bf8c31dfa0ca7a3d6d17798a10d8fe0eb` / `083e4330d98734de12b0603243c6fb73a883f3dc74feec1beb01a1b02f1a9610` |

The [macOS receipt](../../experiments/native-runtime/remedies/macos-build-receipt.txt) and [simulator](../../experiments/native-runtime/remedies/ios-simulator-relink.txt)/[device](../../experiments/native-runtime/remedies/ios-device-relink.txt) receipts retain source/object/archive hashes, actual commands, tool versions and load commands. These hashes identify new artifacts; reports 06/09/16 retain their historical hashes. Failure-object cleanup is compiled into the new harnesses; actual initialization/handler failures were not forced.

Twelve [local guard checks](../../experiments/native-runtime/build-guard-tests.json) passed normally and [under optimized Python](../../experiments/native-runtime/build-guard-tests-optimized.json): environment overrides, wrong/missing cache selections, cached toolchain injection, wrong emitter digest before execution, and the explicit emitter environment. Shell syntax checks passed. No downloads, full Init regeneration, full runtime rebuild, device actions, global settings, bare-metal access or commits occurred.

These remedies improve reproduction inputs and receipt integrity. They do not create a hermetic/offline build package, prove compiler/FFI/runtime conformance, establish iOS execution, or close native UI, lifecycle/thread, IME/accessibility, signing/delivery or production-support gates. No further iOS execution work is scheduled here.
