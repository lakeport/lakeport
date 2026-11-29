# Test IDs and accessibility attributes (`test-ids-a11y`)

Attach stable test hooks with `data-testid="..."` and typed WAI-ARIA 1.2 attributes (`id`, `role`, `tabIndex`, `aria-*`) in `.lp` views. All `ViewApi.A11yProps` fields compile into the Wire2/ABI5 frame for Web DOM/ARIA and native accessibility trees.

## API

- `.lp` data attributes: any `data-*` attribute (including `data-testid="..."` or `data-testid={expr}`) lowers into `Attrs.dataAttrs` (`ViewApi.Presentation.dataAttrs`) and renders as `data-testid` in DOM/native attributes.
- `.lp` accessibility attributes (kebab-case or camelCase, lowered into `ViewApi.A11yProps`):
  - `id`, `role`, `tabIndex`, `focusCommand`
  - `aria-label` / `ariaLabel`, `aria-labelledby` / `ariaLabelledBy`, `aria-describedby` / `ariaDescribedBy`, `aria-controls` / `ariaControls`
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

- `role="switch"` lowers to `ViewApi.AriaRole.«switch»`; invalid role string literals fail at `.lp` compile time (`tsx-attr`).
- `<input>` and `<textarea>` must provide `label="..."`, `aria-label="..."`, `aria-labelledby="..."`, or `id="..."`, or `.lp` compilation fails with `tsx-attr`.
- On web (`packages/lakeport-cli/web-runtime/dom-renderer.mjs`), explicit `a11y.role` and `a11y.tabIndex` override inferred defaults; non-native elements with `onClick` infer `role="button"` and `tabindex="0"` when no explicit role/tabIndex is set.
- `data-*` attributes accept `String`, `Nat`, `Bool` (present as `"true"` iff `true`), or `Option String` via `LakeportStyle.ToAttr`.

## See also

- `lakeport docs keyboard-focus` (`focusCommand`, `RovingTabIndex`, `FocusScope`)
- `lakeport docs elements`
