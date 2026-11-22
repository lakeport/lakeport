# Native display diagnostic candidate

Status: display grammar admission, explicit diagnostics and ABI-preserving
two-keyword mappings are live. Root integration remains task-only. No all-platform
adoption seal.

The shared native display handler previously left unhandled values at its
existing display without emitting an unresolved event. Actual compiled-CSS to
owning-frame probes confirm zero events for table, inline-table, table-row,
table-cell, table-caption, table-column, table-row-group, ruby, -webkit-box,
-webkit-inline-box, list-item, block flex and garbage.

The candidate reports known unimplemented table/ruby/legacy-box modes as
unsupported lowering, list-item as an approximation (its current block lowering
does not implement marker semantics), and other unhandled values as unresolved.
It does not claim those other values are valid CSS or repair invalid-literal
admission. Implementing multi-keyword display and table layout remains separate
work; diagnosing them is not conformance.

Twenty source-bound cases pass with actual LPCS and checked owning frames under
ASan/UBSan with leak checking. Thirteen values change from zero to one unresolved
event. Strict policy rejects each while preserving the prior frame pointer.
Seven controls—block, inline, flex, grid, none, contents and flow-root—retain zero
events. GCC strict sanitized compilation and Clang strict syntax checks pass.

Candidate source:
`/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/root-layout-v3/source/packages/lakeport-desktop/linux/lpcss_display_candidate.c`.
Receipt: `root-layout-v3/display-receipt.json`, SHA-256
`8d8370a3e49c19409051b30acc9385c935ec34f847655f2712c65936ad5f6b0b`.

The original root/canvas candidate sources and receipts are unchanged. No live
CSS/header, reserved frame/layout, shared CLI or platform glue was replaced.
Broader regression suites, original81 diagnostic closure and target adoption
remain open. This is an explicit-gate fix, not a rendering feature pass.


## Two-keyword display candidate

Task-only lpcss_display_pair_v2.c extends the diagnostic candidate with an
allocation-free parser for block/inline plus flow/flow-root/flex/grid, in either
keyword order, including case-insensitive keywords and CSS whitespace/comments.
These map to existing LpDisplay modes; no new layout algorithm or public ABI.
Grammar reference: https://www.w3.org/TR/css-display-3/#the-display-properties

Nineteen fresh Chrome cases compare589 geometry/font/display fields. All nine
block cases pass; ten inline cases retain44 geometry mismatches. The computed
display modes match, but native inline width/height/line-box placement does not.
These failures are retained in pair-v2-results.json. The candidate emits an
approximation diagnostic for each newly recognized inline pair, so strict frame
policy rejects them and preserves the previous frame pointer. Nineteen actual
owning-frame policy checks pass under ASan/UBSan with stock leak checking. GCC
strict sanitized compilation and Clang strict syntax checks pass.

Receipt root-layout-v3/pair-v2-receipt.json SHA-256:
`d7d3b4462b56571a0352fb59fa74aa092d44e40b715bac9166a4c541da62cf31`.

This is partial syntax support with explicit inline fidelity gates, not nineteen
rendering passes. Capability predicates are not upgraded merely by parser
presence. Invalid-literal admission, unsupported combinations, existing legacy
inline syntax fidelity, broader regression suites and production/all-platform
adoption remain open. No live parser/cascade/layout/host/CLI was replaced.


## Display grammar admission candidate

Task-only lpcss_display_admission.c separates grammar validity from layout
capability. Invalid plain literals are refused during declaration admission,
leaving an earlier valid declaration in the cascade. Invalid values after var()
substitution instead retain winning priority and default at computed-value time.
Known grammar includes outer/inner/list-item combinations independently of
whether native layout implements them. Escaped identifiers, substitution
functions and unfamiliar vendor keywords remain conservative unknown; this is
not a complete CSS tokenizer or a capability-predicate upgrade.

Sixteen fresh Chrome priority cases pass the tested display/cascade assertions.
Eight invalid forms (garbage, duplicate outer/inner keywords, duplicate none,
extra garbage and flex list-item) restore earlier flex; before this change they
became native inline. Invalid var(--d) instead computes inline, matching Chrome;
a missing-variable fallback to grid works. Four valid unimplemented table/ruby/
list-item combinations are retained with winner diagnostics, never mislabeled
invalid-literal. Sixteen diagnostic traces verify admission versus substitution
phase/code. GCC strict ASan/UBSan+leak checks and Clang strict syntax pass.

The19-case/589-comparison geometry rerun retains the same44 inline failures,
with approximation diagnostics; block cases still pass. This is not a clean
geometry suite or a general grammar/fidelity/adoption seal. Receipt:
root-layout-v3/display-admission-receipt.json SHA-256
`ca6b7650b6e85836adc038a3998bd4294f751f2121da53ad23c67b7b1e670ef4`.
No live source, public header, reserved layout/frame or shared CLI was replaced.


## Independent live promotion

Only the grammar admission and diagnostic changes were applied to live
lpcss_native.c, using its unchanged current public header and root model. The
new CSS-owned test and disk-backed runner are css_display_admission_test.c and
run_css_display_admission_test.sh. No frame/layout/host/parser/encoding/header,
shared CLI or root candidate was promoted. Checked cascade/sampler signatures
and DTO/lifetime contracts are unchanged.

Live C SHA-256:
`32359bbcc0302ab4f1a06830bcc356dbe8588aca12a959995729197556c8ab7c`.
Baseline before bytes are retained in css-display-live-v1/before.c. Source-bound
receipt css-display-live-v1/receipt.json SHA-256:
`e6472e27e242f7ac2b89954cc1315d99cd741f1e5f918a8850da0be5b6448c29`.

Seventeen direct declaration-DTO/checked-cascade cases pass with fresh live-ABI
objects under GCC -Werror, ASan/UBSan and stock leak checking. The repository
runner independently repeats17/17 from copied current live source in
css-display-promoted-verification. Clang -Werror syntax passes. The current
expanded-v2 CSS-wide fixture passes258 checks and animation inheritance passes4.
Initial older fixture attempts produced43 and5 failures, retained alongside the
correct current-fixture pass; no expected values were changed to hide failures.

Live unimplemented display values now emit unsupported-lowering diagnostics.
flow-root and list-item still lower to block in the current live layout and now
emit approximation diagnostics. Invalid plain display literals are discarded
before cascade; invalid substitution defaults at computed time. Strict policy
can therefore reject inputs it previously rendered silently. Two-keyword forms
are not enabled by this live delta and remain explicitly unsupported. Full CLI,
platform and app acceptance runs have not been repeated on this source. The
original81, native inline/table/ruby fidelity and broader CSS goal remain open.


## Fresh broad Tailwind live-source audit

Both retained real Tailwind broad-v2 CSS outputs were compiled anew using an
immutable copy of the current shared CLI (SHA-256 ec52eb760feb9b73681c0845856cd0205c9b2f9cd37cbf94b3bf20b6a5e859a2),
without replacing it. Native before/after audits use identical LPCS inputs and
actual pre-promotion/live CSS sources. Both compile to110 rules and two keyframes,
with439 nested and451 optimized retained declarations and69 compiler warnings
per mode. Fresh sanitizer audits have no compute/resource refusals.

Nested isolated-rule diagnostic events rise36→37 and optimized42→43. Exact
source-associated deltas are solely display:-webkit-box unsupported-lowering,
rule23 nested and26 optimized; no old runtime events disappear. This exposes a
previously silent part of Tailwind line-clamp output, not implementation of the
legacy box model. Compiler sidecars and original inputs are retained; the audit
joins runtime events back to source declarations using the existing association
checker, which passes in both modes.

Receipt css-display-broad-v1/receipt.json SHA-256:
`41203bb386d2cedd1c131481b62ec4d73d586fd5ad1d243c1a59f0f4d18feddf`.
It binds current CLI bytes, actual before/after CSS, the source ABI, artifacts and
results. Runtime totals are80 events across both modes; that denominator is not
the historical original81 gate and does not close it. Original selectors/guards
are intentionally replaced by an unconditional synthetic rule, using the live
legacy root environment. Layout, paint and platform adoption are not evaluated.
An undiagnosed declaration is unclassified, never counted as supported. The
original69 compiler warnings per mode and all remaining consumers/fidelity gates
remain explicit incomplete work.


## Live two-keyword mapping, existing layout ABI

Two-keyword parsing now uses the existing live LpDisplay modes, without promoting
the root candidate header or adding a layout algorithm. block/inline combined
with flow/flow-root/flex/grid accepts either keyword order and CSS trivia/case.
The single flow keyword maps to block. Block flow/flex/grid forms are admitted
by the shared capability query. All newly parsed inline pairs and block flow-root
pairs emit approximation diagnostics and keep @supports UNKNOWN: live inline
formatting still has browser geometry failures, and live block flow-root still
lacks the separate formatting context. Strict policy can reject these explicitly.

Live C SHA-256:
`d89d28456f733b6e827140d4bf03c311c261cb68daa3366a01ed6a48f7c9bd4d`.
Public header, checked cascade/sampler signatures, DTOs, transport, layout/frame,
platform glue and shared CLI are unchanged. Focused repository coverage is now37
cases, including capability states; its fresh promoted-source runner passes
ASan/UBSan+stock leak checking. Defaulting258 and animation-inheritance4 pass.
Strict GCC/Clang checks and Android NDK API24 ARM64/x86_64 object builds pass.
These object builds do not establish APK, device or Windows/Apple verification.

Both broad Tailwind isolated-rule audit outputs are byte-identical to the fresh
preceding live audit (37 nested/43 optimized events); no unsupported event was
removed to obtain these passes. Receipt css-display-pairs-live-v1/receipt.json:
`cff3b4b5182e0ab41d825aaf2c1b1ca79cbcf141c18e3453131b1ade9a4bc5f9`.
The earlier statement that two-keyword forms are not enabled describes the prior
live checkpoint. Current source enables their mappings with the gates above.
Full app/CLI/all-target rendering, inline geometry, root/canvas adoption and the
original81 remain incomplete. No commit or shared CLI replacement was made.
