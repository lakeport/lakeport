# Hash-pinned eager split-loader research candidate

> **24 November follow-up:** [Verified eager split startup](verified-eager-split-startup-acceptance.md) now passes a fresh source-bound CLI build, emitted-page Chromium execution and old/new frontend compatibility. The record below retains its historical source and artifact identities. Progressive loading remains open.

The test-only loader candidate passes 42 local controlled admission/lifecycle tests.
Its preceding revision passes actual compiled-Lean differential gates on Windows/Node and Linux/Node. Production split
startup and progressive hydration remain **NOT ACCEPTED**. The candidate lives
under CLI tests; `boot.mjs`, shipped runtime modules, CLI sources and current
runtime asset bytes are unchanged. No default or advertised capability is enabled.

## Candidate mechanism

The [candidate](../../packages/lakeport-cli/tests/split_wasm_loader_candidate.mjs)
reuses the existing single-terminal `createStreamingWasmHook` /
`instantiateWasmModule` lifecycle. A caller pins the manifest SHA-256. The candidate
bounds readable responses, checks canonical same-origin artifact paths, rejects
redirects, and verifies exact core/secondary lengths and SHA-256 values plus the
placeholder-map digest. It admits the current single-secondary manifest shape,
not arbitrary executable dependency graphs.

Only after every artifact passes admission does it compile both Wasm modules.
Primary placeholder imports must match the declared count; secondary imports must
use only the primary namespace and one shared table. The primary instance is
created with throwing placeholder functions. Secondary instantiation must replace
all mapped table slots before the primary is delivered to the Emscripten factory.
All partitions are eager, including when the route claims to need only core:
route metadata does not establish initialization independence.

There is no monolithic fetch or JavaScript application-semantics alternative in
this path. Cancellation reuses the existing terminal channel, prevents late
readiness delivery and cancels late response bodies where observable. Engine
compilation/physical cancellation and platform behavior remain trusted; this is
not a physical resource or arbitrary hostile-module safety proof.

The manifest pin provides byte integrity relative to the caller's trusted pin;
it does not authenticate a publisher. The Emscripten JS factory is separately
trusted. The actual harness hashes its file before import and the transfer wrapper
checks every source before/after execution, but the candidate itself does not
establish factory-to-Wasm correspondence. A production transport/factory binding
still needs admission. Response limits (512 KiB manifest, 64 MiB per Wasm, 256 KiB
map) are bounded-spike implementation limits, not adopted product/performance budgets.

## Executed controlled and real-Wasm gates

[Controlled tests](../../packages/lakeport-cli/tests/split_wasm_loader_candidate.test.mjs)
passed 40/40, zero skips, locally and inside the guarded Windows job at the original
candidate revision. The reader-cancellation follow-up below passes 42/42 locally. Cases include
manifest/artifact pinning, lengths, malformed/duplicate map identities, paths,
namespace/dependency mismatch, unsupported partitions, route references, incomplete
table patching, missing/corrupt bytes, pre-abort, late response cancellation,
abort during compilation, oversized responses and a primary start that calls an
unpatched placeholder. These use Wasm engine doubles; they do not prove engine
or compiled-Lean behavior.

### Reader-cancellation follow-up

A new controlled regression failed on the preceding candidate: after aborting a
supplied fetch response whose body stalled, startup rejected but the body had
received zero cancellation calls and retained its reader. The reader now listens
to the hook's abort signal, cancels once, removes its listener and releases its
lock. It does not await an underlying transport cleanup promise that may never
settle. This releases the candidate's reader; it cannot force an arbitrary
transport implementation to release its own resources.

Both external abort and failure of a parallel secondary request now cancel an
already-reading sibling. The first new case deliberately returns a never-settling
cleanup promise. Both assert zero compilation/delivery, a single cancellation,
an unlocked stream and the original failed/aborted terminal state. The full local
controlled suite passes **42/42, zero skips**, using Node 22.23.4; raw output is
retained at `split-loader-candidate-20261124/reader-cancellation-tests.log` under
the disk-backed task root. No compiler, browser or actual-Wasm run was launched
for this follow-up while local disk was below the build floor. The real-Wasm
results below retain their preceding source identity; they are not relabeled as
verification of this reader change. Production loading remains unaccepted.

A subsequent guarded Linux replay on source `a1eb6a77` now also passes the actual
compiled-Lean gate after this change: **1/1, zero skips**, 17 patched slots,
the same five exact route transcripts, and missing/corrupt secondary rejection
with zero delivery. Node 22.23.4 was pinned before/after; observed peak RSS was
187.0 MiB. Source pins are checked before/after, allowing only the two committed
candidate/test changes from the original snapshot. Raw admission, command,
stdout/stderr and report are under `split-loader-candidate-20261124/linux-reader-v2`.
The fixture and runtime retain their earlier identities. This adds local Node
reacceptance; it does not add Windows, browser or production activation coverage.

The [actual harness](../../packages/lakeport-cli/tests/split_wasm_loader_candidate_actual.test.mjs)
then uses the retained current workspace-board SSG Wasm/factory and unchanged runtime. Windows
Node **24.22.2** executes the real primary and secondary modules and the production
runtime client/session. The candidate patches **17/17** mapped slots before factory
initialization. Exact decoded messages and canonical trees match the monolithic
reference across initialize, `/motion`, `/router`, `/`, `/motion`; node counts
are **267, 172, 131, 267, 172**, with zero placeholder calls.

A missing secondary (controlled 404 response) and one-byte corrupted secondary
both reject the factory wrapper, deliver zero instances and fetch no monolithic
fallback. Fetch responses are file-backed controlled responses: this is not an
HTTP server/browser conformance result. The test passes **1/1, zero skips** with
`LAKEPORT_REQUIRE_VERIFIED_SPLIT=1`; missing fixture configuration cannot silently
turn a required run into a skip.

| Retained input | SHA-256 |
| --- | --- |
| Manifest | `e99e7565a14f0706de44cdc561192e1d256096cb153bd032ed53da39a5d6df3e` |
| Core | `9c8385913e7d2982f8334e0487f9ce1d1e5fcaaa3b3621afca56f148bac21f02` |
| Secondary | `8155a751f5edb48a2899fdc731d53e8e8810b64b202167def3af541cb225698b` |
| Map | `7e5644283fa027d19138351e29672a07192f38c7b47e4d53124dd5ee11a99e68` |
| Monolithic reference | `a67972b321b0a4b792f3b4f5c5931b3425cbe0bcf515af5521acf6e0a14d3082` |

## Host/resource and source custody

The local large-Wasm gate was not admitted below the Linux disk floor. The native
Windows job ran independently under the existing, previously control-tested
Windows Job guardian: 3072 MiB sampled job RSS bound, native free-memory/disk
floors, ready gate, timeout, cancellation and kill-on-close. Linux performed only
a streamed source transfer and small receipt collection with a 4 MiB output budget;
no large local snapshot archive, compiler or full-Wasm execution ran there.
This result establishes Windows/Node execution, not a local Linux gate.

The managed job exited zero in **4.618 seconds**, peak observed RSS **179,568,640
bytes** (171.25 MiB), peak reported private commit **276,369,408 bytes**, ten observed
process identities. Its resource samples retained more than 5.59 GiB free native
RAM and 82 GiB disk. Guardian bootstrap lies outside the managed child job;
private commit is not RSS or a proof of a physical-memory maximum. These are raw
single-run observations, not a performance-admission measurement.

The first source preflight accidentally included build-only `ssg-prerender.mjs`,
which is absent from the shipped dist; it halted before transfer or native launch.
The successful second attempt stages only shipped runtime modules, verifies each
against the accepted dist, and checks every transferred file via SHA-256 before
running tests. The three candidate files are source snapshots on base `77adcd43`;
their exact hashes and dirty-state inventory are retained. The post-run Node binary
inventory records `1c331340fa6cac5e4294725959070a143fa0507195a78ad77eed7943f719aac9`;
its executable digest was not sampled before execution. Version was printed during
the guarded job. An initial post-run shell-quoting error failed parsing; the
encoded-command inventory retry is a post-run observation only.

Evidence root:
`/home/ubuntu/.cache/lakeport/tasks/split-loader-candidate-20261124`.
`acceptance.json` binds the source files, report, native resource receipt and raw
records. The retained remote snapshot is
`/c/Users/russell/Lakeport/split-loader-candidate-20261124-v2` on `windows-dev`.
It contains the exact test/runtime/fixture inputs and job logs for replay. The
workflow now runs the controlled candidate tests; it does not claim to execute
the actual fixture gate on hosted CI. Workflow verification and 12 mutation tests
pass locally.

## Linux follow-up after authorized emulator retirement

After Russell confirmed the old Lakeport HMR emulator was obsolete, it was stopped
through T3 device tools and its exact writable state/registration retired. Shared
Android SDK/system images and the parent test evidence were preserved. The cleanup
covered 3,487,875,072 allocated bytes; observed free space increased by 3,487,834,112 bytes during retirement, leaving just over the local 10 GiB floor;
this admitted the small existing-Wasm test, not an unbudgeted CLI/SDK rebuild.

The identical committed candidate source passed the actual gate on **Linux Node
22.23.4**: 1/1, zero skips; all 17 slots patched; the same five typed message/tree
transcripts matched; missing/corrupt secondary responses rejected with zero
delivery. It ran under canonical nonblocking locks, the local host/raw-cgroup and
disk floors, a 3072 MiB RSS watchdog, 120-second timeout and 4 MiB output reserve.
Observed wall time was 0.992 seconds and peak RSS 203.1 MiB. Node executable and
candidate-source hashes were checked before/after; a post-run runtime check
matches the accepted Windows snapshot and unchanged source. This does not exclude
a hostile concurrent filesystem writer. Inputs remain ordinary trusted-workspace
artifacts. OOM maximum remains 11.

The follow-up is retained under the evidence root's `linux-v1/`, with its own
admission, command, raw output, report and acceptance records. Earlier Windows
and resource-refusal records are unchanged. The emulator retirement has a separate
manifest and recreation configuration under
`/home/ubuntu/.cache/lakeport/tasks/obsolete-lakeport-avd-retirement-20261124`.

## Remaining production gates

The [production execution gap](current-split-runtime-execution-gap.md) remains:
emitted pages still load monolithic Wasm. This candidate supplies stronger bounded
artifact admission and eager shared-table execution evidence. It does not solve
initialization closure extraction, lazy loading, the shared Lean plan/activation
validator, scheduler proof, browser cancellation/IME/HMR, factory transport binding,
publication/CSP, or statistical byte/startup/long-task/heap/input comparisons.
General primary memory/table import ownership, Wasm start effects and generation/RC isolation are not admitted by the candidate; the passing fixture does not prove them for other modules. All partitions load before startup, so no initial-byte or latency improvement is
claimed. The next production integration must retain those gates and frontend-before-
backend capability negotiation; the test-only candidate is not an enabled feature.
