# Native declaration admission and consumption audit

Status: 2026-11-17. This is an executed read-only audit, not an implementation
or a native rendering acceptance. It identifies the next work after the bounded
colour/gradient tranches; full Tailwind and standards support remains incomplete.

The original audit’s zero-warning LPCS demonstrated incorrect winner behaviour: missing custom
properties revive earlier `width:10px` and `opacity:.25` declarations instead of
taking the winning declaration's unset semantics. Invalid literal width can also
erase an earlier valid width. Colour/gradient special handling has not generalized
to every property. Winner correctness must precede broader value support. The bounded correction and
its remaining token/grammar gates are recorded in [checkpoint226](226-native-variable-winners.md);
the original audit observations and receipts remain unchanged.

Further executed evaluator observations include ordinary `font` shorthand
lowering to no slots, real Tailwind `max-w-prose` losing `65ch`, `line-clamp-3`
retaining clamp but losing its legacy display value, and `rotate-x-12` losing its
transform. `wrap-reverse` collapses to ordinary wrap despite a TRUE capability
query. These are numeric/field observations, not screenshot proofs of every
effect; in particular clamp field consumption alone does not establish clipping.

The static broad inventory finds39/439 nested and51/451 optimized retained
declaration instances without shared-C lowering/computed dispatch. The finite
utility census associates such declarations with10,536 distinct candidates per
mode, across130 property names. This is conservative source association: inactive
selectors/guards or later losing declarations do not establish an executed
utility failure. Masks, filters and typography/motion metadata are major families.
Windows has some separate host consumers, so shared-C/Linux gaps must not be
reported as blanket all-target failures.

The proposed next boundary preserves declaration references through lowering,
substitution and winner selection; provides load inventory and runtime diagnostic
callbacks; and distinguishes invalid CSS, invalid at computed value, valid but
unimplemented, unknown, approximation and resource failure. It requires no new
LPCS flags or semantic transport changes. A consumer registry identifies actual
implementation paths, while independent evidence remains separate. A property
name, stored field or emitted class reference is not a rendering support badge.

The complete handoff, source locations, actual tiny and broad LPCS probes,
inventories and diagnostic proposal are retained under
`/home/ubuntu/.cache/lakeport/tasks/css-native-admission-audit/`:
`HANDOFF.md` and `receipt.json` bind the subjects. Four final sanitizer probe
executions exit0; their purpose is to observe the above failures, not assert
conformance. The evaluator and paint sources match the audit snapshot at its
seal; concurrent codec drift is inventoried separately without transferring
these observations to schema3 integration. No production file was edited by
the audit.

2026-11-17 follow-up: [239](239-native-font-shorthand-and-weight-verification.md)
implements ordinary font shorthand through the shared cascade and records bounded
weight, ownership, allocation and real-Tailwind metadata verification. The
original no-slot font observation above remains tied to its historical source.
Font-face/glyph parity and valid unrepresented font forms remain explicit gates.
