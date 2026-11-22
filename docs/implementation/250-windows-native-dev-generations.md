# Windows native dev generations — active implementation

2026-11-18. The cross-platform goal remains active. This records actual Windows
native execution separately from remaining host/migration/platform gates.

## Implementation

The Win32/Direct2D host routes per-instance runtime calls through the shared
module ABI2 byte API. Development builds produce a separate compiled Lean DLL;
normal and release hosts reject module/watch/session options. The DLL API table
has no Lean initialization side effect. LoadLibraryExW/GetProcAddress admission
precedes explicit instance initialization on the semantic/UI thread. Fully
qualified UTF-8 paths are converted to UTF-16; drive-relative paths are rejected.
Dependency search is restricted to the DLL directory and System32. The module
has its own application, instance registry and statically linked Lean runtime;
no Lean object or allocator ownership crosses the API. Borrowed packets and
checkpoints are copied by the host. Constructors/native glue remain trusted.

The candidate host context checkpoints canonical domain bytes, restores a fresh
instance at reload+1, runs ordinary Lean initialize/ack decoding, refuses all
candidate commands/native views, and builds a private owning C frame with the
matching stylesheet and real DirectWrite measurements. It changes runtime,
handle, protocol state, mirror, frame and stylesheet together after successful
preflight. The old context is disposed through its old API. Input interaction
state is reset; broader focus/selection/scroll transfer remains open. A refused
candidate retains old state/code. No prior event/command is replayed. Sessions
that have executed effects currently refuse behavior replacement until effect
outcomes can be reconciled safely.

Initialized libraries remain mapped until process exit. Further adoption refuses
at 64 attempts, 32 MiB per file or 128 MiB cumulative file bytes. These bounds do
not account for every heap/TLS allocation; safe unloading/reclamation remains
unproved. OS loader or ABI refusal retains the old app; process-fatal native
faults are not sandboxed by this design.

`NativeDev.lean` now supports Linux and Windows resident hosts. A Windows dev
server creates a new remote task directory under the explicitly configured
LAKEPORT_WIN_REMOTE_BASE. It sends immutable DLL/styles/dependencies through the
pinned SSH route in binary tar streams, checks archive hashes before extraction,
and publishes current.json by rename. DLL filenames contain the full module
hash. The mapped executable and DLLs are never overwritten by builds. Receiver
paths must canonically remain inside that task (GetFinalPathNameByHandleW), and
BCrypt verifies code/style hashes before loading. CSS-only adoption requires the
accepted behavior hash and stages its native frame without changing the Lean
session. Publication identities are consumed before transport starts, so an
uncertain disconnected publication does not reuse its sequence number.

The resident host polls on its existing Win32 timer. Explicit headless mode uses
the same application/runtime/frame machinery with a JSON-lines control pipe and
WIC PNG rendering. The native PID comes from GetCurrentProcessId. The controller
reports its separate SSH transport PID honestly. Native exit stops the dev
server without relaunch. A private stop sentinel requests native cleanup; it does
not kill unrelated applications. Changes to the initial host's assets/fonts/VC
runtime identity currently refuse publication rather than loading incompatible
host resources. Full asset hot replacement remains a gate.

## Real loader/runtime investigation

The first DLL linked but failed the export audit: the stock static runtime's
COFF .drectve section exported 191 allocator/Lean helper/exception symbols, even
with --exclude-all-symbols. This was an actual Windows linker result, not an
assumption that native replacement was impossible. `private_module_archive.py`
checks the source archive against the validated runtime receipt and creates an
owned copy. It replaces only export directive tokens by same-length spaces.
Archive/member sizes and every other byte (code, data, relocations, symbols and
other CRT directives) remain identical. It does not modify the installed Lean
toolchain or other threads' archives. A receipt binds source/output hashes and
all removed tokens. The resulting DLL's actual export table is audited to contain
exactly lp_dev_module_api. Its own transitive dependency closure is audited,
versioned VC redistributables are staged and copied bytes are checked.

The actual source runtime archive is SHA256
4551b9485d6d2fdd9d06d48222f035ed4cc212963feb8edd670679445a7bc07f;
the private export-directive copy is
df312c30724d51a047c63f15e52bc2d2397932d41b24213e6d7c93a69dcd56fa.
The module is about 3.9 MiB, not a rebuilt/relaunched EXE.

Microsoft documents runtime DLL linking and reference counts, as well as the
fact that threads existing before LoadLibrary do not receive a new DLL's
DLL_THREAD_ATTACH. The actual late-loaded Lean counter test therefore matters;
link success alone does not establish TLS/allocator initialization correctness.
[Runtime linking](https://learn.microsoft.com/en-us/windows/win32/dlls/run-time-dynamic-linking),
[LoadLibraryExW](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-loadlibraryexw).
Initialization and teardown stay outside DllMain/loader-lock execution.
[DLL best practices](https://learn.microsoft.com/en-us/windows/win32/dlls/dynamic-link-library-best-practices).
FreeLibrary only discards modules that never entered Lean initialization; it is
not used as an assumed safe generation collector.
[FreeLibrary](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-freelibrary).

## Executed evidence

The configured Windows target was recovered from recent accepted native build
receipts, not selected by a fallback. Direct windows-dev SSH is configured with
no ProxyJump/ProxyCommand/Match/Include routing directives; Mac and bare-metal
were not contacted. Disk checks showed 84 GiB free remotely. A new owned cache is
under C:/Users/russell/.cache/lakeport/tasks/cross-hmr-20261118, while existing
unfreeze caches remain untouched. Its 173 framework C units are source-bound to
the selected fresh closure, and compiler equivalence/cache receipts are retained.

Logs under /home/ubuntu/.cache/lakeport/tasks/cross-hmr/windows:

- same-code.log: real resident Windows application, click1, load DLL and retain1,
  reject old epoch, click2; real DirectWrite/C layout and WIC output; exit0.
- changed-behavior.log: ONE v1 EXE process clicks to2, loads separately compiled
  +2 DLL, retains2, rejects old epoch and clicks to4. Actual behavior replacement.
- incompatible-recovery.log: ONE v1 EXE refuses a separately compiled incompatible
  codec, retains1, remains interactive to2, admits +2 code while retaining2,
  rejects old epoch and clicks to4. No relaunch or event replay. Exit0.
- build-v1-native.log preserves the failed export-isolation result.
  build-v1-private-runtime.log, build-v2.log and build-incompatible.log record
  the subsequent real DLL/host builds and dependency checks.
- cli-build.log preserves a Lean precedence error, fixed in cli-build-fixed.log.
  Full CLI source compilation subsequently passes in cli-full-build.log.
- linux-regression.log passes the full existing resident Linux regression after
  the shared controller changes (real behavior/state/CSS/proof/base/hash/epoch
  checks and clean shutdown). Zero-byte checkpoint encodings are now admitted
  as potentially valid; lack of support is represented by negative status or a
  candidate decoder refusal, not by assuming empty always means unsupported.

The first complete Windows dev launch found an existing PNG-only parser guard
rejecting --dev-session. That guard was corrected without changing production
option admission. The persistent Windows regression now PASSES (`resident-test.log`): Windows
PID16656 throughout, real +1→+2 behavior, retained3→5 then recovered5→7,
white/#123456/#abcdef WIC pixel checks, proof failure with continued interaction,
incompatible migration and stylesheet-base refusal, bad hash and duplicate-key
manifest refusal, old epoch refusal, native exit and CLI0. The native process is
also confirmed absent through Get-Process in native-exit-check.log. Source/CSS
fixtures are restored. This is genuine resident-host behavior replacement.
The separate parent stop-flag check also passes: native PID3896 exits through
the owned sentinel with stdin still open (no quit/EOF), CLI0, independently
confirmed absent by Get-Process. See stop-file-check.log/stop-check-transcript.log.

Run on a disposable starter after configuring the existing Windows target:

```
LAKEPORT_DEV_HEADLESS=1 lakeport dev . --platform windows
node packages/lakeport-cli/tests/windows_native_dev_session.test.mjs /absolute/path/to/disposable-starter
```

The test checks native PID stability, actual +1→+2 behavior and retained state,
WIC CSS pixels, proof failure/recovery, incompatible/base/hash/malformed-manifest
refusal and shutdown. It uses the real Windows host, not a Linux DLL substitute.
Headless results do not certify physical input or interactive desktop behavior.
Apple execution/signing remains explicitly deferred by Russell.

Open cross-platform gates remain stronger migration/receipt relations, pending
external-effect reconciliation, native-view/interaction state retention,
reclamation/fault containment and Apple implementation. Neither a successful
loader test nor a counter proof closes those broader guarantees.

## Promoted SDK snapshot and publication guard

The refreshed resident run `windows/resident-sdk-test-fixed.log` passes against
CSS C81f31c9c / header e08a11a9, using native PID27048 throughout. It repeats
behavior/state, proof, CSS pixels, incompatible/base/hash/malformed and stale
checks. It also mutates an **owned** Windows header copy: a CSS-only publication
is refused before transport, the old state7/pixels remain, and restoring the
source permits a new CSS candidate without an epoch change or relaunch.
`resident-sdk-test.log` retains an earlier fixture setup error (effects_win.c
was missing from the owned copy); that run never launched a native host.

`host_source_pins.py` binds exact copied native source bytes to their original
paths and refuses a staging race. The receipt separates resident SDK identity
from generated app Lean C and stylesheet bytes. NativeDev rechecks initial pins
before every code/CSS publication. Windows also compares the candidate SDK,
runtime dependency, asset and font identity. A native SDK change requires an
explicit new initial host; the server never substitutes an automatic restart
for behavior HMR. Linux receipts and Android snapshot/Java receipts now bind
resident source pins too. Fresh Linux resident and both Android ABI/publication
regressions pass after the CSS promotion; this does not close Android device
or Apple execution gates.

Full CLI build: `windows/cli-source-pins-full.log`, binary SHA256
41241d1fe66576f31e95ddff3552f5f712f6ca2795dff4558cae300bb4edcad0.
The incremental link failure is retained in cli-source-pins.log; rebuilding all
CLI consumers repaired its stale generated specialization reference.
