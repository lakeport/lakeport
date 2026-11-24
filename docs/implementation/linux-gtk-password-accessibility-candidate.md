# Linux GTK 4.14.5 Secure-Password Accessibility Repair Candidate & Independent Review

- **Status**: **SOURCE CANDIDATE ONLY — NOT PROMOTED; P0 PASSWORD-ACCESSIBILITY GATE REMAINS OPEN**
- **Base commit**: `c7893ab8` (`fix(linux): map canonical heading tags without treating paragraphs as headings`)
- **Candidate branch**: `t3/gtk-password-accessibility`
- **Compiler/GUI wave coordination**: Local C/C++/Lean compilation, full CLI/SDK builds, ASan/UBSan runs, and live Xvfb/GTK/AT-SPI2 executions are **EXPLICITLY UNRUN** in this wave because renderer task `29757aef-d005-4181-b8c6-64905cb8561f` owned the local compiler/checker/emcc/browser/GUI wave. Source-only changes do **not** close the P0 gate and do **not** promote the Linux candidate; a subsequent dedicated acceptance wave must compile and run all C, ASan/UBSan, and live AT-SPI2 gates.
- **Ownership boundary**: Strictly limited to `packages/lakeport-desktop/linux/**`, `packages/lakeport-desktop/tests/linux-compiled-conformance/**`, and this single unnumbered evidence note. Zero edits to canonical shared layout/CSS/wire/text native C, Lean/SDK/CLI/JS/other-host/workflow/storage files, or `docs/implementation/linux-compiled-gtk-conformance-closeout.md`. Preserves the archived 219-module SDK receipt and generated `App.c`.

---

## 1. Root Cause (Pinned GTK 4.14.5 Upstream & Installed Headers)

Prior accepted candidate `55ae1995` instantiated bare `GtkText` widgets with `accessible-role = GTK_ACCESSIBLE_ROLE_TEXT_BOX` and `visibility = FALSE` for single-line password inputs. Live AT-SPI2 bus inspection recorded `gtk4_14_5_atspi_text_exposes_buffer = true` and returned plaintext secrets via `Text.GetText(0, -1)`.

Inspection of pinned upstream GTK 4.14.5 source and installed `/usr/include/gtk-4.0` headers confirms four interacting leaks on GTK 4.14.5:

1. **`GtkText` `GtkAccessibleText.get_contents` (`gtk/gtktext.c:6935`)**: Reads `gtk_editable_get_text()` and slices raw UTF-8 without checking `gtk_text_get_visibility()`.
2. **`GtkEditable` AT-SPI2 text signals (`gtk/a11y/gtkatspitext.c:1903+`)**: Prioritizes `GtkAccessibleText` when querying text, and also hooks `GtkEditable`'s `insert-text` / `delete-text` signals on any widget implementing `GtkEditable`, forwarding raw plaintext payloads over `object:text-changed:insert` / `object:text-changed:delete`.
3. **`EditableText` interface (`gtk/a11y/gtkatspieditabletext.c`)**: Automatically exposed on any accessible implementing `GtkEditable`, enabling `CopyText` / `CutText` bypasses.
4. **Child traversal / hit-test escape (`gtk/a11y/gtkatspicomponent.c`)**: `Component.GetAccessibleAtPoint` walks `gtk_accessible_get_first_accessible_child` without checking `gtk_at_context_should_present`, meaning an unshielded internal `GtkText` child can still be reached unless the parent widget suppresses accessible child traversal.

---

## 2. Public-API Mitigation (`LpPasswordSurface`) & Honest GTK 4.14.5 Role Limitation

### Mitigation Architecture
Implemented entirely with public GTK 4.10 / 4.14 APIs (no GTK global interface vtable mutation, no runtime patching, no global AT-SPI disablement, no hiding of password controls from assistive tech, no downgrade to canvas editing):

- **`packages/lakeport-desktop/linux/host/host_password_surface.inc`**:
  - Defines `LpPasswordSurface`, a `GtkWidget` subclass with CSS name `"lp-password-surface"` and accessible role `GTK_ACCESSIBLE_ROLE_TEXT_BOX`.
  - Implements `GtkAccessible` and (guarded by `#if GTK_CHECK_VERSION(4, 14, 0)`) `GtkAccessibleText`, and intentionally does **not** implement `GtkEditable`.
  - Owns an internal `GtkText` editing delegate configured with `accessible-role = GTK_ACCESSIBLE_ROLE_NONE`, `visibility = FALSE`, and `propagate-text-width = FALSE` so normal keyboard editing, IME, clipboard refusal, and visual bullet masking work natively.
  - Overrides `GtkAccessibleInterface.get_first_accessible_child` to return `NULL`, preventing AT-SPI2 child enumeration and `Component.GetAccessibleAtPoint` descent into the internal `GtkText`.
  - Overrides `GtkAccessibleInterface.get_platform_state` to delegate `GTK_ACCESSIBLE_PLATFORM_STATE_FOCUSABLE` and `GTK_ACCESSIBLE_PLATFORM_STATE_FOCUSED` to the internal `GtkText` and emits `gtk_accessible_update_platform_state` on `notify::has-focus` / `notify::focusable`.
  - Implements every `GtkAccessibleText` virtual method using only `GtkEntryBuffer` character length (`gtk_entry_buffer_get_length`) and UTF-8 bullet `U+2022` (`\xE2\x80\xA2`) with trailing NUL byte — never reading or forwarding plaintext characters:
    - `get_contents`: returns `[start, end)` bullets only.
    - `get_contents_at`: for `CHAR` returns the single bullet at `offset`; for `WORD` / `SENTENCE` / `LINE` / `PARAGRAPH` returns the entire masked range `[0, len)` so word/whitespace boundaries are never leaked.
    - `get_caret_position` / `get_selection`: reports accurate character-offset caret and selection bounds.
    - `get_attributes` / `get_default_attributes`: returns `TRUE` with freshly allocated empty `g_new0(char *, 1)` `GStrv`s (avoids GTK 4.14.5's NULL-`GStrv` dereference in `GetAttributeValue` / `GetDefaultAttributes` and avoids LSan leaks when `include_defaults = FALSE` in `GetAttributeRun`).
    - Buffer signals (`inserted-text` / `deleted-text`) notify `gtk_accessible_text_update_contents` with bullet-only `GBytes` (`n_chars` bullets, never reading `chars`), and caret/selection property changes notify `gtk_accessible_text_update_caret_position` / `gtk_accessible_text_update_selection_bound`.
- **`packages/lakeport-desktop/linux/host/host_native_inputs.inc` & `host_state.h`**:
  - Tracks `GtkWidget *accessible` on `HostNativeInputInst` (pointing to `LpPasswordSurface` for password inputs, and to `editor` for ordinary/multiline inputs).
  - Recreates the native control slot whenever `multiline` or `is_password` transitions (`ordinary <-> password`), unparenting/disposing the old widget so no stale AT-SPI2 object path or cached pre-transition accessible can expose future secrets, while preserving focus, selection bounds, and caret offset without spurious blur/focus-leave events.
  - Syncs `gtk_widget_set_sensitive` on `inst->accessible` when distinct from `inst->editor`.
  - `host_sync_a11y_tree` targets `ni->accessible ? ni->accessible : ni->editor`, preserving label, description, placeholder, `READ_ONLY`, `DISABLED`, `REQUIRED`, `INVALID`, and focus semantics on the exposed password surface.

### Honest Public-API Role Limitation on GTK 4.14.5
- In GTK 4.14.5 (`gtk/a11y/gtkatspiutils.c:318`), `ATSPI_ROLE_PASSWORD_TEXT` is hardcoded strictly to `GTK_IS_PASSWORD_ENTRY(accessible)` — there is no `GTK_ACCESSIBLE_ROLE_PASSWORD` enum value in GTK 4.14, and `GtkPasswordEntry` is a `final` (`G_DECLARE_FINAL_TYPE`) class that implements `GtkEditable` (which on GTK 4.14.5 leaks plaintext over `Text.GetText`, `object:text-changed`, and `EditableText.CopyText/CutText`).
- Consequently, on GTK 4.14.5 without patching GTK or mutating private interface vtables, a public-API confidential password surface cannot emit `ATSPI_ROLE_PASSWORD_TEXT`; `LpPasswordSurface` honestly reports `GTK_ACCESSIBLE_ROLE_TEXT_BOX` (AT-SPI role `'text'`) with strict bullet-only `Text`, zero `EditableText` bypass, zero child escape, and full semantic label/description/placeholder/state metadata.

---

## 3. Independent Source Review of Candidate `55ae1995`

All host files touched by `55ae1995` (`host_native_inputs.inc`, `host_a11y.inc`, `host_gestures.inc`, `host_frame_pipeline.inc`, `host_svg_img_paint.inc`, `dev_hmr.inc`, `host_state.h`, `lakeport_linux_host.c`) were reviewed independently:

| # | Area | Finding in `55ae1995` / `c7893ab8` | Resolution in this candidate |
|---|------|------------------------------------|------------------------------|
| 1 | `host_native_inputs.inc` | Bare `GtkText` with `TEXT_BOX` role exposed password plaintext via GTK 4.14.5 AT-SPI2 `Text.GetText`, `object:text-changed`, and `EditableText`. | Replaced password slot with `LpPasswordSurface` (`host_password_surface.inc`) and forced full slot recreation across `ordinary <-> password` transitions. |
| 2 | `host_native_inputs.inc` | `readOnly` / `!enabled` native controls only blocked interactive keyboard editing; programmatic GTK buffer edits (e.g., `gtk_editable_set_text` / `gtk_text_buffer_set_text`) mutated widget state or dispatched events. | `on_native_text_changed` and `on_native_textbuf_changed` now revert mutations back to canonical `mn->value` under `inst->syncing = true` with zero Lean dispatch. |
| 3 | `host_a11y.inc` | Numeric PIN password inputs with `min`/`max` attributes could leak their plaintext value through `GTK_ACCESSIBLE_PROPERTY_VALUE_NOW`. | Guarded `VALUE_NOW` publication with `!host_input_is_password(mn)` and reset `VALUE_NOW`/`VALUE_MIN`/`VALUE_MAX` when absent or masked. |
| 4 | `host_gestures.inc` | Fallback GTK IM context `on_gtk_im_retrieve_surrounding` could expose password text to input methods, and `on_gtk_im_delete_surrounding` did not guard `readOnly`. | Blocked `on_gtk_im_retrieve_surrounding` on password inputs and blocked `on_gtk_im_delete_surrounding` on `readOnly` inputs. |
| 5 | `host_a11y.inc` | `aria-level` parsing used `strtod`, accepting fractional/trailing strings (`"2.5"`, `"2.0"`, `"2px"`), and omitted `lp_node_style_attr(mn->style, "aria-level")` fallback. | Preserved `c7893ab8`'s canonical heading ordinal helper (`TextTag` h1..h3=1..3, p=4 excluded, h4..h6=5..7; `ContainerTag` h1..h3=8..10, p=11 excluded, h4..h6=23..25) and added strict integer `host_a11y_parse_heading_level` (`1..6` only) with style-attr fallback. |
| 6 | `host_a11y.inc` | Cleared accessibility properties (`PLACEHOLDER`, `LEVEL`, `MULTI_LINE`, `MODAL`, `VALUE_*`) were never reset, and `ACTIVE_DESCENDANT` remained stale when focus moved from a proxy to a native input. | Added `gtk_accessible_reset_property` / `gtk_accessible_reset_relation` cleanup paths. |
| 7 | `desktop_hybrid_controls_test.c` | Existing test asserted `inp4->container == inp4->editor` for password input node 4. | Updated to assert `LP_IS_PASSWORD_SURFACE(inp4->container)` while password and ordinary `GtkText` (`container == editor`) after transitioning to non-password. |
| 8 | `dev_hmr.inc`, `host_frame_pipeline.inc`, `host_svg_img_paint.inc` | Reviewed independently against `55ae1995`. | No defects requiring further host changes found. |

---

## 4. Durable Tests Added / Updated

- **`packages/lakeport-desktop/tests/linux-compiled-conformance/drive_linux_gtk_e2e.py`**:
  - Preserves parent `030538e3`'s strict `require_redacted_password_accessibility(node, secret)` untouched (no exception suppression, fails on plaintext or inconclusive results).
  - Adds `require_deep_redacted_password_accessibility` (subranges, `GetCharacterAtOffset`, all 5 `GetStringAtOffset` granularities, caret/selection, `GetDefaultAttributes`/`GetTextAttributes`/`GetAttributeRun`/`GetTextAttributeValue`, `Component.GetAccessibleAtPoint`, `EditableText` absent, `child_count == 0`, valid UTF-8) and `require_redacted_text_changed_events` (live `object:text-changed` listener over type/delete/paste).
  - Asserts `heading_attrs.get("level") == "1"` in Step 1 and deep redaction + live event verification in Step 5.
- **`packages/lakeport-desktop/tests/linux-compiled-conformance/test_password_accessibility_gate.py`**:
  - Preserves all 3 original `PasswordGateTests` fixture groups passing and adds 3 `DeepPasswordGateTests` fixture groups (6/6 passing).
- **`packages/lakeport-desktop/tests/linux-compiled-conformance/linux_compiled_inproc_conformance_test.c`**:
  - Adds in-process assertions for `LpPasswordSurface`, `GtkAccessibleTextInterface` bullet-only redaction, programmatic `readOnly` GTK edit revert, and canonical heading ordinal / `aria-level` parsing.
- **`packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_conformance.sh`**:
  - Runs `test_password_accessibility_gate.py` during preflight while preserving archived 219-module SHA-256 verification and resource guard.
- **Standalone host-only component suite (no Lean/SDK/CLI rebuild required)**:
  - `packages/lakeport-desktop/linux/tests/password_accessibility_test.c`: heading ordinal positive/negative matrix, `LpPasswordSurface` Unicode `"é秘密🔐!"` / caret / selection / attributes / focus delegation / PIN `VALUE_NOW` / `readOnly`+`disabled` revert / weak-pointer disposal across `ordinary <-> password` transitions & unmount, plus `--interactive-bus` stdin-controlled probe mode.
  - `packages/lakeport-desktop/linux/tests/probe_password_atspi.py`: private-bus external AT-SPI2 driver verifying fresh D-Bus paths across `ordinary -> password -> ordinary -> password`, cached pre-transition ordinary node defunct/unreadable, live `object:text-changed` events across type/paste/delete, Unicode 5-bullet UTF-8, `Component.GetAccessibleAtPoint`, and `EditableText` absence.
  - `packages/lakeport-desktop/linux/tests/run_password_accessibility_tests.sh`: resource guard, task-cache path guard, Python gate unittest, plain + ASan/UBSan builds, and isolated `Xvfb` + private `dbus-run-session` + `at-spi-bus-launcher` probe.

---

## 5. Verification Matrix

### Executed & Passed (Lightweight, Non-Compiler / Non-GUI Only)

| Check | Command | Result |
|-------|---------|--------|
| Shell syntax | `bash -n packages/lakeport-desktop/linux/tests/run_password_accessibility_tests.sh packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_conformance.sh` | **PASS** (exit 0) |
| Python bytecode compile | `python3 -m py_compile packages/lakeport-desktop/tests/linux-compiled-conformance/drive_linux_gtk_e2e.py packages/lakeport-desktop/tests/linux-compiled-conformance/test_password_accessibility_gate.py packages/lakeport-desktop/linux/tests/probe_password_atspi.py` | **PASS** (exit 0) |
| Strict password gate fixtures | `python3 -m unittest -v packages/lakeport-desktop/tests/linux-compiled-conformance/test_password_accessibility_gate.py` | **PASS** (6/6 tests OK in 0.015s) |
| Probe script import check | `python3 -c "import importlib.util ..."` on `probe_password_atspi.py` | **PASS** (exit 0) |
| Static GTK 4.14.5 header & host C audit | Verified signatures, macros, enums, and `#include` order against `/usr/include/gtk-4.0/gtk/{gtkaccessible.h,gtkaccessibletext.h,gtkwidget.h}` and `packages/lakeport-host/native/{element_value.c,semantic_props.c}` | **PASS** (manual static audit only — not a substitute for C compilation) |

### Explicitly UNRUN (Deferred to Dedicated Acceptance Wave)

| Gate | Status | Reason |
|------|--------|--------|
| Host C compilation (`-Wall -Wextra -Werror`) of `lakeport_linux_host.c` & host tests | **UNRUN** | Compiler wave owned by `29757aef-d005-4181-b8c6-64905cb8561f` |
| ASan + UBSan build & execution of `password_accessibility_test` | **UNRUN** | Compiler/GUI wave owned by `29757aef-d005-4181-b8c6-64905cb8561f` |
| `desktop_hybrid_controls_test` compile & run | **UNRUN** | Compiler/GUI wave owned by `29757aef-d005-4181-b8c6-64905cb8561f` |
| Standalone live Xvfb + private AT-SPI2 bus probe (`run_password_accessibility_tests.sh`) | **UNRUN** | Compiler/GUI wave owned by `29757aef-d005-4181-b8c6-64905cb8561f` |
| Archived-219 compiled-Lean GTK in-proc & live E2E conformance (`run_linux_compiled_conformance.sh`) | **UNRUN** | Compiler/GUI wave owned by `29757aef-d005-4181-b8c6-64905cb8561f` |

---

## 6. Next-Wave Acceptance Commands

Once the compiler/GUI wave is clear, run both suites against this commit (no full Lean/SDK re-emission is needed; the archived 219-module receipt and generated `App.c` remain intact):

```bash
# 1. Host-only component, ASan/UBSan, and live private-bus AT-SPI2 password suite
bash packages/lakeport-desktop/linux/tests/run_password_accessibility_tests.sh

# 2. Existing hybrid-controls unit test (compile + run under Xvfb)
#    (verify node 4 LpPasswordSurface + password->ordinary transition)

# 3. Full archived-219 compiled-Lean GTK in-proc + live E2E conformance suite
bash packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_conformance.sh
```

Promotion requires all of the above to compile cleanly, pass ASan/UBSan with zero leaks/UB, and pass strict external AT-SPI2 inspection (`Text.GetText`, granularities, `Component.GetAccessibleAtPoint`, `EditableText` absent, live `object:text-changed` events, and mode-transition invalidation) without exception suppression.

---

## 7. Candidate Source SHA-256 Inventory

| SHA-256 | File |
|---------|------|
| `1bf72551fe11202ff66dfbc0d5b98fd642f17dad2dbe48d55e606f10216f0f3c` | `packages/lakeport-desktop/linux/lakeport_linux_host.c` |
| `65f36a7425b132173247ae653b36aae400bd0fe7dac35da9c2cd30df7fd30369` | `packages/lakeport-desktop/linux/host/host_state.h` |
| `d0c6903e7b72fa1d2e66b7f7e6de70616a1358cf74c009e4f4761f4ccb26cb3a` | `packages/lakeport-desktop/linux/host/host_password_surface.inc` |
| `3aa70ac3dfb46a011ae24b89dd6a6167c43114975d82e47b1cc530a31f49b318` | `packages/lakeport-desktop/linux/host/host_native_inputs.inc` |
| `4aa225ef566a8fe67c48d570f082f973798a096b698cd15eaacc69aa3df3e8ab` | `packages/lakeport-desktop/linux/host/host_a11y.inc` |
| `a3c16317e16d7269368ef9e4171e7376c0b8db5abf65f53ee9967bb10dfb3b68` | `packages/lakeport-desktop/linux/host/host_gestures.inc` |
| `6f9d11d521d81d2ef4dd64025e312d0d80ee0afcb8e781ea78d47fd762134c24` | `packages/lakeport-desktop/linux/tests/desktop_hybrid_controls_test.c` |
| `971af1dfcf130d09f32cf60789251dabfbec3d5cd030925734a2c7fe7315eb72` | `packages/lakeport-desktop/linux/tests/password_accessibility_test.c` |
| `61315b76f0b8f491d6aaa7dd3d58b434022aaccfd40740f4b2c94e5777c123ff` | `packages/lakeport-desktop/linux/tests/probe_password_atspi.py` |
| `d68dc39cdc9742c685dbf32194c638d6f0d73e9083625822e11cfc2a65766b82` | `packages/lakeport-desktop/linux/tests/run_password_accessibility_tests.sh` |
| `b21b50c0577d26b4f392be50d9b5d5451ef457cdd65413d2f060f03e77a79bdd` | `packages/lakeport-desktop/tests/linux-compiled-conformance/drive_linux_gtk_e2e.py` |
| `49665f084f775bf0289ab03b512bf05af8d359bfdd05df9f3e4f118ff5747665` | `packages/lakeport-desktop/tests/linux-compiled-conformance/test_password_accessibility_gate.py` |
| `bcc54958ec6ca15047263f8baae2f523c85018f5ce40cef1b75d9d653f88704f` | `packages/lakeport-desktop/tests/linux-compiled-conformance/linux_compiled_inproc_conformance_test.c` |
| `8d84dd4499e10d8f47219d48f3bafaac29b321a9a440c5771522606338b94989` | `packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_conformance.sh` |
