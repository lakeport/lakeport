# Native C11 engine extraction: ownership and signatures

## 2026-11-18 root-construction ownership release

The frame/layout coordinator has released `layout_native.c/h`,
`native_style_engine.c/h` and root-construction integration to the CSS lane.
This supersedes the earlier reservation below. Preserve the checked owning-frame
lifetimes, canonical Core mirror, measurement callbacks, motion and failure
atomicity. HMR host routing and platform session/lifecycle work retain their
separate owners; this release does not authorize replacing those sources with
historical snapshots.

The combined task-only `css-root-integration-v2` candidate constructs distinct
viewport, HTML, BODY and mount contexts through the existing checked cascade.
It is not a live adoption seal. See implementation244 for its source-bound
geometry/resource evidence and remaining painter/platform gates.

The subsequent task-only canvas candidate exposes
`LpNativeStatus lp_native_frame_canvas(const LpNativeFrame *, LpNativeCanvasView *)`.
Its source/positioning pointers borrow a held frame; it performs no allocation,
retain or mutation. Invalid input or incomplete roots preserve the destination.
The view carries the sampled background color and source-paint suppression.
This is a tested integration candidate, not a live API adoption instruction;
platform painters must compile and verify against its matching root/frame source.

## 2026-11-17 ownership refinement and animation seam

This refinement supersedes the facade ownership assignment below. The coordinator
owns `lakeport-host/native/native_style_engine.c/h`, including frame cloning,
publication, reference lifetimes and integration. Its narrowed layout delegate
owns checked layout construction/allocation propagation in `layout_native.c/h`
and the extracted measurement path. The CSS owner retains the cascade and
animation implementation and checked resource propagation. No layout or facade
algorithm changes belong to the CSS work.

Core now exports `lp_props_require_c_strings` from common `semantic_props.c`
through `lp2_wire_native.h`. Frame preflight uses that same check on committed
canonical props, plus checks of current physical label/value/error spans; it must
not duplicate Core's schema traversal. Opaque business values remain span-aware.

The checked animation seam is:

```c
LpCssComputeStatus lpcss_animation_sample_checked(
  const LpCssStylesheet *, const LpComputedStyle *, LpViewport,
  float box_w, float box_h, double elapsed_ms,
  LpAnimSample *inout, bool *resolved,
  const LpCssDiagnosticOptions *);
```

Invalid input, resource failure or an incomplete audit preserves both outputs.
Missing stylesheet/name/keyframes returns OK with `resolved=false` and leaves the
sample unchanged. `resolved` means keyframes/timing resolved, independently of
`sample.applies`; finite negative elapsed time is valid. Each call owns its
evaluation context. The frame builder derives animation start times by exact
node identity and animation name from a prior frame of the same engine, samples
into its candidate and publishes atomically. The host's truncated animation-name
registry is removed when that consumer migrates.

Checked CSS and checked layout are separate gates. A CSS resource audit does not
establish frame lifetime, layout allocation, paint, platform-adapter or CSS
conformance passes. Test-only CSS substitutions in layout fault tests do not
establish production CSS readiness. Source-bound receipts must identify which
checked implementation was actually executed.

Status: 2026-11-17. Execution handoff following the accepted ownership agreement228.
This authorizes implementation now; it is not a declaration that extraction or
the checked frame API already passes. Core/schema3 integration receipts reported
by the coordinator remain distinct from these engine gates.

## Ownership effective now

The coordinator's extraction delegate owns `linux/layout_native.c/h`, extraction
of its measurement code, new portable text/facade files, and related layout tests.
Suggested production files are `lakeport-host/native/native_style_engine.c/h`,
portable text-measurement declarations, and Linux-only `text_pango_native.c/h`.
The delegate may change Linux renderer includes and Pango configuration callsites
as required by that extraction, preserving their behavior. Coordinate substantive
paint changes with the CSS owner rather than changing paint algorithms here.

The CSS owner retains `linux/lpcss_native.c/h`, selectors/cascade/values/motion
primitives, private colour/gradient/shadow/token helpers and diagnostic tests.
The CSS owner also owns the checked CSS evaluation entrypoint and its allocation
failure propagation. The delegate must not duplicate or rewrite these algorithms.
The live Windows integration delegate retains host/runtime/plugin/build glue.
Extraction prepares its shared-core interface; it does not concurrently edit that
live glue or install another Windows cascade/layout implementation.

The existing C functions are the actual engine to extract. Browser CSS remains
web's route. There is no wrapper selecting among five native engines, no Java or
Swift fallback, and no justification to freeze duplicate algorithms. Old entry
wrappers are temporary migration aids and are removed after their callers move;
pre-1.0 compatibility is not a reason to retain them as public API.

## Concrete signature blueprint

`/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/style-core-design/native_engine_contract.h`
contains the C11/C++ declaration blueprint. It includes only the existing portable
CSS/Core headers; no Pango, Cairo, JNI, UIKit or DirectWrite types. It declares:

- `lp_native_engine_create(callbacks, &engine, &error)` and retain/release;
- `lp_native_stylesheet_parse(bytes, length, &sheet, &error)` and retain/release;
- `lp_native_frame_build(engine, request, &frame, &report, &error)` and retain/release;
- const frame root/find/hit-test/mirror/generation/scroll views;
- checked font-metric and paragraph-measurement callbacks over exact UTF-8 spans.

The delegate should tag/move the existing `LpInteractionState`, `LpScrollState`
and measurement/layout structures into portable headers rather than introduce a
second DTO schema. `LpLayoutNode` already has a struct tag. Keep the actual
flex/grid/block/inline/positioning and hit-test code and data relationships.

The request supplies the canonical mirror, owning stylesheet handle, viewport,
interaction and scroll snapshots, sample time, a diagnostic sink and an explicit
CSS unresolved-value policy. A READY result means construction completed under
that policy, not complete CSS conformance. Resource, preflight and measurement
failures always reject the candidate; policy cannot downgrade those to success.

## Ownership and transaction contract

Inputs borrow only for the synchronous build call. The caller keeps the source
mirror stable until cloning completes. Each candidate owns an actual
`lp_mirror_clone` of the complete canonical mirror, including Core's derived
read-only projection. It retains its immutable stylesheet handle and engine.
Thus later source-mirror commit/free cannot invalidate frame query, placeholder,
paint or motion pointers. No second semantic decoder or mutable style patch cache
is introduced. A future pinned-Core-snapshot optimization may replace the clone
only with the same tested lifetime contract.

The stylesheet handle owns the result of the existing `lpcss_parse`; its arrays
and strings are immutable while retained. Frame build first acquires the needed
references and prepares its private document arena. It must never clear or mutate
the installed document. On any failure it frees the candidate and leaves the
previous `*inout` frame, its semantic snapshot and derived output unchanged.
On success it publishes the candidate and then releases the prior owned frame.
Outputs must initially be NULL or API-owned. No host frees engine allocations.

All returned node/mirror/style/string/scroll pointers borrow from a retained
frame. Painters and hit-test users hold a frame reference for their whole use.
Frames expose read-only views. Scrolling, interaction and time changes produce
a new candidate; the existing setters may mutate a candidate before publication,
never an installed frame. Temporal animation state derives from the prior frame
of the same engine and is committed with the new frame, not stored in a host
singleton. Cache counters may change during failed work; semantic/timing state
must not advance on failed publication.

An engine retains its callback context. Frames pin the engine so releasing the
caller's engine handle cannot destroy text/font resources needed by a frame.
Retain/release must be safe for the documented reader handoff; measurement/build
calls remain serialized on the host's owning thread. Immutable frames may be read
with lifetime pinned, subject to platform painter thread rules. A host context
whose destruction is thread-bound must marshal its release callback. No broader
parallel-build/reentrancy guarantee is claimed without tests.

## Measurement extraction

Only font/shaping/paragraph facts cross the callbacks. The provider never receives
a mirror, stylesheet, selector or box-layout tree and never runs cascade or box
layout. It translates the requested typography/constraints to its text library.
Font metrics report actual resolved ascent/descent. Paragraph measurement returns
logical width/height, line count and last-line width in CSS pixels. Common C
retains CSS line-height/half-leading, rounding/clamping, min-content segmentation
and cache policy, using the current formulas; extracting them is not a license
to alter the algorithms or fit reference images.

Common C applies `font_scale` once and supplies effective font CSS pixels plus
resolved line height/half-leading. Density is applied exactly once by each
adapter when converting platform units; returned dimensions remain CSS pixels.
Positive infinity means unbounded width, and zero max-lines means no explicit
limit. Callback output is validated: finite dimensions/metrics, valid line count
and a typed failure for unavailable facts. No guessed/silent fallback metrics.
The Linux Pango implementation is moved first with equivalent inputs and fonts.
Its rendering configuration becomes Linux-only. Font environment identity and
actual resolved font evidence belong to the provider; changing fonts cannot
silently change metrics used to paint a retained old frame.

Every text request is a pointer/length span. Before any existing C-string consumer
or cache, preflight checks relevant semantic text, placeholder, label/error,
projection variables/attributes/classes and resource strings. Embedded NUL is
explicitly refused with node/field information until every downstream consumer
preserves length. The canonical mirror itself remains lossless. Do not call
`strlen` first or reject unrelated opaque business payloads as a substitute for
checking the actual consumed fields.

## Required CSS seam and gates

The CSS owner will supply this checked seam in `lpcss_native.h/c`:

```c
typedef enum {
  LP_CSS_COMPUTE_OK,
  LP_CSS_COMPUTE_INVALID_INPUT,
  LP_CSS_COMPUTE_RESOURCE_FAILURE,
  LP_CSS_COMPUTE_RESOURCE_AUDIT_INCOMPLETE
} LpCssComputeStatus;
LpCssComputeStatus lpcss_cascade_compute_checked(
  const LpCssStylesheet *, const LpStyleQueryNode *,
  const LpComputedStyle *parent, LpViewport,
  LpComputedStyle *inout, const LpCssDiagnosticOptions *);
```

Its destination is initialized/API-owned; failure preserves it. Unsupported or
unresolved CSS remains an explicit diagnostic/policy matter, not a guessed syntax
error. Known allocation/limit failures reject. The current void evaluator plus a
post-hoc allocation check is insufficient: its remaining allocation paths must
propagate failure. Until that audit is complete the checked facade must report
CSS_AUDIT_INCOMPLETE, not publish a falsely checked frame or use another engine.
This is an immediate CSS-owner dependency, not deferred interface design.

The extraction delegate owns equivalent checked allocation/measurement propagation
through layout (the current file has60 allocation callsites). Root owns CSS
propagation; Core's existing clone failure is a separate checked input boundary.
Fault-inject every candidate allocation and callback refusal, check prior-frame
identity/content and cleanup, and keep incomplete domains explicit.

Required adoption evidence: portable headers compile without platform SDKs;
Linux before/after geometry/hit/paint/text equivalence on pinned fonts; canonical
snapshot replacement/free with an old retained frame; engine/sheet release while
frames remain; callback failures and every allocation refusal preserve prior
output; two independent engine/font contexts; NUL refusal before narrowing; then
Android and Windows adapters run the actual shared C core and their real app/event
gates. Old wrappers and duplicate algorithms are removed after migration. Apple
remains deferred in the coordinator's current unfreeze scope.

## Owning-frame adapter contract (2026-11-17 current source)

The frame API now constructs the checked document on the production CSS path;
its component lifetime/animation tests pass plain and ASan/UBSan without audit
switches. This does not establish platform adoption or physical fidelity.
`lp_native_frame_document` returns a borrowed immutable document: adapters must
not mutate it or any reachable node. Hold a frame reference across reentrant
paint/event/plugin operations; event captures use that frame's epoch and
generation. A current runtime mirror must not substitute for that frame's
semantic properties while reading its geometry.

A build request carries an explicit `native_mounts` node-ID snapshot. Unknown,
duplicate and non-native IDs refuse construction. Available native content uses
fallback geometry for intrinsic sizing, then excludes fallback descendants from
paint and hit testing inside candidate construction, before publication. The
published `native_mounted` flag is authoritative for that frame. Platform
registration or widget allocation failure must not fabricate mounted content.
Hosts stage registrations/widgets first and retain fallback when unavailable.
Scroll offsets are caller-owned input snapshots, copied into the candidate;
mutating a published document's scroll offsets is prohibited. Animation ticks
construct a new frame against the previous frame's exact clock/name/epoch data.
The old mutable host animation registry is deleted at adoption.

Provider retention now returns `bool`; refusal preserves the prior output and
returns a resource error. This applies both to engine and callback-measurer
creation. Linux exports `lp_measurer_pango_callbacks` with retained Pango context;
the caller can release its reference while frames/engine retain theirs.
There is no compatibility promise attached to the earlier draft signatures.

## Android opaque gradient consumption

An opaque `LpPreciseGradient` must remain in the shared C implementation.
Android must not reconstruct stops and perform another interpolation algorithm
in Java. Its owning frame snapshot retains a frame capability; each projected
gradient is a typed reference to that frame/node/style slot, never a pointer or
CSS string. Raster queries pin the frame and call the existing checked
`lp_gradient_prepare` and `lp_gradient_raster` functions with explicit paint
dimensions, scale and subpixel phase. Output is an owned, exact premultiplied
ARGB8 pixel buffer plus dimensions/stride/scale/origin. Android preserves those premultiplied channel values, adapting only their
packing to the documented raw bitmap format; it must not premultiply or
interpolate again.
Resource/invalid/ref/allocation failures are typed refusals, never missing
gradient or null fallback. Closing a snapshot releases its frame capability;
queries after close refuse. Previously retained snapshots remain renderable
after their source frame/engine/mirror is released. This replaces the projector's
initial unsupported-gradient gate without exposing private CSS layouts or
introducing a Java gradient engine.

## Final visual values and explicit motion policy

The owning frame supplies `LpLayoutNode.visual` (`LpNativeVisual`): final opacity,
background/foreground/four border colors and resolved 2D transform parts, with
the atomic property mask from234. Existing `anim` remains the actual CSS keyframe
sample for diagnostics; painters/hit testing consume the final visual rather
than starting another animation or transition engine. Base computed styles stay
unchanged, allowing exact comparison with the previous committed target.

`LpNativeFrameRequest.motion_policy` is LIVE (zero/default) or AT_REST. Live
construction owns clocks and samples at the explicit time. At-rest construction
uses computed fill values and starts no transition or live clock. Native headless
rendering without an explicit animation time selects AT_REST; explicit sampling
and interactive rendering select LIVE. This restores the previous default
headless disposition through an explicit engine input instead of a hidden
platform painter switch. Transition lists resolve through234; frame state is
per atomic property, supports interruption/reversal, and failed construction
never advances the previous clocks. Transform interpolation here preserves the
existing represented 2D TRS scope; full arbitrary CSS transform-list/matrix
interpolation and higher precision transition color conformance remain explicit
gates rather than inferred passes.

## Typed FLIP in the owning frame

FLIP is part of final frame construction, after CSS motion. It reads canonical
`FlipProps` directly from the checked semantic DTO, indexes exact identity spans
with a checked frame-owned hash table, and contributes translation to `visual`.
Adapters consume the resulting transform; they neither capture bounding boxes
nor run a second FLIP clock. A new semantic generation whose keyed layout origin
moves starts from the previously sampled position. Unrelated commits and ticks
keep an active clock; a matching identity can move to a newly mounted node ID.
Epoch/engine changes and AT_REST start no inherited motion. The index and every
borrowed identity are owned by the candidate's canonical snapshot.

Duplicate active identities refuse instead of overwriting a map entry. Durations
outside the exact integer range of the frame's double clock (0..2^53-1 ms)
refuse explicitly; this is a representation gate, never truncation or saturation.
Allocation/metadata failures preserve the prior frame and its clocks. The current
FLIP projection preserves the existing native translation scope; full transformed
ancestor-coordinate interpolation remains an open conformance gate. Native
providers/painters still require platform evidence independently of these C
component checks.

Source-bound production plain and ASan/UBSan component evidence is under
`pre-release-unfreeze/native-frame-ownership/flip-clock-final`. It covers long
identities, remounts, interrupted positions, unchanged-layout commits, duplicate
identity/clock-range/allocation refusals, epoch/at-rest and matching hit geometry.
These results do not mark Android live-renderer adoption or physical input passed.

## Remaining text-provider root redesign

The Linux provider still registers bundled fonts into process-current Fontconfig
and resets Pango's default map. That violates independent instance/font ownership.
Its 128-byte family tokens and 512-byte family lists silently shorten valid CSS.
Windows has analogous fixed family/name buffers; these are separate remaining
adapter gates, not a reason to freeze the existing provider interfaces.

The replacement Linux provider is created with a complete explicit font-directory
configuration, before an engine or frame retains it. It owns a private Fontconfig
configuration and Pango font map/context used by both measurement and painting.
Optional absent bundle directories are distinguished from requested invalid files
or resource failures. No global map/config mutation or post-publication font
registration is permitted. Dynamic exact family lists replace fixed buffers;
allocation and platform integer-range failures return typed errors. Configuration
and paint entrypoints return checked status, and callers stop presentation on
failure. Teardown releases only the provider's own resources; global `FcFini` or
default-map resets cannot substitute for lifetime ownership. All callers and
provider/frame tests migrate with the interface. The existing leak failure remains
recorded until a new source-bound run establishes a different result.

## Used paint facts for the Android adapter

The authoritative node gains candidate-owned `LpNativePaintFacts paint_facts`:
main and optional placeholder `LpNativeTypography` (effective font CSS pixels,
resolved line-height, actual provider ascent/descent and half-leading), four
resolved/clamped corner radii, used transform origins, box height and sticky
translation. Common text code owns the typography computation used in its actual
measurement request; the frame reuses that checked implementation. A provider or
resource failure while preparing these facts rejects the candidate. They are
computed before publication, never by invoking text callbacks from reader queries.

Resolved radii initially preserve the current shared circular-four-corner scope;
full elliptical CSS conformance is not inferred. Missing/unsupported style fields
(such as unimplemented indentation) do not become fabricated used values.
Android's generated projection and immutable document copy these facts. Its
painter applies them directly, with no Java length resolver, half-leading formula
or sticky/animation/layout state machine. Public frame structs and all consumers
are recompiled together; no old header/object ABI is preserved.


### Android raw bitmap channel correction

The earlier gradient handoff incorrectly prescribed direct BGRA-byte upload.
C raster words remain premultiplied `0xAARRGGBB`. Android documents raw
`ARGB_8888` uploads as ABGR-packed words, which are RGBA bytes on the supported
little-endian ABIs. `NativeRasterPixels.rgba` performs this channel projection,
honors source stride, and preserves channel/alpha values without interpolation
or premultiplication. Use `Bitmap.copyPixelsFromBuffer` on that buffer;
`Bitmap.createBitmap(int[] colors)` would reinterpret its inputs as straight
colors. [Android bitmap packing](https://developer.android.com/reference/android/graphics/Bitmap.Config#ARGB_8888)
and [buffer upload semantics](https://developer.android.com/reference/android/graphics/Bitmap#copyPixelsFromBuffer(java.nio.Buffer))
are the source of this correction. The byte-level JVM test is a format check,
not a physical Canvas or device pixel pass. Original gradient receipts retain
their tested C-word identity scope and are not rewritten.


Android production adoption checkpoint (2026-11-17): Activity/HMR now deliver raw
LPCS bytes to the owning C frame, and the production renderer consumes its
immutable document and used paint facts. The old Java cascade/layout/motion
implementations live only in test/oracle, with original/new hashes in that
folder's relocation manifest. The actual Chat JNI/C-frame projection test passes
1518-node boot and 398-node post-click state, including 120 SVG roots; its
synthetic shaping provider does not establish physical font/Canvas/IME fidelity.
The actual frame reports 127 unresolved CSS diagnostics, not a CSS pass. Android
physical UI remains stopped after the earlier snapshot helper failures.

The fresh APK build exposed a stale packager class allowlist that excluded all
NativeStyleFrame JNI methods. The packager is being changed to derive expected
JNI exports from javac-generated headers before native linking, preserving exact
ELF export checks. Build inputs are copied into the disk-backed packaging task
before Java/C compilation, and receipts hash those consumed bytes instead of
re-reading a concurrently edited checkout. This is a verification snapshot, not
an interface freeze. The initial APK failure is retained; a new successful APK is
not inferred from component Java/JNI tests.


Android adoption verification update (2026-11-17): compiler-derived JNI exports
and owned Java/common-C/application-C packaging snapshots are implemented. Two
both-ABI checkpoint APKs passed before subsequent widget corrections; a new APK
is building for the corrected sources. Existing checkpoint receipts are retained.
The current host runner passes 2,024 assertions, canonical JNI regressions,
production javac with warnings as errors, D8 and API24 admission. A separate
Robolectric native-graphics test executes actual Android widget classes and the
shared C frame: hidden/restyled inputs retain identity, text and selection with
zero text setters; new hidden/revealed inputs initialize; pointer-none dispatch
is refused. This is JVM component evidence, not physical IME/Canvas/a11y evidence.
NativeDocument maps absent C painted text to empty Android strings, preserving
canonical semantics. Typed empty input placeholders remain separate from labels.

The current actual Chat JNI/frame test passes boot1518 to typed-click398 with120
SVG roots, exact epoch/generation admission, immutable prior frames and C router
metadata projection. Its synthetic font facts establish transport/lifetime only.
With actual Chat LPCS it still reports127 unresolved CSS diagnostics. The earlier
run using the small cascade fixture reported zero diagnostics for that fixture;
it is not a claim of zero diagnostics for Chat. Evidence: task directory
`/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/android-renderer-integration`,
`chat-actual-css-verified.log`; widget snapshot receipt in sibling
`android-widget-native/receipt-current.json`.

The layout post-cascade palette override is removed: transparent document
background no longer rewrites computed foreground/background or inherited text
color. The CSS owner's unchanged139-check document-color regression passes GCC,
Clang and ASan/UBSan/leak detection against the corrected source. Receipt directory
`/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/document-colors-fixed`;
the original failing baseline remains under `css-document-colors/baseline-v1`.
This closes computed document-color preservation, not cross-host pixel parity.
