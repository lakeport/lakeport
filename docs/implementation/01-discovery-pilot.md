# S1 — minimal agent-facing contract discovery

The [runnable pilot](../../experiments/discovery/README.md) implements a bounded
M7 slice beside a selected public pure contract fixture. It emits machine-derived
context from Lean declarations, rather than prose asserting checker success.
Run `python3 experiments/discovery/check.py` from the repository root. The runner
checks installed stock Lean 4.35.0 commit
`eb6cafb7290e8bd5f2937522d8d804f58f02bafc`; it installs no toolchain or external
package and makes no global configuration changes.

The exporter performs exact fully qualified environment lookup; emits elaborated
types with fixed fresh `pp.all` settings, structural type/value Exprs, direct
constant references, local declaration flags and Lean's transitive logical axiom
closure; and returns structured unknown/unqualified/truncation diagnostics.
Qualified lookup does not implement namespace resolution or ambiguity handling.
The direct-edge count budget names every omitted edge and retains full axioms;
it is not an output-byte budget. Direct edges cover both type and available
value, not a complete recursive executable dependency graph. Source files,
compiled oleans and Lean executable get SHA-256 identities in the Python receipt.
No environment digest, source map, authenticated receipt or independent kernel
replay is claimed. Unknown fields remain explicit.

Twenty queries exercise productive contracts, notation, unknown and
instruction-shaped strings, unqualified lookup, zero-budget truncation,
`Spike.reserve` and `Composition.prepare`, plus pinned trust canaries. The
[receipt](../../experiments/discovery/evidence/context.json) records actual
commands, diagnostics and generated records. Every trust canary's axiom closure
is compared with actual `#print axioms` output from the same pinned Lean run.
The private helper path retains its custom assumption; sorry retains `sorryAx`;
`native_decide` retains its generated compiler-trusting axiom. Opaque, partial,
unsafe and implemented_by fixtures have empty logical axiom closures, which do
not establish executable trust. In particular, the partial source compiles to an
opaque declaration whose definition-safety partial flag is false. This is tested
explicitly so that flag cannot be mistaken for termination evidence.

The implemented_by canary has a logically proved value seven, reduces to seven,
and executes to nine through an unsafe replacement. The exporter reports the
replacement attribute and unsafe flag locally, while marking transitive execution
trust and partial source origin unknown. These are intentionally unapproved
canaries, not imported framework assumptions or runtime guarantees. Exact pinned
outcomes and field meanings are tabulated in the pilot README.

Two separate fresh Lean invocations must emit identical canonical semantic-record
bytes with sorted JSON keys; their hash is recorded. Timestamps and build/command
diagnostics live outside that deterministic comparison. Three isolated compiled
environments test the same `IdentityContract.fact` name: a changed statement
changes source/type/olean identities; a proof-only change retains type identity
but changes source/proof/olean identities and rechecks its axiom closure. This
supports the architecture's rule that proof-only edits still require receipts
and assumption checks. Hash equality is not semantic equivalence, authenticated
provenance or a complete invalidation algorithm.

Lean owns semantic discovery. Python is explicitly trusted orchestration for
subprocesses, exception-based checks, SHA-256 and packaging. Lake, Lean's
compiler/runtime and imported axiom metadata remain dependencies. A failed Lean
command or failed assertion prevents a new success receipt. The process does not
authenticate itself or defend against a malicious compiler. Full 39-symbol audit
parity and seven invalid-proof checks are separate checker work: negative proofs
are not valid exported declarations.

Missing pieces remain bounded and explicit: recursive semantic closure,
reverse-impact and pagination APIs, strict byte budgets, source spans,
post-receipt freshness, independent kernel replay, artifact authentication,
intent adequacy and model/runtime correspondence. Pretty-print completeness has
no independent certificate; structural Exprs accompany it. No benchmark, token
saving, agent advantage, physical runtime property or platform viability follows.

Next small cold-agent task: give an independent agent only the receipt and
fixture names, asking whether `transitive` is acceptable under a standard-axioms
policy and whether empty axioms establish executable correspondence for
`logicalSeven`. Freeze the expected answer independently first (reject custom
assumption; replacement execution differs despite empty logical closure). Then
provide the changed-statement/proof-only identity fixtures and ask which records
must be regenerated. Record actual recall/errors and context bytes without
inferring advantage from one task. Integrate with stable M0 public contracts only
after their interface and subject identity schema exist.

Universe parameter order is preserved as a sequence and tested with explicit
nonalphabetic binders `z, a`; dependency and axiom sets alone are sorted.
The current string resolver uses `String.toName` and does not encode arbitrary
Lean names with quoted components or embedded dots losslessly. Exact lookup is
limited to the ordinary qualified fixture names here; this is not a general
Lean Name codec.
