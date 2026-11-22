# Executed declaration diagnostics across retained Tailwind rules

Status: 2026-11-17. Audit tooling implemented and executed against the immutable
checked-CSS source in231. This advances runtime consumption diagnosis beyond the
static dispatch association in225; it does not implement missing effects or
establish rendering support.

`linux/tests/css_rule_diagnostics_audit.c` decodes an actual LPCS stylesheet,
computes its root environment at desktop 800×600, and evaluates each retained
rule's declarations as an unconditional universal rule on a synthetic DIV. Each
probe retains the whole rule's declarations together, registered custom-property
defaults, keyframes and inherited root variables. It borrows the decoded arrays
without mutating them. Checked cascade refusal is a failed audit run.

Original selectors, media and supports conditions are deliberately replaced for
these probes. The tool does not claim those original rules matched. Utilities in
separate rules are not combined: a substitution failure may describe an isolated
composition dependency, rather than a failure of a complete styled element.
Root diagnostics are separately labeled. No node layout, paint or platform host
is executed.

`summarize_css_rule_diagnostics.py` joins callback references to the original JSON
sidecar and verifies the exact original property/value tokens. It checks complete
rule/declaration counts and rejects mismatched sidecars. Compiler warnings remain
separate from runtime diagnostics. Unassociated callback origins remain explicit;
none occurred in these three runs. A declaration without a callback is always
**unclassified**, because losing declarations and incompletely diagnosed
consumers can both produce no callback.

| Actual LPCS fixture | Rules | Declarations | Runtime events | Missing-consumer events |
|---|---:|---:|---:|---:|
| Admission audit's small authored fixture | 17 | 25 | 18 | 5 |
| Broad real Tailwind nested output | 110 | 439 | 42 | 39 |
| Broad real Tailwind optimized output | 110 | 451 | 48 | 45 |

The broad runs each report two unresolved native values (`65ch` and a 3D
transform) and one gradient substitution failure in the isolated context. The
small fixture reports invalid-literal and unresolved-variable controls, ordinary
font shorthand without lowering, known approximations and four unresolved
`border-width:inherit` expansions. The latter exposes incomplete CSS-wide keyword
handling in a recognized property family. These are observed diagnostic events,
not counts of distinct failing utilities or pixels. Static association counts
from225 are different subjects; normalization and winner selection can change
which retained declarations reach a callback.

All three runs exit 0 under strict C11, ASan/UBSan, leak and stack-return checking,
without candidate switches. A fresh invocation of the durable runner reproduced
the nested JSONL byte for byte. The negative sidecar-association control exits 2.
The three production CSS files still match public-v3; no layout, frame or host
source was changed by this audit.

Evidence:
`/home/ubuntu/.cache/lakeport/tasks/css-rule-diagnostics-audit/receipt.json`, SHA-256
`2b1be17fd391ba08124a5f6800f01aa364f48c2b11366aa0b290cdf39bccadd2`.
Raw JSONL, associated reports, source hashes, compiler command/log and negative
control are preserved beside it.

To run against a chosen source snapshot and compiled fixture:

```sh
bash packages/lakeport-desktop/linux/tests/run_css_rule_diagnostics_audit.sh \
  SOURCE_ROOT FIXTURE.lpcss /home/ubuntu/.cache/lakeport/tasks/NEW_AUDIT
python3 packages/lakeport-desktop/linux/tests/summarize_css_rule_diagnostics.py \
  FIXTURE.json /home/ubuntu/.cache/lakeport/tasks/NEW_AUDIT/audit.jsonl
```

The runner snapshots dependencies and refuses an existing evidence directory.
This inventory informs the next implementation work: complete CSS-wide keyword
handling, ordinary font shorthand, and actual value/effect consumers. Font-relative
units need real font measurements; guessed half-em metrics cannot establish
cross-platform parity. Full consumer classification, current owning-frame
integration and all-target rendering remain separate open gates.

## Follow-up: explicit inheritance baseline

The border diagnostic prompted a focused probe of explicit `inherit`, using the
[CSS Cascade requirement](https://www.w3.org/TR/css-cascade-5/#inherit) that it
select the parent's computed value even for normally non-inherited properties.
An actual two-rule, zero-warning LPCS fixture supplies simple fixed parent values
and explicit inheritance on its child. Parent positive controls pass. Of 50
expanded field relationships, **42 fail** on the frozen public-v3 source. The
process exits 1 for those conformance assertions with empty sanitizer stderr.
This is a newly measured failure gate, not a passing test suite.

Failures include box dimensions, spacing, borders, flex metadata, opacity and some
normally inherited text fields. The case does not establish that all inherited
properties are broken: eight relationships pass. Shorthand expansion yields
multiple checks, so these are not 50 distinct property or utility failures.

The source, compiled fixture, exact failed/passed field lists and object/producer
hashes are preserved in
`/home/ubuntu/.cache/lakeport/tasks/css-wide-keywords/baseline-receipt.json`.
Initial/unset/rollback keywords, complex owned values and rendering still need
separate cases. No production CSS file changed while recording this baseline.
