# Independent Apple runtime evidence review

2026-11-10 — Sol. Reviewed `06-native-runtime.md`, `09-ios-runtime.md`, every recipe/source under `experiments/native-runtime/`, emission manifest and success/failure receipts. Read project AGENTS.md. This is an evidence review, with no architectural changes.

**Disposition:** the narrow historical x86_64 macOS execution claim is supported by its retained run output and live matching executable/runtime inputs. Separate x86_64 iOS simulator and arm64 iOS device cross-link claims are supported by live matching artifacts, generated-source checks, archive inventories, compile flags and actual Mach-O load commands. iOS execution remains unobserved. No high-severity defect was found that invalidates those bounded claims. Reproducibility and future receipt integrity need the small remedies below.

## Severity-ranked findings

### Medium — verification does not enforce the complete generated input set

`verify-init.py` checks only records supplied by its manifest. It does not check the compiler identity, duplicate module names, expected source inventory, or unmanifested generated C. `CMakeLists-ios.txt` independently glob-loads all `generated/Init/*.c`. A shortened manifest or stale extra C can therefore pass verification while compiling inputs outside the claimed manifest. Python `assert` checks also disappear under optimized Python execution (`-O`/`PYTHONOPTIMIZE`).

This is a recipe weakness, **not an observed incomplete build**: independent enumeration found exactly 653 distinct manifest entries, 653 pinned Init sources and 653 generated C files; all sets agree and all source/C hashes match. Each live Init archive contains 653 object members (the additional archive entry is the symbol table).

Smallest remedy: use explicit failure checks, compare the unique manifest module set with the pinned Init source set and generated C set, and build Init from that validated manifest list. Check the expected compiler identity explicitly. Keep the current successful evidence; no rebuild is needed to correct the verifier itself.

### Medium — compiler and emitter environment are assumptions, not fully pinned reproduction inputs

`emit-init.py` checks the Lean version/commit string but records no compiler executable/release digest, inherited `LEAN_PATH`/`LEAN_SYSROOT`, imported `.olean` inventory, or emission command environment. Its `-R` source root is not a guarantee that inherited import paths cannot select different compiled modules. `build-ios.sh` sets C/C++ target triples but does not explicitly select C/C++/Objective-C compiler paths or the Objective-C target triple; CMake caches compiler selection and accepts environment overrides. `build-macos.sh` selects Xcode clang through `xcrun` but leaves the macOS deployment minimum implicit. The live macOS executable is MACOS minimum **26.0**, SDK 26.5; no older-macOS support follows.

The observed build is consistent: the installed Linux compiler reports exact 4.35.0 commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`; its binary SHA256 is recorded in review evidence. All local release Init sources and retained emitted C match the manifest, and all remote emitted C match too. The iOS compile flag files select the appropriate architecture/SDK/minimum, and final Mach-O metadata agrees. This review did not regenerate C or rebuild, so independently reproducing emission byte-for-byte remains a historical receipt claim rather than a new review result.

Smallest remedy: record the verified emitter archive/binary digest and invocation environment; clear or explicitly set Lean import environment variables. Record actual compiler paths/versions for C, C++ and Objective-C, pin them through `xcrun --find` (and the selected developer directory), set all relevant target settings, and reject incompatible reused caches. State or explicitly set the intended macOS deployment minimum. No compiler download or global configuration change is required.

### Low — harness failure cleanup and diagnostic coverage are limited

`driver.c` initializes the runtime, invokes the generated module initializer, checks its IO error tag, and releases the successful IO-result object. It allocates a Lean string, checks 40+2 and UInt32 wrapping, prints the string and decrements it. These operations are valid for the bounded successful main-thread lifetime. The generated initializer's repeated runtime/Init calls are guarded and are emitted code, not a handwritten substitute.

On initialization error the driver returns 2 without releasing or printing the error object. On handler failure it returns 3 without releasing the string. These are minor process-exit leaks in the CLI; in the UIKit wrapper the function returns into a continuing app. The wrapper correctly displays failure codes rather than success in those cases. Neither successful run exercises the failures, shutdown, thread transfer, or post-initialization application behavior. There is no `lean_io_mark_end_initialization()` transition; that is acceptable for the stated initialization-only probe but should be addressed before treating this as an application harness.

Smallest remedy: release owned objects before failure returns and emit a useful initialization error diagnostic. Before expanding beyond this probe, follow the pinned runtime's application initialization/end-initialization lifecycle and validate it separately. No exhaustive allocator or concurrency test is required for this bounded experiment.

### Low — report 06 has a historical iOS boundary that now needs an explicit date/scope marker

Its final paragraph says there is no matching iOS runtime artifact and no iOS link attempted. Report 09 subsequently establishes both. Read as the state of the original macOS task this is accurate; read as current project status it is stale. Smallest remedy: label it as the macOS experiment's historical boundary and point to report 09. Do not erase historical failure logs.

## Independent checks and evidence

Parent remediation after review: `verify-init.py` now uses explicit failures,
checks compiler identity and unique complete source/generated inventories;
CMake obtains its input list from the verified manifest and invokes verification
even for direct configuration. Six isolated checks under optimized Python
passed (valid inventory, missing entry, duplicate entry, extra C, changed hash,
wrong compiler). This is verifier testing, not a fresh target build. The local
driver now releases owned objects on both failure returns and prints an init
failure diagnostic; these new driver bytes remain unbuilt. Report 06 marks its
iOS statement historical and records the observed macOS minimum. Compiler and
environment pinning remediation remains pending. Original review evidence and
target receipts are unchanged.

Review output is under `experiments/native-runtime-review/`:

- `local-checks.txt`: SHA256 inventory of the original experiment files and manifest identity/uniqueness.
- `receipt-comparison.txt`: checked-in recipes/glue/manifest match both target receipts.
- `local-emitter-checks.txt`: installed stock compiler version/binary hash and 653 local release-source/generated-C pair checks, zero mismatches.
- `remote-ios-checks.txt`: read-only live remote checks, all 653 manifest/source/generated sets and hashes, source archive comparison, exact debug patch, upstream runtime list/OpenSSL source, live archive/executable hashes, Mach-O metadata and compile flag files.
- `remote-source-details.txt`: runtime initialization/allocator/bignum excerpts, archive object counts and simulator signature details. Its collection command stopped at expected nonzero `codesign -dvv` for the unsigned device bundle; `device-signature-check.txt` separately captures that diagnostic.
- `remote-macos-checks.txt`: live macOS source/object/executable/archive hashes and actual target metadata.

Only the two explicitly authorized task directories on `macos-vm` were read over existing SSH. No builds, downloads, global changes, application execution, simulator/device operations, claim changes, bare-metal access, commits or PRs were performed. The only executable used locally from the retained Lean distribution was `lean --version`. Artifact checks are small text captures.

### Runtime correspondence and adaptation

The live pinned source archive hashes to `a947ac7d535edf26ca5a2542615f8ba4b50756e099cd6c8913f789de96b6b92c`. All 2,789 archive source files exist; among those files only `runtime/debug.cpp` differs. The diff adds guarded `TargetConditionals.h` and excludes the G/g external-GDB-launch branch on `TARGET_OS_IPHONE`; it does not stub initialization or assertions. This comparison does not claim there are no extra files elsewhere in the task directory.

Upstream `RUNTIME_OBJS` contains 34 translation units; the live archives have 33 object members, consistent with omitting `openssl.cpp`. That unit defines empty initialize/finalize functions and the OpenSSL version-number export. Runtime initialization does not invoke those OpenSSL functions. The omission is appropriate to the explicitly restricted Init/harness link; it is not evidence of full Std/OpenSSL/TLS support. Successful linking does not mean every object in a static archive is exercised or even pulled into the executable.

Live runtime flags define `LEAN_MULTI_THREAD`, `LEAN_EXPORTING`, Release, C++20 and `-ffp-contract=off`; they do not define `LEAN_USE_GMP` or `LEAN_MIMALLOC`. Pinned source selects built-in bignum and the ordinary allocation route under these settings. Init C and glue use the same public task headers. This is a custom target build of the pinned runtime with documented options, not an unmodified stock iOS release. No claim of thread behavior is justified by enabling multithreading alone.

### Link and target provenance

The iOS links explicitly use target-built `libInit_ios.a`, `libleanrt_ios.a`, `uv/libuv.a`, pthread and the Apple C++ driver. UIKit bundles additionally link UIKit, Foundation and objc; dynamic dependency receipts include the expected Apple frameworks, libc++, libSystem and CoreFoundation. No Darwin macOS runtime archive appears in those iOS link commands. Each target has separate runtime/Init/libuv archives with distinct hashes.

The live simulator CLI/app are x86_64, platform IOSSIMULATOR, minimum 18.0, SDK 26.5. The live device CLI/app are arm64, platform IOS, minimum 18.0, SDK 26.5. All four executable and all six iOS archive hashes match the retained receipts. Simulator app SHA256 remains `5bbdc95037339b18daef611a11cffa119eb4b5596f3c7a14c72943ce344a562a`; device app remains `b32038ba9ab5fd32a1690923622bca878c367d855992e0949789e20192bd578e`. Simulator signature inspection identifies ad-hoc signing without a team; device inspection reports unsigned. Plist validation and signing outputs are historical receipts; signature inspection here did not install or run either bundle.

The live macOS executable SHA256 remains `2b94cf9d2ab978cfeadd5144aea3c852713cd0d74d8d8bfb78cd3b7e81dde99c`; source, objects and all four release archives match its receipt. Its retained output supports the narrow successful run. Review did not rerun it. The iOS version header's target strings alone would be insufficient evidence; actual load commands provide the stronger independent target check above.

### Trust, live binding and practical reproduction limits

The new checks close the **current live-file versus retained-hash gap** for the principal executables, archives, generated C and key recipes. They do not prove the causal history of the compiler/linker run, a cryptographic binding of stdout to the executed process, or that all hashed archives contributed all their objects. Receipts remain trusted local records, and compiler, release contents, SDK, linker and OS remain trusted. Neither model proofs nor matching version strings establish runtime conformance.

The recipes and retained artifacts are enough for a competent engineer to repeat this bounded build given the specified Linux Lean release and Mac task tools/SDKs. They are not a self-contained offline reproduction package: generated Init C, native archives, emitter and Apple SDKs are external task/cache inputs. Preparation verifies downloaded archive hashes but reuses existing extracted trees; before a fresh reproduction those trees should be verified or freshly extracted in an empty task directory. Record the release-header source and emitter archive digest alongside the manifest. The source/archive checks in this review substantiate the current retained tree without demanding a new build.

The preserved missing-uv, unavailable-system(), framework-link, and device-claim diagnostics are consistent with the reported repairs and launch stop. `DEVICE_IN_USE` and the follow-up status rejection are evidence of failure to proceed, not launch evidence. No UI framework, IME, accessibility conformance, signing entitlement, sandbox/process behavior, mobile thread safety or production support gate is passed. The smallest next runtime-evidence step remains an authorized simulator launch after its owner releases the existing claim, binding the inspected executable hash to observed result-label evidence; that step was deliberately not attempted in this review.
