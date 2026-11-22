import LakeportShadcn.Cn
import LakeportPrimitives.Disclosure

/-!
# `LakeportShadcn.Navigation` — `Tabs`, `Accordion`, `Breadcrumb`, and `Pagination` Components

Faithful shadcn/ui v4 navigation and disclosure components wrapping `LakeportPrimitives.Disclosure`
with first-class `ViewApi.A11yProps` (`AriaRole`, `AriaCurrent`, `tabIndex`).
-/

namespace LakeportShadcn

open LakeportStyle ViewApi LakeportPrimitives

/-! ## Tabs -/

def Tabs {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .div (withCn ["flex flex-col gap-2", className] attrs) {} [] true children

def TabsList {E F : Type} (orientation : Orientation := .horizontal) (onKeyDown : Option E := none)
    (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  LakeportPrimitives.Tabs.list orientation onKeyDown
    (withCn ["bg-muted text-muted-foreground flex h-10 items-center justify-center rounded-lg p-1 gap-1 shrink-0", className] attrs)
    children

def TabsTrigger {E F : Type} (value : String) (active : Bool) (onSelect : E)
    (disabled : Bool := false) (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  let activeCls := if active then "bg-background text-foreground shadow-sm" else "text-muted-foreground hover:text-foreground"
  LakeportPrimitives.Tabs.trigger value active s!"tabpanel-{value}" onSelect disabled .horizontal
    (withCn ["inline-flex shrink-0 items-center justify-center gap-1.5 rounded-md px-3 py-1.5 text-sm font-medium whitespace-nowrap transition-all outline-none focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] disabled:pointer-events-none disabled:opacity-50 cursor-pointer", activeCls, className] attrs)
    children

def TabsContent {E F : Type} (value : String) (active : Bool) (className : String := "")
    (attrs : Attrs := {}) (children : List (List (Child E F))) : StyledView E F :=
  let visCls := if active then "block" else "hidden"
  LakeportPrimitives.Tabs.content value active s!"tab-{value}" .horizontal
    (withCn ["flex-1 outline-none mt-2", visCls, className] attrs) children

/-! ## Accordion -/

def Accordion {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  LakeportPrimitives.Accordion.root .vertical (withCn ["w-full", className] attrs) children

def AccordionItem {E F : Type} (isOpen : Bool) (disabled : Bool := false)
    (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  LakeportPrimitives.Accordion.item isOpen disabled
    (withCn ["border-b border-border last:border-b-0", className] attrs) children

def AccordionTrigger {E F : Type} (isOpen : Bool) (controlsId : String) (onToggle : E)
    (title : String) (disabled : Bool := false) (className : String := "")
    (attrs : Attrs := {}) : StyledView E F :=
  let chevron : StyledView E F :=
    containerEl .span
      (withCn ["text-muted-foreground text-xs transition-transform", clsWhen isOpen "rotate-180"] {})
      {} [] true [textChild "▾"]
  LakeportPrimitives.Accordion.trigger isOpen controlsId onToggle disabled
    (withCn ["flex flex-1 w-full items-center justify-between gap-4 py-4 text-left text-sm font-medium text-foreground transition-all hover:underline outline-none disabled:pointer-events-none disabled:opacity-50 cursor-pointer", className] attrs)
    [child (containerEl .span {} {} [] true [textChild title]), child chevron]

def AccordionContent {E F : Type} (id : String) (isOpen : Bool) (className : String := "")
    (attrs : Attrs := {}) (children : List (List (Child E F))) : StyledView E F :=
  let visCls := if isOpen then "block pb-4 pt-0" else "hidden"
  LakeportPrimitives.Accordion.content id isOpen
    (withCn ["overflow-hidden text-sm text-muted-foreground", visCls, className] attrs) children

/-! ## Breadcrumb -/

def Breadcrumb {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .nav (withCn ["", className] attrs)
    { label := some "breadcrumb" } [] true children

def BreadcrumbList {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .ol
    (withCn ["text-muted-foreground flex flex-wrap items-center gap-1.5 text-sm break-words sm:gap-2.5", className] attrs)
    {} [] true children

def BreadcrumbItem {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .li (withCn ["inline-flex items-center gap-1.5", className] attrs) {} [] true children

def BreadcrumbLink {E F : Type} (text : String) (onClick : E) (className : String := "")
    (attrs : Attrs := {}) : StyledView E F :=
  buttonEl
    (withCn ["hover:text-foreground transition-colors cursor-pointer text-sm text-muted-foreground", className] attrs)
    {} [⟨.click, onClick⟩] true [textChild text]

def BreadcrumbPage {E F : Type} (text : String) (className : String := "") (attrs : Attrs := {}) :
    StyledView E F :=
  containerEl .span
    (withCn ["text-foreground font-normal", className] attrs)
    { role := some .link, disabled := some true, current := some .page }
    [] true [textChild text]

def BreadcrumbSeparator {E F : Type} (symbol : String := "/") (className : String := "")
    (attrs : Attrs := {}) : StyledView E F :=
  containerEl .li
    (withCn ["text-muted-foreground select-none", className] attrs)
    { role := some .presentation, hidden := some true }
    [] true [textChild symbol]

def BreadcrumbEllipsis {E F : Type} (className : String := "") (attrs : Attrs := {}) :
    StyledView E F :=
  containerEl .span
    (withCn ["flex size-7 items-center justify-center text-muted-foreground", className] attrs)
    { role := some .presentation, hidden := some true }
    [] true [textChild "…"]

/-! ## Pagination -/

def Pagination {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .nav
    (withCn ["mx-auto flex w-full justify-center", className] attrs)
    { role := some .navigation, label := some "pagination" }
    [] true children

def PaginationContent {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .ul
    (withCn ["flex flex-row items-center gap-1", className] attrs)
    {} [] true children

def PaginationItem {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .li (withCn ["inline-flex items-center", className] attrs) {} [] true children

def PaginationLink {E F : Type} (label : String) (isActive : Bool) (onClick : E)
    (disabled : Bool := false) (className : String := "") (attrs : Attrs := {}) : StyledView E F :=
  let activeCls := if isActive then "border border-border bg-background shadow-xs text-foreground" else "hover:bg-accent hover:text-accent-foreground text-muted-foreground"
  buttonEl
    (withCn ["inline-flex h-9 min-w-9 items-center justify-center rounded-md px-3 text-sm font-medium transition-colors cursor-pointer disabled:pointer-events-none disabled:opacity-50", activeCls, className] attrs)
    { current := if isActive then some .page else none, disabled := some disabled }
    [⟨.click, onClick⟩] (!disabled) [textChild label]

def PaginationPrevious {E F : Type} (onClick : E) (disabled : Bool := false)
    (className : String := "") (attrs : Attrs := {}) : StyledView E F :=
  PaginationLink "‹ Previous" false onClick disabled ("gap-1 px-2.5 " ++ className) attrs

def PaginationNext {E F : Type} (onClick : E) (disabled : Bool := false)
    (className : String := "") (attrs : Attrs := {}) : StyledView E F :=
  PaginationLink "Next ›" false onClick disabled ("gap-1 px-2.5 " ++ className) attrs

def PaginationEllipsis {E F : Type} (className : String := "") (attrs : Attrs := {}) :
    StyledView E F :=
  containerEl .span
    (withCn ["flex size-9 items-center justify-center text-muted-foreground", className] attrs)
    { hidden := some true } [] true [textChild "…"]

end LakeportShadcn
