# Lakeport session broker kernel

Pure Lean 4.35 leaf data/transition contract. This is an initial session-volatile
broker, not HMR, persistence, a security boundary, or an HTTP client. Production
modules `Ids` and `Broker` import only `Init` through their local dependency.
`Proofs` verifies the actual total definitions. `Fixtures` is test-only IO.

`OriginId` compares **all** session, routing epoch, presentation commit and index
fields. Separate wrappers distinguish app commits from presentation commits.
Nat counters never wrap; `incrementWord` refuses overflow for a caller-selected
width. Unconstrained public model constructors do not establish an actual ABI
width or identity authenticity. A supervisor must check session, principal,
capability, owner and actual matching presentation acknowledgement. Route changes
must retain original origin IDs; this kernel does not mint or migrate them.

The contract is deliberately first order: exact ByteArray schema identifiers and
body bytes, with no closures, digest equality shortcut, or interpreter. An
append-only table retains payloads and tombstones. Journals have explicit record
limits; `retainedPayloadBytes` bounds schema/body bytes only. Nat representations,
list overhead, transient copies and interpreter memory are outside that budget.
No compaction/deletion API exists. All appends check budget before building a
candidate. Exact duplicate enrollment/completion/delivery is idempotent, while a
conflicting duplicate rejects and returns the exact old state and zero Go.

| Operation | Legal transition / observation |
|---|---|
| enroll | New origin becomes held; immutable original payload retained. |
| releaseRecorded | Held becomes eligible; duplicate release is unchanged. Withdrawn or handed-out origins reject. This records an assertion, not a proof of host ack. |
| peek | Repeatable eligible payload description; pure function with no state result. |
| commitBegin | Eligible becomes handed out and returns fixed `Go {origin}` only. Payload must already have been obtained by peek. |
| withdraw | Only before handout; retains payload and identity, permanently blocking Go. |
| markUnknown | Only after handout and before known completion; retains uncertainty history. Later reports after completion reject. |
| complete | Records an actual completion/reconciliation result only after handout, including after unknown. |
| deliveredAppCommit | Records consumption of a known completion by a distinct app commit; conflicting delivery mapping rejects. |

Status is a relation among explicit journal facts, not a numeric rank. Unknown
history can coexist with a later known completion and app delivery. Completion
may remain undelivered indefinitely (an explicit orphan), with no fabricated
app admission. There is no automatic resend. Even if budget exhaustion prevents
recording unknown, the retained handout forbids retry. A lost/trapped Go response
is uncertain and must never be interpreted as undispatched. Go is one local
authorization, not exactly-once network/world effects.

The arbitrary-trace proof derives emitted Go IDs from actual transition results,
proves they equal the newly appended handout history, and derives their Nodup
from preservation. Declared entry/record/payload budgets are preserved over arbitrary
traces from initialization. Withdrawal also permanently blocks eligibility. Uniqueness and immutable payload are proved over every Action,
starting from a well-formed initial state. Public raw constructors can describe
invalid states; these are not admission capabilities. Recovery must retain this
journal; process death loses it. No JS/page-crash atomicity or copy-return ABI
correspondence follows from these pure theorems.

Run `python3 tooling/check.py` from this package or repository root. It uses the
pinned local toolchain, unique task-local shm build directories, and no upstream
builds. The fixed expected trace observations are in `Fixtures.lean` and the
checker; runtime receipt parsing rejects malformed/extra/missing/reordered rows.
Seven source mutants must compile before runtime failures count. Negative false
claims and named axiom audits complement positive productive witnesses. Fixture and exact
ordered axiom parsers each reject four malformed receipt canaries; negative claims
require the intended false-proposition diagnostic and a compiling positive control.
Optimized Python is refused. Success receipts are cleared at attempt start and
published atomically only after all gates pass. Receipts
bind source, compiler executable and log hashes. Per-subject audits record standard `propext`, `Quot.sound`, and (for the budget
proof) `Classical.choice`; no project axioms are introduced. No compiler/kernel correctness,
remote service, finite target memory or wire-decoder claim is made.
