# HTML/body identity and root-unit candidate

Status: task-only implementation, not promoted or ready for native adoption.
The live CSS/parser/CLI sources and shared executable are unchanged by this work.

### Current-source reader refresh (2026-11-18)

The root-identity foundation has been refreshed against the live independent
wrapping state from [250](250-independent-text-wrap-computed-state-candidate.md).
This refresh remains task-only; it does not change the live producer, reserved
frame/layout construction or shared executable. Its current-C baseline fails
12 of 236 checks; the refreshed reader/matcher passes all 236 under GCC
ASan/UBSan with stock leak detection and strict GCC/Clang source checks.

This narrowly staged reader uses known mask **383** (the current mask127 plus
root identity256). It deliberately continues rejecting ordered-registration
flag128. The historical combined candidates below use511 because they also
implement that separate registration extension. Accepting511 without the actual
flag128 reader/semantics would misstate support; those components still need to
be merged and checked together before producer or rendering adoption.

HTML/BODY role constants remain CSS-only, and the legacy DOCUMENT alias remains
temporary until actual frame consumers migrate. Root-unit/defaulting semantics
and root construction are not claimed by this refreshed foundation. The original
frame/layout coordinator has been asked for ownership handoff before editing its
reserved integration files.

Evidence: `css-registration-grammar/root-current-reader-v2/receipt.json`, SHA-256
`d0314f17bb893b39a28c1416e09ff3598b202b7b8d56b59140cf0921f441983d`.

The subsequent task-only `root-current-units-v4` merges the actual ordered
registration and root-unit semantics with the current independent wrapping state.
It passes 235 reader checks, all 304 retained Chrome-reference comparisons through
each of supplemental CSS and encoded LPCS, 239 wrapping and 161 whitespace
regressions, 3,698 allocation/ownership checks over 48 subjects, and 11 focused
conjunction resource checks under ASan/UBSan with stock leak detection. Strict
Clang syntax checks pass. Browser reference data and encoded fixtures are retained
evidence, not new browser execution or a fresh producer build.

The combined reader now implements the actual flag128 metadata semantics as well
as root identity256. Initial textual merge/compile failures are retained; the
per-call registration/font dependency graph and cleanup were ported explicitly.
This remains a candidate: required-root-ancestry refusal gates, broader current
regressions, actual frame construction and target rendering/adoption still need
integration before live producer promotion. Receipt SHA-256:
`288eaf8c1c40bbafa3285b389146164e84bb4ef23812ee180a9fd28907055163`.

The frame/layout coordinator has now explicitly released `layout_native.c/h`,
`native_style_engine.c/h` and root-construction integration to the CSS lane
(2026-11-18, coordinator run33, message9927). This supersedes the earlier file
reservation. Preserve current lifetimes, motion, Core semantics and measurement;
coordinate overlapping host edits with the active HMR owner. The ownership
handoff is not an implementation or rendering receipt.

### Earlier combined root candidate

The earlier parser collapsed `html`, `body` and `:root` into one tag. This loses
the information needed to compute a body font independently of the root `rem`
basis. LPCS v1 flag256 preserves HTML as tagFD, body as tagFC and `:root` as
tagFE. The known flag mask is511. New type codes without flag256 and unknown
bits/tags refuse. No new table bytes are appended. Feature discovery includes
functional selector branches. Existing predicate records preserve the conjunction
in `body:root`; neither constraint overwrites the other.

Shared C query roles `LP_TAG_KIND_HTML=-3` and `LP_TAG_KIND_BODY=-4` are CSS
roles, not Core element or transport tags. The checked cascade/sampler signatures
and query DTO are unchanged. HTML's own `font-size` resolves `rem` against the
initial font; HTML's computed font then supplies descendant `rem`. Body inherits
that basis while resolving its own font independently. Registered lengths use
the same per-call dependency graph, including root font cycles and inherited
computed pixel values. The candidate also supplies body block display and the
8px UA margin; author rules, including Tailwind preflight, override those defaults.
This is not a complete UA stylesheet, system-color or font/glyph parity claim.

Current task source is
`/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/root-units-v3/source`:

- C SHA256 `a465baa6fda717d213584d2b0779a721b61e06826aaf4018cbc7e205ad0c42e8`.
- Header SHA256 `298c52c4024dac79934f831ac2ce62b247c4d1ce1b97e4b3a30233daa45cb6f2`.
- Isolated CLI component is `root-frontend-v1`; its binary SHA256 is
  `1b320e928770b80e1a93da315247400c025d5e93112d72a62649c79d0155ab1b`.

Sixteen fresh Chrome156 fixtures yield304 passing comparisons for HTML/body/mount
font size, root basis, explicit width/height, registered tokens and top margin.
The reader-only baseline fails85 of the same304 comparisons. The production
Lean parser/writer and C reader/cascade also pass304 comparisons on the actual
compiled LPCS bytes. These are computed-style tests, not full layout or images.
Reader/matcher235 checks,3698 checked-cascade allocation assertions across48
contexts, eleven focused conjunction resource checks, and29 existing native
regression/font suites pass under sanitizers. Strict GCC/Clang and both Android
NDK API24 object builds pass. Production owning-frame lifetime/motion tests pass
plain and sanitized with the recorded historical fixtures; those fixtures do
not establish new root-box construction or rendering.

The isolated CLI passes23 CSS tests, including its seven LPCS tests. It preserves
the current parent Build module and actual I/O-boundary tests, but this checkpoint
does not claim a new full CLI/application pass. Its initial source inventory
precedes adding the final root test function; the after inventory explicitly
records that difference rather than claiming zero drift across all31 inputs.
The normal compile locks and validated disk-task Landlock guard were used.

The new supplemental conjunction allocations propagate per-call resource failure;
a forgiving selector list cannot convert that failure into a successful partial
tree. The eleven focused checks do not audit every older supplemental parser
allocation path. That wider audit remains open.

Frame/layout owns construction and lifetime of document, HTML, body and mount
contexts. Compute HTML with initial inheritance, body with HTML's computed style,
then mount and canonical Core nodes. Query ancestry must retain the real mount;
omitted head/status/noscript context must remain unknown where selectors need it.
Root/body geometry, percentage bases, canvas propagation, declared color scheme,
paint and accessibility remain integration gates. The temporary legacy DOCUMENT
path and body/root heuristic must be removed when all consumers migrate. Until
that migration and its refusal/adoption gates are implemented, do not advertise
flag256 from a production build or treat this source as an adoption seal.

A fresh broad-fixture inventory using this CLI/C source retains110 rules in each
mode,439 nested declarations and451 optimized declarations. It records69 compiler
warnings per mode and36/42 isolated declaration diagnostic events. Original
target selectors/guards, layout and paint are not exercised by that inventory;
absence of a diagnostic remains unclassified. The original81-diagnostic gate is
not closed by these numbers. Font features/variations, tab size, masks, filters,
container/field/text-wrap semantics, 3D transforms and other listed failures
remain in `root-units-v3/broad-diagnostics/inventory.json`.

Windows fidelity failures, Android physical UI STOPPED, Apple deferred and the
Pango/Fontconfig320B LSan failure remain separate gates. No all-platform adoption,
glyph or full-image pass is inferred from these receipts. No commit was made.

The subsequent task-only `root-context-v5` candidate adds checked migration
admission. Its C hash is
`85fd736c779ebd30c026db1b2904808540b3cf6c1b5d6657de0dfa95f3e7b22d`;
header hash is
`0e2e319869614793e51a2150317e243e9f9760f466b58de4e9af71809d2beccf`.
The checked signatures, status enum and query DTO stay unchanged. The stylesheet
struct adds two derived metadata booleans, so C/header/consumers must be rebuilt
together. New root identities require HTML/body ancestry. Old collapsed aliases
cannot enter modern contexts and explicitly require recompilation. Refusal is
`INVALID_INPUT` with a `document-context` admission diagnostic; an ancestry cycle
returns checked `RESOURCE_FAILURE`. Legacy void helpers diagnose the mismatch
but cannot communicate refusal and remain migration-only.

V5 passes34 gate assertions,235 reader assertions,3698 allocation assertions,
29 regression suites, strict GCC/Clang/NDK objects and the304 actual compiled
browser comparisons. Its fresh actual owning-frame refusal test passes plain
and sanitized under both unresolved-CSS policies. Refusal preserves the old
published frame, clock and pinned views, executes no text measurement, and a
subsequent legacy frame can still build. This establishes expected migration
refusal, not construction or rendering of the new roots. The ancestry gate does
not certify mount identity or complete template context. Source and receipts
remain task-only; live CSS/parser/shared CLI have not been promoted.


## Isolated root construction/layout prototype v2

The retained task `css-registration-grammar/root-layout-v2` now constructs an
actual viewport → HTML → BODY → div#lakeport-root → canonical Core tree using
the existing checked cascade and shared owning-frame constructor. Its query
graph persists with the document. HTML begins with initial inheritance; BODY
inherits HTML; the mount and Core tree inherit through their actual parents.
Template children not materialized (head/status/noscript) remain unknown query
entries. This is a task-only prototype, not live frame or platform adoption.

Browser geometry and computed-display comparisons pass 850 checks across 30
fixtures, including root blockification, BODY/mount display:contents, flow-root,
percentage margins and positive/negative empty-block margin groups. The existing
Pango layout suite passes 207 assertions without expected-value changes. Stock
LSan still FAILS with 320 bytes in three Fontconfig allocations; that failure is
retained without suppression. Actual checked CSS is used for 33 root-construction
and 490 broader layout allocation faults; sanitizer checks pass for those pure-C
harnesses. GCC strict sanitized compilation and Clang strict syntax checks pass.

Receipt SHA-256:
`49d4cf889864cdf444c3814e1b6ffb903e3d8ab10485c3b5d2aa02f548fb3bcc`.
The receipt binds exact sources, browser captures, harnesses and result logs.
The layout C/header hashes are respectively
`9b65c04b76101aecc2201b02b86761a957b6fdfd0fae4355cfa4002b1bc3170f` and
`5cef62c69b7ef7f05d22b34d82f45d9c8683b80ff87732ae2fb11ba59aaffe7d`.
The prototype adds a document-owned root query context and appends FLOW_ROOT to
the display enum; consumers must compile against its matching header. Public
checked cascade signatures remain unchanged. Direct flow-root geometry is tested,
but @supports(display:flow-root) remains unknown pending broader capability work.

Canvas background propagation, viewport overflow, generated content on synthetic
roots, intrinsic width/percentage interactions and full template selector fidelity
remain open. No PNG, Android/Windows/Apple adoption or original81 closure follows
from these geometry results. Live reserved frame/layout files and shared CLI were
not replaced. The broader Tailwind and CSS objective remains incomplete.


## Root generated-content prototype v3

Task-only `css-registration-grammar/root-layout-v3` now calls the existing
checked pseudo-element materialization path for HTML, BODY and the mount,
before and after their children. Synthetic pseudo IDs -100 through -105 are
separate from root IDs and Core pseudo IDs. The canonical semantic mirror is
unchanged. Cascade error attribution now uses each synthetic root's own ID.

Six fresh Chrome fixtures use empty content with explicit block dimensions,
covering both pseudo positions on each root. The preceding v2 has21 geometry
differences on these exact inputs; v3 has none across186 comparisons. The prior
850 browser comparisons also pass on v3 (1036 total across36 fixtures). All216
deterministic layout allocation faults across those six pseudo inputs preserve
the source mirror, clear failed document state and permit subsequent successful
construction under ASan/UBSan with leak checking. Strict GCC sanitized build and
Clang syntax checks pass. Receipt SHA-256:
`7b56234b359c8de1b85b4e481378fe2325ecea0444b9441b1629c2752e5a1125`.

Mount-selector allocator runs emit selector-context-unknown diagnostics, retained
in allocation-results.json. This is not a warning-free or full-selector-fidelity
claim. Root pseudo owners with display:contents/none need further browser vectors;
canvas/background/overflow and all-target adoption remain open. No fresh v3 Pango
suite or broad original81 closure is claimed. No live reserved layout/frame files,
shared CLI or platform adapters were replaced.


### v3 hidden/promoted generated-content supplement

Twelve additional fresh Chrome fixtures cover HTML/BODY/mount ::before/::after
under display:contents and display:none. All372 geometry/computed-display
comparisons pass on unchanged v3 sources; combined v3 browser coverage is1408
comparisons across48 fixtures. All344 deterministic layout allocation faults
for these inputs pass with ASan/UBSan and leak checking, failed-document cleanup,
source-mirror preservation and successful subsequent construction. The preceding
216 pseudo faults are separate inputs, not included in344.

Supplement: root-layout-v3/visibility-receipt.json, SHA-256
`f10760cbab77601ca9b8956a0bdf704b64e475586d5e528f9a74228765249864`.
This binds the unchanged implementation and new captures/results/harnesses; it
does not rewrite the preceding v3 receipt or transfer Pango/platform passes.

The retained mount-selector warnings follow standard-attribute matching on Core
query nodes with no standard_attribute_query callback. attr_matches_ctx returns
UNKNOWN for missing metadata; originating-element handling supplies the mount's
known ID for its own pseudo-elements. Geometry confirms the mount rule applies
there. No blanket missing→absent conversion was introduced: callers still need
to supply authoritative attribute availability for full selector fidelity.
Canvas/overflow, text-generated content, paint and actual platform adoption remain
open. These comparisons do not close the original 81 diagnostics or full CSS goal.


### Canvas source selection foundation (not integrated paint)

Task-only root-layout-v3/canvas_projection.h implements an allocation-free,
read-only selection of HTML or BODY background for a pinned document. HTML is
selected unless its computed color is fully transparent and has_gradient is
false, in which case BODY is selected. A hidden HTML or selected hidden source
produces no canvas background. HTML remains the image positioning box; explicit
suppression flags distinguish source element background paint from canvas paint.
No computed or visual styles are changed and no borrowed values are cloned.

Eight actual compiled-CSS → owning-frame checks pass under ASan/UBSan, covering
initial/body/HTML/alpha/hidden-root/hidden-body/HTML-gradient/BODY-gradient. Each
probe releases mirror/sheet/engine inputs before querying the held frame and
checks computed-style bytes remain unchanged. Strict GCC and Clang checks pass.
Receipt root-layout-v3/canvas-receipt.json SHA-256:
`c99148b956a272f710f8ff5601e1d2b0f5930ce4c74ddbf61d98b227a9e9b461`.

This helper is not installed in production or public APIs. Actual painter
consumption, image sizing/positioning/clipping, motion projection, containment,
UA surface/color-scheme policy and PNG parity remain OPEN. Existing Linux canvas
clear still uses document-root style or host palette fallback; these eight source
selection tests do not prove that renderer matches the browser. Unsupported image
kinds remain subject to explicit CSS diagnostics, not inferred as supported.
Specification: https://www.w3.org/TR/css-backgrounds-3/#special-backgrounds


### Isolated Cairo canvas PNG prototype

Task root-layout-v3/canvas_raster.h now consumes the read-only canvas projection
using the shared C gradient preparation/rasterizer plus Cairo texture upload and
repeat. It uses HTML box dimensions for default gradient sizing, then paints the
viewport extent. White is an explicit test surface policy. This is a task-only
prototype, not the live GTK host painter or a second color interpolation engine.

Eight compiled-CSS/owning-frame PNG cases pass under ASan/UBSan. Thirty-six solid
pixel samples verify initial/body/HTML/alpha/hidden-source cases. Twenty-four
texel comparisons verify HTML/BODY gradient repetition every56px (the HTML box
height) over the600px viewport instead of stretching. Receipt:
root-layout-v3/canvas-paint-receipt.json SHA-256
`18b656dd2adebc77f2864ec846870d21ec9d59509e5737f7bc1819626e526bf8`.

No browser screenshot parity or actual lakeport build-linux acceptance loop was
run for this prototype. Production traversal suppression, animated-source paint,
background geometry beyond defaults, containment and UA color-scheme remain open.
The live Linux host still retains its prior canvas clear policy. This evidence
must not be treated as completed renderer/platform adoption.


### Staged actual GTK scene integration

The task-only copy of actual lakeport_linux_host.c now calls the canvas projection
and raster path from render_scene, and suppresses background paint on HTML and,
when propagated, BODY. Shadows and borders retain their existing paint calls.
Live host/frame/layout files and the shared CLI remain unchanged.

Eight owning-frame render_scene PNG cases pass ASan/UBSan with stock leak
checking. The fixture uses deterministic zero text metrics and no text nodes;
this does not erase the separate Pango/Fontconfig leak gate. Five full PNGs match
the earlier canvas-only images. Three intentionally differ inside BODY, because
an authored BODY background still paints there when HTML supplies the canvas.
Nine explicit body-region pixel assertions and two alpha nonduplication samples
pass. In particular, HTML alpha background is not composited twice inside its
own box. The comparison is to explicit native layer expectations, not browser
screenshots. Initial-state cases do not verify animated-source projection.

Receipt root-layout-v3/canvas-host-receipt.json SHA-256:
`4ffa9db65ffb264684458450526080e7b6703dc741cb5104668401be68996094`.
The receipt binds before/after host source, actual host include fixture, commands,
results and PNGs. This is staged integration, not a live/platform adoption seal.
Browser pixels, actual application build/headless loop, nondefault background
geometry, containment, color scheme and motion projection remain open.


### Fresh Chrome / staged GTK canvas pixel parity

Eight fresh Chrome156 screenshots now compare against the actual staged GTK
render_scene PNGs at640x480 CSS pixels. Chrome DPR2 produces1280x960 screenshots;
exact2x2 BOX area averaging yields one area-covered value per CSS pixel, compared
with native DPR1. Across2,457,600 CSS pixels, none exceeds2/255 per channel and
maximum observed error is 1/255. Fixtures cover initial white surface, BODY/HTML
selection, alpha with BODY layering, hidden BODY/HTML and repeated HTML/BODY
gradients. Native runs use ASan/UBSan with stock leak checking and deterministic
zero text metrics; typography is outside this fixture.

The first800x600 attempt saved resized1280x960 screenshots (DPR2 original would
be1600x1200), introducing fractional pixel mixing at body/tile boundaries and
raw max errors up to30. That comparison is retained, not relabeled as a pass.
The fresh640x480 run avoids fractional resizing and includes all pixels, not an
interior-only selection. Original browser screenshots and metadata are retained
alongside source-bound native PNGs and a repeatable image comparison script.

Receipt root-layout-v3/canvas-browser-parity-receipt.json SHA-256:
`2a628e7d2465d1128828b41c77e6f63b482f65dda9db77502e27f40cd96bd6ac`.

This closes pixel evidence for these eight staged/default-geometry cases only.
It does not prove live adoption, actual application build/headless acceptance,
other platforms, color-scheme policy, nondefault background geometry, containment,
motion or original81/full Tailwind conformance. Live reserved files and shared
CLI remain untouched.


## Current-source integration ownership and first checkpoint

The frame/layout orchestration owner explicitly acknowledged no conflicting owner
and left layout/frame/GTK files free of concurrent edits (2026-11-17 21:45UTC).
CSS integration now owns advancing the synthetic root/query/layout and canvas
work while preserving owning-frame APIs and canonical semantic props. This is
coordination, not approval of an unverified production adoption.

css-root-integration-v1 retains43 current native files, stages the proven root
layout/query/header and GTK canvas changes, and merges current display grammar
admission and two-keyword mappings into the root CSS candidate. Existing live
CSS remains d89d284...; no live root/header/GTK/frame file was replaced. The
combined source passes850 browser geometry comparisons across30 fixtures under
GCC strict ASan/UBSan; Clang strict CSS syntax passes. Source mirror/sheet/engine
inputs are released before held-frame geometry/query reads.

An initial missing fixture-header build failure is retained and repaired using
current canonical fixtures. A fixture compile attempt was refused by the existing
Landlock guard because the new integration task lies outside its allowed tree.
The guard was not relaxed; exact earlier LPCS bytes were reused after checking
CSS equality. These runs are fresh native evaluations, not fresh frontend passes.

Receipt css-root-integration-v1/receipt.json SHA-256:
`baecef69a2a9f82f996ef67c7bdedaa41c3e1c8c9acbecc9d0318d77baf69702`.
Remaining combined-source gates include pseudo/resource/frame/scene regressions,
current parser/writer/CLI source coherence, actual app build/headless parity and
all-target adoption. Earlier separate candidate receipts are not transferred as
combined-source passes.


### Combined-source regression verification

The fresh css-root-integration-v1 snapshot now passes1408 geometry/font/display
comparisons across48 retained Chrome fixtures (including before/after, contents
and none),560 root/pseudo deterministic layout allocation faults and490 broader
layout faults. Allocation checks use the actual checked cascade on normal paths;
the broader suite additionally injects negative CSS statuses to check refusal.
Failed candidates clear owned document/query state, preserve source mirror bytes
and permit subsequent construction. ASan/UBSan with stock leak checking passes
these pure-C harnesses. No all-CSS-allocation audit claim follows from layout
fault enumeration.

Eight actual staged GTK render_scene PNGs also match the retained DPR2 Chrome
captures at640x480: all2,457,600 CSS pixels fall within2/255 per channel, observed
max1. The native evaluation is fresh; the exact same fixture browser captures
are reused and hashed, not claimed as a new browser invocation. These scene
fixtures have no text and use deterministic zero metrics.

Current migrated layout_native_test.c passes207 assertions with unchanged
expectations. Its copied task main only enables line-buffered stdout to preserve
the final assertion count before sanitizer reporting. The process exits1 because
stock LSan reports320 bytes in three Fontconfig allocations. That remains a
FAILED gate without suppression; it is not a fully passing sanitizer run.

Supplement receipt css-root-integration-v1/verification-receipt.json SHA-256:
`b983a1dc317cf5fcb75c3bdfb14bdf0e7fa454765ecebec94f849cdf3fd205e4`.
The first integration receipt remains unchanged. Full owning-frame lifetime/
motion/failed-stage regression, current parser/writer/CLI source closure, actual
app build/headless verification and all-target adoption remain pending before
any root/header/GTK promotion. Live root/layout/frame files remain unchanged.


### Combined owning-frame lifetime/motion verification

The actual current native_frame_lifetime_test now passes on combined root source
under ASan/UBSan with stock leak checking and no CSS allocation-audit test flags.
Coverage includes actual canonical packet cloning, pinned views, two measurement
providers, clone/text/allocation/refcount refusal, reentry/final release, mount
fallback, full animation names and start continuity, refused-sample clock
preservation, eight transition properties with independent timing/reversal/
interruption/delays/last-zero-match, epoch/at-rest, transparent transformed hit
testing and typed FLIP identity/remount/duplicate/refusal behavior.

The first unchanged historical fixture refused at initial construction:
INVALID_INPUT at HTML node-2, stylesheet legacyAliases=1/rootContext=0. That
expected migration gate is retained in frame-test.log/frame-diagnostic.log. It
was not weakened. Modern fixtures were freshly compiled from the actual generic
app bundled CSS and existing animation/motion CSS using the isolated candidate
writer. One unused property registration was reconstructed in CSS to retain the
historical synthetic descriptor-lifetime coverage. Historical LPCS/packet
artifacts and accepted receipts were not rewritten. The same canonical boot
packet is reused; no fresh application/session build is claimed.

The copied test adds initial-status diagnostic printing only; its expectations
and checked seam remain intact. Selector-context-unknown warnings on standard
attributes are retained, not silenced. This pure-C callback fixture does not
exercise Pango fonts or erase the separate320-byte Fontconfig leak gate.

Receipt css-root-integration-v1/frame-verification-receipt.json SHA-256:
`5fcf3e1f489ff0759c0edccb064f0f176f2344d84b1ae71124b19fe3f47db6cf`.
Current full CLI/parser/writer/app/platform coherence and root adoption remain
pending. Shared CLI ec52eb... is unchanged; no live root/header/frame/GTK promotion.


## Current isolated CLI and actual application build checkpoint

current-cli-v1 now builds an isolated CLI from captured current source with
candidate CSS parser/reader/writer/preflight changes. Exactly8source deltas are
inventoried; current Init import/usage/dispatch and current Build.lean (including
stepLoadGlobals) are preserved. A detected omission of integration.starter from
the older TestCompiler overlay was repaired, followed by a fresh CLI rebuild.
The complete final suite passes42/42, including actual starter Wasm increment,
CLI I/O boundary, SSG/native runtime and live HTTP/MCP cases. CSS/LPCS subset23/23
also passes. Snapshot CLI SHA-256:
`4e41e5c9be276163a6a6658914dce661d9160ee41c74062eab535af13a4f8053`.

Earlier default output denial and superseded-suite failures are retained. The
suite setup now uses materialized docs/tests, an owned XDG/cache/task directory,
and an actual freshly built pristine Workspace SPA. It does not relax Landlock
or skip the real I/O tests. The old run was explicitly terminated after setup
faults were identified; its negative result is not overwritten.

The actual Tailwind sample in root-app-v1 builds for Linux and web using the
combined native source routes. Web emits real compiled Lean Wasm2,604,078bytes.
The Linux binary's actual --headless-png command succeeds at800x800 and produces
native-light.png, showing palette/gradient/shadows/ring/transform/data styling.
This is an actual app loop, not the earlier scene-only harness. App/browser
interactive pixel parity has not yet been repeated. The sample manifest retains
65compiler skips, and native selector warnings remain explicit.

Receipt current-cli-v1/cli-app-receipt.json SHA-256:
`b3c9172b67ea376405ce67dca78c78bf8b132f5e3617e4162fa7cf6a95210ac3`.
Source inventories, commands, initial failures, final passes and artifacts are
bound there. Shared CLI changes during the separately observed build are not
attributed to this lane; this lane never writes its path. Current dev/HMR work
owns live DevServer.lean/Cli.lean; the snapshot is explicitly before that work.
The candidate Cli delta remains only two JSON sidecar fields, not a live edit.

Manifest styles.lpst_version=1 is stale informational metadata despite the actual
complete-props runtime; it is not evidence of a retained LPST transport. Artifact
publisher ownership remains separate. Pango320B, actual interactive parity, all
platform adoption and the original81/full CSS objective remain open. No live root,
header, frame or GTK source was promoted and no commit was made.


## Actual application interactive comparison: pixel gate failed

The built root-app-v1 web app boots compiled Lean Wasm and changes data-theme
light→dark through its subscribed callback. A browser pointer click then restores
light. Native --click-text dispatch and production --pointer hit testing run the
same sample in light, dark, light-hover and dark-hover modes; all four actual
headless processes exit0. Computed browser hover shadows change from Tailwind
shadow-sm to shadow-lg. Section solid colors agree in both themes.

Full-image comparison does NOT pass. At640x640 CSS pixels, Chrome's1280x1280
DPR2 captures are area-averaged in exact2x2 cells and compared with nativeDPR1:
light7796, dark7858, dark-hover9902 and light-hover17065 pixels exceed 2/255 per
channel out of409600 per state; max errors254–255. All pixels remain included.
These are actual application screenshots, not the earlier empty-box canvas
fixtures, whose bounded passes remain separate. The mismatches include text,
transformed text and shadow/rounded edges. A source finding is that Pango's
family-list builder maps -apple-system/BlinkMacSystemFont to Inter/DejaVu/Noto
before later CSS stack entries. Investigating this is the next action; it is not
yet established as the sole cause of all pixel failures.

Receipt root-app-v1/interactive-comparison-receipt.json SHA-256:
`cfeec96dbcf90d39a4256aad826f4516829e51821bac9ff5cfc46671b86e560e`.
It binds native binaries/Wasm, styles, browser metadata/captures, commands/logs
and full-image failure counts. The temporary static asset server and owned browser
tab are closed. Server serving is trusted test glue; no JS execution fallback or
mocked application events were used. The first browser dark toggle used DOM
click; the return toggle used browser pointer input. Native clicks use the actual
subscribed Lean event path. This is interaction evidence, not physical Android/
Apple or complete input conformance. Full actual-app pixel parity and all-target
root adoption remain explicitly incomplete.


### Vendor-font alias experiment and current archive gate

font-root-v1 retains a separate current native-source snapshot and changes only
Pango's invented aliases for -apple-system/BlinkMacSystemFont. Their literal
ordered family names now remain ahead of the later CSS stack, while existing
system-ui/ui-sans-serif handling is unchanged. No live Pango file or accepted
root-integration snapshot was edited. An actual freshly built native app compared
against the retained Chrome images improves full-image >2/255 mismatch counts:
light7796→6076, dark7858→6156, light-hover17065→15345, dark-hover9902→8200.
All pixels remain included; max errors remain251–255 and parity still FAILS.
This supports the alias hypothesis as one contributor, not the sole cause.
Receipt font-root-v1/receipt.json SHA-256:
`0b0d438c0ca09c74b5484d54195a6069a200f8a01f2933c10ff1dcfbf9e23391`.

During subsequent cross-lane coordination, the configured Wasm Std archive
/tasks/renderer/lp2-stage3b-wasm/lib/libStd.a is now absent; its directory is empty
and has22:23UTC mtime. Expected hash remains1f1c63f3f04f65ac929764f4dc7d847de18d973590c9357c281e647e177e6bda.
This lane did not relocate/delete shared Std or em-cache. Configured em-cache
still exists. No hash-verified relocated Std copy was found in the task cache or
active toolchain: the host archive has a different hash/target, and an empty
research archive is not the configured artifact. Shared ownership/config remain
unchanged. Prior successful Wasm receipts are historical; fresh Wasm builds now
need restoration or a verified task-local archive/config. Native investigation
can continue. This is not a full-goal blocked/completed claim.


### Live vendor-font family ordering fix

The two-alias change is now live in text_pango_native.c, SHA-256
`4117a9a7592da1415f24662b98a108cd8dc49e8d4653ac46d7bf783400a9179f`.
It preserves -apple-system and BlinkMacSystemFont as literal ordered family
candidates instead of inserting Inter/DejaVu/Noto before later declared families.
No generic system-ui policy, public header, frame contract or CLI source changed.

A controlled private Fontconfig environment contains explicit DejaVuSans.ttf and
LiberationSans-Regular.ttf inputs only. Baseline selects DejaVu(167px) for three
vendor-prefixed stacks; the fixed code selects the explicitly listed Liberation
Sans(149px), matching the non-vendor control. Four assertions pass in both plain
and sanitized builds. Fifteen existing Unicode/wrapping/empty-text vectors remain
byte-identical before/after; retained-context, NUL and callback refusal assertions
also reach completion. GCC/Clang strict compilation passes.

The repository adds pango_family_order_test.c and its disk-backed runner requiring
two explicit font paths. The plain runner exits0. The sanitizer runner exits1
with the unchanged320-byte/three-allocation Fontconfig leak, despite all four
family assertions passing. The script propagates this failure and never disables
leak checking. This is not a full sanitizer-suite pass.

Receipt font-root-v1/live-family-receipt.json SHA-256:
`47a8347a28f16618222963388622cacf45d25b8ed45ab0365dc488342f9f680d`.
The actual app experiment improves pixel mismatch counts but remains failed as
recorded above. Other-platform font resolution, remaining glyph/edge/shadow
fidelity, missing Wasm Std restoration and full CSS/root adoption remain open.


### Hover comparison corrected for media context

The large hover-only excess was traced to different declared input media facts.
Native headless explicitly initializes screen-only because it has no GTK device/
preference backend; pointer movement alone does not assert hover capability.
Chrome recorded hover:hover=true. The original successful native pointer runs
proved action completion, not application of the hover-media utility. Earlier
interaction wording must be read with this correction; raw screenshots/failures
remain unchanged.

Fresh native runs supply --media-environment8985 (the existing desktop profile)
plus the same subscribed click and production pointer actions. The text-free
button-below shadow band has zero pixels over2/255 in all four states, max1 for
nonhover and2 for hover. No shadow algorithm or default headless policy changed.
Full-image differences remain: light6076,dark6156,light-hover6076,dark-hover6157
pixels over2/255. Those failures remain in full, concentrated in text regions.

Receipt font-root-v1/media-comparison-receipt.json SHA-256:
`f6a6f38ce3a22c9bf842086c31a6bae30ab86afda4897006524c9480e6e6286b`.
The explicit profile provides the recorded hover fact; not every other desktop
media preference was independently captured from Chrome. The sample has no
other relevant motion/pointer variants in these comparisons.

Heading ink bounds now agree vertically but differ horizontally by3px. Pango
rounds glyph positions/widths to integral device units by default; the adapter
sets hint metrics off but currently leaves that default enabled. Controlled
browser/Pango fractional measurement is the next hypothesis to test, not a
completed fix. Reference: https://docs.gtk.org/Pango/method.Context.set_round_glyph_positions.html
Full actual-app pixel parity, other targets and original81 closure remain open.

### Fractional Pango advances (2026-11-17)

The controlled glyph-positioning experiment confirmed the hypothesis above.
Chrome 156 canvas advance widths exactly match Pango with glyph rounding
disabled for all 15 tested combinations (five strings, Arial/Liberation Sans/
the sample's vendor-prefixed stack). None match integer-rounded Pango. The
24px/600 heading advances 242.2734375px in Chrome and fractional Pango, versus
244px rounded. This measures advances, not glyph raster equivalence.

The live Linux Pango adapter now disables glyph-position rounding on its owned
context, shared by measurement and painting. The explicit-font family regression
also checks that a string with 88.84375px advance fits a 90px wrapping box.
GCC/Clang strict adapter and platform-free text/frame/layout compilation pass.
Plain family-order/wrapping and extraction callback/refusal/NUL/provider-lifetime
checks pass. Both sanitizer runs still fail the stock Fontconfig 320-byte leak
in three allocations; no leak suppression or sanitizer pass is claimed.

A fresh isolated Linux build consumed the combined task-only root candidate
with this Pango change. The initial build was refused at the shared olean cache;
the second used a task-local cache without relaxing the write guard. Against the
retained actual compiled-Wasm browser screenshots, four native headless renders
with explicit desktop media 8985 reduce pixels differing by more than 2/255 to
5210 light, 5170 dark, 5210 light-hover and 5171 dark-hover (409600 total each).
Full pixel parity remains FAILED; remaining glyph raster/position differences
are under investigation. This is not an all-platform rendering receipt.

Evidence: `css-registration-grammar/glyph-metrics-v1/receipt.json`, SHA-256
`89bd5d858cf055c19af41717c0f013bfa1ff84a1d03d3d01b7d6006762ac3012`.
The shared CLI and toolchain configuration were not changed by this work.

## Fresh combined root construction candidate, 2026-11-18

`/home/ubuntu/.cache/lakeport/tasks/css-root-integration-v2/` combines the current
wrapping-aware CSS with ordered registrations, distinct root identities and
root-unit semantics, checked root-ancestry admission, and document-owned
HTML/BODY/mount query and layout nodes. The existing checked cascade and public
owning-frame function signatures remain unchanged. Layout/frame ownership was
released by the coordinator; live sources remain unchanged by this candidate.

Fresh GCC ASan/UBSan execution passes 1,408 geometry/computed-display comparisons
against 48 retained browser fixtures, 34 ancestry/refusal checks, 3,698 CSS
resource assertions, 11 conjunction resource checks, 560 deterministic layout
allocation faults, and the current 239 text-wrap and 161 white-space assertions.
The actual canonical-packet owning-frame suite also passes lifetime, pinned
views, callback/fault refusal, animation, eight-property transitions and FLIP
checks. Clang strict CSS/layout checks and Android API24 arm64/x86-64 strict
compilation of five production engine objects per ABI pass. These Android
object checks are not JNI, Activity, device or rendering verification.

The Pango layout run passes all 207 assertions but exits 1 on the unsuppressed
320-byte/three-allocation Fontconfig leak. This remains a failed sanitizer gate.
Initial missing HTML blockification produced 33 geometry differences; its failed
results are retained, and the implemented root blockification passes the same
comparisons. The reentrant allocator fixture now supplies each subject's actual
computed parent, preserving all resource and destination-ownership assertions.

Receipt `css-root-integration-v2/receipt.json`, SHA-256
`6523eb95244dffb86e6d035af324e09342be8dfb1d996fe628a2fdd84aea2823`, binds
the exact source and commands. All 158 captured live source files remained
unchanged during verification. Browser references were retained, not recaptured.
Production reader/writer adoption, template attribute fidelity, canvas and
platform painter integration, fresh application PNG parity, Windows/Apple
verification and the original 81 diagnostics remain open. No full CSS or
all-platform conformance claim follows.

## Current-host canvas integration candidate, 2026-11-18

`/home/ubuntu/.cache/lakeport/tasks/css-canvas-integration-v1/` stages the current
Linux host, preserving its runtime-vtable routing, dev fields and HMR includes.
It adds a shared read-only `lp_native_frame_canvas(frame, &view)` query. Returned
HTML/BODY source and HTML positioning-box pointers borrow the pinned frame;
the query allocates nothing, changes no styles, and preserves output on invalid
input or incomplete roots. The projected background color comes from the
authoritative sampled frame visual, including transitions and animations.
Source opacity and transforms do not transform the canvas background.

GTK consumes that view and suppresses duplicate background paint on propagated
source elements. Shared C prepares/rasterizes gradients; Cairo repeats their
pixels. Gradient resources are prepared before clearing the destination, and
refusal propagates through the scene renderer to prevent a successful headless
PNG write. This covers the canvas preparation path, not atomicity of every
platform widget or paint operation.

Fresh ASan/UBSan tests pass 35 projection/lifetime/transition/refusal checks and
the existing actual-packet owning-frame suite. Eight fresh GTK scene PNGs match
retained browser captures across 2,457,600 CSS pixels: zero pixels exceed 2/255
and maximum channel error is 1/255. The pixel harness links the real current
per-instance runtime and retained compiled Lean application C, with no session
abort/success stubs. Those scenes do not execute app callbacks. GCC and Clang
check the production host/frame without warning suppressions; Android API24
arm64/x86-64 frame object compilation also passes.

A directly linked staged real Lean/runtime/GTK/Pango application produces a
640x640 headless PNG identical to its retained native baseline. Its stock
sanitizer run FAILS with 448 bytes in 15 Fontconfig allocations. This is distinct
from the leak-free empty-box scene tests and the earlier 320-byte layout leak.
It is not a fresh `lakeport build linux` receipt or browser application parity.

Receipt SHA-256:
`a27aaf367a6175c21b866da22150cd2c8e7268874b12b26c46b39bb389ae369e`.
The live host, shared CLI and production headers remain unchanged. The candidate
uses default background geometry and an explicit white surface; color-scheme
UA policy, containment, other background geometry, live reader/writer adoption,
Android/Windows/Apple painter verification and the original 81 diagnostics remain
open. No full CSS/native fidelity claim follows.

## Combined source and actual Apple core checks, 2026-11-18

`css-root-adoption-v3` composes the root/context/canvas candidate with the final
promoted canonical standard-attribute projection. Linux ASan/UBSan execution
passes the same 1,408 retained browser geometry comparisons. This does not
promote root/canvas production code or enable new producer flags.

The linked macos-vm and existing SSH alias were checked directly: macOS 26.7.2
x86-64, Xcode 26.6 build 17F113, Apple Clang 21. Actual shared-C compilation/execution
in two isolated Mac cache tasks passes 1,408 geometry, 964 attribute and 47 colour
checks in plain and ASan/UBSan modes. The first explicit leak-detection attempt
refuses with `AddressSanitizer: detect_leaks is not supported on this platform.`
That failed attempt is retained. The subsequent sanitizer run tests ASan/UBSan
without leak detection; it is not a leak-detection pass or suppression of an
observed leak.

All seven shared C production translation units also compile strictly against
installed Xcode SDKs for iOS ARM64 simulator, iOS ARM64 device and macOS ARM64.
There are no warning suppressions. All 270 captured source/input files in each
Mac task have unchanged hashes after execution. No bare-metal access, simulator
interaction, device takeover, VM resource change or Swift/host-source edits were
performed. Mac build tools are available; Apple rendering remains unverified
because AppKit/UIKit adoption, shaping, paint and application execution were not
performed by this core-only check.

Receipt `css-root-adoption-v3/receipt.json`, SHA-256
`545cb07eb45bd6e65cc6903e2ce5b37b104de52f2b8c06bad4f21ba62dfdc6d8`,
binds the source archives, actual commands, retained browser vectors and results.
Synthetic text metrics do not establish platform typography. Root/canvas
production adoption, template/overflow/containment policy, all-platform paint
and the original 81 diagnostics remain open.

Separately, the HMR lane has confirmed a transitive Lean compilation-cache
ownership bug: stale cached root C can retain an old borrowed-byte convention
after Hmr.load changes, causing a native allocator crash. It owns that repair.
Fresh private-suite passes do not prove this changed-dependency cache case.
No Build/cache changes were made by the CSS lane.

### Viewport overflow candidate, 2026-11-18

`/home/ubuntu/.cache/lakeport/tasks/css-viewport-overflow-v1` extends the
combined root-adoption-v3 snapshot in four CSS/layout files. This remains a
staged source candidate; live headers, engines and painters were not replaced.
The checked cascade and owning-frame signatures stay unchanged.

The layout node has an explicit used-overflow override, queried through
`lp_layout_used_overflow_x/y`. HTML or eligible BODY supplies viewport overflow;
the supplying element uses visible overflow without changing its computed
style. Viewport visible becomes auto and viewport clip becomes hidden. Ordinary
clip remains distinct from hidden: it cannot scroll programmatically or become
a wheel-scroll target. Hidden permits programmatic scrolling but cannot become
a wheel-scroll target. Visible descendant overflow now contributes through
intermediate boxes, while trapped overflow and fixed descendants do not.
Mixed-axis hit clipping and the tested collapsed-margin extents are retained.

The current [CSS Overflow editor draft](https://drafts.csswg.org/css-overflow-3/#overflow-properties)
(13 August 2026) allows a single-axis scroll container with clip on the other
axis. The older published 2025 draft converted clip to hidden in this case.
Actual Chrome156 agrees with the current editor draft. The candidate follows
that current rule; this was verified rather than inferred from the older text.

Twenty real browser cases cover default, HTML/BODY hidden/clip/auto, mixed axes,
display:none, visible versus trapped descendants, collapsed margins, and
absolute versus fixed descendants. Owning native frames pass 1,800 browser
comparisons of sizes, computed overflow, scroll extents and programmatic
offsets, plus 60 scroll-target assertions. GCC ASan/UBSan with leak detection
passes 634 new deterministic layout allocation faults, 560 existing root
allocation faults, 3,698 checked CSS allocation assertions, 11 root-conjunction
resource assertions, 239 wrapping assertions, 161 whitespace assertions, and
the existing owning-frame lifetime/motion/FLIP suite. All 1,408 retained root
geometry checks also pass. Final GCC and Clang checks use
`-Wall -Wextra -Werror` without suppression.

Receipt `css-viewport-overflow-v1/receipt.json`, SHA-256
`100a84bde6aae4b462ec58d39b24b897fdcf3b199cd05d47f34bc8957997fb15`,
binds the source inventory and results. The ten initial expanded-vector
mismatches and missing-test-file harness failure are retained separately.

Production promotion still requires all painter adapters to consume used
overflow and explicit adoption of the root context/encoding. This receipt does
not prove actual application pixels or physical wheel-event behavior. It does
not cover containment, scrollbar gutters, overflow-clip-margin, transformed or
negative scroll origins, or full scrolling conformance. New Apple, Android and
Windows runs have not been made for these changed files; previous platform
receipts remain historical. Synthetic text measurement does not establish font
parity or clear the Fontconfig leak gate. The original 81 diagnostics and broad
Tailwind application parity remain open. HMR's separately published e451 CLI and
cache-repair receipts are independent of this candidate.

### Linux used-overflow painting and culling candidate, 2026-11-18

`/home/ubuntu/.cache/lakeport/tasks/css-viewport-paint-v1` composes the preceding
overflow candidate with two additional production-file deltas, still staged:
`layout_native.c` and `lakeport_linux_host.c`. Cairo reads used overflow instead
of computed overflow, so propagated BODY overflow does not also clip BODY's
children. A visible axis keeps the existing Cairo clip bounds instead of being
restricted to that element's padding box; mixed visible/clip edges are not
rounded. Culling includes visible descendant extents, and conservatively avoids
a two-axis bounding rectangle when an axis remains visible. The GTK scroll
callback removes its forced-root fallback and preserves offsets on hidden or
clipped axes. HMR fields, includes, routing and the owning-frame API are retained.

The actual staged GTK `render_scene` painter consumes owning production C frames
in 62 text-free scenes. Twenty browser cases each cover initial, viewport-scroll
and BODY-scroll states; two additional 65-child scenes exercise culling beyond
its existing one-viewport overscan. Chrome156 DPR2 references are normalized by
exact 2x2 BOX downsampling to the native DPR1 surface. All 4,761,600 CSS pixels
match within channel tolerance two; maximum observed channel error is one.
The two culling cases also detect the previous C implementation: each loses
57,600 pixels when the old culler is linked, while the candidate matches.

Eleven actual GTK C scroll-callback cases pass, including hidden/clip refusal,
mixed-axis offsets, candidate publication and pinned old-frame immutability.
These are direct C callback tests, not physical input-device execution. The
render and callback runs use ASan/UBSan with leak detection and halt-on-error.
GCC and Clang compile the actual host main and the included painter/layout
translation units with `-Wall -Wextra -Werror`, without warning suppression.

Receipt `css-viewport-paint-v1/receipt.json`, SHA-256
`7a4bbf875d980ac93034b9a1c80712324f956b7f899498c5db79cebd23601a53`,
binds the source snapshot, browser images, commands, pixel comparisons and
callback results. Six initial phase-zero browser references accidentally
retained the preceding document's viewport scroll. Those failed references and
results are retained; corrected captures explicitly reset scrolling. Initial
culling cases stayed inside overscan and did not distinguish the old culler;
those weak results are retained separately from the effective final cases.
Test-harness feature-macro and renamed-main compile errors are recorded as notes
and fixed without suppressions.

This fixture links retained real per-instance runtime and compiled Lean closure
objects; it does not execute application/session callbacks or constitute a
fresh `lakeport build linux`. It contains no text and makes no typography,
widget/plugin materialization or broad Tailwind app parity claim. Live native
files and the separately published e451 CLI are unchanged. The desktop
packager's current `verifyLpcss` still rejects flags beyond 127, so enabling the
root producer requires reader/host migration first. Android, Windows and Apple
have not been rerun for these painter deltas. Nested per-axis wheel chaining,
scrollbar gutters, overflow-clip-margin, containment, transformed/negative scroll
origins and full rounded clipping/hit conformance remain open. The original 81
diagnostics, broad application parity and Fontconfig leak gate remain open.

### Shared used-overflow facts and Android JNI canvas projection, 2026-11-18

`/home/ubuntu/.cache/lakeport/tasks/css-native-overflow-projection-v1` extends the
staged Linux paint candidate with an immutable C-to-adapter data boundary.
`LpNativePaintFacts` now contains used `overflow_x/y`, `clip_x/y` and
`user_scroll_x/y`. Checked owning-frame construction fills these fields before
publication. Computed CSS remains in `Node.style`; consumers do not independently
recompute HTML/BODY propagation. Existing checked cascade, animation and frame
signatures are unchanged.

The staged Android `Frame.project()` retains one C frame capability while JNI
copies both the document and checked `LpNativeCanvasView` into an owned pair of
records. The private JNI return type changes together with all Java consumers.
`NativeDocument.canvas` resolves source/positioning IDs against its pinned node
map and exposes the exact sampled canvas color and HTML/BODY suppression flags.
The canvas source may be absent; the positioning box is HTML. Gradient access
uses the existing opaque C-backed `GradientRef` on the selected source, with the
same retained frame. No Java CSS matching, propagation, gradient interpolation
or independently patched semantic state is introduced. The generated projector
admits CLIP and FLOW_ROOT symbols and explicitly omits the owned selector graph
from paint data, recording that reason in its manifest.

Twenty browser-derived inputs, three canvas source/color/gradient inputs and a
flow-root case pass 590 JNI assertions in plain mode and again under GCC
ASan/UBSan. They cover computed/used separation, direct enum/boolean copies,
canvas selection, exact color bits, pinned node identity, opaque gradient raster
after the original owners close, refusal after the final pin closes, and JNI
allocation refusal at the final canvas-copy boundary with subsequent frame
readability. JVM leak detection is disabled; this is not a leak-detection pass.
Installed host Clang lacks its ASan static runtime, and that unavailable check is
retained separately from the passing strict Clang and GCC sanitizer checks.

Both ARM64 and x86_64 API24 NDK Clang shared links pass with
`-Wall -Wextra -Werror`. All production Java and test sources compile; production
Java also passes D8 and the API24 audit. Existing NativeStyleFrameTest,
NativeDocumentTest and NativeFrameEnvironmentTest pass in plain and sanitizer
runs. The media fixture originally read opacity from the non-CSS host viewport;
its retained initial failure is followed by a narrow staged migration to actual
HTML, adding a viewport-exclusion assertion while preserving its media, strict
failure and motion cases. No tests were deleted.

Receipt `css-native-overflow-projection-v1/receipt.json`, SHA-256
`80b2ce55e0998139f7400a9f2c95d985dede485293c58dcae113da210da7fec7`,
binds the sources, generated projection, inputs, commands and results.

This remains a data-projection candidate. Android's renderer is unchanged: its
computed-overflow clipping, forced vertical document scroller and old canvas
background path still require migration. Windows inspection found equivalent
computed-overflow clipping and a private canvas palette; no Windows source
changes or target verification are included here. No live C/header/Java/CLI
promotion, APK, actual Lean session, device, Android graphics or new Apple run
is claimed. CSS/widget exception atomicity, all reader/host adoption, the original
81 diagnostics, broad Tailwind consumption and application parity remain open.

### Android canvas painting candidate, 2026-11-18

`/home/ubuntu/.cache/lakeport/tasks/css-android-canvas-v1` consumes the preceding
C canvas projection in an actual Android drawable and renderer candidate.
`NativeCanvasDrawable` holds its own immutable document/frame pin, prepares the
opaque C gradient raster before installation, tiles it using the HTML positioning
box, and paints over an explicit white native base. The source element's opacity
and transform do not affect the canvas. The staged renderer suppresses only the
propagated HTML/BODY background; borders and shadows keep their existing paint
path. Retired and failed candidate drawables close their own resources/pins.

Ten full Android view-tree scenes match Chrome156 references: initial, HTML and
BODY colors, alpha, HTML/BODY gradients, display:none on either root element, and
two new source opacity/transform cases. Native graphics uses Robolectric4.14.1's
native Skia backend at SDK28. Chrome DPR2 images are normalized by exact 2x2 BOX
downsampling to the native640x480 DPR1 surface. All 3,072,000 CSS pixels match
within channel tolerance two; maximum observed channel error is one. There are
no excluded text or paint regions; these scenes contain no text.

A checked oversized raster refusal occurs during canvas preparation and preserves
the installed frame, drawable and all rendered pixels. Recovery replaces the
canvas and retires the old drawable. An independent pin remains drawable after
the original engine/frame/mirror/document close; the final drawable close refuses
further C gradient access. Opaque and translucent raw-pixel readback tests and the
existing input-widget regression also pass (four JUnit test methods overall).
Production Java compilation, D8 and API24 audit pass. The transport is an explicit
synthetic model, with actual shared C CSS/layout/frame/JNI and Android graphics;
this is not a compiled Lean application or device run.

Initial gradient images swapped red and blue. The failure is retained and was
fixed at the validated bitmap storage boundary, without changing C interpolation.
The independent upload correction was subsequently tested against current live
interfaces and promoted separately; this canvas/root renderer was not promoted.

Receipt `css-android-canvas-v1/receipt.json`, SHA-256
`f7106ef3058ce1d72f31f2306127352f8fd9bfb0fc0e182acfa925f2c1b62388`,
binds the source, browser images, native graphics results and refusal/lifetime
checks. Android's forced vertical document scroller and computed-overflow clipping
still require migration. Default unscrolled geometry/repeat is tested; background
attachment, scroll-origin behavior, fractional repeat periods and generalized
sizing remain incomplete/unverified. There is no whole-widget/plugin exception
atomicity, font parity, graphics sanitizer/leak-detection, APK, physical device,
Windows/Apple adoption or full Tailwind application parity claim. Root producer
activation, all reader/host adoption and the original 81 diagnostics remain open.

### Android two-axis overflow candidate, 2026-11-18 — visual gate remains failed

`/home/ubuntu/.cache/lakeport/tasks/css-android-overflow-v1` extends the staged
canvas renderer. C-owned used overflow controls per-axis clipping and
user-scroll admission. Root horizontal/vertical wrappers support both viewport
axes while the fixed overlay remains separate. Hidden overflow permits checked
programmatic offsets, refuses direct touch scrolling, and does not draw native
scrollbars. Auto/scroll retain the native scrollbar behavior.

Both-axis element wrappers constrain the horizontal viewport and keep their
content attached. The earlier construction detached its old content box after
inserting it into the new wrapper, removing that content again; this is corrected
in the staged candidate. Scroll restoration runs after measurement, suppresses
restoration callbacks, and checks that pending native inputs still match the
frame's captured inputs. A newer gesture is preserved until the next C frame
consumes it. Source identity guards remain enforced.

Six native-graphics JUnit test methods pass. Twenty browser cases each cover
initial, viewport-scroll and BODY-scroll states, asserting exact native/C
viewport and element offsets in all 60 states. Additional assertions cover
hidden touch/bar refusal, positive auto touch admission, stale-source refusal,
late input preservation and prior C-frame immutability. The previous canvas,
pin, resource-refusal, pixel-upload and input-state tests also run. Production
Java compilation, D8 and API24 audit pass. C/JNI sources are byte-identical to the
preceding staged canvas snapshot; its source-bound compiled binary is retained.
This remains native Skia on Robolectric SDK28 with explicit synthetic transport.

The first fixture declared mirror generation4 while its synthetic session still
declared generation0, correctly preventing restoration. That failure is retained.
New overflow fixtures now author a coherent canonical packet with the session's
epoch and copy its accepted header metadata into the fixture session, explicitly
asserting source identity. The production guard was not relaxed. The inherited
older input-state test is not treated as a new positive source-guard proof.

Full overflow-image parity remains FAILED:46 of60 images match within tolerance
two, while14 images contain10,060 pixels over tolerance. All remaining differences
are confined to native auto-scrollbar edge regions. No pixels are excluded or
masked to report success. Hidden-overflow scrollbar differences were corrected;
auto scrollbars retain their platform behavior. The separate ten canvas scenes
still match across all full images. This receipt does not establish Android
scrollbar/browser visual parity.

Receipt `css-android-overflow-v1/receipt.json`, SHA-256
`12eee0d5a7836f763f27fab00ffdb2fd540856cf2b2c9714e37a42bfcc0739e5`,
binds sources, fresh compilation outputs, retained failures, images and results.
No live Renderer/C/header/JNI changes were promoted. Physical input/fling,
dynamic in-flight fling changes, per-axis nested chaining, saved-scroll clamp
normalization, complete scroll-event semantics, rounded/bordered/fractional
clipping and hit conformance remain open. There is no actual Lean app, APK,
physical device, graphics sanitizer/leak-detection or font parity claim. Other
targets, root reader/writer activation, the original81 diagnostics and broad
Tailwind application parity remain required work.


The subsequent independent `css-android-scroll-wrapper-v1` promotion repairs
live wrapper attachment order and horizontal viewport sizing, with a registered
3/3 widget result and Java/D8/API24 checks. It does not activate this root or
used-overflow candidate. Earlier statements that the live renderer was unchanged
refer to their historical source snapshots; current renderer hash begins
`f56a543f`. See doc213 and that task's receipt for the bounded change.


### Windows Direct2D painter candidate (2026-11-18; not promoted)

`css-windows-root-paint-v1` composes the shared root/canvas/used-overflow
candidate with a fresh current canonical wire/DTO and Windows painter snapshot.
`LpwPaintCtx.frame` borrows a frame retained by the caller for the entire paint;
its document must match that frame. Canonical attributes come from the pinned
frame mirror. The painter consumes `lp_native_frame_canvas` and used-overflow
accessors, with no private CSS query/parser. Canvas source backgrounds are
suppressed on their ordinary boxes, preserving other box painting. Canvas
opacity/transform follow the shared projection; gradient rasterization stays in
C, uses target DPI, and Direct2D repeats the HTML-positioned tile.

Actual Windows MSVC C11/C++17 plain and AddressSanitizer runs each match70 full
browser images at1x and70 at2x (38,400,000 device pixels total per run), with
zero pixels over tolerance2 and maximum channel error1. These are20 overflow
cases at3 scroll states and10 canvas scenes including source opacity/transform.
The previous live painter, with only a bool-return test adapter, fails53/70
1x comparisons (5,457,952 pixels over tolerance2). References are the retained
Chrome156 DPR2 images;1x uses exact2x2 BOX downsampling and2x compares directly.
No pixels are masked or excluded.

A5000x5000 gradient is explicitly refused before clearing; the existing pixels
remain byte-identical. A mismatched frame/document is likewise refused without
pixel mutation. Strict Windows Clang renderer compilation with warnings as
errors passes. Executable imports confirm ASan in its run; downloaded executable
and strict-object hashes match target manifests. There is no UBSan or leak
pass. Eighteen additional images per run use two copied culling styles with the
simple child fixture, not the retained culling browser tree; they are inventoried
as unclassified and excluded from conformance counts, not from image comparison.

The scene function returns false for input/canvas preflight refusal; true does
not certify later paint allocations, and callers still check EndDraw. Complete
scene resource atomicity remains open. Both Windows host callsites still need
frame wiring/refusal handling and wheel admission must respect used overflow.
No host/HMR source was changed. Transformed single-axis, rounded/bordered/
fractional clipping, arbitrary canvas background geometry, live HWND/physical
input, native-view plugins, text/font and actual Lean application parity remain
gates. Geometry callbacks and the canonical model fixture are synthetic.

Receipt `css-windows-root-paint-v1/receipt.json`, SHA-256
`71d2c448ddce24009ff0e3b50d74cec7939174f2ee2a053eb301c86a7fd5db50`, binds source snapshots, all compared
images, retained failures, binaries/imports and target output manifests.
Candidate painter `c20370f67a9d604dfbb13e1f9f29a21549543f3d41cc2bf71b95a3ab979c5065` and header
`026f5301deed64ce334f99b33f22a2545ce8d8ca135a6e50740f9b8f7e5a647d` remain task-only. Live native
C/header/layout/Windows painter and sharedCLI are unchanged. All-reader/root
producer adoption, original81 diagnostics and broad Tailwind parity remain open.
