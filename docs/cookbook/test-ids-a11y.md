# Test IDs and accessibility attributes (`test-ids-a11y`)

Attach stable automation test hooks with `data-testid="..."` and typed WAI-ARIA 1.2 attributes (`id`, `role`, `tabIndex`, `aria-*`) in `.lp` views. All `ViewApi.A11yProps` fields and `Presentation.dataAttrs` compile into the Wire2/ABI5 frame for Web DOM/ARIA and native accessibility trees.

> **Never put test IDs in `aria-label`.** `aria-label` is the **spoken accessible name** read aloud by screen readers (VoiceOver, TalkBack, Narrator, Orca) and replaces visible text when set. Always put automation identifiers in `data-testid="..."` so screen readers continue to announce the visible text or human-readable `aria-label`.

## Platform mapping for `data-testid`

`data-testid="x"` lowers into `Attrs.dataAttrs` (`ViewApi.Presentation.dataAttrs`) as `("testid", "x")` and maps to each platform's automation identifier **without** changing the accessible name, description, or role:

| Platform | Mapped identifier | Status | Notes |
|---|---|---|---|
| Web | DOM `data-testid="x"` | Supported | Never copied into `aria-label`. |
| iOS (UIKit) | `accessibilityIdentifier` | Supported | Set on `UIAccessibilityElement`, `UIButton`, `UITextField`, `UITextView`, and `<native-view>`. Non-semantic containers with `data-testid` are exposed for automation without inventing a spoken `accessibilityLabel`. |
| macOS (AppKit) | `setAccessibilityIdentifier` (`NSAccessibilityIdentifier`) | Supported | Set on `NSAccessibilityElement`, `NSButton`, `NSTextField`, `NSTextView`, and `<native-view>` without altering `accessibilityLabel`. |
| Android | `AccessibilityNodeInfo.setViewIdResourceName("<package>:id/x")` (`resource-id` in `uiautomator` / `agent-device`) + keyed `View.setTag(TAG_TEST_ID, "x")` | Supported | Already-qualified values containing `:id/` are preserved verbatim. Views with `data-testid` (and not `aria-hidden="true"`) are marked `IMPORTANT_FOR_ACCESSIBILITY_YES` without touching `contentDescription`. |
| Windows (UIA) | `UIA_AutomationIdPropertyId` | Supported | `data-testid` takes precedence over `a11y.id` / HTML `id` for `AutomationId`; nodes with `data-testid` (and not hidden) are included in the UIA tree without altering `Name`, `HelpText`, or `ControlType`. |
| Linux (GTK 4.14 / AT-SPI2) | AT-SPI `AccessibleId` | **UNSUPPORTED on GTK 4.14** | GTK 4.14 has no public API to set AT-SPI `AccessibleId` (its `gtkatspicontext.c` hardcodes `AccessibleId` to `""`) or custom `GetAttributes` entries. Lakeport includes `data-testid` nodes in the GTK4 accessibility tree and sets `GtkBuildable` ID (`LpA11yProxyBox`) and `gtk_widget_set_name` without touching `Name`, `Description`, or `Role`, preparing automatic `AccessibleId` support on GTK ≥ 4.22. |

## API

- Exact test-ID attribute: `data-testid="..."` or `data-testid={expr}`.
- `.lp` data attributes: any `data-*` attribute lowers into `Attrs.dataAttrs` (`ViewApi.Presentation.dataAttrs`) with the `"data-"` prefix stripped (`data-testid="x"` → `("testid", "x")`).
- `.lp` accessibility attributes (kebab-case or camelCase, lowered into `ViewApi.A11yProps`):
  - `id`, `role`, `tabIndex`, `focusCommand`
  - `aria-label` / `ariaLabel` (spoken accessible name — **never** use for test IDs), `aria-labelledby` / `ariaLabelledBy`, `aria-describedby` / `ariaDescribedBy`, `aria-controls` / `ariaControls`
  - `aria-expanded` / `ariaExpanded`, `aria-selected` / `ariaSelected`, `aria-disabled` / `ariaDisabled`, `aria-hidden` / `ariaHidden`, `aria-modal` / `ariaModal`
  - `aria-checked` / `ariaChecked`, `aria-pressed` / `ariaPressed` (`Bool` or `ViewApi.AriaTriState`: `.false`, `.true`, `.mixed`)
  - `aria-live` / `ariaLive` (`ViewApi.AriaLive`: `.off`, `.polite`, `.assertive`)
  - `aria-current` / `ariaCurrent` (`Bool` or `ViewApi.AriaCurrent`: `.false`, `.true`, `.page`, `.step`, `.location`, `.date`, `.time`)
- Core types: `ViewApi.A11yProps`, `ViewApi.AriaRole` (67 WAI-ARIA 1.2 roles), `ViewApi.AriaLive`, `ViewApi.AriaCurrent`, `ViewApi.AriaTriState`

## Minimal example

Checked by: `docs/cookbook/fixtures/src/TestIdsA11y.lp`

```lean
import LakeportStyle.App
/-! Cookbook fixture for `docs/cookbook/test-ids-a11y.md`. -/
namespace Cookbook.TestIdsA11y
open LakeportStyle ViewApi

inductive Event where
  | togglePanel
  | toggleCheck
  | selectTab (idx : Nat)
  deriving DecidableEq

inductive Field where
  | email
  deriving DecidableEq

structure State where
  panelOpen : Bool := false
  checked : Bool := false
  activeTab : Nat := 0
  email : String := ""
  statusText : String := "Ready"
  deriving DecidableEq, Repr, Inhabited

def accessibleView (s : State) : StyledView Event Field :=
  <main class="cb-page" data-testid="settings-page">
    <h1 data-testid="settings-heading">Settings</h1>
    <div role="tablist" aria-label="Settings sections" data-testid="settings-tabs">
      <button
        id="tab-general"
        role="tab"
        data-testid="tab-general"
        aria-selected={s.activeTab == 0}
        aria-controls="panel-general"
        tabIndex={if s.activeTab == 0 then 0 else -1}
        onClick={.selectTab 0}
      >General</button>
      <button
        id="tab-alerts"
        role="tab"
        data-testid="tab-alerts"
        aria-selected={s.activeTab == 1}
        aria-controls="panel-alerts"
        tabIndex={if s.activeTab == 1 then 0 else -1}
        onClick={.selectTab 1}
      >Alerts</button>
    </div>

    <section id="panel-general" role="tabpanel" aria-labelledby="tab-general" class="cb-card">
      <input
        id="email-field"
        class="cb-input"
        data-testid="email-input"
        label="Notification email"
        aria-describedby="email-help"
        value={s.email}
        field={.email}
      />
      <p id="email-help">Used only for status alerts.</p>

      <button
        class="cb-btn"
        data-testid="expand-btn"
        aria-expanded={s.panelOpen}
        aria-controls="details-region"
        onClick={.togglePanel}
      >Details</button>

      <button
        class="cb-btn"
        role="checkbox"
        data-testid="opt-in-check"
        aria-checked={s.checked}
        onClick={.toggleCheck}
      >Enable digest</button>
    </section>

    <div role="status" aria-live="polite" data-testid="status-banner">
      {s.statusText}
    </div>
  </main>

end Cookbook.TestIdsA11y
```

## Units, limits, and edge cases

- **Never put test IDs in `aria-label`:** on `<h1 data-testid="settings-heading">Settings</h1>`, screen readers announce `"Settings"` while automation queries `"settings-heading"`. Putting `"settings-heading"` in `aria-label` would overwrite the spoken name.
- `aria-hidden="true"`, `role="none"`, and `role="presentation"` continue to exclude elements from native accessibility trees even when `data-testid` is set.
- `role="switch"` lowers to `ViewApi.AriaRole.«switch»`; invalid role string literals fail at `.lp` compile time (`tsx-attr`).
- `<input>` and `<textarea>` must provide `label="..."`, `aria-label="..."`, `aria-labelledby="..."`, or `id="..."`, or `.lp` compilation fails with `tsx-attr`.
- On web (`packages/lakeport-cli/web-runtime/dom-renderer.mjs`), explicit `a11y.role` and `a11y.tabIndex` override inferred defaults; non-native elements with `onClick` infer `role="button"` and `tabindex="0"` when no explicit role/tabIndex is set.
- `data-*` attributes accept `String`, `Nat`, `Bool` (present as `"true"` iff `true`), or `Option String` via `LakeportStyle.ToAttr`.

## See also

- `lakeport docs keyboard-focus` (`focusCommand`, `RovingTabIndex`, `FocusScope`)
- `lakeport docs elements`
