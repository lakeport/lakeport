# First-order supervisor protocol (in progress)

This new leaf is a pure executable protocol, not a working app adapter or runtime
HMR implementation. Frozen broker files and their original evidence are unchanged.
Import `LakeportSession.Supervisor.Kernel` explicitly; package-root imports were
not changed. `bootstrap` accepts named external baseline/policy/budget claims and
owns an empty journal and serial histories. Public structure constructors confer
no security authority.

The app compartment owns committed app/presenter state. Private candidates become
committed only after a conforming complete positive reply copy. The supervisor
owns full session/routing/host identity, pending tokens, closed grants, immutable
origin payload journal, presentation bindings, activation CAS and checkpoint
bytes. A correlated normal negative reply clears its flight without changing the
app or journal; invalid messages reject exact old. Postcommit malformed replies
and traps quarantine rather than claiming rollback.

`Accepted.commands` requires a FUTURE held-payload snapshot export bound to the
call, generation, presentation and batch. Current renderer schema1 Committed
replies expose only count; they do not implement this export. Preflight snapshot
buffers and app commit/copy correspondence remain port gates. The fixed host
trampoline calls only the directed instance at top level and never dispatches an
app Presented payload list. `peekCall` exposes retained request bytes/grant and
purpose; load/rebuild imports must be effect-denied. No host ABI is implemented.

The normal path supports external input and observer draining, committed and
NoCommit replies, generation-bound presentation, retryable negative app ack,
remount of the same origins, two-leg release, ordered payload copying, nonce-bound
Go, unknown outcomes, admitted completions and app delivery. The final journal
interpreter derives Go directives from actual frozen Broker replies; staging
passes preflight atomically and is reevaluated before publication. This costs
extra pure evaluation. It is not compiler or ABI conformance evidence.

`Targets` classifies every directive exhaustively. New app calls, app-owned patch
references and remount bindings, plus copy admission authority, are checked against
final logical quarantine/retirement histories. Those histories append typed
teardown outputs to the old prefixes; a helper cannot erase them. Unsafe proposals
become an explicit internal/port fault with teardown and journal withdrawal, not
silently filtered operational output. Copy bytes come from the coordinator
journal, not the app named by their admission binding. Fixed-host teardown and
journal-only Go/diagnostics are separate typed exceptions, with no permission to
call barred app code. Physical isolation/reclamation remains a port gate.

Reload supports schema/ABI-identical compiled replacement. Typed plans reject.
Policy is external trusted deployment input; mandatory receipt kinds, subjects,
exact artifact bindings and duplicate checks are executable admission. These
checks do not replay proofs or authenticate policy. Quiescence uses the latest
accepted observer summary and named external host observations plus derived
absence of pending work and routed composition nodes. Checkpoint bytes are
bounded, retained and handed unchanged to the candidate. Decoder, graph rebuild,
TextConsistent preservation, reseed diagnostics and budget summaries remain
explicit port claims. Reseed accepts only the default mode and equal old/new job
budget; it does not prove observation equivalence or all observers current.

Activation holds both instances until patch ack. Completion journaling continues
while app/copy/Go/delivery pause. Seal applies total rebind/orphan dispositions;
handed-out orphan is visible without inventing unknown. Revert uses a fresh route,
a unique host remount token and a new app presentationAck/presented handshake.
Candidate disposal directives are requests, not resource-reclamation proofs.

Six records and configured command/completion byte maxima are reserved forever
per enrolled origin. This is conservative session-lifetime accounting. The
reservation-availability proofs derive lifecycle missing-slot slack and retained
byte credits from bootstrap, including the attempted checked Accepted batch
before publication succeeds. Semantic eligibility is separate from capacity; a
conflicting completion can still produce restartNeeded with spare capacity. Declared bytes/records do
not bound Nat representation, allocator memory or execution time. No durability,
world exactly-once, unconditional progress, browser/native/Wasm or isolation claim
is made.

Run `build.sh` for serial scratch compilation and observations. `check.py` uses
the pinned compiler and a shared lock, snapshots source, compiles semantic
mutants before counting kills, parses exact subjects, audits selected theorem
axioms and checks false-assertion diagnostics. A receipt explicitly says M1 is
incomplete while essential proofs remain pending. Success publication is atomic
last; stale success is removed at attempt start. This is not fsync durability.

The Lean autonomous driver is still missing: `turnEnd`, `activate` and
`requestCopy` are checked model control intents. The future host bridge may not
select phases, activation or journal origins itself; a pure Lean
`nextInternal`/`advance` driver must choose them. This is an explicit missing Lean
integration gate, separate from native/Wasm/host conformance.

Stage1 adds kernel-checked proofs in `CallProgress`, `Acknowledgments`,
`RemountHealth`, and `ReleaseCausality`. Their bounded snapshot was accepted in report78 and is preserved unchanged in
the accepted-stage1-report78 checkpoint. New Stage2 sources remain unaccepted
until a fresh whole receipt is verified. Their main signatures
quantify arbitrary message lists through the actual exported `step`/`trace`:

| Selected theorem in `Supervisor.Calls` | Statement scope |
| --- | --- |
| `step_progress` | Any pending Flight token is retained or freshly minted at the old nonce frontier. Activation's patch-response Flight is included. |
| `step_shape`, `step_call_binding` | Actual emitted app calls form an empty or singleton list; the emitted token equals the stored Flight token and consumes precisely one frontier nonce. Patch correlation references are excluded. |
| `trace_call_nonces_nodup`, `bootstrap_call_nonces_nodup` | Actual emitted app-call nonces never repeat, even from arbitrary starting states. |
| `exclusive_trace`, `bootstrap_exclusive` | A pending app call and payload-copy operation cannot coexist, starting from the stated invariant or named bootstrap. |
| `bootstrap_ack_publication` | A final pending ack token and exact awaited Publication have a historical admitted exact hostAck/remounted leg for that same token. This is proof history, not runtime retry authority. |
| `trace_old_token_awaiting` | A final pending token below the starting frontier preserves the exact awaited Publication throughout that suffix. |
| `bootstrap_barrier_only_ack`, `bootstrap_remount_health` | Barrier flights are ack-only; a live barrier has exact remount-token/publication binding and nonce plus empty origins. A barred barrier may lack awaiting data. Raw quarantine entries are proved supported by old history or emitted teardown before authoritative finalization. |
| `bootstrap_admitted_remount_publication` | Actual successful remounted admission from bootstrap has the exact stored token, current binding and awaited presentation-only Publication with matching call nonce. |
| `bootstrap_newly_released_host_ack` | A newly released broker origin has an earlier admitted hostAck of the exact Publication and a current correlated Presented with exact commit/count and origin membership. Empty-origin rollback remounts cannot release commands. |

The checker audits a literal selected list of new guarantee and helper names;
axiom closure includes their dependencies. It compiles all proof modules, keeps
model observations separate from app/runtime conformance, and requires specific
named semantic kills for call/copy exclusion, reused call nonces and wrong
remount correlation. Baseline and every compiled mutant artifact are retained as
content-addressed files in a new source-bound checkpoint with copied sources,
generated audit/negative programs, receipt and logs. A failed attempt retains an
explicit failed-closed incomplete manifest. The earlier report52 checkpoint is
unchanged. Every Lean invocation, including version checks, uses `-j1` under
`/dev/shm/lakeport-pure-compile.lock` before the local build lock.

Stage2 proof modules now derive reservation availability, retained Copy-to-lookup
and actual Go payload correspondence, ordered admitted checkpoint/validation
lineage, current disposition coverage, guarded activation CAS, preactivation
old-instance-call cut invalidation, paused completion/unknown append frames,
immediate pre-recovery broker equality and seal-only orphan withdrawal. Their
selected signatures are exported by the checker; the new corpus is separate
from the pinned baseline. The whole Stage2 receipt remains pending.

Known model/API gaps are recorded explicitly in stage2-model-spec.json: conflicting
or oversized completion after a known completion maps semantic failure to
restartNeeded, a historical orphan still bars delivery after later rebind, and
first-leg remount trap/rejection is stale so a later matching success can still
be admitted. These observations do not claim recovery conformance.

The autonomous Lean driver remains an implementation obligation. The port and physical-runtime gates
remain separate; these model proofs do not discharge them.

## Disk scratch and cleanup (2026-11-10 infrastructure correction)

Build/check scratch defaults to
`/home/ubuntu/.cache/lakeport/tasks/supervisor/scratch`, never tmpfs.
Each driver/signature/legacy focused invocation gets a unique temporary directory
and removes it on normal or exceptional Python exit; whole-check/audit/mutant
runners use TemporaryDirectory, and build.sh has an EXIT cleanup trap. Retained
source, receipt, log and artifact evidence stays under supervisor/evidence.
Legacy focused runs seed verified artifacts from immutable disk checkpoints;
Stage2 dependencies are read from retained attempt artifacts, not abandoned
scratch. Abrupt SIGKILL cannot run cleanup; leftover disk scratch is disposable
only after its process has exited.

The pinned compiler is read directly from its existing disk offload location.
The shared `/dev/shm/lakeport-pure-compile.lock` is retained as synchronization
only; do not unlink its inode. The shared toolchain symlink and other owners'
paths are not owned by this runner. Historical checkpoint scripts/commands remain
unchanged as evidence; use the current runners for future work.

Runners override inherited `TMPDIR`, `TEMP` and `TMP` with disk scratch;
compiler subprocesses receive all three set to their invocation's temporary
work directory. `build.sh` exports the same variables to its disk build directory.
Legacy caller environment settings cannot redirect subprocess scratch to tmpfs.
