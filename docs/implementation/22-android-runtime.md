# Android compiled Lean runtime probe

On 2026-11-10 the Android 15 x86_64 emulator executed the actual compiled Lean
4.35 transition through JNI and displayed `probe status=0`, `40 + event(2) = 42`.
A control changing only the Lean expression from `state + event` to
`state + event * 3` displayed `probe status=3`, `40 + event(2) = 46` using the
same Java bytecode, JNI source and C driver. Status 3 is the expected rejection
by the unchanged driver's baseline arithmetic check. This establishes a bounded
native runtime execution observation, not framework conformance or UI refinement.

## Build and trust inventory

Sources are pinned to Lean commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`
and libuv `e9f29cb984231524e3931aa0ae2c5dae1a32884e`. Installed NDK r28c
(`28.2.13676358`) cross-compiles API24 arm64-v8a and x86_64 artifacts. Each ABI
contains 33 runtime, 653 Init and 36 libuv archive members. See the complete
[arm64 receipt](../../experiments/android-runtime/arm64-v8a-receipt.json),
[x86 receipt](../../experiments/android-runtime/x86_64-receipt.json), and
[input inventory](../../experiments/android-runtime/input-receipt.json) for
actual compiler/linker flags, ELF headers, tool hashes and every prepared input.

The real historical Lean 4.35 compiler emission is reused and verified against
its manifest; this task freshly target-compiles it. Cached source files are
checked against pinned Git blob identities without transport. Two disclosed
Wasm-specific cache edits are reversed only in the new task copy and checked
against the original blob identities. Runtime uses multithreading, exceptions,
RTTI, ordinary malloc and builtin bignum. `openssl.cpp` alone is omitted because
at this pin it supplies empty initialization/finalization and an unused version
query, with no Init reference. There is no stub or claimed TLS support.

The SDK-only APK uses javac17/d8/aapt2/zipalign/apksigner, no Gradle resolution,
a 256MiB Java heap, and a task-local disposable debug signing identity. Builds
use one job and root-disk temporary files. No existing cache or global toolchain
was changed. Packaging copies retain stripped shared libraries; original linked
ELFs remain under ignored `work/`.

## Execution and discriminating control

Device discovery reported local `emulator-5554`, `agent-api35`, Android 15.0,
booted, with no Android device open in this thread. `device_open` returned the
session-bound command for `t3-9de79c2341b7ee2997b2ee9b`; install, launch, snapshot
and screenshot used that exact command. No other session was closed or reused.
Both APKs installed and relaunched successfully. The control APK remains installed.

The [baseline screenshot](../../experiments/android-runtime/evidence/baseline.png)
and [control screenshot](../../experiments/android-runtime/evidence/control.png)
were also inspected with `device_screenshot`. Accessibility snapshots are retained,
but their TextView previews truncate, so the screenshots support the complete
values. Baseline APK SHA256 is
`60480b9a607066c9c6ac6596fe573fe6ab82244d19bdf0099d7b9d1fd52b60a0`;
control is `91fabe503673dfcd5391251b429028612de3e2860689c9cad7691c16fbe8834a`.
[Control emission receipt](../../experiments/android-runtime/control-emission-receipt.json)
records the actual Lean compiler command and source/generated-C hashes.

`verify-evidence.py` verifies all retained baseline build/package hashes (using
retained `CMakeLists-baseline.txt` for the pre-control build), identical APK
`classes.dex` and manifest bytes, unchanged driver/JNI/Java source hashes, and
both differing native library members against the packaged files. Its
[verification receipt](../../experiments/android-runtime/evidence/verification.json)
includes screenshot and artifact hashes. `verify-inputs.py` passed again after
execution. These checks bind the observations to local artifacts; they are not
a reproducible-signature or remote attestation claim.

## Reproduction, failures and remaining gates

See [README](../../experiments/android-runtime/README.md) and scripts beside it.
After baseline packaging, run `prepare-control.py`, `build-control.sh`, then
`package-control.sh`. Inspect device ownership through approved tools before
installing either APK; use the exact returned agent-device path for every action.
`python3 -B experiments/android-runtime/verify-evidence.py` is now read-only by
default; `--output PATH` explicitly writes a new artifact-verification receipt.

Initial cached Git archive extraction was interrupted with SIGTERM during the
partial-clone extraction attempt; the separate attempt directories/logs are
retained. The first arm64 log shows successful native linking followed by a
script typo (`c: command not found`); a later postcheck failed because the clean
environment lacked `file`. These failures and the subsequent successful checks
are retained.
Recovery did not repeat completed builds. Initial interactive-only snapshot
filtered out the noninteractive TextView; full snapshots and screenshots were
then captured. The first evidence check detected the intentional control CMake
addition; verification now checks the retained original CMake against its receipt.

Passed: both ABI native compilation/linking, signed dual-ABI APK packaging,
x86_64 emulator baseline runtime and changed-Lean control. Pending: arm64 device
execution, physical-device behavior, comprehensive Init/runtime capability tests,
thread/task/network/process/filesystem behavior, TLS, Android backend integration,
framework UI/event refinement and performance. iOS execution remains pending by
explicit user instruction and was not touched. No bare-metal host was accessed.

## Parent verifier remedies after review 29

The original verifier and receipt are preserved under
`evidence/historical/pre-verifier-hardening/`. The maintained verifier checks
capture bytes against that preserved receipt, exact APK native member sets and
explicit conditions that remain enabled under Python optimization. It labels
the reported device results as historical human observations, not fresh verified
execution. Normal and optimized runs pass; the new receipt is
`evidence/verification-hardened.json`.

This prevents silently rebinding a changed capture on an ordinary rerun. It does
not retroactively establish an authenticated capture origin or an original
install/run transcript. Review 29's historical emission and complete build-input
receipt gaps also remain open. No new device execution or clean build occurred.
