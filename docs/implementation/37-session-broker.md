# Initial persistent-session broker kernel

2026-11-10. `packages/lakeport-session` introduces a pure reusable Lean leaf
contract supporting the proposed report-35 coordinator. No SessionCoordinator,
checkpoint, loader, interpreter, UI, service, host adapter or full HMR is included.
Compiled Lean Wasm remains the preferred future route; no JS/remote fallback is
introduced. No upstream modules are modified or rechecked by this leaf checker.

The checked interface has distinct SessionId, RoutingEpoch,
PresentationCommitId, AppCommitId and full-field OriginId. Exact ByteArray schema
and payload retention avoids function-bearing generic payloads. Every append
checks declared record and payload-byte limits before candidate construction;
entry count is separately limited. The budgets do not bound Nat/list/allocator
memory. Checked word increment rejects exhaustion without freezing a wire width.

The persistent identity discipline is append-only: no deletion or re-enrollment
can clear a handout or withdrawal. `peek` describes the retained payload before
`commitBegin`, whose response contains only fixed Go/origin data. This split does
not itself establish an ABI copy guarantee. A missing/trapped handout reply is
uncertain. `markUnknown` cannot restore eligibility and cannot add new unknown
status after known completion. Actual late completion/reconciliation is allowed,
and remains orphaned until explicitly mapped to an AppCommitId. No policy infers
safe retry from cancellation, journal resource failure, or missing app delivery.

`releaseRecorded` records an explicit supervisor assertion. Future integration
must prove correspondence to the actual matching presentation ack; this module
cannot manufacture that host evidence. Cross-session, principal, owner and
capability authorization remain supervisor duties. The broker is not a security
boundary. Go denotes local authorization only, not exactly-once HTTP effects.

Proofs on actual definitions cover exact-old rejection/zero Go, origin uniqueness,
immutable retained payload, monotone handout history, arbitrary-trace Go IDs
Nodup, no resend after handout, withdrawal rejection after handout, unknown safety,
known-completion precedence, permanent withdrawal and declared resource-budget
preservation over arbitrary traces. Productive checked witnesses and a frozen
21-observation executable corpus include enrollment, release, peek, Go, unknown,
late completion, app delivery, duplicate conflicts and resource exhaustion.
The package README documents the legal transition relation and public limits.

The local checker compiles runtime mutants before counting kills, fails closed
on malformed fixture receipts, rejects false positive-sounding claims, and emits
named theorem axiom audits with exact ordered subjects and per-subject closure.
The standard closure includes propext/Quot.sound and Classical.choice for the budget
proof; no project axiom is introduced. Eight parser canaries and positive controls
for each intended false-proposition rejection harden receipt handling. Optimized
Python is refused; stale success is removed at attempt start and success is
published atomically last. `evidence/checks.json` binds source/compiler/log
identities and per-mutant failed observations; these are bounded local Lean
results, not browser/native/Wasm ABI conformance. Runtime fixtures use test-only
IO. Production imports are `Init` plus local pure declarations; Lean's compiler,
kernel, runtime and standard-library implementation remain trusted inventory.

Open port gates: actual persistent Lean coordinator, ack/release composition,
pre-Go peek copying and post-Go trap correspondence, capability/principal checks,
finite runtime ID admission, static payload interpreter, journal persistence,
reconciliation policy, source-to-target conformance, crash/recovery and HMR.
Session-volatile state cannot survive page/process loss. No host/device/browser,
network/download, external side effect, or bare-metal access is part of this work.
