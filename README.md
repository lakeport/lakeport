<img src="assets/icon.svg" width="64" height="64" alt="">

# Lakeport

Lakeport is a cross-platform UI application framework written in Lean 4.35 with shared ABI5 / Schema3 runtime contracts across Web (Wasm), Linux (GTK4), Windows (Win32 + Direct2D/DirectWrite), macOS (AppKit + CoreGraphics/CoreText), iOS (UIKit + CoreGraphics/CoreText), and Android (JNI + Android Views/Canvas).

Application releases follow the [frontend-first contract release strategy](docs/release-strategy.md): shared versioned contracts, frontend compatibility before backend rollout, and backend-advertised capabilities before enabling new features.

## Architecture Overview

- **Pure Lean Core & Reactive Layer** (`packages/lakeport-core`, `lakeport-codec`, `lakeport-signals`, `lakeport-memo`, `lakeport-app`, `lakeport-app-memo`, `lakeport-producer`, `lakeport-view`, `lakeport-style`): Fine-grained reactive DAG and memo engine wired into `StyledApp`, `ComponentStore` lifecycle/refs/error boundaries, typed `A11yProps` and extended DOM/pointer/IME/undo-redo event IR, recycled `NodeId` allocation with `Authority.compact` and `IdentityTable.prune`, and zero-`sorry` kernel proofs verified by `tools/lean-verify/VerifyPackages.lean`.
- **Primitives & Component System** (`packages/lakeport-primitives`, `lakeport-shadcn`): Accessible headless primitives with first-class `A11yProps` projection, `FocusScope`/`Popper`/`PortalStack`, semantic HTML elements, continuous `Slider`, exact basis-point `Progress`, kernel-checked `LakeportPrimitives.Laws`, and a 36-component `lakeport-shadcn` registry.
- **Shared C11 ABI5 / Schema3 Engine** (`packages/lakeport-web/host`, `packages/lakeport-host/native`): Thread-safe per-instance `lakeport_runtime.c` with quarantine reclamation, canonical `lp2_wire_native.{c,h}` wire codec, `setjmp`-free checked layout construction, and lockstep 27-event / 15-element semantic projection across Lean, C, JS, Java, and Swift.
- **Platform Hosts**:
  - **Web** (`packages/lakeport-cli/web-runtime`, `packages/lakeport-web`): Multi-instance Wasm embedding, full 27-event DOM projection, Binaryen `wasm-split` code splitting, reduced-motion FLIP guards.
  - **Linux** (`packages/lakeport-desktop/linux`): Modular GTK4 host (`linux/host/*.{h,inc}`) with hybrid `GtkText`/`GtkTextView` controls, AT-SPI2 accessibility, grouped gestures, and dirty-flag frame rendering.
  - **Windows** (`packages/lakeport-desktop/windows`): Modular Win32 + Direct2D/DirectWrite host (`windows/host/*.{h,inc}`) with hybrid `EDIT` HWNDs, UIA provider tree, event-driven frame scheduling, and multi-window refcounting.
  - **Apple (iOS & macOS)** (`packages/lakeport-ios`, `packages/lakeport-desktop/macos`): Swift 6 ABI5 session host (`NativeDisplayClock`, `NativeBitmapRasterizer` CA scroll compositing, `NativeGestureCoordinator`, `NativeAccessibilityBridge`, `NativeHybridOverlayHost`), per-slot `pthread_t` C ownership, and ABI5 macOS `.app` packaging.
  - **Android** (`packages/lakeport-android`): JNI mutex-backed native runtime (`LpCssStylesheet` cache, `JniCache`, per-slot `pthread_t` ownership), scoped `LakeportPluginRegistry`, zero-allocation `NativeBackgroundDrawable`, `NativeSemantic.A11y` -> `AccessibilityNodeInfo` projection, and dirty-geometry layout updates.
- **CLI, LSP, MCP & Plugins** (`packages/lakeport-cli`, `tools/lakeport-lsp`, `packages/lakeport-motion`, `packages/lakeport-virtual`, `packages/lakeport-plugin-*`): Unified `lakeport` CLI with shared CLI/LSP TSX schema (`--dump-tsx-schema`), ABI5/Schema3 MCP tooling, portable `build.sh` / `build.ps1`, real Binaryen `wasm-split`, deduplicated `lp_gesture_spring` physics, and Gradle/SwiftPM native dependency delegation.

## Documentation & Evidence

- [Architecture](docs/architecture.md) and [Implementation Roadmap](docs/implementation-roadmap.md)
- [Implementation Evidence Index](docs/implementation/README.md) — dated verification receipts, platform boundaries, and open gates
- [Research Archive (LP-001–017)](docs/research/README.md) and [Decisions & Counsel](docs/research/08-decisions-and-counsel.md)

## Status & Boundaries

All six platform families are implemented on ABI5 / Schema3 and covered by automated Lean proof checks, sanitizer-backed C/JNI/GTK/Node test suites, and packager pipelines. Physical-device sign-off, App Store / Play Store signing and release distribution, and full 3-browser CSS conformance parity remain tracked in dedicated verification gates rather than claimed complete here.
