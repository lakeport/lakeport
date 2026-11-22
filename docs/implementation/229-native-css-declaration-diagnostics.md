# Native CSS declaration diagnostics

Status: 2026-11-17, implemented foundation; complete support classification remains
open. This extends the gaps inventoried in225 without treating retained CSS as
implemented rendering.

`lpcss_audit_declarations` visits rule declarations, keyframe declarations and
registered custom properties, including declarations behind inactive guards.
Its source references identify array positions, rather than changing cascade
priority. An inventory callback has `conditions_evaluated=false`: it does not
claim the guard matched or that a target consumes the property.

Optional cascade diagnostics carry the source reference, original property/value,
derived property/value, node, phase and target label. Strings borrow only for the
synchronous callback. Target labels describe evidence; they do not select different
CSS semantics. The default sink makes diagnosed failures visible on stderr.
Provenance follows variable substitution, shorthand expansion, importance,
rollback and winning values. Unknown origins remain explicitly unknown.

The codes distinguish retention, invalid literal, unresolved substitution,
unsupported lowering, absent shared computed consumer, unresolved value,
resource failure and approximation. Final unhandled properties report an absent
consumer. Existing partial paths still need a complete consumer/grammar registry;
absence of a diagnostic is not a complete implementation certificate.

The foundation's corrected immutable source is
`/home/ubuntu/.cache/lakeport/tasks/css-declaration-diagnostics/parent/final-source-v2`,
with C SHA-256
`543ba5dc115000f6ca849e76c81aec875061498a43b8b2919f134b76e7121e7e`.
The durable Linux runner is
`packages/lakeport-desktop/linux/tests/run_declaration_diagnostics_tests.sh`.
Its source-bound run under `css-declaration-diagnostics/parent/runner-v2/evidence`
passes 279 diagnostic assertions and 8 allocation-diagnostic assertions under
ASan/UBSan. The earlier six-case run missed internal custom-map copy failures;
the expanded failing run and correction remain preserved. This foundation did
not yet provide whole-cascade transactional failure handling; that is a separate
checked-resource increment.

The broad Tailwind inventory retained 512 declarations/registrations in nested
output and 524 in optimized output, with 232 guarded declarations in each mode.
These are retention counts, not rendering or guard-evaluation passes. Historical
paint, Windows and Core-integration receipts retain their exact source subjects;
later resource-context changes require fresh source-bound tests.

Remaining gates include complete declaration admission/consumer coverage,
CSS error recovery, unresolved-value policy integration, rendering differences
already recorded in220–225, and actual current shared-engine platform adoption.
No full Tailwind or CSS-spec conformance pass is claimed.
