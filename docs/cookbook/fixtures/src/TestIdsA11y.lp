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
