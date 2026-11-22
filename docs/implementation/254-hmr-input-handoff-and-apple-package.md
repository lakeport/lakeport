# Input handoff and the current Apple framework package

2026-11-18. Native Apple HMR remains unfinished. The Linux executions below use
real compiled Lean modules and the actual Swift framework objects; they do not
establish Core Text, UIKit/AppKit, Mach-O or signing conformance. Russell's Mac
access deferral remains in force for this work.

## Input correction and candidate admission

A rejected completed edit can produce a `noCommit` reply containing corrective
renderer operations. Lean stages an empty held batch at the existing delivery
commit and waits for its acknowledgement. That reply has no prepared snapshot:
`Session2/Prepare.lean` prepares snapshots for coordinator **committed** replies.
An earlier coordination description included remount; that description was too
broad. The shared C binding check now admits this actual noCommit shape while
retaining epoch/sequence, phase, empty-held-count, commit and operation checks.
It refuses a noCommit snapshot or presented commands. The existing committed
snapshot binding checks remain. This is not a new audit of every delivery mode.

The Swift session carries typed input/composition captures with the actual Lean
composition sequence. It refuses code, CSS and viewport replacement while a
composition or a physical input draft remains, and checks this again at commit.
A wrong composition-end sequence cannot clear the gate. A completed denied edit
obeys Lean's corrective value; the host does not keep an unauthorized draft by
overriding the semantic decision. Old frame leases remain readable after model
retirement. Platform-only transient interactions still have an explicit gate;
automatic focus/selection/scroll/native-view reconciliation is unfinished.

Web HMR checks the actual renderer's input values and composition state before
checkpointing, while comparing the admission cut, and after replacing the root
children. The cut includes renderer identity. Input mutation during publication
rolls back to the old root instead of installing a candidate that lost a draft.
These checks supplement generation-owned callbacks and private candidate trees.

Evidence under `/home/ubuntu/.cache/lakeport/tasks/cross-hmr`:

- `apple/input-handoff/receipt.json`, SHA256
  `650a62c21a5f5a9dcedf64de248bc5c449b422503a7eb1c63434e489d13b751f`:
  shared C binding mutations under ASan/UBSan and Wasm; actual native rejected
  edit with identical before/after Cairo pixels; same-process retained1 to new3
  behavior; actual compiled Lean Wasm input/draft/publication-race checks. The
  earlier native fixture missing its companion stylesheet remains a failed run.
- `apple/input-handoff/swift-native-session-fc9lO7ec/composition-receipt.json`,
  SHA256 `9b149cd211dd6dd5d8def4b8ff2dedbfae5894a224db2dae3368b919705767c6`:
  real Swift/C/Pango/Lean Unicode composition, stale sequence, CSS prepared before
  composition, retained-state HMR and old-frame/callback checks. OS IME unrun.
- `apple/input-handoff/full-suite/receipt.json`, SHA256
  `f73d3cce8d1e8685294df36794dabd4b22b6957a397ef371947bdbaf63551a68`:
  published e451 CLI full **40/40**, default private SSG, twelve captured critical
  inputs unchanged. This is not a hash claim about every shared checkout file.
- `empty-checkpoint/cache-fix/web-current/receipt.json`, SHA256
  `5012fe9c321d5edc09e3e36628f9bc50eb74c3d1820477e35b3639b07bf20ba5`:
  fresh schema3 Unit Wasm empty save/restore, changed view, incompatible refusal
  and retained interactivity. Those distributions predate the input guard delta.

The Wasm input test is reusable with two real builds of the input fixture:

```sh
node packages/lakeport-cli/tests/hmr_input_state.test.mjs /absolute/web-v1 /absolute/web-v2
```

## Owning text callbacks and package selection

`NativeTextProvider` supplies the shared C callback contract. A retained engine
or frame owns its Swift backend. Platform callbacks require their main owner;
foreign calls refuse without entering the backend or mutating output metrics.
Final release from a reader is marshalled to main while retaining the context.
Failed resource or invalid-metric candidates preserve the installed frame.
`apple/swift-native-session-ROXlNoY7/text-provider-receipt.json`, SHA256
`477e8d47e833435a0aeaa5b2e6c2d95c24893e6fa0eae2ddbd44dc1bd9448f89`,
records actual Swift6/C/Pango/Lean execution and final lease release.

The default Swift package now selects the current byte bridge, canonical shared
C translation units and current Swift session. It excludes the retired ABI4
adapter, miniature Lean runtime and synthetic demo root. The custom C module map
exposes the current headers. Each shared C wrapper includes the canonical source,
including its private canonical attribute header; Apple has no copied decoder or
CSS/layout engine. Production compilation excludes the native module loader.
An executable must link its real compiled Lean application/runtime table
(`lp_dev_module_api`), optionally through `LP_APPLE_APPLICATION_ARCHIVE`.
`LP_APPLE_NATIVE_DEV=1` enables the development loader explicitly.

Legacy Swift renderer/session/layout-oracle sources and tests remain preserved,
but are excluded from the current package product until their migration. The old
app shell and CLI Apple packagers still need migration; neither is made current
merely by this library build. Their direct source enumeration must be replaced
with the modern selection and authenticated immutable native SDK staging.

`apple/package-current/native-package-mnYHJ2pU/receipt.json`, SHA256
`7452997bb63e4660f689bb6aa5b2e8c8696fb0c0d5775949a6d84fa731aaaed2`,
records production **and** development SwiftPM framework objects linked into
real Linux executions: retained6 to new8 behavior; CSS/viewport, incompatible,
measurement, presentation and stale-candidate checks; retired callbacks and frame
leases. Captured source drift is zero. Production symbol inspection excludes
the dev loader/retired adapter. The initial development `lstat` declaration
failure is preserved; the manifest now supplies the required POSIX declaration
flag. A wrong initial fixture pathname also remains recorded.

A fresh follow-up at `apple/package-current/native-package-rF7qAqJh/receipt.json`
also passes both executions with zero captured source drift and explicit private
SwiftPM/manifest/compiler cache paths. It captures the later Core Text hard-break
clamp correction; that conditional Apple body is still unexecuted on Linux.
`apple/coretext-source/clamp-final/receipt.json` separately records syntax-only
parsing of the correction (SHA256
`2eb425b9ace796d392299930858bc162f131ca398c9a50cc5d51be28b2d50be8`).

```sh
SWIFT=/absolute/swift LAKEPORT_BRIDGE_TASK_ROOT=/absolute/disk-task-directory \
  bash packages/lakeport-ios/Tests/Standalone/run_native_package.sh \
  /absolute/v1.so /absolute/v2.so /absolute/incompatible.so \
  /absolute/white.lpcss /absolute/blue.lpcss /absolute/font-directory
```

## Core Text source and unrun gates

The new Core Text backend accepts the already resolved shared C typography
request, shapes platform lines, and produces owning glyph plans for a future
private presentation. It applies font scale once, leaves cache/rounding and box
geometry to C, and retains no request pointer. Font environments snapshot explicit
asset bytes and selected system faces, use no process-global font registration,
and require an explicit fallback family. Configuration changes need a new
provider/environment ID. Font-family decoding preserves order, quoted commas,
CSS escapes and significant spaces. Face weight selection uses the directional
rules in [CSS Fonts 4](https://www.w3.org/TR/2026/WD-css-fonts-4-20261112/#font-weight-matching).

Apple documents [contextual Core Text line breaking](https://developer.apple.com/documentation/coretext/cttypesettersuggestlinebreak%28_%3A_%3A_%3A%29),
[immutable line creation](https://developer.apple.com/documentation/coretext/cttypesettercreateline%28_%3A_%3A%29),
[graphics-font conversion](https://developer.apple.com/documentation/coretext/ctfontcreatewithgraphicsfont%28_%3A_%3A_%3A_%3A%29)
and [line truncation](https://developer.apple.com/documentation/coretext/ctlinecreatetruncatedline%28_%3A_%3A_%3A_%3A%29).
Those mechanisms support this design; they are not Lakeport execution receipts.
The line builder uses an explicit empty CTLine because a zero-length typesetter
range means the remaining string. The platform glyph objects stay on MainActor,
consistent with Apple's [Core Text threading guidance](https://developer.apple.com/documentation/CoreText).

`apple/coretext-source/native-font-families-S9a5Xhdz/receipt.json`, SHA256
`5e67f26fc77cbf0eef54cc7f6dca698f5d301373bea01bc8e8d5c8231a8d2d88`,
records **37 portable executed checks** and syntax parsing of captured Apple
branches. Linux conditional compilation does **not** typecheck Apple APIs.
Core Text font metrics/fallback, shaping, bidi, soft hyphens, spacing, wrapping,
clamp/ellipsis and painting parity remain unrun gates. Variable-font face-range
matching is not established by the static-face selector tests.

```sh
SWIFTC=/absolute/swiftc LAKEPORT_BRIDGE_TASK_ROOT=/absolute/disk-task-directory \
  bash packages/lakeport-ios/Tests/Standalone/run_native_font_families.sh
```

Next work is the UIKit/AppKit painter and private presentation/control adoption,
modern app shell/packagers, authenticated generation delivery, Mach-O export,
dependency/TLS isolation and signed native modules. Apple execution remains
deferred; Android device, broad OS input, cross-version migration relations,
pending-effect reconciliation, reclamation and fault containment remain separate
open gates. The HMR goal remains active.
