# Typed transition cascade and ownership verification

Status: 2026-11-17. Implemented and source-bound shared-C checkpoint for234.
This closes the bounded metadata/resource handoff, not complete CSS or all-platform
rendering fidelity.

The shared cascade now lowers transition shorthand before winner selection and
owns independent dynamic property/duration/delay/timing lists. Variables, layers,
importance and defaulting use the existing cascade. Unused computed-list tails
remain available to children. Views cycle shorter lists and choose the last
matching item without allocating, including a last zero-duration match.
Positive-delay zero-duration data remains available to the frame policy.

Eight atomic bits preserve the five historical Windows categories: opacity,
transform, background, foreground and four border colours. Aggregate aliases
preserve old mappings with approximation diagnostics. Potentially active `all`
warns that native coverage is limited to these values. Unknown names retain their
positions and exact strings as unsupported entries; known siblings still work.

Invalid literals leave earlier valid declarations eligible. Invalid substituted
values take winning unset semantics. Negative delay is valid; negative duration
is invalid even beyond native float range. Unrepresentable valid times and step
counts reject the checked candidate. Unsupported timing/math/discrete behavior
sets component gates; `revert` is valid but currently gated rather than exposing
a lower author value. Valid transition feature queries stay UNKNOWN, including
under NOT, until runtime capability adoption; known invalid queries are FALSE.

Clone/free operations cover every list and name, including all gate bits.
Allocation failure preserves prior output and borrowed parent/sheet graphs.
Diagnostic strings borrow synchronously. Losing unavailable values do not require
winner diagnostics after a later reset.

## Source and evidence

Immutable snapshot:
`/home/ubuntu/.cache/lakeport/tasks/css-transitions/frontend/candidate-v7`.

| Source | SHA-256 |
|---|---|
| `lpcss_native.c` | `1b6c6d09e3bbb0da90b155aba2b0a6aa180a5a472df7cfe3a3522d7fde318c71` |
| `lpcss_native.h` | `dcbf9d7c0456ccd2067b79fc3a2e481f2a1886a69724f615f65b9d0d4a6713a3` |
| `lp_color_gradient_impl.h` | `f067d001e194a02121603fb6c450a7a743a1f161e8d4e697481a3f848368bca7` |

| Executed subject | Result |
|---|---|
| Independent metadata/cascade/defaulting/ownership | 377/377 |
| Numeric representation bounds | 20/20 |
| Actual feature-query guards and negation | 18/18 |
| Partial `all` and unimplemented `revert` diagnostics | 45/45 |
| Ordinary numeric/selector/diagnostic/precision suites | 19/19 |
| Existing compute/sampling/resource/budget/keyword ownership | 1240/219/8/14/9/1642, all pass |
| New transition ownership/fault suite | 2661/2661 |

The transition fault suite visits 2485 checked-cascade allocation positions across
20 families (144 real guard failures), plus 89 public-clone positions across seven
families. It checks source references, borrowed strings, old owned graphs,
cleanup and lifetime independence. Getter batches under fail-first injection make
zero allocation attempts. All suites run without candidate switches under
ASan/UBSan, leak and stack-return checking.

Both GCC and Clang actual C11 object builds pass `-Wall -Wextra -Werror`.
The Android-reported indentation warning in the CSS-wide copy loop is fixed with
braces/separate break, without warning suppression. Host Clang is not an Android
NDK/app execution pass.

Independent sealed receipt:
`/home/ubuntu/.cache/lakeport/tasks/css-transitions/independent/candidate-v7-final/receipt.json`,
SHA-256 `fcee6775561ef158f9bdac9816003dab06ac9a57d9247c393877318673139436`.
Earlier failed subjects and the two test-only losing-diagnostic expectation
corrections remain preserved. No value/resource/ownership assertion was relaxed.

Root rehashed all 59 files in that source manifest and checked the live three-file
binding. The durable runner independently passes 377/20/18/45/2661 on a fresh
copied closure, with strict Clang compilation and GCC sanitizer builds.
Root's receipt is
`/home/ubuntu/.cache/lakeport/tasks/css-transitions/root-handoff-receipt.json`,
SHA-256 `dcf5948296b45f37c831f9aceaaf31b9f8cfbbfe4cdf3dfd83a8d09b05cff392`.
Repository runner: Linux `tests/run_css_transition_tests.sh`, taking a source root,
five compiled fixture paths and a new disk-backed output directory.

## Consumption gates

The coordinator's production frame run at
`pre-release-unfreeze/native-frame-ownership/final-visual/run-20261117T095034-117120`
records the same three CSS hashes. Root read its production mode, source manifest
and passing plain/sanitized logs for eight-property final visuals, reversal,
delays, epoch behavior and owning-frame refusal. Root did not rerun that
coordinator-owned test. Host/app adoption retains its own source-bound evidence.

The coordinator reports the shared Windows oracle at 950/1040 assertions and
35/40 reftests: 90 assertion and five reftest failures remain fidelity gates.
Unsupported properties/timing/discrete behavior, full origin rollback, broader
motion and current Android/Apple execution remain open. The shared animation
parser's separate huge-steps limitation was not changed by this transition-only
validator. This C implementation is trusted and tested, not kernel proved.
