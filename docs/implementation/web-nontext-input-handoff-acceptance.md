# Web Non-Text Input Handoff Acceptance

This note records the completion of the non-text web input handoff repair and cross-browser E2E acceptance pass, building on the prior predicate review ([web-nontext-input-handoff-review.md](./web-nontext-input-handoff-review.md)) and `<select>` projection design ([web-select-input-handoff-projection.md](./web-select-input-handoff-projection.md)).

## Verified Artifact Digests

| Artifact | SHA-256 |
| --- | --- |
| `packages/lakeport-cli/web-runtime/dom-renderer.mjs` | `442f872bda56debf8ee76f69136d235a3f145822d5b84a1990bd4bb955f34b14` |
| `packages/lakeport-cli/web-runtime/element.mjs` | `7a9e083021bb55126cda8ee7f5a0b4b643b7fc5ea6dbf6327d62dc97d5ff764c` |
| `packages/lakeport-cli/web-runtime/boot.mjs` (unchanged) | `7324c69d45acca4e8f80498e87e1fe64117f6c14818f7e2dc05171d9b4882b08` |
| `packages/lakeport-cli/tests/nontext_input_handoff.test.mjs` | `d3c88783d1a09f6d1c330db14eb2b34ed49e4ef548ce8aa83f7d13a4b532b684` |
| `packages/lakeport-cli/tests/nontext_input_handoff_browser_fixture.mjs` | `f4aaa87522aef3b9a7ee338c77291baddc29b4d6fd7c3c89680cecbcdca80fca` |
| `packages/lakeport-cli/tests/web_nontext_input_handoff_browser.test.mjs` | `b80756fafae164278f9d982d076eb310019e1adbbf1c51bceefcd3836898544f` |

## Audit Findings and Runtime Fix

1. **Schema3 & wire alignment confirmed**: Audited `packages/lakeport-core/Lakeport/Core/Element.lean`, `packages/lakeport-web/LakeportWeb/Element/Structural.lean`, `packages/lakeport-host/native/web_host.c`, `packages/lakeport-cli/web-runtime/element.mjs`, and `packages/lakeport-cli/web-runtime/boot.mjs`. Schema3 `InputType` codes (`0..11`: `text` through `file`), `checked`, `indeterminate`, `min`/`max`/`step`/`required`/`readOnly`/`autoComplete`/`name`/`form`, `SelectProps`/`OptionProps`/`OptGroupProps`, and `ValueWrite` (`[0]` preserve vs `[1, v]` controlled write) already match 1:1 between Lean, C, and JS. All HMR handoff gating in `boot.mjs` flows through `DomRenderer.hasUnmigratedInputState()`, so no edits to `boot.mjs` or Lean wire codecs were required.
2. **SSG hydration adoption defect fixed in `DomRenderer.#adopt()`**: Prior to this pass, `#adopt()` compared raw `el.value !== defaultValue && el.value !== n.value` for every `<input>` during SSG hydration and pushed mismatches into `preHydrationEdits` (which `boot.mjs` replays via `this.input(id, value)`). On real browser DOMs, untouched `<input type="checkbox">` and `<input type="radio">` have HTML default/on `.value === "on"` with empty `defaultValue === ""`, untouched `<input type="range">` initializes `.value === "50"` (midpoint), and typed inputs (`email`, `number`, `date`) sanitize whitespace/invalid defaults. Extracted `#sanitizedInputValue(el, raw)` in `packages/lakeport-cli/web-runtime/dom-renderer.mjs` and updated `#adopt()` to skip `checkbox`/`radio`/`file` for string `preHydrationEdits` and compare against `#sanitizedInputValue(el, def)` / `#sanitizedInputValue(el, n.value)` so untouched controls never emit bogus pre-hydration edits while genuine pre-hydration user text edits are still preserved and replayed.

## Real Cross-Browser E2E Verification

Browser binaries and runtime verified on Linux x86_64 (`Node.js v22.23.4`, disk-backed `TMPDIR` without `/dev/shm`):

- **Headless Chromium**: `Google Chrome for Testing 159.0.8154.6` (`--no-sandbox`, Chrome DevTools Protocol)
- **Headless Firefox**: `Mozilla Firefox 159.0` (Gecko, WebDriver BiDi)

Command:

```bash
LAKEPORT_REQUIRE_BROWSER=1 node --test packages/lakeport-cli/tests/web_nontext_input_handoff_browser.test.mjs
```

Result: **8/8 tests passed across 3/3 suites (0 failures, 0 skipped, ~14.9s)**.

### Suite 1 (Chromium 159 + CDP) and Suite 2 (Firefox 159 + WebDriver BiDi)

Each engine executed and passed all 3 E2E tests:

1. **18 native non-text input handoff cases** (`nontext_input_handoff_browser_fixture.mjs`):
   - `checkbox-native-activation-and-ack`
   - `radio-native-group-unchecking`
   - `file-native-FileList-refuses` (`DataTransfer` + `File`)
   - `number-native-value-normalization`
   - `date-native-value-normalization`
   - `range-native-value-normalization`
   - `email-native-value-normalization`
   - `textarea-native-newline-normalization`
   - `multiple-same-first-value-partial-ack`
   - `canonical-value-write-after-cleared-multiple`
   - `single-select-missing-value-and-ack`
   - `selected-option-reorder-and-removal`
   - `cross-select-move-and-optgroup`
   - `foreign-selected-option-refuses`
   - `range-min-max-step-clamping`
   - `controlled-vs-preserve-disabled-readonly`
   - `ssg-hydration-nontext-no-bogus-edits`
   - `select-multiple-toggle-and-connected-move`
2. **Real keyboard `badInput` refusal and recovery**:
   - Dispatched real `'-'` keystrokes (`Input.dispatchKeyEvent` in Chromium CDP; `input.performActions` in Firefox BiDi) into focused `<input type="number">`, verifying `el.value === ""`, `el.validity.badInput === true`, `hasUnmigratedInputState() === true`, persistence of refusal across empty commits, and clean recovery (`badInput === false`, `hasUnmigratedInputState() === false`) after real `Backspace` dispatch.
3. **Real-DOM HMR handoff gating protocol**:
   - Verified clean initial swap with default/on checkbox (`"on"`), native range midpoint (`"50"`), `readOnly` preservation, and focus restoration across DOM swap.
   - Verified unreported checkbox click, indeterminate toggle, native radio group click, partial radio acknowledgement, single `<select>` edit, multi-`<select>` partial acknowledgement, and `DataTransfer` `FileList` all refuse HMR without replacing the live DOM node or dropping user state, and swap cleanly once canonical state catches up (or `FileList` is cleared).

### Suite 3 (Chromium 159 + Wave 2 `site/dist/web` Routing & Title Sync E2E)

Verified against the built Wave 2 `site/dist/web` artifact:

1. **Pre-hydration native navigation**: With `/wasm/` and `/runtime/` blocked (HTTP 503), verified `/` renders `Lakeport | Apps your agents can prove` with `data-lp-ssg-route="/"` and no `data-lp-hydrated`, and native `<a href="/docs">` click performs a full navigation to `/docs` (`Documentation Manual | Lakeport Docs`).
2. **Post-hydration SPA routing & `document.title` sync**: After real Lean Wasm hydration (`data-lp-hydrated="/"`), verified unmodified clicks to `/why-lean` (`Why Lean? | Lakeport`) and `/docs` (`Documentation Manual | Lakeport Docs`) preserve live document identity (`window.__spaDocToken`), `Ctrl+click` and `Meta+click` on `/showcase` are not `preventDefault()`-intercepted by Lakeport's link handler and leave the current route unchanged, and `history.back()` / `history.forward()` synchronize both `location.pathname` and `document.title` with zero page errors.

## Node Unit & C-Packet Fixture Verification

1. `packages/lakeport-cli/tests/nontext_input_handoff.test.mjs`: **15/15 passed** (includes new SSG hydration non-text/sanitized adoption test and controlled `valueWrite=[1]` vs preserve `valueWrite=[0]` + `disabled`/`readOnly` test).
2. Combined web-runtime Node `--test` run (14 files: `nontext_input_handoff.test.mjs`, `elements_a11y.test.mjs`, `typed_elements.test.mjs`, `hmr_effects.test.mjs`, `hmr_sse_composition_supersession.test.mjs`, `transports_media_plugins.test.mjs`, `wasm_startup_failure.test.mjs`, `dom_reorder_composition.test.mjs`, `ssg_fixture_bootstrap.test.mjs`, `workspace_stage_reuse.test.mjs`, `canonical_runtime_client.test.mjs`, `canonical_codec_actual.test.mjs`, `production_codec_actual.test.mjs`, `multi_instance_reduced_motion.test.mjs` with prebuilt `canonical-host.cjs` and `emscripten-loader-probe.mjs`): **137 passed, 0 failed, 10 skipped** (the 10 skipped cases are compiled-Lean Wasm startup subtests gated on `LAKEPORT_REAL_WASM_DIR`).
3. `packages/lakeport-cli/tests/test_web_router_motion.mjs`: **9/9 passed, 0 failed**.
4. `packages/lakeport-web/tests/motion_virtual_test.mjs`: **7/7 suites passed**.

## Scope Bounds

- No Lean compiler (`lake build`) or Emscripten Wasm rebuilds were executed in this pass.
- `packages/lakeport-cli/tests/ssg_svg_release.test.mjs` real-Wasm assertions require a freshly built, un-prerendered `examples/workspace-board/dist/web` SPA shell; the pre-existing `examples/workspace-board/dist/web/index.html` in the main workspace is already pre-rendered.
- Pre-existing compiled-Lean browser suites (`firefox_cross_browser.test.mjs`, `hmr_sse_ime_browser.test.mjs`, `keyed_reorder_browser.test.mjs`) skip cleanly when their compiled Lean Wasm directories (`LAKEPORT_HMR_WASM_DIR`, `LAKEPORT_KEYED_REORDER_WASM_DIR`, etc.) are not supplied.
