# 140 — Pure Lean 4.35 Tooling Migration, Minimal POSIX/zlib FFI Boundary, and Cryptographic SHA-256 Python Retirement Protocol

**Date:** 2026-11-12  
**Authority:** User architectural direction (`D03 D/X`, `D09 D`, [`AGENTS.md`](file:///home/ubuntu/.t3/projects/lakeport/AGENTS.md) storage & receipt-immutability rules)  
**Status:** Architectural & verification specification for `packages/lakeport-cli` and `tools/lean-verify`  
**Predecessors:** [architecture.md](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md), [implementation-roadmap.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation-roadmap.md), [08-decisions-and-counsel.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md), [132-lp2-stage3-verification-natlit-wasm32-fix-and-stage4-live-release.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/132-lp2-stage3-verification-natlit-wasm32-fix-and-stage4-live-release.md), [133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md), [135-unified-project-layout-lp-tsx-and-package-model.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/135-unified-project-layout-lp-tsx-and-package-model.md), [136-lpcss-v1-and-styled-wire-contract.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md), [137-unified-lp-tsx-css-and-android-lynx-verification.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/137-unified-lp-tsx-css-and-android-lynx-verification.md), [139-css-motion-and-pseudo-elements.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md)

---

## 1. Architectural Motivation & "All Lean" Tooling Consolidation

### 1.1 Why Historical Python Build, Lowering, Packaging & Verification Scripts Must Be Retired

During Lakeport's research spikes (`experiments/**`), semantic package checkpoints (`packages/lakeport-*`), and initial `.lp` TSX / `.lpcss` v1 bring-up, ad-hoc Python 3 scripts accumulated to **3,760 `.py` files** across `experiments/`, `examples/`, and `packages/`. While expedient during bounded feasibility probes, retaining an uncompiled Python scripting layer alongside Lean 4.35 introduces four structural hazards against [architecture.md §"Authority, evidence and recommendation"](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L5-L14) (`D03`, `M7`, `M9`) and [08-decisions-and-counsel.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md):

1. **Dual-Language Parser, Serializer & Binary-Codec Drift:**
   - When `.lp` TSX elaboration, `.css` → `.lpcss` v1 binary lowering ([Doc 136 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md#L79-L126), [Doc 139 §3](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L65-L119)), `W3-NATLIT-LEAK` C-to-C rewriting ([Doc 132 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/132-lp2-stage3-verification-natlit-wasm32-fix-and-stage4-live-release.md#L23-L36)), GNU `ar` archive inspection, and `#print axioms` verification live in dynamically typed Python regular expressions and `struct.pack` calls rather than compiled stock Lean 4.35 data structures, grammar and integer-width assumptions bifurcate across two languages.
   - Authoring compilers, binary codecs, and receipt verifiers in stock Lean 4.35 consolidates AST definitions ([`LakeportCli/Types.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Types.lean)), total `Except`-returning decoders, and round-trip self-checks inside a single statically typed, kernel-checked language.
2. **Ambient `sys.path` Injection & `.pyc` / `__pycache__` Mutation Hazards Inside Receipt-Pinned Trees:**
   - By default, invoking `python3 path/to/script.py` prepends the script's parent directory to `sys.path` (allowing accidental module shadowing) and writes version-stamped `__pycache__/*.cpython-312.pyc` files directly into the source directory.
   - Inside directories bound by recursive `walkTree` SHA-256 receipts ([Doc 132 §1](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/132-lp2-stage3-verification-natlit-wasm32-fix-and-stage4-live-release.md#L11)), a single invocation without `-I -B` or `PYTHONDONTWRITEBYTECODE=1` silently mutates directory contents and invalidates tree digests. Compiled native Lean binaries (`packages/lakeport-cli/bin/lakeport`, `tools/lean-verify/bin/{verify-packages,verify-stage3b,retire-python}`) never synthesize bytecode sidecar files inside watched source trees.
3. **Host Python Interpreter & Supply-Chain Trust Elimination:**
   - Python minor-version behavior (`3.10` vs `3.11` vs `3.12` vs macOS Xcode Command Line Tools Python `3.9` on `macos-vm`), locale-sensitive default encodings, `zipfile` metadata variability, and ambient site-packages enlarge the unpinned host execution surface (`M9`).
   - Compiling the CLI and verification suite with the already-pinned Lean 4.35.0 toolchain (`lean` + `leanc`) reduces host interpreter dependencies for build and verification orchestration to **zero**.
4. **`M7` Offline Evidence Verification Boundary ([08-decisions-and-counsel.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md#L75-L94), [Probe 30](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/30-discovery-api-probe.md)):**
   - Importing `.olean` artifacts with extension loading enabled can execute registered Lean `[init]` initializers; conversely, offline receipt and bundle verification must inspect files, hashes, archives, and symbol tables purely as untrusted byte streams without importing target `.olean`s or running Python glue scripts. Standalone compiled Lean verification binaries enforce this exact separation.

| Architectural Axis | Legacy Python Scripting Stack (`3,760` `.py` files) | Consolidated Pure Lean 4.35 Tooling (`lakeport` + `lean-verify`) |
| :--- | :--- | :--- |
| **Implementation Language** | Dynamically typed Python 3 (`cli.py`, `lp_tsx.py`, `lp_css.py`, `verify-*.py`) | Compiled stock Lean 4.35.0 + minimal audited C11 FFI ([`cli_ffi.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c)) |
| **Source-Tree Side Effects** | Emits `__pycache__/*.pyc` unless `-B` / `sys.dont_write_bytecode` is enforced everywhere | **Zero** bytecode sidecars; all scratch files confined to disk-backed `$LAKEPORT_TASK_DIR` |
| **Ambient Import Surface** | Mutable `sys.path`, `PYTHONPATH`, site-packages, locale-dependent `open()` | Static `.olean` / ELF linkage; child environments scrub `LEAN_SYSROOT`, `LD_PRELOAD`, `LD_AUDIT` |
| **APK / ZIP Packaging** | Python `zipfile` (`package_apk.py`) with ad-hoc header patching | Deterministic C11 + `zlib` (`deflateInit2` `-MAX_WBITS`, IEEE 802.3 CRC-32, 4-byte `zipalign`) |
| **Wasm32 `Nat`-Literal Pass** | `wasm32_natlit_persist.py` regex script | Pure Lean `LakeportCli.Wasm32NatLit` enforcing 5 machine-checked invariants + `unlower ∘ lower = id` |
| **Historical Receipt Integrity** | Vulnerable to `.pyc` pollution or path breakage if scripts are deleted naïvely | Cryptographic SHA-256 retirement manifest (`140-python-retirement-manifest.json`); `0` receipts edited |

### 1.2 Explicit Logical & Executable Trust Inventory (`D03` & Counsel Disposition)

Per [architecture.md §"Authority, evidence and recommendation"](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L13) (*"Do not claim every executable layer is Lean or verified"*) and [08-decisions-and-counsel.md §"Fable consultation disposition"](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md#L28) (*"Trust objection accepted: `partial`, `unsafe`, `extern`, `implemented_by`, `native_decide`, `sorry` are not equivalent"*), retiring Python narrows the build and verification supply chain **without** conflating Lean authoring with verified machine code. Lakeport maintains disjoint logical-axiom and executable-trust inventories:

1. **Logical Kernel Trust (Pure Semantic & Proof Packages `M0–M8`):**
   - Checked by stock Lean 4.35.0's kernel; transitive `#print axioms` closure on every accepted theorem is restricted to `{propext, Classical.choice, Quot.sound}` (`0` `sorryAx`, `0` `Lean.ofReduceBool`, `0` `@[extern]`, `0` `@[implemented_by]`, `0` `unsafe` in pure proof closures).
2. **Pinned Stock Lean 4.35.0 Compiler & Runtime (`toolchainPins` in [`Toolchain.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L82-L88)):**
   - Host compiler binary `lean` (`bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`), `leanc`, and shared libraries `libleanshared.so` (`efef27df...`), `libleanshared_1.so` (`691bf49d...`), `libleanshared_2.so` (`141cbfdb...`), and `libInit_shared.so` (`7831b707...`), SHA-256-verified before and after every compiler invocation.
3. **Generated C & Host C11 Toolchain:**
   - Lean's `EmitC` backend (`lean -c`), host C11 compiler/linker invoked by `leanc`, and `partial` / `IO` operational loops inside build/CLI executables (which belong to the `M7`/`M9` build-tool class, never imported by application `M0–M4` code).
4. **Minimal Audited C11 FFI Boundary ([`packages/lakeport-cli/c/cli_ffi.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c) & `tools/lean-verify/c/lean_verify_ffi.c`):**
   - Narrow `@[extern "lp_*"]` bindings in [`LakeportCli/Ffi.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean) covering self-contained FIPS 180-4 SHA-256, IEEE-754 `binary32` bit casts, POSIX `lstat`/`readlink`/`statvfs`/`clock_gettime`/TCP sockets, and `zlib` (`-lz`) raw deflate/inflate + CRC-32 for deterministic APK/ZIP handling.
5. **Cross-Platform Target Compilers, Linkers & SDKs (`webrtPins` & Native SDKs):**
   - **WebAssembly (`wasm32`):** Emscripten `3.1.44` (`emcc`, `emar`, `llvm-nm`) and pinned static archives `libInit.a` (`46b3d7af...`), `libleanrt.a` (`7e64eb49...`), `libuv.a` (`4f6dded4...`), `cflags.txt` (`d903c08d...`), plus frozen LP2 ABI v4 glue [`lp2.h`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2.h) (`6033d2db...`) and [`lp2_shim.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2_shim.c) (`149b64fa...`).
   - **Android (`arm64-v8a` / `x86_64`):** Android NDK LLVM `clang`, JDK `javac`, Android SDK Build-Tools (`d8`, `aapt2`, `apksigner`), and clean-room Java host runtime ([`packages/lakeport-android/`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android)).
   - **Apple iOS / macOS (`arm64` / `x86_64`):** Xcode toolchain (`clang`, `libtool`, `swiftc`, `codesign`, `xcrun simctl` for build/install) on linked `macos-vm` plus clean-room Swift runtime ([`packages/lakeport-ios/`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios)).
   - **Desktop (`linux` / `macos` / `windows`):** Native host C/C++/Swift/toolkit compilers and OS windowing libraries.

> [!IMPORTANT]
> **Strict Module-Class Isolation:** Application semantic modules (`M0–M4`), [`packages/lakeport-style`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style), and [`packages/lakeport-router`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-router) never import `LakeportCli.*`, `Lean.*`, `Lake.*`, or [`cli_ffi.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c). All build-time `@[extern]` symbols exist exclusively inside the standalone host CLI and verification executables.

---

## 2. Pure Lean 4.35 `lakeport` CLI Architecture (`packages/lakeport-cli/`)

The unified [`packages/lakeport-cli/`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli) package compiles to a single self-contained native executable (`packages/lakeport-cli/bin/lakeport`) implementing `lakeport check`, `lakeport build {web,android,ios,desktop}`, `lakeport dev`, `lakeport prepare-native`, and `lakeport inspect-lpcss`.

```mermaid
flowchart LR
  subgraph Inputs["Unified Project Inputs (Doc 135)"]
    Toml["lakefile.toml + [lakeport]"]
    Lp["src/**/*.lp + .{target}.lp"]
    LeanSrc["src/**/*.lean + *Laws.lean"]
    CssSrc["app.css + src/**/*.css"]
  end

  subgraph Cli["Compiled Stock Lean 4.35 CLI (packages/lakeport-cli)"]
    Proj["LakeportCli.Toml and Project"]
    Tsx["LakeportCli.Tsx (1:1 Span Map)"]
    Css["LakeportCli.Css and Utilities"]
    LpCss["LakeportCli.LpCss (Encode + Verify)"]
    Tc["LakeportCli.Toolchain (Dual flock + Pins)"]
    NatLit["LakeportCli.Wasm32NatLit (5 Invariants)"]
    Pkg["LakeportCli.Build and Ffi (zlib APK / .app)"]
  end

  subgraph Outputs["Verified Target Artifacts (dist/)"]
    WebOut["dist/web/ (app_lp2.wasm + bundle.css)"]
    AndOut["dist/android/ ({app}.apk + bundle.lpcss)"]
    IosOut["dist/ios/ ({App}.app + bundle.lpcss)"]
    DeskOut["dist/desktop/ ({app} + bundle.lpcss)"]
  end

  Toml --> Proj
  Lp --> Proj --> Tsx
  CssSrc --> Css --> LpCss
  Css --> Tsx
  LeanSrc --> Tc
  Tsx --> Tc
  Tc --> NatLit --> WebOut
  LpCss --> WebOut
  LpCss --> Pkg
  Tc --> Pkg
  Pkg --> AndOut
  Pkg --> IosOut
  Pkg --> DeskOut
```

### 2.1 Legacy Python-to-Lean Module Replacement Map

Every legacy Python script across `packages/lakeport-cli/lakeport_cli/`, `packages/lakeport-android/tools/`, and `packages/lakeport-ios/tools/` maps cleanly onto a dedicated Lean 4.35 module under [`packages/lakeport-cli/src/LakeportCli/`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli):

| Retired Python Script | Pure Lean 4.35 Replacement Module | Core Responsibilities & Upgraded Static Guarantees |
| :--- | :--- | :--- |
| `lakeport_cli/cli.py` | `LakeportCli.Main` (`Main.lean`) | Deterministic CLI flag parser, subcommand router (`check`, `build`, `dev`, `prepare-native`, `inspect-lpcss`), `--json` structured diagnostics, non-zero exit codes on any `Diag` error |
| `lakeport_cli/project.py` | `LakeportCli.Toml` & `LakeportCli.Project` | Strict TOML v1.0 subset parser for `lakefile.toml` + `[lakeport]`, recursive `[[require]]` package graph loader, target variant override resolver (`.web.lp`, `.android.lp`, `.ios.lp`, `.desktop.lp`), topological DAG sorter with cycle detection |
| `lakeport_cli/lp_tsx.py` | `LakeportCli.Tsx` | Pure Lean `.lp` TSX lexer/parser, JSX tag/attribute/splice lowering to `LakeportStyle.StyledView`, 1:1 `Segment` span table, binary-search `.lean` → `.lp` diagnostic mapper, compile-time CSS class check |
| `lakeport_cli/lp_css.py` | `LakeportCli.Css` | Single-pass recursive-descent W3C CSS parser (`CssNode`, `@layer`, `@media`, `@keyframes`), deterministic `<Module>_<local>_<sha256_6>` class scoping, Cascade L5 specificity/layer flattener |
| `lakeport_cli/utilities.py` | `LakeportCli.Utilities` | Deterministic Tailwind-compatible `@layer utilities` generator scanning class tokens referenced in `.lp` / `.lean` sources |
| `lakeport_cli/lpcss.py` | `LakeportCli.LpCss` | Little-endian `.lpcss` v1 (`0x5343504C` `"LPCS"`) binary encoder, fail-closed decoder, and mandatory per-build `decode (encode ir) == .ok ir` round-trip verifier |
| `lakeport_cli/toolchain.py` | [`LakeportCli.Toolchain`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean) | Dual-`flock` compiler runner, disk-backed `$LAKEPORT_TASK_DIR` enforcement, pre/post 5-binary `toolchainPins` check, GNU/BSD `ar` parser (`readAr`), retirement-manifest-aware `checkPins` |
| `wasm32_natlit_persist.py` | `LakeportCli.Wasm32NatLit` | Pure-Lean `[2^31, 2^63)` `Nat`-literal persistent once-cell C lowering + 5 machine-checked invariants (`unlower ∘ lower = id`) |
| `lakeport_cli/build.py` + `package_apk.py` + `package_ios_sim_app.py` | `LakeportCli.Build` + [`LakeportCli.Ffi`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean) | Incremental `.olean`/`.c`/`.o` scheduler, `-DLEAN_EMSCRIPTEN` Wasm32 link + `P2-1` symbol gate, NDK + `d8` + `zlib` deterministic APK packager + `apksigner`, iOS Simulator `.app` bundle packager, Desktop native builder |

### 2.2 `LakeportCli.Toml` & `LakeportCli.Project` — Manifest, `[[require]]` Graph & Platform Variants

`LakeportCli.Toml` parses `lakefile.toml` directly into typed [`LakeportConfig`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Types.lean#L103-L116) and [`Package`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Types.lean#L118-L127) values without external TOML libraries:

1. **External Lake `[[require]]` Discovery:** Relative `path = "../ui-kit"` and Reservoir/Git package dependencies in `lakefile.toml` are resolved recursively in topological order alongside the SDK packages (`lakeport-style`, `lakeport-router`, `lakeport-effects`, [`Toolchain.sdkPackages`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L32-L36)), allowing downstream apps such as [`examples/workspace-board`](file:///home/ubuntu/.t3/projects/lakeport/examples/workspace-board) to `import UiKit.Badge` and inherit its scoped CSS rules seamlessly.
2. **Deterministic Platform Variant Resolution (`.<target>.lp`):** When scanning `src/` for target $t \in \{\text{"web"}, \text{"android"}, \text{"ios"}, \text{"desktop"}\}$, a sibling override `Foo.<target>.lp` (e.g. `ShareSheet.android.lp`, [Doc 135 §1.2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/135-unified-project-layout-lp-tsx-and-package-model.md#L21)) replaces `Foo.lp` in [`Module.source`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Types.lean#L129-L138) while keeping `Module.name = "Components.ShareSheet"`. Because all consumers compile against the lowered `.olean`, Lean's kernel automatically verifies that every target variant exports compatible `Props`, `Event`, and `Field` signatures.

### 2.3 `LakeportCli.Tsx` — Span-Preserving `.lp` Lowering, Class Verification & `KeyedView` Enforcement

`LakeportCli.Tsx` compiles `.lp` TSX component files into `.lakeport/gen/<Module>.lean` while recording a dense array of [`Segment`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Types.lean#L244-L250) records `(genLine, genCol, srcLine, srcCol, verbatim)`:

1. **Exact `.lp:line:col` Diagnostic Reverse Mapping:** Whenever `lean -j1` reports a type or syntax error at `(gLine, gCol)` inside `.lakeport/gen/<Module>.lean`, `Tsx.mapDiagnostic` binary-searches the sorted `Array Segment` for the last segment satisfying $(\text{genLine}, \text{genCol}) \le (gLine, gCol)$ and computes:
   $$(\text{line}_{\text{lp}}, \text{col}_{\text{lp}}) = \bigl(\text{srcLine},\; \text{srcCol} + \text{verbatim} \cdot (gCol - \text{genCol}) + 1\bigr)$$
All human and `--json` agent diagnostics ([`Diag`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Types.lean#L7-L31)) cite the authored `.lp` file, 1-based line, and 1-based column—never leaking internal `.lakeport/gen/` paths:

```lean
namespace LakeportCli.Tsx

/-- Binary-search sorted `segments` (0-based `genLine`, `genCol`) to translate a raw `lean`
    diagnostic `(genLine1, genCol1)` on `.lakeport/gen/<Mod>.lean` back to `.lp:line:col`. -/
def mapSpan (segments : Array Segment) (headerLines : Nat)
    (genLine1 genCol1 : Nat) : Nat × Nat := Id.run do
  if genLine1 ≤ headerLines then return (1, 1)
  let gLine := genLine1 - 1
  let gCol  := genCol1 - 1
  let mut lo : Nat := 0
  let mut hi : Nat := segments.size
  while lo < hi do
    let mid := (lo + hi) / 2
    let s := segments[mid]!
    if s.genLine < gLine || (s.genLine == gLine && s.genCol ≤ gCol) then
      lo := mid + 1
    else
      hi := mid
  if lo == 0 then return (1, 1)
  let best := segments[lo - 1]!
  let colDelta := if best.genLine == gLine && best.verbatim == 1 then gCol - best.genCol else 0
  return (best.srcLine + 1, best.srcCol + colDelta + 1)

end LakeportCli.Tsx
```

2. **Compile-Time CSS Class Membership Gate:**
   - Local `import_css CardCss from "./TaskCard.css"` statements emit a closed `namespace CardCss` containing `def <localName> : String := "<Module>_<localName>_<sha256_6>"` constants; referencing a nonexistent `CardCss.typo` fails Lean elaboration immediately.
   - Global string literals on `class="..."` and `tw!"..."` are recorded in [`LpResult.globalClasses`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Types.lean#L274) with exact `(token, line, col)` spans and validated against the union of global `app.css` classes and generated `@layer utilities` before `.olean` compilation proceeds.
3. **Compile-Time `KeyedView` Dynamic List Enforcement:** Elements carrying `key={expr}` lower to `LakeportStyle.KeyedView.mk expr (...)`, whereas unkeyed elements lower to `LakeportStyle.StyledView E F`. Because [`LakeportStyle.ToChildren`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/StyledView.lean) provides instances for `Array (KeyedView E F)` and `List (KeyedView E F)` while intentionally omitting `Array (StyledView E F)` and `List (StyledView E F)`, omitting `key=` inside `{items.map fun x => <div>...</div>}` is rejected at compile time by Lean's typechecker.

### 2.4 `LakeportCli.Css` & `LakeportCli.LpCss` — Single-Pass W3C CSS Lowering & Round-Trip Self-Check

`LakeportCli.Css` parses global `app.css`, package-level stylesheets, and component-local `*.css` modules into [`CssNode`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Types.lean#L157-L164) trees in a single recursive-descent pass:

1. **Deterministic SHA-256 Class Scoping:** For any local stylesheet with canonical project-relative path $P$ (e.g. `"workspace-board:src/Components/TaskCard.css"`), local class `.card` rewrites to:
   $$\text{scopedName}(M, \text{local}, P) = M \mathbin{\Vert} \text{"\_"} \mathbin{\Vert} \text{local} \mathbin{\Vert} \text{"\_"} \mathbin{\Vert} \operatorname{take}_6\!\bigl(\operatorname{sha256Str}(P)\bigr)$$
   preserving `:global(...)` escape hatches ([Doc 134 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/134-cross-platform-css-cascade-and-native-styling-design.md#L24-L38)) and reproducible byte-for-byte builds across machines.
2. **Cascade Level 5 & `@keyframes` `binary32` Quantization:**
   - Declared `@layer` paths receive dense ordinals $0 \dots L-1$, while unlayered normal rules receive `layerOrder = 0xFFFF` so unlayered normal declarations outrank layered normal declarations per W3C CSS Cascading and Inheritance Level 5 ([Doc 136 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md#L100-L103)).
   - `@keyframes` stop percentages $p\% \mapsto p / 100.0$ (`from` $\mapsto 0.0$, `to` $\mapsto 1.0$) are quantized via [`Ffi.f32Round`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L19-L20) and serialized via [`Ffi.f32ToBits`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L23-L24) into the `.lpcss` v1 Keyframes Table (`keyframesCount` at byte offset `16` of the 24-byte `"LPCS"` `0x5343504C` header, [Doc 139 §3.1](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L71-L106)).
3. **Mandatory Per-Build Round-Trip Self-Check:** Before writing `bundle.lpcss` to disk, `LakeportCli.LpCss.verify` executes an independent fail-closed binary decode:

```lean
namespace LakeportCli.LpCss

structure StylesheetIR where
  rules     : Array NativeRule
  keyframes : Array NativeKeyframes := #[]
  deriving Repr, BEq

def encode (ir : StylesheetIR) : ByteArray := ...
def decode (bytes : ByteArray) : Except String StylesheetIR := ...

/-- Executed unconditionally on every `lakeport build` / `prepare-native` run before disk commit. -/
def encodeVerified (ir : StylesheetIR) : Except CliError ByteArray := do
  let bytes := encode ir
  match decode bytes with
  | .error e => .error (.lpcssError s!"internal .lpcss v1 round-trip decode failed: {e}")
  | .ok ir'  =>
    if ir == ir' then .ok bytes
    else .error (.lpcssError "internal .lpcss v1 round-trip structural mismatch (decode (encode ir) != ir)")

end LakeportCli.LpCss
```

### 2.5 `LakeportCli.Toolchain` & `LakeportCli.Build` — Dual `flock`, Disk-Only Tasks, `-DLEAN_EMSCRIPTEN` & `P2-1`

[`LakeportCli.Toolchain`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean) enforces all project operational and ABI invariants structurally:

- **Zero `/dev/shm` Build Storage:** [`getTaskDir`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L45-L51) defaults to `/home/ubuntu/.cache/lakeport/tasks/lean-cli-v1` and throws an immediate `IO.userError` if `LAKEPORT_TASK_DIR` starts with `"/dev/shm"`, directing `TMPDIR`, `TEMP`, `TMP`, `EM_TMPDIR`, and `EM_CACHE` onto disk ([`buildEnv`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L313-L336)).
- **Dual-Lock Coordination Without Lock Identity Splitting:** Every `lean -j1` and `emcc` invocation runs through [`lockedArgv`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L338-L339), acquiring `/usr/bin/flock /dev/shm/lakeport-pure-compile.lock` followed in fixed order by `/usr/bin/flock /tmp/lakeport-lean-build.lock` with `JOBS=1` and `EMCC_CORES=1`, honoring [`AGENTS.md`](file:///home/ubuntu/.t3/projects/lakeport/AGENTS.md#L13-L15).
- **Pre/Post 5-Binary Toolchain & 4-File Web-Runtime Pin Verification:** [`runLean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L349-L377) verifies all 5 SHA-256 digests in [`toolchainPins`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L82-L88) both *before* and *after* every subprocess call, and Wasm builds verify [`webrtPins`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L90-L95):

| Pin Set | Pinned Host / Runtime Artifact Path | Expected FIPS 180-4 SHA-256 Digest |
| :--- | :--- | :--- |
| `toolchainPins[0]` | `.../lean-4.35.0-linux/bin/lean` | `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38` |
| `toolchainPins[1]` | `.../lean-4.35.0-linux/lib/lean/libleanshared.so` | `efef27df56f2197139afe12f1a2b63913a05f1aba81ce88824c44100431ed8c4` |
| `toolchainPins[2]` | `.../lean-4.35.0-linux/lib/lean/libleanshared_1.so` | `691bf49d9e542a15808fad9d1f8c5df45860166f77efa57961b5335e65a3a0ed` |
| `toolchainPins[3]` | `.../lean-4.35.0-linux/lib/lean/libleanshared_2.so` | `141cbfdb3bc2016cd68e0bebc2e5494818213b462ed985afa6d975d4872fb8ec` |
| `toolchainPins[4]` | `.../lean-4.35.0-linux/lib/lean/libInit_shared.so` | `7831b707e868cee76c353d26649fbd8981b2f4d7e0329af55bbf4fa9e0c69350` |
| `webrtPins[0]` | `.../lakeport-web-runtime/build/init/libInit.a` | `46b3d7afb52632e00e6e8d3763c5f8dfa55777a0c39f2eecc0d98ae3bd9a0258` |
| `webrtPins[1]` | `.../lakeport-web-runtime/build/leanrt/libleanrt.a` | `7e64eb493758454fe14b00fb2681574f24890d3b9c965a8a3995160ca6fb0093` |
| `webrtPins[2]` | `.../lakeport-web-runtime/build/libuv/libuv.a` | `4f6dded4f1a9e4ad84bd8a8890da3b2b5ab3e24377315da2c5097dda053f3a00` |
| `webrtPins[3]` | `.../lakeport-web-runtime/build/init/cflags.txt` | `d903c08dabbdd7fcb913bbd16c315ab6b121972ad0564ea950220b8956b81094` |

- **`-DLEAN_EMSCRIPTEN` 32-Bit Static Constructor Invariant:** Per [Doc 137 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/137-unified-lp-tsx-css-and-android-lynx-verification.md#L27-L30), `LakeportCli.Build` compiles all newly emitted Lean C translation units targeting `wasm32` with `-DLEAN_EMSCRIPTEN` alongside [`cflagsWasm`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L281-L284), ensuring `LEAN_SCALAR_PTR_LITERAL` emits both 32-bit words of every 8-byte scalar slot in static constructor tables.
- **Link-Level `P2-1` Gate ([Doc 133 §3.1](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md#L33)):** After linking any `wasm32` bundle (`--emit-symbol-map`), `LakeportCli.Build` inspects the emitted `.wasm.symbols` map and binary data segments to verify that none of [`p21Symbols`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L134-L140) (`l_Float_ofScientific`, `l_UInt32_instUpwardEnumerable___lam__1`, `l_UInt32_instHasSize__2___lam__0`) or `"9007199254740992"` ($2^{53}$) from unrewritten `libInit.a` was pulled into the linked `.wasm`.

---

## 3. `cli_ffi.c` Minimal Audited C11 Boundary

All foreign primitives required by `lakeport-cli` reside in the single self-contained C11 translation unit [`packages/lakeport-cli/c/cli_ffi.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c) (`1,232` lines, compiled with `-std=c11 -Wall -Wextra -Werror` and linked only against `-lz` and standard libc/POSIX), bound to [`packages/lakeport-cli/src/LakeportCli/Ffi.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean).

### 3.1 Exact `@[extern]` Surface & Lean Reference-Counting Ownership Discipline

| Lean Declaration ([`Ffi.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean)) | C11 Export ([`cli_ffi.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c)) | Calling Convention & RC Ownership | Purpose |
| :--- | :--- | :--- | :--- |
| [`sha256Bytes`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L6-L7) `(@& ByteArray) : String` | [`lp_sha256_bytes`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c#L159-L166) | Borrows `ba` (`b_lean_obj_arg`); returns fresh 64-byte ASCII `lean_mk_string_unchecked` (`m_rc = 1`) | In-memory FIPS 180-4 SHA-256 (`sha256Str` CSS 6-hex class hash, manifest digests) |
| [`sha256File`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L10-L11) `(@& String) : IO String` | [`lp_sha256_file`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c#L168-L199) | Borrows `path_obj`; streams 64 KiB heap chunks; frees buffer + `fclose` on all paths | Streaming file SHA-256 for `toolchainPins`, `frozenPins`, and `walkTree` |
| [`f32Round`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L19-L20), [`f32ToBits`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L23-L24), [`bitsToF32`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L27-L28) | [`lp_f32_round`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c#L205-L221) | Unboxed scalar ABI (`double` ↔ `uint32_t` via `memcpy`, zero aliasing UB, zero heap traffic) | Exact IEEE-754 `binary32` quantization & LE serialization in `.lpcss` v1 |
| [`fileMtimeNs`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L31-L32), [`isSymlink`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L35-L36), [`readLink`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L39-L40), [`diskFreeBytes`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L43-L44) | [`lp_file_mtime_ns`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c#L227-L265) | Borrows `path_obj`; returns boxed `UInt64` / `Bool` / owned `String` inside `IO.Result` | Incremental build `st_mtim`, `lstat` symlink-preserving `walkTree`, `statvfs` disk-space guard |
| [`utcIso8601`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L47-L48), [`nowMs`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L51-L52) | [`lp_utc_iso8601`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c#L267-L286) | Reentrant `clock_gettime` + `gmtime_r`; returns owned `String` / `UInt64` | Receipt ISO-8601 UTC timestamps & `CLOCK_MONOTONIC` build telemetry |
| [`zipReadEntriesJson`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L56-L57), [`zipExtractEntry`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L60-L61), [`zipBuildApkRaw`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L65-L66) | [`lp_zip_*`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c#L385-L785) | Borrows `String` args; `lp_zip_extract_entry` allocates owned `lean_alloc_sarray(1, sz, sz)` and calls `lean_dec_ref` on any inflate/CRC error | Deterministic ZIP/APK central-directory inspection, CRC-verified extraction, and `zlib` APK assembly |
| [`hmrDevServe`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L118-L121), [`httpServe`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Ffi.lean#L124-L125) | `lp_hmr_dev_serve`, `lp_http_serve` | Borrows config strings; invokes owned `onPoll` closure (`lean_inc_ref` per tick) over `EINTR`-safe `poll()` loop | Local HTTP/1.1 static + SPA dev server with `/__lakeport_hmr` SSE push |

Every `@[extern]` function in [`cli_ffi.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c) obeys four strict memory-safety invariants:
1. **Borrowed Inputs (`@&` / `b_lean_obj_arg`):** All `ByteArray` and `String` inputs are marked `@&` in Lean and `b_lean_obj_arg` in C; C reads `lean_sarray_cptr` / `lean_string_cstr` synchronously without retaining pointers after return and never decrements borrowed references.
2. **Fail-Clean Owned Allocations:** When [`lp_zip_extract_entry`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c#L475-L516) allocates `out_arr = lean_alloc_sarray(1, uncomp_sz, uncomp_sz)`, every subsequent error branch (`comp_sz != uncomp_sz`, `inflateInit2 != Z_OK`, `zr != Z_STREAM_END`, `got_crc != crc`) explicitly calls `lean_dec_ref(out_arr)` and `free(buf)` prior to returning `mk_io_err(...)`.
3. **Zero Mutable Global State:** All SHA-256 contexts (`lp_sha256_ctx`), `z_stream` handles, and socket descriptors are stack- or call-scoped, eliminating cross-call state contamination.
4. **Symlink Distinction Without Dereferencing:** [`lp_is_symlink`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c#L237-L244) uses POSIX `lstat` (never `stat`) and [`lp_readlink`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c#L246-L255) reads the raw link target so [`Toolchain.walkTree`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L252-L277) records `"symlink:<target>"` deterministically in C-locale UTF-8 byte order (`byteLt`) without following symlinks outside a tree.

### 3.2 Deterministic ZIP / APK Archive Assembly (`zlib` Raw Deflate, CRC-32 & 4-Byte `zipalign`)

Android's `PackageManager` and `apksigner` v2/v3 signature schemes impose strict structural invariants on `.apk` archives that previously required `packages/lakeport-android/tools/package_apk.py`. In [`cli_ffi.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c#L546-L785), `lp_zip_build_apk` copies non-overridden resource entries from `aapt2`'s compiled `base.apk` and appends compiled DEX, `.lpcss` v1, bundled font assets, and NDK shared libraries (`lib/<abi>/liblakeport_lp2.so`) deterministically:

1. **Raw RFC 1951 Deflate & IEEE 802.3 CRC-32:** Entries marked `DEFLATE` (`classes.dex`, `assets/bundle.lpcss`) are compressed via `deflateInit2(&zs, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY)` (`method = 8`), while uncompressed native shared libraries (`lib/arm64-v8a/*.so`, `lib/x86_64/*.so`) and `resources.arsc` use `STORE` (`method = 0`), with `crc = crc32(0L, raw, uncomp_sz)` written directly into the 30-byte Local File Header (`0x04034b50`, `gp_flags = 0` clearing streaming data-descriptor bit `0x0008`).
2. **Fixed Reproducible Metadata:** Added entries stamp a constant MS-DOS timestamp of **`1980-01-01 00:00:00`** (`mod_time = 0x0000`, `mod_date = 0x0021`), `ver_made = 0x0314`, `ver_need = 20`, and Unix file mode `0100644 << 16`, guaranteeing identical `.apk` hashes from identical build inputs.
3. **4-Byte `zipalign` Invariant for Direct `mmap` Loading:** Android's runtime memory-maps uncompressed `STORE` entries (`resources.arsc` and `android:extractNativeLibs="false"` `.so` libraries, up to page alignment where configured) directly from the APK file; every uncompressed entry's payload offset must satisfy:
   $$\text{dataOffset}_i = \text{lhOff}_i + 30 + \text{nameLen}_i + \text{extraLen}_i \equiv 0 \pmod{A}$$
   (with $A = 4$ bytes for standard `zipalign -f 4` / `resources.arsc`, and $A = 16384$ when 16 KiB ELF page alignment is requested on Android 15+). Padding zero bytes in the Local File Header's `extra` field (`extraLen` = $(A - ((\text{lhOff}_i + 30 + \text{nameLen}_i) \bmod A)) \bmod A$) achieves exact alignment in a single pass before `apksigner` signs the APK:

```text
PKWARE ZIP / Android APK Deterministic Binary Layout (Little-Endian, cli_ffi.c):
+------------------------------------------------------------------------------+
| Local File Header i (30 + nameLen + extraLen bytes, offset = lhOff_i):       |
|   0x00  u32 LE  0x04034B50 ("PK\x03\x04")                                    |
|   0x04  u16 LE  20         (version needed = 2.0)                            |
|   0x06  u16 LE  0x0000     (gp_flags: bit 3 streaming descriptor CLEARED)    |
|   0x08  u16 LE  method     (0 = STORE for .so/resources.arsc, 8 = DEFLATE)   |
|   0x0A  u16 LE  0x0000     (DOS time 00:00:00)                               |
|   0x0C  u16 LE  0x0021     (DOS date 1980-01-01)                             |
|   0x0E  u32 LE  crc32      (IEEE 802.3 CRC-32 of uncompressed payload)       |
|   0x12  u32 LE  compSize                                                     |
|   0x16  u32 LE  uncompSize                                                   |
|   0x1A  u16 LE  nameLen                                                      |
|   0x1C  u16 LE  extraLen   (0-byte zipalign padding for STORE mmap entries)  |
|   0x1E  u8[]    entryName  ++ zeroPad[extraLen]                              |
|   data  u8[]    payload    (dataOffset_i ≡ 0 mod 4 for all STORE entries)    |
+------------------------------------------------------------------------------+
| Central Directory Header i (46 + nameLen bytes, magic 0x02014B50):           |
|   verMade = 0x0314 (Unix 2.0), extAttr = 0100644 << 16, lhOff = lhOff_i      |
+------------------------------------------------------------------------------+
| End of Central Directory (22 bytes, magic 0x06054B50, commentLen = 0)        |
+------------------------------------------------------------------------------+
```

### 3.3 Sanitized Subprocess Environment & Advisory Lock Contract

When [`Toolchain.runLean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L349-L377) or [`Toolchain.runEm`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L388-L408) spawns a compiler subprocess via `IO.Process.output`, [`buildEnv`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L313-L336) scrubs dynamic-linker and sysroot injection vectors while pinning determinism:

- **Explicitly Unset (`none` → `unsetenv`):** `LEAN_SYSROOT`, `LD_PRELOAD`, and `LD_AUDIT` (preventing ambient `elan` toolchains or shared-object interposition from hijacking the SHA-256-pinned `lean` binary).
- **Explicitly Pinned:** `LC_ALL=C` (byte-exact sorting and C compiler diagnostics), `JOBS=1`, `EMCC_CORES=1`, `MAKEFLAGS=-j1`, `CMAKE_BUILD_PARALLEL_LEVEL=1`, and disk-backed `TMPDIR` / `TEMP` / `TMP` / `EM_TMPDIR` / `EM_CACHE` under `/home/ubuntu/.cache/lakeport/tasks/...`.

---

## 4. `W3-NATLIT-LEAK` Pure-Lean Lowering Pass (`LakeportCli.Wasm32NatLit`) & Formal Invariants

### 4.1 Compiler Cross-Target Root-Cause Recap ([Doc 132 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/132-lp2-stage3-verification-natlit-wasm32-fix-and-stage4-live-release.md#L23-L36))

Stock Lean 4.35.0 on an `x86_64` Linux host (`lean -c`) exhibits a two-pass cross-target mismatch when emitting C later compiled for 32-bit `wasm32` (`LEAN_MAX_SMALL_NAT = 2^31 - 1`):

1. **`ExtractClosed.lean` (`2^63` cutoff):** `shouldExtractLetValue` hoists root `.lit (.nat n)` constants into module-level closed persistent terms only when $n \ge 2^{63}$. Every literal $n \in [2^{31}, 2^{63})$ remains inline at its evaluation site.
2. **`ExplicitBoxing.lean` + `ExplicitRC.lean` (64-bit host `maxSmallNat`):** `tryCorrectLetDeclType` queries `Lean.maxSmallNat` on the **64-bit host compiler** ($2^{63} - 1$), marking every literal $n < 2^{63}$ as `tagged` (`isPossibleRef == false`). Consequently, `ExplicitRC` emits **zero** `lean_inc` and **zero** `lean_dec` operations on $n$.
3. **32-bit `wasm32` Runtime Consequence:** `EmitC.lean` lowers `.lit (.nat n)` to `lean_unsigned_to_nat(<n>u)` ($n < 2^{32}$) or `lean_cstr_to_nat("<n>")` ($n \ge 2^{32}$). On `wasm32`, every $n \ge 2^{31}$ allocates a fresh heap `LeanMPZ` bignum with `m_rc = 1`—leaking on every borrowed use (`992 B`/commit in Stage 3 prior to Stage 3b) and risking use-after-free if ever passed twice to owned parameters without `lean_inc`.

### 4.2 Exact Pure-Lean `Wasm32NatLit.lower` C-to-C Transformation

`LakeportCli.Wasm32NatLit` implements the Stage 3b persistent once-cell hoisting pass purely in Lean 4.35 over [`NatLitOcc`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Types.lean#L280-L288) and [`NatLitAudit`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Types.lean#L305-L310). For each generated C translation unit containing one or more literals $n \in [2^{31}, 2^{63})$, `Wasm32NatLit.lower` inserts a deterministic static once-cell block immediately after `#include <lean/lean.h>`:

```c
/* LP2 Stage 3b wasm32 persistent-Nat lowering (Report 132): Nat literals in
   [2^31, 2^63) are heap bignums on wasm32 but were emitted untracked by the 64-bit host compiler. */
static lean_object* __lp2_w32_nat_2147483648 = NULL;
static lean_once_cell_t __lp2_w32_nat_2147483648_once = LEAN_ONCE_CELL_INITIALIZER;
static lean_object* _init___lp2_w32_nat_2147483648(void) {
    return lean_unsigned_to_nat(2147483648u);
}
static lean_object* __lp2_w32_nat_4294967296 = NULL;
static lean_once_cell_t __lp2_w32_nat_4294967296_once = LEAN_ONCE_CELL_INITIALIZER;
static lean_object* _init___lp2_w32_nat_4294967296(void) {
    return lean_cstr_to_nat("4294967296");
}
```

and rewrites each standalone assignment statement `<indent><lhs> = <call>;` to:

```c
<indent><lhs> = lean_obj_once(&__lp2_w32_nat_<n>, &__lp2_w32_nat_<n>_once, _init___lp2_w32_nat_<n>);
```

In Lean's runtime (`object.cpp`), `lean_obj_once_cold` marks the initialized `LeanMPZ` object **persistent (`m_rc = 0`)** unconditionally before publishing the pointer. For `m_rc == 0`, `lean_inc` and `lean_dec` are exact no-ops and `lean_is_exclusive` evaluates to `false`—matching `ExplicitRC`'s exact semantic contract for `tagged` values and matching `ExtractClosed`'s own output for $n \ge 2^{63}$.

```lean
namespace LakeportCli.Wasm32NatLit

def loBound : Nat := 2 ^ 31   -- 2147483648
def hiBound : Nat := 2 ^ 63   -- 9223372036854775808
def u32Top  : Nat := 2 ^ 32   -- 4294967296

def callText (n : Nat) (form : String) : String :=
  if form == "u" then s!"lean_unsigned_to_nat({n}u)"
  else s!"lean_cstr_to_nat(\"{n}\")"

def onceLine (indent lhs : String) (n : Nat) : String :=
  s!"{indent}{lhs} = lean_obj_once(&__lp2_w32_nat_{n}, &__lp2_w32_nat_{n}_once, _init___lp2_w32_nat_{n});"

/-- Left-inverse reconstruction: strip the single synthesized helper block `blockFor values`
    and restore each `occ.line - 1` from `occ.rewritten` back to `occ.original`. -/
def unlower (rewritten : String) (occ : Array NatLitOcc)
    (values : Array (Nat × String)) : Except String String := do
  let blk := "\n".intercalate (blockFor values).toList ++ "\n"
  let parts := rewritten.splitOn blk
  if parts.length != 2 then
    throw "synthesized helper block not found uniquely in rewritten C unit"
  let stripped := parts[0]! ++ parts[1]!
  let mut lines := (stripped.splitOn "\n").toArray
  for o in occ do
    let idx := o.line - 1
    if h : idx < lines.size then
      if lines[idx] != o.rewritten then
        throw s!"line {o.line} mismatch during unlower"
      lines := lines.set idx o.original
    else
      throw s!"line {o.line} out of bounds during unlower"
  return "\n".intercalate lines.toList

end LakeportCli.Wasm32NatLit
```

### 4.3 Five Machine-Checked Self-Audit Invariants

Every invocation of `LakeportCli.Wasm32NatLit.lower` executes `Wasm32NatLit.audit` in-memory before writing a single byte of rewritten C, aborting compilation fail-closed if any of the following **five invariants** fails:

1. **Invariant 1 — Statement-Level Coverage Completeness (`stray = ∅`):**
   Let $\mathcal{C}_{[2^{31}, 2^{63})}(T)$ denote the set of all byte offsets in translation unit $T$ matching `lean_unsigned_to_nat(<n>u)` or `lean_cstr_to_nat("<n>")` with $2^{31} \le n < 2^{63}$, and let $\mathcal{S}_{[2^{31}, 2^{63})}(T)$ denote those matched by standalone `<indent><lhs> = <call>;` lines after `#include <lean/lean.h>`. The pass enforces:
   $$\mathcal{C}_{[2^{31}, 2^{63})}(T) = \mathcal{S}_{[2^{31}, 2^{63})}(T)$$
   Any inline subexpression occurrence (`f(lean_unsigned_to_nat(2147483648u))`) causes immediate fail-closed rejection rather than silent under-rewriting.
2. **Invariant 2 — Post-Rewrite Residual Zero:**
   Let $B(V)$ be the single synthesized static helper block emitted for the TU's distinct literal list $V = [(n_1, f_1), \dots, (n_k, f_k)]$. Removing the unique occurrence of $B(V)$ from the rewritten text $T'$ yields $R = T' \setminus B(V)$, which must satisfy:
   $$\bigl|\mathcal{C}_{[2^{31}, 2^{63})}(R)\bigr| = 0 \;\land\; \operatorname{count}\!\bigl(\texttt{"lean\_obj\_once(\&\_\_lp2\_w32\_nat\_"}, R\bigr) = |\mathcal{S}_{[2^{31}, 2^{63})}(T)|$$
3. **Invariant 3 — Per-TU Deduplication, `EmitC` Form Bijection & Strict Ascending Order:**
   Every matched literal must have canonical decimal digits (`toString n == digits`), satisfy Lean `EmitC.lean`'s exact representation split:
   $$(f = \text{"u"}) \iff (2^{31} \le n < 2^{32}), \qquad (f = \text{"s"}) \iff (2^{32} \le n < 2^{63})$$
   map each distinct $n$ to a unique form $f$ within the TU, and emit helpers sorted in strictly ascending numeric order $n_1 < n_2 < \dots < n_k$ immediately following the unique `#include <lean/lean.h>` line and strictly preceding the first C function definition.
4. **Invariant 4 — Exact Byte-for-Byte Left-Inverse (`unlower ∘ lower = id`):**
   `Wasm32NatLit.unlower` strips the synthesized helper block $B(V)$ and restores each recorded line index `occ.line - 1` from `occ.rewritten` back to `occ.original`. `audit` checks byte-level identity:
   $$\operatorname{unlower}\bigl(\operatorname{lower}(B_{\text{in}})\bigr) = B_{\text{in}} \implies \operatorname{SHA256}\!\Bigl(\operatorname{unlower}\bigl(\operatorname{lower}(B_{\text{in}})\bigr)\Bigr) = \operatorname{SHA256}(B_{\text{in}})$$
   Across all **`840` Stage 3b C translation units**, `inverseTransformReproducesInput` evaluates to `true` (`100%`) and reproduces the exact Stage 3b rewritten C SHA-256 digests:

| Closure Tree | Bound Input C Files | Affected Files | Unchanged Files | `[2^31, 2^63)` Rewrites | Non-Statement Calls | Post-Rewrite Residuals | `unlower ∘ lower == id` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `Entry2BringupRoot` (`e2b`) | `168` | `9` | `159` | `33` | `0` | `0` | `168 / 168` (`100%`) |
| `ComponentEntry2Root` (`ce2`) | `178` | `9` | `169` | `33` | `0` | `0` | `178 / 178` (`100%`) |
| `Std` (`std`) | `494` | `9` | `485` | `17` | `0` | `0` | `494 / 494` (`100%`) |
| **Total Production Closure** | **`840`** | **`27`** | **`813`** | **`83`** | **`0`** | **`0`** | **`840 / 840` (`100%`)** |

   *(Note: scratch-only `Lp2FaultRoot.c`, linked solely into the Stage 2/3 fault-injection probe binary and never into production `.wasm` bundles, is tracked separately in `natlit-manifest.json` with `rewritten = false`.)*

5. **Invariant 5 — `P2-1` `libInit.a` Post-Link Symbol & String Gate:**
   Because pinned `libInit.a` (`46b3d7af...`, `653` members) is preserved untouched for provenance continuity and contains 3 unrewritten `[2^31, 2^63)` `Nat` literals (`l_Float_ofScientific` at $2^{53} = 9007199254740992$, `l_UInt32_instUpwardEnumerable___lam__1` at $2^{32}$, and `l_UInt32_instHasSize__2___lam__0` at $2^{32}$), `LakeportCli.Build` enforces post-link verification on every Wasm32 target confirming **zero** linked occurrences of [`p21Symbols`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L134-L140) and [`p21Strings`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L140).

---

## 5. Receipt-Preserving Cryptographic SHA-256 Python Retirement Protocol

### 5.1 Governance Mandate: Zero Edits to Accepted Receipts or `FROZEN` Artifacts

[`AGENTS.md`](file:///home/ubuntu/.t3/projects/lakeport/AGENTS.md#L12-L13) establishes an unconditional evidentiary rule:

> *"Existing receipts retain their historical paths; record relocation separately with hashes rather than rewriting accepted evidence."*

Consequently, retiring `.py` scripts from the workspace MUST **never** edit, redact, or re-emit any historical `.json` verification receipt or `FROZEN` C/Lean/Wasm/Markdown artifact. In particular, every artifact in [`Toolchain.frozenPins`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L97-L116)—including [`lp2.h`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2.h) (`6033d2db...`), [`lp2_shim.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2_shim.c) (`149b64fa...`), [`renderer_host.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/renderer_host.c) (`af7c2ce6...`), [`ComponentEntry2Root.lean`](file:///home/ubuntu/.t3/projects/lakeport/experiments/component-view-producer/entry2-root/ComponentEntry2Root.lean) (`13b0cce5...`), [`stage2-native-receipt-v1.json`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/wire2-pure/lp2-stage2-native-v1/stage2-native-receipt-v1.json) (`5def7daf...`), [`stage3-5-wasm-receipt-v1.json`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/wire2-pure/lp2-stage3-wasm-v1/stage3-5-wasm-receipt-v1.json) (`73d44645...`), [`STAGE3-5-WASM-REPORT.md`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/wire2-pure/lp2-stage3-wasm-v1/STAGE3-5-WASM-REPORT.md) (`454a20d6...`), [`lp2-stage3-5-wasm-verification-v1.json`](file:///home/ubuntu/.t3/projects/lakeport/experiments/wire2-design-parent/lp2-stage3-5-wasm-verification-v1.json) (`fbbdd41e...`), [`lp2-stage3b-4-wasm-live-verification-v1.json`](file:///home/ubuntu/.t3/projects/lakeport/experiments/wire2-design-parent/lp2-stage3b-4-wasm-live-verification-v1.json) (`aeb20841...`), [`lp2-independent-review-verification-v1.json`](file:///home/ubuntu/.t3/projects/lakeport/experiments/wire2-design-parent/lp2-independent-review-verification-v1.json) (`bf7a1480...`), [`checks.json`](file:///home/ubuntu/.t3/projects/lakeport/experiments/review/checks.json), and Implementation Docs [`128`](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/128-lp2-abi-v4-and-production-root-disposition.md)–[`132`](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/132-lp2-stage3-verification-natlit-wasm32-fix-and-stage4-live-release.md)—remains **100% byte-identical on disk**.

### 5.2 Two-Phase Disjoint Python Retirement Sweep (`3,760` `.py` Files → `0` Remaining)

`tools/lean-verify/RetirePython.lean` (`tools/lean-verify/bin/retire-python`) executes the retirement of all **`3,760` `.py` files** (plus any `__pycache__` / `*.pyc` bytecode artifacts) in two strictly ordered, hash-journaled phases so that the compiled Lean replacements (`lakeport`, `verify-packages`, `verify-stage3b`) are built and parity-verified *before* the final 16 active CLI/packaging scripts are removed:

| Retirement Phase | Target Directory Scopes | Exact `.py` File Count | Operational Ordering & Safety Gate |
| :--- | :--- | :---: | :--- |
| **Phase 1 (Initial Historical Sweep)** | • `experiments/**` (`2,306` `.py` files)<br>• `examples/{command-bytes,context-consumer,context-display,context-display-consumer,data-codec,session2-app,wire2-app}/**` (`27` `.py` files)<br>• `packages/lakeport-{core,codec,signals,memo,context,producer,data-codec,command-bytes,host,app,app-memo,session,web}/**` (`1,411` `.py` files)<br>• All `__pycache__/` directories & `*.pyc` files in scope | **`3,744`**<br>($2{,}306 + 27 + 1{,}411$) | Hash every `.py` file via `Ffi.sha256File`, record `(relPath, bytes, sha256, phase := 1)` into `140-python-retirement-manifest.json` via atomic `.tmp` + `rename`, verify manifest round-trip on disk, then `unlink` |
| **Phase 2 (`--sweep-remaining` Final Cutover)** | • `packages/lakeport-cli/**` (`10` `.py` files: `__init__.py`, `cli.py`, `project.py`, `toolchain.py`, `lp_tsx.py`, `lp_css.py`, `lpcss.py`, `utilities.py`, `build.py`, test runner)<br>• `packages/lakeport-android/**` (`4` `.py` files including `package_apk.py`)<br>• `packages/lakeport-ios/**` (`1` `.py` file: `package_ios_sim_app.py`)<br>• `examples/workspace-board/**` (`1` `.py` file) | **`16`**<br>($10 + 4 + 1 + 1$) | Executed **only after** compiled `packages/lakeport-cli/bin/lakeport` and `tools/lean-verify/bin/{verify-packages,verify-stage3b}` pass full build & receipt parity; appends 16 SHA-256 records (`phase := 2`) and unlinks |
| **Post-Cutover Total** | Entire `/home/ubuntu/.t3/projects/lakeport` workspace | **`3,760` retired / `0` remaining** | Post-condition gate asserts `find /home/ubuntu/.t3/projects/lakeport -name '*.py' \| wc -l == 0` and `0` `*.pyc` files |

### 5.3 Cryptographic Manifest Schema & Receipt-Chain Resolution Law

`docs/implementation/140-python-retirement-manifest.json` records a deterministic, C-locale byte-sorted ledger of every retired `.py` file:

```json
{
  "schema": "lakeport.python-retirement-manifest/v1",
  "created_at": "2026-11-12T20:30:00.000000+00:00",
  "repo_root": "/home/ubuntu/.t3/projects/lakeport",
  "tool": "tools/lean-verify/bin/retire-python",
  "total_retired_py_files": 3760,
  "phase_counts": { "phase_1": 3744, "phase_2": 16 },
  "remaining_py_files_in_repo": 0,
  "entries": {
    "packages/lakeport-web/wire2-pure/lp2-stage3-wasm-v1/verify-stage3.py": {
      "bytes": 18432,
      "phase": 1,
      "sha256": "c118c29ceb9efadfc5e6a1abeb4e14aae2dde04fc2370b42cf8191c3eb197e3d"
    }
  }
}
```

```mermaid
flowchart TD
  Rec["Immutable Historical Receipt (.json) — watched_inputs[path] = H_rec"] --> Exists{"File exists on disk?"}
  Exists -- "Yes (All .lean, .c, .h, .wasm, .mjs, .json, .md)" --> LiveHash["Compute live Ffi.sha256File(path)"]
  LiveHash --> EqLive{"live_sha256 == H_rec ?"}
  EqLive -- "True" --> Pass["PASS (Live Artifact Intact)"]
  EqLive -- "False" --> Fail["FAIL (Artifact Tampered / Drifted)"]

  Exists -- "No" --> IsPy{"path.endsWith('.py') AND allowRetiredPy?"}
  IsPy -- "No" --> FailMissing["FAIL (Missing Non-Retired Artifact!)"]
  IsPy -- "Yes" --> Lookup["Lookup 140-python-retirement-manifest.json"]
  Lookup --> EqMan{"manifest.entries[path].sha256 == H_rec ?"}
  EqMan -- "True" --> PassRet["PASS (Cryptographic Retirement Provenance Verified)"]
  EqMan -- "False / Absent" --> FailChain["FAIL (Unrecorded or Mismatched .py Digest)"]
```

In [`Toolchain.checkPins`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L226-L249) (with `allowRetiredPy := true`), any auditor verifying a historical receipt—such as [`frozenPins`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L115)'s entry for `packages/lakeport-web/wire2-pure/lp2-stage3-wasm-v1/verify-stage3.py` (`c118c29ceb9efadfc5e6a1abeb4e14aae2dde04fc2370b42cf8191c3eb197e3d`) or `lp2-stage3-5-wasm-verification-v1.json`'s 3,755-file watched tree—enforces the exact two-branch verification law:

$$\operatorname{ValidPin}(p, H_{\text{rec}}) \iff \begin{cases} \operatorname{SHA256}_{\text{disk}}(p) = H_{\text{rec}} & \text{if } p \text{ exists on disk} \\ \operatorname{endsWith}(p, \texttt{".py"}) \;\land\; \mathcal{M}[p].\text{sha256} = H_{\text{rec}} & \text{if } p \text{ is absent from disk} \end{cases}$$

> [!WARNING]
> **Strict Non-Extension to Non-Python Artifacts:** `allowRetiredPy` applies **exclusively** to paths ending in `".py"`. If any `.lean`, `.olean`, `.c`, `.h`, `.a`, `.wasm`, `.mjs`, `.json`, or `.md` file referenced by a receipt is missing or altered by even 1 bit, `checkPins` fails closed immediately. Furthermore, if a `.py` file *were* reintroduced on disk with altered contents, the first branch (`fp.pathExists`) runs `Ffi.sha256File` and rejects the mismatch.

---

## 6. Native Lean Verification Runners (`tools/lean-verify/`) & Canonical Evidence Ledger

### 6.1 `verify-packages` — Topological 14-Package Kernel & Axiom-Closure Gate

`tools/lean-verify/VerifyPackages.lean` (`tools/lean-verify/bin/verify-packages`) replaces all legacy per-package `check.py` / `scripts/verify.py` runners across the 14 pure-Lean semantic and SDK packages, executing deterministic topological compilation without invoking `lake build` (eliminating `lake`'s historical `/dev/shm` scratch risk):

| Topo Tier | Package (`packages/<name>`) | Architecture Module | Upstream `LAKEPORT_*` `LEAN_PATH` Dependencies | Primary Kernel & Negative-Fixture Obligations |
| :---: | :--- | :---: | :--- | :--- |
| **0** | `lakeport-core` | `M0` | *(none — stock `Init`/`Std` only)* | Owner IDs, epochs, generations, lifetime witnesses, inhabited valid domains |
| **0** | `lakeport-codec` | `M0` | *(none — stock `Init`/`Std` only)* | Deterministic binary/wire frame encoders, truncated-input rejection |
| **0** | `lakeport-style` | `M4` | *(none — stock `Init`/`Std` only)* | Typed CSS/LPST attribute builders, class composition (`cx`), `KeyedView` |
| **1** | `lakeport-signals` | `M2` / `M3` | `lakeport-core` | Reactive reference store, diamond glitch-freedom, observational refinement |
| **1** | `lakeport-data-codec` | `M0` / `M1` | `lakeport-core`, `lakeport-codec` | Versioned payload schema round-trip & malformed-tag rejection |
| **1** | `lakeport-command-bytes` | `M1` | `lakeport-core`, `lakeport-codec` | Command envelope admission, causal parent & capability byte codecs |
| **2** | `lakeport-memo` | `M2` / `M3` | `lakeport-core`, `lakeport-signals` | Derived memo caching, dynamic dependency replacement, cycle diagnostics |
| **2** | `lakeport-context` | `M2` / `M4` | `lakeport-core`, `lakeport-signals` | Scoped context provision, owner-disposal invalidation |
| **2** | `lakeport-producer` | `M1` / `M8` | `lakeport-core`, `lakeport-signals`, `lakeport-command-bytes` | Async producer epochs, stale-reply rejection, `UnknownOutcome` |
| **3** | `lakeport-context-display` | `M4` | `lakeport-core`, `lakeport-signals`, `lakeport-context` | Semantic view projection of scoped context reads |
| **3** | `lakeport-host` | `M5a` | `lakeport-core`, `lakeport-codec`, `lakeport-signals`, `lakeport-command-bytes` | Versioned tree/patch ABI, handle lifetime, callback admission |
| **4** | `lakeport-app` | `M1` / `M5a` | `lakeport-core`, `lakeport-signals`, `lakeport-host`, `lakeport-producer` | Component `step` composition, command dispatch & output projection |
| **5** | `lakeport-app-memo` | `M3` / `M4` | `lakeport-app`, `lakeport-memo`, `lakeport-context-display` | Memoized view subtrees & observer congruence preservation |
| **6** | `lakeport-session` | `M6` / `M8` | `lakeport-app-memo`, `lakeport-data-codec`, `lakeport-style` | Checkpoint serialization, generation switch, persistent-session HMR state |

For every package in topological order, `verify-packages` enforces three fail-closed checks:

1. **Topological `lean -j1` Re-Elaboration:** Compiles each package's `.lean` DAG in dependency order into isolated disk-backed `.olean` staging directories under `/home/ubuntu/.cache/lakeport/tasks/lean-verify/`, verifying all 5 `toolchainPins` before and after every step.
2. **Strict `#print axioms` Allowlist Gate:** Generates an ephemeral audit harness in `$LAKEPORT_TASK_DIR` emitting `#print axioms <decl>` for every headline theorem and contract witness, parsing `lean`'s exact stdout grammar:

```lean
inductive AxiomAuditResult where
  | verified (decl : String) (axioms : List String)
  | disallowedAxioms (decl : String) (forbidden : List String)
  | countMismatch (expected : Nat) (observed : Nat)
  | malformedLine (line : String)
  deriving Repr, DecidableEq

def allowedKernelAxioms : List String :=
  ["propext", "Classical.choice", "Quot.sound"]

/-- Exact parser for `lean` `#print axioms` stdout lines; rejects unparsed stdout noise or forged banners. -/
def auditPrintAxiomsOutput (expectedDecls : Array String) (stdout : String) : AxiomAuditResult :=
  let lines := (stdout.splitOn "\n").filter (fun s => !s.trim.isEmpty)
  if lines.length != expectedDecls.size then
    .countMismatch expectedDecls.size lines.length
  else
    let rec loop (idx : Nat) (rem : List String) : AxiomAuditResult :=
      match rem with
      | [] => .verified "*" allowedKernelAxioms
      | line :: rest =>
        let expected := expectedDecls[idx]!
        let pfxNone := s!"'{expected}' does not depend on any axioms"
        let pfxSome := s!"'{expected}' depends on axioms: ["
        if line == pfxNone then
          loop (idx + 1) rest
        else if line.startsWith pfxSome && line.endsWith "]" then
          let body := (line.drop pfxSome.length).dropRight 1
          let axs := (body.splitOn ",").map (·.trim) |>.filter (!·.isEmpty)
          let bad := axs.filter (fun a => !allowedKernelAxioms.contains a)
          if bad.isEmpty then loop (idx + 1) rest
          else .disallowedAxioms expected bad
        else
          .malformedLine line
    loop 0 lines
```

   Every audited declaration $d$ must satisfy $\mathcal{A}(d) \subseteq \{\texttt{propext}, \texttt{Classical.choice}, \texttt{Quot.sound}\}$ (`0` `sorryAx`, `0` `Lean.ofReduceBool`, `0` `Lean.trustCompiler`, `0` custom `axiom` declarations), and the observed line count and declaration order must match `expectedDecls` 1-for-1.
3. **Self-Auditing Parser & Negative-Fixture Canaries ([Roadmap `F09`](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation-roadmap.md#L40)):** Before running live package checks, `verify-packages` runs built-in synthetic adversarial inputs through `auditPrintAxiomsOutput`—asserting that forged `#eval IO.println "'thm' does not depend on any axioms"` banners (caught by declaration-order/count mismatch or extra stdout lines), `sorryAx` dependencies, `Lean.ofReduceBool` dependencies, truncated outputs, and expected-failure `.lean` negative fixtures are **100% rejected**.

### 6.2 `verify-stage3b` — Python-Free LP2 Stage 3b + Stage 4 Live Wasm Verifier

`tools/lean-verify/VerifyStage3b.lean` (`tools/lean-verify/bin/verify-stage3b`) replaces `verify-stage3.py` and `verify-stage3b-4.py` in compiled Lean:

1. Verifies [`toolchainPins`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L82-L88), [`webrtPins`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L90-L95), and [`frozenPins`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L97-L116) via `checkPins(..., allowRetiredPy := true)`.
2. Re-runs `LakeportCli.Wasm32NatLit` in read-only `--check` mode across all `840` Stage 3-bound C files (`168` `e2b` + `178` `ce2` + `494` `std`), confirming all `27` rewritten files (`83` occurrences) reproduce the recorded `natlit-manifest.json` SHA-256 digests and satisfy Invariants 1–4.
3. Parses `libStd.a`, `libComponentEntry2Closure.a`, and `libEntry2BringupClosure.a` directly in pure Lean via [`Toolchain.readAr`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L426-L465) and audits `llvm-nm` / `.wasm` exports: **exact 18** [`lp2Exports`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L118-L122), **zero** `initialize_Lean*` / `initialize_Lake*` initializers, **zero** `FirstPath` / `Fixtures` / `Witnesses` / `Lp2FaultRoot` symbols, and **zero** `P2-1` `libInit.a` leak symbols.
4. Executes the unchanged JavaScript conformance suites (`node --test packages/lakeport-web/tests2/*.test.mjs` `64/64` and `packages/lakeport-web/wire2-pure/lp2-stage3b-wasm-v2/tests/*.test.mjs` `90/90`) against the compiled `.wasm` bundles.

### 6.3 Canonical Non-Ordinal Per-Property Evidence Records

Per [architecture.md §"Canonical evidence and agent context"](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L54-L66) and [08-decisions-and-counsel.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md#L26) (with zero ordinal assurance tiers), the Python-to-Lean tooling migration carries the following 7-field property records:

| Field | Property `LP-TOOL-01`: `.lpcss` v1 & `Wasm32NatLit` Lowering Self-Check | Property `LP-TOOL-02`: Receipt-Preserving Python Retirement (`3,760` → `0`) | Property `LP-TOOL-03`: Pure-Lean Package & Stage 3b/4 Verification |
| :--- | :--- | :--- | :--- |
| **1. Statement & Intent Adequacy** | `LpCss.decode (LpCss.encode ir) = .ok ir` for every emitted stylesheet; `Wasm32NatLit.unlower (lower c) = c` with `0` residual `[2^31, 2^63)` `Nat` calls outside `_init___lp2_w32_nat_*` and `0` linked `P2-1` symbols. Negative witnesses: truncated `.lpcss`, `(pseudo & 0x30) == 0x30`, non-statement `Nat` call, conflicting `u`/`s` literal forms. | All `3,760` `.py` files across `experiments/`, `examples/`, and `packages/` are recorded by exact pre-removal SHA-256 in `140-python-retirement-manifest.json` and unlinked, while `0` historical `.json` receipts or `FROZEN` files are modified. | `verify-packages` re-elaborates all 14 pure-Lean packages with `#print axioms ⊆ {propext, Classical.choice, Quot.sound}` and passes negative/forged-banner canaries; `verify-stage3b` verifies Stage 3b/4 archives, symbols, and `64 + 90` live Node Wasm tests with `0` Python invocations. |
| **2. Subject, Revision & Artifacts** | `LakeportCli.{Css,LpCss,Wasm32NatLit,Toolchain}` + [`cli_ffi.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/c/cli_ffi.c) compiled to `packages/lakeport-cli/bin/lakeport` on stock Lean 4.35.0 (`lean` `bf8d54e4...`) + Emscripten `3.1.44`. | `tools/lean-verify/RetirePython.lean` (`bin/retire-python`), `docs/implementation/140-python-retirement-manifest.json`, and [`Toolchain.checkPins`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/src/LakeportCli/Toolchain.lean#L226-L249). | `tools/lean-verify/{VerifyPackages,VerifyStage3b}.lean` (`bin/verify-packages`, `bin/verify-stage3b`) over the 14 `packages/lakeport-*` roots and `lp2-stage3b-wasm-v2`. |
| **3. Checker Result & Axiom Closure** | Executable runtime `Except` / fail-closed self-audit (`host-tested`); CLI uses `IO`, `partial`, and `@[extern]` (`cli_ffi.c`), strictly isolated from `M0–M4` app proof closures. | Executable manifest verifier (`host-tested`): `3,744 + 16 = 3,760` SHA-256 entries verified pre/post unlink; `0` `frozenPins` byte changes. | Kernel elaboration + `#print axioms` checker (`model-checked` on target theorems with `{propext, Classical.choice, Quot.sound}`; `host-tested` on Stage 3b/4 Wasm execution). |
| **4. Model vs Implementation Bridge** | Operational self-check per build (`decode ∘ encode = ok`, `unlower ∘ lower = id`); **not** a mechanized Lean kernel proof over C syntax or `EmitC.lean`. | Cryptographic SHA-256 provenance chain binding immutable historical receipt entries to retired `.py` digests; live non-`.py` files verified directly on disk. | `verify-packages` invokes stock `lean` kernel directly; `verify-stage3b` tests compiled `.wasm` binaries over frozen `lp2_shim.c` (`149b64fa...`). |
| **5. Boundary & Environment Assumptions** | Disk-backed `$LAKEPORT_TASK_DIR` (never `/dev/shm`), POSIX `flock` honors advisory locks across cooperating processes, IEEE-754 little-endian host, standard `zlib` (`-lz`). | Collision resistance of FIPS 180-4 SHA-256; atomic POSIX `rename` on local filesystem; read-only preservation of `/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu`. | Single-job `lean -j1` under dual `flock`, clean child environment (`LEAN_SYSROOT`, `LD_PRELOAD`, `LD_AUDIT` unset), Node.js V8 runtime for `.mjs`/`.wasm` suites. |
| **6. Empirical Evidence & Independent Oracle** | `840` Stage 3b C files (`27` affected, `83` rewrites) match `natlit-manifest.json` SHA-256s; `bundle.lpcss` matches Android Java `LpCssStylesheet.parse` & Swift `LpCssStylesheet` decoders; APK verified by `apksigner verify`. | `find /home/ubuntu/.t3/projects/lakeport -name '*.py'` returns `0` paths; `verify-stage3b` validates `stage3-5-wasm-receipt-v1.json` (`73d44645...`) and `stage3b-4-wasm-live-receipt-v1.json` with `0` mismatches. | All 14 packages pass `verify-packages` + parser-forgery canaries; `64/64` `tests2` + `90/90` Stage 3b/4 live Wasm tests pass identically to [Doc 133](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md). |
| **7. Exclusions, Gaps & Owner** | Does **not** verify upstream Lean 4.35 C codegen, `clang`/`emcc`, `zlib`, Android NDK/`aapt2`/`d8`, or Xcode; does **not** rewrite `libInit.a` (`P2-1` remains a fail-closed link gate). Owner: `M7`/`M9` Tooling & Release Owner. | Retiring workspace `.py` scripts does not remove Python internally used inside upstream Emscripten (`emcc` wrapper) outside the Lakeport repo. Owner: `M9` Build/Provenance Owner. | Does **not** establish untrusted `.olean` sandboxing ([Probe 30](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/30-discovery-api-probe.md)) or visual CSS layout parity across OS renderers (specified separately in [Doc 141](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/141-cross-platform-css-conformance-and-oracle.md)). Owner: `M7` Checker Owner. |
