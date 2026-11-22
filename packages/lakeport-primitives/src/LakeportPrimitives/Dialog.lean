import LakeportPrimitives.Core

/-!
# `LakeportPrimitives.Dialog` — Accessible `Dialog` & `AlertDialog` Primitives

Headless modal and non-modal dialog primitives implementing the WAI-ARIA Dialog (Modal) and
AlertDialog patterns over core semantic `LakeportStyle.dialog` (`ElementContent.dialog`):
- Controlled or uncontrolled open state (`Controllable Bool`)
- Mount/unmount animation lifecycle (`PresenceState`)
- Focus trap + `ViewApi.FocusCommand` emission + focus restoration (`FocusScopeState`)
- Top-most Escape & outside-pointer dismissal (`DismissableLayer` + `PortalStack`)
- Native `.close` event binding alongside `.keyDown`
- `AlertDialog` disables outside-pointer dismiss by default so destructive confirmations
  require an explicit action or cancel.
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

/-! ## Dialog -/

structure DialogState where
  openState : Controllable Bool := .mkUncontrolled false
  presence : PresenceState := .unmounted
  focus : FocusScopeState := {}
  modal : Bool := true
  dismiss : DismissableConfig := {}
  layerId : String := "dialog"
  deriving Repr, DecidableEq

def DialogState.isOpen (s : DialogState) : Bool := s.openState.current
def DialogState.isMounted (s : DialogState) : Bool := s.presence.isMounted

namespace Dialog

def init (defaultOpen : Bool := false) (modal : Bool := true) (layerId : String := "dialog")
    (dismiss : DismissableConfig := {}) : DialogState :=
  { openState := .mkUncontrolled defaultOpen
    presence := Presence.ofBool defaultOpen
    focus := if defaultOpen then FocusScope.mount modal true [] else {}
    modal, dismiss, layerId }

def isOpen (s : DialogState) : Bool :=
  s.openState.current

def isMounted (s : DialogState) : Bool :=
  s.presence.isMounted

def setOpen (s : DialogState) (next : Bool) (focusableIds : List String := [])
    (previousActiveId : Option String := none) (animated : Bool := false) :
    DialogState × Option Bool :=
  let (os, emitted) := s.openState.update next
  let nowOpen := os.current
  let pres := Presence.transition animated s.presence (if nowOpen then .openRequested else .closeRequested)
  let foc :=
    if nowOpen then FocusScope.mount s.modal true focusableIds previousActiveId
    else (FocusScope.unmount s.focus).1
  ({ s with openState := os, presence := pres, focus := foc }, emitted)

def onAnimationEnd (s : DialogState) : DialogState :=
  { s with presence := Presence.transition true s.presence .animationEnd }

def handleKey (s : DialogState) (stack : PortalStack) (key : KeyData) :
    DialogState × Option DismissReason :=
  if !isOpen s then (s, none)
  else
    match DismissableLayer.handleKey s.dismiss stack s.layerId key with
    | some reason =>
      let (closed, _) := setOpen s false
      (closed, some reason)
    | none =>
      let (nextFocus, _) := FocusScope.handleKey s.focus key
      ({ s with focus := nextFocus }, none)

def handleOutsidePointer (s : DialogState) (stack : PortalStack) :
    DialogState × Option DismissReason :=
  if !isOpen s then (s, none)
  else
    match DismissableLayer.handlePointerDownOutside s.dismiss stack s.layerId with
    | some reason =>
      let (closed, _) := setOpen s false
      (closed, some reason)
    | none => (s, none)

def trigger {E F : Type} (isOpen : Bool) (controlsId : String) (onPress : E)
    (attrs : Attrs := {}) (label : String := "") (enabled : Bool := true)
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { hasPopup := some "dialog"
      expanded := some isOpen
      controls := some controlsId
      dataState := some (if isOpen then "open" else "closed")
      label := if label.isEmpty then none else some label }
    [⟨.click, onPress⟩] enabled slots

def overlay {E F : Type} (isOpen : Bool) (onPointerDownOutside : Option E := none)
    (attrs : Attrs := {}) (slots : List (List (Child E F)) := []) : StyledView E F :=
  containerEl .div attrs
    { dataState := some (if isOpen then "open" else "closed")
      hidden := some (!isOpen) }
    (optBinding .click onPointerDownOutside) true slots

/-- Semantic `<dialog>` content emitting `ElementContent.dialog`, first-class `a11y.role := .dialog`,
    `a11y.ariaModal`, `a11y.ariaLabelledBy`, `a11y.ariaDescribedBy`, optional `a11y.focusCommand`,
    and `.keyDown` + `.close` event bindings. -/
def content {E F : Type} (isOpen : Bool) (id : String)
    (labelledBy : Option String := none) (describedBy : Option String := none)
    (modal : Bool := true) (onKeyDown : Option E := none)
    (attrs : Attrs := {}) (slots : List (List (Child E F)))
    (onClose : Option E := none) (focusCommand : Option FocusCommand := none) : StyledView E F :=
  dialogEl isOpen modal attrs
    { id := some id
      role := some .dialog
      modal := some modal
      labelledBy := labelledBy
      describedBy := describedBy
      focusCommand := focusCommand
      dataState := some (if isOpen then "open" else "closed") }
    (optBinding .keyDown onKeyDown ++ optBinding .close onClose) slots

def title {E F : Type} (id : String) (text : String) (attrs : Attrs := {}) : StyledView E F :=
  containerEl .h2 attrs { id := some id } [] true [textChild text]

def description {E F : Type} (id : String) (text : String) (attrs : Attrs := {}) : StyledView E F :=
  containerEl .p attrs { id := some id } [] true [textChild text]

def closeButton {E F : Type} (onClose : E) (attrs : Attrs := {}) (label : String := "Close")
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs { label := some label } [⟨.click, onClose⟩] true slots

end Dialog

/-! ## AlertDialog -/

namespace AlertDialog

/-- AlertDialog uses `dismissOnPointerDownOutside := false` to enforce explicit confirmation. -/
def init (defaultOpen : Bool := false) (layerId : String := "alert-dialog") : DialogState :=
  Dialog.init defaultOpen true layerId
    { dismissOnEscape := true
      dismissOnPointerDownOutside := false
      dismissOnFocusOutside := false
      disableOutsidePointerEvents := true }

/-- Semantic `<dialog>` content with `role := .alertdialog`, `ariaModal := some true`,
    and `.keyDown` + `.close` bindings. -/
def content {E F : Type} (isOpen : Bool) (id : String)
    (labelledBy : Option String := none) (describedBy : Option String := none)
    (onKeyDown : Option E := none) (attrs : Attrs := {})
    (slots : List (List (Child E F)))
    (onClose : Option E := none) (focusCommand : Option FocusCommand := none) : StyledView E F :=
  dialogEl isOpen true attrs
    { id := some id
      role := some .alertdialog
      modal := some true
      labelledBy := labelledBy
      describedBy := describedBy
      focusCommand := focusCommand
      dataState := some (if isOpen then "open" else "closed") }
    (optBinding .keyDown onKeyDown ++ optBinding .close onClose) slots

def action {E F : Type} (onAction : E) (attrs : Attrs := {}) (enabled : Bool := true)
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs {} [⟨.click, onAction⟩] enabled slots

def cancel {E F : Type} (onCancel : E) (attrs : Attrs := {}) (enabled : Bool := true)
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs {} [⟨.click, onCancel⟩] enabled slots

end AlertDialog

end LakeportPrimitives
