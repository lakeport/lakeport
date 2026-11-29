namespace ViewApi

/-- Closed set of WAI-ARIA 1.2 roles mapped consistently across web DOM/ARIA
    and native accessibility APIs (VoiceOver, TalkBack, AT-SPI, UIA). -/
inductive AriaRole where
  -- Landmarks (0..7)
  | banner | complementary | contentinfo | form | main | navigation | region | search
  -- Widgets (8..40)
  | alert | alertdialog | button | checkbox | combobox | dialog | gridcell | link
  | listbox | menu | menubar | menuitem | menuitemcheckbox | menuitemradio | option
  | progressbar | radio | radiogroup | scrollbar | searchbox | separator | slider
  | spinbutton | status | «switch» | tab | tablist | tabpanel | textbox | timer
  | tooltip | tree | treegrid | treeitem
  -- Document structure (41..61)
  | article | cell | columnheader | definition | directory | document | feed | figure
  | group | heading | img | list | listitem | math | none | note | presentation
  | row | rowgroup | rowheader | table | term | toolbar
  -- Live regions (62..63)
  | log | marquee
  deriving Repr, DecidableEq, Inhabited

/-- Wire numeric code (`0 .. 66`) for `AriaRole`. -/
def AriaRole.toNat : AriaRole → Nat
  | .banner => 0 | .complementary => 1 | .contentinfo => 2 | .form => 3
  | .main => 4 | .navigation => 5 | .region => 6 | .search => 7
  | .alert => 8 | .alertdialog => 9 | .button => 10 | .checkbox => 11
  | .combobox => 12 | .dialog => 13 | .gridcell => 14 | .link => 15
  | .listbox => 16 | .menu => 17 | .menubar => 18 | .menuitem => 19
  | .menuitemcheckbox => 20 | .menuitemradio => 21 | .option => 22 | .progressbar => 23
  | .radio => 24 | .radiogroup => 25 | .scrollbar => 26 | .searchbox => 27
  | .separator => 28 | .slider => 29 | .spinbutton => 30 | .status => 31
  | .«switch» => 32 | .tab => 33 | .tablist => 34 | .tabpanel => 35
  | .textbox => 36 | .timer => 37 | .tooltip => 38 | .tree => 39
  | .treegrid => 40 | .treeitem => 41 | .article => 42 | .cell => 43
  | .columnheader => 44 | .definition => 45 | .directory => 46 | .document => 47
  | .feed => 48 | .figure => 49 | .group => 50 | .heading => 51
  | .img => 52 | .list => 53 | .listitem => 54 | .math => 55
  | .none => 56 | .note => 57 | .presentation => 58 | .row => 59
  | .rowgroup => 60 | .rowheader => 61 | .table => 62 | .term => 63
  | .toolbar => 64 | .log => 65 | .marquee => 66

/-- Decode a wire numeric code (`0 .. 66`) into an `AriaRole`. -/
def AriaRole.fromNat? : Nat → Option AriaRole
  | 0 => some .banner | 1 => some .complementary | 2 => some .contentinfo | 3 => some .form
  | 4 => some .main | 5 => some .navigation | 6 => some .region | 7 => some .search
  | 8 => some .alert | 9 => some .alertdialog | 10 => some .button | 11 => some .checkbox
  | 12 => some .combobox | 13 => some .dialog | 14 => some .gridcell | 15 => some .link
  | 16 => some .listbox | 17 => some .menu | 18 => some .menubar | 19 => some .menuitem
  | 20 => some .menuitemcheckbox | 21 => some .menuitemradio | 22 => some .option | 23 => some .progressbar
  | 24 => some .radio | 25 => some .radiogroup | 26 => some .scrollbar | 27 => some .searchbox
  | 28 => some .separator | 29 => some .slider | 30 => some .spinbutton | 31 => some .status
  | 32 => some .«switch» | 33 => some .tab | 34 => some .tablist | 35 => some .tabpanel
  | 36 => some .textbox | 37 => some .timer | 38 => some .tooltip | 39 => some .tree
  | 40 => some .treegrid | 41 => some .treeitem | 42 => some .article | 43 => some .cell
  | 44 => some .columnheader | 45 => some .definition | 46 => some .directory | 47 => some .document
  | 48 => some .feed | 49 => some .figure | 50 => some .group | 51 => some .heading
  | 52 => some .img | 53 => some .list | 54 => some .listitem | 55 => some .math
  | 56 => some .none | 57 => some .note | 58 => some .presentation | 59 => some .row
  | 60 => some .rowgroup | 61 => some .rowheader | 62 => some .table | 63 => some .term
  | 64 => some .toolbar | 65 => some .log | 66 => some .marquee
  | _ => Option.none

@[simp] theorem AriaRole.fromNat?_toNat (r : AriaRole) : AriaRole.fromNat? r.toNat = some r := by
  cases r <;> rfl

theorem AriaRole.toNat_fromNat? {n : Nat} {r : AriaRole} (h : AriaRole.fromNat? n = some r) :
    r.toNat = n := by
  unfold AriaRole.fromNat? at h
  split at h <;> cases h <;> rfl

/-- Format an `AriaRole` as its WAI-ARIA string name (e.g. `"button"`, `"dialog"`). -/
def AriaRole.toString : AriaRole → String
  | .banner => "banner" | .complementary => "complementary" | .contentinfo => "contentinfo"
  | .form => "form" | .main => "main" | .navigation => "navigation" | .region => "region"
  | .search => "search" | .alert => "alert" | .alertdialog => "alertdialog"
  | .button => "button" | .checkbox => "checkbox" | .combobox => "combobox"
  | .dialog => "dialog" | .gridcell => "gridcell" | .link => "link"
  | .listbox => "listbox" | .menu => "menu" | .menubar => "menubar"
  | .menuitem => "menuitem" | .menuitemcheckbox => "menuitemcheckbox"
  | .menuitemradio => "menuitemradio" | .option => "option" | .progressbar => "progressbar"
  | .radio => "radio" | .radiogroup => "radiogroup" | .scrollbar => "scrollbar"
  | .searchbox => "searchbox" | .separator => "separator" | .slider => "slider"
  | .spinbutton => "spinbutton" | .status => "status" | .«switch» => "switch"
  | .tab => "tab" | .tablist => "tablist" | .tabpanel => "tabpanel"
  | .textbox => "textbox" | .timer => "timer" | .tooltip => "tooltip"
  | .tree => "tree" | .treegrid => "treegrid" | .treeitem => "treeitem"
  | .article => "article" | .cell => "cell" | .columnheader => "columnheader"
  | .definition => "definition" | .directory => "directory" | .document => "document"
  | .feed => "feed" | .figure => "figure" | .group => "group" | .heading => "heading"
  | .img => "img" | .list => "list" | .listitem => "listitem" | .math => "math"
  | .none => "none" | .note => "note" | .presentation => "presentation" | .row => "row"
  | .rowgroup => "rowgroup" | .rowheader => "rowheader" | .table => "table"
  | .term => "term" | .toolbar => "toolbar" | .log => "log" | .marquee => "marquee"

/-- Parse a WAI-ARIA role string into an `AriaRole`. -/
def AriaRole.fromString? : String → Option AriaRole
  | "banner" => some .banner | "complementary" => some .complementary
  | "contentinfo" => some .contentinfo | "form" => some .form | "main" => some .main
  | "navigation" => some .navigation | "region" => some .region | "search" => some .search
  | "alert" => some .alert | "alertdialog" => some .alertdialog | "button" => some .button
  | "checkbox" => some .checkbox | "combobox" => some .combobox | "dialog" => some .dialog
  | "gridcell" => some .gridcell | "link" => some .link | "listbox" => some .listbox
  | "menu" => some .menu | "menubar" => some .menubar | "menuitem" => some .menuitem
  | "menuitemcheckbox" => some .menuitemcheckbox | "menuitemradio" => some .menuitemradio
  | "option" => some .option | "progressbar" => some .progressbar | "radio" => some .radio
  | "radiogroup" => some .radiogroup | "scrollbar" => some .scrollbar
  | "searchbox" => some .searchbox | "separator" => some .separator | "slider" => some .slider
  | "spinbutton" => some .spinbutton | "status" => some .status | "switch" => some .«switch»
  | "tab" => some .tab | "tablist" => some .tablist | "tabpanel" => some .tabpanel
  | "textbox" => some .textbox | "timer" => some .timer | "tooltip" => some .tooltip
  | "tree" => some .tree | "treegrid" => some .treegrid | "treeitem" => some .treeitem
  | "article" => some .article | "cell" => some .cell | "columnheader" => some .columnheader
  | "definition" => some .definition | "directory" => some .directory
  | "document" => some .document | "feed" => some .feed | "figure" => some .figure
  | "group" => some .group | "heading" => some .heading | "img" => some .img
  | "list" => some .list | "listitem" => some .listitem | "math" => some .math
  | "none" => some .none | "note" => some .note | "presentation" => some .presentation
  | "row" => some .row | "rowgroup" => some .rowgroup | "rowheader" => some .rowheader
  | "table" => some .table | "term" => some .term | "toolbar" => some .toolbar
  | "log" => some .log | "marquee" => some .marquee
  | _ => Option.none

@[simp] theorem AriaRole.fromString?_toString (r : AriaRole) :
    AriaRole.fromString? r.toString = some r := by
  cases r <;> rfl

/-- WAI-ARIA `aria-live` announcement politeness level. -/
inductive AriaLive where
  | off | polite | assertive
  deriving Repr, DecidableEq, Inhabited

/-- Wire numeric code (`0 = off`, `1 = polite`, `2 = assertive`) for `AriaLive`. -/
def AriaLive.toNat : AriaLive → Nat
  | .off => 0 | .polite => 1 | .assertive => 2

/-- Decode a wire numeric code into `AriaLive`. -/
def AriaLive.fromNat? : Nat → Option AriaLive
  | 0 => some .off | 1 => some .polite | 2 => some .assertive | _ => Option.none

@[simp] theorem AriaLive.fromNat?_toNat (v : AriaLive) : AriaLive.fromNat? v.toNat = some v := by
  cases v <;> rfl

/-- Format an `AriaLive` value as `"off"`, `"polite"`, or `"assertive"`. -/
def AriaLive.toString : AriaLive → String
  | .off => "off" | .polite => "polite" | .assertive => "assertive"

/-- Parse `"off"`, `"polite"`, or `"assertive"` into `AriaLive`. -/
def AriaLive.fromString? : String → Option AriaLive
  | "off" => some .off | "polite" => some .polite | "assertive" => some .assertive | _ => Option.none

@[simp] theorem AriaLive.fromString?_toString (v : AriaLive) :
    AriaLive.fromString? v.toString = some v := by
  cases v <;> rfl

/-- WAI-ARIA `aria-current` indicator for navigation and step indicators. -/
inductive AriaCurrent where
  | false | true | page | step | location | date | time
  deriving Repr, DecidableEq, Inhabited

/-- Wire numeric code (`0 .. 6`) for `AriaCurrent`. -/
def AriaCurrent.toNat : AriaCurrent → Nat
  | .false => 0 | .true => 1 | .page => 2 | .step => 3
  | .location => 4 | .date => 5 | .time => 6

/-- Decode a wire numeric code (`0 .. 6`) into `AriaCurrent`. -/
def AriaCurrent.fromNat? : Nat → Option AriaCurrent
  | 0 => some .false | 1 => some .true | 2 => some .page | 3 => some .step
  | 4 => some .location | 5 => some .date | 6 => some .time | _ => Option.none

@[simp] theorem AriaCurrent.fromNat?_toNat (v : AriaCurrent) :
    AriaCurrent.fromNat? v.toNat = some v := by
  cases v <;> rfl

/-- Format an `AriaCurrent` value as its ARIA attribute string. -/
def AriaCurrent.toString : AriaCurrent → String
  | .false => "false" | .true => "true" | .page => "page" | .step => "step"
  | .location => "location" | .date => "date" | .time => "time"

/-- Parse an `aria-current` attribute string into `AriaCurrent`. -/
def AriaCurrent.fromString? : String → Option AriaCurrent
  | "false" => some .false | "true" => some .true | "page" => some .page
  | "step" => some .step | "location" => some .location | "date" => some .date
  | "time" => some .time | _ => Option.none

@[simp] theorem AriaCurrent.fromString?_toString (v : AriaCurrent) :
    AriaCurrent.fromString? v.toString = some v := by
  cases v <;> rfl

/-- Tri-state ARIA boolean used by `aria-checked` and `aria-pressed`. -/
inductive AriaTriState where
  | false | true | mixed
  deriving Repr, DecidableEq, Inhabited

/-- Convert a `Bool` into `AriaTriState.false` or `AriaTriState.true`. -/
def AriaTriState.ofBool : Bool → AriaTriState
  | Bool.false => .false
  | Bool.true => .true

/-- Wire numeric code (`0 = false`, `1 = true`, `2 = mixed`) for `AriaTriState`. -/
def AriaTriState.toNat : AriaTriState → Nat
  | .false => 0 | .true => 1 | .mixed => 2

/-- Decode a wire numeric code (`0 .. 2`) into `AriaTriState`. -/
def AriaTriState.fromNat? : Nat → Option AriaTriState
  | 0 => some .false | 1 => some .true | 2 => some .mixed | _ => Option.none

@[simp] theorem AriaTriState.fromNat?_toNat (v : AriaTriState) :
    AriaTriState.fromNat? v.toNat = some v := by
  cases v <;> rfl

/-- Format an `AriaTriState` value as `"false"`, `"true"`, or `"mixed"`. -/
def AriaTriState.toString : AriaTriState → String
  | .false => "false" | .true => "true" | .mixed => "mixed"

/-- Parse `"false"`, `"true"`, or `"mixed"` into `AriaTriState`. -/
def AriaTriState.fromString? : String → Option AriaTriState
  | "false" => some .false | "true" => some .true | "mixed" => some .mixed | _ => Option.none

@[simp] theorem AriaTriState.fromString?_toString (v : AriaTriState) :
    AriaTriState.fromString? v.toString = some v := by
  cases v <;> rfl

/-- Declarative focus command targeting an element by its `a11y.id`. -/
inductive FocusCommand where
  | focus (targetId : String)
  | blur (targetId : String)
  deriving Repr, DecidableEq, Inhabited

/-- Construct a `FocusCommand.focus` targeting the element with `a11y.id = targetId`. -/
def focus (targetId : String) : FocusCommand := .focus targetId
/-- Construct a `FocusCommand.blur` targeting the element with `a11y.id = targetId`. -/
def blur (targetId : String) : FocusCommand := .blur targetId

/-- First-class 6-target accessibility properties encoded directly in Wire2/ABI5. -/
structure A11yProps where
  id : Option String := none
  role : Option AriaRole := none
  tabIndex : Option Int := none
  ariaLabel : Option String := none
  ariaLabelledBy : Option String := none
  ariaDescribedBy : Option String := none
  ariaExpanded : Option Bool := none
  ariaSelected : Option Bool := none
  ariaChecked : Option AriaTriState := none
  ariaPressed : Option AriaTriState := none
  ariaDisabled : Option Bool := none
  ariaHidden : Option Bool := none
  ariaLive : Option AriaLive := none
  ariaModal : Option Bool := none
  ariaControls : Option String := none
  ariaCurrent : Option AriaCurrent := none
  focusCommand : Option FocusCommand := none
  deriving Repr, DecidableEq, Inhabited

/-- True iff no accessibility fields are set on `a`. -/
def A11yProps.isEmpty (a : A11yProps) : Bool :=
  a == ({} : A11yProps)

/-- Merge two `A11yProps` records; fields explicitly set in `override` win. -/
def A11yProps.merge (base override : A11yProps) : A11yProps :=
  { id := override.id.orElse (fun _ => base.id)
    role := override.role.orElse (fun _ => base.role)
    tabIndex := override.tabIndex.orElse (fun _ => base.tabIndex)
    ariaLabel := override.ariaLabel.orElse (fun _ => base.ariaLabel)
    ariaLabelledBy := override.ariaLabelledBy.orElse (fun _ => base.ariaLabelledBy)
    ariaDescribedBy := override.ariaDescribedBy.orElse (fun _ => base.ariaDescribedBy)
    ariaExpanded := override.ariaExpanded.orElse (fun _ => base.ariaExpanded)
    ariaSelected := override.ariaSelected.orElse (fun _ => base.ariaSelected)
    ariaChecked := override.ariaChecked.orElse (fun _ => base.ariaChecked)
    ariaPressed := override.ariaPressed.orElse (fun _ => base.ariaPressed)
    ariaDisabled := override.ariaDisabled.orElse (fun _ => base.ariaDisabled)
    ariaHidden := override.ariaHidden.orElse (fun _ => base.ariaHidden)
    ariaLive := override.ariaLive.orElse (fun _ => base.ariaLive)
    ariaModal := override.ariaModal.orElse (fun _ => base.ariaModal)
    ariaControls := override.ariaControls.orElse (fun _ => base.ariaControls)
    ariaCurrent := override.ariaCurrent.orElse (fun _ => base.ariaCurrent)
    focusCommand := override.focusCommand.orElse (fun _ => base.focusCommand) }

/-! ## Pure Focus Management Primitives

These primitives are pure, deterministic, and host-independent so downstream
widget libraries (`lakeport-primitives`: Dialog, Menu, Tabs, Combobox, Popover)
can implement WCAG-compliant focus rings, focus traps, and roving `tabIndex`
purely in `.lp` without ad-hoc JS state. -/

/-- Input modality that most recently interacted with focus (`keyboard`, `pointer`, or `programmatic`). -/
inductive FocusModality where
  | keyboard | pointer | programmatic
  deriving Repr, DecidableEq, Inhabited

/-- Pure focus tracking state for `focus-visible` rings and pending declarative `FocusCommand`s. -/
structure FocusState where
  /-- Currently focused element's `a11y.id`, if any. -/
  focusedId : Option String := none
  /-- True when focus should render a keyboard focus indicator (`data-focus-visible`). -/
  focusVisible : Bool := false
  /-- Most recent interaction modality. -/
  lastModality : FocusModality := .programmatic
  /-- Pending declarative focus/blur command to attach to `A11yProps.focusCommand`. -/
  pendingCommand : Option FocusCommand := none
  deriving Repr, DecidableEq, Inhabited

/-- Input events updating `FocusState` via `FocusState.step`. -/
inductive FocusEvent where
  | onKeyDown
  | onPointerDown
  | onFocus (id : String)
  | onBlur (id : String)
  | requestFocus (id : String)
  | requestBlur (id : String)
  | commandHandled
  deriving Repr, DecidableEq

/-- Transition function for keyboard focus-visible tracking and programmatic focus commands. -/
def FocusState.step (state : FocusState) : FocusEvent → FocusState
  | .onKeyDown =>
      { state with lastModality := .keyboard, focusVisible := state.focusedId.isSome }
  | .onPointerDown =>
      { state with lastModality := .pointer, focusVisible := false }
  | .onFocus id =>
      { state with
        focusedId := some id
        focusVisible := state.lastModality == .keyboard
        pendingCommand := match state.pendingCommand with
          | some (.focus target) => if target == id then none else state.pendingCommand
          | other => other }
  | .onBlur id =>
      if state.focusedId == some id then
        { state with
          focusedId := none
          focusVisible := false
          pendingCommand := match state.pendingCommand with
            | some (.blur target) => if target == id then none else state.pendingCommand
            | other => other }
      else
        state
  | .requestFocus id =>
      { state with lastModality := .programmatic, pendingCommand := some (.focus id) }
  | .requestBlur id =>
      { state with pendingCommand := some (.blur id) }
  | .commandHandled =>
      { state with pendingCommand := none }

theorem FocusState.keyboard_focus_is_visible (state : FocusState) (id : String) :
    ((state.step .onKeyDown).step (.onFocus id)).focusVisible = true := by
  rfl

theorem FocusState.pointer_focus_not_visible (state : FocusState) (id : String) :
    ((state.step .onPointerDown).step (.onFocus id)).focusVisible = false := by
  rfl

theorem FocusState.blur_other_preserves_focus (state : FocusState) (a b : String)
    (h : state.focusedId = some a) (hne : a ≠ b) :
    (state.step (.onBlur b)).focusedId = some a := by
  have hbeq : (some a == some b) = false := by
    simp [hne]
  simp [FocusState.step, h, hbeq]

/-- Hook-style projection returned by `useFocus` for binding a focusable element. -/
structure FocusHandle where
  id : String
  isFocused : Bool
  isFocusVisible : Bool
  tabIndex : Int
  focusCmd : FocusCommand
  blurCmd : FocusCommand
  deriving Repr, DecidableEq

/-- Derive a `FocusHandle` (`isFocused`, `isFocusVisible`, `tabIndex`, `focusCmd`, `blurCmd`) for `id`. -/
def useFocus (state : FocusState) (id : String) (disabled : Bool := false) : FocusHandle :=
  let focused := !disabled && state.focusedId == some id
  { id := id
    isFocused := focused
    isFocusVisible := focused && state.focusVisible
    tabIndex := if disabled then -1 else 0
    focusCmd := .focus id
    blurCmd := .blur id }

theorem useFocus_disabled_never_focused (state : FocusState) (id : String) :
    (useFocus state id true).isFocused = false ∧ (useFocus state id true).tabIndex = -1 := by
  simp [useFocus]

/-! ### Focus Trap Helper (for modal Dialog, Popover, Drawer) -/

/-- Pure cyclic Tab/Shift-Tab focus trap state for modals, drawers, and popovers. -/
structure FocusTrap where
  /-- Whether the trap is active. -/
  active : Bool := false
  /-- Ordered list of focusable `a11y.id` targets inside the trap. -/
  itemIds : List String := []
  /-- Currently active target `a11y.id` inside the trap. -/
  currentId : Option String := none
  /-- Optional element `a11y.id` to restore focus to on `deactivate`. -/
  restoreFocusId : Option String := none
  deriving Repr, DecidableEq, Inhabited

/-- Activate a `FocusTrap` over `itemIds`, returning the trap and an initial `FocusCommand` for the first item. -/
def FocusTrap.activate (itemIds : List String) (restoreFocusId : Option String := none) :
    FocusTrap × Option FocusCommand :=
  match itemIds with
  | [] => ({ active := true, itemIds := [], currentId := none, restoreFocusId }, none)
  | first :: _ =>
      ({ active := true, itemIds, currentId := some first, restoreFocusId }, some (.focus first))

/-- Deactivate `trap` and return a `FocusCommand` restoring focus to `restoreFocusId` if configured. -/
def FocusTrap.deactivate (trap : FocusTrap) : FocusTrap × Option FocusCommand :=
  ({ trap with active := false, currentId := none }, trap.restoreFocusId.map FocusCommand.focus)

private def indexOfStringAux : List String → String → Nat → Option Nat
  | [], _, _ => none
  | x :: xs, target, idx => if x == target then some idx else indexOfStringAux xs target (idx + 1)

/-- Compute the next or previous wrapped index inside an active `FocusTrap`. -/
def FocusTrap.stepIndex (trap : FocusTrap) (backward : Bool) : Option Nat :=
  if !trap.active || trap.itemIds.isEmpty then
    none
  else
    let n := trap.itemIds.length
    match trap.currentId.bind (fun id => indexOfStringAux trap.itemIds id 0) with
    | none => some (if backward then n - 1 else 0)
    | some idx =>
        if backward then
          some (if idx == 0 then n - 1 else idx - 1)
        else
          some ((idx + 1) % n)

/-- Advance `trap` on Tab (`shift = false`) or Shift-Tab (`shift = true`), returning the next `FocusCommand`. -/
def FocusTrap.handleTab (trap : FocusTrap) (shift : Bool) : FocusTrap × Option FocusCommand :=
  match trap.stepIndex shift with
  | none => (trap, none)
  | some nextIdx =>
      match trap.itemIds[nextIdx]? with
      | none => (trap, none)
      | some nextId => ({ trap with currentId := some nextId }, some (.focus nextId))

/-- Move focus forward to the next item in `trap` (wrapping at the end). -/
def FocusTrap.next (trap : FocusTrap) : FocusTrap × Option FocusCommand := trap.handleTab false
/-- Move focus backward to the previous item in `trap` (wrapping at the start). -/
def FocusTrap.prev (trap : FocusTrap) : FocusTrap × Option FocusCommand := trap.handleTab true

theorem FocusTrap.deactivate_restores (trap : FocusTrap) (id : String)
    (h : trap.restoreFocusId = some id) :
    (trap.deactivate).2 = some (.focus id) := by
  simp [FocusTrap.deactivate, h]

theorem FocusTrap.stepIndex_lt (trap : FocusTrap) (backward : Bool) (idx : Nat)
    (h : trap.stepIndex backward = some idx) : idx < trap.itemIds.length := by
  unfold FocusTrap.stepIndex at h
  by_cases hcond : (!trap.active || trap.itemIds.isEmpty) = true
  · simp [hcond] at h
  · have hne : trap.itemIds.length > 0 := by
      cases hxs : trap.itemIds with
      | nil => simp [hxs] at hcond
      | cons _ _ => simp
    simp only [hcond, Bool.false_eq_true, ↓reduceIte] at h
    cases hm : trap.currentId.bind (fun id => indexOfStringAux trap.itemIds id 0) with
    | none =>
        rw [hm] at h
        cases h
        cases backward <;> simp <;> omega
    | some cur =>
        rw [hm] at h
        cases backward
        · simp at h
          rw [← h]
          exact Nat.mod_lt _ hne
        · simp at h
          rw [← h]
          by_cases hzero : cur = 0
          · simp [hzero]; omega
          · have hlt : cur < trap.itemIds.length := by
              cases hc : trap.currentId with
              | none => simp [hc] at hm
              | some cid =>
                  simp [hc] at hm
                  have aux : ∀ (xs : List String) (t : String) (k r : Nat),
                      indexOfStringAux xs t k = some r → r < k + xs.length := by
                    intro xs
                    induction xs with
                    | nil => intro t k r hr; cases hr
                    | cons x xs ih =>
                        intro t k r hr
                        unfold indexOfStringAux at hr
                        by_cases heq : (x == t) = true
                        · simp [heq] at hr; subst hr; simp
                        · simp [heq] at hr
                          have := ih t (k + 1) r hr
                          simp; omega
                  have := aux trap.itemIds cid 0 cur hm
                  simpa using this
            simp [hzero]; omega

/-! ### Roving `tabIndex` Helper (for Tabs, Menu, RadioGroup, Listbox, Toolbar) -/

/-- Pure roving `tabIndex` state for composite widgets (tabs, menus, listboxes, toolbars). -/
structure RovingTabIndex where
  /-- Ordered list of focusable item `a11y.id`s in the group. -/
  itemIds : List String := []
  /-- Currently active index (`tabIndex = 0`; all others receive `tabIndex = -1`). -/
  activeIndex : Nat := 0
  /-- Whether `moveNext`/`movePrev` wrap around at the ends. -/
  loop : Bool := true
  deriving Repr, DecidableEq, Inhabited

/-- Active index clamped to `0 .. itemIds.length - 1` (or `0` when empty). -/
def RovingTabIndex.clampedIndex (r : RovingTabIndex) : Nat :=
  if r.itemIds.isEmpty then 0
  else min r.activeIndex (r.itemIds.length - 1)

/-- Return `0` for the active item index and `-1` for all other indices. -/
def RovingTabIndex.tabIndexFor (r : RovingTabIndex) (index : Nat) : Int :=
  if !r.itemIds.isEmpty && index == r.clampedIndex then 0 else -1

/-- Return `0` for the active item's `a11y.id` and `-1` for all other IDs. -/
def RovingTabIndex.tabIndexForId (r : RovingTabIndex) (id : String) : Int :=
  match indexOfStringAux r.itemIds id 0 with
  | some idx => r.tabIndexFor idx
  | none => -1

/-- Active item's `a11y.id`, or `none` if `itemIds` is empty. -/
def RovingTabIndex.activeId (r : RovingTabIndex) : Option String :=
  if r.itemIds.isEmpty then none else r.itemIds[r.clampedIndex]?

/-- Build a `FocusCommand.focus` for the currently active item, if any. -/
def RovingTabIndex.activeFocusCommand (r : RovingTabIndex) : Option FocusCommand :=
  r.activeId.map FocusCommand.focus

/-- Advance to the next item (wrapping if `loop = true`) and return its `FocusCommand`. -/
def RovingTabIndex.moveNext (r : RovingTabIndex) : RovingTabIndex × Option FocusCommand :=
  if r.itemIds.isEmpty then (r, none)
  else
    let n := r.itemIds.length
    let cur := r.clampedIndex
    let next :=
      if cur + 1 < n then cur + 1
      else if r.loop then 0
      else n - 1
    let r' := { r with activeIndex := next }
    (r', r'.activeFocusCommand)

/-- Move to the previous item (wrapping if `loop = true`) and return its `FocusCommand`. -/
def RovingTabIndex.movePrev (r : RovingTabIndex) : RovingTabIndex × Option FocusCommand :=
  if r.itemIds.isEmpty then (r, none)
  else
    let n := r.itemIds.length
    let cur := r.clampedIndex
    let prev :=
      if cur > 0 then cur - 1
      else if r.loop then n - 1
      else 0
    let r' := { r with activeIndex := prev }
    (r', r'.activeFocusCommand)

/-- Move to index `0` and return its `FocusCommand`. -/
def RovingTabIndex.moveFirst (r : RovingTabIndex) : RovingTabIndex × Option FocusCommand :=
  if r.itemIds.isEmpty then (r, none)
  else
    let r' := { r with activeIndex := 0 }
    (r', r'.activeFocusCommand)

/-- Move to the last item (`itemIds.length - 1`) and return its `FocusCommand`. -/
def RovingTabIndex.moveLast (r : RovingTabIndex) : RovingTabIndex × Option FocusCommand :=
  if r.itemIds.isEmpty then (r, none)
  else
    let r' := { r with activeIndex := r.itemIds.length - 1 }
    (r', r'.activeFocusCommand)

/-- Select a specific item index (clamped to bounds) and return its `FocusCommand`. -/
def RovingTabIndex.selectIndex (r : RovingTabIndex) (idx : Nat) : RovingTabIndex × Option FocusCommand :=
  if r.itemIds.isEmpty then (r, none)
  else
    let r' := { r with activeIndex := min idx (r.itemIds.length - 1) }
    (r', r'.activeFocusCommand)

/-- Roving tabindex invariant: for any non-empty group, `clampedIndex` is in bounds,
    gets `tabIndex = 0`, and every other index gets `tabIndex = -1`. -/
theorem RovingTabIndex.single_zero (r : RovingTabIndex) (hne : r.itemIds ≠ []) :
    r.clampedIndex < r.itemIds.length ∧
    r.tabIndexFor r.clampedIndex = 0 ∧
    ∀ i, i ≠ r.clampedIndex → r.tabIndexFor i = -1 := by
  have hempty : r.itemIds.isEmpty = false := by
    cases h : r.itemIds with
    | nil => exact absurd h hne
    | cons _ _ => rfl
  have hpos : 0 < r.itemIds.length := by
    cases h : r.itemIds with
    | nil => exact absurd h hne
    | cons _ _ => simp
  refine ⟨?_, ?_, ?_⟩
  · unfold RovingTabIndex.clampedIndex
    simp [hempty]
    omega
  · simp [RovingTabIndex.tabIndexFor, hempty]
  · intro i hi
    have hbeq : (i == r.clampedIndex) = false := by simp [hi]
    simp [RovingTabIndex.tabIndexFor, hempty, hbeq]

end ViewApi
