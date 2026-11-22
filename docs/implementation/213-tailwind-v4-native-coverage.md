# Real Tailwind v4 native CSS coverage

2026-11-18 live wrapping update: [250](250-independent-text-wrap-computed-state-candidate.md)
adds independent whitespace collapse, wrap mode/style and trim state to the
shared cascade. Tailwind's wrap/nowrap modes preserve collapse independently;
balancing/pretty and additional paragraph behaviors remain explicit diagnostics.
Current native geometry/CSS-wide/JNI checks and an actual Linux equivalent-CSS
render are recorded there. The original81 strict and all-platform pixel gates
remain incomplete.

2026-11-18 narrow live update: [249](249-white-space-grammar-and-native-mode-mapping.md)
fixes invalid `white-space` literals silently replacing earlier declarations,
maps modern component spellings equivalent to existing modes, and diagnoses
unrepresented combinations. Real Tailwind4.3.5 arbitrary-property selectors pass
focused computed-value checks in both output modes. This does not add independent
`text-wrap` longhand state or close the broad fixture's typography diagnostics.
The task-only tab candidate remains gated as recorded in [246](246-tab-size-computed-and-shaping-candidate.md).

Latest original-rule query checkpoint (2026-11-17): the task-only combined
HTML/BODY/root candidate consumes freshly recompiled real Tailwind nested and
optimized fixture outputs without replacing their selectors or guards. Each
mode executes 416 queries across 32 combinations of theme, interaction, width,
print/screen, reduced motion and fine/coarse/no pointer. The enriched specimen
includes group/peer ancestry, ordered children, an input and generated-content
queries; it is not a new application or a platform rendering test.

Both modes complete with zero checked-cascade refusals and no ASan/UBSan/leak
diagnostics in this dependency-free C harness. Each reaches 98/110 retained
rules; all 12 unexercised rules are listed with source and selector in the
receipt. There are still 69 compiler warnings per mode, plus 20 nested and 22
optimized distinct declaration/source diagnostic identities in exercised
cascades. Masks, filters/backdrop filters, container/field sizing, typography
settings, `ch` and 3D effects remain explicit gaps. No-diagnostic declarations
are unclassified, not certified supported. Multiple utility classes coexist and
compete, so this does not replace isolated-declaration auditing or prove each
utility's winning behavior. Original81 strict closure remains incomplete.

Retained evidence and repeatable harness:
`/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/broad-query-v1/`.
Receipt SHA-256:
`94aec1da887261ee336f2b43784fb36b04d3f3ad8b6802fc6b96e9940d74cd2d`.
This receipt binds the isolated producer, fixture, encoded outputs, C source
snapshot and original-rule query results. Earlier root-contract refusal and
incomplete fixture runs remain retained; their failures were not relabeled.

This work follows decision D13 in 134 and extends the binary contract in 136.
The integration uses the real Tailwind compiler; it does not replace Tailwind with
Lakeport's utility generator. CLI Tailwind invocation remains a separate workstream.

## Parser and binary semantics

CSS nesting is flattened by the CSS parser, including nested conditional rules.
It is not dependent on Tailwind's optimisation option. Unsupported selectors and
conditional rules retain source-position diagnostics rather than being accepted
as native equivalents. A compiler success with warnings is not full CSS support.

Registered properties are stylesheet metadata, not synthetic root declarations.
This distinction preserves `inherits: false`, initial values and cascade priority.
The LPCS registration extension uses header flag bit 0 and the formerly reserved
header count; its table follows the keyframes table. Entries contain name and
syntax string indices, an inheritance byte and an initial-value string index
(`0xffffffff` means absent). No-registration files retain the existing encoding.
All producers must forward registrations and all native readers must understand
the extension before deploying such stylesheets. Old installed clients require
compatibility/capability negotiation under the frontend-first release policy.

Media flag bit 4 represents `(hover: hover)`. Desktop and touch capability
differences must be respected; a pseudo hover state alone is not a media feature.
Other media features without a representation remain explicit gates.

## Repeatable probes

`packages/lakeport-cli/tests/tailwind_v4_audit.py --tailwind PATH` invokes the
selected installed compiler on `tests/fixtures/tailwind-v4`. The fixture disables
automatic source discovery and specifies its source file, so results do not
depend on other projects in the workspace. Both nested and optimised outputs,
binaries, JSON diagnostics and logs stay in disk-backed task storage. `--strict`
fails if either mode emits any native warning. It is intentionally stricter than
ordinary compilation. JSON rule counts do not demonstrate renderer conformance.

`examples/tailwind-parity` contains a real compiled Tailwind stylesheet and an
application specimen. Its README describes the headless PNG loop and interactive
states. Visual parity requires a web reference at the same size, fonts, theme and
pointer state. A successful build or nonempty PNG alone does not pass parity.

## Gates

Full Tailwind v4 utility and variant coverage is not yet established. In
particular, supports-condition evaluation, complex relational
selectors, platform-specific form pseudo-elements, masks, 3D transforms and
native property/value consumption need explicit per-target evidence. Preserve
warnings and failed strict coverage as failures; do not suppress them to claim
conformance. Colour conversion is trusted platform glue and requires numerical
and dynamic-variable tests as well as image comparisons. Model proofs do not
prove foreign colour conversion or rendering fidelity.
Container size queries (`@container`, `@sm:`/`@max-md:`/`@sm/name:`) are lowered
natively as of 2026-11-18; see [257](257-container-size-queries.md) for evidence and
the remaining container gates (cq units, style()/scroll-state(), OR, writing modes).

Execution receipts and exact remaining diagnostics are recorded under
`/home/ubuntu/.cache/lakeport/tasks/css-tailwind-audit`; durable source fixtures and
tests remain in the repository. Cross-target unknowns must remain unknown until
the relevant compiler/test runner has executed.

## Executed checks (2026-11-16)

Both real Tailwind 4.3.5 fixture modes compile to 86 native rules and 2 keyframes,
with 81 inventoried diagnostics each. Strict coverage **fails**. `lakeport test`
passes 26/26, including the new CSS regression. Existing Linux layout tests pass
204/204; runtime WebSocket and wave2 tests pass. Native modern-colour tests pass
49 checks on Linux under sanitizers (including sample/transform integration) and 49 on Windows; Android cascade tests pass
168 checks. Registration checks pass in C under sanitizers and 11 focused JVM
checks. Apple package tests pass 16 checks after individual transforms and the iOS simulator SDK library
compiles on linked macos-vm with Xcode 26.6. These checks do not prove visual parity.

The Linux sample builds and emits a 640×640 headless PNG. Final inspection
confirms visible shadow, ring, palette, gradient, data-attribute styling and
individual translate/rotate styling. Eight runtime checks against the emitted
sample binary pass for gradient stops, shadows, ring alpha, transform values,
dark ancestry, data attributes and hover. Individual 2D transforms compose in
translate/rotate/scale order before transform functions; arbitrary matrix/shear
fidelity and 3D transforms remain gates. The compiled-Lean Wasm web sample also builds (2,464,676 bytes; gzip 375,317).
Web reference image, hover/dark state comparison and complete per-target utility consumption remain
unpassed. Full diagnostics and receipts are in the task directory above.

Desktop registered-property syntax strings are retained but full typed-syntax
validation is incomplete. Desktop hover capability currently defaults to true;
a touchscreen-only desktop requires actual primary-input detection. Mobile
viewport capability is explicit and defaults false. Modern colours currently
produce clipped 8-bit sRGB and quantize mix operands through the existing colour
interface; relative colours, missing-component interpolation and full CSS Color 4
gamut mapping are not claimed. Windows numeric tests and Direct2D compilation
are distinct from Windows registration or rendered UI conformance.

Individual-property animations/transitions are not newly implemented; their
coverage remains an explicit gate in addition to arbitrary affine/shear and 3D
composition. Final Android production sources compile against Android 35 with
warnings treated as errors. Windows final numeric checks include the emitted
sample binary, separately from rendered UI conformance.

## Discrete media and declaration-consumption follow-up (2026-11-16)

The LPCS media vector in §4 of 136 retains screen/print, reduced-motion and
primary/all-device pointer/hover requirements. Conjunctions are evaluated against
explicit environment facts; contradictory requirements remain encoded but never
match. The durable `media-environment.css` fixture emits 17 rules and one
registration, and its actual Lean-produced binary is exercised across native
readers. A screen condition is no longer erased when targeting a print context.
Some binary discrete negations are supported; three-state pointer negation and
compound negations remain diagnostics.

The expanded real Tailwind fixture includes motion-safe and pointer variants.
Both nested and optimised outputs now emit 94 rules, two keyframes and 79
parser/selector diagnostics. This is not a zero-warning gate and the fixture
contains more candidates than the earlier 86-rule receipt. Separate
[declaration-consumption auditing](215-native-css-consumption-audit.md) inventories
retained declarations, including confirmed explicit no-effect consumers. Source
registry/dispatch matches are only candidates, never runtime support receipts.
The strict consumption gate remains failed. Numerical C probes also demonstrate
that `max-width: 65ch`, line-clamp's `-webkit-box`, and `rotateX` are not handled
faithfully; positive controls rule out a wholly ineffective fixture.

Media receipts are under `/home/ubuntu/.cache/lakeport/tasks/css-media-v2`.
Native condition checks pass 154 cases each on Linux (ASan/UBSan) and Windows,
including the emitted binary; Android and Apple verification are recorded
separately. Linux layout still passes 204 checks, and existing runtime tests pass.
OS detector probes are distinct from physical input/hotplug and rendered parity
conformance. Legacy Android animation-scale mapping, GTK preference proxies,
primary-input selection policies and untested live notification delivery remain
explicit limitations in those receipts. The broader CSS goal remains active.

The media follow-up full CLI run passed 26/27 tests, with an MCP HTTP timeout
while shared compile locks were occupied. The isolated MCP integration recheck
then passed; the first failed run is retained, not overwritten. Final CSS checks
pass 12/12. Android passes 289 cascade and 191 focused media checks, Apple passes
19 regression tests plus iOS SDK compilation and AppKit host typechecking.

The running compiled-Lean Wasm app was opened in the shared browser at 640×640 CSS
pixels and DPR 2. Browser light and application-toggled dark captures, computed
styles and the rebuilt Linux headless light/dark PNGs are retained in the media
task directory. Sampled flat page, ring-fill and card colours match in both
states, including the dark card's `(28,25,23)` sRGB output. Browser hover media and
`:hover` both match and change the button from the small to large shadow.
This is **not** visual parity: the browser card is 488 CSS px high and Linux's
render is visibly taller; font/text geometry also differs. Browser and native
captures have different device-pixel ratios; flat samples compare corresponding
CSS coordinates rather than declaring whole-image equality. One-channel gradient
sample differences remain unclassified (sampling or colour interpolation).
Native hover remains numerical cascade evidence rather than a matching PNG.
The static-server HMR endpoint returned 404, separate from successful Wasm and
stylesheet loading. The owned preview tab and server were closed after capture.

An additional C cascade probe on the emitted sample reconstructs the document,
main, section and heading chain. Under ASan/UBSan it reports heading font 24px but
unitless line height 1.5 (36px), versus the browser's computed 32px. The inherited
parent is 16px/24px. This identifies a concrete next fix: Tailwind's unitless
`calc(2 / 1.5)` line-height token must retain number semantics rather than falling
back to inherited line height. The initial probe lacking the document node was
inadequate; the retained probe source includes that node and consumes the real
root custom properties. Its scalar output is not a renderer-equivalence proof.


## Unitless math follow-up (2026-11-16)

Native computed-value parsing now distinguishes `<number>` math from lengths.
The desktop evaluator retains number results of `calc`, `min`, `max` and `clamp`
as line-height multipliers, including inheritance to a different child font size.
Comparison functions reject mixed number/length operands; scalar consumers reject
nonfinite, dimensional and trailing-invalid inputs. Flex grow/shrink, opacity
and scale also consume finite scalar math rather than treating the first token
as a raw floating-point prefix. Number parsing has explicit nesting/size bounds.
This is not complete CSS Values support: typed dimensional division, scalar
integer consumers, percentage math and out-of-range computed-value behavior still
need separate evidence and implementation.

The desktop number suite passes 65 checks under ASan/UBSan; existing Linux layout
passes 204 checks. Rebuilt Linux light/dark PNGs are recorded under
`/home/ubuntu/.cache/lakeport/tasks/css-unitless-math`. The browser reference's
application, stylesheet, HTML, and Wasm hashes still match current inputs. At the
same CSS viewport, the sample card's last white row is now 519 on both browser
and native images, removing the previously observed four-pixel height difference.
This patch-sampling witness does not establish full pixel or interactive parity;
font rendering, gradient interpolation and shadow fidelity remain gates.


Final unitless follow-up receipts additionally record Windows 65 scalar, 49
colour and 154 media checks, with Direct2D/full host compilation. The emitted
sample heading computes 24px font / 32px line-height on Windows, Android and
Apple. Android passes 324 cascade plus 38 focused checks and full production/test
compilation. Apple passes 22 tests, iOS16 SDK compilation and AppKit host
checking. Receipt: `css-unitless-math/receipt.json` under the task root above.
No selector or conditional-rule coverage is claimed from these scalar tests.

## Structural selector and sibling follow-up (2026-11-16)

The flag-4 compound extension in §5 of 136 encodes signed `An+B` structural
predicates and adjacent/general sibling relationships. First/last/only child and
type variants, odd/even, nth from either end and negated atomic structural tests
are represented without flattening negation into a weaker predicate. `:where`
retains zero specificity, and `:is` specificity still comes from the original
selector. Filtered nth-child `of S`, arbitrary negated compound/complex selectors,
checked-state metadata and structural tests on the surrogate native root remain
explicit diagnostics. Signed coefficients outside i32 are diagnosed, not truncated.

Ordinary standalone elements follow Selectors4 singleton sibling semantics.
Inconsistent parent/list membership is distinct from an actual parentless node,
and negation does not turn missing context into a successful match. Counting uses
semantic element order, including hidden and display:contents elements, excluding
raw text and generated pseudo-elements. Generated-pseudo selectors resolve an
explicit originating element for predicates and selector axes while retaining the
owner as the inheritance parent; this repairs child/sibling origin cases without
rewriting inheritance semantics.

The unchanged expanded Tailwind candidate fixture now emits 99 rules and two
keyframes with 74 parser/selector diagnostics in both modes. The new structural
fixture emits 19 rules with registration and print metadata; the separate pseudo
fixture emits three rules. The final Lean CSS suite passes 13 tests, including
signed-boundary round trips and malformed kind/negation/only-coefficient/count/
subject-combinator records. Native checks consume the actual emitted binaries,
not only manually built records. Actual Tailwind space/divide declarations are
also exercised; on tested horizontal LTR paths, the first child computes 16px
right margin and 2px right border, while the last child computes neither. This is
not evidence for RTL/vertical-writing logical property remapping.

Receipts for this stage are under `/home/ubuntu/.cache/lakeport/tasks/css-structural`.
The full strict Tailwind and declaration-consumption gates remain failed, and
full Selectors4, platform visual parity and selector-performance budgets remain
unproven. The finite compiler suggestion census is being expanded separately;
it must not be confused with all valid arbitrary-value or numeric candidates.

Structural-stage verification records Android 425 cascade plus 194 focused,
actual emitted, Tailwind and pseudo-origin checks; Apple 27 tests plus iOS SDK
compilation and AppKit host typechecking. The mobile receipt's 154 source hashes
were independently rechecked against the working tree without differences.
Linux's final layout regression passes 204 tests. An initial native compile
failed during a concurrent semantic-wire include transition; that failure is
retained separately and the new shared dependency is preserved.

The full CLI structural-stage run currently passes 26/29 checks: three Lean/MCP
integration checks fail. A direct sample check confirms 42 errors beginning with
unknown `ViewApi.ElementProps` / `ViewApi.ImageFit` in current StyledView code,
while the repository's newer core sources define them. This is an open
source/compiled-contract integration gate during the concurrent semantic-tree
change; the CSS implementation does not revert that change or claim a green
application build. CSS-only tests pass 13/13. Historical successful sample renders
remain their own pinned receipts, not proof that the current shared application
build passes.

[The default suggestion census](216-tailwind-default-utility-census.md) now covers
all 23,286 finite suggestions in 188 shards and both compiler modes. Every
official-compiler and LPCS process succeeds, but 291 distinct placeholder utilities
have no native rule reference in either mode. Warnings keep strict gates failed.
Candidate/modifier/variant metadata and actual native consumption are separate
coverage scopes. Placeholder support is a concrete next compiler/runtime module,
not a hidden successful result of this census.

A final runtime regression run is not green: WebSocket passes, but
`wave2_features_test` fails `test_native_view_and_svg` at `nv_draws == 1` (actual
zero). That fixture still supplies legacy `lp-native-view`/`lp-svg` attributes
while the shared semantic-tree migration is changing the native element path.
The failing assertion and current source state are retained; no production
fallback or reverted semantic change is introduced to make the fixture pass.
This remains an integration gate alongside the Lean application failures.

Final structural native receipts record Linux/Windows 249 selector checks and 24
actual layout checks per platform, including the emitted pseudo binary and
hidden/contents/reorder behavior. Windows additionally compiles full host and
Direct2D objects and exercises the exact production motion-query adapter body
against the shared matcher. The initial whole-renderer adapter-test link failure
is retained; the extracted-body test is not a full animation runtime pass.
Owned selector/layout/origin/logical-border source hashes match the tested
snapshots. The shared `lakeport-host/native/semantic_props.c` changed concurrently
after one tested closure was staged, so those receipts do not verify the entire
latest evolving checkout. Tested closure hashes and dependency drift remain
explicit rather than silently transferring a result to newer sources.

## Placeholder selector and painter follow-up (2026-11-16)

The flag-8 capability in §6 of 136 represents `::placeholder` with its own pseudo
bit. Placeholder selectors preserve originating-element state, ancestor and
structural requirements; their paint style is separate from entered-text style
and is not a layout/sibling child. The Lean CSS suite passes 14 checks, including
one-hot pseudo validation, missing-capability rejection and composition with all
other LPCS extensions. Both broad Tailwind outputs now emit 101 rules and two
keyframes with 72 parser/selector diagnostics.

The full finite suggestion census was rerun with a new binary-bound subject,
retaining the earlier receipt. All 23,286 suggestions in both modes now have a
native rule reference (46,572 candidate-mode references). This closes the earlier
291-placeholder missing-reference gap; it does **not** establish declaration or
pixel support. All strict shard gates remain incomplete because diagnostics
persist. [217](217-placeholder-utility-verification.md) records the exact subject,
exclusions and independent browser evidence.

The browser fixture captures 291 placeholder utility colours on both input and
textarea in each compiler mode, giving 582 rows per mode. Computed pseudo colour
and opacity are converted through one sRGB/unorm8 Canvas pixel; this does not
sample glyphs. Chrome 156, DPR 2 and gamut metadata are retained. Nested and
optimised references agree. Explicit inherit/currentColor controls use owner
colour #123456; transparent remains zero alpha. Native numeric and actual paint
verification are distinct follow-up gates.

Browser edge fixtures distinguish absent author colour (Chrome UA grey) from
invalid-at-computed-value-time variable declarations (inherited owner colour).
An existing wrong-type variable does not use a var fallback, and an invalid
variable winner does not restore an earlier blue declaration. Parse-time invalid
literal colours do discard that declaration in the browser. Native literal
parse-time validation remains a separately inventoried gate rather than being
conflated with variable substitution. W3C CSS Variables 1 is the semantic
reference; the source fixtures and captured values are preserved in 217.

The current direct application check still fails, now with 74 StyledView Lean
errors beginning with unknown ViewApi.ElementProps in the evolving shared
semantic-tree source/compiled-contract path. This failure remains separate from
isolated LPCS and native painter verification; historical successful app renders
are not re-labelled as current whole-application passes.

The 291-colour independent reference is now also exercised by native dataflow
probes. Android and shared C results match all 582 optimized input/textarea rows
within a fixed per-channel tolerance of one, without changing expected values.
The C probe reports 566 exact matches and 16 one-channel differences. These
numeric results use actual emitted LPCS and an equivalent unlayered owner-colour
control, not direct mutation of the computed colour. Nested-mode checks and
actual platform painter probes remain distinct execution subjects.

Native painter checks now exercise production consumers: Cairo passes 14 checks,
Direct2D/WIC 24, including actual emitted Tailwind placeholder-red-500 glyphs.
Both shared-C census modes pass 582 rows each at the fixed tolerance. Independent
Android and UIKit static fixture apps run through the production hint-paint
helpers on device-tool-managed emulator/simulator sessions. Their glyph checks
observe authored hint colours, entered owner-coloured text, and no hint-coloured
glyphs over entered values; UIKit also checks the multiline overlay. These are
native prototype painter receipts, not execution of the currently failing Lean
application or full cross-platform raster parity.

The current Windows complete host compile is a failed gate because it still
includes retired `lp2.h` during the separate per-instance runtime migration.
Direct2D/DirectWrite painter translation units compile. Linux full host translation
unit and layout regressions pass with the new `lakeport.h`; this is not a linked
Lean runtime/application pass. Apple pinned snapshot verification must also remain
distinct from current clean integration: the live checkout has retired shim/header
files still referenced by its older Apple bridge. Those dependencies are not
restored merely to produce a green result.

Remaining painter limits include placeholder background/box effects and any
unconsumed first-line properties; native UA default hint colours need not equal
Chrome's default grey. Desktop literal-invalid parse-time colour filtering still
needs work even though variable-invalid winning colour now inherits correctly.
Allocation failure reports a native diagnostic but is not a memory-safety proof.
Static-print placeholder placement, physical event conformance, full glyph
raster equality and the current shared semantic/runtime integration remain open.

The Mac-specific offscreen probe also executes the production LakeportMacView,
StyledDocument and layout paths with a manual native fixture mirror. The CoreText
branch observes 1,172 authored hint pixels and the live CATextLayer branch 141;
both suppress hint-coloured pixels over entered values while retaining owner text
and an actual Tailwind palette glyph. This is separate from UIKit verification,
and does not dispatch a Lean root or establish current clean Apple bridge/runtime
integration. Screenshots, fixture source and compiled-artifact hashes are retained
under `css-placeholder/mobile/mac-probe`.

The final pinned Android receipt passes 425 existing cascade checks, 53 named
placeholder checks, and 637 control/reference checks in each compiler mode,
including all 582 browser palette rows per mode. The pinned Apple package passes
32 tests covering 1,164 palette rows, plus iOS simulator SDK compilation and
AppKit renderer typechecking. Android native prototype production class hashes
match the frozen tested production sources. An unrelated JNI test changed
after the frozen compilation; this drift and the Apple bridge dependency gap
remain recorded rather than transferring these passes to the current whole
checkout. The aggregate receipt is
`/home/ubuntu/.cache/lakeport/tasks/css-placeholder/receipt.json`; its linked
receipts preserve source closures, artifacts, failures and unknown gates.

## Desktop specified-colour follow-up (2026-11-16)

Shared Linux/Windows cascade now rejects invalid non-functional, unescaped
`color` literals before priority selection. An invalid named token, dimension or
hex value therefore cannot mask an earlier valid declaration, even with higher
specificity or `!important`. A winning variable-bearing declaration still becomes
unset when substitution fails or produces the wrong type; it does not recover an
earlier declaration. This applies to ordinary element colour and the independent
placeholder style. It follows the distinction between specified-value validity
and [invalid variables](https://www.w3.org/TR/css-variables-1/#invalid-variables).

This is bounded validation, not a complete CSS colour grammar. Functional forms,
escapes and unevaluated system-colour keywords are retained for their separate
evaluation/validation gates. Existing native system-colour approximations and
nonstandard colour aliases are not promoted to CSS conformance. Other colour
properties and invalid functional literals still need the same specified-value
work; [CSS Color 4](https://www.w3.org/TR/css-color-4/#typedef-color) remains the
grammar reference.

The fresh Linux checks pass 47 colour/cascade checks, 135 placeholder checks under
ASan/UBSan and 14 actual Cairo glyph checks. Windows passes 135 cascade checks,
24 actual Direct2D glyph checks and both 582-row emitted-LPCS browser colour
comparisons (566 exact, 16 within one channel unit, zero outside tolerance).
The shared C engine equals the source copied to the tested Windows snapshot.
The complete Windows host still fails on its retired `lp2.h` include; painter
translation units compile. These receipts do not establish current full-app
integration or whole-image parity. Follow-up evidence is stored separately in
`/home/ubuntu/.cache/lakeport/tasks/css-color-validation/`, preserving the earlier
placeholder receipt unchanged.

## Supports guards and Lab/LCH mixing follow-up (2026-11-16)

[218](218-native-supports-conditions.md) records the flag16 condition program and
its executed scope; [136 §7](136-lpcss-v1-and-styled-wire-contract.md) fixes the
wire layout. CSS Conditional Rules boolean grouping is retained on native rules
rather than skipped as an at-rule. True/false/unknown capability results remain
distinct: negating an unresolved native query cannot enable its rule.

Real Tailwind 4.3.5 now emits 108 retained rules, two keyframes and seven guarded
rules in either compiler mode, with 69 explicit parser/selector diagnostics.
The seven guards evaluate as three true, three false and one unresolved native
Lab-gradient query on every tested native engine. Actual Tailwind preflight hint
alpha and the teal ring enhancement now reach native consumers. Conditional
metadata and opaque query functions remain inventoried gates; native declaration
support and full pixel equality do not follow from guard retention.

Lean CSS tests pass 16/16; desktop reader/cascade checks pass 364 per target,
Cairo's 19 and Direct2D's 33 glyph checks pass. Android passes 353 supports checks
and 428 cascade checks with API24/D8 verification. The fresh Apple pure CSS/layout
closure passes 40 tests and iOS SDK compilation. Exact tested closures, concurrent
header drift, native paint versus computed-value scope, and the retained Windows
complete-host failure are recorded in 218 and the linked source-bound receipts.
Twelve independent Lab/LCH mix cases match Chrome 156 at a fixed one-unit channel
tolerance; endpoint quantization, clipping and wider colour semantics remain
explicit limitations.

The complete finite default suggestion census again has 46,572 candidate-mode
native references and zero missing entries across 376 successful modes. All strict
gates remain incomplete from diagnostics. An initial repository-discovery failure
is retained separately; the corrected runner binds explicit LAKEPORT_REPO into
its subject identity. No rendering claim follows from this census.

The full current CLI suite reports 29/32, with three integration failures. Both
workspace-board and the Tailwind parity application now fail at two retired
`data-hotkey` semantic properties in LakeportRouter/UI.lp before reaching Lean
checking. The earlier 74 StyledView errors are therefore downstream unknowns for
this run. No tunnel is restored, no migration is reverted and no full application
or web/native parity pass is claimed.

## Selector/media compiler finite census refresh (2026-11-17)

The immutable selector/media producer
`5363f7d42f6781e0dcde8dd87823b3e7768ecc1917ee63b9d2188b90064e6bbe`
was checked against the unchanged Tailwind 4.3.5 finite suggestion plan
`7a600513f0c10e6158d0ac0de5330d448190e5f0a763bd793d065b9534ff5855`.
Run subject `b221ba0bed737c47f95ac3f7e7c709e1e7cc6cde85d53b71015837f9c92e4500`
is preserved at
`/home/ubuntu/.cache/lakeport/tasks/css-selectors/census-v2/runs/b221ba0bed737c47f95ac3f7e7c709e1e7cc6cde85d53b71015837f9c92e4500/report.json`.

All 188 shards in both nested and optimized modes compiled: 23,286 unique
suggestions produced 46,572 candidate-mode native rule class references, with
zero missing references or official-compiler non-emissions. The five census tool
tests pass. All 378 receipts (including two baselines), fixture/output hashes and
756 process exits were checked; producer, tooling, fixture and installed dependency
hashes remained stable. The largest CSS output was 139,580 bytes.

Strict execution returns **1**, preserving incomplete coverage: both empty-source
baselines have 64 diagnostics, and `paint-034` additionally diagnoses
`@media (forced-colors: active)` in both modes. Every shard remains
`incomplete_parser_coverage`; retained references do not prove declaration
consumption, condition truth or native rendering. Modifier metadata combinations,
variant combinations and infinite arbitrary/numeric candidates remain outside this
finite base-suggestion universe. Detailed commands, logs and verification are in
`/home/ubuntu/.cache/lakeport/tasks/css-selectors/census-v2-run/`.

## Canonical standard attributes, live 2026-11-18

The shared native layout query now supplies a read-only standard-attribute
projection from committed complete props. It models class, typed control type
and disabled/placeholder state, ARIA label/disabled/invalid, drag state and
subscription-derived role/tabindex. Ordinary IDs are known absent; SVG IDs use
their exact canonical spans. Unmapped and plugin-controlled attributes remain
UNKNOWN. No Core decoder, public DTO, LPCSS format or CLI changes are involved.

The repository regression is
`linux/tests/run_css_canonical_attributes_tests.sh <fresh-task-directory>`.
It passes 1,641 assertions against 224 fresh Chrome156 attribute values from
the actual web renderer, including actual parsed selectors/owning frames and
embedded-NUL refusal preserving the prior frame. The combined root candidate
also passes 964 checks on those vectors. Current owning-frame lifetime/motion/
FLIP tests and GCC/Clang/NDK API24 two-ABI compilation pass. These pure-C runs
use stock ASan/UBSan leak checking, not platform text or renderer substitutes.

The live legacy document root still lacks its own authoritative standard
attributes: the regression retains 224 explicit unknown-selector warnings there.
Distinct HTML/BODY/mount construction remains a separate staged migration.
Windows executable, Android JNI/device and Apple verification for this narrow
change remain unrun; this is not full standard-attribute, Tailwind or native
rendering conformance. The original 81 diagnostics remain open.

Receipt `css-canonical-attributes-v1/receipt.json`, SHA-256
`312b910a629916d88870bb2dd2156da6ea388b6cd73f78fa29e16a261a82a449`.

After this narrow promotion, a fresh copied CLI 9329c043 run passes
`lakeport test`: 40/40, zero failures, including the default private SSG fixture
without `LAKEPORT_SSG_REAL_DIST`. All eight captured critical source/driver hashes
remain unchanged before/after. The run uses the existing disk-task write guard
and original compile locks; it does not replace the shared CLI. Evidence is
`css-registration-grammar/full-suite-v4/receipt.json`. This is a new suite receipt,
not a reassignment of earlier failed or explicit-fixture runs, and it does not
establish all-platform CSS/pixel conformance.

### Android raw gradient bitmap upload, 2026-11-18 — promoted

The live Android gradient upload path now validates actual ARGB_8888 storage
instead of assuming a fixed RGBA byte layout. `NativeRasterBitmap` probes known
opaque and translucent pixels, verifies premultiplication, and supplies byte
positions to the pure `NativeRasterPixels` packer. Unknown layouts refuse
explicitly. C gradient interpolation and premultiplied pixel words are unchanged;
the adapter neither converts colors nor premultiplies them again. The existing
background drawable uses this adapter. No root encoding, C/header, renderer,
Activity, session, HMR or CLI change was included in this promotion.

This is consistent with the [Bitmap raw-buffer contract](https://developer.android.com/reference/android/graphics/Bitmap#copyPixelsFromBuffer(java.nio.Buffer)):
raw copies preserve stored pixel representation, whereas color-array APIs perform
format conversion. The native Skia host exposed a channel-order mismatch; this
does not establish that physical Android devices used the same storage order.
The runtime probe handles the actual backend rather than selecting a test-only
format or changing C colors.

A new registered `RasterUploadTest` reads opaque and translucent C gradients
through the actual current production JNI/frame interfaces, then verifies
native Skia bitmap readback and the existing background drawable. An independent
fresh build of the original uploader fails its channel-order assertion; a
separate fresh build of the promoted uploader passes. Bytecode confirms the
respective upload methods. An earlier attempted baseline reused Maven classes;
its misleading green result is retained and is not counted as old-code evidence.

The registered widget runner now includes these two gradient fixtures and copies
the C model fixture required by its own build script. Its missing-fixture failure
is retained; a fresh registered run passes both the existing input-widget test
and the new upload regression (2/2). Production Java compilation, D8 and API24
audit pass. The model transport and synthetic pixel-test metrics are explicit;
there is no actual Lean app, APK, device, graphics sanitizer or leak-detection
claim. The existing widget test uses actual Android font metrics but does not
prove browser font parity.

Receipt `css-android-raster-upload-v1/receipt.json`, SHA-256
`4c82995ccba482e9527e6afb0c1e34d54a628083f7b808b98ce7dbc4c9d3e5ee`,
binds the five promoted files, fresh-build old/new bytecode, source inventories,
registered runner and results. Root/canvas/overflow candidates remain staged;
the original 81 diagnostics and broad Tailwind application parity remain open.


### Independent Android scroll-wrapper repair (2026-11-18)

The live renderer could detach its content box after inserting it into a new
scroll wrapper, leaving the horizontal wrapper empty. The promoted narrow fix
detaches the previous outer view before constructing wrappers and constrains
the horizontal viewport to its vertical parent's width. It preserves content
widget identity when overflow changes and retains the existing frame/session
source guard and scroll restoration path.

A fresh current-production C/JNI/native-Skia regression fails on the previous
code with zero wrapper children, then passes attachment, viewport sizing,
scroll restoration and overflow-toggle identity assertions with the fix.
The fresh registered widget suite passes 3/3; production Java with warnings as
errors, D8 and API24 audit pass. The canonical model transport is synthetic;
this is no actual Lean app, APK, device, sanitizer or leak-detection receipt.
No root/canvas ABI, C/header, Activity, session, HMR or CLI change is included.

Receipt `css-android-scroll-wrapper-v1/receipt.json`, SHA-256
`1f4984b9852b27faf0bd9c630fee885f43692c5b8821fb25405827e2c93a9aa2`,
binds the four promoted files and retained old-code failure. Live renderer hash
is `f56a543f2ff4926bf8d0191fa6b56a7c1e7c7a060a321f918aa5f978bb7d2a9b`.
The full root/overflow renderer candidate remains staged; its 14/60 image
failures and the original81/broad Tailwind parity gates remain open.


The later task-only Windows root painter checkpoint in [244](244-html-body-identity-and-root-unit-candidate.md)
passes140 full browser-image comparisons across1x/2x in actual Direct2D,
plain and MSVC AddressSanitizer; prior painter fails53/70 at1x. Canvas refusal
preserves pixels and strict Clang compilation passes. Receipt
`css-windows-root-paint-v1/receipt.json` SHA-256 `71d2c448ddce24009ff0e3b50d74cec7939174f2ee2a053eb301c86a7fd5db50`
is a bounded synthetic geometry/painter result. Host wiring, physical input,
text/native-view/app parity and production adoption remain open; no live
Windows/C/header/CLI changes were promoted.
