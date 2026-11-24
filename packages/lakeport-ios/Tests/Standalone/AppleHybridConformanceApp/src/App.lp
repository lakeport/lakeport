import LakeportStyle

import_css Css from "./app.css"

namespace App
open LakeportStyle Lakeport.Signals

inductive Field where
  | name
  | passcode
  | locked
  | notes
  deriving Repr, DecidableEq, Inhabited

inductive Action where
  | submitName
  | focusName
  | increment
  | disabledClick
  | reset
  | scrollClick
  | scrollMoved
  deriving Repr, DecidableEq, Inhabited

structure AppState where
  name         : String := ""
  passcode     : String := ""
  locked       : String := "LOCKED-42"
  notes        : String := ""
  clicks       : Nat := 0
  enterCount   : Nat := 0
  focusCount   : Nat := 0
  scrollClicks : Nat := 0
  scrollEvents : Nat := 0
  disabledHits : Nat := 0
  commits      : Nat := 0
  deriving Repr, DecidableEq, Inhabited

def nameError (s : String) : Option String :=
  if s == "bad" then some "Name cannot be bad" else none

def applyEdit (s : AppState) (field : Field) (value : String) : Option (AppState × List Unit) :=
  match field with
  | .name     => some ({ s with name := value, commits := s.commits + 1 }, [])
  | .passcode => some ({ s with passcode := value, commits := s.commits + 1 }, [])
  | .locked   => some ({ s with locked := value, commits := s.commits + 1 }, [])
  | .notes    => some ({ s with notes := value, commits := s.commits + 1 }, [])

def applyEvent (s : AppState) (action : Action) (ev : ViewApi.ElementEvent) : Option (AppState × List Unit) :=
  match action, ev with
  | .increment, ⟨.click, _⟩ =>
    some ({ s with clicks := s.clicks + 1, commits := s.commits + 1 }, [])
  | .disabledClick, ⟨.click, _⟩ =>
    some ({ s with disabledHits := s.disabledHits + 1, commits := s.commits + 1 }, [])
  | .reset, ⟨.click, _⟩ =>
    some ({ locked := "LOCKED-42", commits := s.commits + 1 }, [])
  | .scrollClick, ⟨.click, _⟩ =>
    some ({ s with scrollClicks := s.scrollClicks + 1, commits := s.commits + 1 }, [])
  | .scrollMoved, ⟨.scroll, _⟩ =>
    some ({ s with scrollEvents := s.scrollEvents + 1, commits := s.commits + 1 }, [])
  | .submitName, ⟨.keyDown, key⟩ =>
    if !key.«repeat» && key.key == "Enter" then
      some ({ s with enterCount := s.enterCount + 1, commits := s.commits + 1 }, [])
    else
      none
  | .focusName, ⟨.focus, _⟩ =>
    some ({ s with focusCount := s.focusCount + 1, commits := s.commits + 1 }, [])
  | _, _ => none

def badgeProps (s : AppState) : List (String × ViewApi.NativeValue) :=
  [
    ("status", .string s!"clicks={s.clicks};enter={s.enterCount};scroll={s.scrollClicks}"),
    ("name", .string s.name),
    ("ready", .boolean true)
  ]

def statusLine (s : AppState) : String :=
  s!"N={s.name}|PL={s.passcode.length}|L={s.locked}|B={s.notes}|C={s.clicks}|E={s.enterCount}|F={s.focusCount}|SC={s.scrollClicks}|DH={s.disabledHits}"

def view (s : AppState) : StyledView Action Field :=
  <div class={Css.root}>
    <header class={Css.banner}>
      <h1 class={Css.title}>LAKEPORT HYBRID CONFORMANCE</h1>
      <p class={Css.statusBar}>{statusLine s}</p>
    </header>
    <div class={Css.bodyStack}>
      <input
        id="name-input"
        class={Css.field}
        label="Display name"
        placeholder="Enter display name"
        value={s.name}
        field={Field.name}
        error={nameError s.name}
        onKeyDown={Action.submitName}
        onFocus={Action.focusName}
      />
      <input
        id="pass-input"
        class={Css.field}
        type="password"
        label="Passcode"
        placeholder="Enter passcode"
        value={s.passcode}
        field={Field.passcode}
      />
      <input
        id="locked-input"
        class={Css.fieldLocked}
        label="Locked code"
        value={s.locked}
        field={Field.locked}
        readOnly={true}
      />
      <textarea
        id="notes-input"
        class={Css.textarea}
        label="Bio notes"
        placeholder="Write multiline bio"
        value={s.notes}
        field={Field.notes}
      />
      <div class={Css.btnRow}>
        <button id="inc-btn" class={Css.btn} onClick={Action.increment}>Increment counter</button>
        <button id="disabled-btn" class={Css.btnDisabled} disabled={true} onClick={Action.disabledClick}>Disabled action</button>
        <button id="reset-btn" class={Css.btnSecondary} onClick={Action.reset}>Reset</button>
      </div>
      <native-view class={Css.nativeSlot} view="lakeport.conformance.badge" props={badgeProps s}>
        <span class={Css.fallbackText}>FALLBACK_VISIBLE</span>
      </native-view>
      <div id="scroll-box" class={Css.scrollBox} onScroll={Action.scrollMoved}>
        <div class={Css.scrollRow}>Row 1 — Scroll header</div>
        <div class={Css.scrollRow}>Row 2 — Middle item</div>
        <div class={Css.scrollRow}>Row 3 — Middle item</div>
        <div class={Css.scrollRow}>Row 4 — Middle item</div>
        <div class={Css.scrollRow}>Row 5 — Near bottom</div>
        <button id="scroll-btn" class={Css.scrollBtn} onClick={Action.scrollClick}>Scroll bottom action</button>
      </div>
    </div>
    <footer class={Css.footer}>FOOTER_RED_SENTINEL</footer>
  </div>

def app : StyledApp AppState Unit Action Field Unit where
  initial := fun _ => {}
  view := view
  handleEvent := applyEvent
  edit := applyEdit
  message := fun s _ => (s, [])
  decodeNamed := fun _ _ => .error (.codec .badTag)
  commandImage := fun _ _ => .ok []
  appCommit := fun s => s.commits
  descriptor := "apple-hybrid-conformance/1"

/-! ## Proofs over the executed transition definitions -/

theorem applyEvent_increment_clicks (s : AppState) :
    applyEvent s .increment ⟨.click, ()⟩ =
      some ({ s with clicks := s.clicks + 1, commits := s.commits + 1 }, []) := rfl

theorem applyEvent_scrollClick_increments (s : AppState) :
    applyEvent s .scrollClick ⟨.click, ()⟩ =
      some ({ s with scrollClicks := s.scrollClicks + 1, commits := s.commits + 1 }, []) := rfl

theorem applyEvent_submitName_enter (s : AppState) (k : ViewApi.KeyData)
    (hrep : k.«repeat» = false) (hkey : k.key = "Enter") :
    applyEvent s .submitName ⟨.keyDown, k⟩ =
      some ({ s with enterCount := s.enterCount + 1, commits := s.commits + 1 }, []) := by
  simp [applyEvent, hrep, hkey]

theorem applyEvent_submitName_nonEnter (s : AppState) (k : ViewApi.KeyData)
    (hkey : k.key ≠ "Enter") :
    applyEvent s .submitName ⟨.keyDown, k⟩ = none := by
  simp [applyEvent, hkey]

theorem applyEdit_name_updates (s : AppState) (v : String) :
    applyEdit s .name v = some ({ s with name := v, commits := s.commits + 1 }, []) := rfl

theorem applyEdit_passcode_preserves_name (s : AppState) (v : String) :
    (applyEdit s .passcode v).map (fun r => r.1.name) = some s.name := rfl

theorem applyEvent_reset_restores_locked (s : AppState) :
    (applyEvent s .reset ⟨.click, ()⟩).map (fun r => r.1.locked) = some "LOCKED-42" := rfl

end App
