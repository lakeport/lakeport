import LakeportShadcn.Cn
import LakeportPrimitives.Display
import LakeportPrimitives.Toast
import LakeportPrimitives.Command
import LakeportPrimitives.Dialog

/-!
# `LakeportShadcn.DataDisplay` — `Avatar`, `Progress`, `ScrollArea`, `Table`, `Toast`/`Sonner`, `Command`

Faithful shadcn/ui v4 data display, semantic `<table>`, exact fractional `Progress`,
feedback, and command-palette components.
-/

namespace LakeportShadcn

open LakeportStyle ViewApi LakeportPrimitives

/-! ## Avatar -/

def Avatar {E F : Type} (src : String := "") (fallbackText : String)
    (status : AvatarLoadStatus := .idle) (alt : String := "")
    (className : String := "") (attrs : Attrs := {}) : StyledView E F :=
  let imgOpt := LakeportPrimitives.Avatar.image src alt status
    (withCn ["aspect-square size-full object-cover"] {})
  let fbOpt := LakeportPrimitives.Avatar.fallback status
    (withCn ["bg-muted text-muted-foreground flex size-full items-center justify-center rounded-full text-xs font-semibold"] {})
    [textChild fallbackText]
  let imgSlot : List (Child E F) := match imgOpt with | some v => child v | none => []
  let fbSlot : List (Child E F) := match fbOpt with | some v => child v | none => []
  LakeportPrimitives.Avatar.root
    (withCn ["relative flex size-10 shrink-0 overflow-hidden rounded-full border border-border", className] attrs)
    [imgSlot, fbSlot]

/-! ## Progress (Exact Fractional Percentage + Indeterminate State) -/

/-- Determinate (`some value`) or indeterminate (`none`) progress bar using exact
    `--lp-progress-percent` / `--lp-progress-value` without coarse bucket classes. -/
def Progress {E F : Type} (value : Option Nat) (maxVal : Nat := 100) (label : String := "")
    (className : String := "") (attrs : Attrs := {}) : StyledView E F :=
  let indicatorCls :=
    match value with
    | some _ => "lp-progress-indicator bg-primary h-full rounded-full transition-all w-[var(--lp-progress-percent)]"
    | none => "lp-progress-indeterminate bg-primary h-full rounded-full animate-pulse w-1/3"
  let fillView := LakeportPrimitives.Progress.indicator value maxVal
    (withCn [indicatorCls] {})
  LakeportPrimitives.Progress.root value maxVal label
    (withCn ["bg-primary/20 relative h-2 w-full overflow-hidden rounded-full", className] attrs)
    [child fillView]

/-! ## ScrollArea -/

def ScrollArea {E F : Type} (kind : ScrollAreaType := .hover) (onScroll : Option E := none)
    (className : String := "h-48 w-full rounded-md border border-border") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  let vp := LakeportPrimitives.ScrollArea.viewport onScroll
    (withCn ["h-full w-full overflow-y-auto p-4"] {}) children
  LakeportPrimitives.ScrollArea.root kind
    (withCn ["relative overflow-hidden bg-card", className] attrs)
    [child vp]

/-! ## Table (Semantic `<table>` / `<thead>` / `<tbody>` / `<tfoot>` / `<tr>` / `<th>` / `<td>`) -/

def Table {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .table
    (withCn ["w-full caption-bottom text-sm rounded-lg border border-border bg-card", className] attrs)
    { role := some .table } [] true children

def TableHeader {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .thead
    (withCn ["[&_tr]:border-b border-border bg-muted/50", className] attrs)
    { role := some .rowgroup } [] true children

def TableBody {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .tbody
    (withCn ["[&_tr:last-child]:border-0 divide-y divide-border", className] attrs)
    { role := some .rowgroup } [] true children

def TableFooter {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .tfoot
    (withCn ["border-t border-border bg-muted/50 font-medium [&>tr]:last:border-b-0", className] attrs)
    { role := some .rowgroup } [] true children

def TableRow {E F : Type} (selected : Bool := false) (className : String := "")
    (attrs : Attrs := {}) (children : List (List (Child E F))) : StyledView E F :=
  containerEl .tr
    (withCn ["border-b border-border transition-colors hover:bg-muted/50",
             clsWhen selected "bg-muted", className] attrs)
    { role := some .row
      selected := if selected then some true else none
      dataState := if selected then some "selected" else none }
    [] true children

def TableHead {E F : Type} (text : String) (className : String := "") (attrs : Attrs := {}) :
    StyledView E F :=
  containerEl .th
    (withCn ["h-10 px-3 text-left align-middle font-medium text-xs text-muted-foreground whitespace-nowrap", className] attrs)
    { role := some .columnheader } [] true [textChild text]

def TableCell {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .td
    (withCn ["p-3 align-middle text-sm text-foreground", className] attrs)
    { role := some .cell } [] true children

def TableCaption {E F : Type} (text : String) (className : String := "") (attrs : Attrs := {}) :
    StyledView E F :=
  containerEl .p
    (withCn ["text-muted-foreground mt-3 text-xs text-center", className] attrs)
    {} [] true [textChild text]

/-! ## Toast / Sonner -/

def ToastCard {E F : Type} (item : ToastItem) (onDismiss : Nat → E)
    (onAction : Option (Nat → E) := none) (className : String := "") : StyledView E F :=
  let toneCls := match item.variant with
    | .default => "bg-background text-foreground border-border"
    | .destructive => "bg-destructive text-destructive-foreground border-destructive"
    | .success => "bg-card text-card-foreground border-border"
  let descSlot : List (Child E F) := match item.description with
    | some d => child (containerEl .p (withCn ["text-xs opacity-90"] {}) {} [] true [textChild d])
    | none => []
  let actSlot : List (Child E F) := match item.actionLabel, onAction with
    | some lbl, some fn =>
      child (buttonEl (withCn ["inline-flex h-7 items-center rounded-md border border-border bg-secondary px-2.5 text-xs font-medium text-secondary-foreground hover:bg-secondary/80 cursor-pointer"] {})
        {} [⟨.click, fn item.id⟩] true [textChild lbl])
    | _, _ => []
  let closeBtn : StyledView E F :=
    buttonEl (withCn ["inline-flex size-6 shrink-0 items-center justify-center rounded-md opacity-70 hover:opacity-100 cursor-pointer text-xs"] {})
      { label := some "Dismiss notification" } [⟨.click, onDismiss item.id⟩] true [textChild "✕"]
  LakeportPrimitives.Toast.root item none
    (withCn ["pointer-events-auto relative flex w-full items-start justify-between gap-3 overflow-hidden rounded-lg border p-4 shadow-lg transition-all", toneCls, className] {})
    [child (containerEl .div (withCn ["flex flex-col gap-1"] {}) {} [] true
       [child (containerEl .span (withCn ["text-sm font-semibold"] {}) {} [] true [textChild item.title]),
        descSlot]),
     child (containerEl .div (withCn ["flex items-center gap-2"] {}) {} [] true [actSlot, child closeBtn])]

/-- Sonner / Toast fixed viewport rendering the active queue with optional hover-pause bindings. -/
def Toaster {E F : Type} (queue : ToastQueueState) (onDismiss : Nat → E)
    (onAction : Option (Nat → E) := none) (className : String := "")
    (onPointerEnter : Option E := none) (onPointerLeave : Option E := none) : StyledView E F :=
  let cards : List (KeyedView E F) := queue.toasts.map fun t =>
    keyed t.id (ToastCard t onDismiss onAction)
  LakeportPrimitives.Toast.viewport "Notifications"
    (withCn ["fixed bottom-4 right-4 z-50 flex w-full max-w-sm flex-col gap-2 pointer-events-none", className] {})
    [ToChildren.toChildren cards] onPointerEnter onPointerLeave

/-! ## Command / CommandDialog -/

def Command {E F : Type} (state : CommandState) (items : List CommandItemSpec)
    (searchField : F) (onSelect : String → E) (onKeyDown : Option E := none)
    (placeholder : String := "Type a command or search...") (emptyText : String := "No results found.")
    (className : String := "") : StyledView E F :=
  let visible := LakeportPrimitives.Command.filterItems state.query items
  let inputBar : StyledView E F :=
    containerEl .div (withCn ["flex items-center gap-2 border-b border-border px-3"] {}) {} [] true
      [child (containerEl .span (withCn ["text-muted-foreground text-sm"] {}) {} [] true [textChild "⌘"]),
       child (LakeportPrimitives.Command.input state.query searchField placeholder "command-list"
         (state.activeId.map fun id => s!"cmd-item-{id}") onKeyDown
         (withCn ["flex h-11 w-full bg-transparent py-3 text-sm text-foreground outline-none placeholder:text-muted-foreground"] {}))]
  let listBody : List (Child E F) :=
    if visible.isEmpty then
      child (containerEl .div (withCn ["py-6 text-center text-sm text-muted-foreground"] {}) {} [] true [textChild emptyText])
    else
      let rendered : List (KeyedView E F) := visible.zipIdx.map fun (it, idx) =>
        let active := state.activeId == some it.id
        let hlCls := if active then "bg-accent text-accent-foreground" else "hover:bg-accent hover:text-accent-foreground"
        let scSlot : List (Child E F) := match it.shortcut with
          | some sc => child (containerEl .span (withCn ["ml-auto text-xs tracking-widest text-muted-foreground"] {}) {} [] true [textChild sc])
          | none => []
        keyed idx (LakeportPrimitives.Command.item it.id active it.disabled (onSelect it.id)
          (withCn ["relative flex w-full cursor-pointer items-center justify-between gap-2 rounded-sm px-2.5 py-2 text-sm outline-none select-none transition-colors text-left text-popover-foreground", hlCls] {})
          [child (containerEl .div (withCn ["flex items-center gap-2"] {}) {} [] true
             [child (containerEl .span (withCn ["text-xs text-muted-foreground"] {}) {} [] true [textChild it.group]),
              child (containerEl .span (withCn ["font-medium"] {}) {} [] true [textChild it.label])]),
           scSlot])
      ToChildren.toChildren rendered
  let listView := LakeportPrimitives.Command.list "command-list"
    (withCn ["max-h-72 overflow-y-auto p-1.5 flex flex-col gap-0.5"] {}) [listBody]
  LakeportPrimitives.Command.root onKeyDown "Command palette"
    (withCn ["bg-popover text-popover-foreground flex w-full flex-col overflow-hidden rounded-xl border border-border shadow-md", className] {})
    [child inputBar, child listView]

def CommandDialog {E F : Type} (state : CommandState) (items : List CommandItemSpec)
    (searchField : F) (onSelect : String → E) (onClose : E) (onKeyDown : Option E := none) :
    Option (StyledView E F) :=
  if !state.isOpen then none
  else
    let backdropView : StyledView E F :=
      LakeportPrimitives.Dialog.overlay true (some onClose)
        (withCn ["fixed inset-0 z-50 bg-black/50 backdrop-blur-xs"] {})
    let surface : StyledView E F :=
      LakeportPrimitives.Dialog.content true "command-dialog" none none true onKeyDown
        (withCn ["relative z-50 w-full max-w-lg"] {})
        [child (Command state items searchField onSelect onKeyDown)]
        (some onClose)
    some (containerEl .div
      { (withCn ["lp-portal-layer fixed inset-0 z-50 flex items-start justify-center pt-20 p-4"] {}) with
        styleVars := [("--lp-z-index", "50")]
        dataAttrs := [("lp-portal-layer", "command-dialog"), ("portal-kind", "dialog"), ("portal-z", "50")] }
      {} [] true [child backdropView, child surface])

end LakeportShadcn
