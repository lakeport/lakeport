# Independent Source Review — Linux GTK4 Custom Password Surface (`LpPasswordSurface`)

## 1. Review Provenance, Mode & Boundary

- **Reviewed base commit:** `a0ff235c` (Linux password-surface integration `4f4a50f6`, Linux author commit `a1bdc88f`; `a0ff235c` tightened `verify_lean_axioms.py`).
- **Execution mode:** **SOURCE / LIGHTWEIGHT REVIEW ONLY** (exclusive local combined CLI compiler wave owned concurrently by task `de553c00`).
  - **Zero** C, Lean, emcc, or CLI compilations executed.
  - **Zero** Xvfb, GUI, GTK binary, AT-SPI2 bus, or browser/device runs executed.
  - **Zero** compile locks acquired; **zero** `/dev/shm` usage (including `TMPDIR`).
- **Historical provenance preserved:** [`docs/implementation/linux-gtk-password-accessibility-acceptance.md`](linux-gtk-password-accessibility-acceptance.md) and all retained task artifacts under `~/.cache/lakeport/tasks/` were inspected read-only and left unmodified.
- **Explicit proof vs runtime boundaries (preserved verbatim):**
  - *Confirmed (source-confirmed):* defects directly established from reading the C/Python/shell sources and retained JSON/log artifacts.
  - *Inference / Policy nuance:* behavioral differences or design trade-offs where upstream GTK4 does not mandate one single rule (explicitly distinguished from defects).
  - *Unresolved / Unrun runtime:* all compiled C/ASan/UBSan/AT-SPI2 re-checks of the prepared C patch, physical IBus/Fcitx/CJK/Orca verification, and the final current-HEAD combined CLI build (`UNRUN`; prior 221 runs used borrowed prior CLI + 221 SDK closure + candidate host).
  - Lightweight Python/shell checks executed in this review cover **controlled-double policy gates, runner-script hygiene, syntax checks, and retained axiom-log replay only** — they do **not** establish C/GTK/ASan/AT-SPI2 runtime closure.

---

## 2. Challenge 1 — Delayed `gdk_clipboard_read_text_async`, Strong Ref, `paste_cancellable`, Request Epoch, Disposal, Handler Disconnection & Slot Identity

### 2.1 Confirmed Defects (Confirmed by Source Inspection)

1. **[High — Confirmed] `GtkWindow::destroy` + in-flight async paste UAF / dangling signal delivery to `HostApp *app`:**
   - **Call chain:** `lp_password_trigger_paste` (`packages/lakeport-desktop/linux/host/host_password_surface.inc:549-561`) passes `g_object_ref(self)` to `gdk_clipboard_read_text_async` using a single `self->paste_cancellable` that is cancelled **only** inside `lp_password_surface_dispose` (`host_password_surface.inc:899-903`).
   - On window close, `on_gtk_window_destroy` (`packages/lakeport-desktop/linux/host/host_frame_pipeline.inc:565-576`) sets `app->overlay = NULL` **before** calling `host_native_inputs_destroy(app)` because GTK4 has already unparented/disposed child widgets with refcount 1.
   - Inside `host_native_input_release_slot` (`packages/lakeport-desktop/linux/host/host_native_inputs.inc:381-396`), `bool widgets_live = (app && app->overlay != NULL)` evaluates to `false`, so `g_signal_handlers_disconnect_by_data(editor, app)` is **skipped**.
   - While a clipboard read is in flight, `LpPasswordSurface` retains refcount 1 from `g_object_ref(self)`: `dispose()` has **not** run, `self->disposed` stays `FALSE`, `self->paste_cancellable` stays uncancelled, and `on_native_password_changed(surface, app)` remains connected to `HostApp *app`. If the clipboard callback subsequently completes on a live GLib main loop, `lp_password_on_paste_ready` (`host_password_surface.inc:532-547`) mutates the orphaned widget and calls `lp_password_emit_changed_safe(self)` -> `on_native_password_changed(surface, app)` (**UAF if `app` was freed, or stale mutation on a surviving `HostApp`**).
2. **[High/Medium — Confirmed] Delayed disposal, unscrubbed secret retention, and undropped controller handlers across unmount and `password -> ordinary` remount:**
   - When `host_native_input_release_slot` runs with `widgets_live == true` (`host_native_inputs.inc:387-409`), `gtk_overlay_remove_overlay` drops the overlay ref, leaving refcount 1 held by the pending async paste callback. `lp_password_surface_dispose` does **not** run until the async IPC finishes (or times out), delaying `lp_password_secure_zero(self->secret, self->secret_cap)` and leaving `self->paste_cancellable` uncancelled. When the callback completes, `lp_password_replace_selection_and_insert` mutates the unparented widget and emits `gtk_accessible_text_update_contents`.
   - Furthermore, `g_signal_handlers_disconnect_by_data(editor, app)` (`host_native_inputs.inc:388`) disconnects signals on `editor`, **not** on the two `GtkEventController` objects (`focus`, `key`) created in `host_native_input_create_slot` (`host_native_inputs.inc:488-497`), which stay connected to `app` until `editor`'s delayed `dispose`.
   - **Why `GtkWidgetClass::unroot` is the exact lifecycle hook:** GTK4 invokes `unroot()` synchronously on every child widget during both `gtk_overlay_remove_overlay` and `GtkWindow::destroy` even when an async callback holds a strong ref. Cancelling `paste_cancellable`, bumping `paste_epoch`, and setting `self->unrooted = TRUE` in `unroot` (plus disconnecting attached controllers in `release_slot` when `widgets_live`) closes both paths without touching already-finalized widgets in `on_gtk_window_destroy`.
3. **[Medium-High — Confirmed] Missing per-request paste epoch across programmatic `set_text`, `readOnly`/`disabled` toggles, caret/selection moves, and overlapping pastes:**
   - `LpPasswordSurface` has no request epoch and never cancels `self->paste_cancellable` outside `dispose()`.
   - Exact source behavior for every transition while a clipboard read is in flight:
     - **Canonical programmatic `lp_password_surface_set_text_utf8`:** stale paste still applies on completion and fires `"changed"` -> `host_send_input`, corrupting canonical Lean state (e.g., form reset/clear).
     - **`readOnly` (`editable=FALSE`) toggle:** if still `readOnly` at completion, `host_password_surface.inc:540` drops the paste; if toggled `readOnly` ON then back OFF while pending, the stale paste applies.
     - **`disabled` (`sensitive=FALSE`) toggle:** if still insensitive at completion, line 540 drops it; if toggled OFF -> ON while pending (no `notify::sensitive` handler), the stale paste applies.
     - **User typing/deleting or caret/selection move:** stale paste inserts at the *new* caret/selection position instead of being invalidated.
     - **Multiple overlapping `Ctrl+V` / `Shift+Insert` invocations:** all requests reuse the same uncancelled `self->paste_cancellable` (`host_password_surface.inc:556-560`), so every completion applies sequentially.
4. **[Medium — Confirmed] Missing widget-identity verification on host slot lookups:**
   - `host_native_handle_singleline_changed` (`host_native_inputs.inc:128-130`), `on_native_text_activate` (`line 172`), `on_native_textbuf_changed` (`line 180`), `on_native_input_focus_enter`/`leave` (`lines 215, 237`), and `on_native_input_key_pressed`/`released` (`lines 298, 318`) resolve `HostNativeInputInst` solely from `lp-node-id` without checking `inst && inst->editor == GTK_WIDGET(widget)`. Any detached/superseded widget whose handlers were not disconnected can reach the *current* host slot for that `node_id`.

### 2.2 Policy Nuance (Distinguished from Defect)

- **Focus changes during async clipboard read:** Upstream GTK4 `GtkText` does **not** require cancelling `gdk_clipboard_read_text_async` on every transient focus-out (e.g., WM focus-grab or transient popover). Silently pasting into an unfocused password surface is a security/UX trade-off rather than a GTK contract violation; the prepared minimal patch deliberately invalidates pastes on lifecycle `unroot`, canonical `set_text_utf8`, `readOnly`/`disabled` transitions, user edits/caret moves, and overlapping pastes, while keeping transient focus-change policy explicit rather than inventing an unrequested drop-on-every-blur rule.

---

## 3. Challenge 2 — Custom `snapshot` Caret Color & Style Semantics vs Ordinary `GtkText`

### 3.1 Confirmed Defect (Confirmed by Source Inspection, Exact Bypassed Call Chain)

- **[Medium — Confirmed] Authored/inherited CSS `caret-color` (including `caret-color: transparent`) is bypassed on `LpPasswordSurface`:**
  - **Call chain:** `host_sync_native_inputs` (`host_native_inputs.inc:639`) -> `host_native_input_apply_css` (`host_native_inputs.inc:325, 356, 363`) resolves `uint32_t caret = lp_style_resolve_caret_color(cs)` (parsed by `lpcss_native.c:28023` and inherited via `layout_native.c:490-491`) and emits `caret-color: rgba(%u,%u,%u,%.3f);` onto `inst->css_provider` for `.lp-native-input-<id>`.
  - **Ordinary `GtkText` behavior:** GTK4's `GtkText` reads the CSS `caret-color` property (and hides the caret when alpha is `0`, matching the fallback Cairo painter in `host_svg_img_paint.inc:2328-2357`).
  - **`LpPasswordSurface` behavior:** `lp_password_surface_snapshot` (`host_password_surface.inc:804-808, 880-888`) queries only `gtk_widget_get_color(widget, &fg)` (CSS `color`) and unconditionally draws `caret_rect` with `&fg`. Authored `caret-color` is silently ignored, and `caret-color: transparent` still draws a visible caret in foreground color. *(Source-only conclusion; no screenshot runtime claim made.)*

### 3.2 Nuanced & Shared Style Gaps (Distinguished from `LpPasswordSurface`-Only Regressions)

- **Selection highlight:** `LpPasswordSurface` (`host_password_surface.inc:863`) hardcodes `GdkRGBA sel_bg = { 0.231f, 0.510f, 0.965f, 0.28f }`, losing GTK theme/high-contrast selection colors that ordinary `GtkText` inherits from GTK CSS. Neither `GtkText` nor `LpPasswordSurface` currently receives authored `lp_layout_selection_colors` / `accent-color` from `host_native_input_apply_css` (unlike fallback Cairo `host_svg_img_paint.inc:2261-2268`).
- **Font family (`font-family`):** `host_native_input_apply_css` (`host_native_inputs.inc:328, 335, 358-369`) reads and hashes `cs->font_family` into `style_hash` but **never emits `font-family:`** in the generated CSS string — a pre-existing shared omission affecting **both** ordinary `GtkText` and `LpPasswordSurface`. `font-size`, `font-weight`, `font-style`, and `color` do propagate to `LpPasswordSurface`'s `PangoLayout` via `.lp-native-input-<id>`.
- **Placeholder styling:** Neither `GtkText` nor `LpPasswordSurface` receives `::placeholder` rules from `host_native_input_apply_css`. `LpPasswordSurface` dims placeholder alpha by `0.55f` (`host_password_surface.inc:873`), which compounds with disabled alpha dimming (`0.55f` at line 807 -> `0.3025f` combined).
- **AT-SPI role / `roledescription` observation (from retained JSON):** In retained `conformance-221/evidence/atspi_initial_tree.json` and `atspi_final_tree.json`, the Passcode node reports `"role": "text"` (expected GTK4.14 public-API constraint because `GTK_ACCESSIBLE_ROLE_PASSWORD` does not exist) and `"attributes": {"toolkit": "GTK"}` without a `roledescription` key despite `GTK_ACCESSIBLE_PROPERTY_ROLE_DESCRIPTION = "password text"` (`host_password_surface.inc:955-958`). How physical Orca announces this node remains an explicit unresolved runtime question (Section 7).

---

## 4. Challenge 3 — Buffer Arithmetic, Secret Aliasing, Selection/Drag Bounds, IME Reset/Reentrancy & `syncing_layout`

### 4.1 Confirmed Defects (Confirmed by Source Inspection)

1. **[Medium — Confirmed] Broken reentrancy guard in `lp_password_on_click_pressed`:**
   - `host_password_surface.inc:701-706` takes `g_object_ref(self)` before `gtk_widget_grab_focus`, then checks `if (self->disposed)`. Because the local strong ref suppresses `dispose()` if Lean's `onFocus` handler unmounts/recreates the slot, `self->disposed` stays `FALSE` and the click handler continues mutating the detached widget. Must check `self->disposed || self->unrooted`.
2. **[Medium — Confirmed] Stale `drag_anchor` breaks `sel_bound <= char_len` invariant and skips redraw/notify in `lp_password_on_drag_update`:**
   - `host_password_surface.inc:734-735` assigns `self->sel_bound = self->drag_anchor` without clamping `drag_anchor` when text is deleted/replaced, and `lp_password_surface_get_selection_bounds` (`lines 1068-1072`) does not clamp `e` to `self->char_len`.
   - Assigning `self->sel_bound = self->drag_anchor` *before* calling `lp_password_surface_set_caret_internal(self, col, TRUE)` causes `prev_bound` inside `set_caret_internal` to already equal `self->drag_anchor`, suppressing AT-SPI selection notification and redraw whenever `self->caret == col`.
3. **[Low-Medium — Confirmed] Secret buffer aliasing UB/UAF & integer/index overflow bounds:**
   - `lp_password_surface_set_text_utf8` (`host_password_surface.inc:1004-1021`): if `text` aliases a suffix of `self->secret`, `lp_password_delete_range_internal` scrubs `self->secret` before `lp_password_insert_at_internal` reads `*want`.
   - `lp_password_insert_at_internal` (`host_password_surface.inc:417-430`): if `utf8` aliases `self->secret`, `lp_password_ensure_cap` can free `self->secret` (UAF) or `memmove`+`memcpy` overlaps (UB).
   - `lp_password_ensure_cap` (`line 118`: `needed_bytes + 1u`), `lp_password_insert_at_internal` (`self->secret_bytes + in_bytes` and `self->char_len + n_chars`), and `lp_password_surface_snapshot` (`line 810`: `total_bullets = self->char_len + self->preedit_chars` vs clamped `lp_password_make_bullets_str` at `max_count = (G_MAXINT - 1u) / 3u`) lacked upper-bound/overflow checks.
4. **[Low-Medium — Confirmed] IME reset, reentrancy, and unrooted/disabled key/submit guards:**
   - `lp_password_surface_set_editable(FALSE)` (`host_password_surface.inc:1023-1029`) does not reset `im_context` or clear `self->preedit_chars`; no `notify::sensitive` handler resets IM or clears `preedit_chars`/paste on disable.
   - `gtk_im_context_reset(self->im_context)` in `lp_password_on_notify_has_focus` (`line 759`) and `lp_password_surface_set_text_utf8` (`line 1010`) runs without `g_object_ref(self)` or a `resetting_im` guard against a real IME emitting synchronous `"commit"` during reset.
   - `lp_password_on_key_pressed` (`line 573`) does not check `self->unrooted` if CAPTURE-phase `on_native_input_key_pressed` -> Lean `onKeyDown` unmounts the widget.
   - `host_native_input_dispatch_submit` (`host_native_inputs.inc:92-96`) skips disabled `cur` (`if (!cur->enabled) continue`) rather than returning when the originating input `n` itself is disabled, allowing submit bubbling to an enabled ancestor `<form>` if `activate` ever fires on a disabled input.
5. **[Low-Medium — Confirmed] Missing `syncing_layout` guard on `dev_hmr.inc` callers of `host_sync_native_inputs`:**
   - `dev_hmr.inc:223-226` (`host_admit_module_styled`) and `dev_hmr.inc:254-257` (`host_admit_stylesheet`) call `host_sync_native_inputs(app)` without setting `app->syncing_layout = true` (unlike `host_layout` at `host_frame_pipeline.inc:382-388`). Saving/restoring `app->syncing_layout = true` inside `host_sync_native_inputs` protects all callers uniformly.
   - Related unverified HMR interaction: `host_hmr_ime_active` (`dev_hmr.inc:78-80`) only inspects fallback `app->ime_composing`, not `LpPasswordSurface` preedit, and `linux_compiled_hmr_inproc_test.c` does not currently include a `LpPasswordSurface` slot.

### 4.2 Verified Positives & Stated Unknowns

- **Clipboard refusal & scrubbing verified in source:** `Ctrl+C`, `Ctrl+X`, `Ctrl+Insert`, and `Shift+Delete` are all refused (`host_password_surface.inc:581-585`); `host_native_handle_singleline_changed` (`host_native_inputs.inc:155-157`) zeroes its temporary `strdup` copy before `free`; `lp_password_on_im_preedit_changed` (`line 510`) zeroes `pre` before `g_free`.
- **Grapheme stepping:** Caret/BackSpace/Delete step per UTF-8 codepoint (`g_utf8_strlen`), consistent with rendered bullet count and masked `GtkText` behavior.
- **Stated unknowns respected:** Physical IBus/Fcitx/CJK composition engines and Orca screen-reader behavior remain explicitly unverified by source inspection or headless Xvfb runs.

---

## 5. Challenge 4 — Acceptance Instrumentation, Raw Logs, Closure Manifests & Axiom Policy

### 5.1 Confirmed Instrumentation Defects Found & Fixed in This Commit

1. **Empty retained `python_gate_unittest.log` (0 bytes) & missing stderr capture (`run_password_accessibility_tests.sh`):**
   - `run_password_accessibility_tests.sh:66-67` piped `python3 -m unittest -v ... | tee ...` without `2>&1`. Because Python `unittest` writes to `stderr`, the retained `python_gate_unittest.log` in both `~/.cache/lakeport/tasks/linux-password-a11y/evidence/` and `~/.cache/lakeport/tasks/linux-password-a11y-acceptance-20261123-w2/pw-suite/evidence/` is **0 bytes**.
   - Lines `197-221` likewise omitted `2>&1` on `inproc_{plain,sanitized}.log` and `atspi_probe_{plain,sanitized}.log`, dropping stderr diagnostics (including ASan/UBSan reports on failure).
   - **Fixed** in `packages/lakeport-desktop/linux/tests/run_password_accessibility_tests.sh`.
2. **Incomplete final-source closure manifests (`source-sha256.txt`, `conformance-221/receipt.json`, `hmr-221/receipt.json`):**
   - `run_password_accessibility_tests.sh:225-236` omitted `host/host_frame_pipeline.inc` (edited in the integration commit), `dev_hmr.inc`, and `run_password_accessibility_tests.sh` itself.
   - `run_linux_compiled_conformance_221.sh:364-416` hashed `layout_native.c` and Lean/closure inputs but **none** of the candidate Linux GTK4 host C sources (`lakeport_linux_host.c`, `host/*.h`, `host/*.inc`, `dev_hmr.inc`) or conformance drivers.
   - `run_linux_compiled_hmr_221.sh:441-471` omitted `layout_native.c`, all Linux host C sources, `borrowed_prior_cli_bin`, `toolchain_overlay_221_json`, and `linux_compiled_hmr_inproc_test.c`.
   - **Fixed** in all three runners so future runs record complete `host_sources_sha256` / `source-sha256.txt` closure manifests.
3. **Silent `any_data=None`/`""` gap in `require_redacted_text_changed_events` (`drive_linux_gtk_e2e.py:351-365`):**
   - When an AT-SPI `object:text-changed` event reported `detail2 > 0` (non-zero character span), `any_data=None` or `""` previously passed without error.
   - **Fixed** in `drive_linux_gtk_e2e.py` (with controlled-double regression tests in `test_password_accessibility_gate.py`) while keeping `require_redacted_password_accessibility` **100% intact and unweakened**.
4. **Runner hardening & root-path unittest import (`run_linux_compiled_hmr_221.sh`, `test_lean_axiom_policy.py`):**
   - `run_linux_compiled_hmr_221.sh:415-431` missed the Xvfb socket readiness failure check after the wait loop, `OMP_NUM_THREADS=1`, `OPENBLAS_NUM_THREADS=1`, and `2>&1` on `hmr_inproc_221.log`. **Fixed.**
   - `test_lean_axiom_policy.py` lacked `sys.path.insert` for its own directory, causing `ModuleNotFoundError` when invoked from repo root without manual `PYTHONPATH`. **Fixed.** Strict `verify_lean_axioms.py` from `a0ff235c` is preserved untouched and verified against all retained App (7 subjects) and HMR (`gen1`/`gen2`/`bad`) axiom logs.

### 5.2 Remaining Visual/E2E Signal Limitations (Noted Transparently)

- **Screenshot masking signal strength (`drive_linux_gtk_e2e.py:958-967`):** `count_dark_pixels(img4, pw_local) >= 25` proves dark glyphs were rendered in the passcode box, not that those pixels are bullets (`•`) rather than plaintext glyphs. Visual bullet masking still relies on the bullet-only `PangoLayout` code path plus human/template inspection of `04_password_masked.png`.
- **Live X11 E2E clipboard coverage (`drive_linux_gtk_e2e.py:912-917`):** E2E verifies `Ctrl+C` clipboard sentinel preservation over X11; `Ctrl+X`, `Ctrl+Insert`, and `Shift+Delete` refusal are verified in source (`host_password_surface.inc:581-585`) and in-process tests rather than via live `xdotool` E2E.

---

## 6. Prepared Minimal SHA-Bound Unapplied C/Test Patch

Because this review wave is strictly **SOURCE / LIGHTWEIGHT ONLY**, no uncompiled C edits were committed to the worktree. A minimal, API-preserving C/test patch addressing Challenges 1–3 has been generated against clean `a0ff235c`, verified cleanly with `git apply --check` (both on `a0ff235c` and on top of this review commit), and stored on disk outside `/dev/shm`:

- **Path:** `/home/ubuntu/.cache/lakeport/tasks/linux-password-review-20261123/linux-password-surface-review-fixes.patch`
- **Base commit:** `a0ff235c`
- **Size:** `41888` bytes (`3 files changed, 419 insertions(+), 49 deletions(-)`)
- **SHA-256:** `acda9701541acaaa1db26e34d992620a66fe2b6bdd64615d65f91997cd32feb7`
- **Files covered:**
  1. `packages/lakeport-desktop/linux/host/host_password_surface.inc` — per-request `LpPasswordPasteReq` + `paste_epoch` + fresh `GCancellable`; `GtkWidgetClass::root`/`unroot` overrides; `notify::sensitive` handler; `lp_password_reset_im_safe` (`g_object_ref` + `resetting_im`); `unrooted` guards in `on_paste_ready`/`on_key_pressed`/`on_click_pressed`/`on_drag_update`/`on_im_commit`; `drag_anchor` clamping & `prev_bound` fix; secret self-aliasing copy+scrub and overflow/max_count guards; `lp_password_surface_set_caret_color` honoring authored `caret-color` including `transparent`.
  2. `packages/lakeport-desktop/linux/host/host_native_inputs.inc` — forward `caret` ARGB to `lp_password_surface_set_caret_color`; verify `inst->editor == GTK_WIDGET(widget)` in singleline/multiline/activate/focus/key callbacks; block disabled submit bubbling; cancel pending paste and disconnect `app` from attached event controllers via `gtk_widget_observe_controllers` in `release_slot`; save/restore `app->syncing_layout = true` inside `host_sync_native_inputs`.
  3. `packages/lakeport-desktop/linux/tests/password_accessibility_test.c` — deterministic `run_review_hardening_tests()` covering authored `caret-color` (`#ff00aa` + `transparent`), self-aliasing, `drag_anchor` clamp, `readOnly` preedit reset, delayed async paste invalidation across `set_text_utf8`, `readOnly` ON->OFF, `disabled` ON->OFF, caret move, overlapping double paste, `password -> ordinary` remount, and `GtkWindow::destroy` weak-pointer/zero-capture safety.

---

## 7. Lightweight Verification Performed (Non-Compiled Scope)

All checks ran on disk with zero C/Lean/CLI compilation, zero GUI/Xvfb, and zero locks:

1. `python3 -m unittest -v packages/lakeport-desktop/tests/linux-compiled-conformance/test_password_accessibility_gate.py` -> **PASS (7 tests)** *(controlled-double AT-SPI gate + runner-script hygiene only)*.
2. `python3 -m unittest -v packages/lakeport-desktop/tests/linux-compiled-conformance/test_lean_axiom_policy.py` -> **PASS (4 tests)** *(from repo root without manual `PYTHONPATH`)*.
3. `bash -n` on `run_password_accessibility_tests.sh`, `run_linux_compiled_conformance.sh`, `run_linux_compiled_conformance_221.sh`, `run_linux_compiled_hmr_221.sh` -> **PASS**.
4. `python3 -m py_compile` on `probe_password_atspi.py`, `drive_linux_gtk_e2e.py`, `test_password_accessibility_gate.py`, `verify_lean_axioms.py`, `test_lean_axiom_policy.py` -> **PASS**.
5. Strict `verify_lean_axioms.py` replay against retained `conformance-221/evidence/proof-axioms-221.log` (7 subjects) and `hmr-221/evidence/hmr_axioms_{gen1,gen2,bad}.log` (1 subject each) -> **PASS (`['Classical.choice', 'Quot.sound', 'propext']`)**.
6. `git apply --check /home/ubuntu/.cache/lakeport/tasks/linux-password-review-20261123/linux-password-surface-review-fixes.patch` -> **PASS**.

---

## 8. Unrun Runtime Challenges & Concrete Later Acceptance Sequence

### Explicitly Unrun in This Wave
- Compiling and executing the unapplied C/test patch under `-Wall -Wextra -Werror` (plain + ASan/UBSan) and live private-bus AT-SPI2 (`run_password_accessibility_tests.sh`).
- Re-running host regression suites (`r1..r5`), current-221 compiled-Lean GTK4 conformance (`run_linux_compiled_conformance_221.sh`), and current-221 positive no-native-view HMR (`run_linux_compiled_hmr_221.sh`) after applying the C patch.
- **Physical desktop IME / screen-reader validation:** live IBus/Fcitx/CJK preedit + commit + reset behavior and real Orca announcement of `role="text"` + `roledescription="password text"` on Ubuntu 24.04 GTK 4.14.5.
- **Final current-HEAD combined CLI build (`UNRUN`):** end-to-end re-emission using the combined CLI built from current HEAD (owned by task `de553c00` wave).

### Concrete Reserved-Linux-Wave Acceptance Command Sequence

Run **only** when the local compile wave is free, enforcing canonical nonblocking lock ordering (`pure-compile.lock -> lean-build.lock`), `-j1`, per-child RSS `<= 3 GiB`, disk free `>= 10 GiB`, host `MemAvailable >= 16 GiB`, every finite ancestor cgroup RAW headroom `>= 16 GiB`, unchanged `cgroup_oom_kill` (baseline `11`), and disk-backed `TMPDIR` (never `/dev/shm`):

```bash
# 0. Verify patch SHA-256 and apply cleanly in the Linux acceptance worktree
PATCH="$HOME/.cache/lakeport/tasks/linux-password-review-20261123/linux-password-surface-review-fixes.patch"
echo "acda9701541acaaa1db26e34d992620a66fe2b6bdd64615d65f91997cd32feb7  $PATCH" | sha256sum -c -
git apply --check "$PATCH" && git apply "$PATCH"

# 1. Preflight resource guard (host >= 16 GiB AND every finite ancestor RAW headroom >= 16 GiB, disk >= 10 GiB, oom_kill unchanged)
python3 - <<'PY'
import pathlib, sys
sys.path.insert(0, "tools/proof-audit")
import audit
r = audit.check_resource_guard(baseline_oom_kill=11, min_mem_gib=16.0, min_disk_gib=10.0)
print(r)
PY

# 2. Host-only password accessibility + review hardening suite (plain + ASan/UBSan + private-bus AT-SPI2)
#    Internally enforces pure-compile.lock -> lean-build.lock nonblocking flock, -j1, and check_resource_guard.
LAKEPORT_PASSWORD_A11Y_TASK="$HOME/.cache/lakeport/tasks/linux-password-review-accept/pw-suite" \
  bash packages/lakeport-desktop/linux/tests/run_password_accessibility_tests.sh

# 3. Current-221 compiled-Lean GTK4 conformance + external AT-SPI2 E2E (now records host_sources_sha256 in receipt.json)
LAKEPORT_LINUX_CONFORMANCE_221_TASK="$HOME/.cache/lakeport/tasks/linux-password-review-accept/conformance-221" \
  bash packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_conformance_221.sh

# 4. Current-221 positive no-native-view actual-Lean HMR (now records host_sources_sha256 + Xvfb/OMP/OPENBLAS guards)
LAKEPORT_LINUX_HMR_221_TASK="$HOME/.cache/lakeport/tasks/linux-password-review-accept/hmr-221" \
  bash packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_hmr_221.sh

# 5. Strict post-run checks: non-empty python_gate_unittest.log, strict axiom logs, unchanged oom_kill=11
test -s "$HOME/.cache/lakeport/tasks/linux-password-review-accept/pw-suite/evidence/python_gate_unittest.log"
python3 -m unittest -v packages/lakeport-desktop/tests/linux-compiled-conformance/test_password_accessibility_gate.py
python3 -m unittest -v packages/lakeport-desktop/tests/linux-compiled-conformance/test_lean_axiom_policy.py
```


## Parent review and integration

The lightweight runner/policy changes were integrated as `7135b18a`. Parent rechecked the C/test patch digest (`acda9701541acaaa1db26e34d992620a66fe2b6bdd64615d65f91997cd32feb7`) and clean applicability without applying it. All eleven Python policy/runner groups and syntax checks for four shell runners pass in the integrated checkout. This does not execute the proposed C fixes.

The callback teardown finding is conditional on a later completion reaching a live GLib loop after host teardown; the source establishes a lifetime hazard, not an observed sanitizer crash in this review. Prior live redaction evidence remains historical evidence for its exact revision. Broad Linux lifecycle acceptance is withheld until the prepared patch is compiled and challenged under plain/sanitized GTK and private-bus probes, current-221 conformance and actual-Lean HMR.

The next local Linux wave should also challenge active native-input preedit during HMR and confirm complete candidate host/user-header dependency inventories. The current added receipt dictionaries hash the named host files; compiler dependency files or a verified include-tree inventory are needed before describing them as an exhaustive compilation-input closure. The existing compiler reservation remains with the combined CLI wave; the Linux lifecycle repair should run before the renderer tail-recursion wave once that reservation is released.

### Parent source inventory preparation

The parent added [source_inventory.py](../../packages/lakeport-desktop/tests/linux-compiled-conformance/source_inventory.py)
and wired it into the host-only password runner and both current-221 runners.
It snapshots tracked and non-ignored untracked files across the Linux host,
shared native host, web host headers, conformance harness, and app fixture trees
before compilation. A local capture inventories 521 files. This intentionally
includes unused files; it is a conservative repository input inventory, not a
claim that every captured file was compiled.

Each individual compilation is now configured to retain a distinct GCC `-MMD`
dependency file. Before a new PASS receipt, verification requires every object in the runner’s host build tree
to have such a file, hashes the actual user dependencies, rejects
repository dependencies omitted from the snapshot, and checks that the whole
repository input inventory is unchanged. Current-221 receipts bind the resulting
JSON by SHA-256. System headers are excluded by `-MMD`; external toolchain headers
and generated app inputs are hashed after compilation and retain their separate
provenance. These unsigned snapshots do not prove that a source was never changed
and restored during a build.

Five fixture-only groups cover previously unlisted headers, source mutation,
addition/deletion, symlinks, missing dependency files, out-of-inventory repository
headers, Make escaping, and malformed rules. Three shell syntax checks pass.
No C compiler was launched: actual GCC depfile capture and compiled/live
acceptance of this runner revision remain required in the next Linux wave.
The SHA-bound C lifecycle patch remains unapplied.
