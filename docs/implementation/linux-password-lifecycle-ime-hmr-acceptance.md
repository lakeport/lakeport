# Linux GTK4 Password Surface Lifecycle Hardening & Native IME HMR Guard Acceptance

## Scope & Provenance

- **Worktree branch / parent:** `t3/linux-password-ime-guards` from `a69c00adc8d085f084165853bbcbcfbebbb5aade`
- **Owned files modified:** `packages/lakeport-desktop/linux/**`, `packages/lakeport-desktop/tests/linux-compiled-conformance/**`, and this evidence note (`docs/implementation/linux-password-lifecycle-ime-hmr-acceptance.md`).
- **Untouched invariants:** Zero Lean, CLI, SDK, or `layout_native.c` changes. Canonical shared `packages/lakeport-desktop/linux/layout_native.c` preserved verbatim (`95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37`). Strict `require_redacted_password_accessibility` gate untouched.
- **Disk-backed evidence root:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-lifecycle-final-20261123` (canonical disk path; `TMPDIR` disk-backed; zero `/dev/shm` usage).

### Separate Component Provenance (Never Conflated)

| Component | Path / Source | SHA-256 |
|---|---|---|
| Borrowed prior CLI (read-only) | `/home/ubuntu/.t3/worktrees/lakeport/t3-3cd206b3/packages/lakeport-cli/bin/lakeport` | `5038da1970b2674e30740ab8680ad4fc87c86f4639ae94bc8707ba05f87ef350` |
| Current 221-module SDK closure receipt | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/receipt.json` | `7c1c9858ac3733be7618f75ea1ada8f9a3fd211770c0c1638cf3778d395d32cd` |
| Current 221-module Linux archive | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/archives/libComponentEntry2Closure_linux.a` | `59fba36fcdd254ba1d57c703cbedf1f60251e64ee21050978c60612c77117393` |
| Current 221 toolchain overlay | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/wasm-apps/workspace-board-task/toolchain.json` | `7addafcff59e83e93d8b01708a4a197a64cf6dcb0e712493ed0d8eafed73fd0f` |
| Input Patch 1 (password review fixes) | `/home/ubuntu/.cache/lakeport/tasks/linux-password-review-20261123/linux-password-surface-review-fixes.patch` | `acda9701541acaaa1db26e34d992620a66fe2b6bdd64615d65f91997cd32feb7` |
| Input Patch 2 (native IME HMR guard) | `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/linux-native-ime-prep/linux-native-ime-hmr-guard.patch` | `191f1fec9f7975b7d6d46c03fdc83d681d8a3541531a6c0e881206c71d93cb5e` |

### Candidate Linux Host Source Digests (Post-Repair)

| File | SHA-256 |
|---|---|
| `packages/lakeport-desktop/linux/lakeport_linux_host.c` | `1bf72551fe11202ff66dfbc0d5b98fd642f17dad2dbe48d55e606f10216f0f3c` |
| `packages/lakeport-desktop/linux/layout_native.c` | `95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37` |
| `packages/lakeport-desktop/linux/dev_hmr.inc` | `c4ed5b9746cac698663569bfff40785610c7323fc0c3ca88f346d5eaf1fac065` |
| `packages/lakeport-desktop/linux/dev_watch.inc` | `f4d6de6fda7ef7ce6b9f282559019daf4ba8bbb0b4b1dfc0c290c8a3a3f02a46` |
| `packages/lakeport-desktop/linux/host/host_state.h` | `c9831cd4820fd7678191b9654547b7f98ed52ec3b88b6df1c520b9e4bb8a7502` |
| `packages/lakeport-desktop/linux/host/host_password_surface.inc` | `befab0fb2414df858f315b750f01e9b05349112800c4f85997a8ed8e99284dfb` |
| `packages/lakeport-desktop/linux/host/host_native_inputs.inc` | `097739c5d7d3d187baaf493d2aa1026b4267be2b973d67d067d7b13b24a89164` |
| `packages/lakeport-desktop/linux/host/host_frame_pipeline.inc` | `5336e098d04af9532ec75ff8970d7d48365f0fcf6633a9a6c7f306d8b3944815` |
| `packages/lakeport-desktop/linux/host/host_a11y.inc` | `4aa225ef566a8fe67c48d570f082f973798a096b698cd15eaacc69aa3df3e8ab` |
| `packages/lakeport-desktop/linux/host/host_gestures.inc` | `5571a572d582e588f31a5a4d9057193797fffef69e353a4fd07b35d31c80cd2e` |
| `packages/lakeport-desktop/linux/tests/password_accessibility_test.c` | `d8e462f4cb02b38b39a5e9ec9d4756acaad6a65f11e48f901762a98decc74079` |
| `packages/lakeport-desktop/tests/linux-compiled-conformance/linux_compiled_hmr_inproc_test.c` | `8ced6662f3fee2c1905ac884975648eccb2954d93e60e517029589b451f74237` |

## Compile & Runtime Repairs Made Over Uncompiled Source Patches

Both patches applied cleanly, and actual warning-clean compilation and live GTK4 execution surfaced and resolved the following concrete issues:

1. **`dev_hmr.inc` (`-Werror=format-truncation` + direct stylesheet IME parity):**
   - Standalone `LP_NATIVE_DEV=1` `-O2 -Wall -Wextra -Werror` failed on `snprintf(error, cap, "candidate refused: %s", next.terminal_msg)` (`-Werror=format-truncation`); bounded to `"candidate refused: %.180s"` matching `host_admit_stylesheet`.
   - Added `if (host_hmr_ime_active(app))` deferral refusal to direct `host_admit_stylesheet()` so direct stylesheet admission matches `host_dev_poll()` and `host_admit_module_styled()` when native composition is active (since stylesheet adoption calls `host_sync_native_inputs` / `host_a11y_sync_focus`).
2. **`host_password_surface.inc` (`lp_password_surface_has_preedit`):**
   - Tightened predicate to require `!self->disposed && !self->unrooted && self->editable && gtk_widget_get_sensitive(GTK_WIDGET(self)) && self->preedit_chars != 0u`, preventing a disposed, unrooted, read-only, or insensitive password surface from holding HMR deferral alive.
3. **`host_native_inputs.inc` (widget-owned boolean lifecycle clearing):**
   - Attached widget-owned signal handlers (`preedit-changed`, `notify::has-focus`, `notify::sensitive`, `notify::editable`, `unmap`) via `host_native_input_attach_ime_signals()` and detached/cleared cleanly on canonical `set_text` sync and `host_native_input_release_slot()`.
   - Preserved the exact safety invariants from `docs/implementation/linux-native-ime-hmr-guard-preparation.md`: zero `HostApp *` callback pointers, zero HMR reentrancy from signal handlers, and boolean-only GObject metadata (`GINT_TO_POINTER(1)` / `NULL`) with zero preedit plaintext retained.
4. **`password_accessibility_test.c` (`caret-color` test stylesheet + native preedit matrix):**
   - Patch 1's uncompiled `run_review_hardening_tests()` passed `"caret-color"` as CSS custom property vars (`make_style_with_vars_and_attrs`) against an empty stylesheet, causing `pw20->caret_color_argb == 0xFFFF00AAu` to fail at runtime. Added a minimal LPCSS v1 rule builder (`TestCssW`) compiling `.pw-root`, `.pw-magenta { caret-color: #ff00aa }`, and `.pw-transparent { caret-color: transparent }` through `lp_native_stylesheet_parse -> lpcss_native.c -> layout_native.c -> host_native_input_apply_css -> LpPasswordSurface`.
   - Expanded `run_native_preedit_guard_tests()` (`PASS [0]`) to cover boolean-only metadata, simultaneous 3-editor deferral (`GtkText` + `GtkTextView` + `LpPasswordSurface`), removed-slot clearing, and `readOnly`/`disabled`/focus-out/`unmap` clearing.
5. **`hmr_reclamation_state_test.c`, `linux_compiled_hmr_inproc_test.c`, & `run_linux_compiled_hmr_221.sh`:**
   - Added direct `host_admit_stylesheet()` IME deferral coverage in `hmr_reclamation_state_test.c` (synthetic C soak).
   - Extended `run_linux_compiled_hmr_221.sh` and `linux_compiled_hmr_inproc_test.c` to build 4 actual compiled-Lean variants (`gen1` +1/v1, `gen2` +2/v1, `gen3` +5/v1, `bad` +1/v2) with `GtkText`, `GtkTextView`, conditional `LpPasswordSurface`, and `toggleSecret`, audit `Hmr.law` under standard 3 axioms on all 4, and verify full Item E admission behavior on actual compiled Lean candidates.

## Acceptance Results (Gates A–F)

### Gate A — Standalone Production + `LP_NATIVE_DEV` Host Compile (`-Wall -Wextra -Werror`, no `-Wno-unused-function`)

- **Status:** `PASS`
- **Commands:** Compiled `lakeport_linux_host.c` with `-std=c11 -O2 -Wall -Wextra -Werror` in both production (`lakeport_linux_host_prod.o`) and dev (`-DLP_NATIVE_DEV=1`, `lakeport_linux_host_dev.o`) modes with `-MMD -MF` depfiles, verified via `source_inventory.py verify`.
- **Closure:** 2 `.o.d` depfiles, 759 unique GCC `-MMD` user dependencies (system headers excluded); all modified candidate host files match the verified snapshot 100%.
- **Evidence:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-lifecycle-final-20261123/host-compile/evidence/compiler-dependencies.json` (`sha256=54260d11b3cecb6a15978bf1774f52b41b9ce99bb15063834c069ab4160ec45d`).

### Gate B — Host-Only Password Surface & Accessibility Suite (Plain + ASan/UBSan + Live Xvfb Private D-Bus AT-SPI2)

- **Status:** `PASS`
- **Runner:** `packages/lakeport-desktop/linux/tests/run_password_accessibility_tests.sh`
- **Results:**
  - Pure-Python confidentiality gate self-tests: 7/7 `OK` (`python_gate_unittest.log` non-empty).
  - Plain & ASan/UBSan (`detect_leaks=0` for GTK4/Mesa process-global allocations; strict `abort_on_error=1`, UBSan `halt_on_error=1`) in-process tests: `PASS [0]` through `PASS [4]` (native preedit guard, heading ordinals & strict `aria-level`, zero-`GtkText` Unicode bullets/attributes/focus/PIN `VALUE_NOW`/`readOnly`/`disabled` revert, `ordinary <-> password` remount weak-pointer disposal & focus/selection retention, review hardening: authored `#ff00aa` and `transparent` `caret-color`, self-aliasing, `drag_anchor` clamp, `readOnly` preedit reset, epoch-gated async paste cancellation across `set_text`/`readOnly`/`disabled`/caret-move/overlapping double-paste/remount/`GtkWindow::destroy`).
  - Plain & ASan/UBSan live private-bus AT-SPI2 probes (`probe_password_atspi.py`): `PASS` — verified bullet-only `GetText`/subranges/granularities, bullet-only `object:text-changed` event payloads, no `EditableText` interface, zero child escape, and cached pre-transition object-path invalidation.
- **Evidence:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-lifecycle-final-20261123/pw-suite/evidence/` (`compiler-dependencies.json` `sha256=e6f55b1be82d06eb81d0f5b506c93c0510acf20dcfa887be6d5c91f15c9e4fcc`).

### Gate C — Five Existing Host Regression Suites (Plain + Sanitized; Synthetic C Harness Distinction Preserved)

All 5 suites below exercise the real Linux host C code over synthetic C frames / mock `.so` modules (NOT compiled-Lean apps):

| Suite | Plain | Sanitized (ASan/UBSan/LSan) | Observed Result |
|---|---|---|---|
| R1 `input_error_layout_test` | `PASS` | `PASS` (`detect_leaks=1`) | 71/71 assertions pass, 0 leaks |
| R2 `gtk_input_test` | `PASS` | `PASS` (`detect_leaks=1`) | 53 captures pass, 0 leaks |
| R3 `native_controls_input_test` | `PASS` | `PASS` (`detect_leaks=1`) | 6 captures pass, 0 leaks |
| R4 `desktop_hybrid_controls_test` (headless) | `PASS` | `PASS` (`detect_leaks=1`) | Zero `gtk_init()`, 587 Cairo ink px, 0 leaks |
| R4 `desktop_hybrid_controls_test` (live Xvfb/D-Bus) | `PASS` | `PASS` (`detect_leaks=0`) | `GtkText`/`GtkTextView`, AT-SPI2, Tab, gestures, scroll/paint fast paths |
| R5 `hmr_reclamation_state_test` (121-reload soak) | `PASS` | `PASS` (`detect_leaks=1`, 0 suppressions) | `reloads=121 active_modules=1 unloaded=129 maps@20=5 maps@120=5 rss@20=20988KB rss@120=21160KB stale_timers=0` (plain); strict LSan 0 leaks (san) |

- **Depfile Closure:** Verified 22 object `.o.d` + 6 one-shot `.d` files (`816` unique GCC `-MMD` user deps) against `source-inventory-before.json`.
- **Evidence:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-lifecycle-final-20261123/regressions/evidence/` (`compiler-dependencies.json` `sha256=0a8569b266a67bb304442ed20d719ea5c4ef85f6e3c945ea0176a494696a72a0`).

### Gate D — Current-221 Real Compiled-Lean Conformance (`AppleHybridConformanceApp`)

- **Status:** `PASS`
- **Runner:** `packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_conformance_221.sh`
- **Results:**
  - Verified 221-module SDK closure receipt/archive/overlay + borrowed prior CLI + `layout_native.c`.
  - Audited all 7 logical Lean proofs under standard 3 axioms (`propext`, `Classical.choice`, `Quot.sound`).
  - In-process compiled-Lean GTK4 conformance: `PASS [1]` through `PASS [8]` (including real compiled `.lpdev.so` HMR refusal when native views are active, and headless Cairo password bullet pixel check).
  - Standalone live Xvfb/AT-SPI2/clipboard/screenshot E2E: `PASS [E2E-1]` through `PASS [E2E-8]`, `FINAL STATUS: 'N=Ada|PL=7|L=LOCKED-42|B=Line1\nLine2|C=1|E=1|F=1|SC=1|DH=0'`, `peak_rss=122.73 MiB`, 17 live `text-changed` events checked, `plaintext_exposed=false`, `editable_text_exposed=false`, `child_count=0`, `clipboard_preserved_sentinel=true`.
- **Receipt:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-lifecycle-final-20261123/conformance-221/receipt.json` (`sha256=5753663e57ed4daa2e5ee130100438588105b6a7e7dbe1ad73b245dd04757bfe`).
- **Compiler dependencies:** `conformance-221/evidence/compiler-dependencies.json` (`sha256=e87620e991c286393c260c7d5f2e3fcf5ef1eae056ee194a7cc4a39382e3efa6`).

### Gate D (Positive HMR) + Gate E — Current-221 Real Compiled-Lean No-Native-View HMR & Native Composition Admission

- **Status:** `PASS`
- **Runner:** `packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_hmr_221.sh`
- **Results:**
  - Built 4 actual compiled-Lean variants (`gen1` +1/v1, `gen2` +2/v1, `gen3` +5/v1, `bad` +1/v2) against the 221-module closure; audited `Hmr.law` on all 4 under standard 3 axioms (`propext`, `Classical.choice`, `Quot.sound`).
  - `PASS [HMR-1..3]`: Mounted all 3 native widget classes (`GtkText`, `GtkTextView`, `LpPasswordSurface`) with zero native views; mutated state (`GEN=1|C=1|D=AdaSecretDraft`, selection `3..9`); refused incompatible compiled `bad.lpdev.so` while preserving state/focus/selection.
  - `PASS [HMR-4]`: Synthetic `GtkText`/`GtkTextView` `preedit-changed` signals + `LpPasswordSurface` `preedit_chars` + fallback `ime_composing` deferred direct module admission, direct stylesheet admission, and manifest `seq=1` (`gen2`) & `seq=2` (`gen3`) with **0 `hmr_save` checkpoints**, **0 candidate loads**, **0 timer cancellations**, and `dev_sequence == 0` unconsumed while any editor or fallback remained composing. After clearing all editors + fallback (verifying zero signal-handler HMR reentrancy), existing polling resumed and admitted **only newest compiled `gen3.lpdev.so`** (`dev_sequence=2`, `reload=2`, `g_hmr_save_calls=1`, `gen2` never loaded, old timer cancelled with 0 stale fires, `GEN=3|C=1|D=AdaSecretDraft`, selection `3..9` preserved).
  - `PASS [HMR-5]`: Compiled Gen3 `+5` logic executed over restored state (`C=1 -> 6`) and draft edit succeeded (`D=AdaGen3`).
  - `PASS [HMR-6]`: `GtkTextView` focus-out cleared deferral without requiring `preedit-changed("")`, allowing polling to admit compiled `gen2.lpdev.so` (`+2`: `C=6 -> 8`); unmounting a composing `LpPasswordSurface` via Lean `toggleSecret` cleared deferral and unblocked direct stylesheet admission.
- **Receipt:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-lifecycle-final-20261123/hmr-221/receipt.json` (`sha256=8a815e278bc28f310109293611e477a51789198fa46c39a1f3aff6b7e26a6df6`).
- **Compiler dependencies:** `hmr-221/evidence/compiler-dependencies.json` (`sha256=bbb2aff5d25d92d5c6e7acb04b8a88db5be6c3e0032cbdd7d1f96046f050f8f5`).

### Pure-Python Tooling Unit Tests

- `python3 -m unittest -v test_password_accessibility_gate.py test_lean_axiom_policy.py test_source_inventory.py`: **16/16 OK**.

## Explicit Proof & Verification Boundaries / Unrun Gates

- **Physical IME delivery (IBus / Fcitx / real CJK IM modules): UNRUN.** Gate B (`PASS [0]`) and Gate E (`PASS [HMR-4..6]`) exercise synthetic GTK signal emission (`g_signal_emit_by_name("preedit-changed", ...)`), password `preedit_chars` state, and fallback `ime_composing` flags. They do not substitute for physical desktop IBus/Fcitx input method testing.
- **Physical Orca screen-reader session: UNRUN.** Gate B and Gate D probe live Xvfb private-bus AT-SPI2 interfaces and `object:text-changed` events programmatically via `probe_password_atspi.py` and `drive_linux_gtk_e2e.py`.
- **Final current-HEAD `lakeport-cli` build: UNRUN.** Gates C, D, and E intentionally reused the borrowed read-only prior CLI (`5038da19...`) per wave scope.
- **Lean axiom check boundary:** `verify_lean_axioms.py` checks `#print axioms` compiler output against `{propext, Classical.choice, Quot.sound}`; it is a printed compiler-output policy check, not an independent Lean kernel replay.
- **Depfile closure boundary:** `source_inventory.py verify` hashes GCC `-MMD` user dependencies (excluding system headers) and confirms zero repository mutations across each build; approximate pre-scans are never labeled as actual dependencies.
- **Non-Linux hosts (macOS / iOS / Web): UNRUN.**

## Resource Guard & Cleanup Telemetry (Gate F)

- **Headroom across all heavy launches:** `MemAvailable` stayed `44.65–46.08 GiB` (`>= 16 GiB`), ALL finite ancestor raw cgroup headroom stayed `27.77–30.12 GiB` (`>= 16 GiB`), `disk_free` stayed `11.51–13.11 GiB` (`>= 10 GiB`; `~12.9 GiB` free after compacting duplicate `.lakeport/build` `.olean` caches and transient `.o` files while retaining all evidence, receipts, depfiles, screenshots, and logs).
- **`cgroup_oom_kill`:** Baseline `11` -> final `11` (unchanged).
- **Concurrency & locks:** One heavy child at a time (`OMP_NUM_THREADS=1`, `LEAN_NUM_THREADS=1`, `EMCC_CORES=1`), nonblocking canonical `pure-compile.lock -> lean-build.lock` order, zero lingering processes or held locks.
