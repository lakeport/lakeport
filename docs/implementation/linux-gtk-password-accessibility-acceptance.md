# Linux GTK4 Password-Accessibility & Compiled-Lean Conformance Acceptance

**Disposition:** **APPROVE** (P0 Linux AT-SPI2 password plaintext leak closed; Linux GTK4 host component verified across host-only plain + ASan/UBSan + live private-bus AT-SPI2 probes, all 5 existing regression suites plain + ASan/UBSan/LSan, archived 219-module compiled-Lean GTK4 conformance, current 221-module compiled-Lean GTK4 conformance, and current 221-module positive actual-Lean no-native-view HMR).

**Date:** 2026-11-23  
**Worktree / Branch / Base:** `/home/ubuntu/.t3/worktrees/lakeport/t3-7eb73102` (`t3/linux-password-accessibility-acceptance-1`, base `f1a259f365350750e4c47a5c502b7183f1006aa3`)  
**Recovered Partial-Wave Patch Verified:** `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/linux-password-failed-wave.patch` (80,075 bytes, SHA-256 `ef071fedcad4d0ff58a2c006882dfed5803fca247cbffc77fdb9c29557ebaf7c`; failed worktree `/home/ubuntu/.t3/worktrees/lakeport/t3-03ed424c` and preserved artifacts left unmodified)  
**Environment:** Ubuntu 24.04 x86_64, GTK 4.14.5 (`libgtk-4.so.1`), Lean 4.35.0, Xvfb + isolated `dbus-run-session` + `/usr/libexec/at-spi-bus-launcher --launch-immediately`

---

## 1. Root Cause Closed & Real Defects Fixed

1. **P0 GTK 4.14.5 AT-SPI2 Plaintext Leak (`gtk4_14_5_atspi_text_exposes_buffer`) — Closed via Zero-`GtkText` `LpPasswordSurface`:**
   - On Ubuntu 24.04 GTK 4.14.5, even an internal `GtkText` with `GTK_ACCESSIBLE_ROLE_NONE` excluded from `get_first_accessible_child()` still realizes its `GtkAtSpiContext` on focus/edit and broadcasts raw plaintext over AT-SPI2 `object:text-changed` signals.
   - `packages/lakeport-desktop/linux/host/host_password_surface.inc` implements `LpPasswordSurface` directly as a `GtkWidget` subclass (`GTK_ACCESSIBLE_ROLE_TEXT_BOX`, `ROLE_DESCRIPTION = "password text"`) implementing `GtkAccessible` + `GtkAccessibleText` (and deliberately **not** `GtkEditable`), with zero child widgets, a private zero-scrubbed C plaintext buffer, native keyboard/selection/mouse/async-paste/IME (`GtkIMMulticontext` with `GTK_INPUT_PURPOSE_PASSWORD` and no surrounding-text handlers), Pango bullet rendering (`U+2022`), clipboard copy/cut refusal, and bullet-only AT-SPI2 `Text` queries and `object:text-changed` signals.
   - Hardened during acceptance review: guarded `Return`/`KP_Enter` activation when insensitive, ref-protected `LpPasswordSurface` across `gtk_widget_grab_focus` in click handling, added `gtk_im_context_reset` on focus-out and programmatic `lp_password_surface_set_text_utf8`, and annotated test-only getters with `G_GNUC_UNUSED` so standalone `lakeport_linux_host.c` compiles cleanly under `-Wall -Wextra -Werror`.
2. **Real GTK4 Re-Entrancy `SIGSEGV` in `gtk_widget_unparent` — Found & Fixed:**
   - Discovered during live Xvfb/AT-SPI2 `password -> ordinary` mode transition while the X11 pointer rested over the focused `LpPasswordSurface`: `gtk_overlay_remove_overlay` -> `gtk_widget_unmap` synchronously synthesized an `enter` crossing event on `drawing_area` -> `on_gtk_motion` -> `host_relayout_and_redraw` -> `host_layout` -> re-entrant `host_sync_native_inputs` -> second `gtk_overlay_remove_overlay` on the same widget mid-unparent, zeroing `priv->parent` and crashing at `gtk_widget_unparent+0x1f0`.
   - Fixed in `host_state.h`, `host_native_inputs.inc`, `host_frame_pipeline.inc`, and `host_gestures.inc`: added `bool syncing_layout` to `HostApp`, cleared `inst->container`/`editor`/`accessible` before `gtk_overlay_remove_overlay`, wrapped widget reconciliation in `host_layout` with `syncing_layout`, deferred synchronous `host_relayout_and_redraw` on synthetic crossing events (`on_gtk_motion`/`on_gtk_leave`) while `syncing_layout || native_inputs_syncing_focus`, and saved/restored `native_inputs_syncing_focus` in `host_native_input_focus_node`.
3. **Upstream GTK 4.14.5 AT-SPI2 Heading Level Serialization Honesty:**
   - Binary inspection of `/lib/x86_64-linux-gnu/libgtk-4.so.1` confirmed GTK 4.14.5's `gtkatspicontext.c` `GetAttributes()` table does not serialize `GTK_ACCESSIBLE_PROPERTY_LEVEL` over D-Bus (returns `{'toolkit': 'GTK'}`). `host_a11y.inc` continues to compute canonical heading levels `1..6` and invoke `gtk_accessible_update_property(..., GTK_ACCESSIBLE_PROPERTY_LEVEL, level, -1)` (verified in-process in `password_accessibility_test.c` and `linux_compiled_inproc_conformance_test.c`). `drive_linux_gtk_e2e.py` asserts `level == "1"` whenever GTK exposes `"level"` and records the exact AT-SPI attributes returned without weakening `require_redacted_password_accessibility`.
4. **Runner Resource-Guard & Lock Hardening:**
   - Updated `run_password_accessibility_tests.sh`, `run_linux_compiled_conformance.sh`, and new `run_linux_compiled_conformance_221.sh` / `run_linux_compiled_hmr_221.sh` to enforce `audit.require_disk_backed_path` **before** `mkdir -p`, run `audit.check_resource_guard` before every heavy launch, and acquire canonical nonblocking `pure-compile.lock -> lean-build.lock` (probing and releasing before invoking `lakeport prepare-native`, which acquires the same locks internally).

---

## 2. Verification Matrix & Results

### A. Primary P0 Suite — Host-Only Password Accessibility & Live Private-Bus AT-SPI2 (`run_password_accessibility_tests.sh`)
- **Type:** Synthetic C GTK4 harness (`password_accessibility_test.c`) + external Python `gi.repository.Atspi` probe (`probe_password_atspi.py`) + unit tests (`test_password_accessibility_gate.py`).
- **Evidence Dir:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-a11y/evidence/` (re-run after final C edit so `source-sha256.txt` matches final committed sources exactly).
- **Compilation:** `-std=c11 -Wall -Wextra -Werror` plain AND `-fsanitize=address,undefined -fno-omit-frame-pointer` (zero warnings, zero sanitizer errors).
- **Results:**
  - Pure-Python gate self-tests: **6/6 OK** (`0.001s`).
  - Plain in-process (`inproc_plain.log`) & ASan/UBSan in-process (`inproc_sanitized.log`): **PASS [1..3]** (canonical heading ordinals, zero-`GtkText` Unicode bullets, attributes, focus, PIN `VALUE_NOW`, readOnly/disabled revert, `ordinary <-> password` remount disposal, focus/selection retention, clean teardown).
  - Plain & ASan/UBSan external private-bus AT-SPI2 probes (`atspi_probe_plain.json` SHA-256 `9d4da4ec...`, `atspi_probe_sanitized.json` SHA-256 `4b67bd12...`): **PASS**.
    - `text_interface_exposed = true`, `child_count = 0`, `editable_text_exposed = false`.
    - 4 distinct AT-SPI D-Bus object paths across `ordinary -> password -> ordinary -> password`; stale pre-transition paths defunct/unreachable.
    - Live `object:text-changed` events strictly bullet-only (`13` events on transition field: 11 inserts + 2 deletes; `6` events on Vault Passcode: 5 inserts + 1 delete).
    - Unicode `"é秘密🔐!"` verified as 5 bullets across all 5 granularities (`CHAR`, `WORD`, `SENTENCE`, `LINE`, `PARAGRAPH`), subranges, attributes, and `Component.GetAccessibleAtPoint`.
    - Clipboard copy/cut refusal verified.

### B. All 5 Existing Linux Host Regression Suites (Plain + ASan/UBSan/LSan)
- **Type:** Synthetic C host/input tests and mock-C HMR soak (NOT actual compiled-Lean).
- **Evidence Dir:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-a11y-acceptance-20261123-w2/regressions/`.
- **Results (every suite compiled with `-Wall -Wextra -Werror`, run both plain and ASan/UBSan/LSan):**
  - **R1 `input_error_layout_test`:** **PASS 71/71** (plain + ASan/UBSan/LSan).
  - **R2 `gtk_input_test`:** **PASS 53 captures** (plain + ASan/UBSan/LSan).
  - **R3 `native_controls_input_test`:** **PASS 6 captures** (plain + ASan/UBSan/LSan).
  - **R4 `desktop_hybrid_controls_test`:** **PASS** headless (587 ink px, zero `gtk_init`) + live Xvfb/D-Bus (`LpPasswordSurface` + `password -> ordinary` transition + pick check) (plain + ASan/UBSan).
  - **R5 `hmr_reclamation_state_test`:** **PASS 121-reload soak** (mock C `.so` modules): plain (`rss@20=21100KB`, `rss@120=20836KB`, `maps=5`, `stale_timers=0`) + ASan/UBSan/LSan (`rss@20=131944KB`, `rss@120=380648KB`, `stale_timers=0`).

### C. Archived 219-Module Compiled-Lean Linux GTK4 Conformance (`run_linux_compiled_conformance.sh`)
- **Type:** **Actual compiled-Lean** (`AppleHybridConformanceApp` linked against archived 219-module Linux closure `ade7b2ac...` / `306a8ebe...` + candidate Linux GTK4 host; ZERO stubs).
- **Evidence / Receipt:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-a11y-acceptance-20261123-w2/conformance-219/receipt.json` (SHA-256 `52c3e140842ac1a795deda50983e48fcf43185d50aa8874e3a805b6fa5098aae`).
- **Results:**
  - Headless `--smoke` (`{"ok":true,"status":2,"nodes":40}`) & `--headless-png`: **PASS**.
  - In-proc compiled-Lean GTK4 conformance: **PASS [1..8]** (including `LpPasswordSurface` isolation, `h1 level=1`, real `.lpdev.so` HMR refusal for active native views, headless Cairo password bullet pixel invariance).
  - Standalone live Xvfb + private D-Bus/AT-SPI2 E2E: **PASS [E2E-1..E2E-8]**, `FINAL STATUS: 'N=Ada|PL=7|L=LOCKED-42|B=Line1\nLine2|C=1|E=1|F=1|SC=1|DH=0'`, `peak_rss = 122.6 MiB`.
  - Password AT-SPI2 check: `plaintext_exposed = false`, `text_interface_exposed = true`, `editable_text_exposed = false`, `child_count = 0`, 17 live bullet-only `object:text-changed` events, `clipboard_preserved_sentinel = true`, `dark_bullet_pixels = 86`.

### D. Current 221-Module Compiled-Lean Linux GTK4 Conformance (`run_linux_compiled_conformance_221.sh`)
- **Type:** **Actual compiled-Lean component acceptance** using **borrowed prior CLI** (`5038da1970b2674e30740ab8680ad4fc87c86f4639ae94bc8707ba05f87ef350`) + **current 221-module Linux SDK closure** (`7c1c9858ac3733be7618f75ea1ada8f9a3fd211770c0c1638cf3778d395d32cd` / `libComponentEntry2Closure_linux.a` `59fba36fcdd254ba1d57c703cbedf1f60251e64ee21050978c60612c77117393`) + 221 overlay (`7addafcff59e83e93d8b01708a4a197a64cf6dcb0e712493ed0d8eafed73fd0f`) + candidate Linux GTK4 host. **Final current-HEAD CLI build: `UNRUN`.**
- **Evidence / Receipt:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-a11y-acceptance-20261123-w2/conformance-221/receipt.json` (SHA-256 `69ccd0637043f235972bd74d8791e777e7988378950c786c5af7bb1a2e96a386`).
- **Closure & Re-Emission Verification:**
  - `python3 tools/verify-runtime-closure.py` -> `verified 221 current modules`.
  - Re-emitted `App.c` (`1247bc3d...`), `LakeportAppRoot.c` (`6603f074...`), and `bundle.lpcss` (`b3330387...`) matched archived 219 digests byte-for-byte while compiling and linking against the current 221 Linux archive (`59fba36f...`).
  - Lean axiom audit (`proof-axioms-221.log`, SHA-256 `bc95b3c1...`): all 7 `App` theorems verified to depend **only** on standard Lean axioms (`propext`, `Classical.choice`, `Quot.sound`), zero `sorry`, zero `native_decide`, zero custom axioms.
- **Results:**
  - Headless `--smoke` & `--headless-png`: **PASS**.
  - In-proc 221 compiled-Lean GTK4 conformance: **PASS [1..8]**.
  - Standalone 221 live Xvfb + private D-Bus/AT-SPI2 E2E: **PASS [E2E-1..E2E-8]**, `FINAL STATUS: 'N=Ada|PL=7|L=LOCKED-42|B=Line1\nLine2|C=1|E=1|F=1|SC=1|DH=0'`, `peak_rss = 122.22 MiB`, `plaintext_exposed = false`, `child_count = 0`, `editable_text_exposed = false`, 17 live bullet-only `object:text-changed` events, `clipboard_preserved_sentinel = true`, `dark_bullet_pixels = 86`.

### E. Current 221-Module Positive Actual-Lean No-Native-View HMR (`run_linux_compiled_hmr_221.sh`)
- **Type:** **Actual compiled-Lean HMR** (Gen1 `+1`/v1, Gen2 `+2`/v1, Bad `+1`/v2) compiled against the current 221-module Linux SDK closure (borrowed prior CLI + 221 SDK + candidate Linux GTK4 host; zero native views; zero mock `.so`s).
- **Evidence / Receipt:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-a11y-acceptance-20261123-w2/hmr-221/receipt.json` (SHA-256 `a65a571515c1c2613914b2d39f99649d668450d5dfce58837b1a8190b9178f5f`).
- **Lean Proof Audit:** `Hmr.law (s : State) : load (save s) = some s` audited for `gen1`, `gen2`, and `bad` against 221 oleans -> `[propext, Classical.choice, Quot.sound]` only (zero `sorry`/`native_decide`/custom axioms).
- **Results (live GTK4 under Xvfb + private D-Bus, zero GTK-CRITICALs):**
  - `PASS [HMR-1]` Gen1 initialized (`zero native views`, 1 native GTK input, `GEN=1|C=0|D=`).
  - `PASS [HMR-2]` Gen1 mutated state to `GEN=1|C=1|D=AdaSecretDraft` with focus and selection `(3..9)`.
  - `PASS [HMR-3]` Incompatible compiled `bad.lpdev.so` (version `0x02`) refused before publish; Gen1 state, focus, and selection `(3..9)` preserved intact.
  - `PASS [HMR-4]` Compatible compiled `gen2.lpdev.so` admitted (`reload=2`); real Lean `Hmr.save`/`Hmr.load` restored `GEN=2|C=1|D=AdaSecretDraft` with focus, edit cursor/anchor, and GTK selection `(3..9)` retained.
  - `PASS [HMR-5]` Post-HMR click executed Gen2 `+2` logic (`C=1 -> 3`, `GEN=2|C=3|D=AdaSecretDraft`) and post-HMR draft edit succeeded (`GEN=2|C=3|D=AdaGen2`).
  - Combined with conformance `[7]` (real `.lpdev.so` refusal while native views are active), both positive no-native-view HMR restoration and active-native-view HMR refusal are verified on actual compiled Lean code.

---

## 3. Owned Source SHA-256 Digests

| SHA-256 | File |
|---|---|
| `5336e098d04af9532ec75ff8970d7d48365f0fcf6633a9a6c7f306d8b3944815` | `packages/lakeport-desktop/linux/host/host_frame_pipeline.inc` |
| `5571a572d582e588f31a5a4d9057193797fffef69e353a4fd07b35d31c80cd2e` | `packages/lakeport-desktop/linux/host/host_gestures.inc` |
| `7318e197c32e0be929f30cbc178728bf06dc8992b438534e0ac8b9998615fba2` | `packages/lakeport-desktop/linux/host/host_native_inputs.inc` |
| `4b0b3f6634c57de8f8bd85577c9bf597b9cc83327788e814d16004bbd25a0d85` | `packages/lakeport-desktop/linux/host/host_password_surface.inc` |
| `c9831cd4820fd7678191b9654547b7f98ed52ec3b88b6df1c520b9e4bb8a7502` | `packages/lakeport-desktop/linux/host/host_state.h` |
| `40e622a544fc9f55d51b6de507f76e9871638cd82956b6f65336c9cb9170481b` | `packages/lakeport-desktop/linux/tests/desktop_hybrid_controls_test.c` |
| `af690e0c3ab85e3039216799c65421c946a9eba0800a3880a6dbcce3b67517f5` | `packages/lakeport-desktop/linux/tests/password_accessibility_test.c` |
| `3b3a71a6f5dc2ac30917cf7c9c259e85d9b2f518bd20e1fc66dd3e7e9353f82c` | `packages/lakeport-desktop/linux/tests/probe_password_atspi.py` |
| `773b92ad8eac5395a53398108627d153e52128e7e89d55831c6b7c4a70e3c8e7` | `packages/lakeport-desktop/linux/tests/run_password_accessibility_tests.sh` |
| `2c187c0d0446bd95528c2308fe14b2dd4ece15b4dc4fe7cee81769ae4bac0571` | `packages/lakeport-desktop/tests/linux-compiled-conformance/drive_linux_gtk_e2e.py` |
| `8e86cf1a9898aefc514b639bd42f0f9cfc95454aaeedda5064f8109766a94aaf` | `packages/lakeport-desktop/tests/linux-compiled-conformance/linux_compiled_inproc_conformance_test.c` |
| `fe1c53432803cbbc66183bc689963a56db98e4eaa46871c96d4e516448bf5fd1` | `packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_conformance.sh` |
| `d72445e7e80ba05bdc893987b7e28abbb3eadf194b47f5e9678a5d4e631f07db` | `packages/lakeport-desktop/tests/linux-compiled-conformance/linux_compiled_hmr_inproc_test.c` |
| `6cc286927b5e4465979ec0974675f17aed1c0b1108556f691c272e0f2b05512e` | `packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_conformance_221.sh` |
| `2607d3e326e797fc68b8c63764a04f14c12fcfc15a3d3e5cd7843b49e811a1c9` | `packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_hmr_221.sh` |

Unmodified canonical shared files verified: `packages/lakeport-desktop/linux/layout_native.c` (`95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37`), `packages/lakeport-desktop/linux/lpcss_native.c` (untouched).

---

## 4. Explicit Unrun Scope, Proof/Runtime Boundaries & Resource Telemetry

- **Unrun (not claimed):**
  - Full current-HEAD `lakeport-cli` native build (221 conformance and HMR used the borrowed prior CLI binary `5038da19...` + current 221 SDK closure + candidate Linux GTK4 host).
  - Physical desktop screen reader (Orca), real IBus/Fcitx CJK/dead-key IME daemons, physical Wayland/X11 GPU compositor & display scaling.
  - Non-Linux hosts (macOS/iOS/Windows/Android/Web); note that the known renderer-221 Wasm 1 MiB stack limit is separate from the native Linux GTK4 host tested here.
- **Proof vs. Runtime Boundary:**
  - Lean theorems prove state-transition laws (`App.lp` 7 theorems) and HMR codec round-trip (`Hmr.law`) over the pure Lean model under the 3 standard axioms (`propext`, `Classical.choice`, `Quot.sound`).
  - GTK4 widget lifecycle, `LpPasswordSurface` buffer scrubbing, AT-SPI2 D-Bus redaction, X11 focus/selection/clipboard behavior, and C memory safety are runtime/sanitizer/E2E evidence, not Lean kernel proofs.
- **Resource & Lock Health:**
  - Every heavy compile/GUI step passed `audit.check_resource_guard(11)`: `MemAvailable` 40.0–45.1 GiB (≥16 GiB floor), raw ancestor cgroup headroom 17.28–24.10 GiB (≥16 GiB floor), disk free 26.15–29.84 GiB (≥10 GiB floor), `cgroup_oom_kill = 11` unchanged throughout (zero new OOMs).
  - Both canonical locks (`pure-compile.lock`, `lean-build.lock`) released cleanly; zero lingering Xvfb/D-Bus/AT-SPI/GTK/compiler processes owned by this task.


## 5. Parent integration review

The candidate was integrated on the audit branch as `4f4a50f6` after parent source inspection, verification of all 15 documented source digests and the retained primary source manifest, three receipt digests, twelve screenshots and six current-221 executable/module digests. Parent inspected the masked-password screenshot and actual HMR completion log. No additional compiler or GUI run was performed by the parent while the combined CLI wave owns the compiler reservation.

Parent also tightened the two current-221 runners' printed-axiom checks with `verify_lean_axioms.py`. The previous first-match search could ignore a second contradictory record. The new policy requires exactly the fully qualified fixture subjects and rejects missing, duplicate, malformed, unexpected and non-standard records. Four policy-test groups and all retained seven-subject App / three one-subject Hmr logs pass; the six password-gate fixture tests and shell syntax checks pass. This is compiler-output policy validation, not independent kernel replay. Historical runner digests above remain the original executed revision; the tightened wrapper has not repeated the full compile/GUI wave.

The zero-child redaction gate is supported by the recorded live probes. Additional focused challenges should cover delayed clipboard completion across canonical value/focus/readonly changes and custom caret styling. Source inspection alone does not establish those behaviors. The pending combined CLI and prepared tail-recursive renderer patch retain their own acceptance gates.
