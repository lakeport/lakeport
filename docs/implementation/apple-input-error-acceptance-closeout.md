# Apple Input-Error Acceptance Closeout (Archived 219-Module SDK Component Receipt)

**Date:** 2026-11-22  
**Worktree / Parent:** `/home/ubuntu/.t3/worktrees/lakeport/t3-89c21670` (branch `t3/apple-conformance-closeout`, parent `e6cdf6c7`, including `a5a12da1` shared C/Swift input-error layout repair and `d16` typed props/registry/AX repairs)  
**Canonical Shared Layout C:** [`packages/lakeport-desktop/linux/layout_native.c`](../../packages/lakeport-desktop/linux/layout_native.c) (SHA-256 `95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37`, unchanged in this commit)  
**Blocker Closed:** Re-emitted actual Lean-compiled `App.c` (previously removed in prior cleanup), verified exact ABI/IR/archive binding, kernel-checked the 7 `App` state theorems, rebuilt & ran 74 unit + 59 compiled-Lean macOS AppKit checks, relinked fresh iOS 26.5 `x86_64` simulator `AppleHybridConformance.app`, and completed live `iPhone 17` visual pixel + AX geometry verification.

> **Explicit Scope Boundary:** This closeout is an **archived 219-module SDK/closure component visual and conformance receipt paired with the fresh `a5a12da1` canonical C11 layout engine and fresh Swift UIKit/AppKit host bridge**. It is **not** full current 220-module Lean renderer / whole-framework Apple archive conformance (see [ABI / Archive Binding](#1-exact-abi--ir--archive-binding-and-lean-c-re-emission)).
>
> **Subsequent Current 221-Module SDK Acceptance (2026-11-23):** Fresh macOS (`fw-macos-221.a`, `d61d1fea...`) and iOS Simulator (`fw-ios-221.a`, `3cad62bf...`) 221-module archives, Mach-O/`ld64`-map/`otool -tV` indexed-renderer post-link proofs, fresh Swift 6 unit (`74/74`) and AppKit (`57/57`) runs, and partial live `iPhone 17` visual verification (with explicitly separated reused 219-era `App.c`/`LakeportAppRoot.c`/`bundle.lpcss` and pinned Lean 4.35.0 runtime archives) are documented separately in [`apple-current221-sdk-acceptance.md`](./apple-current221-sdk-acceptance.md). All 219-module receipts below are retained verbatim as historical evidence.

---

## 1. Exact ABI / IR / Archive Binding and Lean C Re-emission

### 1.1 Archive vs. Closure Binding Check

Before compiling `App.lp`, the retained Apple framework archives were checked module-for-module against available closures:

| Component | Path / Identifier | Modules | SHA-256 |
| --- | --- | --- | --- |
| Archived closure (selected) | `/home/ubuntu/.cache/lakeport/tasks/unify-history.drzeyr/root-promotion/closure` | **219** | `receipt.json` verified intact |
| Current renderer77 closure (compared, not linked) | `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure` | **220** (+`LakeportHost.Renderer.Diff.FastPlacement`) | — |
| Retained macOS archive | `fw-macos.a` | **219** (0 diff vs archived closure) | `ab0776d91d2f60112bc3074b068a1d85163eaec8562d5a77e7bc46b73e07a975` |
| Retained iOS simulator archive | `fw-ios.a` | **219** (0 diff vs archived closure) | `e13589869d9a0dfb7824982c5d299cd1a4529050893201957174766362e1099d` |
| Borrowed CLI (`d287`) | `/home/ubuntu/.t3/worktrees/lakeport/t3-2449a4b1/packages/lakeport-cli/bin/lakeport` | — | `f042717e9e6ed3ed0fb7042c44c8ccee98f70739158f4c256fc3406f2f1ffd33` |
| Pinned Lean 4.35.0 | `/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean` | — | `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38` |

Because `fw-macos.a` and `fw-ios.a` bind the exact 219-module `unify-history` ABI (and the worktree SDK packages match `unify-history` byte-for-byte), we bound `prepare-native --target ios` via an isolated local task directory and toolchain overlay against that exact 219-module closure (`LAKEPORT_JOBS=1 LAKEPORT_LEAN_JOBS=1`, without mutating checked-in fixture files or `/home/ubuntu/.t3/projects/lakeport`).

### 1.2 Byte-for-Byte Re-emission Verification

| Artifact | Bytes | Expected Prior SHA-256 | Regenerated Actual SHA-256 | Match |
| --- | ---: | --- | --- | --- |
| Fixture `App.lp` (input) | — | `0b8c9b5d...` | `0b8c9b5d3ccf73c30c42bcccf09ec6eea249c6263042847269b11b0e73f1a653` | Exact |
| Fixture `app.css` (input) | — | `2cab776d...` | `2cab776d0226193d7214cb13e7e24101c7460d602ff367971044cab888cf927e` | Exact |
| `App.c` | 305,804 | `1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e` | `1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e` | **Exact** |
| `LakeportAppRoot.c` | 9,069 | `6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3` | `6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3` | **Exact** |
| `bundle.lpcss` (96 rules) | 14,162 | `b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415` | `b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415` | **Exact** |
| `App.olean` | 1,787,328 | *(newly preserved)* | `40ef39950dc2cdc9b3ee88b6ac5e1b626a432b0d0669d84e105fcb64a694d1ae` | Preserved |
| `LakeportAppRoot.olean` | 45,520 | *(newly preserved)* | `e4c31736418809fe17b5977464519775e2a77d44719310ead213b223b79afb86` | Preserved |

All regenerated C/olean/asset files, manifests, and logs are preserved locally under `/home/ubuntu/.cache/lakeport/tasks/apple-acceptance-closeout-20261122/artifacts/` (see `source-provenance.json`).

---

## 2. Lean 4.35 Kernel Axiom Audit & Trusted Host Boundary

Running pinned Lean 4.35.0 (`#check` + `#print axioms`) directly against the re-emitted `App.olean` (`40ef3995...`) produced `/home/ubuntu/.cache/lakeport/tasks/apple-acceptance-closeout-20261122/artifacts/proof-axioms.log` (SHA-256 `4f21b65621190ca76b3da93193a3794a069c856f14008945c16abc61857d7b26`):

| Exact Theorem Subject | Reported Axioms | Result |
| --- | --- | --- |
| `App.applyEvent_increment_clicks` | `[propext]` | PASS |
| `App.applyEvent_scrollClick_increments` | `[propext]` | PASS |
| `App.applyEvent_submitName_enter` | `[propext, Classical.choice, Quot.sound]` | PASS |
| `App.applyEvent_submitName_nonEnter` | `[propext]` | PASS |
| `App.applyEdit_name_updates` | *(none)* | PASS |
| `App.applyEdit_passcode_preserves_name` | *(none)* | PASS |
| `App.applyEvent_reset_restores_locked` | `[propext]` | PASS |

Zero `sorryAx`, zero `native_decide` / `Lean.ofReduceBool`, and zero custom axioms.

**Proof vs. Trusted Host Boundary:** These 7 kernel-checked theorems establish only the pure Lean `App.applyEvent` / `App.applyEdit` state-transition semantics. The canonical C11 layout/style engine (`layout_native.c`), Swift/CoreGraphics/CoreText/UIKit/AppKit host bridge, C/Swift compilers, and Apple OS/Simulator runtimes remain outside the Lean kernel proof and are validated empirically by the tests below.

---

## 3. macOS Build, Unit (74/74), Compiled-Lean AppKit (59/59), & Fresh iOS App Relink

Executed on linked `macos-vm` (`Xcode 26.6 / Build 17F113`, `Apple Swift version 6.3.3`, Swift `-warnings-as-errors`, C `-Werror`, `--jobs 2`) using [`packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh`](../../packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh) with `--jobs 2 --ios-app`.

### 3.1 Owned Test & Runner Repairs Landed in This Closeout

1. **[`packages/lakeport-ios/Tests/Standalone/AppleAppKitHybridConformanceMain.swift`](../../packages/lakeport-ios/Tests/Standalone/AppleAppKitHybridConformanceMain.swift):** The first live AppKit run caught an unrun test assertion bug from `a5a12da1`: `NativeAppKitSurface` mounts `NSTextField` at `desc.contentFrame` (`22.0pt = 36px - 2 * (6px pad + 1px border)`) inside the CoreGraphics-drawn `boxFrame` (`36.0pt`), whereas `a5a12da1`'s unrun test asserted `nf.height == 36`. Updated the test to assert **both** canonical `NativeFrameNode` border-box height (`36.0pt`) and AppKit `NSTextField` `contentFrame` (`22.0pt`) before/during/after error, verify Passcode border-box flow shift (`115.0 -> 134.0`, `shift = 19.0 == errH`), verify error label `[108.0, 124.0]` sits strictly between Display name border-box bottom (`105.0`) and Passcode border-box top (`134.0`), verify hit-test pass-through on the error row (`NativeAppKitSurface`) and shifted Passcode hit-testing, and add a narrow-width (`120x820`) wrapped multi-line error expansion check (`singleErrH=19.0 -> wrapErrH=34.0`, `boxH=36.0`, `passBoxMinY=187.0`).
2. **[`packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh`](../../packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh):** Bound `canonicalSharedLayoutC` (`packages/lakeport-desktop/linux/layout_native.c` SHA-256) directly into `receipt.json`.

### 3.2 Fresh Built Outputs & Gate Results (`macos-receipt.json`)

- `freshSourcesManifestSHA256`: `5ab147de35321f811c842597076400866886dbb812b1f0712e4cd8801da549e9` (118 fresh worktree C/Swift files hashed)
- `AppleHybridUnitRegression` (`8f18ea82c4fc0deca9e596f914a845275a64b0d284fa2566fd8f859933788a68`): **74/74 PASS**
- `AppleAppKitHybridConformance` (`91b0ba42add8fe46817740b8d8ad409d23c7e6ee31ca554b55414b28fde8df3f`): **59/59 PASS** + symbol gate OK
- `AppleHybridConformance.app/AppleHybridConformance` (`x86_64-apple-ios17.0-simulator`, pre-codesign `14a22caadb698d08bbee1f0d7e9c1d56f5f9903a6fec1c46f2bb0a86801ea63f`, post-codesign `91fb46a26be1cf06abeaf97a6c30be04e9ecc0cfb560f47417a9928b24622026`): compiled fresh with `-warnings-as-errors` / `-Werror`, symbol gate OK, ad-hoc signed.

---

## 4. Live `iPhone 17` (iOS 26.5 Simulator) Visual Pixel & AX Geometry Verification

Installed fresh `AppleHybridConformance.app` (`91fb46a2...`) onto `iPhone 17` (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`, `macos-vm`), drove all interactions exclusively via T3 `device_open` -> bound `agent-device`, visually inspected every captured `@3x` (`1206x2622`) screenshot, and preserved all screenshots + AX JSON snapshots under `/home/ubuntu/.cache/lakeport/tasks/apple-acceptance-closeout-20261122/evidence/`:

| Step | Evidence PNG (`@3x`, SHA-256 prefix) | Observed AX Geometry & Visual Pixel Facts |
| --- | --- | --- |
| Initial portrait | `01-initial-portrait.png` (`801b29bc...`) | Blue header, `Display name` `(14,131,374,36)`, `Passcode` `(14,177,374,36)`, `Locked code` `(14,223,374,34)`, `Bio notes` `(14,267,374,68)`, `NV#1 upd=3 ready=true clicks=0;enter=0;scroll=0` `(14,389,374,44)`, `FOOTER_RED_SENTINEL` `y=590`. |
| Error `"bad"` | `02-validation-error.png` (`c6b56c01...`) | Red `"Name cannot be bad"` renders at `(14,170,374,16)` (`[170,186]`) cleanly below `Display name` `(14,131,374,36)` (`[131,167]`, CSS 36px control height preserved) and `10pt` cleanly above shifted `Passcode` `(14,196,374,36)` (`+19pt` shift, **zero border crossing**). `NV#1 upd=8` preserved. |
| Error band touch | `03a-after-error-band-tap.png` (`846a5419...`) | With `Passcode` focused, tapping directly on the red error band `(80, 178)` kept `Display name` unfocused (`F=1` unchanged, gray border) and `Passcode` focused. |
| Shifted Passcode secure entry | `03b-passcode-masked-with-error.png` (`01235c03...`), `03c-passcode-masked-7chars.png` (`eee7a8f9...`) | Shifted `Passcode` (`SecureTextField` at `y=196, h=36`) accepted secure input rendered as masked bullets (`•••••••••••••`, `PL=13`), zero plaintext leak, `NV#1 upd=26` preserved. |
| Clear error + Return | `04-error-cleared-restored-flow.png` (`51806573...`) | Replacing `"bad"` -> `"Alice"` + Return (`E=1`) removed `"Name cannot be bad"`, kept `Display name` at `(14,131,374,36)`, and snapped `Passcode` back from `y=196` -> `y=177` (`h=36`) and `Locked code` back to `y=223`. `NV#1 upd=35 enter=1`. |
| `readOnly` + multiline + buttons | `05a-edits-before-scroll.png` (`254901e1...`), `05b-bio-multiline.png` (`aaf461d6...`) | `Locked code` rejected `"HACK"` (`L=LOCKED-42` unchanged); `Bio notes` (`UITextView`) accepted two lines (`ine 1\nLine 2`); `Increment counter` (`C=1`), `Disabled action` (`DH=0`, non-input tap dismissed keyboard cleanly). `NV#1 upd=61 clicks=1;enter=1`. |
| Scroll clip + bottom action | `05c-scrolled.png` (`b6a70eb3...`), `05d-scroll-clicked.png` (`323d11d1...`) | Pre-scroll tap at off-clip `(201, 695)` left `SC=0`; panning `#scroll-box` revealed `Row 4`, `Row 5`, and `"Scroll bottom action"` at `(23,532,356,38)` with crisp top/bottom border clipping and zero bleed over `FOOTER_RED_SENTINEL` (`y=604`); tapping `(201, 551)` updated `SC=1` and `NV#1 upd=72 scroll=1`. |
| Landscape rotation | `06-landscape.png` (`fc851e10...`) | Rotated to `landscape-left`: controls expanded to `w=722` inside landscape safe area (`x=76`), preserving `SC=1` and `NV#1 upd=73`. |
| Dark appearance | `07-dark-mode.png` (`f312589c...`) | iOS Dark appearance applied to system status bar and home indicator chrome cleanly; `NV#1 upd=80` preserved. |
| Reset + Light restore | `08-reset-light.png` (`0b5de040...`) | Reset restored `N=|PL=0|L=LOCKED-42|B=|C=0|E=0|F=0|SC=0|DH=0`, initial `y=131`/`177`/`223` control positions, placeholders, light chrome, and the same `NV#1` instance (`upd=79`). |

---

## 5. Remaining Unrun Gates (Not Claimed by This Closeout)

- **Full current 220-module Lean renderer Apple framework archive rebuild:** Rebuilding `fw-macos.a` / `fw-ios.a` for the 220-module `web-acceptance-20261122/closure` (which adds `LakeportHost.Renderer.Diff.FastPlacement`) was outside this bounded closeout's single-app-emission budget.
- **Physical ARM64 iOS hardware / provisioning:** Verified on `x86_64-apple-ios17.0-simulator` (`iPhone 17`, iOS 26.5), not a physical ARM64 device.
- **Interactive VoiceOver spoken-output & swipe-gesture usability:** Unified AX elements and bounds were verified via accessibility snapshots, not live VoiceOver speech/gesture navigation.
- **iOS hardware keyboard shortcuts & CJK IME marked-text composition:** Not exercised interactively on simulator/device in this pass.

---

## 6. Resource Telemetry & Cleanup

- **Local host:** Preflight before emission `MemAvailable=44673MiB` (`cgroup_headroom=19177MiB`, `oom_kill=11`); post-closeout `MemAvailable=47069MiB`, agents slice `38628MiB / 57115MiB`, `oom=0`, `oom_kill=11` (zero OOM events added). Only scratch directories (`app-src/`, `cli-task/`, `tmp/`) were removed; all regenerated C/oleans/assets/manifests/proof logs/screenshots remain preserved under `/home/ubuntu/.cache/lakeport/tasks/apple-acceptance-closeout-20261122/{artifacts,evidence,logs}/`.
- **Remote `macos-vm`:** Preflight `68%` free RAM / `63 GiB` free disk; post-cleanup `69%` free RAM / `63 GiB` free disk. Removed only `~/lakeport-tasks/apple-acceptance-closeout-20261122` (left `~/lakeport-tasks/apple-conformance-20261122` and runtime dirs untouched).
- **Simulators:** Closed our `device_open` session and shut down `iPhone 17` (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`, `booted=false`); left `iPhone 17e` (`9DB68F25-E924-4093-8BEE-B20493AA16A3`, `booted=true`) completely untouched.
