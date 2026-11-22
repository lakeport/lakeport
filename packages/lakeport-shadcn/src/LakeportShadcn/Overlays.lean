import LakeportShadcn.Cn
import LakeportShadcn.Button
import LakeportPrimitives.Dialog
import LakeportPrimitives.Sheet
import LakeportPrimitives.Overlay
import LakeportPrimitives.Menu
import LakeportPrimitives.Select

/-!
# `LakeportShadcn.Overlays` — `Dialog`, `AlertDialog`, `Sheet`, `Popover`, `HoverCard`, `Tooltip`, `DropdownMenu`, `Select`, `NativeSelect`

Faithful shadcn/ui v4 overlay, modal, menu, and floating components built on `LakeportPrimitives`:
- `DialogModal`, `AlertDialogModal`, `SheetModal`: semantic core `<dialog>` surfaces rendered in
  top-level portal layers (`data-lp-portal-layer`, `--lp-z-index`, `ariaModal`, `.close` + `.keyDown`)
- `Tooltip` & `HoverCard`: real `ElementEventKind.pointerEnter` / `ElementEventKind.pointerLeave`
  bindings alongside keyboard `focus`/`blur`/`keyDown` and `Popper` placement
- `Select` (accessible custom listbox) & `NativeSelect` (semantic `<select>`/`<option>`/`<optgroup>`)
-/

namespace LakeportShadcn

open LakeportStyle ViewApi LakeportPrimitives

/-! ## Dialog -/

def DialogHeader {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .div (withCn ["flex flex-col gap-2 text-left", className] attrs) {} [] true children

def DialogFooter {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .div
    (withCn ["flex flex-col-reverse gap-2 sm:flex-row sm:justify-end", className] attrs)
    {} [] true children

def DialogTitle {E F : Type} (id : String) (text : String) (className : String := "")
    (attrs : Attrs := {}) : StyledView E F :=
  LakeportPrimitives.Dialog.title id text
    (withCn ["text-lg leading-none font-semibold text-foreground", className] attrs)

def DialogDescription {E F : Type} (id : String) (text : String) (className : String := "")
    (attrs : Attrs := {}) : StyledView E F :=
  LakeportPrimitives.Dialog.description id text
    (withCn ["text-muted-foreground text-sm", className] attrs)

/-- Full modal Dialog portal overlay + centered semantic `<dialog>` surface. Returns `none` when closed. -/
def DialogModal {E F : Type} (isOpen : Bool) (id : String) (onClose : E)
    (onKeyDown : Option E := none) (labelledBy : Option String := none)
    (describedBy : Option String := none) (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F)))
    (focusCommand : Option FocusCommand := none)
    (portalStack : PortalStack := PortalStack.empty.push { id := id, kind := .dialog, modal := true }) :
    Option (StyledView E F) :=
  if !isOpen then none
  else
    let z := portalStack.zIndex id
    let backdropView : StyledView E F :=
      LakeportPrimitives.Dialog.overlay true (some onClose)
        (withCn ["fixed inset-0 z-50 bg-black/50 backdrop-blur-xs"] {})
    let closeBtn : StyledView E F :=
      LakeportPrimitives.Dialog.closeButton onClose
        (withCn ["absolute top-4 right-4 inline-flex size-7 items-center justify-center rounded-sm text-muted-foreground hover:text-foreground hover:bg-accent transition-colors cursor-pointer text-sm"] {})
        "Close" [textChild "✕"]
    let surfaceView : StyledView E F :=
      LakeportPrimitives.Dialog.content true id labelledBy describedBy true onKeyDown
        (withCn ["relative z-50 grid w-full max-w-lg gap-4 rounded-xl border border-border bg-background p-6 shadow-lg text-foreground", className] attrs)
        ([child closeBtn] ++ children)
        (some onClose) focusCommand
    let wrapper : StyledView E F :=
      containerEl .div
        { (withCn ["lp-portal-layer fixed inset-0 z-50 flex items-center justify-center p-4"] {}) with
          styleVars := [("--lp-z-index", toString z)]
          dataAttrs := [("lp-portal-layer", id), ("portal-kind", "dialog"), ("portal-z", toString z)] }
        {} [] true [child backdropView, child surfaceView]
    some wrapper

/-! ## AlertDialog -/

def AlertDialogModal {E F : Type} (isOpen : Bool) (id : String)
    (onKeyDown : Option E := none) (labelledBy : Option String := none)
    (describedBy : Option String := none) (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F)))
    (onClose : Option E := none) (focusCommand : Option FocusCommand := none)
    (portalStack : PortalStack := PortalStack.empty.push { id := id, kind := .alertDialog, modal := true }) :
    Option (StyledView E F) :=
  if !isOpen then none
  else
    let z := portalStack.zIndex id
    let backdropView : StyledView E F :=
      LakeportPrimitives.Dialog.overlay true none
        (withCn ["fixed inset-0 z-50 bg-black/50 backdrop-blur-xs"] {})
    let surfaceView : StyledView E F :=
      LakeportPrimitives.AlertDialog.content true id labelledBy describedBy onKeyDown
        (withCn ["relative z-50 grid w-full max-w-lg gap-4 rounded-xl border border-border bg-background p-6 shadow-lg text-foreground", className] attrs)
        children onClose focusCommand
    some (containerEl .div
      { (withCn ["lp-portal-layer fixed inset-0 z-50 flex items-center justify-center p-4"] {}) with
        styleVars := [("--lp-z-index", toString z)]
        dataAttrs := [("lp-portal-layer", id), ("portal-kind", "alertdialog"), ("portal-z", toString z)] }
      {} [] true [child backdropView, child surfaceView])

def AlertDialogAction {E F : Type} (label : String) (onAction : E)
    (destructive : Bool := false) (className : String := "") : StyledView E F :=
  ButtonText label onAction (if destructive then .destructive else .default) .default false className

def AlertDialogCancel {E F : Type} (label : String := "Cancel") (onCancel : E)
    (className : String := "") : StyledView E F :=
  ButtonText label onCancel .outline .default false className

/-! ## Sheet -/

def SheetModal {E F : Type} (isOpen : Bool) (id : String) (side : Side := .right)
    (onClose : E) (onKeyDown : Option E := none)
    (labelledBy : Option String := none) (describedBy : Option String := none)
    (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F)))
    (focusCommand : Option FocusCommand := none)
    (portalStack : PortalStack := PortalStack.empty.push { id := id, kind := .sheet, modal := true }) :
    Option (StyledView E F) :=
  if !isOpen then none
  else
    let z := portalStack.zIndex id
    let containerAlign := match side with
      | .right => "justify-end items-stretch"
      | .left => "justify-start items-stretch"
      | .top => "items-start justify-stretch"
      | .bottom => "items-end justify-stretch"
    let panelSize := match side with
      | .right => "h-full w-full max-w-sm border-l"
      | .left => "h-full w-full max-w-sm border-r"
      | .top => "w-full border-b"
      | .bottom => "w-full border-t"
    let backdropView : StyledView E F :=
      LakeportPrimitives.Dialog.overlay true (some onClose)
        (withCn ["fixed inset-0 z-50 bg-black/50 backdrop-blur-xs"] {})
    let closeBtn : StyledView E F :=
      LakeportPrimitives.Dialog.closeButton onClose
        (withCn ["absolute top-4 right-4 inline-flex size-7 items-center justify-center rounded-sm text-muted-foreground hover:text-foreground hover:bg-accent transition-colors cursor-pointer text-sm"] {})
        "Close sheet" [textChild "✕"]
    let panelView : StyledView E F :=
      LakeportPrimitives.Sheet.content true id side labelledBy describedBy onKeyDown
        (withCn ["relative z-50 flex flex-col gap-4 border-border bg-background p-6 shadow-xl text-foreground", panelSize, className] attrs)
        ([child closeBtn] ++ children)
        (some onClose) focusCommand
    some (containerEl .div
      { (withCn ["lp-portal-layer fixed inset-0 z-50 flex", containerAlign] {}) with
        styleVars := [("--lp-z-index", toString z)]
        dataAttrs := [("lp-portal-layer", id), ("portal-kind", "sheet"), ("portal-z", toString z)] }
      {} [] true [child backdropView, child panelView])

def SheetHeader {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .div (withCn ["flex flex-col gap-1.5", className] attrs) {} [] true children

def SheetFooter {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .div (withCn ["mt-auto flex flex-col gap-2 sm:flex-row sm:justify-end", className] attrs)
    {} [] true children

def SheetTitle {E F : Type} (id : String) (text : String) (className : String := "") : StyledView E F :=
  DialogTitle id text className

def SheetDescription {E F : Type} (id : String) (text : String) (className : String := "") : StyledView E F :=
  DialogDescription id text className

/-! ## Popover -/

def Popover {E F : Type} (isOpen : Bool) (id : String) (triggerView : StyledView E F)
    (onKeyDown : Option E := none) (side : Side := .bottom) (align : Align := .center)
    (className : String := "") (attrs : Attrs := {})
    (contentChildren : List (List (Child E F)))
    (placement : Option PopperPlacement := none) : StyledView E F :=
  let effectiveSide := (placement.map (·.actualSide)).getD side
  let effectiveAlign := (placement.map (·.actualAlign)).getD align
  let posCls := match placement with
    | some _ => "lp-popper-content fixed top-0 left-0"
    | none =>
      let sCls := match effectiveSide with
        | .top => "bottom-full mb-2"
        | .bottom => "top-full mt-2"
        | .left => "right-full mr-2 top-0"
        | .right => "left-full ml-2 top-0"
      let aCls := match effectiveAlign with
        | .start => "left-0"
        | .center => "left-0"
        | .«end» => "right-0"
      sCls ++ " " ++ aCls
  let contentOpt : List (Child E F) :=
    if isOpen then
      child (LakeportPrimitives.Popover.content true id effectiveSide effectiveAlign onKeyDown
        (withCn ["absolute z-50 w-72 rounded-md border border-border bg-popover p-4 text-popover-foreground shadow-md outline-none", posCls, className] attrs)
        contentChildren placement)
    else []
  containerEl .div (withCn ["relative inline-block"] {}) {} [] true [child triggerView, contentOpt]

/-! ## HoverCard -/

def HoverCard {E F : Type} (isOpen : Bool) (triggerView : StyledView E F)
    (side : Side := .bottom) (className : String := "") (attrs : Attrs := {})
    (contentChildren : List (List (Child E F)))
    (onPointerEnter : Option E := none) (onPointerLeave : Option E := none)
    (onFocus : Option E := none) (onBlur : Option E := none)
    (onKeyDown : Option E := none) (id : String := "hover-card")
    (placement : Option PopperPlacement := none) : StyledView E F :=
  let wrappedTrigger := LakeportPrimitives.HoverCard.trigger isOpen id
    onPointerEnter onPointerLeave onFocus onBlur onKeyDown {} [child triggerView]
  let posCls := match placement with
    | some _ => "lp-popper-content fixed top-0 left-0"
    | none => "absolute top-full left-0 mt-2"
  let contentOpt : List (Child E F) :=
    if isOpen then
      child (LakeportPrimitives.HoverCard.content true side .center
        (withCn ["z-50 w-64 rounded-md border border-border bg-popover p-4 text-popover-foreground shadow-md outline-none", posCls, className] attrs)
        contentChildren (some id) onPointerEnter onPointerLeave onKeyDown placement)
    else []
  containerEl .div (withCn ["relative inline-block"] {}) {} [] true [child wrappedTrigger, contentOpt]

/-! ## Tooltip -/

def Tooltip {E F : Type} (tooltipId : String) (isOpen : Bool) (tipText : String)
    (triggerView : StyledView E F) (side : Side := .top)
    (onFocus : Option E := none) (onBlur : Option E := none)
    (onClick : Option E := none) (onKeyDown : Option E := none)
    (className : String := "")
    (onPointerEnter : Option E := none) (onPointerLeave : Option E := none)
    (placement : Option PopperPlacement := none) : StyledView E F :=
  let effectiveSide := (placement.map (·.actualSide)).getD side
  let posCls := match placement with
    | some _ => "lp-popper-content fixed top-0 left-0"
    | none =>
      match effectiveSide with
      | .top => "bottom-full left-0 mb-2"
      | .bottom => "top-full left-0 mt-2"
      | .left => "right-full mr-2 top-0"
      | .right => "left-full ml-2 top-0"
  let bubble : List (Child E F) :=
    if isOpen then
      child (LakeportPrimitives.Tooltip.content tooltipId true effectiveSide
        (withCn ["absolute z-50 whitespace-nowrap rounded-md bg-primary px-3 py-1.5 text-xs text-primary-foreground shadow-md", posCls, className] {})
        [textChild tipText] placement)
    else []
  let wrappedTrigger := LakeportPrimitives.Tooltip.trigger tooltipId
    onFocus onBlur onClick onKeyDown {} [child triggerView] onPointerEnter onPointerLeave
  containerEl .div (withCn ["relative inline-flex items-center"] {}) {} [] true [child wrappedTrigger, bubble]

/-! ## DropdownMenu -/

def DropdownMenu {E F : Type} (isOpen : Bool) (id : String) (triggerView : StyledView E F)
    (onKeyDown : Option E := none) (className : String := "") (attrs : Attrs := {})
    (menuItems : List (List (Child E F))) : StyledView E F :=
  let panel : List (Child E F) :=
    if isOpen then
      child (LakeportPrimitives.Menu.content true id onKeyDown
        (withCn ["absolute top-full left-0 mt-1.5 z-50 min-w-48 overflow-hidden rounded-md border border-border bg-popover p-1 text-popover-foreground shadow-md flex flex-col gap-0.5", className] attrs)
        menuItems)
    else []
  containerEl .div (withCn ["relative inline-block"] {}) {} [] true [child triggerView, panel]

def DropdownMenuLabel {E F : Type} (text : String) (className : String := "") : StyledView E F :=
  LakeportPrimitives.Menu.label text
    (withCn ["px-2 py-1.5 text-xs font-semibold text-muted-foreground", className] {})

def DropdownMenuSeparator {E F : Type} (className : String := "") : StyledView E F :=
  LakeportPrimitives.Menu.separator (withCn ["-mx-1 my-1 h-px border-0 bg-border", className] {})

def DropdownMenuItem {E F : Type} (id : String) (label : String) (onSelect : E)
    (shortcut : Option String := none) (highlighted : Bool := false) (disabled : Bool := false)
    (destructive : Bool := false) (className : String := "") : StyledView E F :=
  let hlCls := if highlighted then "bg-accent text-accent-foreground" else "hover:bg-accent hover:text-accent-foreground"
  let toneCls := if destructive then "text-destructive hover:bg-destructive/10" else "text-popover-foreground"
  let scView : List (Child E F) := match shortcut with
    | some sc => child (containerEl .span (withCn ["ml-auto text-xs tracking-widest text-muted-foreground"] {}) {} [] true [textChild sc])
    | none => []
  LakeportPrimitives.Menu.item id highlighted disabled onSelect
    (withCn ["relative flex w-full cursor-pointer items-center gap-2 rounded-sm px-2 py-1.5 text-sm outline-none select-none transition-colors disabled:pointer-events-none disabled:opacity-50 text-left", toneCls, hlCls, className] {})
    [child (containerEl .span {} {} [] true [textChild label]), scView]

def DropdownMenuCheckboxItem {E F : Type} (id : String) (label : String) (checkState : CheckedState)
    (onToggle : E) (highlighted : Bool := false) (disabled : Bool := false) : StyledView E F :=
  let mark := match checkState with | .checked => "✓" | .indeterminate => "−" | .unchecked => ""
  let hlCls := if highlighted then "bg-accent text-accent-foreground" else "hover:bg-accent hover:text-accent-foreground"
  LakeportPrimitives.Menu.checkboxItem id checkState highlighted disabled onToggle
    (withCn ["relative flex w-full cursor-pointer items-center gap-2 rounded-sm px-2 py-1.5 text-sm outline-none select-none transition-colors text-left text-popover-foreground", hlCls] {})
    [child (containerEl .span (withCn ["inline-flex w-4 justify-center text-xs font-bold"] {}) {} [] true [textChild mark]),
     child (containerEl .span {} {} [] true [textChild label])]

def DropdownMenuRadioItem {E F : Type} (id : String) (label : String) (selected : Bool)
    (onSelect : E) (highlighted : Bool := false) (disabled : Bool := false) : StyledView E F :=
  let mark := if selected then "●" else ""
  let hlCls := if highlighted then "bg-accent text-accent-foreground" else "hover:bg-accent hover:text-accent-foreground"
  LakeportPrimitives.Menu.radioItem id selected highlighted disabled onSelect
    (withCn ["relative flex w-full cursor-pointer items-center gap-2 rounded-sm px-2 py-1.5 text-sm outline-none select-none transition-colors text-left text-popover-foreground", hlCls] {})
    [child (containerEl .span (withCn ["inline-flex w-4 justify-center text-[10px]"] {}) {} [] true [textChild mark]),
     child (containerEl .span {} {} [] true [textChild label])]

/-! ## Select (Custom Listbox & Native Semantic `<select>`) -/

def Select {E F : Type} (id : String) (state : SelectState) (options : List SelectOption)
    (onToggle : E) (onSelect : String → E) (onKeyDown : Option E := none)
    (placeholder : String := "Select an option...") (disabled : Bool := false)
    (className : String := "") : StyledView E F :=
  let display := Select.currentLabel state options placeholder
  let isPlaceholder := state.currentValue.isNone
  let trigView : StyledView E F :=
    LakeportPrimitives.Select.trigger state.isOpen id onToggle onKeyDown disabled
      (withCn ["flex h-9 w-full items-center justify-between gap-2 rounded-md border border-input bg-transparent px-3 py-2 text-sm shadow-xs transition-colors outline-none focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] disabled:cursor-not-allowed disabled:opacity-50 cursor-pointer", className] {})
      [child (containerEl .span (withCn [if isPlaceholder then "text-muted-foreground" else "text-foreground"] {}) {} [] true [textChild display]),
       child (containerEl .span (withCn ["text-muted-foreground text-xs"] {}) {} [] true [textChild "▾"])]
  let listView : List (Child E F) :=
    if state.isOpen then
      let optViews : List (KeyedView E F) := options.zipIdx.map fun (opt, idx) =>
        let sel := state.currentValue == some opt.value
        let hl := state.roving.currentId == some opt.value
        let hlCls := if hl then "bg-accent text-accent-foreground" else "hover:bg-accent hover:text-accent-foreground"
        keyed idx (LakeportPrimitives.Select.item opt.value sel hl opt.disabled (onSelect opt.value)
          (withCn ["relative flex w-full cursor-pointer items-center justify-between gap-2 rounded-sm py-1.5 px-2 text-sm outline-none select-none transition-colors disabled:pointer-events-none disabled:opacity-50 text-popover-foreground text-left", hlCls] {})
          [child (containerEl .span {} {} [] true [textChild opt.label]),
           child (containerEl .span (withCn ["text-xs font-bold"] {}) {} [] true [textChild (if sel then "✓" else "")])])
      child (LakeportPrimitives.Select.content true id onKeyDown
        (withCn ["absolute top-full left-0 mt-1 z-50 w-full min-w-40 overflow-hidden rounded-md border border-border bg-popover p-1 text-popover-foreground shadow-md flex flex-col gap-0.5"] {})
        [ToChildren.toChildren optViews])
    else []
  containerEl .div (withCn ["relative w-full"] {}) {} [] true [child trigView, listView]

/-- Native/hybrid semantic `<select>` with `<option>` and `<optgroup>` support via core `LakeportStyle.select`. -/
def NativeSelect {E F : Type} (id : String) (selectedValue : Option String)
    (options : List SelectOption) (onChange : Option E := none)
    (name : Option String := none) (required : Bool := false) (disabled : Bool := false)
    (form : Option String := none) (error : Option String := none)
    (label : String := "") (className : String := "") (attrs : Attrs := {}) : StyledView E F :=
  let invalidCls := if error.isSome then "border-destructive ring-destructive/20" else ""
  LakeportPrimitives.Select.nativeSelect id selectedValue options onChange name required disabled
    form error label
    (withCn ["flex h-9 w-full items-center rounded-md border border-input bg-background px-3 py-1 text-sm text-foreground shadow-xs transition-colors outline-none focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] disabled:cursor-not-allowed disabled:opacity-50", invalidCls, className] attrs)

end LakeportShadcn
