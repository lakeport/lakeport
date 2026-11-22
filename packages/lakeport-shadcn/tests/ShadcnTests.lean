import LakeportShadcn

/-!
# Automated Unit & Component Tests for `lakeport-shadcn`

Covers:
- `cn` & `tailwindMergeTokens` conflict resolution across spacing, colors, font sizes, variants
- `cva` variant axis resolution, defaults, overrides, and compound variants
- All 36 shadcn/ui components produce valid checked `StyledView` trees (`View.valid = true`)
- First-class `ViewApi.A11yProps` on rendered trees (zero `data-role` / `data-aria-*` leakage)
- Real semantic core elements (`dialog`, `select`/`option`/`optgroup`, `label`, `form`, `hr`,
  `table`/`thead`/`tbody`/`tfoot`/`tr`/`th`/`td`)
- Real `pointerEnter`/`pointerLeave` bindings on `Tooltip` & `HoverCard`
- Continuous pointer-drag `Slider` + exact `--lp-slider-percent` & exact fractional `Progress`
- Registry completeness & alignment with `registry.json`
-/

open LakeportShadcn LakeportPrimitives LakeportStyle ViewApi

private def mkRef (n : Nat) : NodeRef := { id := n }

/-! ## Tree Inspection Helpers -/

mutual
private def hasNoLeakedA11yDataAttrs {E F : Type} : View E F → Bool
  | .element p cs =>
    let da := p.presentation.dataAttrs
    let clean :=
      da.lookup "role" == none &&
      da.lookup "lp-id" == none &&
      da.lookup "aria-label" == none &&
      da.lookup "aria-labelledby" == none &&
      da.lookup "aria-describedby" == none &&
      da.lookup "aria-expanded" == none &&
      da.lookup "aria-selected" == none &&
      da.lookup "aria-checked" == none &&
      da.lookup "aria-pressed" == none &&
      da.lookup "aria-disabled" == none &&
      da.lookup "aria-hidden" == none &&
      da.lookup "aria-live" == none &&
      da.lookup "aria-modal" == none &&
      da.lookup "aria-controls" == none &&
      da.lookup "aria-current" == none
    clean && hasNoLeakedA11yChildren cs
  | .text _ => true

private def hasNoLeakedA11yChildren {E F : Type} : List (ChildAddress × View E F) → Bool
  | [] => true
  | (_, ch) :: rest => hasNoLeakedA11yDataAttrs ch && hasNoLeakedA11yChildren rest
end

mutual
private def anyElem {E F : Type} (pred : ElementProps E F → Bool) : View E F → Bool
  | .element p cs => pred p || anyElemChildren pred cs
  | .text _ => false

private def anyElemChildren {E F : Type} (pred : ElementProps E F → Bool) :
    List (ChildAddress × View E F) → Bool
  | [] => false
  | (_, ch) :: rest => anyElem pred ch || anyElemChildren pred rest
end

/-! ## 1. `cn` & Tailwind Merge -/

#guard (cn ["px-4 py-2 bg-primary text-sm text-primary-foreground", "px-6 bg-destructive"]).render ==
  "py-2 text-sm text-primary-foreground px-6 bg-destructive"

#guard (cn ["text-sm text-muted-foreground", "text-lg"]).render == "text-muted-foreground text-lg"
#guard (cn ["bg-primary hover:bg-primary/90", "bg-secondary"]).render == "hover:bg-primary/90 bg-secondary"
#guard splitVariants "data-[state=open]:bg-accent" == ("data-[state=open]:", "bg-accent")

/-! ## 2. `cva` Variant Authority -/

private def defaultBtnCls := buttonClasses .default .default
#guard defaultBtnCls.tokens.contains "bg-primary"
#guard defaultBtnCls.tokens.contains "h-9"

private def destructiveSmBtnCls := buttonClasses .destructive .sm "px-5"
#guard destructiveSmBtnCls.tokens.contains "bg-destructive"
#guard destructiveSmBtnCls.tokens.contains "h-8"
#guard destructiveSmBtnCls.tokens.contains "px-5"
#guard !(destructiveSmBtnCls.tokens.contains "px-3")

private def compoundTestCfg : VariantConfig := {
  base := "inline-flex"
  variants := [
    { name := "intent", options := [("primary", "bg-primary"), ("danger", "bg-destructive")] },
    { name := "size", options := [("sm", "text-xs"), ("lg", "text-lg")] }
  ]
  compoundVariants := [
    { conditions := [("intent", "danger"), ("size", "lg")], className := "font-bold uppercase" }
  ]
  defaultVariants := [("intent", "primary"), ("size", "sm")]
}
#guard (cva compoundTestCfg [("intent", "danger"), ("size", "lg")]).tokens.contains "uppercase"
#guard !((cva compoundTestCfg [("intent", "primary"), ("size", "lg")]).tokens.contains "uppercase")

/-! ## 3. Component Rendering & `View.valid` + Zero A11y Leakage Checks -/

private def sampleBtn : StyledView Nat Nat := ButtonText "Save" 1 .default .default
private def sampleBadge : StyledView Nat Nat := Badge "Beta" .secondary
private def sampleCard : StyledView Nat Nat :=
  Card "" {} [
    child (CardHeader "" {} [child (CardTitle "Revenue"), child (CardDescription "Monthly recurring")]),
    child (CardContent "" {} [textChild "$12,400"]),
    child (CardFooter "" {} [child sampleBtn])
  ]
private def sampleAlert : StyledView Nat Nat :=
  Alert .destructive "" {} [child (AlertTitle "Heads up"), child (AlertDescription "Action required.")]
private def sampleSep : StyledView Nat Nat := Separator .horizontal false
private def sampleSkel : StyledView Nat Nat := Skeleton "h-10 w-32"
private def sampleInput : StyledView Nat Nat :=
  Input "hello@example.com" 0 "Email" none false "Email" "" {} .email true false (some "email") (some "email") none none none none (some "email-id")
private def sampleTextarea : StyledView Nat Nat := Textarea "bio" 1 "Bio"
private def sampleLabel : StyledView Nat Nat := Label "Email" false "" {} (some "email-id")
private def sampleForm : StyledView Nat Nat :=
  Form (some 99) false (some true) "Signup" "" {} [
    child (FormField "" {} [child sampleLabel, child sampleInput, child (FormDescription "We never spam.")])
  ]
private def sampleCheckbox : StyledView Nat Nat := Checkbox .checked 2
private def sampleSwitch : StyledView Nat Nat := Switch true 3
private def sampleRadio : StyledView Nat Nat :=
  RadioGroup .vertical false none "Plan" "" {} [child (RadioGroupItem "pro" true 4)]
private def sampleSlider : StyledView Nat Nat :=
  Slider (Slider.init 375 0 1000 0 50 .horizontal false (some (mkRef 42))) (some 30) (some 31) (some 32) (some 33)
private def sampleToggle : StyledView Nat Nat := Toggle true 5 .outline .sm false "Bold" "" {} [textChild "B"]
private def sampleToggleGroup : StyledView Nat Nat :=
  ToggleGroup .horizontal false none "" {} [child (ToggleGroupItem true 6 .outline .sm false "Left" "" {} [textChild "L"])]
private def sampleTabs : StyledView Nat Nat :=
  Tabs "" {} [
    child (TabsList .horizontal none "" {} [child (TabsTrigger "a" true 7 false "" {} [textChild "Tab A"])]),
    child (TabsContent "a" true "" {} [textChild "Panel A"])
  ]
private def sampleAccordion : StyledView Nat Nat :=
  Accordion "" {} [
    child (AccordionItem true false "" {} [
      child (AccordionTrigger true "acc-1" 8 "FAQ 1"),
      child (AccordionContent "acc-1" true "" {} [textChild "Answer 1"])
    ])
  ]
private def sampleBreadcrumb : StyledView Nat Nat :=
  Breadcrumb "" {} [
    child (BreadcrumbList "" {} [
      child (BreadcrumbItem "" {} [child (BreadcrumbLink "Home" 9)]),
      child (BreadcrumbSeparator "/"),
      child (BreadcrumbItem "" {} [child (BreadcrumbPage "Settings")])
    ])
  ]
private def samplePagination : StyledView Nat Nat :=
  Pagination "" {} [
    child (PaginationContent "" {} [
      child (PaginationItem "" {} [child (PaginationPrevious 10 true)]),
      child (PaginationItem "" {} [child (PaginationLink "1" true 11)]),
      child (PaginationItem "" {} [child (PaginationNext 12 false)])
    ])
  ]
private def samplePopover : StyledView Nat Nat :=
  Popover true "pop-1" sampleBtn none .bottom .center "" {} [textChild "Popover body"]
private def sampleHoverCard : StyledView Nat Nat :=
  HoverCard true sampleBadge .bottom "" {} [textChild "Hover details"] (some 40) (some 41)
private def sampleTooltip : StyledView Nat Nat :=
  Tooltip "tip-1" true "Save changes" sampleBtn .top none none none none "" (some 42) (some 43)
private def sampleDropdown : StyledView Nat Nat :=
  DropdownMenu true "dd-1" sampleBtn none "" {} [
    child (DropdownMenuLabel "Account"),
    child (DropdownMenuSeparator),
    child (DropdownMenuItem "profile" "Profile" 13 (some "⇧⌘P")),
    child (DropdownMenuCheckboxItem "status" "Status Bar" .checked 14),
    child (DropdownMenuRadioItem "compact" "Compact" true 15)
  ]
private def sampleSelect : StyledView Nat Nat :=
  Select "sel-1" (Select.init (some "a")) [{ value := "a", label := "Alpha" }] 16 (fun _ => 17)
private def sampleNativeSelect : StyledView Nat Nat :=
  NativeSelect "nsel-1" (some "a") [{ value := "a", label := "Alpha", group := some "Greek" }, { value := "b", label := "Beta" }] (some 44) (some "letter") true
private def sampleAvatar : StyledView Nat Nat := Avatar "" "JD" .idle
private def sampleProgress : StyledView Nat Nat := Progress (some 375) 1000
private def sampleProgressIndet : StyledView Nat Nat := Progress none 100
private def sampleScrollArea : StyledView Nat Nat := ScrollArea .hover none "h-40" {} [textChild "Scroll content"]
private def sampleTable : StyledView Nat Nat :=
  Table "" {} [
    child (TableHeader "" {} [child (TableRow false "" {} [child (TableHead "Name"), child (TableHead "Status")])]),
    child (TableBody "" {} [child (TableRow false "" {} [child (TableCell "" {} [textChild "Alice"]), child (TableCell "" {} [child sampleBadge])])]),
    child (TableFooter "" {} [child (TableRow false "" {} [child (TableCell "" {} [textChild "Total"]), child (TableCell "" {} [textChild "1"])])])
  ]
private def sampleToaster : StyledView Nat Nat :=
  Toaster (Toast.enqueue {} "Saved" (some "Changes applied") .success).1 (fun _ => 18)
private def sampleCommand : StyledView Nat Nat :=
  Command (Command.openPalette {} [{ id := "k1", label := "Open Settings" }])
    [{ id := "k1", label := "Open Settings" }] 2 (fun _ => 19)

#guard sampleBtn.tree.valid
#guard sampleBadge.tree.valid
#guard sampleCard.tree.valid
#guard sampleAlert.tree.valid
#guard sampleSep.tree.valid
#guard sampleSkel.tree.valid
#guard sampleInput.tree.valid
#guard sampleTextarea.tree.valid
#guard sampleLabel.tree.valid
#guard sampleForm.tree.valid
#guard sampleCheckbox.tree.valid
#guard sampleSwitch.tree.valid
#guard sampleRadio.tree.valid
#guard sampleSlider.tree.valid
#guard sampleToggle.tree.valid
#guard sampleToggleGroup.tree.valid
#guard sampleTabs.tree.valid
#guard sampleAccordion.tree.valid
#guard sampleBreadcrumb.tree.valid
#guard samplePagination.tree.valid
#guard samplePopover.tree.valid
#guard sampleHoverCard.tree.valid
#guard sampleTooltip.tree.valid
#guard sampleDropdown.tree.valid
#guard sampleSelect.tree.valid
#guard sampleNativeSelect.tree.valid
#guard sampleAvatar.tree.valid
#guard sampleProgress.tree.valid
#guard sampleProgressIndet.tree.valid
#guard sampleScrollArea.tree.valid
#guard sampleTable.tree.valid
#guard sampleToaster.tree.valid
#guard sampleCommand.tree.valid

/-! ## 4. Semantic Element & Real `ViewApi.A11yProps` Assertions -/

-- Zero `data-role` / `data-aria-*` leakage across components
#guard hasNoLeakedA11yDataAttrs sampleAlert.tree
#guard hasNoLeakedA11yDataAttrs sampleForm.tree
#guard hasNoLeakedA11yDataAttrs sampleCheckbox.tree
#guard hasNoLeakedA11yDataAttrs sampleSwitch.tree
#guard hasNoLeakedA11yDataAttrs sampleRadio.tree
#guard hasNoLeakedA11yDataAttrs sampleSlider.tree
#guard hasNoLeakedA11yDataAttrs sampleTabs.tree
#guard hasNoLeakedA11yDataAttrs sampleAccordion.tree
#guard hasNoLeakedA11yDataAttrs sampleBreadcrumb.tree
#guard hasNoLeakedA11yDataAttrs samplePagination.tree
#guard hasNoLeakedA11yDataAttrs samplePopover.tree
#guard hasNoLeakedA11yDataAttrs sampleHoverCard.tree
#guard hasNoLeakedA11yDataAttrs sampleTooltip.tree
#guard hasNoLeakedA11yDataAttrs sampleDropdown.tree
#guard hasNoLeakedA11yDataAttrs sampleSelect.tree
#guard hasNoLeakedA11yDataAttrs sampleNativeSelect.tree
#guard hasNoLeakedA11yDataAttrs sampleProgress.tree
#guard hasNoLeakedA11yDataAttrs sampleTable.tree
#guard hasNoLeakedA11yDataAttrs sampleToaster.tree
#guard hasNoLeakedA11yDataAttrs sampleCommand.tree

-- Real `A11yProps` roles & states on core elements
#guard match sampleAlert.tree with | .element p _ => p.a11y.role == some .alert | _ => false
#guard match sampleCheckbox.tree with | .element p _ => p.a11y.role == some .checkbox && p.a11y.ariaChecked == some .«true» | _ => false
#guard match sampleSwitch.tree with | .element p _ => p.a11y.role == some .«switch» && p.a11y.ariaChecked == some .«true» | _ => false
#guard match sampleToggle.tree with | .element p _ => p.a11y.ariaPressed == some .«true» | _ => false

-- Semantic `<hr>`, `<label>`, `<form>`, `<select>`/`<optgroup>`/`<option>`, `<table>`/`<thead>`/`<tbody>`/`<tfoot>`/`<tr>`/`<th>`/`<td>`
#guard match sampleSep.tree with | .element p _ => (match p.content with | .hr => true | _ => false) && p.a11y.role == some .separator | _ => false
#guard match sampleLabel.tree with | .element p _ => (match p.content with | .label props => props.htmlFor == some "email-id" | _ => false) | _ => false
#guard match sampleForm.tree with | .element p _ => (match p.content with | .form _ => true | _ => false) && p.bindings.values == [⟨.submit, 99⟩] | _ => false
#guard match sampleNativeSelect.tree with
  | .element p _ => (match p.content with | .select props => props.value == "a" && props.required == true | _ => false)
  | _ => false
#guard anyElem (fun p => match p.content with | .container .table => true | _ => false) sampleTable.tree
#guard anyElem (fun p => match p.content with | .container .thead => true | _ => false) sampleTable.tree
#guard anyElem (fun p => match p.content with | .container .tbody => true | _ => false) sampleTable.tree
#guard anyElem (fun p => match p.content with | .container .tfoot => true | _ => false) sampleTable.tree
#guard anyElem (fun p => match p.content with | .container .tr => true | _ => false) sampleTable.tree
#guard anyElem (fun p => match p.content with | .container .th => true | _ => false) sampleTable.tree
#guard anyElem (fun p => match p.content with | .container .td => true | _ => false) sampleTable.tree

-- Tooltip & HoverCard wire real `pointerEnter` / `pointerLeave` bindings
#guard anyElem (fun p => p.bindings.values.contains ⟨.pointerEnter, 40⟩ &&
                         p.bindings.values.contains ⟨.pointerLeave, 41⟩) sampleHoverCard.tree
#guard anyElem (fun p => p.bindings.values.contains ⟨.pointerEnter, 42⟩ &&
                         p.bindings.values.contains ⟨.pointerLeave, 43⟩) sampleTooltip.tree

-- Continuous Slider: pointerDown/pointerMove/pointerUp + `NodeRef` + exact `--lp-slider-percent: "37.5%"` + thumb `role="slider"`
#guard match sampleSlider.tree with
  | .element p _ =>
    p.nodeRef == some (mkRef 42) &&
    p.presentation.styleVars.lookup "--lp-slider-percent" == some "37.5%" &&
    p.bindings.values.contains ⟨.pointerDown, 31⟩ &&
    p.bindings.values.contains ⟨.pointerMove, 32⟩ &&
    p.bindings.values.contains ⟨.pointerUp, 33⟩
  | _ => false
#guard anyElem (fun p => p.a11y.role == some .slider && p.a11y.tabIndex == some 0 &&
                         p.presentation.styleVars.lookup "--lp-slider-percent" == some "37.5%") sampleSlider.tree

-- Exact fractional Progress (`"37.5%"`) and clean indeterminate state (no coarse bucket classes)
#guard match sampleProgress.tree with
  | .element p _ =>
    p.a11y.role == some .progressbar &&
    p.presentation.styleVars.lookup "--lp-progress-percent" == some "37.5%"
  | _ => false
#guard anyElem (fun p => p.presentation.styleVars.lookup "--lp-progress-percent" == some "37.5%") sampleProgress.tree
#guard match sampleProgressIndet.tree with
  | .element p _ =>
    p.presentation.dataAttrs.lookup "state" == some "indeterminate" &&
    p.presentation.styleVars.lookup "--lp-progress-value" == some "indeterminate"
  | _ => false

-- Dialog / AlertDialog / Sheet / CommandDialog emit semantic `<dialog>` + portal layer markers
private def sampleDialogOpt : Option (StyledView Nat Nat) :=
  DialogModal true "d1" 20 (some 25) (some "d1-t") (some "d1-d") "" {} [child (DialogTitle "d1-t" "Title")] (some (.focus "d1-t"))
private def sampleAlertDialogOpt : Option (StyledView Nat Nat) :=
  AlertDialogModal true "ad1" none none none "" {} [child (AlertDialogAction "Continue" 21 true)]
private def sampleSheetOpt : Option (StyledView Nat Nat) :=
  SheetModal true "sh1" .right 22 none none none "" {} [child (SheetTitle "sh1-t" "Settings")]
private def sampleCmdDialogOpt : Option (StyledView Nat Nat) :=
  CommandDialog { isOpen := true } [{ id := "a", label := "Alpha" }] 0 (fun _ => 23) 24

#guard sampleDialogOpt.isSome
#guard ((DialogModal false "d1" 20 none none none "" {} [] : Option (StyledView Nat Nat))).isNone
#guard sampleAlertDialogOpt.isSome
#guard sampleSheetOpt.isSome
#guard sampleCmdDialogOpt.isSome

#guard match sampleDialogOpt with
  | some v =>
    v.tree.valid &&
    hasNoLeakedA11yDataAttrs v.tree &&
    anyElem (fun p => (match p.content with | .dialog { isOpen := true, modal := true } => true | _ => false) &&
                      p.a11y.role == some .dialog &&
                      p.a11y.ariaModal == some true &&
                      p.a11y.focusCommand == some (.focus "d1-t") &&
                      p.bindings.values.contains ⟨.close, 20⟩) v.tree &&
    anyElem (fun p => p.presentation.dataAttrs.lookup "lp-portal-layer" == some "d1" &&
                      p.presentation.styleVars.lookup "--lp-z-index" == some "50") v.tree
  | none => false

#guard match sampleAlertDialogOpt with
  | some v =>
    v.tree.valid &&
    hasNoLeakedA11yDataAttrs v.tree &&
    anyElem (fun p => (match p.content with | .dialog { isOpen := true, modal := true } => true | _ => false) &&
                      p.a11y.role == some .alertdialog &&
                      p.a11y.ariaModal == some true) v.tree
  | none => false

#guard match sampleSheetOpt with
  | some v =>
    v.tree.valid &&
    hasNoLeakedA11yDataAttrs v.tree &&
    anyElem (fun p => (match p.content with | .dialog { isOpen := true, modal := true } => true | _ => false) &&
                      p.presentation.dataAttrs.lookup "side" == some "right") v.tree
  | none => false

#guard match sampleCmdDialogOpt with
  | some v =>
    v.tree.valid &&
    hasNoLeakedA11yDataAttrs v.tree &&
    anyElem (fun p => match p.content with | .dialog { isOpen := true, modal := true } => true | _ => false) v.tree
  | none => false

/-! ## 5. Registry Completeness -/

#guard registryEntries.length == 36
#guard (findRegistryEntry? "button").isSome
#guard (findRegistryEntry? "form").isSome
#guard (findRegistryEntry? "label").isSome
#guard (findRegistryEntry? "dialog").isSome
#guard (findRegistryEntry? "native-select").isSome
#guard (findRegistryEntry? "command").isSome
#guard (findRegistryEntry? "table").isSome
#guard (findRegistryEntry? "toast").isSome
