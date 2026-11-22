# Full neutral data codec: bounded parent acceptance

Parent accepts the pure grammar-v1 codec checkpoint under report69's bounds.
This does not accept a Producer command boundary, Session2, an ABI, or target
runtime conformance. The full framework remains incomplete.

Owner receipt: `acae2e7eabff9f9475005214d113b673928aa035850b4d9015634e42a463c052`
at `packages/lakeport-data-codec/evidence/full-receipt.json`. Source and compiled
attempt remain frozen under `full-attempts/20261110T094047018542Z`.

## Independent evidence

Parent rehashed 11,116 located bindings with zero mismatches. An initial generic
walker treated thirteen logical dependency names as workspace paths; that failed
resolution result is preserved. Resolving those entries using their recorded
destination paths passed. This is tooling history, not a codec failure.

Parent rebuilt Basic and all seven codec modules in an isolated directory with
pinned Lean4.35, the shared compile lock and one job. All 98 exact named axiom
closures match the owner and use only propext, Classical.choice and Quot.sound.
All 60 primitive, 725 frozen full-codec and 22 separate supplementary checks pass.
Parent used the frozen literal expectations, without regenerating them.

Parent freshly compiled and evaluated all eight baseline/mutant derivative
runs for four controls. Failure sets exactly match the owner. The parent checked
each derivative source against the original or full mutant with exactly the
listed theorem declarations omitted. The two consistent field/tag swaps omit
nothing. Their literals catch changes that preserve the inverse laws. Byte-cap
and positive-public-depth bypasses have matched proof-omitted baselines; their
executable failures are credited separately from the owner's named full-proof
stops. Parent inspected but did not rerun those full-proof stops.

The depth mutant survives all original 725 checks and fails the three added
recursive-depth discriminators. This coverage limitation and its correction are
part of the accepted evidence; the supplement is not folded into the historical
725 count. These are compiled Lean evaluator observations, not C/Wasm tests.

Parent scripts, execution logs, baseline and mutation results, and a retained
compiled-build archive are under `experiments/data-codec-parent/full-review/`.
The prior independent Python decoder checked the literal grammar separately.
Source inspection of Payload, Signatures and Length is recorded alongside it.

## Meaning and limits

The concrete functions establish prefix and whole-payload inverse laws,
canonical byte consumption, exact EOF, and admitted size/depth/numeral-width
bounds. Payload magic is LPDT, grammar version is 1. The literal vectors fix
constructor tags and handle-field order independently of inverse proofs.
Encoder completeness is conditional on the protocol and deployment bounds;
not every mathematical Term fits the fixed byte ceiling. No truncation is
permitted. Limits carry a maximum byte ceiling of 2^31−1.

The bounds are mathematical admission checks. Precheck traversal, parser stack,
CPU cost, peak allocation, extern implementation fidelity and platform behavior
are not certified by this acceptance. Payload decode does not establish WT,
known schema references, correct module epoch, command canonical-image admission,
handle liveness or capability authority. Those belong to the additive Producer
and later Session/coordinator adapters. No upstream import revision is promoted.

The signatures are accepted for the next serial additive Producer.CommandBytes
increment already described in report69. Preserve this accepted checkpoint before
new work; do not edit the codec or accepted Producer/Neutral definitions. That
increment still owes concrete checkCommand composition, schema/reference checks,
ordered bounded command images and an independent real command literal. Its
own receipt and review are required before integration or runtime claims.
