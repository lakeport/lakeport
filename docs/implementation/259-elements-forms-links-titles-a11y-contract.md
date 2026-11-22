# Doc 259 — Core Element Model, Form Controls, Links/Titles (Tranches 1c/1d) & 6-Target Accessibility Contract

## 1. Scope & Authority
This document specifies the Wire2 / Schema 3 / ABI5 host contract for Lakeport's expanded core element model, form controls, Tranche 1c (`RouterProps.title`), Tranche 1d (`<a href target rel>`), semantic HTML tags, `<dialog>`, and first-class 6-target Accessibility (`A11yProps` + focus primitives).

- **Authoritative Lean schema:**
  - `packages/lakeport-core/Lakeport/Core/A11y.lean`
  - `packages/lakeport-core/Lakeport/Core/Element.lean`
  - `packages/lakeport-style/LakeportStyle/StyledView.lean`
  - `packages/lakeport-router/src/LakeportRouter/UI.lp`
  - `packages/lakeport-web/LakeportWeb/Element/Structural.lean` (see also `SCHEMA.md`)
- **Authoritative shared C decoder & projection:**
  - `packages/lakeport-host/native/element_event.h`
  - `packages/lakeport-host/native/element_value.h`
  - `packages/lakeport-host/native/element_value.c`
  - `packages/lakeport-host/native/semantic_props.c`
- **`.lp` TSX compiler:** `packages/lakeport-cli/src/LakeportCli/LpTsx.lean`
- **Web runtime & SSG:** `packages/lakeport-cli/web-runtime/{element.mjs,dom-renderer.mjs,boot.mjs,ssg-prerender.mjs}`

All native hosts (iOS, macOS, Android, Linux, Windows) consume the exact same canonical C decoder (`lp_element_props_decode` / `lp_props_require_c_strings`) and read the exact indices documented below.

---

## 2. Wire2 / Schema 3 Exact Structural Indices

### 2.1 Term Constructor Families
| Family ID | Type | Tags |
| --- | --- | --- |
| `0` | `NativeValue` | `null=0, boolean=1, integer=2, string=3, array=4, object=5` |
| `1` | Balanced `Sequence` | `empty=0, leaf=1, branch=2` |
| `2` | `ElementEvent` | `0..19` (see §2.4) |
| `3` | `ElementContent` | `0..14` (see §2.2) |
| `4` | `CompleteProps` | `0` (10-field record: `[content, label, enabled, bindings, router, flip, presentation, draggable, dropZone, a11y]`) |
| `5` | `ValueWrite` | `preserve=0, write=1` |
| `6` | `FocusCommand` | `focus=0 (string targetId), blur=1 (string targetId)` |

### 2.2 `ElementContent` (Family 3, Tags `0..14`)
| Tag | Kind | Payload Record | Notes |
| --- | --- | --- | --- |
| `0` | `container` | `nat(0..29)` | `ContainerTag`: `div(0), span(1), header(2), section(3), main(4), aside(5), footer(6), nav(7), h1(8), h2(9), h3(10), p(11), article(12), ul(13), ol(14), li(15), table(16), thead(17), tbody(18), tfoot(19), tr(20), th(21), td(22), h4(23), h5(24), h6(25), code(26), pre(27), fieldset(28), legend(29)` |
| `1` | `button` | `unit` | Native pressable button control |
| `2` | `input` | `[value, unit, error?, placeholder, mode(0..1), inputExtras?]` | `inputExtras?` is `none` when default, else `some [inputType(0..11), checked, indeterminate, min?, max?, step?, required, readOnly, autoComplete?, name?, form?]` |
| `3` | `image` | `[src, alt, fit(0..4), width?, height?, loading(0..1), decoding(0..2)]` | Unchanged |
| `4` | `svg` | `[svgKind(0..13), seq(attrId, string)]` | Unchanged |
| `5` | `nativeView` | `[viewType, seq(key, NativeValue)]` | Unchanged |
| `6` | `text` | `pair(nat(0..9), string)` | `TextTag`: `span(0), h1(1), h2(2), h3(3), p(4), h4(5), h5(6), h6(7), code(8), pre(9)` |
| `7` | `link` | `[href, target(0..3), rel?]` | `LinkTarget`: `_self(0), _blank(1), _parent(2), _top(3)` |
| `8` | `select` | `[value, name?, multiple, required, form?, error?]` | Children are `option` (9) and `optgroup` (10) |
| `9` | `option` | `[value, selected, disabled]` | Leaf/text-bearing option |
| `10` | `optgroup` | `[label, disabled]` | Groups `option` children |
| `11` | `label` | `[htmlFor?]` | Associates label with target control `id` |
| `12` | `form` | `[noValidate, valid?]` | `valid? : Option Bool`; Enter in descendant `<input>` submits |
| `13` | `dialog` | `[isOpen, modal]` | Coordinates with CSS M8f `<dialog>` / `::backdrop`; `close` event (19) on Escape/dismiss |
| `14` | `hr` | `unit` | Void thematic divider (`separator` semantics) |

`InputType` enum (`0..11`): `text(0), password(1), email(2), number(3), search(4), tel(5), url(6), date(7), checkbox(8), radio(9), range(10), file(11)`.

### 2.3 `CompleteProps` Field 4 (`RouterProps`) & Field 9 (`A11yProps`)
- **`RouterProps`** (`props[4]`): `none` or `some [url : String, canGoBack : Bool, title : Option String]`.
- **`A11yProps`** (`props[9]`): `none` when all 17 fields are `none` (canonical enforcement: `some` with all-`none` fields is rejected by Lean & C!), else `some` of the 17-field record:
  - `0`: `id : Option String`
  - `1`: `role : Option AriaRole` (`0..66`, exact order in `A11y.lean` / `element.mjs`)
  - `2`: `tabIndex : Option Int` (arbitrary signed integer, e.g., `-1`, `0`, `>0`)
  - `3`: `ariaLabel : Option String`
  - `4`: `ariaLabelledBy : Option String`
  - `5`: `ariaDescribedBy : Option String`
  - `6`: `ariaExpanded : Option Bool`
  - `7`: `ariaSelected : Option Bool`
  - `8`: `ariaChecked : Option AriaTriState` (`false=0, true=1, mixed=2`)
  - `9`: `ariaPressed : Option AriaTriState` (`false=0, true=1, mixed=2`)
  - `10`: `ariaDisabled : Option Bool`
  - `11`: `ariaHidden : Option Bool`
  - `12`: `ariaLive : Option AriaLive` (`off=0, polite=1, assertive=2`)
  - `13`: `ariaModal : Option Bool`
  - `14`: `ariaControls : Option String`
  - `15`: `ariaCurrent : Option AriaCurrent` (`false=0, true=1, page=2, step=3, location=4, date=5, time=6`)
  - `16`: `focusCommand : Option FocusCommand` (`ctor(6, 0, id)` = focus, `ctor(6, 1, id)` = blur)

### 2.4 `ElementEvent` (Family 2, Tags `0..19`)
Events `0..16` are unchanged; new events:
- `17`: `change` — payload: `string` (for checkbox/radio inputs, `"true"` / `"false"`; for `<select>` and other typed `<input>`, string value).
- `18`: `submit` — payload: `unit` (emitted by `<form>`).
- `19`: `close` — payload: `unit` (emitted by `<dialog>` on Escape/cancel or user close).

---

## 3. Tranche 1c & 1d Behavioral Contract (Web & Native Hosts)

### 3.1 Tranche 1c — `RouterProps.title`
1. **Single authoritative router owner:** A committed root may have at most one active router node. If more than one router node exists in a frame, the host MUST fail closed (`hostInvariant:router`) without overwriting the document/window title or committing competing DOM.
2. **Tri-state title semantics:**
   - `some s` (where `s` is non-empty): set `document.title = s` (web) or native window/activity title (desktop/mobile).
   - `some ""`: explicitly set empty title `""` (distinct from `none`).
   - `none`: no app override — restore the initial default title captured before the first app override (also restore when the owning router node unmounts).
3. **Commit discipline:** Title synchronization occurs ONLY after an accepted commit (including initial boot, route navigation, `popstate`/back, title-only updates, and accepted HMR swap). Refused commits and staging HMR candidates MUST NOT mutate the live title.
4. **SSG parity:** `ssg-prerender.mjs` reads `session.currentTitle()` and emits at most one properly HTML-escaped `<title>` in `<head>` (preserving the shell default `<title>` when `null`, emitting `<title></title>` when `""`).

### 3.2 Tranche 1d — Semantic `<a href target rel>`
1. **Web DOM & SSG:** Renders a real HTML `<a href="...">` with optional `target` (omitted when `_self`) and `rel`. Remains a genuine anchor in prerendered HTML even without Wasm or event handlers.
2. **Client-side interception (web):** Synchronously calls `preventDefault()` and dispatches `click` (0) ONLY when ALL hold:
   - Link is enabled (`enabled = true`),
   - Link has a bound `click` handler,
   - `target === '_self'`,
   - Primary unmodified click (`button === 0`, no `metaKey`/`ctrlKey`/`shiftKey`/`altKey`),
   - Resolved URL is same-origin with `window.location.origin`.
   Otherwise native browser behavior is preserved (new tab on Ctrl/Cmd-click, middle-click, `target="_blank"`, external URLs, unbound static links).
3. **Disabled links:** Emit `aria-disabled="true"` and `tabindex="-1"`, prevent click default, and never dispatch.
4. **Keyboard activation:** Native `<a href>` activates via browser click on `Enter`; renderer MUST NOT synthesize a duplicate `click` from `keydown`.
5. **Native hosts (iOS / macOS / Android / Linux / Windows):**
   - If the link has a bound `click` handler and is an internal route (`href` starts with `/` and `target == .self`), dispatch `ElementEvent.click` to Lean.
   - Otherwise (external `https://`/`mailto:`/`tel:` URL or `target == .blank`), open via the platform launcher (`UIApplication.open`, `NSWorkspace.open`, `Intent.ACTION_VIEW`, `xdg-open` / `gtk_show_uri`, `ShellExecuteW`).

---

## 4. 6-Target Accessibility & Focus Platform Mapping

Native host implementations (owned by the Native OS Controls track) map `A11yProps` + semantic `ElementContent` as follows. Explicit `A11yProps` fields ALWAYS take precedence over inferred defaults from `ElementContent` / `label` / `enabled`.

| Lakeport Field | Web (DOM / ARIA) | iOS (`UIAccessibility`) | macOS (`NSAccessibility`) | Android (`AccessibilityNodeInfo` / Compose) | Linux (AT-SPI / GTK4) | Windows (UIA) |
| --- | --- | --- | --- | --- | --- | --- |
| `id` | `id="..."` | `accessibilityIdentifier` | `accessibilityIdentifier` | `viewIdResourceName` / testTag | `gtk_widget_set_name` | `AutomationIdProperty` |
| `role` | `role="..."` | `accessibilityTraits` (`.button`, `.link`, `.header`, `.searchField`, `.tabBar`, etc.) | `accessibilityRole` + `accessibilitySubrole` | `className` / `roleDescription` / `isHeading` | `GtkAccessibleRole` / `ATK_ROLE_*` | `ControlTypeProperty` + `LocalizedControlType` |
| `tabIndex` | `tabindex` (`-1`, `0`, `>0`) | `isAccessibilityElement` / focusability | `acceptsFirstResponder` | `focusable` (`>= 0`) | `gtk_widget_set_focusable` | `IsKeyboardFocusableProperty` |
| `ariaLabel` | `aria-label` | `accessibilityLabel` | `accessibilityLabel` | `contentDescription` | `GTK_ACCESSIBLE_PROPERTY_LABEL` | `NameProperty` |
| `ariaLabelledBy` | `aria-labelledby` | resolve target text → `accessibilityLabel` | `accessibilityTitleUIElement` | `labeledBy` | `GTK_ACCESSIBLE_RELATION_LABELLED_BY` | `LabeledByProperty` |
| `ariaDescribedBy` | `aria-describedby` | resolve target text → `accessibilityHint` | `accessibilityHelp` | `hintText` / `tooltipText` | `GTK_ACCESSIBLE_RELATION_DESCRIBED_BY` | `DescribedByProperty` |
| `ariaExpanded` | `aria-expanded` | `accessibilityValue` / custom action hint | `accessibilityExpanded` | `ACTION_EXPAND` / `ACTION_COLLAPSE` | `GTK_ACCESSIBLE_STATE_EXPANDED` | `ExpandCollapsePattern` |
| `ariaSelected` | `aria-selected` | `.selected` trait | `accessibilitySelected` | `isSelected` | `GTK_ACCESSIBLE_STATE_SELECTED` | `SelectionItemPattern.IsSelected` |
| `ariaChecked` | `aria-checked` (`true`/`false`/`mixed`) | `accessibilityValue` (`"1"`/`"0"`/`"2"`) | `accessibilityValue` (`NSControl.StateValue`) | `isCheckable` + `isChecked` / `ToggleableState` | `GTK_ACCESSIBLE_STATE_CHECKED` | `TogglePattern.ToggleState` |
| `ariaPressed` | `aria-pressed` (`true`/`false`/`mixed`) | `.selected` + button trait | `accessibilityValue` | `isCheckable` + `isChecked` | `GTK_ACCESSIBLE_STATE_PRESSED` | `TogglePattern.ToggleState` |
| `ariaDisabled` | `aria-disabled` | `.notEnabled` trait | `accessibilityEnabled = !v` | `isEnabled = !v` | `GTK_ACCESSIBLE_STATE_DISABLED` | `IsEnabledProperty = !v` |
| `ariaHidden` | `aria-hidden` | `accessibilityElementsHidden` | `accessibilityElement = false` | `IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS` | `GTK_ACCESSIBLE_STATE_HIDDEN` | `IsControlElementProperty = false` |
| `ariaLive` | `aria-live` (`off`/`polite`/`assertive`) | `UIAccessibility.post(.announcement, ...)` | `NSAccessibility.post(..., .announcementRequested)` | `accessibilityLiveRegion` (`NONE`/`POLITE`/`ASSERTIVE`) | `GTK_ACCESSIBLE_PROPERTY_LIVE` / `AT-SPI` live | `LiveSettingProperty` + `LiveRegionChanged` |
| `ariaModal` | `aria-modal` | `accessibilityViewIsModal` | `accessibilityModal` | `paneTitle` + modal focus traversal | `gtk_window_set_modal` / `ATK_STATE_MODAL` | `WindowPattern.IsModalProperty` |
| `ariaControls` | `aria-controls` | custom association | `accessibilityLinkedUIElements` | traversal relation | `GTK_ACCESSIBLE_RELATION_CONTROLS` | `ControllerForProperty` |
| `ariaCurrent` | `aria-current` | `.selected` + localized current hint | `accessibilitySelected` | `stateDescription` | `GTK_ACCESSIBLE_STATE_CURRENT` | `AriaProperties` (`current=...`) |
| `focusCommand` | post-commit `el.focus()` / `el.blur()` by `id` | `becomeFirstResponder()` + `.screenChanged`/`.layoutChanged` | `makeFirstResponder(_:)` | `requestFocus()` / `clearFocus()` | `gtk_widget_grab_focus` | `SetFocus()` |

### 4.1 Focus Management Primitives (`Lakeport.Core.A11y`)
`A11y.lean` provides pure, formally verified focus state machines reusable by `lakeport-primitives` across all 6 targets:
- **`FocusState` / `FocusHandle` / `useFocus`**: tracks `focusedId`, `modality` (`.keyboard` vs `.pointer` vs `.programmatic`), and `focusVisible` (proved `focusVisible_keyboard_only`: true iff focused AND `modality = .keyboard`), emitting `FocusCommand.focus` / `FocusCommand.blur`.
- **`FocusTrap`**: wraps cyclic Tab / Shift+Tab navigation within a modal's `focusableIds`, remembering `returnFocusId` for restoration on dismiss (`activate_deactivates_restores`, `tab_in_bounds`, `shiftTab_in_bounds`).
- **`RovingTabIndex`**: maintains a single `tabIndex = 0` active item and `tabIndex = -1` for all other items in a composite widget (`tablist`, `menu`, `radiogroup`, `toolbar`, `listbox`), supporting `next`, `prev`, `first`, `last` with optional wrapping (`tabIndex_zero_iff_active`, `exactly_one_zero_tabIndex`).

---

## 5. C Layout/Style Compatibility Guard (`semantic_props.c`)
`semantic_props.c` exposes `LpSemanticProps` / `lp_props_require_c_strings` for all hosts. For legacy CSS style-tag consumers (`style->tag_kind`) that still map only the original 12 container tags (`0..11`) and 5 text tags (`0..4`), `semantic_props.c` safely guards the `tag_kind` assignment so extended tags (`ContainerTag 12..29`, `TextTag 5..9`, and content kinds `7..14`) decode cleanly without out-of-range array access while exposing full semantic properties via `LpElementValue`.
