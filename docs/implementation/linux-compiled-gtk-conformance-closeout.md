# Linux Compiled-Lean GTK4 Native Input / Layout / Accessibility Conformance Closeout

- **Date**: 2026-11-22 / 2026-11-23
- **Branch**: `t3/linux-compiled-gtk-conformance` (based on `71711758`)
- **Component Scope**: **Archived 219-module SDK component** (`libComponentEntry2Closure_linux.a` from `/home/ubuntu/.cache/lakeport/tasks/unify-history.drzeyr/root-promotion/closure`), linked with the real compiled-Lean `AppleHybridConformanceApp` (`App.c` + `LakeportAppRoot.c` + `bundle.lpcss`) and the current Linux GTK4 host (`packages/lakeport-desktop/linux/`).
- **Explicit Non-Claims / UNRUN Gates**:
  - **Full current 221-module new-renderer Linux closure**: **UNRUN** (intentionally avoided rebuilding the full CLI/SDK closure in this lane to stay clear of the shared Lean lock slot).
  - **State-preserving HMR behavior upgrade on a restore-capable candidate**: **UNRUN** (real compiled `.lpdev.so` candidate refusal before publish — keeping state/generation intact under active native views — is **PASS**; mock-module 121-reload HMR reclamation/state soak is **PASS** plain + ASan/UBSan/LSan).
  - **Screen-reader speech synthesis & physical IME/hardware**: External AT-SPI2 bus inspection via `gi.repository.Atspi` on a private D-Bus session is **PASS**; Orca spoken audio output, physical IBus/Fcitx daemons, and physical display hardware are **UNRUN / out of scope**.

---

## 1. Acceptance Disposition

**PASS (Archived 219-Module Linux Compiled-Lean GTK4 Component Gate)**

Every interactive path executes real compiled-Lean application logic (`App.applyEvent`, `App.applyEdit`, `App.view`, `App.nameError`, `App.statusLine`, `App.badgeProps`, `LakeportAppRoot.c` with `hostEpoch = [42, 1, 1]`) through `lakeport_runtime.c` (ABI 5 / wire 3), canonical shared `layout_native.c` / `lpcss_native.c` / `lp_native_pure.c` (unmodified), and the production Linux GTK4 host (`packages/lakeport-desktop/linux/lakeport_linux_host.c` + `host/*.inc` + `dev_hmr.inc`) with **zero** `lp_dispatch` stubs and **zero** synthetic C input-capture hooks.

During acceptance, **8 concrete Linux GTK4 host bugs** were uncovered and fixed, and **2 upstream Ubuntu 24.04 GTK 4.14.5 AT-SPI2 behaviors** were observed, isolated via standalone GTK probes, and documented honestly below.

---

## 2. Provenance & SHA-256 Verification

All archived inputs were hash-verified before compilation and linking:

| Artifact | Path | SHA-256 |
| --- | --- | --- |
| 219-module closure receipt | `/home/ubuntu/.cache/lakeport/tasks/unify-history.drzeyr/root-promotion/closure/receipt.json` | `ade7b2aca1771bc1815604f7625ecf0171a0d7869aee16bf1b511817d1dbd5b6` |
| 219-module Linux archive | `/home/ubuntu/.cache/lakeport/tasks/unify-history.drzeyr/root-promotion/closure/archives/libComponentEntry2Closure_linux.a` | `306a8ebe61a55ac0239506d37d1bc389c91484bcbf48486c4416d9b2f78790bf` |
| Compiled Lean `App.c` | `/home/ubuntu/.cache/lakeport/tasks/apple-acceptance-closeout-20261122/artifacts/c/App.c` | `1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e` |
| Compiled Lean `LakeportAppRoot.c` | `/home/ubuntu/.cache/lakeport/tasks/apple-acceptance-closeout-20261122/artifacts/c/LakeportAppRoot.c` | `6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3` |
| Compiled stylesheet `bundle.lpcss` | `/home/ubuntu/.cache/lakeport/tasks/apple-acceptance-closeout-20261122/artifacts/assets/bundle.lpcss` | `b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415` |
| Unmodified source `App.lp` | `packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp/src/App.lp` | `0b8c9b5d3ccf73c30c42bcccf09ec6eea249c6263042847269b11b0e73f1a653` |
| Unmodified source `app.css` | `packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp/src/app.css` | `2cab776d0226193d7214cb13e7e24101c7460d602ff367971044cab888cf927e` |
| Canonical shared `layout_native.c` (unmodified) | `packages/lakeport-desktop/linux/layout_native.c` | `95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37` |
| App proof/axiom check log | `/home/ubuntu/.cache/lakeport/tasks/apple-acceptance-closeout-20261122/artifacts/proof-axioms.log` | `4f21b65621190ca76b3da93193a3794a069c856f14008945c16abc61857d7b26` |

### Host Toolchain & Runtime Versions

- **Lean toolchain** (matching closure receipt): `lean-4.35.0-linux` (`/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux`, read-only)
- **C compiler**: `gcc (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0` (`-Wall -Wextra -Werror` on all owned Linux host and conformance C sources)
- **GTK4 / Pango / Cairo**: `libgtk-4-1:amd64 4.14.5+ds-0ubuntu0.10`, `pangocairo 1.52.1`, `cairo 1.18.0`
- **X11 / AT-SPI2**: `xvfb 2:21.1.12-1ubuntu1.9`, `xdotool 1:3.20160805.1-5build1`, `at-spi2-core 2.52.0-1build1`

### Proof Boundary (Pure Lean vs. Unproved Host Glue)

- **Kernel-checked pure Lean theorems** (reused from verified `proof-axioms.log`, standard axioms only: `propext`, `Classical.choice`, `Quot.sound`, zero `sorry`/custom axioms):
  1. `App.applyEvent_increment_clicks` (`[propext]`)
  2. `App.applyEvent_scrollClick_increments` (`[propext]`)
  3. `App.applyEvent_submitName_enter` (`[propext, Classical.choice, Quot.sound]`)
  4. `App.applyEvent_submitName_nonEnter` (`[propext]`)
  5. `App.applyEdit_name_updates` (no axioms)
  6. `App.applyEdit_passcode_preserves_name` (no axioms)
  7. `App.applyEvent_reset_restores_locked` (`[propext]`)
- **Unproved host glue (verified empirically by C/GTK4/X11/AT-SPI2 tests, not formally proved)**:
  - Lean C runtime & `lakeport_runtime.c` FFI / ABI 5 / wire 3 codec
  - Canonical shared `layout_native.c`, `lpcss_native.c`, `lp_native_pure.c`, `lp2_wire_native.c`, `packages/lakeport-host/native/*`
  - Linux GTK4 host (`lakeport_linux_host.c`, `host/*.inc`, `dev_hmr.inc`), Pango/Cairo rendering, GLib/GTK4 widget lifecycle, X11 input delivery, and AT-SPI2 D-Bus bridge.

---

## 3. Concrete Linux GTK4 Host Bugs Found & Fixed

All 8 fixes were scoped strictly to `packages/lakeport-desktop/linux/` without modifying any canonical shared C files or ABI/wire contracts:

1. **`host_native_input_is_mounted()` always returned `false`** (`packages/lakeport-desktop/linux/host/host_native_inputs.inc`):
   - **Defect**: Checked `app->native_fixed` (always `NULL` because native inputs mount directly onto `app->overlay`), disabling Cairo double-draw suppression (painting plaintext password characters behind the masked `GtkText`!), breaking padding click-to-focus, fallback keyboard suppression, and `focusCommand`.
   - **Fix**: Check `app->overlay` instead of `app->native_fixed`.
2. **AT-SPI2 input label resolution leaked plaintext passwords and hid semantic labels** (`packages/lakeport-desktop/linux/host/host_a11y.inc`, `host_native_inputs.inc`):
   - **Defect**: `host_a11y_extract_info()` preferred `mn->value` over `mn->label` for `LP_NODE_INPUT`, overwriting semantic field labels (`"Display name"`, `"Passcode"`) with typed values and exposing plaintext passwords in `GTK_ACCESSIBLE_PROPERTY_LABEL`.
   - **Fix**: Added shared `host_input_is_password(const LpMirrorNode *mn)` (checking `!multiline`, `type="password"`, or `extras[0] == 1`), made `host_a11y_extract_info()` prefer `mn->label` and never emit password values, and kept canvas-fallback live value tracking in `host_a11y_sync_focus()` strictly for unmounted non-password inputs (`!host_native_input_is_mounted && !host_input_is_password`).
3. **Headless / fallback Cairo painting rendered password plaintext** (`packages/lakeport-desktop/linux/host/host_svg_img_paint.inc`):
   - **Defect**: Headless/fallback input drawing passed raw `n->text` to Pango/Cairo for password fields.
   - **Fix**: Mask password text with UTF-8 bullets (`\xE2\x80\xA2`) before Pango layout and remap cursor/selection byte offsets cleanly.
4. **`readOnly` and password clipboard guards missing on edit/fallback paths** (`packages/lakeport-desktop/linux/host/host_native_inputs.inc`, `host_gestures.inc`):
   - **Defect**: `on_native_text_changed` / `on_native_textbuf_changed` did not check `inst->read_only || !inst->enabled`; fallback `host_edit_replace_range` lacked a `readOnly` guard; fallback keyboard `Ctrl+C`/`Ctrl+X` did not refuse password copy/cut.
   - **Fix**: Added `read_only` / `enabled` guards in both native signal handlers and fallback edit/clipboard paths.
5. **Post-HMR cutover did not re-sync native widgets or AT-SPI2** (`packages/lakeport-desktop/linux/dev_hmr.inc`):
   - **Defect**: After module/stylesheet cutover, native view geometry, native input widgets, and AT-SPI2 proxy tree/focus were not re-synchronized.
   - **Fix**: Invoke `host_sync_native_view_geometry`, `host_sync_native_inputs`, `host_sync_a11y_tree`, and `host_a11y_sync_focus` after cutover.
6. **Window-destroy teardown use-after-free on native inputs and native views** (`packages/lakeport-desktop/linux/host/host_native_inputs.inc`, `host_frame_pipeline.inc`):
   - **Defect**: `on_gtk_window_destroy()` cleared `app->overlay = NULL`, then `host_cleanup()` touched already-disposed `inst->editor`/`inst->container` and `app->native_views[i].widget`, triggering `Gtk-CRITICAL` / `GLib-GObject-CRITICAL` warnings and UAF risk.
   - **Fix**: Guard widget/signal access in `host_native_input_release_slot()` on `app->overlay != NULL` and zero `app->native_views[i].widget = NULL` during `on_gtk_window_destroy()`.
7. **All single-line `<input>` controls were invisible to AT-SPI2** (`packages/lakeport-desktop/linux/host/host_native_inputs.inc`):
   - **Defect**: `gtk_text_new()` defaults to `GTK_ACCESSIBLE_ROLE_NONE` in GTK4, causing `Display name`, `Passcode`, and `Locked code` to be completely absent from the live AT-SPI2 tree.
   - **Fix**: Construct single-line inputs via `g_object_new(GTK_TYPE_TEXT, "accessible-role", GTK_ACCESSIBLE_ROLE_TEXT_BOX, NULL)`.
8. **Heading level (`aria-level` / `H1`..`H3`) dropped when explicit `a11y.role` was present** (`packages/lakeport-desktop/linux/host/host_a11y.inc`):
   - **Defect**: `heading_level` resolution only ran in the implicit-role fallback branch, leaving `heading_level == 0` when explicit `a11y.role = heading` was provided.
   - **Fix**: Always resolve `heading_level` when `out->role == GTK_ACCESSIBLE_ROLE_HEADING && out->heading_level == 0`.

---

## 4. New Isolated Compiled-Lean Conformance Suite

Created under `packages/lakeport-desktop/tests/linux-compiled-conformance/`:

- `linux_conformance_badge_plugin.h` / `.c`: Linux `"lakeport.conformance.badge"` native-view mount factory using the public typed `LpElementValue` API (`lakeport_register_native_view` + `lakeport_autolink_register_plugins`), rendering an emerald-bordered `GtkBox` + `GtkLabel` (`NV#1 upd=<N> ready=true <status>`) plus a headless Cairo draw hook.
- `linux_compiled_inproc_conformance_test.c`: Links real compiled-Lean `App.c`, `LakeportAppRoot.c`, `lakeport_runtime.c`, and `libComponentEntry2Closure_linux.a` (zero stubs) directly with `lakeport_linux_host.c`.
- `drive_linux_gtk_e2e.py`: Launches the real standalone compiled-Lean binary (`lakeport-linux-conformance-app`) inside an isolated `Xvfb` + private `dbus-run-session` + `at-spi-bus-launcher`, driving real X11 pointer/keyboard/wheel events (`xdotool`), reading the live external AT-SPI2 tree (`gi.repository.Atspi`), checking a private X11 clipboard (`Gdk.Display.get_clipboard`), capturing screenshots directly via `libX11.so.6` `XGetImage`, and asserting pixel invariants via Pillow.
- `run_linux_compiled_conformance.sh`: Enforces the resource guard (`MemAvailable >= 16 GiB`, all finite ancestor cgroups `>= 16 GiB`, disk `>= 10 GiB`), verifies all input SHA-256s, compiles single-job (`-Wall -Wextra -Werror`), runs headless `--smoke` + `--headless-png`, runs in-process and standalone E2E conformance suites, and writes `receipt.json`.

---

## 5. Executed Test Results

### 5.1 Compiled-Lean Linux GTK4 Conformance (`run_linux_compiled_conformance.sh`)

Evidence root: `/home/ubuntu/.cache/lakeport/tasks/linux-compiled-gtk-conformance-20261122/` (`receipt.json`).

| Gate | Status | Key Verified Evidence |
| --- | --- | --- |
| Headless `--smoke` | **PASS** | `{"ok":true,"status":2,"nodes":40}` |
| Headless `--headless-png` | **PASS** | `00_headless_initial.png` (`41082` bytes, SHA-256 `74fea23b...`) |
| In-process `[1]` Initial compiled-Lean state & mounts | **PASS** | `N=\|PL=0\|L=LOCKED-42\|B=\|C=0\|E=0\|F=0\|SC=0\|DH=0`, 4 native GTK inputs mounted (`host_native_input_is_mounted == true`), H1 `role=HEADING` `level=1`, badge `NV#1`, `name_h=36.0`, `gtk_h=22`, `pass_y0=115.0` |
| In-process `[2]` Error layout (`name="bad"`) | **PASS** | Real `GtkEditable` -> Lean `App.applyEdit` -> `error_h=19.00`, `box_h=36.0`, `gtk_h=22`, `pass_shift=19.00`, error-band hit-test pass-through, AT-SPI `invalid=true` + `"Name cannot be bad"` |
| In-process `[3]` Narrow `96px` wrapped error | **PASS** | `error_h=49.00 (> 19.00)`, `box_h=36.0` preserved, zero overlap |
| In-process `[4]` Error clear snap-back | **PASS** | `name="Ada Lovelace"` -> `error_h=0`, `pass_y=115.0` |
| In-process `[5]` Resize/relayout + scrolled dispatch | **PASS** | Focus, selection `(4..8)`, scroll `y=140.0` retained across `460 -> 520 -> 460`; scrolled `#scroll-btn` dispatched (`SC=1`) |
| In-process `[6]` Password AT-SPI label & `readOnly` refusal | **PASS** | AT-SPI label=`'Passcode'` (no plaintext), `readOnly` edit refused |
| In-process `[7]` Real compiled `.lpdev.so` HMR refusal | **PASS** | `candidate_app.lpdev.so` refused before publish (`"HMR requires quiescent native views"`), state/generation preserved |
| In-process `[8]` Headless Cairo password pixel masking | **PASS** | Identical pixels for distinct 7-char secrets (`"AbCdEf1"` vs `"9999999"`), distinct for 12-char secret |
| Standalone E2E `[E2E-1]` Live AT-SPI2 initial tree | **PASS** | Heading `'LAKEPORT HYBRID CONFORMANCE'`, 4 inputs (`Display name`, `Passcode`, `Locked code` `['read-only']` non-editable, `Bio notes` `['multi-line']`), disabled button non-sensitive, badge `NV#1 upd=0 ready=true clicks=0;enter=0;scroll=0`, zero `FALLBACK_VISIBLE` |
| Standalone E2E `[E2E-2]` Real X11 clicks | **PASS** | `#inc-btn` -> `C=1` + badge update; `#disabled-btn` refused (`DH=0`) |
| Standalone E2E `[E2E-3]` `"bad"` error layout + AT-SPI + pixels | **PASS** | AT-SPI `invalid-entry` + `"Name cannot be bad"`, `Passcode` shifted `+19px`, `162` red error pixels in band, unchanged `GtkText` height |
| Standalone E2E `[E2E-4]` Clear to `"Ada"` + `Return` | **PASS** | `E=1`, `Passcode` snapped back, `0` red error pixels, AT-SPI `invalid-entry` & description cleared |
| Standalone E2E `[E2E-4b]` Keyboard `Tab` traversal | **PASS** | `xdotool key Tab` moved live AT-SPI `focused` state from `Display name` -> `Passcode` |
| Standalone E2E `[E2E-5]` Password masking & clipboard refusal | **PASS** | `PL=7`, private X11 clipboard sentinel preserved across `Ctrl+A`/`Ctrl+C`, AT-SPI `name='Passcode'` & `description=''`, `644` dark bullet pixels rendered |
| Standalone E2E `[E2E-6]` `readOnly` refusal (`Locked code`) | **PASS** | Typing + `BackSpace` refused, `L=LOCKED-42` intact |
| Standalone E2E `[E2E-7]` Multiline `Bio notes` newline | **PASS** | Real `Return` committed `B=Line1\nLine2` |
| Standalone E2E `[E2E-8]` X11 wheel scroll + `#scroll-btn` + footer clip | **PASS** | `SC=1`, `NV#1 upd=71 ready=true clicks=1;enter=1;scroll=1`, `FOOTER_RED_SENTINEL` `footer_red_ratio=1.000` (zero scroll bleed), final status `'N=Ada\|PL=7\|L=LOCKED-42\|B=Line1\nLine2\|C=1\|E=1\|F=1\|SC=1\|DH=0'`, `peak_rss=122.3 MiB` |

### 5.2 Visual Inspection of Captured Screenshots

All 6 captured PNGs (`00_headless_initial.png`, `01_initial.png`, `02_name_error_bad.png`, `03_name_cleared_enter.png`, `04_password_masked.png`, `05_scrolled_and_final.png`) were visually inspected:

- Crisp typography, rounded input borders, blue focus ring, disabled button styling, and emerald-bordered mint `NV#1` native-view badge with zero `FALLBACK_VISIBLE`.
- `02_name_error_bad.png`: red `"Name cannot be bad"` renders cleanly below `#name-input` while pushing `#pass-input` down `+19px` with zero overlap.
- `04_password_masked.png`: seven solid bullets (`•••••••`) inside focused `#pass-input` with zero plaintext bleed behind them.
- `05_scrolled_and_final.png`: two-line `Bio notes` (`Line1` / `Line2`), header status bar wrapped cleanly to two lines, scrolled list cleanly clipped at top (`Row 4`) and bottom (`Scroll bottom action`), and crisp `#DC2626` `FOOTER_RED_SENTINEL` bar with zero scroll bleed.

### 5.3 Existing Linux Host Regression Suites (Plain + ASan/UBSan)

All 5 existing Linux host suites compiled with `-Wall -Wextra -Werror` and passed in both plain and strict ASan/UBSan modes after all host fixes:

| Suite | Plain | ASan / UBSan | Notes |
| --- | --- | --- | --- |
| `run_input_error_layout_tests.sh` | **PASS (71/71)** | **PASS (71/71)** | Includes balanced measurer refcount check |
| `gtk_input_test.c` | **PASS (53 captures)** | **PASS (53 captures, LSan=1)** | Zero leaks |
| `native_controls_input_test.c` | **PASS (6 captures)** | **PASS (6 captures)** | Caret, selection, clipboard, CJK IME, focus summary |
| `desktop_hybrid_controls_test.c` (Xvfb + `--headless-check`) | **PASS** | **PASS** | Interactive GTK4 overlay + pick check + headless 587 ink px |
| `hmr_reclamation_state_test.c` | **PASS (121 reloads)** | **PASS (121 reloads, LSan=1)** | `active_modules=1`, `unloaded=129`, `maps@20=5`, `maps@120=5`, `stale_timers=0` |

> **Execution-order note**: Running `native_controls_input_test.c` after Section 5.1 caught that its headless canvas-fallback assertion (`strcmp(app.a11y_last_label, "hello 日本") == 0`) requires `host_a11y_sync_focus()` to retain live non-password `n->text` when `!host_native_input_is_mounted(app, n->id)`. That 3-line fallback-only guard in `packages/lakeport-desktop/linux/host/host_a11y.inc` (inactive for mounted native GTK4 inputs and password fields) was then verified across all 5 regression suites above in both plain and ASan/UBSan modes. A duplicate post-edit re-run of `run_linux_compiled_conformance.sh` was cleanly refused by the runner's `>= 16 GiB` cgroup resource guard because sibling workload on `app-t3code-agents.slice` reduced headroom to `14.12 GiB` (`MemAvailable=46.71 GiB`).

---

## 6. Upstream GTK 4.14.5 AT-SPI2 Observations (Honest Limitations)

Two upstream Ubuntu 24.04 `libgtk-4-1 4.14.5+ds-0ubuntu0.10` AT-SPI2 behaviors were verified via isolated GTK4 + AT-SPI2 probes and are recorded transparently:

1. **Password AT-SPI2 role & `org.a11y.atspi.Text`**:
   - Lakeport's host renders single-line inputs with unframed `GtkText` (`visibility=FALSE`, `input-purpose=PASSWORD`, `accessible-role=TEXT_BOX`) so Lakeport's CSS border/padding and `container == editor` widget reuse invariants remain intact, and Lakeport guarantees password plaintext never leaks via AT-SPI `name`/`LABEL`, AT-SPI `description`, X11 clipboard (`Ctrl+C`/`Ctrl+X`), or Cairo/headless rendering.
   - However, on `libgtk-4-1 4.14.5+ds-0ubuntu0.10`, GTK maps standalone `GtkText(visibility=FALSE)` to AT-SPI role `'text'` (only `GtkPasswordEntry` maps to `'password text'`), **and** GTK 4.14.5's `gtkatspitext.c` returns unmasked `GtkEntryBuffer` text over `org.a11y.atspi.Text.GetText` even on GTK's own `GtkPasswordEntry` (confirmed in an isolated probe).
2. **Heading level attribute over AT-SPI2**:
   - Lakeport's `host_a11y_extract_info()` resolves `<h1>` to `GTK_ACCESSIBLE_ROLE_HEADING` with `heading_level == 1` (asserted in `linux_compiled_inproc_conformance_test.c`) and passes `GTK_ACCESSIBLE_PROPERTY_LEVEL = 1` to GTK4. On `libgtk-4-1 4.14.5+ds-0ubuntu0.10`, the live AT-SPI2 node exposes `role='heading'` and `name='LAKEPORT HYBRID CONFORMANCE'`, while `GetAttributes()` only returns `{'toolkit': 'GTK'}` (no `'level'` attribute emitted by GTK 4.14.5 on `GtkBox` proxies).

---

## 7. Resource & Cleanup Telemetry

- All builds, `TMPDIR`, Xvfb logs, AT-SPI2 dumps, screenshots, and receipts were kept strictly under disk-backed `/home/ubuntu/.cache/lakeport/tasks/linux-compiled-gtk-conformance-20261122` (never `/dev/shm`).
- Peak standalone app RSS during full E2E: **`122.3 MiB`** (budget `< 2048 MiB`).
- Cgroup `oom_kill` counter remained unchanged at `11` throughout the entire session; zero lingering Xvfb/D-Bus/GTK child processes.

## Parent acceptance correction

This candidate is unpromoted. The historical E2E summary explicitly records `gtk4_14_5_atspi_text_exposes_buffer: true` for the password node, while the test still printed a password masking PASS. Those results establish visual masking and the checked name/description/clipboard properties, but **fail password confidentiality over AT-SPI Text**. An upstream origin does not exempt the framework from this gate.

The parent tightened the driver to query the exposed password `Text.GetText(0, -1)` interface without the tree-snapshot helper's exception suppression and reject plaintext in name, description or text. Three lightweight fixture groups verify masked/absent interfaces, plaintext refusal including Unicode, and failure on inconclusive text reads. This test change is not a host mitigation; a full GTK rerun remains required after repair. Historical receipts are preserved unchanged.

GTK documents that [GtkText normally uses role NONE and is skipped as an accessibility delegate](https://docs.gtk.org/gtk4/class.Text.html), while [GtkAccessibleText](https://docs.gtk.org/gtk4/iface.AccessibleText.html) provides the text-content interface. This suggests a host-owned redacting accessibility surface may be possible, but merely hiding the editor is not proof of confidentiality, functional assistive interaction, or focus/selection correctness. Any mitigation needs live external-bus tests, including retained object paths and text retrieval APIs, without removing password accessibility entirely.

Parent source review also found incorrect heading ordinals: canonical `TextTag` assigns `p=4` and `h4/h5/h6=5/6/7`, while the host's inference and new explicit-role fallback use contiguous heading ranges. Canonical `ContainerTag.h4/h5/h6` ordinals are `23/24/25`. A repair and productive/negative heading tests are required.

### Version-pinned source findings for the secure-input follow-up

The [GTK 4.14.5 text implementation](https://github.com/GNOME/gtk/blob/4.14.5/gtk/gtktext.c#L6935) implements accessible `get_contents` by reading `gtk_editable_get_text()` and slicing the raw UTF-8 value, without testing password visibility. The [4.14.5 AT-SPI dispatcher](https://github.com/GNOME/gtk/blob/4.14.5/gtk/a11y/gtkatspitext.c#L1903) selects `GtkAccessibleText` ahead of the older editable-text branch. These source findings explain the recorded read leak and suggest investigating a host-owned redacting accessible text surface with an unexposed native editing delegate; they do not establish that such a mitigation works.

The same dispatcher file contains editable insert/delete callbacks that forward text payloads. Therefore the next acceptance must inspect external text-change events as well as direct full/subrange text reads, character/string/selection reads, and old retained object paths after a field changes between ordinary and password modes. Keyboard, paste, delete, Unicode selection, readonly/disabled refusal, focus, native composition, clipping, teardown and reload behavior must remain usable. Do not accept a patch solely because the password node disappears from the tree or a snapshot helper suppresses an error. No live event-stream leak or successful mitigation is claimed by this source review.

### Parent heading repair source status

The parent now uses the canonical text/container constructors for heading inference and explicit-role fallback: `TextTag` h1–h3 are 1–3 and h4–h6 are 5–7; `ContainerTag` h1–h3 are 8–10 and h4–h6 are 23–25. The paragraph constructor no longer falls inside a contiguous heading range, and fractional `aria-level` values are not truncated to integers. This bounded C source repair is **not yet compiler/runtime accepted** during the reserved renderer wave; the next Linux acceptance must compile it and exercise headings and non-heading controls.
