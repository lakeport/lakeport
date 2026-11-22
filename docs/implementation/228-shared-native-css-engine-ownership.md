# Shared native CSS engine ownership and migration

Status: 2026-11-17. Interface agreement for consolidation under decision214;
not an installed cross-platform engine ABI or a completed migration. One shared
C11 cascade/value/layout engine is the native destination. Browser CSS remains
the web implementation. Existing Java, Swift and Windows algorithm copies are
provisional migration subjects, not frozen authorities.

## Authority and ownership

Core owns complete `LpElementValue` props, canonical decode/validation, commit,
mirror identity, event subscriptions and construction of the derived read-only
`LpNodeStyle` query projection. Its common schema is
`packages/lakeport-host/native/element_value.h`; CSS must not interpret numeric
record/vector indices or introduce another presentation transport. There is no
LPST patch channel or independent mutable style mirror.

The CSS engine owns stylesheet admission, selector matching, cascade, variable
and value evaluation, computed styles, generated pseudo-elements, layout,
transforms, hit testing and shared motion semantics. It owns all derived output
allocations. Host paint delegates use the shared colour/gradient and shadow
kernels rather than substitute another platform interpolation algorithm.

Hosts own font discovery/resolution and text shaping/measurement adapters,
image decoding and intrinsic resource metrics, drawing surfaces, native input
routing, accessibility delivery and resource lifetimes. Typed semantic geometry
and router/input properties are projected before layout by Core integration;
hosts must not reconstruct them from CSS classes or duplicate schema decoders.
Accessibility consumes typed semantic props plus derived bounds; it does not
turn CSS output into a second semantic source.

## Existing seams to reuse

`lpcss_cascade_compute(sheet, query, parentStyle, viewport, out)` already separates
cascade inputs from host drawing. `LpStyleQueryNode` carries the immutable
projection, DOM-order children, style parent, generated-element origin,
interaction state and tri-state standard-attribute access. Unknown attribute
values must remain unknown; absent and present-empty are different facts.

`lp_styled_doc_build_and_layout(doc, mirror, sheet, measurer, viewport, interaction)`
and the document hit-test/scroll functions are the existing whole-tree seam.
They are the implementation to extract, not an invitation to rewrite algorithms
in each host language. Today the layout header includes Pango/Cairo, the measurer
exposes Pango configuration and builders return void. Consequently these seams
are reusable source interfaces, not yet a stable, checked FFI boundary.

The extraction should introduce opaque engine/frame handles around these
implementations, a platform-neutral measurement result and a host callback
vtable. Linux's Pango/Cairo adapter becomes the first callback implementation.
No additional public header or alternate DTO is installed by this document.
Exact signatures follow allocation/lifetime tests against these seams.

## Required lifetime and failure contract

A frame pins the committed Core snapshot and stylesheet for every borrowed query,
placeholder, layout, paint and motion span, or copies the spans into engine-owned
storage. Borrowing only for the build call is insufficient while output retains
pointers. Core owns snapshot acquire/release; CSS owns frame acquire/release and
all derived arrays. Hosts borrow a frame during paint/hit testing and must retain
it explicitly for asynchronous work. No host callback may mutate committed props.

Strings cross callbacks as UTF-8 pointer/length spans. Embedded NUL is preserved
or refused with a specific preflight result before C-string narrowing; canonical
storage is never truncated. Empty, absent and unknown remain distinct.

The checked frame builder must prepare a candidate and publish it only on
success. Failure leaves the previous installed frame intact. Allocation/resource
refusal, invalid CSS, invalid at computed value, valid-but-unimplemented features,
unknown facts and approximations need distinct diagnostics. Existing void APIs
and current tests do not prove that transaction contract. Declaration references
and a target consumer inventory from audit225 remain required work.

Callbacks must report unavailable measurement/resource facts explicitly; they
must not silently use fallback fonts, metrics or remote execution. Font content,
measurement policy, density, colour scheme and hover/pointer capabilities are
part of the verification subject. Engine contexts are independent; no singleton
session, process-global query state or platform-specific cascade cache is part
of the boundary. Reentrancy/threading guarantees must be tested before advertised.

## Ownership during migration

The CSS thread owns parser/LPCS semantics, shared C algorithms, private value
helpers, CSS tests and this extraction design. The Core/schema owner owns
canonical DTO/codec/mirror/projection integration. The current Windows delegate
owns live host/runtime/plugin/build glue, including removal of the old singleton
adapter; CSS oracle verification remains on separately copied source closures.
Do not change that delegate's live build files concurrently.

Staging `lpcss_native.c` now requires `linux/lp_css_token_boundary.h` as well as
its existing colour/gradient and shadow headers. This is a build dependency,
not a new wire capability. Native adapters must compile against the canonical
schema3 headers when integrated; old DTO oracle receipts do not transfer.

Further Java/Swift/Windows cascade or layout ports are held pending extraction.
Android and Windows should become callback/FFI adapters to the shared core.
Apple remains deferred in the current unfreeze scope; later verification must
use the linked Mac tooling. No old target implementation is called conformant
merely because the common C algorithm passes another target's tests.

## Adoption gates

1. Pin the current CSS/parser and complete-element subjects independently; run
   schema3 integration against the committed projection, including NUL refusal
   and snapshot replacement/lifetime tests.
2. Extract text measurement and platform headers from layout without algorithm
   rewrites. Prove Linux before/after layout, hit testing, interaction and paint
   equivalence on identical inputs, fonts and resource metrics.
3. Add the owning frame/result API with fault injection, rollback, caller output
   ownership and release-after-last-reader tests. Preserve exact existing entry
   wrappers until their consumers migrate together.
4. Adapt each host to callbacks, compile all consumers and replay independent
   browser/native fixtures plus actual application interactions. Retain failed,
   unknown and unavailable-target gates; never fit reference pixels to output.
5. Remove duplicate algorithms after their host uses the common engine and its
   target verification passes. Inventory remaining platform paint/text differences.

Feature/capability changes still follow the frontend-before-backend contract.
No LPCS flags, schema version or advertised platform support change here.
