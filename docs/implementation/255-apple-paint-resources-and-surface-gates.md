# Apple paint resources and surface adoption gates

2026-11-18. This continues [the native package migration](254-hmr-input-handoff-and-apple-package.md).
Real Linux executions now prepare the resources that a native Apple surface will
publish. Core Text/CoreGraphics/UIKit/AppKit source is present, but Apple SDK
typechecking, pixels and interactions remain **unrun** under Russell's Mac
deferral. Apple app-shell/packager, authenticated generation delivery and signed
Mach-O adoption are still unfinished. The HMR goal remains active.

## Owning resources before publication

`NativePaintAssets` walks the owning shared C frame and its separate fixed layer.
It uses final C geometry, typography, transform, motion, corner and scroll facts;
it has no Swift semantic decoder, cascade or layout engine. Platform glyph
resources are prepared through `NativePaintTextBackend`, which consumes borrowed
requests synchronously and returns owning resources. The Core Text backend returns
its immutable line plan through that interface.

Gradients use `lp_gradient_prepare` and `lp_gradient_raster`; shadows use the
shared bounded Gaussian `lp_shadow_mask_build`. Apple imports those existing
contracts through its new `lp2_native_paint.h`. There is no color retuning,
platform reinterpolation or approximate ring-shadow fallback. Frame transform and
density determine kernel scale and phase. Kernel failures, malformed metrics,
glyph-resource failure, or node/depth/cumulative raster limits refuse preparation.
Canonical rasters are copied into owned premultiplied BGRA8 data before their C
buffers are released. The tint step for an A8 shadow uses the same integer
premultiplication as the other native consumers.

The default limits are 100,000 nodes, depth512 and 64MiB of copied rasters per
prepared asset set. C kernels keep their own independent scratch/work limits.
These are not a process heap bound: old frame leases can remain live, native
module images remain mapped, and platform libraries allocate their own resources.
The existing GMP LeakSanitizer failure remains open; this adds no clean leak claim.

The reusable standalone runner compiles its real CSS fixture, builds the actual
SwiftPM production and development framework objects, and links the real starter
Lean modules with a Pango shaping port. It verifies:

- Canonical gradient plus outer/inset Gaussian resources, transformed scale and
  premultiplied channel bounds.
- Cumulative raster, node and platform glyph preparation refusal with the old
  installed frame, state and resource identity retained.
- Genuine in-process retained1 to changed-behavior3 replacement; incompatible
  decoder refusal followed by continued new-behavior5 interaction; retired events
  denied and old frame/raster leases preserved through close.

The Pango test's prepared text resource retains measured metrics. It does not
pretend to be a Core Text glyph object or to execute an Apple drawing API.
The actual CoreGraphics adapter requires `NativeCoreTextParagraph` resources.

The final receipt is
`/home/ubuntu/.cache/lakeport/tasks/cross-hmr/apple/paint-assets/native-paint-assets-iSHEJJQP/receipt.json`;
its child `native-package-eNqzSdPp/receipt.json` captures the executed source and
reports zero captured source drift. `registered-run.log` contains both executions.
Earlier strict builds failed on an ambiguous Data buffer closure and overlapping
Swift pointer access to a copied style. Those failed logs remain; the source now
types the raw buffer and copies its line limit before borrowing the style.

The later `native-paint-assets-nM2qOgGk/receipt.json` and child
`native-package-4QhRuTKL/receipt.json` capture the current physical-state query
interface. Both production and development executions pass with zero captured
source drift. They additionally verify refusal when a physical capture starts
after staging, before style preparation, and before code replacement. Event and
close reentry from the physical-state getter is denied without advancing Lean.

The actual command-producing app is also rerun with the new query boundary:
`apple/command-stream/host-query/swift-native-session-wc8wAogk/receipt.json`.
A response sent from the physical-state getter queues without Lean reentry,
then drains after CSS publication. Ordered streaming, pending-effect refusal,
completed-effect retained1192319 to new1192321, duplicate/retired responses,
cancellation, backpressure and encoded-input limits all pass with current source
and zero captured drift. This is separate from Apple OS command integration.

```sh
SWIFT=/absolute/swift LAKEPORT_BRIDGE_TASK_ROOT=/absolute/disk-task-directory \
  bash packages/lakeport-ios/Tests/Standalone/run_native_paint_assets.sh \
  /absolute/v1.so /absolute/v2.so /absolute/incompatible.so \
  /absolute/plain.lpcss /absolute/font-directory
```

The fixture is `packages/lakeport-ios/Tests/Standalone/paint_assets_fixture.css`.
Its LPCS is compiled by the selected current CLI, with skipped-property warnings
treated as failure. The wrapper records driver, fixture, scripts, LPCS and child
receipt hashes. All task, SwiftPM, manifest, compiler and temporary storage is
explicitly disk-backed. Shared dependencies and compile locks are untouched.

## CoreGraphics and native surfaces — source, not a platform pass

`NativeCoreGraphicsFrame` creates raster image/path resources privately, draws the
prepared canonical frame into a bounded sRGB bitmap, and snapshots that bitmap
before publication. It has source paths for backgrounds, gradients, Gaussian
shadows, borders, typography, transforms, opacity groups, clipping, scroll offsets
and fixed roots. It uses explicit little-endian premultiplied-first image flags
for the canonical BGRA pixels. Apple explains why the
[bitmap byte order must be specified](https://developer.apple.com/documentation/coregraphics/cgbitmapinfo).
Its [bitmap snapshot API](https://developer.apple.com/documentation/coregraphics/cgcontext/makeimage%28%29)
documents snapshot ownership, including copy-on-write. The source uses
[transparency layers](https://developer.apple.com/documentation/coregraphics/cgcontext/begintransparencylayer%28auxiliaryinfo%3A%29)
for group opacity. These documents establish mechanisms, not Lakeport conformance.

`NativeUIKitSurface` and `NativeAppKitSurface` implement the current presentation
host contract. They prepare the complete bitmap before touching a live layer;
commit publishes that image and its generation-owned event capability. Old
presentation disposal only clears the surface when it still owns the active
slot. Pointer sequences keep an epoch and monotonically allocated pointer ID,
refresh their sink after ordinary same-epoch updates, and gate HMR while captured.
UIKit accessibility elements are prepared with the candidate and keep immutable
event sinks; a retained old element cannot acquire a new generation's authority.
These are source behaviors that still require actual OS execution.

The session queries `NativePresentationHost.hasTransientInteraction` both before
preparation and at admission. The query runs under the session's busy guard, and
deferred command completions resume afterward. Physical state does not have to
mutate a Lean request token to invalidate a candidate. The surface reports its
own capture directly, so releasing a pointer cannot clear another owner's manual
interaction flag, and admission does not depend on binding its optional viewport
session reference. Resource-only test hosts keep the default false query; OS
adapters must implement their actual unmigrated physical state.

The adapter explicitly refuses native input controls without an adopter, inline
input error typography, images, SVG and native views. The initial surfaces do not
install those adopters. This is unfinished work, not a supported-widget claim.
OS focus/selection/composition, keyboard, hover/active CSS, accessibility coverage,
scroll interaction, rich content and application lifecycle adoption remain open.
The [UIKit marked-text contract](https://developer.apple.com/documentation/uikit/uitextinput/markedtextrange)
describes provisional composition state that a text-control adopter must preserve;
replacing a field with a freshly seeded widget is not a migration of that state.

The old app shell/Apple CLI packagers are not yet switched to these surfaces.
`LP_APPLE_APPLICATION_ARCHIVE` still requires the real application/runtime closure;
the package now also declares libc++ for Apple final links. It includes no fake
root, retired ABI adapter or silent JS/server/Wasm route.

`apple/bitmap-source/final/receipt.json`, SHA256
`8cce533ebc0e8d1868897001840cd9cbae73bbc5ccfc1ef751841012789f054a`,
records syntax parsing of the actual Apple branches after stripping conditional
guards in captured copies. It does **not** resolve Apple SDK imports or check
their API/concurrency contracts. Pixel orientation, color/compositing, typography,
border/clip correctness, CoreGraphics allocation behavior and OS interactions
still need actual Apple tests. The new CSS root/canvas/used-overflow candidate is
not live; future adoption must use its promoted owning-frame accessors when ready.

The current surface query delta is separately syntax-checked in
`apple/bitmap-source/physical-state/receipt.json`; the prior syntax/source receipt
remains historical. Neither syntax receipt is an Apple typecheck or OS run.

No Mac, bare-metal, simulator or device access occurred. Existing Android raster
and scroll-wrapper promotions were preserved, including renderer `f56a543f…`;
their platform evidence remains separate from these Apple source checks.

## Addendum (2026-11-19): Hybrid native control & `<native-view>` adopters

`NativeUIKitSurface` and `NativeAppKitSurface` have been upgraded from flat
bitmap-only surfaces to **hybrid native-view + ABI5 CoreGraphics CSS paint**
surfaces (see [259-hybrid-native-controls-and-input-hardening.md](259-hybrid-native-controls-and-input-hardening.md)):

- `NativeCoreGraphicsFrame` now accepts `nativeInputControls: true` and
  `nativeViewAdopter: true` while keeping the canonical ABI5 C11 CSS/layout
  engine as the single source of truth for box geometry and CSS v4 paint
  (backgrounds, borders, gradients, shadows, transforms, filters, typography).
- `NativeUIKitSurface` mounts keyed `UITextField`, `UITextView`, `UIScrollView`,
  `UIButton`, and `<native-view>` (`NativeAppleViewRegistry`) subviews on top of
  the ABI5 `CGImage` layer, with multi-touch/gesture recognizers, keyboard
  avoidance, `safeAreaInsets` propagation, and unified VoiceOver
  `UIAccessibilityElement` ordering.
- `NativeAppKitSurface` mounts keyed `NSTextField` / `NSSecureTextField`,
  `NSTextView` (inside `NSScrollView` with `NSTextInputClient` IME/spellcheck),
  `NSButton`, and `<native-view>` subviews, with trackpad momentum/elastic
  scroll + CSS scroll-snap, `NSCursor` mapping, `:hover`/`:active`/`:focus`
  pseudo-class relayout, and `NSAccessibility`.
- Both surfaces preserve `hasTransientInteraction` gating during active
  compositions, pointer captures, and UIKit scroll deceleration, while allowing
  same-epoch viewport/style relayouts to preserve mounted `<native-view>`
  instances without weakening HMR module-replacement handoff gates.

