import LakeportPrimitives.Dialog

/-!
# `LakeportPrimitives.Sheet` — Accessible `Sheet` / `Drawer` Primitive

Directional slide-over modal sheet / drawer built on top of core semantic `LakeportStyle.dialog`:
- Supports `top | right | bottom | left` sides (`data-side`)
- Optional swipe/drag offset tracking (`dragOffsetPx`) with threshold snap-to-close
- Inherits `FocusScope`, `DismissableLayer` (Escape + backdrop click), `.close` event binding, and `Presence`
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

structure SheetState where
  dialog : DialogState := Dialog.init false true "sheet"
  side : Side := .right
  dragOffsetPx : Int := 0
  dismissThresholdPx : Int := 100
  deriving Repr, DecidableEq

def SheetState.isOpen (s : SheetState) : Bool := s.dialog.isOpen

namespace Sheet

def init (defaultOpen : Bool := false) (side : Side := .right) (layerId : String := "sheet") :
    SheetState :=
  { dialog := Dialog.init defaultOpen true layerId, side }

def isOpen (s : SheetState) : Bool := s.dialog.isOpen

def setOpen (s : SheetState) (next : Bool) (focusableIds : List String := []) :
    SheetState × Option Bool :=
  let (dNext, emitted) := Dialog.setOpen s.dialog next focusableIds
  ({ s with dialog := dNext, dragOffsetPx := 0 }, emitted)

def handleKey (s : SheetState) (stack : PortalStack) (key : KeyData) :
    SheetState × Option DismissReason :=
  let (dNext, reason) := Dialog.handleKey s.dialog stack key
  ({ s with dialog := dNext, dragOffsetPx := 0 }, reason)

def dragMove (s : SheetState) (offsetPx : Int) : SheetState :=
  if !isOpen s then s else { s with dragOffsetPx := max 0 offsetPx }

def dragEnd (s : SheetState) : SheetState :=
  if !isOpen s then s
  else if s.dragOffsetPx >= s.dismissThresholdPx then
    (setOpen s false).1
  else
    { s with dragOffsetPx := 0 }

/-- Semantic `<dialog>` sheet surface with directional `data-side`, `role := .dialog`,
    `ariaModal := some true`, optional `focusCommand`, and `.keyDown` + `.close` bindings. -/
def content {E F : Type} (isOpen : Bool) (id : String) (side : Side := .right)
    (labelledBy : Option String := none) (describedBy : Option String := none)
    (onKeyDown : Option E := none) (attrs : Attrs := {})
    (slots : List (List (Child E F)))
    (onClose : Option E := none) (focusCommand : Option FocusCommand := none) : StyledView E F :=
  dialogEl isOpen true attrs
    { id := some id
      role := some .dialog
      modal := some true
      labelledBy := labelledBy
      describedBy := describedBy
      focusCommand := focusCommand
      dataState := some (if isOpen then "open" else "closed")
      dataSide := some side.toString }
    (optBinding .keyDown onKeyDown ++ optBinding .close onClose) slots

end Sheet

/-- `Drawer` alias for bottom/side draggable sheet ergonomics. -/
abbrev DrawerState := SheetState

end LakeportPrimitives
