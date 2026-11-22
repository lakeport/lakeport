# 214 — Pre-release unfreeze and core redesign

Authority: Russell, 2026-11-16. Status: implementation in progress; no completion claim.

Before 1.0 no Lakeport interface is frozen. This supersedes interface freezes,
no-host-edit restrictions and compatibility requirements in earlier implementation
and decision documents. Historical receipts identify historical subjects only;
retain their bytes and paths. Kernel-checked statements, memory/bounds safety,
admission/lifetime guarantees and proved/trusted/unknown/failed distinctions remain
requirements. Re-prove affected statements without weakening them. There are no
external installed Lakeport clients requiring old interface compatibility.

## Audit method and scope

Read architecture, roadmap, counsel, 128, 134, 136, 213 and the website contributor
guide. Source audit covers packages, examples and implementation documents for
freeze/prohibition, workaround/fallback, truncation/slice/take and fixed capacities.
Initial raw search: 3,707 matches, including historical campaign copies, stored in
`/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/audit.txt`.
Search matches are candidates, not 3,707 confirmed defects. Historical copies,
UTF-8-safe bounded diagnostic displays, parser bounds and explicit refusal limits
must be distinguished from silent loss. Audit closure remains open until every
candidate is classified; the list below is the dependency map, not an exhaustive
completion receipt.

## Dependency order and deletion ledger

| Order / subject and root cause | Redesign and deletion | Obligations and acceptance |
| --- | --- | --- |
| 0: milestone governance; current doctor/build imports historical source/doc pins (`Toolchain`, packager pin arrays, `VerifyStage3b`, `Mcp/Inspect`) | Separate historical receipt replay from current artifact validation. Remove markdown hash prerequisites and current-source freeze enforcement; produce hashes from actual new build inputs. Never rewrite accepted receipts. | Tampered executable/native dependency rejection stays required. Doc-only edits must not fail doctor; changed code invalidates affected evidence. |
| 1: `Core/View`, `StyledView`, TSX, host view mirrors only represent text/button/input/group | Replace leaf-specific semantic model with element kind + typed properties + children + event bindings. Text remains content, keyed children retain owner/lifetime identity. Any element accepts events; buttons own ordinary children. Delete leaf-only restrictions and all framework/example/template hit overlays. | Re-establish `map_keys`, `keyed_unique`, checked-tree exactness, styled erase/check validity, producer/view-plan and host-diff refinement statements. Test nested icon buttons, clickable containers, keyed reorder, disabled admission and accessibility. Compile every pattern-match consumer. |
| 1a: events limited to press/edit; drag/drop named-message tunnel | Typed event sum: pointer (id, kind, phase, coordinates, buttons, pressure), keyboard (key/code/modifiers/repeat), focus/blur and scroll; touch contacts and pan/pinch/swipe recognizers with explicit cancellation. Keep private typed handlers inside Lean; captures carry node serials and validated payloads, never host closures. Replace press-only handler lookup and ad hoc drag/drop transport. | Decode/encode round trips; payload-kind/binding match, owner/epoch admission, disposed/stale rejection and enabled-state guards. Trace web/native focus, pointer cancellation, keyboard, scroll and gestures; unsupported capability must fail explicitly. |
| 1b: `NodeStyle.dataAttrs` carries img/svg/native/input disabled/router/FLIP semantics | Typed element variants for image and SVG tree, native view ID and typed props, input state, router location and animation identity/options. Generic data attributes remain user styling data only. Semantic properties travel in the element wire, not LPST. Delete `data-lp-*` interpretation and full-table URL scans. Maintain animation registry from patches, measure only participating nodes. | Typed property round trips, malformed SVG/property rejection, disabled behavior, router query/hash and FLIP identity/reorder tests. No animation means no geometry walk. Unsupported native view is an explicit diagnostic. |
| 2: LP2 shim global context/buffers/abandoned slots; fixed 64 KiB ingress | Opaque per-instance C handle with owned context, token, buffers and lifecycle. Checked allocation/reserve and size_t-to-wire conversions; explicit capacity failure with no partial install. Update all callers together and delete singleton ABI. | Re-establish preflight soundness, result projections, lifecycle/token/reentry/terminal/RC invariants. ASan/UBSan malformed-frame, memory growth, multi-instance isolation, disposal and UAF mutants; Wasm bounds tests. Trusted C allocation/runtime remains inventoried. |
| 2a: effect and transport body slicing (`boot`, `lpst`, sockets/native bridges), fixed codec limits | Length-delimited dynamic payloads bounded by explicit configured admission limits; typed too-large error before any truncation. No silent slicing/chunk loss; streaming only with a specified state machine. Delete truncate helpers and success-on-shortened-body paths. | Boundary tests below/at/above former 64k threshold, Unicode and binary fidelity, cancellation/late replies and no partial success. Keep explicit rejection bounds and distinguish trace display elision. |
| 2b: `Url.parseUrl` returns only path route | Location contains typed route plus losslessly retained query and fragment; codec laws cover location serialization. Delete implicit query/hash dropping from parseUrl and migrate route consumers. | Preserve existing decimal/segment laws; establish location round trip including empty/repeated query fields, percent escapes, hash routes and fragments; router/back/deep-link examples. |
| Queued 1c: router props omit document/window title, forcing site post-build route metadata | Add Lean-authored optional title to typed router props; publish the same accepted title through web navigation, SSG and native title adapters. Delete framework-side alternate title sources; website owner later removes its route-title post-build workaround. | Navigation/back/direct-load/SSG title agreement, Unicode/escaping, transactional rejection and every host's field decoder; re-establish affected property/codec/refinement laws. See queued tranche below; not implemented or verified. |
| Queued 1d: no semantic link, forcing navigation buttons and losing browser link behavior | Add typed child-bearing link content and href/target/rel semantics. Web emits real anchors; ordinary eligible route activation uses Lean handlers, while modified/middle/external activation retains browser behavior. Native hosts expose link accessibility and platform activation. | Real href in SSG, plain client navigation, modifier/middle/new-tab/copy-address/external behavior, keyboard activation, native admission, and preserved element/diff laws. See queued tranche below; not implemented or verified. |
| 3: APK, iOS and desktop synthetic C bridges mutate StyledApp slots 13/14 and assume 17 object fields | All packagers consume the compiler-generated Lean application root already produced by Build.stepRootModule. Remove synthesized record cloning, mangled app-global access and manual epoch constructor allocation. Missing emitted root is a build error. | Generated root config exactness and create/step equivalence; build every host; field reordering must require no C edits. RC/initializer gates remain. |
| 4: Wire2/LPST state machines independently implemented in JS/C/Java/Swift/C++ | Lean owns checked semantic views, diff, physical-write policy, capture and session admission. One shared C11 host codec/mirror validates physical delivery and supplies every host with owned typed props; it is trusted execution with conformance tests, not a kernel proof. Keep browser CSS in browser. One shared C11 native style/layout engine behind a narrow measurement interface; migrate native hosts after CSS ownership handoff. Delete duplicate decoders/mirrors/native layout after conformance. | Lean mirror/patch refinement and transactional failure; cross-host identical traces. C engine is trusted, tested with sanitizers and shared vectors, never called proved. Preserve native text, IME, accessibility and platform measurements. Canonical drag state replaces drag-over/drop-over drift. |
| 5: workstation paths, internal SSH defaults and spec hashes in Toolchain/build scripts | Discover repo/package resources, Lean via configured toolchain/PATH, EMSDK via explicit config, caches via user cache root; remote targets explicitly configured. No implicit SSH destination. Separate historical verifier paths from build discovery. | Clean-user relocation and doc-edit doctor tests; missing dependency produces actionable failure. Preserve supply-chain validation of actual binaries. |
| 5a: native fixture packaging (`IosPackager`; audit Linux current path before assuming still present) | Production commands require actual SDK/archive/headers and runtime. Delete fixture fallback branches and strict-flag opt-ins; explicit test fixtures live only in test commands. | Missing iOS archive/GTK headers must fail before publishing artifact/receipt; inspect linked symbols and real runtime modes. |
| 6: additive specializations retain earlier frozen consumer/session/signal models; legacy adapters and pin receipts | Audit `Session2/Legacy`, specialized render/entry wrappers, Signal reference/runtime and protocol status tables. Keep independent reference oracle and real refinements; merge duplicate production paths whose only purpose was an old freeze. Remove stale prohibitions in current docs. | Re-run transaction atomicity, dynamic dependencies, disposal, producer/session and supervisor admission/activation proofs. A legacy name alone is not evidence an adapter can be removed. |
| 6a: bounded operational mechanisms and open runtime gates | Inventory fuel, queue/node/token caps, codec limits, fixed arrays, CSS/UTF-8 lengths and packager fallbacks. Checked refusal remains legal; silent elision and stub success do not. Track S3b heap retention separately. | No weakened theorem statements; distinguish unknown long-session retention, unsupported platform rendering and failed strict Tailwind coverage from passes. |
| 6b: `Session2.Spec` fixes internal handler, field and command types to `Term`; Consumer/StyledApp then encode/decode their own already-mounted handlers | Parameterize Spec, Ready/State and Entry2 context by actual event/field/command types; retain typed values inside Lean. Captures carry serials and typed event data; host props already erase private handlers/fields. Delete required handler/field codecs, Legacy route round trips and unreachable mapped-view refusals. Keep one actual producer/session path. | Generalize and re-prove every existing session, command-image, admission, byte-trace, resource and Entry2 law. The original Term specialization must recover prior statements. Old generic Consumer publication/trace guarantees must hold without invented serialization premises. Rebuild all consumers and actual apps; preserve checkpoint receipts before changes. |

## Public ABI naming and old implementation retirement

Russell also requested the findings of
[the LP2 discussion](<t3-thread://v2/0beac7fb-0532-49ef-9252-fbc5454b06e4/730c2999-fd6b-46b1-a4da-2d6bb76bb75d>).
`lp2_*` is a development iteration prefix; the earlier `lp_*` renderer lives in
`packages/lakeport-web/host/renderer_host.c`. Neither prefix is a release
compatibility requirement. The redesigned per-instance boundary will use one
`lp_*` public surface, with explicit ABI and wire-schema identifiers. Do not add
`lp3_*`, alias wrappers, or two active implementations to preserve this history.
Migrate export lists, C adapters/JNI, Swift/Java/C++ bindings, Wasm loader,
packagers and live tests together; retire the superseded production renderer and
LP2 singleton implementation. Archive subjects/receipts keep their historical
names. Audit internal `Entry2`, `Session2`, `Wire2` names separately: consolidate
actual duplicate production paths, without renaming independent reference models
merely for spelling. Acceptance includes no active caller of retired exports,
wrong-version rejection, two-instance isolation and the existing lifecycle,
token, memory-safety and Lean correspondence gates on the new public surface.

## CSS thread interface and ownership

Do not edit CssParser, LPCS encoding/cascade or native style engines concurrently
with the work in 213. Element work changes semantic properties, not selector,
registration, media or declaration encoding. Proposed shared native engine input:
validated node IDs, parent/ordered children, tag, class list, user data attributes,
inline variables, enabled/focus/hover/active/drag states, viewport/media environment
and immutable decoded stylesheet. Output: computed style, layout boxes, invalidation
and explicit unsupported diagnostics. Host callbacks measure text and apply native
widget/paint/accessibility operations. No host-specific event spelling belongs in
cascade. This is a proposed migration interface, not a frozen ABI; implement only
after coordinating ownership. Browser retains native CSS/layout under D13.

CSS-owner coordination,2026-11-17: reuse the existing C
`lpcss_cascade_compute` (`LpStyleQueryNode` to `LpComputedStyle`) and
`lp_styled_doc_build_and_layout` implementation seams. Current headers are not
yet a portable ABI: they retain legacy presentation pointers and Pango/Cairo
measurement dependencies, and whole-document build lacks checked failure output.
The semantic owner owns canonical ElementProps/presentation and its read-only
length-bearing projection; the CSS owner owns projection consumption, C algorithm
and measurement-callback extraction. No LPST replacement/second style store is
needed. Further Java/Swift/Windows cascade/layout port work is held while that
interface is coordinated; existing work is preserved at pinned checkpoints.
Mac remains deferred for unfreeze integration. Details and lifetime/failure
obligations are in
`/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/style-core-design/CSS-BOUNDARY.md`.

## Execution and evidence

Keep owned outputs and TMPDIR under the disk-backed task directory above; preserve
existing shared compile lock identities. No bare-metal access, VM resource changes,
website edits, unrelated reverts or commits. Stabilize core interfaces before
considering independent module delegation.

Each completed tranche records source hashes, commands, theorem/axiom checks,
results and remaining gates. Run `lakeport test`, relevant existing suites, Chat
compiled-Lean Wasm and Linux headless PNG interaction loop. Apple is explicitly deferred by Russell for this tranche; retain its migration
and verification as unknown and do not access macOS. Use actual Android
builds/device tests and the device tools where available. A build/nonempty image alone does not
establish behavior or visual parity. Current overall redesign status: **unknown /
incomplete**. The historical 213 results are context, not validation of this work.

## Progress receipt — initial packager deletion

Removed synthetic C StyledApp record cloning from Android, iOS and desktop
packagers. All now require a compiler-emitted Lean root with create/step exports;
Build.stepRootModule already sets hostEpoch/nodeCapacity by field name. Android's
implicit demo C root is removed. Apple's emitted shell no longer compiles fixture
C when archives are missing, and missing/incorrect runtime metadata is an error.
Native dependency pins are still enforced; their replacement and portable discovery
remain open work, not completed by this deletion.

The CLI compiles after these changes. Direct web runtime suites: 50 passed,
4 skipped, 0 failed (54 tests); this is existing-host regression evidence only.
The new negative native packaging test passes on the public packager functions;
full `lakeport test` passes **28/28**, including the new native packaging
rejection, external consumer compilation/negative cases and MCP end-to-end tests.
Chat builds pass for web (4,018,326-byte compiled Lean Wasm; nine SSG routes),
Linux and Android (13,362,657-byte APK). A Node smoke executes that real Wasm,
initializes 1,230 mirror nodes and dispatches the inspector press (1,302 nodes
afterward). This is execution under Node, not browser interaction evidence.
Linux headless rendering produces initial and inspector PNGs at 1280×800;
inspection confirms the inspector opens. Before/after baseline PNG pixels differ,
so no exact image parity is claimed. No Android install/device execution was run.

Logs, source hashes and PNGs are in the task directory. `test.log` also preserves
one historical failed gate, `S3b-heap-live-160-equals-40`; 28 passing tests do not
turn that gate into a pass. The current redesign's long-session retention remains
unverified.

Russell subsequently deferred macOS access. One completed read-only SSH check
reported Xcode 26.6 (17F113); no files were synced or changed on macos-vm and no
Apple build/device run was started. Further Apple runtime verification is deferred
and remains unknown. Local Apple packager compilation is not Apple target evidence.
The typed element tree, public lp_* migration and remaining ledger entries are
still incomplete. No overall unfreeze completion or platform parity is claimed.

## Router implementation handoff interface

The router rewrite is independent of the element wire. `UrlCodec.parseUrl` will
return `Option (Location Route)`, with fields `route : Route`, `query : Option
String`, `fragment : Option String`. Preserve absent versus present-empty suffixes,
ordering, repeated query keys and encoded bytes. These suffixes are opaque URL
components, not data attributes. Framework navigation state must retain the
location; applications may explicitly project `.route` for business decisions.
Do not keep an old parseUrl path that silently discards suffixes or introduce a
parallel legacy parser. `LawfulUrlCodec.ofSegments_toSegments` and decimal codec
statements remain unchanged; add location laws with explicit well-formed path
assumptions if necessary rather than strengthening hidden assumptions. Migrate
router consumers together. No CSS, host, or website edits belong to this handoff.

## Typed element wire integration interface

The active Reply2 stream uses `0x261a` createElement and `0x261b` setElement,
with numbers `[id]` and one JSON text from `LakeportWeb/Element/Wire.lean`.
Its closed positional schema is `[content,label,enabled,subscriptions,router,flip]`.
`router` is null or `[url,canGoBack]`; `flip` is null or
`[identity,durationMsDecimalString,easing]`. Content is a typed tagged array.
Nat/Int values in semantic/native payloads use decimal strings to avoid host
number precision loss. This is serialization of typed semantic properties, not
interpretation of user data attributes. Foreign decoding remains trusted and must
be tested against compiled-Lean outputs; the wire codec is not a JSON library
proof. SVG and image/native properties no longer belong in LPST style records.
The runtime closure must have zero Lean.* imports.

### Raw record correction: typed values before physical framing

Do not preserve the flat Raw.Record shape by encoding huge logical values into
binary-Nat/character-list Terms or one UInt32 word per byte. That adds expensive
representations just to satisfy an obsolete interface. Raw.Record will carry an
optional typed `Signals.Term` payload. Pure opRecord/parseOp round trips then
operate on that value directly, preserving their unconditional statements.
Physical Raw encoding/decoding uses the existing bounded DataCodec Term codec,
with explicit byte/depth/width refusal and its existing round-trip guarantees.
String/Nat/Int remain primitive Terms. Raw frame version 2 adds a payload flag
after each record's text table; flag 1 adds a byte-length word and the encoded
Term, flag 0 adds no payload. All live hosts migrate together; no alias reader or
historical-format fallback is needed. The old records/receipts remain historical.
This supersedes both the interim JSON-property and byte-word sketches above.

### Element property validity and node matching

Subscription uniqueness belongs in `ElementBindings` itself, not in an optional
runtime convention. It now stores the handler list with a kernel-checked unique-
kind proof; untrusted decoding uses `ElementBindings.check`. Typed `ElementProps`
therefore cannot hold duplicate subscriptions. This restores arbitrary well-typed
same-kind property-update guarantees without adding a new validity hypothesis.
Reconciliation kind must include the element content category (container, button,
input, image, SVG, native view), rather than giving every content kind number 4.
A container-to-image transition then replaces the node and disposes its children;
it is not an unsafe same-kind setter. Preserve `propsDiff_success` rather than
weakening it to tolerate this mismatch. Disabled state and changed handlers remain
ordinary same-kind property updates, with committed-generation admission.

### Per-instance C boundary implementation contract

The replacement public header is `host/lakeport.h`, implementation
`host/lakeport_runtime.c`, with one `lp_*` surface. `lp_open()` allocates a
nonzero UInt32 handle; an exhausted handle space or allocation failure returns
zero. A registry validates handles before dereferencing storage and never reuses
IDs, so a released handle cannot address a later instance. Each instance owns
its lifecycle, context, token, packet and dynamically allocated buffers.
`lp_reserve(handle, inputCap, publicCap, heldCap)` checks UInt32 sizes and
allocations before changing any buffer; failure preserves the prior instance.
Successful reserve invalidates the previous packet. There is no implicit
64-KiB limit. Wire encoding still rejects its explicit admission limits.

All instance operations take the handle. Buffer getters return `uintptr_t`,
which preserves native 64-bit pointers and is a Wasm32 offset in browser builds.
The shared Lean/module initializer runs once per process; app create runs once
per instance. Reentry retires only the affected instance. Existing token,
copy-before-install, terminal and ownership rules are re-established; Raw v2
refusal frames require 56 bytes. `lp_dispose` releases the live Lean context;
`lp_release` releases C-owned storage for a disposed, failed or retired instance.
After a terminal/trapped runtime boundary, quarantined Lean references are not
read or released. Any resulting retention remains an explicit open runtime gate.

Migrate current web/Linux/Android callers and packagers together. Apple runtime
migration and verification are deferred at Russell's request; do not access or
change the Mac VM, and do not claim Apple passes for the changed interface.
Keep accepted historical fixtures and receipts unchanged; production has no
singleton alias or second ABI fallback.

### Further root causes found during integration

Current builds consumed historical framework `.olean` files and a precompiled
archive. Rebuilding only an application could therefore miss changed Core/Host
definitions. The current closure builder must compile the repository dependency
graph, record source/compiler/object/archive hashes, and validate those inputs
before use. Incremental progress files are caches, not accepted receipts.

The Wasm linker also generated `__wrap_lean_string_data` solely to avoid changing
a runtime archive. Its underlying `string_to_list_core` initializes `List.nil`
with the wrong boxing function on Wasm32. Rebuild an owned runtime archive from
corrected source and delete the wrapper and link flag. Read-copy shared inputs;
do not mutate the active toolchain or accepted archives.

The reference Consumer's unused schema-1 `commandDTO` field pulls the retired
wire/session implementation into production composition. Separate independent
consumer invariants from transport and remove that dependency. Retain and
re-establish the actual reference/model guarantees against the canonical format;
do not create a second production codec or weaken app/reference disjointness.

Native C effects have both C-string and `_span` entry points, plus an HTTP-only
span branch, because earlier interfaces could not carry NUL or complete bodies.
Replace them with one length-aware response API, migrate callers and plugin
callbacks, and delete the special transport branch. Retain HTTP cancellation and
queue bounds as explicit state-machine guarantees, independent of text storage.
Native non-HTTP events must not silently shorten their successful payloads.

Keyboard submit/hotkey `data-submit`/`data-hotkey` routing and native click hit
testing restricted to button kinds are further press/edit-era workarounds.
Applications should bind typed keyboard events to their actual input/container
and decide which key activates an action. Native event admission must use the
current subscription, enabled state and generation on any element. Delete DOM
searches for a surrogate button. Pointer cancellation remains explicit input.

Native semantic drawing must read the mounted node directly. A temporary
adapter looked up a style pointer by scanning every mounted node and translated
old `lp-*` attribute names back to typed SVG/image properties. That adapter is
deleted; drawing now resolves node identity directly and uses property names.
Move the remaining native codec/mirror state to the shared host implementation,
with typed semantic input to the C11 native style/layout engine as described
above. Do not route semantic properties back through style records.

### Current evidence checkpoint

These are scoped results, not a framework completion receipt:

- Host pure closure: 30 entries and 468 theorem axiom checks passed.
- Session2: 70 source modules, 311 theorem axiom checks and typed event delivery,
  stale/disabled/refusal runtime checks passed.
- Entry2/StyledRoot: 20 Entry2 modules and 198 theorem checks passed against
  supplied dependency caches. Full source closure still needs the reference
  Consumer/schema-1 dependency and unsupported-event mapping resolved.
- Web typed/coordinator/hydration/HMR checks: 39 passed, four real-Wasm checks
  skipped pending fresh application builds; media/plugin fixture migration adds
  19 passing synthetic checks. These do not certify compiled Lean execution.
- Per-instance C boundary plain/ASan/UBSan checks pass, including failed
  reservations at each allocation, stale handles/tokens and independent disposal.
  C preflight now enforces the same physical wire bound as Lean.
- Android real HTTP read/codec regression preserves a UTF-8 body beyond 64 KiB
  and explicitly rejects oversize data. Full Android source compiles with
  warnings as errors. Typed wire/renderer integration and device checks are open.
- Native semantic property testing caught a wrong collection representation and
  fixed integer storage cap. Direct Term decoding now accepts the correct native
  property list; a 1,600-bit integer round trip passes with sanitizers.

Fresh Chat web/Linux/Android builds and real interactions remain required. Apple
is deferred. Long-session retention and foreign-runtime conformance retain their
existing failed/unknown gates. No commits have been made.

### Current-source runtime and consumer integration

The obsolete schema-1 Consumer dependency was replaced by a pure reference
Consumer carrying the same accepted-state, noncommit and simulation guarantees.
A fresh repository-only build checks 167 modules and 231 theorem axiom reports.
The current native/Wasm artifact build checks 165 modules; the production runtime
archive exports the 161-module Entry2.Root dependency graph. The four Style SDK
modules remain application-compiled sources, avoiding duplicate archive/SDK
definitions. Full proof-build and runtime-base receipts are separate artifacts.

An application build exposed a second stale-interface workaround: Toolchain
copied the module base once into each task and never noticed changed framework
inputs. It now reads the configured module directory directly. Application and
shared compiler cache keys include the actual base file hashes. Application
module paths precede the base; explicit duplicate-module rejection still prevents
application shadowing. The closure builder removes empty obsolete namespace
directories as well as obsolete modules. No stale accepted archive is used to
make source compilation pass.

Fresh all-17 native event vectors now use the same explicit generation and serial
values as Lean. The previous native receipt compared swapped argument values,
which hid a reversed field order. Canonical capture words are generation, serial;
current C vectors and plain/ASan/UBSan checks pass. The subsequent native runtime
and WebSocket sanitizer suite passes. These are codec/runtime fixtures; actual
Chat rendering and interaction remain open until executed.

Router sheets/drawers subscribe to typed keyDown on their container. Application
code decides whether Escape closes them. Retired data-hotkey and data-submit
attributes are diagnosed, and the corresponding host button searches are gone.
Linux layout no longer extracts URL/back state from style attributes; its host
reads the mounted element router properties directly. CSS resolution algorithms
are unchanged by this removal.

Lean split modules additionally require `.olean.server`, `.olean.private`, `.ir`
and `.ir.sig` artifacts. Fresh app compilation exposed that the runtime export
and shared application compiler cache omitted them. Both builders now inventory
and transfer the complete artifact set for `module` sources; old-style modules
keep their actual single-olean output. Missing companions force recompilation,
never an empty-file substitute. A fresh runtime-base generation is in progress;
the earlier base export is superseded and must not be used for consumer claims.

Native semantic strings now preserve byte lengths through direct Term decoding
and mirror cloning, including embedded NUL and supplementary Unicode. The
regression passes plain/ASan/UBSan checks. C-string drawing/platform consumers
still require separate fidelity auditing; this does not establish all native text
or property API conformance.

The current native runtime no longer needs low addresses: Linux packaging drops
`-fno-pie`/`-no-pie` and links PIE with native-width pointers. Actual Chat PIE
execution is required before treating this gate as passed. The older standalone
32-bit-buffer-address rationale is removed from the application build script.

The WebSocket host adapter also retained old 64 KiB message admission and silently
shortened close reasons. Messages now use actual effect-codec admission; an
oversize close reason reports `close_reason_too_large` with code 1009. Existing
effect/HMR tests plus 100,001-byte text/binary, NUL and non-BMP regressions pass
13/13. Native queue/backpressure limits remain explicit refusals. This does not
prove browser/OS networking retention or remove duplicated transport state
machines across platforms; that consolidation remains required.

MCP unit tests had assumed an already compiled Workspace Board in the shared
checkout. They now copy example sources into their disk-backed test directory
and compile before checking proof/reachability evidence. Prior failure of the
read-only stale-example assertion remains a failed test run; changing the setup
does not count as a pass until rerun.

### Shared native string and Android adapter contract

The C11 wire/mirror core owns semantic byte spans as well as structural Term
properties. `LpReplyOp` and `LpMirrorNode` carry `label_len`, `value_len`, and
`error_len` (`size_t` byte counts) alongside their owned UTF-8 pointers; null
optional errors remain distinct from present-empty strings. All decoders, clone
paths, install/set/remove/reset and JNI projections preserve those spans. This
replaces C-string copies that discarded bytes after an embedded NUL. Android
marshals with the provided lengths; it must not add another parser or a sidecar
store to recover lost data. Native drawing/property consumers remain platform
adapters over the same values, with separate rendering fidelity evidence.

Android semantic element DTOs use the shared C normalized six-field array
`[content, label, enabled, eventKinds, router, flip]`. Content and native value
arrays are those decoded by the C core/element.mjs. Java view adapters consume
these already checked DTOs; they do not validate/reimplement Raw2 or mirror
state. UI/plugin factories accept typed portable native properties, replacing
JSONObject/string attribute tunneling. Protocol/JNI/session ownership and UI/
plugin adapter ownership can proceed independently against this contract.

Shared C integration now additionally requires `lp_mirror_clone(out, src, err,
err_cap)` and `lp_mirror_install_reply(mirror, reply, reset, err, err_cap)`.
Inputs/outputs are initialized owned mirrors; failure preserves the destination
exactly. Installation clones or creates a scratch mirror in C, applies the whole
reply and swaps only on success. JNI replay of C mirror nodes into reconstructed
operations is deleted. Clone covers spans, typed elements, styles and children.

Reply2 decoding exposes complete owned metadata and app-info DTOs, including
diagnostic subject `oldLive` with decoded `output_code` and app descriptor bytes.
The C decoder validates exact canonical metadata prefix, category/disposition/
subject fields and packed standalone DataCode; Java only marshals checked
values. Standalone diagnostic DataCode is not constrained by the unrelated
32-depth effect codec. Parsing/freeing and JNI projection must bound allocation
and avoid unbounded native recursion for deeply nested admitted code. Malformed
metadata cannot install a prefix of an otherwise valid reply.

### Executed integration checkpoint, 2026-11-17

`lakeport test` passes 34/34 after actual source compilation. The remaining
Workspace route-only compatibility projection is deleted; its three route
theorem statements have exactly that definition unfolded, preserving the same
propositions. Framework StyledView.map replaces the example's old four-constructor
mapper, retaining all typed subscriptions and child legality.

Fresh Chat web and Linux builds succeed using the current 161-module runtime
base, and current SDK/project sources. Web Wasm is 4,092,266 bytes (gzip699,654);
real compiled Lean initializes1,518nodes, processes a typed click, ignores a typed
nonactivation key without commit and closes the inspector on typed Escape.
Linux produces and visibly renders the real app through the headless PNG loop.
Its ELF is PIE. Layout tests pass207/207, preserving all original204 assertions
after migrating SVG fixture inputs and adding child-bearing button checks.

Actual execution caught and fixed the native public reply decoder's old op-tag
range, output executable permissions and pre-layout semantic geometry. Typed
SVG/image geometry and router reflection now enter the document builder before
layout; the host's corrective loop after layout is deleted. Typed button labels
remain accessibility names and children supply visible content and geometry.
The old button-text-only headless selector is replaced by subscription-aware
selection of semantic labels/text children. Its actual app interaction check is
being run; initial warning-only unmatched selection is not counted as a pass.

The web build's export audit still selected only lp2_* names. Current audits now
check exactly the current lp_* set, while historical replay selects the historical
18-export set. The build no longer compares current runtime source bytes against
a second historical browser2 copy; verified source-to-dist copying and actual
export/provenance checks remain. The unused string-data wrapper link option and
filter are removed at their source.

Android typed UI/plugin source closure compiles with warnings as errors and
passes259 integration assertions plus typed UI/event fixtures. Live JNI/current
Chat session execution is separately reported by the protocol owner; full APK/
device verification is still open. Metadata/transactional mirror integration and
current-source Android framework archive production are active work. No Apple
verification or overall cross-host/style/layout consolidation pass is claimed.

## Next root tranche: complete element payload, no LPST

The adopted direction is Core-owned `Presentation`/`NodeStyle` carried by
`ElementProps`, with a text-content leaf for styled text. The SDK authoring tree
may remain as compile-time checked construction/slot sugar; it must lower exactly
once to this complete semantic tree. Its erasure/recollection transport, mutable
style shadow, LPST encoder/decoders, and second capacity admission are deleted.
This choice retains useful authoring proofs without retaining a second runtime
representation. Legacy button authoring lowers its visible label to real text
content, rather than losing it in an accessibility-only field.

Structural lists use a canonical balanced sequence (empty/singleton/branch),
not a cons spine that turns a width into a depth limit. The helper is being
proved in isolation before changing live codecs. Strings and arbitrary authored
Nats remain exact in Core; physical byte/depth and host drag-ID bounds are
checked before install with an explicit refusal, never truncation/modulo.
`admit_fit_productive` retains its existing statement.

The proposed native consolidation uses one trusted C11 cascade/layout core with
platform text measurement, paint, widget and accessibility callbacks. Browser
CSS/layout remains browser-owned. This direction and the preceding narrow Linux
semantic-layout changes were sent to the CSS owner for interface coordination;
no shared native engine migration has yet been proved or executed. Detailed
design and theorem worklist: task `style-core-design/DESIGN.md` and
`theorem-map.tsv`. These artifacts are obligations, not completed gates.

Browser integration found a real DOM click/legacy capture mismatch despite the
manual typed-Wasm trace passing. Typed DOM events now all use elementCapture;
legacy buttons retain their own capture route. Actual browser rerun is pending.
Root application keyboard scopes replace the assumption that opening a dialog
automatically moves focus into it. Android APK linking found an obsolete JNI
export allowlist; the check now includes declared private/public native codec
methods as well as runtime methods, with an exact exported-symbol comparison.
APK/device validation is pending. Apple remains explicitly deferred by Russell.

## Current integration findings (2026-11-17, continuing)

Fresh Workspace Wasm closes old route-trap exceptions, but initially exposes
three failures: two obsolete data-lp-url assertions and one real text-admission
bug. Router assertions now inspect typed resolvedUrl in the SSG manifest; route
navigation must succeed. Semantic input admission is still open: Renderer
admission/text records omit generic ElementContent.input, so pre-hydration edits
are refused. Their original consistency/composition/identity guarantees must be
extended to semantic inputs before this gate passes. The fresh suite currently
passes 22/23, with no skips. This is separate from earlier synthetic-only passes.

Android APK packaging now passes with complete JNI exports and current generated
framework sources. Installed a verification copy under applicationId
`dev.lakeport.harborchat.unfreeze`: the original emulator application is signed
by another task key, so it was preserved. The original install attempt explicitly
failed UPDATE_INCOMPATIBLE; no uninstall/data deletion occurred. Launch and
physical text display work, but Lean text delivery is unverified/affected by the
admission bug. Physical icon tapping exposed unsubscribed descendants consuming
Android clicks; listener ownership is being corrected, with APK rerun pending.

Android activity still had static session/resolver/epoch state and explicit
killProcess on exit justified by a single-shot frozen shim. These are deleted: an
activity owns its handle, handler callbacks and haptic view, disposes even failed
starts, and releases on destruction. Device recreation/lifecycle and concurrent
plugin/platform authority remain explicit gates. The native library initializer
is process-once; that does not imply process-global app session state.

Fresh live-MCP e2e passes in isolation (241552 ms). Prior concurrent full suite
34/35 failure remains recorded, not overwritten as success. A live check transport
failure now reports that failure; it no longer silently retries as an offline
compile. Next full suite is pending after current edits.

Web nested SPA asset resolution now uses root deployment URLs; plugin modules
and Wasm configuration follow the same convention. Full query/hash forwarding is
being checked at bootstrap as well as in Lean Router. Ordinary hash fragments
are not an alternate routing protocol. Canonical completion acknowledgements
3..6 use reserved status 0 once; the compatibility retry is removed. These Lean
constructors do not express clipboard/haptic success, and no such guarantee is
claimed. Sleep Nat durations use exact BigInt chunking across bounded browser
timers instead of silently clamping to one hour. Fourteen focused effect tests
pass, including a duration beyond the browser timer range.

Presentation definitions have moved to an Init-only Core module; Style names
are aliases. The tree/wire migration and LPST deletion are still incomplete.
Balanced sequence helper is separately compiled/proved with inverse, canonical
parse, order/length and logarithmic depth bound; widths through 10000 pass. It is
not yet integrated into Structural or native collection codecs.

### Additional audit items requiring root disposition

The web KV adapter still substitutes an instance Map when persistent storage
fails or is absent. Completion-only KV/clipboard/haptic acknowledgements cannot
express an actual platform failure. Redesign typed effect results and migrate
apps/hosts rather than report durability/success from a memory substitute.
The removal of the old acknowledgement retry does not close this guarantee gap.
The Gallery's outbound-command echo simulation is now deleted: an echoed request
cannot stand for HTTP 200, persisted KV, clipboard/haptic success or timer firing.
Gallery commands are actual `EffectReq` values, imaged directly at the byte
boundary; its command echo config is removed. A fresh 33-module check passes.
The wider platform-result redesign and web memory fallback deletion remain open.

The bounded HMR action log and partial replay are deleted. A replacement now
publishes an explicit reset notice, with migration reported as unknown. Typed
state export/import and proved migration remain open; reset is not evidence of
state preservation.

Typed event platform adapters need an explicit common semantic contract: scroll
payloads carry actual offsets/deltas; touch payloads carry changed contacts;
pointer/gesture positions use logical viewport pixels; key/code meanings and
rounding must be documented and matched. Native closest-subscriber routing and
web bubbling need a shared policy and conformance cases. Codec byte vectors
alone never establish physical event fidelity. Current native/UI edits close
specific offset/contact/numeric and icon-hit failures, not this entire gate.

Current source-input closure guards correctly rejected a presentation-module
comment change during build. The failed build produced no accepted receipt or
selected base change. Next builds also hash actual C headers, compiler flags and
upstream split olean companions, and reject legacy cache-key alternatives.

## Adopted complete-element implementation boundary (schema 3)

The concrete design in task `complete-element-design/IMPLEMENTATION-INTERFACE.md`
supersedes the earlier proposal to append all of NodeStyle. No interface is
frozen by this adoption. Semantic container/text tags and input mode/placeholder
live in content; presentation contains className, ordered styleVars and user
dataAttrs only. Drag/drop roles are typed optional identifiers. StyledView becomes
CheckedView plus checked construction/slot sugar, removing the duplicate authored
tree and erase/collect pipeline. Old generic-input source and composition proofs
remain obligations of the new single input projection. The existing legacy
InputProps name must not create two label authorities; choose a distinct semantic
input record or migrate the old reference type explicitly.

Schema 3 registry: NativeValue type0, balanced Sequence type1, ElementEvent type2,
Content type3, CompleteProps type4 and ValueWrite type5. CompleteProps has nine
fields: content,label,enabled,bindings,router,flip,presentation,draggable,dropZone.
The type1 reservation conflicts with old content and is an intentional schema
switch, with no old-schema alias/parser. ValueWrite is preserve or write(value);
write is valid only for input and equals its committed value. Diff earns the
policy from observed/effective values. Metadata-only updates preserve the physical
control without setters/recreation, with exact write-footprint and composing
proofs, including creation/remount effects. A literal no_setValue lemma alone
cannot stand in for that stronger guarantee.

The canonical C prototype is isolated in task `complete-element-c-prototype`: it
passes sanitizer discrimination/allocation-failure tests but is not integrated
and has no fresh Lean schema3 correspondence receipt yet. Integration must delete
LPST, shadows, wideCaps and second admission rather than leave another live path.

The retired-schema audit inventoried 887 declarations in 40 resolved old-source
files; its semantic comparison is partial and Consumers provenance remains
unresolved. It identified substantive migration gaps: returned-candidate effective
host refinement, exhaustion-only renderer error classification, and reachable
candidate discharge for productivity. Retain those sources until equivalent or
stronger current statements are checked. Do not delete kernel guarantees merely
because the old runtime is unused. Exact worklist is in task
`retired-schema-map/theorem-map.tsv`; its source reasoning is not kernel evidence.

Current source baseline now verifies 162 runtime modules (Root2 + intermediate
Core.Presentation), with full header/flags/upstream-companion input inventories.
Fresh Workspace SSG passes23/23 with no skips. Real browser and Android search
input both reduce five forum cards to the expected single WellFormed card, and
Android direct icon taps open navigation/inspector. Android uses a separate test
applicationId. These scoped results do not close all17 physical gesture/IME,
accessibility, lifecycle, old guarantee mapping or schema3 migration gates.

GTK input testing exposed a heap-use-after-free when an edit aliases the old
value buffer; length is now captured before free. A subsequent fixture-only null
strlen on remove was corrected. The final production-body sanitizer run passes
57 captures, preserving alias/correction/removal/remount/refusal/allocation and
Unicode assertions. Scripted native CLI actions now fail when a requested target
is absent/disabled/refused, instead of emitting a plausible PNG after a no-op.

## Complete-element implementation checkpoint (2026-11-17)

The pre-schema3 integration baseline is bound by the disk-backed
`pre-release-unfreeze/schema2-baseline/receipt.json`: CLI35/35, Workspace SSG23/23,
large compiled-Wasm input preservation, inspected Linux input PNG, and scoped
Android icon/search actions. Those results do not transfer to the new source.

Core and authoring now use one CheckedView tree. The app builder directly uses
Entry2.Context and Root.stepWith, without a style context/shadow or second capacity
admission. Historical StyledRoot/LpstWire sources remain pending the theorem
migration inventory; they are no longer imported by the production umbrella/root.
Core authoring's 103-declaration audit is scoped evidence, not closure of all895
inherited worklist rows. The renderer's complete committed/physical model and
schema3 proofs have separate owners and remain integration gates until their
fresh transitive receipts are accepted.

Native C now has a shared complete-props decoder in `lakeport-host/native`, with
owned exact UTF8 spans, numeric DTOs, balanced sequences and write-policy checks.
Image dimensions are optional strings; the prototype's incorrect natural-number
shape was corrected and tested. The live native wire/mirror no longer splits or
decodes LPST, applies style patches, or clones an independent style authority.
The existing CSS query record is a derived read-only cache of complete props.
The Linux adapter explicitly refuses unsupported NUL in painter/selector strings
before installation; canonical storage preserves it. Native property values keep
span-aware delivery. This platform refusal is distinct from payload productivity.

The shared mirror now preserves actual root placement order, uses sparse hash
storage for full u32 serials, rejects cycles and invalid post-detach indices before
mutation, and removes deep subtrees iteratively. Full frame installation remains
transactional. Linux publishes its header only after canonical mirror installation
and platform preflight. Plain and ASan/UBSan checks pass, including6000-node deep
removal, max-u32 sparse IDs,10001 touch contacts, exact committed-versus-physical
input policies and77 allocation failure points. An initial partial-clone cleanup
failure is preserved as a failed log alongside the corrected run. Fresh Lean/C
schema3 golden correspondence, Android widget instrumentation and real rebuilt
applications remain unknown. Current C/Java compilation is not application proof.

The Wasm object cache is being changed to key and compile the compiler's exact
preprocessed input, including included C/header bytes, and actual driver/clang
identity. Cached object hashes are checked before reuse. This closes a source-only
cache-key gap exposed when sharing the C implementation with the browser. The
header-change/executed-Wasm/tamper regression passed: the outer C source remained
unchanged, a header edit selected a different object, the resulting Wasm returned
the new value, and corrupting the cached object was explicitly refused. Evidence:
`pre-release-unfreeze/complete-native/object-cache-test-filtered.log` and
`pre-release-unfreeze/object-cache-regression/evidence/test_compiler.json` under
the task cache. The test runner now rejects a filter matching zero tests.

The web migration must consume this canonical C decoder and mirror, not leave an
additional live JS implementation underneath the new props. Its FFI projection is
owned per runtime instance, with checked handles/tokens and no silent fallback.
Browser CSS/layout stays browser-owned. Native C11 style/layout consolidation and
CSS-owner coordination remain open. Apple/macOS execution stays deferred.

### Complete element integration checkpoint (2026-11-17)

The selected runtime closure now contains 167 fresh project modules rooted at
Entry2.Root and Style.App, with verified native and Wasm archives in
`pre-release-unfreeze/current-closure/runtime-complete-elements`. The renderer
receipt records 94 owned roots / 139 transitive modules, fourteen Host test files,
two Session2 runtime files and a 29-declaration elaborated statement/axiom audit.
`emitPresented` is the emitter used by `prepareView`; full generic committed props
and the physical value projection have separate meanings. Composing controls have
no modeled physical mutation; ordered writes, initialization, stamps and generation
accounting are proved against that actual emitter. Platform setters and IME behavior
still need actual application verification.

The shared C decoder agrees with all 65 newly generated Lean schema3 golden frames,
including the seventeen event encodings, wide native objects, large integers,
embedded NUL and complete semantic props. The browser now uses this same C mirror
and decoder through instance-owned checked projection exports. It no longer has
a second semantic Reply2/Snapshot decoder, mutable authoritative JS mirror or LPST
patch interpreter. Native properties preserve ordered duplicate assignments across
the projection. C input observations update only the independent physical value,
with accepted/birth/last-write generation checks; web and Android call this before
encoding the captured input. JNI mirror handles are validated non-reused IDs,
with close/projection synchronization. Linux now uses the same observation API.

Migrated existing regression suites remain binding. The first complete Android
fixture run executed 2,024 assertions, with four production failures (three SVG
attribute lookups and one Raw-term JNI re-encoding limit); these are failed gates,
pending correction. The web fixture migration initially passed 58/65 Node tests;
after correcting ordered native-property consumption and semantic-container
hydration cleanup, 61/65 pass. The four remaining tests require a fresh pristine
Workspace distribution and are failed prerequisites, not skips or passes.

Fresh application integration exposed SDK modules newly supplied by the runtime.
Discovery now accepts only their exact source path and hash from the runtime
receipt; an independently copied SDK source was rejected as a shadow. Obsolete
generated modules are pruned from the current graph. The compiler stages one
verified base/project module inventory because Lean resolves a package directory
from a single search root. Linux Chat is being rebuilt through that path; no
current whole-app pass is inferred from prior schema2 receipts.

Native plugin callbacks must also lose the process-global active-app authority.
Callbacks receive an opaque non-reused `LakeportPluginCall` bound to the owning
host lifetime, original request and invocation/subscription role. Completion
routes through that checked authority; one-shot settlement consumes it and
unsubscribe/disposal revokes subscriptions. Equal wire request IDs in two apps
are independent. Close synchronizes with lookup/enqueue before freeing the app.
Native SVG/view reads pass their actual app/props through the rendering call chain.
The concrete implementation contract is
`pre-release-unfreeze/plugin-instances/INTERFACE.md` in the task cache. Global
plugin definitions can remain, but mutable response/subscription routing cannot
use an active-app singleton. This is a required integration gate, not a pass.

### Executed integration checkpoint (2026-11-17, subsequent runs)

`final-cli-all-current/run.log` records **37/37** current `lakeport test` checks,
including the real-Wasm SSG checks and MCP stdio/live-dev-server integration.
Earlier 35/37 and targeted MCP failures remain in their original logs. The
selected 167-module closure was refreshed after the old-domain bridge changed
`Session2.Legacy`; APK admission correctly refused its stale predecessor rather
than bypassing the source check. `complete-elements-legacy-verify.log` records
the refreshed verification. The preceding accepted receipt and 841 artifacts
are copied with exact hashes and an explicit relocation manifest under
`current-closure/accepted-history/a64c04adb01506f69ffc79f8108280858c48ee2736d5e5c694b4aefe4cb2aae7`.

Fresh Chat builds pass on web and Linux; Workspace web also builds from current
source. The browser Chat run hydrated 1,518 semantic nodes and changed five
forum cards to one after actual `WellFormed` input, retaining focus, with zero
hit overlays, refusals or terminal error. The independent actual-Wasm check
retains all 100,004 UTF-8 bytes of a Unicode input after keyed remount. Linux's
headless PNG was inspected with `Unfreeze input ✓ 猫` visible in the composer.
These are concrete app checks, not all-event or all-platform parity claims.

The complete Android host runner passes 2,024 assertions plus standalone JNI
suites, warnings-as-errors Java compilation, D8 and API24. A current Chat APK was
built for both configured ABIs and installed while preserving its separate test
application's data. The original generated APK receipt remains intact; signing
of the separately installed copy has its own entry/hash correspondence receipt.
An actual Lean conformance app executes all seventeen handlers through JNI,
checks exact Unicode/NUL inputs, corrections, disabled click and keyed remount.
Those are executed Lean/JNI results. Physical verification observed boot and one
navigation drawer, then stopped after two Android accessibility-helper failures
returned only system windows. Further physical input/IME/accessibility, forum,
SVG/image/native-view and seventeen-event gates remain **unknown**. Screenshot
health does not classify the helper versus framework cause. Evidence is in
`android-real-schema3/status.json`, diagnostic files and per-command receipts.

Actual navigation exposed a distinct-clock validation bug: a held summary binds
the **presentation** commit, while snapshot `app_commit` is application-owned.
The shared C `lp_reply_validate_binding` checks epoch, sequence, presence,
generation, count and both presentation bindings before installation. Web and
Linux use it; Android validates the same relationship. Tests accept application
clocks zero/max-u32 with presentation 41 and refuse independently corrupted held
and delivery clocks. The actual captured Workspace navigation frames replay
successfully through the canonical C host after the fix.

Raw text hydration uses inert boundaries validated against canonical identity,
parent, order and content. Nonempty Text objects are adopted in place; empty
content reuses an existing empty comment anchor, with **no Text allocation**.
Its first later nonempty update creates and normally accounts for a Text node.
`empty-text-anchor/run-corrected.log` records 68/68 Node tests and 9/9 router
tests, including a direct physical-allocation counter, original zero-create,
focus/selection and actual Lean edit-replay assertions. Older materialization
counter receipts describe an intermediate design, not the final guarantee.

Linux plugin completion authority now uses scoped, non-reused call tokens and
explicit app arguments for native/SVG reads; `g_active_app` is deleted. Registered
HTTP/pull callbacks now run through the actual registry in plain and sanitizer
tests. A live completion's codec or queue allocation failure latches an
allocation-free owner fault; the owner enters terminal state and revokes pending
authority. No retry or lost-completion success is reported. Final runtime suites
pass two log groups and plugin suites eighteen in both plain and sanitizer runs,
including four real callback allocation-failure cases. These use session-dispatch
stubs and do not replace actual appRoot conformance. The one shared C11 native
CSS/value/layout extraction remains required work under [228](228-shared-native-css-engine-ownership.md),
with CSS-owned algorithm changes coordinated separately. Windows current-closure,
physical-event and scoped-plugin integration is in progress. Apple stays deferred.

Old-domain bridge proofs establish unconditional valid Consumer views and
mounted legacy committed/effective equality. The original-view bridge now proves
lowering/reconciliation provenance and the literal universal effective-host
result without a new caller premise; its statement/axiom audit is recorded in
`original-view-bridge/REPORT.md`. Full physical consumer simulation and the broad
retired-code deletion gate remain open. Unresolved theorem inventory
rows and historical heap/resource failures are not converted into passes by the
green selected closure or application checks.

### Generic internal types and current rebuild checkpoint

The actual Session2 Spec and Entry2 Context now take private event, field and
command types after their existing six parameters. All 125 Session2/Entry2/Wire2
modules compile; the audit checks 2,708 theorem declarations using only standard
Lean axioms. All 649 tracked earlier theorem names remain present. Source/type
comparison is inspectable evidence, not a blanket proof that arbitrary historical
statements are equivalent.

`Legacy.Routes`, mandatory handler/field serialization, inverse-law premises and
the unreachable mapped-view/route codec refusals are deleted. StyledApp retains
the checked tree directly and invokes its typed callbacks. Workspace and Gallery
delete their unused private codecs and the inverse lemmas about those removed
representations. External named-message decoding and command imaging stay at
their actual byte boundary. `StyledApp.render_tree` proves exact tree identity;
generic Consumer bridge theorems retain direct publication and command order.

`packages/lakeport-style/tests/GenericApp.lean` executes the actual Entry2 byte
pipeline with function-valued events, fields and commands, without serialization
or equality instances. Initialization, typed click, held command order, ACK
release and exact Unicode/NUL edit checks pass. The previous accepted framework
and application receipts are preserved; a new source-verified native/Wasm closure
and real web consumers are rebuilding together. No current app rebuild pass is
inferred from the earlier ABI-layout subject.

The remaining schema-1 differential examples expose pre-existing source failures
in `Wire/Reply.lean` after Raw v2's payload field and record-size change. The
failed fresh compile is retained in `generic-session-types/examples-build.log`.
That older source closure is not green; its representation laws and consumer
guarantees still need an explicit migration/retirement disposition. No `sorry`
reported during that failed elaboration is accepted as checked evidence.

Native extraction now has a concrete ownership/signature handoff in
[230](230-native-engine-extraction-handoff.md). Its checked facade must refuse
with CSS audit incomplete until allocation failure propagation is established;
wrapping the unchecked evaluator cannot pass this gate. Android's physical
testing remains stopped after the repeated helper failure. Apple remains deferred.


### LPST source retirement with checked replacement laws

The unused `LpstWire`, `StyledRoot` and old truncation-byte tests have been removed
from importable source. Their exact bytes, hashes and guarantee map are retained
as non-importable fixtures in
`packages/lakeport-style/evidence/historical/lpst/retirement.json`.
`LakeportStyle.AppLaws` re-establishes the public styled-root guarantees against
the ordinary complete-element entrypoint: preflight, exact prior context on every
noninstalled result, 56/0 refused and undecoded outputs, 0/0 terminal outputs,
installed nonempty/bounded output and nonpreflight under allowed caps. Installed
fit retains the original installed-only caller premise; admissible caps are earned
inside the proof. There is no second wide-cap admission or style shadow.

The independent first-match index/dedup/binary-search laws are extracted unchanged
into `LakeportStyle.KeyIndex`, separately from the removed wire representation.
Fresh compilation and a 74-declaration elaborated statement/axiom audit pass with
only standard Lean axioms. This closes this specific wrapper retirement, not the
broader old consumer/session guarantee ledger. The standalone package verifier's
style inventory now names these actual modules; its older hardcoded toolchain and
production-library paths remain another audited portability task.


### Shared engine decision and executed component boundary

The executed split is now explicit. Lean retains semantic application state,
checked view/diff decisions, physical-write policy, capture/epoch admission and
command release laws. The host byte codec, physical mirror, CSS resolution and
native box layout use one C11 implementation. This reuses the existing tested C
algorithms and gives native hosts and Wasm the same ownership/failure machinery;
porting five copies into Lean would add a second algorithm migration before the
existing CSS/physical semantics have conformance evidence. C execution remains
trusted and tested, never described as kernel-checked. Browser CSS continues to
use the browser; platform adapters supply text/font facts and paint/input APIs.

Checked layout construction now threads a per-build allocation ledger through the
actual grid/flex/inline/position/query/text algorithms. Its tests cover 451 injected
allocation refusals with leak detection, 207 baseline assertions, ten structural
assertions and the unchanged fifteen Pango measurement vectors. That component
receipt alone does not establish the owning frame or whole host.

The owning frame implementation now clones the canonical physical mirror, retains
stylesheet/engine/text context, constructs a private document, samples animations
in the candidate and publishes only on success. Retained old frames keep their
own props/styles/text and animation samples after source-mirror replacement/free.
Reference exhaustion and reentry explicitly refuse. Animation identity compares
full names rather than the former 96-byte host buffer, and host epochs separate
lifetimes. Production host adoption and deletion of the old host animation loop
remain required; component tests do not make that migration complete.

`lp_props_require_c_strings` is the shared Core-owned platform capability check;
both reply admission and the owning frame reuse it. No second DTO schema traversal
is introduced in the facade. Current physical text spans are additionally checked
before C-string painters. Native business properties remain exact opaque spans.

The public frame header is `packages/lakeport-host/native/native_style_engine.h`.
Its current request includes `host_epoch`; retain operations return failure at
reference-count exhaustion, and pinned-frame epoch/generation queries support
correct capture binding. This supersedes the task-only declaration blueprint;
neither interface is frozen. Snapshot ownership, error propagation and physical
receipt obligations apply to every later host adapter.

The standalone verifier now discovers portable configuration and verifies a
source/artifact-bound runtime closure instead of borrowing a workstation's old
oleans. Its full scoped run passes fifteen packages, 146 compiled modules, 515
source scans, and 129 theorem plus one boundary axiom audit. Relocation, binary/lib
tamper, invalid closure and documentation-independence tests pass. No Python
retirement or manifest rewrite was executed. See `portable-verifier/result.json`.

The generic production closure is freshly rebuilt and selected (167 runtime
modules); Chat's nine SSG routes, Workspace's three configured routes and the
100,004-byte remount check pass on their pinned subjects. Its full CLI run was
35/37 because now-unused private enum codec helpers remained. Those helpers are
removed, and both unchanged MCP assertions subsequently pass 2/2. A final full run
against the subsequent host changes is still required.

### Typed effect outcomes and encoder admission checkpoint

The old completion-only KV/clipboard/haptic API has been replaced in the actual
`EffectResp` algebra by `Except EffectError` results. Error cases are unavailable,
denied, resource and failed. KV reads preserve the difference between missing,
present-empty and failure. The canonical tuple contract is recorded in
`typed-effect-results/INTERFACE.md`; there are no parallel old constructors.
Web's implicit memory KV fallback and Android's implicit model platform are
deleted. Linux/Windows use a shared length-aware locked KV engine; unknown or
legacy file formats refuse without overwriting data. Platform success denotes
API acceptance, not unlimited durability or observed external-world behavior.
Failed reads preserve application domain state and expose failure status.

The Lean/web checkpoint records 191 fresh modules, 88 effect theorem and 95
unchanged Chat state theorem axiom audits, and 17 dispatcher tests. The native
KV checkpoint includes concurrent namespace use, binary/NUL spans and injected
allocation/read/write/close/replace failures. Android records 2024 aggregate and
53 typed outcome assertions plus JVM/JNI/javac/D8/API24 checks. These receipts
precede shared-engine platform adoption and do not certify final APKs or pixels.

Common C now enforces canonical typed completion statuses/bodies. Twenty-three
actual Lean-generated response byte vectors match C exactly; malformed statuses,
nonempty discarded bodies and invalid UTF-8 refuse atomically under plain and
ASan/UBSan tests (`effect-codec/final`).

A further root defect was Android's encode-then-decode validation workaround:
`lp_data_encode` previously had no checked depth/width/size admission and could
partially publish output. Common Data/Raw writers now enforce their separate
depth32/depth512 budgets, canonical naturals, bounded exact spans, UTF-8 and byte
limits before publication. Code named-byte storage is honored. Every refusal
preserves the initialized output buffer. The native encoder tests cover exact
limits, cycles, malformed spans, and candidate/output allocation failures. The
Android owner removes its compensating round trip after current C validation.

Remaining audit items include the separate JavaScript generic DataCodec/Raw
codec in `web-runtime/wire2.mjs`, and released-command paths that can discard
unsupported/malformed images or assume the demo save command. These require a
shared codec and an explicit configured executor/refusal contract; no healthy
pending operation or fabricated completion is an acceptable fallback. The
standalone schema1/example guarantee migration and broad retired-declaration
ledger remain open. Final current application builds and complete suites must
follow the platform engine migrations.

### Current consumer checkpoint (2026-11-17)

With the typed effect algebra, fresh actual Chat Web/Wasm builds all nine SSG
routes and an isolated Workspace SPA builds from current source. The complete
CLI test run passes 37/37. The correctly configured fresh-SPA Node run passes
72 tests plus 9 router/motion checks; the initial wrong-fixture failures remain
recorded. Actual Chat preserves 100004 UTF-8 bytes across input remount. Actual
Chromium trusted typing filters one forum card and a trusted click navigates its
container, with no hit overlay, refusal or terminal state. No messages/reactions
were sent. Source/output evidence: `typed-effect-integration/receipt.json`.
This checkpoint precedes the final native-packager rebuild and does not imply
Android physical input or full CSS/native conformance.

The migrated Windows host exposed a preservation gate: the retired private
motion engine implemented transitions for opacity, background, transform,
foreground color and four border colors. Those behaviors and their tests must
move into the shared frame engine, not disappear with the duplicate parser.
The CSS owner supplies typed, owned longhand lists and resolved per-item views
from the same cascade, retaining repetition/order/inheritance and diagnostics.
The frame owner supplies candidate-owned clocks/interpolation and platform
projection. No fixed eight-item/name-token truncation or second cascade is
retained. Adoption and transition-preservation readiness are separate gates.

### Shared frame motion integration checkpoint (2026-11-17)

The native owning frame now resolves final visual values for opacity, background,
foreground, four border sides and represented 2D transforms. Typed CSS transition
lists feed per-property clocks, including interruption/reversal and delays. Typed
FLIP contributes its translation in the same frame. Linux and Windows painters
consume these values; hit testing consumes the same transform and keeps fully
transparent elements targetable. Headless default motion is explicitly AT_REST;
interactive and explicit-time requests use LIVE. The hidden Windows painter
motion switch and Android's private motion state machine are not an acceptable
alternative engine. Android production adoption is actively being migrated; its
projection/gradient bridge alone was never a platform adoption pass.

Production C plain/ASan/UBSan checks pass eight-property timing, positive and
negative delay, last matching zero duration, reversal/interruption, failed-frame
clock preservation, epochs/at-rest and typed FLIP remounts. Evidence:
`native-frame-ownership/flip-clock-final`. Actual GTK callbacks still pass 53
capture checks (`gtk-input-current/final-visual.log`). Final native pixel/app and
Windows event/HWND fault gates remain separate. Full transform-list/matrix,
higher precision transition colors and transformed-ancestor FLIP conformance
remain open. Linux's known Pango/Fontconfig process-global LeakSanitizer finding
is still failed; disabling its detection in a platform pixel run does not make
that gate pass.

The latest legacy proof-consumer migration builds 192 current modules and audits
30 theorem closures, but universal old state/trace equivalence and stale example
vectors are incomplete. Its per-row dispositions remain HOLD; old source/hash
preservation and newer representation laws do not authorize dropping guarantees.
Web production Raw/DataCodec consolidation and Windows runtime regression
migration are active work, with independent source-bound evidence required.

### Current native application and paint receipt

`linux-final-app/receipt.json` binds a fresh actual Chat Linux CLI build (125.9s),
102 native manifest C-file hash checks and four successful headless runs: general,
forum, generic clickable forum-card navigation and mobile drawer. The general,
card and drawer images were inspected. Its C source snapshot contains the exact
three sealed CSS candidate-v7 files (the handoff hashes all match), together with
current owning-frame final visuals/FLIP; no older CSS overlay was used. This is an
actual compiled Lean application, not a fixture executable. No messages or
reactions were sent. Full interactive GTK fidelity remains a separate gate.

The production Cairo painter also has explicit pixel checks for final opacity,
background, foreground, all four border colors and translation, plain and
ASan/UBSan (`linux-final-visual/paint-typed-text`). That pixel-only fixture uses an
actual checked C frame and a real text leaf; accidental session calls abort.
It does not claim executed Lean decisions. Early fixture failures (default button
padding, incorrect assumed glyph location and accessibility label mistaken for
visual content) remain recorded; the corrected authored fixture has explicit
padding and real text content. No framework behavior or prior assertion was
weakened for these new tests. The Fontconfig leak gate remains separate/failed.
All 207 existing layout checks, plugin regressions and runtime suites pass at this
checkpoint. `native-frame-ownership/whole-current` repeats the full frame tests
against current common C, including the wide-Code reader correction.

The generic web codec tests exposed another root mismatch: the Raw writer accepted
arbitrary-width `Code.named_bytes` inside a handle while its reader used a fixed
16-byte helper. The shared reader now takes the proper caller's width limit and
owns exact named bytes: Raw keeps its admitted byte width; Data retains its
explicit 16-byte admission. The 64-byte roundtrip passes under ASan/UBSan, and
existing bounded atomic Data/Raw writer tests still pass. The production Wasm
capability/export and JS caller migration remain active, not a pass inferred from
this internal C test.

### Further work-queue and font audit findings

Linux/Windows still defaulted a generic command-ack mode on in standalone hosts;
that default is now disabled. An application's explicitly configured executor
remains distinct from SDK effects. Released malformed/unsupported command routing
and cross-host typed executor admission are still open; no catch/ignore branch
is counted as success.

Linux's effect/timer batch allocation and timer growth paths had unchecked or
silently ignored failures. They now refuse terminally while preserving queued
ownership; stopping an executed batch frees its remaining owned spans. Checked
allocation/capacity/failing-delivery vectors pass plain and ASan/UBSan with leak
detection (`native-work-queues/allocation-rerun`). The following timer redesign
keeps exact uint64 duration, splits GLib waits into representable chunks, tracks
sources per owner, and cancels them before teardown. Its source lifetime and
callback-reentry vectors are being re-established separately. Larger-than-native
clock values refuse explicitly. No old integer-wrap or failed-source success is
preserved for compatibility.

Font providers expose additional root defects: global Fontconfig/default Pango
map mutation and fixed family/name buffers. The Linux provider is being replaced
with immutable owned font configuration and checked exact family handling.
Windows's analogous fixed font buffers remain an explicit audit item. The
new C frame paint facts also close Android's missing used typography/radius/origin/
sticky data so it can consume common results without another Java resolver.

### Windows and codec/document integration checkpoint

A fresh Windows Chat build from the current isolated source project, through the
actual CLI, now passes headless general/forum/card-navigation/mobile-drawer runs.
Actual D2D/WIC pixels pass plain and MSVC ASan for all eight final visual values,
FLIP/transform/hit geometry and AT_REST versus LIVE. Evidence:
`windows-current-app-paint/REPORT.md`. Earlier stale-root/MSYS/click-lookup failures
are preserved. Interactive input, historical fixture migrations, 90 oracle geometry
failures and five reftest failures remain separate gates. This receipt predates
later common paint-fact/font/header changes and is not transferred to those bytes.

The common runtime now exports checked per-instance typed codec builders and owned
decode accessors. Plain C, ASan/UBSan, actual Wasm and a fresh compiled Lean root
exercise all 15 exports, exact spans, stale IDs/nonces and failure preservation
(`web-codec-runtime`). `RuntimeClient.codec` supplies a guarded adapter to these
exports (`web-codec-js-adapter`); production JS algorithm deletion and all caller
migration are still being completed. No global binding or JS execution fallback
is introduced.

Android now has an immutable owning document projection and C-derived used paint
facts, including actual typography, placeholder metrics, radii, origins and sticky
offsets. Common measurement and paint-fact preparation call the same checked
helper, before publication; callback refusal preserves the prior frame. Whole
frame, JNI, both API24 NDK ABI links, Java Werror/D8 and C/C++ header checks pass
(`native-used-paint`). The live widget renderer connection is active work. Its
old Java route remains until that connection is complete; the document/helper
receipts alone never establish adoption or new APK/physical fidelity.

### Android production C-frame adoption (integration in progress, 2026-11-17)

The production `LakeportAndroidRenderer` now builds an owning `NativeStyleFrame`
and consumes `NativeDocument`, including C layout/paint order, used typography,
resolved radii/origin/sticky offsets, final transition/keyframe/FLIP values and
canonical semantic properties. Activity and HMR deliver exact `.lpcss` bytes to
C; Java does not parse/cascade them on this path. Native widgets remain real
EditText/Button/ViewGroup objects. Inputs are written only for initialization or
explicit schema3 physical value writes; preserved values do not call setText.
Each physical event pins its originating document and checks epoch plus generation
before using session APIs. This is host implementation evidence, not a new kernel
premise or a claim that physical conformance has passed.

Native factories are staged before C fallback suppression; absence/null creation
keeps the C fallback. Existing native instances survive ordinary prop updates; updateView runs only
after the C candidate has built successfully, with renderer event admission
suspended during installation. New mount creation is staged and candidate failure
releases those new instances. Opaque third-party factory callbacks remain trusted
platform glue; no claim of transactional rollback of arbitrary factory side
effects is made. Geometry comes from the C frame; native intrinsic-size
provider integration and physical factory fidelity remain open. The Java engine
implementations are being removed from production and retained only as independent
test oracles, with relocation hashes. No compatibility facade to ComputedStyle
or FlexGridLayoutEngine is used by the renderer.

The first actual canonical SVG integration fixture exposed a malformed authored
binding in the test (bare Nat instead of the `(kind, Unit)` binding record). C
refused it; the initial failed log is retained and the corrected canonical fixture
passes. Final visual border colors are projected from C's four-edge array through
a typed edge accessor. This fixed a new paint-adapter mismatch before any APK
claim. Native Canvas/widget/IME/event fidelity remains UNKNOWN, and physical device
UI remains stopped after the previously reported accessibility snapshot failures.
Fresh production compile, host/JNI/API checks and actual Chat C-frame checks are
being rerun; earlier JNI/session or APK receipts do not establish adoption.

### Compiler-derived JNI contract and consumed-input receipts

The first APK using the live shared-frame renderer correctly failed exact JNI
export verification: the packager inspected only two named Java classes, while
NativeStyleFrame supplied twelve more native functions. The redesign derives the
complete runtime export set from `javac -h` headers and checks both actual ELF
export tables against it. It removes the class enumeration rather than permitting
unreviewed extra exports. JNI escaping/overload names come from the Java compiler.

The packager now compiles task-local copies of Java and common native sources;
receipts hash the exact copies consumed. An additional refinement copies generated
application C/headers too. This prevents a later checkout edit from silently
changing what an end-of-build source hash claims was compiled. Command receipts
retain full executable/argument arrays; the former silent 4000-character command
log cap is removed. Source snapshots are verification subjects, never interface
freezes. Source-copy coherence and actual platform execution remain separate
checks; a multi-file snapshot is not claimed to be an atomic checkout transaction.

The intermediate APK with copied Java/common C succeeded for both ABIs (44 JNI
exports each), production dex excludes the retired Java engines, and the full CLI
suite passed 38/38. Generated-app-C/full-argv refinements require a further APK
receipt before that checkpoint can describe their final implementation. Android
physical behavior remains UNKNOWN after the helper stop; no new physical pass is
inferred from successful compilation, packaging or synthetic-font frame tests.

### Released-command and font ownership follow-up

Linux released commands now use one canonical decoded DataCode/Term payload and
preflight the whole batch. Unknown/malformed commands and unsupported numeric
representations fail explicitly; they are not ignored. The generic echo-save
acknowledgement is removed because no durable application-save executor was
installed. Headless WebSocket requests use the actual native worker instead of
fabricating a closure. The parent moved command preflight before mirror/header
publication as well: a synthetic ABI packet transport test through the actual
host/codec path checks exact prior mirror identity and generation/delivery/sequence
on malformed-command refusal, plus an accepted control. Plain and ASan/UBSan/LSan
checks pass. It does not claim actual Lean or network execution. Existing owned
queue/timer lifetime tests still pass. Windows admission adoption is in progress.

Windows font fallback now owns dynamic exact names, aliases, lists, keys and paths,
including a private per-provider collection and transactional configuration.
Long internal families, >1024-byte directories, retained provider/frame refusal,
actual host/DirectWrite compilation and D2D visual tests pass under MSVC plain and
ASan. There is no UBSan or new Chat/physical-input pass from that task. Linux's
private Pango config reference leak was fixed by detaching config before map
shutdown. Remaining default LSan failure is320 bytes/3 allocations, independently
reproduced by Fontconfig initialization alone. No global cleanup/suppression or
leak-disabled pass replaces that failed gate.

### Additional native startup/CLI truncation audit (OPEN)

A further active-path audit found Linux startup's private metadata/CLI helpers
still use fixed title/name arrays and a hand-written substring JSON extractor,
which can report success after a shortened string. Numeric CLI options still
contain `atoi`/unchecked `strtoul` casts, CLI action allocation can silently drop an
action, and `read_entire_file` accepts a short read without distinguishing IO
failure. Executable/CSS paths and async task directory copies use fixed arrays;
these must be exact owned paths or explicitly checked platform bounds. The old
substring JSON routines should be deleted in favor of the existing canonical C
JSON parser and checked typed configuration. Missing/malformed required packaging
metadata must fail, not silently use defaults. Native startup argument and action
admission must return honest failure codes, never wrap/truncate/drop requests.
This is an open implementation item; the successful ordinary-path Chat captures
are not evidence that these boundary cases already pass. Audit Windows startup
against the same contract after its active command-admission owner finishes.


### Configuration admission follow-up (2026-11-17)

Native startup audit found silent fixed-string metadata parsing on both desktop
hosts, unchecked CLI numbers, and a producer/reader metadata-key mismatch exposed
by the fresh Linux app. Replace substring parsers with shared strict length-aware
JSON, owned exact strings/paths and checked actions/numbers. Use one explicit
metadata schema per host; rebuild the producer and reader together, with actual
app startup/PNG checks. Delete fake-save scheduler/configuration remnants where
no durable executor exists. Required stylesheet/configuration read errors are
terminal, never an unstyled fixture pass. Shared JSON rejects malformed UTF8,
duplicate decoded keys and NUL-prefix key spoofing; allocation/file errors refuse
without publishing a partial value. This C module is trusted glue with plain and
sanitizer evidence, not a kernel proof.

The audit also reaches project numbers lowered to UInt32/C fields: reject values
outside their actual representations before source/artifact emission, rather
than relying on modulo literals or host parsing to discover the error later.
Check epochs, capacities and platform configuration against the executed field
types; keep naturally unbounded model values unbounded where no narrowing occurs.
Delete implicit narrowing; re-establish parser/refusal tests and compile all
current consumers. Apple remains deferred, with no Mac access or source migration
claimed. This follow-up does not authorize retiring the remaining old theorem
obligations: the current bounded ledger still has82 HOLD before Entry boundary
linkage completes.


Browser/platform checkpoint (2026-11-17): freshly built actual Chat Wasm was
served in an owned incognito T3 browser tab. Inspector pointer click and Escape
close, a direct DIV forum-card pointer click, query/hash route reflection, and
390px drawer navigation pass with terminal=null and zero hit-overlay nodes.
Buttons contain actual SVG/content children. Original SSG hydration reported1518
reused nodes and0created/removed at that checkpoint. No composer Enter, messages
or reactions were sent. The owned tab and server are closed. Tool screenshots
were copied with hashes into disk task storage; receipt:
`/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/web-current-browser/receipt.json`.
This is observed browser navigation/input evidence, not exhaustive17-event or CSS
pixel parity. Full lakeport test again passes38/38 after the Linux configuration
contract update. Android physical UI remains stopped and Apple remains deferred.


Evidence incident/correction (2026-11-17): a later Linux run accidentally reused
`linux-final-app`, overwriting its earlier receipt and three PNGs. The later run
is now isolated under `linux-app-config-v2-20261117T1343`, with an exact relocation
manifest. The earlier bytes were recovered: the rebuilt candidate receipt has
the independently recorded original SHA256
`8df2eeb99312dad5f220e4466f218cadd644b6a1a8c4d1f94c04bccaa0ff5016`,
and all three restored PNG hashes match that original receipt. Recovery used the
unchanged original executable, retained snapshots/manifests/logs, and exact receipt
recipe from T3 activity; recovery executions and filesystem mtimes are explicitly
new. Original receipt bytes and artifact identity are restored, not relabelled
as a new acceptance. Evidence: task `evidence-recovery-20261117T1404/recovery.json`.


### Required final Core/Host consolidation (2026-11-17)

The source audit `view-model-audit-20261117T1407/REPORT.md` finds a remaining
freeze workaround, despite generic application checks passing: View.button/input
and Host/Target button/input constructors still execute separate control paths.
CompleteDiff.committedNode preserves complete semantic values only for elements
and substitutes physical effective values for the older inputs. This split must
be deleted, not preserved behind an effective-host theorem.

Adopt one executable representation: View.text for anonymous text and
View.element(ElementProps, addressed children). Core.ChildAddress distinguishes
position(Nat) and keyed(Identity), preserving their disjoint identity namespaces.
Host Segment consumes the same distinction without a Core→Host dependency.
Checked children validate uniqueness/recursive legality. Existing group/rawKeyed
constructors currently lower to a host group that web/C map to DIV, not a
transparent DOM fragment; migrate them directly to typed container DIV with the
same child addresses. Do not silently remove or add that container. Useful
authoring helpers may construct this tree directly; there is no legacy-tree
normalization pass or parallel semantic renderer.

Host Props/Kind and TargetNode become anonymous text or typed element. Retain
MountKey distinctions, typed element events and the independent physical text
observations/value-write policy. Full committed props always describe application
semantics; composing physical text may differ, with exact physical writes and
no-mutation preservation proved separately. Remove old specialized control
props/operations and their Wire2/C codec branches once consumers migrate. Existing
text observation/capture semantics needed for IME remain explicit; do not delete
them merely because they predate generic element events.

Re-establish map/keys/validity/exact checked-tree laws, reconciliation identity and
allocation-only failure, universally quantified checked preparation success and
exhaustion, exact complete committed candidate/host, exact ordered physical
footprints, no initialization for retained nodes, composing no-mutation/physical
preservation, and phase/epoch/generation/disabled/subscription admission. No
generic-only/not-composing/agreement/caller-safety premise may replace an old
universal statement. Preserve OriginalView's independent specimen and adapt its
reference relation to the uniform semantic/physical distinction. Then migrate
SDK/CLI/examples, Session/Entry/Wire laws, canonical C/JS/JNI and native consumers,
refresh actual source closure and repeat application/platform gates. No previous
platform pass is automatically transferred to those later bytes. Apple remains
deferred; website/CSS parser/cascade remain other owners' files.

### Unified downstream implementation checkpoint (2026-11-17)

The final two-constructor Core and full committed-props Host closure is checked in the [owned report](/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/unified-core-renderer-20261117T1417/REPORT.md): all Core/Host modules, 15 Host test files, four executable suites, and 2,196 theorem axiom closures. The independent OriginalView relation now explicitly distinguishes full application semantics from physical composition observations; the universal production statements keep their existing caller hypotheses. The SDK report covers 203 source modules, 115 public statements and 53 runtime fixtures. Session2/Wire2/Entry2 covers 199 transitive modules and 751 public statements; current tags retain their meanings and all six retired control tags universally refuse.

The parent removed retired control operation constants/decoding/mirror mutation from shared C. Only anonymous text and complete typed elements are executable; derived native classification remains a projection of typed content. The web projection uses the shared checked operation-name function instead of an ordinal table. Linux click dispatch now always uses typed event subscriptions. Layout no longer supplies anonymous-input placeholder or anonymous-button label fallbacks. Test content selectors are independently named fixture enums that construct actual typed properties, rather than aliases for deleted executable operations. Placeholder fixtures now use canonical element installation instead of a retired LPST mutation API.

Current native evidence is under `/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/unified-native-20261117T1441`: complete decoder/mirror plain and ASan/UBSan pass; retired-tag and exact-span semantic regression passes; native layout 207 checks pass; GTK input plain and ASan/UBSan pass; deterministic layout allocation tests pass 445 cases per mode. Strict Pango-backed structural and placeholder runners still fail LeakSanitizer with 320 bytes attributed to Fontconfig initialization. These failures remain failures; no suppression or transferred pass is claimed. Windows plain MSVC frame/host/admission checks pass, sanitizer verification is pending. The fresh selected production archive and Android/web consumer migrations are in progress, so earlier whole-app receipts remain checkpoints for their original source bytes.

### Actual committed-input synchronization defect and command-image domain gate

Fresh actual Chat built from the unified closure exposes a semantic defect that component model compilation did not exclude. Typing 100,008 UTF8 bytes (including embedded NUL, nonBMP and combining text) into Search posts yields a committed Lean reply and correct physical input, while the C mirror's full committed input property remains empty. The failed execution and compact diagnosis are retained under `unified-apps-20261117T1505/chat-web-input-debug.log`. This is a FAILED gate, not an input-buffer truncation or an accepted app result.

`emitPresented` currently constructs its old semantic HostState from `observedOld`, substituting staged physical text into the input props before equality comparison. That can suppress the semantic property update even when the actual prior committed mirror differs. Redesign the emitter's inputs to retain the actual committed old props and independent observed-old/effective-new physical projections. Re-establish execution against the actual old committed HostState in addition to retained universal model guarantees, with no caller agreement/safety premise. Composition may advance semantic props with preserve policy, and must still produce no physical value mutations. Do not repair this in C/JS or add an emitter fixup layer. Prior archive/app passes remain source checkpoints; the selected closure must be refreshed after the fix.

The remaining old-consumer migration also has a real interface-domain issue: arbitrary old command DTO authoring accepts the assigned CommandId, while the current Spec command image accepts only C. Parent reserves a coordinated ID-aware command-image/batch redesign, assigning IDs before encoding and re-establishing held/snapshot/order/release/size guarantees for all consumers. No ID-independence premise, legacy byte codec or 92-byte gate is an acceptable substitute. Old engines and 82 HOLD obligations remain unretired. Current witness runner now fails on false; 57/59 Entry witness cases pass, initialization goldens and Reply/ByteArray consumers still fail. These are explicit open work, not theorem retirement evidence.

Additional checked boundary work: CLI serve/dev port parsing and direct Lean/C socket APIs now reject ports above 65535 before narrowing, building or network IO. Six CLI and twelve direct API refusal cases pass; port zero remains a valid ephemeral-port request. Source test: `packages/lakeport-cli/tests/server_port_bounds.lean`; execution evidence: `unified-apps-20261117T1505/port-cli-refusals.json` and `port-direct.log`. The fresh CLI rebuilt with retained task-local outputs; prior CLI bytes are preserved as `lakeport-before-port-check`.

Windows transport payload work now removes the historical 65000/48750-byte limits and fixed receive buffer, deriving complete response allowances from the canonical encoder and accounting for binary expansion. Real WinHTTP and fragmented WebSocket 131072-byte plain/MSVC-ASan cases, encoded exact/over budgets and queue refusals pass in `windows-transport-budget-20261117T1502/REPORT.txt`. Existing protocol/header/aggregate queue limits remain explicit resource policies. Two callers of deleted always-false C-string APIs have migrated to actual checked unknown-span refusals and pass plain/MSVC-ASan in `unified-native-20261117T1441/windows-external-admission/run.log`. No exhaustive allocation-fault or large outbound stress claim.

The web video view still expected object/string-tunnel props after the renderer had switched to ordered typed native properties. Its schema adapter now reads typed properties, resolves repeated assignments explicitly, and validates arbitrary-width integers against field bounds before conversion. The real decoder fixture now authors typed elements. Seven Node component tests pass; fresh actual H264 execution remains UNKNOWN, recorded in `unified-media-web-20261117T1508/verification.md`.

The typed web video decoder/lifecycle gate now has an actual T3 shared-browser checkpoint in `unified-media-t3-20261117T1533/receipt.json`: 160×90 H264 decode and expected canvas samples, playback/progress, typed seek/controls, reparent without reload, sixteen integer-bound refusals, duplicate precedence, expected missing-source error, owner revoke, HMR remount and final removal/callback suppression. The fixture authors typed DOM operations directly; no Lean/C-wire conformance transfers from it. Its isolated tab and server are closed. Earlier component-only UNKNOWN receipt remains historical and untouched.

### Semantic reply admission and actual-host proof checkpoint

Old invalid-invariant witnesses exposed a substantive gap: Reply2 encoded and decoded ordered records without checking semantic header, phase, held-summary or command-ID relationships. Entry2's payload and shape checks did not earn those guarantees. Existing structural productivity laws intentionally quantify over all frame-fitting, payload-admitted records, including semantically invalid records; adding a validity premise would weaken them.

Move the raw representation, single serializer/parser and its universal laws into `Reply2.Structural`. Public `Reply2.Message` carries raw fields and a kernel-checked semantic validity witness. `Reply2.check` explicitly refuses invalid fields; public decode parses once and checks, and public encode consumes checked messages. Entry2 earns checked messages before publication. Preserve structural roundtrip, canonicalness, exact size and productivity without narrowing their domain. Re-establish semantic decode soundness, checked-message roundtrip and Entry2 productivity without a new caller validity premise. Delete the unchecked public-message route rather than retaining a compatibility codec.

The semantic predicate relates outcome to phase, held/undispatched summaries and release watermark; relates operation emptiness to presentation/correction; and requires released commands to have the delivery commit and consecutive zero-based indices. Initial app-info replies cannot release commands. Arbitrary producer readiness and adapter metadata remain unrestricted. Shared C must enforce the same predicate after its existing parser and before host admission, with no second parser. Migrate synthetic host fixtures to valid current phases and summaries; keep malformed specimens as explicit rejection cases. Re-run Lean proof consumers, allocation/transactional C refusals, web/JNI/native suites and actual applications. This is open work; earlier passes do not transfer.

The actual-old renderer proof gate is now closed in `actual-host-convergence-20261117T1547/REPORT.md`: `emitPresented_actual_correct`, `prepareViewChecked_exact_actual_host` and the candidate-record bridge retain the original caller hypotheses. All Host source, 15 test files, four runtime suites and 2,214 theorem axiom closures pass. The observed-old and physical-composition guarantees remain checked. Actual application input synchronization remains pending a fresh selected closure and rerun.

Shared C semantic admission now matches all 98,784 verdicts generated by the
current Lean predicate in both native sanitizer and compiled Wasm execution.
Thirty-two C boundary checks, transactional refusals, complete element/mirror,
metadata, codec/runtime and projection checks pass. All 91 JS tests pass with
fresh C fixtures, plus router/motion 9/9; their SSG application subject is still
the preceding Workspace build. Exact scope and failed harness attempts are in
`canonical-reply-admission-20261117T1608/REPORT.md`. Android fixtures are migrating;
current whole-application execution is not yet renewed.

Semantic checking also exposed retirement summaries surviving nonretired
machine transitions. Accepted commit/correction/ack/remount stages now clear
`undispatched`; retirement alone records its held summary. This retains arbitrary
old-state domains and exact rejection rollback rather than adding a new caller
invariant. Existing Machine statements and 12 stale-summary regressions pass.
The original Entry terminal-only guarantee must still be restored against these
earned transition facts; broadening its conclusion with semantic mapping failure
is an open regression, not an accepted weakened theorem.

The semantic owner has now restored the original terminal-only statements
byte-for-byte, with no new premise/disjunction, using earned genuine-preparation
validity. All 59 Wire2/Entry2 roots and exact standard-axiom probes pass in
`semantic-reply-admission-20261117T1600/REPORT.md`. The fresh whole-consumer sweep
still exposes retired test-consumer imports; they are being migrated, with
original assertions retained. The full native/Wasm source closure is rebuilding.

The storage audit also found active package Lake configurations still defaulting
to `/dev/shm` and a workstation-specific cache/toolchain. Six configurations now
discover task/cache storage and derive Context linker paths from the executing
Lean installation. All six elaborate and refuse explicit shm outputs; evidence
is in `portable-lake-config-20261117T1640/REPORT.md`. Historical receipts retain
their original paths. This does not claim a full Lake package build.


### Checked request admission and fresh application checkpoint (2026-11-17)

The current reply/ID-aware-command closure was rebuilt from repository sources,
verified, audited and selected with 173 modules. The receipt and native/Wasm
archives remain immutable in `semantic-integration-20261117T1635/closure`.
Default Chat web packaging passes all nine configured SSG routes. A resource
symlink exposed an SSG executable-entry check comparing a canonical module URL
with an unresolved argv path; canonicalizing both paths fixes the actual CLI
execution. The linked-entry regression and all 92 JS cases pass against a fresh
isolated Workspace Wasm. The broad `lakeport test` first passed 37/38 suites:
its real-Wasm SSG suite selected an older already-rendered live Workspace dist.
An explicit fresh isolated distribution then passes that suite. Both attempts
are retained; this is complete suite coverage across those two runs, not a
claim that the original failed invocation passed.

Actual fresh Chat Wasm preserves ordinary text and 100,008 UTF-8 bytes including
NUL, non-BMP and combining text in both full committed props and physical value,
then retains them through remount. Typed navigation, ignored keyboard no-commit,
Escape closing and direct DIV forum-card clicks pass. The fresh Linux CLI build
and four PNG-loop cases pass; general, forum, direct card detail and 390x844
drawer images were visually inspected. This closes the earlier committed-input
regression for that source checkpoint. No browser physical-event fidelity or
Android physical-event pass follows from these harnesses.

The remaining request guarantee required another core admission redesign.
Structural Request2 decoding admitted malformed lexical click payloads, allowing
wrong-epoch checks to run before malformed rejection. The old Entry guarantee
requires malformed admission before those session gates. Do not reorder generic
Session2 gates or weaken their arbitrary-typed-request statements. Move the
original raw Request representation, serializer/parser and universal laws into
`Request2.Structural`; public `Request2.Request` carries fields plus an earned
payload-validity witness. Public decode parses once then checks; invalid lexical
payloads use the existing invalidRecord/Reject56 result. Public encode consumes
a checked request. Arbitrary named-message bodies and typed event domains remain
unchanged. Model.request earns actual Session2 payload validity. Actual Entry and
production root laws establish canonical malformed rejection, exact prior state,
56 public bytes and zero held bytes for every prior state/epoch/sequence, with no
new caller premise. All 500 original statements are retained, with raw laws only
relocated by namespace. The four source changes were published after the above
application checkpoint; its archive is now historical, and the new source closure
must be rebuilt before further application packaging.

Publication and exact source hashes are recorded in
`checked-request-publication-20261117T1722/publication.json`. Current request
consumers explicitly check before encoding. Intentionally invalid authoring uses
the raw Structural codec while rejection assertions exercise the public decoder.
All 549 existing witness cases plus two strict public malformed guards pass at
the staged checkpoint. The live source sweep passes 127 roots/285 modules with
no changed inputs, including all 26 witness roots and current Session2/Guarantees
consumers. The old-row mapping audit and final closure/platform reruns remain
subject to their final receipts; no blanket old-engine-equivalence claim is made
from a namespace migration.

The App interface-only milestone runner also enforced a fixed Signals source
manifest, fixed workstation caches and in-place historical evidence publication.
It is removed; its original bytes are preserved in the task archive and historical
snapshots. Current App/Core/Signals dependencies are source-compiled by the runtime
closure builder. Their kernel statements remain; historical acceptance receipts
remain historical evidence, not current interface constraints. The old Interface
and Context records now state the current pre-1.0 authority.

Mac/Apple remains deferred by Russell. Android physical input remains stopped
after the repeated snapshot-helper failure; physical fidelity is UNKNOWN. The
Fontconfig initialization leak recorded by strict LSan remains FAILED pending
resolution; no suppression or shutdown workaround is claimed as a pass.


### Selected checked-request closure and application acceptance

`current-request-closure-20261117T1723/REPORT.md` records 173 fresh runtime modules,
20,458 declarations and 10,379 theorem declarations, with standard axioms only.
No runtime module cache hits. Native and Wasm archives reproduce exactly; copied
receipt tampering refuses. Parent independently validates and selects that closure
in `final-app-integration-20261117T1741/closure-selection` (receipt SHA256
`b7b7200722d1bfff1b2a20a253dac911fbe0a344347a1c9617fba27861301c3a`).

The ID-aware command/old-consumer migration is complete within its explicit
inventory: all 82 required remaining rows link to current executed universal
laws, with representation changes recorded rather than literal schema1 byte/type
equality asserted. The original 887-row inventory is preserved, not universally
claimed equivalent. The final sweep passes 128 roots/286 modules without source
drift; 5,867 imported theorem axiom closures use standard axioms only. Live old
Session/Reply engine modules contain no executable/type/theorem declarations.
Exact original and current statements, source/olean hashes and row mappings are
in `id-aware-command-migration-20261117T1520/REPORT.md` and `FINAL.json`.

Against the selected checked-request closure, isolated Workspace and Chat web
builds pass, including Chat's nine default SSG routes; fresh Chat Linux packaging
also passes. `lakeport test` passes all 38 suites in one invocation with an explicit
fresh Workspace dist, and the shared JS suite passes 92/92. Workspace's migrated
12 real-Wasm/Chromium cases pass against the final artifact. Chat's actual Wasm
passes ordinary and 100,008-byte Unicode/NUL input with full committed property
and physical value agreement, remount, typed click/key/navigation, query/fragment
retention and direct container card handling. Twelve actual-Chat malformed
lexical requests, with wrong epoch/sequence in pending and ready states, all
produce invalidRecord/56 public bytes/zero held bytes; a subsequent valid call
still succeeds. Four fresh Linux PNG cases and startup negatives pass; PNG hashes
are byte-identical to the four previously inspected images. This is headless
application behavior, not physical GTK/OS input fidelity or broad CSS pixel parity.

Android's fresh host suite passes 2,024 assertions plus standalone JNI tests,
javac-Werror, D8/API and one Robolectric test. The real Chat universal APK builds
both x86_64 and arm64-v8a against that exact closure; signatures, 16KiB alignment,
packaged library/source and framework receipt hashes verify. Actual fresh Chat
JNI boot, typed click, Unicode/large-input roundtrip and fresh-session remount
pass. The first harness's unsupported epoch mismatch is preserved as a failure;
its correction does not establish arbitrary epoch or keyed widget remount.
Actual-Chat lexical precedence JNI cases were not run (Wasm and universal Lean
boundary checks supply separate evidence). All details and trust limitations are
in `final-android-request-20261117T1726/REPORT.md` and
`final-android-app-20261117T1745/REPORT.md`. Android physical UI remains STOPPED.

Thirty-eight duplicate historical ABI3/ABI4 executable browser/fixture/demo paths
have now been retired. Exact original bytes and 662 historical assertion lines
remain in `final-web-retirement-20261117T1740` with an original-path/SHA256
relocation manifest. Current production has no callers of the old engines.
Historical replay requires reconstructing the historical source tree; it is not
made current by a compatibility module. Its broader test attempt selected stale
fixtures and is retained as failed; the parent final92 and finalWorkspace12
passes above use explicit fresh subjects. Historical receipt bytes are unchanged.

The continuing audit also found a zero-caller standalone Linux packager with a
historical closure default and a second TOML metadata parser. It is removed;
current Linux CLI packaging remains the single application path. Windows build
helpers now require explicit target/toolchain/cache configuration, use portable
disk scratch, honor the selected toolchain configuration and retain actual-source
hash checks. They no longer hardcode one developer's host/cache or prohibit all
other task directories. Local syntax and missing-config/shm refusal checks pass;
these local checks do not claim a fresh remote Windows build.

Two newly found implementation groups remain open: CLI C readlink/HTTP/path/ZIP
bounds and silent narrowing, and transport plugin 60,000/24,576-byte limits tied
to the retired effect plane. Their root fixes and focused checks are in progress;
these application passes do not certify those separate subjects. Apple remains
deferred, physical Android remains unknown/stopped, and the recorded Fontconfig
initialization LSan failure is not suppressed or promoted to a pass.


### Final named acceptance and source-receipt renewal (2026-11-17)

The final index is `final-unfreeze-acceptance-20261117T1810/acceptance-index-final.json`.
It links source-bound reports, commands, source/artifact hashes, preserved failures,
trust and open gates. No commits were made. The implementation has landed; this
is not a 1.0-readiness or all-platform fidelity declaration.

The rebuilt installed CLI is
`ec52eb760feb9b73681c0845856cd0205c9b2f9cd37cbf94b3bf20b6a5e859a2`.
Its 39/39 suites pass, including new real C filesystem/HTTP/ZIP boundary tests in
plain and ASan/UBSan modes. Long readlink/HTTP text is complete or explicitly
refused; oversized paths, malformed/incomplete HTTP framing, ZIP narrowing and
write failures refuse rather than report shortened success. NUL in POSIX paths
or HTTP control fields refuses before side effects; binary bodies retain their
length-aware paths. The new runner requires fresh output and refuses an existing
directory. Decoder-budget requests above the supported JS codec domain now
refuse explicitly instead of silently clamping configuration. Full JS92 and
Workspace12 actual-Wasm/Chromium checks pass after these changes.

CLI evidence handling incident: the first new I/O runner hardcoded its earlier
task directory; a parent rerun replaced its binaries and ZIP build artifacts.
Original source snapshots, logs and receipt text remain intact; original binary
bytes were not hash-inventoried and are not claimed recovered. The incident and
exact affected paths are recorded in
`final-cli-io-integration-20261117T1752/EVIDENCE-INCIDENT.json`. Final results use
isolated new outputs and the corrected refusal guard. This is disclosed evidence
loss, not a retroactively repaired pass.

Transport scoped admission now checks the actual canonical effect encoding and
negotiates resource/read budgets derived from the supported effect plane. Large
binary, NUL and Unicode corpora pass on web, Linux, Android JVM and Windows.
The remaining one-byte EventSource reads were a parser-interface workaround:
`Except` discarded completed events when a later character in a batch failed.
The parser now returns accepted prefix state, ordered completed events, terminal
failure and inspected/accepted counts. The decoder does not advance through the
rejected remainder. The client emits completed messages before the error, retires
owner/cursor and uses negotiated batched reads. Existing named theorem statements
remain unchanged. 85,507 UTF8 vectors, cut/error fixtures and six real HTTP relay
modes through production web/Linux adapters pass. Both 1,000-message relays use
two 262,144-byte requests. These tests do not assert a new universal cut-invariance
theorem or physical browser/Android delivery. Evidence:
`/home/ubuntu/.cache/lakeport/tasks/eventsource-batch-unfreeze-20261117T1806/REPORT.md`.

Final app artifacts were rebuilt with that CLI and the updated transport sources:
Chat web nine-route SSG and Linux native, Android universal APK both ABIs and real
JNI/session tests, and Windows native plus four headless navigation captures all
pass. Package-wide compilation includes EventSource even without a direct Chat
import; all twelve ordinary C files for its three modules across web/Linux/
Android/Windows match the completed parser's fresh C exactly. This resolves the
native worker's inclusion caveat without relabeling earlier partial source builds.
The actual Chat tests retain ordinary/100,008-byte input and full committed/physical
agreement through remount, pointer/keyboard/navigation behavior, query/fragment
retention, direct container clicks and twelve malformed-before-epoch refusals.
Final Linux captures are byte-identical to the inspected prior images.

The last Request2 source documentation comment still called Session2 frozen. Its
replacement changes no declaration or implementation. The current source-bound
closure was renewed by rebuilding Request2 and all 35 affected dependents; 137
unchanged modules reused hash-verified current outputs. No old accepted receipt
was rewritten. All 20,458 declaration types and axiom sets are identical, all173
ordinary/Wasm C files are identical, and both archives remain byte-identical to
the executed subjects. Current selected receipt:
`final-source-comment-closure-20261117T1825/closure/receipt.json`, SHA256
`3cf20f982e812467076997f50b994208ff049f69cea841408dd550f35a908bbb`.
Selection and the explicit application-evidence identity transfer are recorded
in that task's `selection.json`; doctor passes with the renewed configuration.
This transfers execution evidence only for identical runtime bytes, not for an
untested implementation change.

Remaining open gates are explicit: Apple is deferred by Russell; physical Android
is STOPPED/UNKNOWN after repeated helper failure; physical Windows, broad OS IME,
CSS pixel/spec fidelity and exhaustive fault/fuzz/long-session work remain unknown
outside named checks. Fontconfig process-initialization strict LSan remains a
known FAILED gate, without suppression/global-shutdown workaround. Terminal
quarantine of unknown Lean references remains an inventoried retention UNKNOWN,
not a no-leak claim. Core C layout/allocator/platform/compiler execution remains
trusted and tested, not kernel-proved. The independent213 CSS coverage thread
owns its broader cascade/spec gates. Explicit resource refusals, flex algorithm
freeze variables, independent reference models and immutable historical oracles
are not production interface freezes.

### Queued tranche: app-authored titles and real links (Russell, 2026-11-17)

Status: QUEUED, implementation and runtime acceptance UNKNOWN. These requirements
were found by the website owner while porting lakeport.dev. They are framework
element/router requirements, not permission to edit `/home/ubuntu/lakeport-www`.
Queue them after the current CSS/root integration tranche and coordinate the
semantic-content/tag changes with that owner before touching shared layout,
frame or GTK files. No new delegate, build or source promotion is started by this
plan update. Earlier acceptance receipts remain evidence for their original
subjects; they do not establish either feature below.

**Title source and publication.** Extend Core `RouterProps` with
`title : Option String := none`, retaining typed `url` and `canGoBack`.
`RouterShell` authoring must accept the title directly from Lean route code.
The router's accepted semantic props are the single runtime/SSG source: no
URL-to-title table, data-attribute tunnel, host inference from headings or
post-build title patch in the framework. `some ""` is an explicit empty title;
`none` means no app override. A host retains its initial/default title and
restores it when the owning router's override is removed, rather than retaining
the previous route's title accidentally. Establish one authoritative router
owner per root; ambiguous competing owners must refuse explicitly.

Update the canonical property schema, Lean encoders/decoders, common C projection,
JS adapter, SSG and every platform decoder together; Android's current two-item
`[url, canGoBack]` reader must consume the new typed field. There is no old schema
compatibility requirement. Web applies changed titles with `document.title`
after accepted presentation, including title-only updates and back/forward.
SSG extracts the same typed title and emits one properly escaped `<title>`.
Native adapters use window/activity title APIs where available; unsupported
title presentation is an explicit platform capability/evidence item. Do not
write a title for a refused, stale or partially installed candidate. Web/native
title setters and HTML emission remain inventoried trusted glue.

**Link source and activation.** Add child-bearing `ElementContent.link` with
typed link props, including `href`, target and relation semantics, rather than
adding another button convention or encoding URLs in presentation attributes.
It accepts the existing typed event bindings and ordinary text/SVG/image
children. Authoring must support real `<a href>` output for local and external
destinations, with typed props in Lean and generated TSX. A link remains an
anchor in prerendered HTML even before Wasm boots or when no route handler is
bound. SSG must emit its actual escaped href and content, enabling normal crawl
and address-copy behavior without executing an event handler.

Only an unmodified primary activation of an enabled, same-origin route link
with a bound routing handler and the current browsing target is intercepted
for client navigation. Preserve the ordinary typed click admission path into
Lean; intercept synchronously only for that eligible routing case. Ctrl/Cmd,
Shift/Alt, middle click, other browsing targets and external URLs retain native
browser behavior. Do not replace those cases with `window.open` or eagerly
prevent all anchor defaults. Keyboard activation must retain native anchor
semantics and must not dispatch navigation twice. Disabled link behavior must
be explicit and consistent with the framework's existing enabled/admission
guarantees. Native hosts expose link roles/labels and map local route activation
to Lean and external destinations to an explicit platform URL-opening adapter;
there is no invisible-button overlay or host-private URL-to-route parser.

**Dependency order and deletion.** First land typed Core props/content and
authoring, re-proving map/id/composition, child validity, key/address and erasure
laws. Next migrate checked property transport, schema admission and all consumer
pattern matches, preserving exact spans, bounds, transactional mirror install,
semantic/physical diff guarantees and event ownership. Then implement web/SSG
and native title/link adapters against that common representation. Re-establish
mount compatibility and independent reference relations for link content;
neither title-only updates nor href/target updates may be lost as equal-kind
no-ops. Finally migrate repository examples/templates and run real applications.
The website owner will separately move ROUTE_META titles out of
`tools/postbuild_head.py` into route code and replace its navigation buttons with
links after this framework tranche lands. Do not remove unrelated post-build
metadata processing or broaden this tranche to general head metadata without
an explicit design need.

**Required acceptance.** Add a real compiled-Lean browser regression navigating
between two routes and asserting both URL and `document.title`, then exercise
back/forward, title-only changes and removal/default restoration. Compare each
route's SSG title with its client-rendered title, including Unicode and HTML
special characters. Assert actual `a[href]` nodes in prerendered and live output,
plain-click routing without a document reload, keyboard activation once,
Ctrl/Cmd/middle/target behavior without router interception, copyable href and
external navigation. Include child-bearing links, disabled/stale admission,
malformed property rejection and rejected-install preservation of prior title
and link state. Run codec/proof closure, `lakeport test`, existing JS/native
suites, Chat web and Linux PNG/navigation checks, and current Android build/JNI
checks. Verify native window/activity titles and link behavior where supported.
Physical Android remains STOPPED/UNKNOWN and Apple remains deferred: update all
host source consumers as required, but do not access Mac or restart device UI
verification. Report unexecuted platform behavior as UNKNOWN, never a pass.
