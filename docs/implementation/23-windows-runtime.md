# Windows native Lean runtime execution

2026-11-10. **Passed a bounded native Windows x64 Lean 4.35 handler, module/runtime
initialization, real string allocation/Lean IO and a Lean-only behavior control.**
This uses the official coherent Windows release, without provisioning MSYS2 or
porting to MSVC. It does not establish a native UI framework or general Windows
support. Web priority and the six-platform scope are unchanged.

## Inputs and route

The existing linked `windows-dev` machine reports Windows 11 Pro 10.0.26300,
4 logical CPUs, about 16 GiB total RAM and 111 GB free disk at entry. All work is
under `C:\Users\russell\Lakeport\windows-runtime-435-20261110-a`. The verified
existing SSH alias has no ProxyJump/ProxyCommand; no bare-metal or Apple machine
was accessed. Builds run serially with process-local `LEAN_NUM_THREADS=2`.

The [official release](https://github.com/leanprover/lean4/releases/tag/v4.35.0)
identifies pin `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`.
The [official release API metadata](https://api.github.com/repos/leanprover/lean4/releases/tags/v4.35.0)
is retained in `experiments/windows-runtime/release-metadata.json`. Its asset
`lean-4.35.0-windows.tar.zst` has published SHA-256
`893fde3f52b48c647e3edcf33844cbb61f8ef70fcd88e0536bfc83f29844081e` and size
622724192 bytes. Download was task-local directly from
`https://github.com/leanprover/lean4/releases/download/v4.35.0/lean-4.35.0-windows.tar.zst`;
Windows SHA-256 and length matched before extraction. The archive remains on
Windows; no large toolchain archive was copied onto Linux.

The extracted tools actually report:

- Lean 4.35.0, target `x86_64-w64-windows-gnu`, commit `eb6cafb...`, Release.
- Clang 23.1.0, target `x86_64-w64-windows-gnu`, POSIX thread model.
- LLD 23.1.0. `leanc.exe` invokes bundled Clang and LLD with the bundled sysroot.

The release contains matching Init/runtime, GMP, libuv, OpenSSL, C++ and GNU
Windows CRT/import archives, so no extra compiler/runtime provisioning was
needed. The earlier inventory's missing MinGW installation therefore does not
block this official-release route. No Linux-generated C or native archives are
used: the actual Windows Lean emits all probe C in this run. Shipped Init/runtime
archives are trusted binary inputs, **not freshly rebuilt source outputs**.

## Actual build and behavior

`Transition.lean` retains the earlier native probe's exported UInt32 transition
`state + event`; arithmetic is modulo 2^32. `TransitionControl.lean` changes its
Lean implementation to `state + event*3`. `Report.lean` implements real Lean
`IO.println` and is identical for both. Both handlers are emitted under module
name `Transition` in separate directories. `driver-leanio.c` and its compiled
`driver.o` are shared by both links, as is `Report.o`.

The C harness calls real runtime initialization, checks the initialization flag,
checks and releases each actual IO result from `initialize_Transition(1)` and
`initialize_Report(1)`, calls `lean_io_mark_end_initialization` and verifies that
the flag clears. It allocates a string with `lean_mk_string`, retains one owned
reference while the real exported Lean reporting function consumes another, then
releases the IO result and retained string. No fake extern implementation, stub
runtime, substitute allocator or mixed external GMP/libuv is used. Declarations
of the report/handler functions match the actual emitted C signatures.

| Run | Observed stdout values | Exit |
|---|---|---|
| Baseline | `transition(40,2)=42; transition(UINT32_MAX,1)=0; init-ended=true` | 0 |
| Lean-only control | `transition(40,2)=46; transition(UINT32_MAX,1)=2; init-ended=true` | 0 |
| Same control with baseline expectations | Reports actual 46 and 2, then rejects | 4, expected |

The unchanged glue object plus discriminating rejection establishes that this
bounded native executable uses the changed Lean handler. It is not a runtime
refinement proof. No initialization failure was injected, no heap-leak proof was
performed, and process-global runtime teardown is not claimed. The reference
cleanup applies to the values explicitly owned by this harness.

## PE and artifact identity

Both executables are PE32+, machine 8664/x64, 4108288 bytes. SHA-256:

| Artifact | SHA-256 |
|---|---|
| step1/probe.exe | `0f44e42d280aefdfcf69996a29c34d906e924b1d116c26ad08d718cf79afbfe9` |
| step3/probe.exe | `c2e8fa00b84246d9d498e4698bd49ca8c12fe8ab2625c176c27d22c3e99d26a7` |
| release libInit.a | `732b339454b2b1a2cb61eaa1fc10f62c4574c24e9c6f7366bf6a30eb9fbb6bc3` |
| release libleanrt.a | `4551b9485d6d2fdd9d06d48222f035ed4cc212963feb8edd670679445a7bc07f` |
| common driver.o | `3f69c57b6f86bb02e7eeb26ad5fe6b33c727f96032244b42ebb2f89667a97763` |

The generated C and COFF object symbol inventory show
`lakeport_native_transition`, `initialize_Transition`, `lakeport_native_report`
and `initialize_Report`. The first is a C/COFF external symbol statically called
by the harness; it is **not** in the PE dynamic export list. Existing runtime/
mimalloc symbols do appear in that list. This executable does not establish a
DLL plugin ABI.

Both PE imports are the same: `ucrtbase.dll`, `KERNEL32.dll`, `ADVAPI32.dll`,
`icu.dll`, `bcrypt.dll`, `WS2_32.dll`, `IPHLPAPI.DLL`, `USERENV.dll`, `USER32.dll`,
`SHELL32.dll`, `ole32.dll`, `dbghelp.dll`. No Lean shared DLL is imported by these
executables: the default `leanc` invocation selected static Lean/Init archives.
These OS dependencies limit deployment claims to the observed Windows system;
no minimum-version matrix was executed.

## Receipts, reproduction and preserved failures

All evidence and scripts are under
[experiments/windows-runtime](../../experiments/windows-runtime/README.md).
`build-v2-records.json` contains exact tool paths, argv, cwd, exit/stdout/stderr
for 14 stages. Verbose `leanc` logs include actual Clang and linker arguments,
sysroot and archive selection. `artifact-v2-hashes.json` hashes tools, headers,
archives, source/C/object/exe; locally retained `emitted-*.c` and both executable
copies match Windows receipts byte-for-byte. `symbols.json` and PE output retain
the symbol/import evidence. `receipt-summary.json` makes the scope and trust
boundary explicit. The verifier additionally reads the local PE headers.

```sh
python3 experiments/windows-runtime/verify.py
```

This passes the published archive digest/size check, all 14 expected stage exits,
source/C/exe hash correspondence, shared-glue control and PE architecture checks.
The directory README gives the staged fresh-directory build/run procedure.

Failures were retained rather than overwritten. Long inline encoded scripts
exceeded a remote command transport limit and failed parsing before execution;
file transport then hit the existing PowerShell script policy. State inspection
confirmed that no probe sources/build outputs had been created before retry.
The final transport copies scripts only into the owned task directory and uses
process-only `-ExecutionPolicy Bypass`; it changes no persistent policy.

The first C harness compiled against the official `lean.h` but failed on missing
`stdio.h`. Archive-content inspection confirmed no stdio/stdlib headers. The
existing Windows SDK has such headers, but no mixing was attempted. A separate
`source-v2` kept the original failure intact and used the Lean IO reporting
module with a `lean.h`-only C harness. It compiled and ran with the release alone.
MSVC `dumpbin` was solely a read-only PE/COFF inspector, never a compiler/linker
input. Some read-only state scripts exit 1 because no queried compiler process
was running; their directory listings remain useful and are not build failures.

## Trust and remaining gates

`release-LICENSE` and aggregate `release-LICENSES` are preserved and hashed.
Lean's Apache-2.0 notice, LLVM's Apache-2.0 with LLVM exceptions and the bundle's
GMP LGPLv3/other third-party notices are inventoried by those files; the aggregate
also includes notices for other release platforms. Actual link inputs are the
recorded Windows archives, not every component named in that aggregate. No new
license interpretation or distribution-compliance conclusion is asserted.

Trusted/tested boundaries include the published official binary release and its
metadata, Lean compiler and shipped runtime/Init/dependency archives, generated
C, Clang/LLD, Windows/CRT/DLLs, and C/Lean FFI ownership. This run is not a clean,
hermetic or fresh runtime-source build, a compiler proof, or runtime/FFI
refinement. Resource bounds, OOM, threading/foreign callbacks, lifecycle stress,
bignum semantics, native controls, IME/accessibility, packaging and OS support
matrix remain open. This closes only the named native console execution probe.
No Android/renderer/core/web/native experiment was edited; no device automation,
Apple or bare-metal access, global installation/settings, commit or child agent
was used.

## Parent verifier remedies after review 25

The maintained verifier now checks exact negative-control stdout and actual PE
import/export tables, uses explicit failures that survive Python optimization,
and writes no summary unless `--output` is supplied. Original scripts and inventory
are preserved in the pilot historical directory. Baseline verification passes in
normal and optimized Python; a deliberately emptied negative-control stdout is
rejected in both. These close review 25’s two low verifier findings without
claiming a new Windows execution. See `verifier-hardening.json` in the pilot.
