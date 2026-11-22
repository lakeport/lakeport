# Android Lean runtime pilot: independent artifact review

Reviewed 2026-11-10. The bounded pilot claim is supported by the retained local
artifacts and the historical screenshots: actual Lean-generated arithmetic is
linked into both Android ABI libraries; the retained x86_64 observation is
42/status 0, and the changed-Lean control is 46/status 3. Status 3 is the expected
failure of the unchanged C driver's baseline check. This review performed no
new device execution. It does not establish Android framework integration,
UI/event refinement, performance, arm64 execution, or general runtime support.

## Fresh verification and retained observation

Run `python3 -B experiments/android-runtime-review/verify.py` from the project.
It reads the original experiment and writes only review evidence. The
[review receipt](../../experiments/android-runtime-review/verification.json)
and four adjacent disassembly files retain this review's actual local checks.
No builds, compiler emission, downloads, device access, remote access, signing
key reads, or edits to the original experiment were performed.

All 19 recorded hashes per ABI and nine APK receipt hashes matched. The original
pre-control CMake receipt matches `CMakeLists-baseline.txt`; the active file
intentionally adds the control target. `verify-inputs.py` passed. Independent
Git-tree/blob comparison checked 779 Lean files (runtime, public includes,
util, and Init) and 460 libuv files against the declared pins, without transport.
The complete 653-module manifest has matching source/C hashes. Both ABI archives
actually contain 653 Init, 33 runtime and 36 libuv members. Both APKs contain
exactly arm64-v8a and x86_64 `liblakeport_probe.so` native members. Their bytes
match the retained packaging copies, differ between baseline/control, and their
`classes.dex` and binary manifests are identical.

The baseline APK hash is
`60480b9a607066c9c6ac6596fe573fe6ab82244d19bdf0099d7b9d1fd52b60a0`;
the control hash is
`91fabe503673dfcd5391251b429028612de3e2860689c9cad7691c16fbe8834a`.
Both retained screenshots were visually inspected during this review: baseline
shows `probe status=0`, `40 + event(2) = 42`; control shows `probe status=3`,
`40 + event(2) = 46`. Snapshots contain status but truncate the numeric result.
These are inspections of earlier captures, not newly observed runs.

## Implementation and provenance assessment

The target runtime is coherent with the declared Lean 4.35 commit
`eb6cafb7290e8bd5f2937522d8d804f58f02bafc` and libuv pin
`e9f29cb984231524e3931aa0ae2c5dae1a32884e`. NDK r28c builds target API24 with
multithreading, exceptions, RTTI, built-in bignum, ordinary allocation and static
libc++. Runtime/header bytes and Init source identities are checked; target
version and Git headers are retained. The 653 C modules are historical compiler
output whose content hashes match the retained manifest. This is coherent
version/content evidence, not a fresh reconstruction of their compiler run.

`openssl.cpp` is the sole source removed from upstream `RUNTIME_OBJS`. At this
pin it defines empty initialization/finalization and a version-number query;
the checked Init output and runtime initializer do not reference those APIs.
The successful no-undefined shared link is consistent with that bounded omission.
No replacement stub is present. The omitted query and TLS/OpenSSL remain outside
the claimed capabilities; “all runtime APIs supported” would be false.

Packaged machine code independently confirms the handler: x86_64 baseline adds
the two inputs; control multiplies event by three then adds state. arm64 shows
the corresponding additions and shift. JNI's observation entry calls that symbol
with 40 and 2 and returns its result. Java formats the native return; it has no
hardcoded numeric result. The driver's constants 42 and zero are assertions,
not replacements for handler computation. Control Lean source differs only by
`state + event` becoming `state + event * 3`, with the retained source and emitted
C hashes verified. Unchanged driver/JNI/Java/manifest source hashes and equal DEX
support the discriminating-control interpretation. Binary equality of every
unrelated native byte is neither expected nor proved.

C initializes the runtime and Transition/Init before allocation and arithmetic;
Lean runtime initialization is idempotent for this sequential use. Initialization
IO errors release the result and return 2; success releases the result; normal
and arithmetic-failure paths release the allocated string. Status 3 comes from
the first arithmetic mismatch in the control (short-circuiting the wrap check).
JNI exchanges primitive values, so there is no JNI object-reference ownership
transfer. Java avoids the observation call on status 2 and reports library-load
errors. There is no exception/crash containment, allocation-failure test,
concurrent-init test, or injected initialization-error test. Generated module
initializers mark themselves initialized before recursive initialization, so
retry after partial failure is not established. This is acceptable only within
the simple sequential successful-initialization pilot; do not promote these
paths into a production lifecycle guarantee.

## Findings and minimal remedies

| Severity | Finding | Minimal remedy |
| --- | --- | --- |
| Medium, evidence boundary | `verify-evidence.py` fills `execution_observed` with constants and computes current screenshot hashes. It does not parse results or verify an installation/run/capture transcript, device identity, installed APK digest, timestamps, or screenshot origin. Replacing a screenshot would still produce PASS and a new receipt. | Preserve an immutable capture manifest including APK digest, approved device-session command/identity and installation/launch/capture results; verify hashes against it. Report retained observations separately from fresh artifact checks. |
| Medium, reproducibility | The 653-module historical emission lacks a complete emission environment/command/library receipt. Matching the current emitter binary and manifest compiler string cannot prove which compiler produced each historical C file. Baseline Transition source/C hashes similarly do not by themselves prove regeneration. | Retain the original complete emission recipe, tool and Lean library inputs and outputs, or perform a separately authorized clean regeneration and comparison. Continue disclosing historical reuse until then. |
| Medium, receipt completeness | The build/package receipts do not inventory every tool, SDK/NDK header/library, CMake/make/JDK dependency or per-source compile command. Control has an emission receipt and logs but no equivalent complete per-ABI build/package receipt; the original verifier does not verify its compiler binary or control Lean source hash. | Add per-ABI control receipts, compile-command/source lists and hashes for the actual tools and SDK dependency manifest; verify control source/compiler hashes. The review script now checks those available hashes without changing original receipts. |
| Low, verifier coverage | Original verification checks listed artifacts but not exact APK native membership, archive membership names, pinned Git provenance anew, or semantic/disassembly correspondence. Its CMake-baseline substitution verifies preserved old input rather than the active control build recipe. Python assertions can also disappear under optimization. | Make mandatory checks explicit failures, check exact member sets and retained recipe identities, and include these independent checks in a future verifier. Keep old and control recipe receipts distinct. |

The prepared-input receipt is strong for the declared copied directories: it
checks the exact file set and each hash, including all 653 source/C pairs. It
is not an inventory of every build-affecting input. The independent review
adds current Git/blob validation, exact APK native membership, control source
and compiler hashes, and packaged disassembly; it does not close capture
attestation or complete reproducibility gaps.

The allowed claim is therefore: retained artifacts and captures support a
small compiled Lean 4.35 JNI arithmetic/runtime-initialization demonstration on
an Android 15 x86_64 emulator, with a changed-Lean control that changes 42 to 46
and triggers the expected baseline-check rejection. Both ABI artifacts compile
and link according to the retained receipts and pass fresh local content checks.
Arm64 execution, physical devices, broad runtime capabilities, lifecycle/error
robustness, framework UI refinement and performance remain unverified.
