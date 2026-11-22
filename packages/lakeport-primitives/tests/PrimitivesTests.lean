import LakeportPrimitives

/-!
# Automated Unit & Interaction Tests for `lakeport-primitives`

Covers:
- First-class `ViewApi.A11yProps` projection (zero `data-role` / `data-aria-*` leaks)
- `Slot`/`asChild` merging of `a11y`, `nodeRef`, `lifecycle`, `eventPolicies`, and `View.valid`
- `FocusScope` real `ViewApi.FocusCommand` + `NodeRef` emission and unmount focus restoration
- `Popper` real `LayoutChannel` / `LayoutRect` / `NodeRef` measurement & collision flip/clamp
- `PortalStack` top-layer rendering (`data-lp-portal-layer`, `--lp-z-index`, `<dialog>`, `ariaModal`)
- `Tooltip` & `HoverCard` real `ElementEventKind.pointerEnter` / `.pointerLeave` bindings
- Semantic elements: `Dialog`/`AlertDialog`/`Sheet` (`ElementContent.dialog` + `.close`),
  `Select.nativeSelect` (`<select>`/`<option>`/`<optgroup>`), `Label` (`<label>`), `Form` (`<form>`),
  `Separator` (`<hr>`)
- `Slider` continuous pointer drag (`LayoutRect` / `LayoutChannel`, `step == 0` continuous vs quantized,
  exact `--lp-slider-percent`) and `Progress` exact fractional percentage formatting + indeterminate state
- All behavioral primitives & formal law axiom audit (`0 sorryAx`)
-/

open LakeportPrimitives LakeportStyle ViewApi

private def mkRef (n : Nat) : NodeRef := { id := n }

private def mkPtr (x y : Int) : PointerData :=
  { pointerId := 1, x := x, y := y, buttons := 1, pressure := 500 }

/-! ## 1. First-Class `ViewApi.A11yProps` Projection (Zero `data-role` / `data-aria-*` Leakage) -/

private def sampleAria : AriaProps :=
  { id := some "dlg-sample"
    role := some .dialog
    label := some "Confirm deletion"
    labelledBy := some "dlg-title"
    describedBy := some "dlg-desc"
    expanded := some true
    selected := some false
    checked := some .indeterminate
    pressed := some .«true»
    disabled := some true
    hidden := some false
    live := some .polite
    modal := some true
    controls := some "panel-1"
    current := some .page
    tabIndex := some 0
    focusCommand := some (.focus "dlg-sample")
    dataState := some "open"
    dataSide := some "bottom"
    dataAlign := some "center"
    highlighted := true
    activeDescendant := some "opt-2"
    valueNow := some 42 }

private def sampleA11y : ViewApi.A11yProps := sampleAria.toA11yProps

#guard sampleA11y.id == some "dlg-sample"
#guard sampleA11y.role == some .dialog
#guard sampleA11y.ariaLabel == some "Confirm deletion"
#guard sampleA11y.ariaLabelledBy == some "dlg-title"
#guard sampleA11y.ariaDescribedBy == some "dlg-desc"
#guard sampleA11y.ariaExpanded == some true
#guard sampleA11y.ariaSelected == some false
#guard sampleA11y.ariaChecked == some .mixed
#guard sampleA11y.ariaPressed == some .«true»
#guard sampleA11y.ariaDisabled == some true
#guard sampleA11y.ariaHidden == some false
#guard sampleA11y.ariaLive == some .polite
#guard sampleA11y.ariaModal == some true
#guard sampleA11y.ariaControls == some "panel-1"
#guard sampleA11y.ariaCurrent == some .page
#guard sampleA11y.tabIndex == some 0
#guard sampleA11y.focusCommand == some (.focus "dlg-sample")

-- Radix styling hooks & supplemental ARIA remain in dataAttrs
#guard sampleAria.toDataAttrs.lookup "state" == some "open"
#guard sampleAria.toDataAttrs.lookup "side" == some "bottom"
#guard sampleAria.toDataAttrs.lookup "align" == some "center"
#guard sampleAria.toDataAttrs.lookup "highlighted" == some "true"
#guard sampleAria.toDataAttrs.lookup "aria-activedescendant" == some "opt-2"
#guard sampleAria.toDataAttrs.lookup "aria-valuenow" == some "42"

-- First-class A11yProps NEVER leak into dataAttrs!
#guard sampleAria.toDataAttrs.lookup "role" == none
#guard sampleAria.toDataAttrs.lookup "lp-id" == none
#guard sampleAria.toDataAttrs.lookup "aria-label" == none
#guard sampleAria.toDataAttrs.lookup "aria-labelledby" == none
#guard sampleAria.toDataAttrs.lookup "aria-describedby" == none
#guard sampleAria.toDataAttrs.lookup "aria-expanded" == none
#guard sampleAria.toDataAttrs.lookup "aria-selected" == none
#guard sampleAria.toDataAttrs.lookup "aria-checked" == none
#guard sampleAria.toDataAttrs.lookup "aria-pressed" == none
#guard sampleAria.toDataAttrs.lookup "aria-disabled" == none
#guard sampleAria.toDataAttrs.lookup "aria-hidden" == none
#guard sampleAria.toDataAttrs.lookup "aria-live" == none
#guard sampleAria.toDataAttrs.lookup "aria-modal" == none
#guard sampleAria.toDataAttrs.lookup "aria-controls" == none
#guard sampleAria.toDataAttrs.lookup "aria-current" == none

#guard (mkBindings [⟨.click, (1 : Nat)⟩, ⟨.click, 2⟩, ⟨.keyDown, 3⟩]).values == [⟨.click, 1⟩, ⟨.keyDown, 3⟩]
#guard formatPercentBps 3750 == "37.5%"
#guard formatPercentBps 3333 == "33.33%"
#guard formatPercentBps 10000 == "100%"
#guard formatPercentBps 0 == "0%"

/-! ## 2. Slot / asChild (`a11y`, `nodeRef`, `lifecycle`, `eventPolicies` preservation) -/

private def innerBtn : StyledView Nat Nat :=
  buttonEl
    { className := classListOfString "px-4"
      nodeRef := some (mkRef 7)
      lifecycle := some { key := "btn-life", onMount := some 1 }
      eventPolicies := [{ kind := .click, policy := { preventDefault := true } }] }
    { label := some "Inner", role := some .button, id := some "inner-btn" }
    [⟨.click, 10⟩] true [textChild "Go"]

private def slottedBtn : StyledView Nat Nat :=
  Slot.mergeOnto
    { attrs := { className := classListOfString "bg-primary"
                 nodeRef := some (mkRef 99)
                 lifecycle := some { key := "slot-life", onUnmount := some 2 }
                 eventPolicies := [{ kind := .keyDown, policy := { stopPropagation := true } }] }
      aria := { expanded := some true, controls := some "menu-1", dataState := some "open" }
      bindings := [⟨.click, 99⟩, ⟨.keyDown, 20⟩]
      asChild := true }
    innerBtn

#guard slottedBtn.tree.valid == true
#guard match slottedBtn.tree with
  | .element p _ =>
    p.presentation.className == "bg-primary px-4" &&
    p.label == "Inner" &&
    p.a11y.id == some "inner-btn" &&
    p.a11y.role == some .button &&
    p.a11y.ariaLabel == some "Inner" &&
    p.a11y.ariaExpanded == some true &&
    p.a11y.ariaControls == some "menu-1" &&
    p.nodeRef == some (mkRef 7) &&
    p.lifecycle == some { key := "btn-life", onMount := some 1 } &&
    p.eventPolicies.length == 2 &&
    p.bindings.values == [⟨.click, 10⟩, ⟨.keyDown, 20⟩] &&
    p.presentation.dataAttrs.lookup "state" == some "open" &&
    p.presentation.dataAttrs.lookup "aria-expanded" == none
  | _ => false

/-! ## 3. ControllableState -/

private def cUnctrl := Controllable.mkUncontrolled false
#guard cUnctrl.isControlled == false
#guard cUnctrl.current == false
#guard (cUnctrl.update true).1.current == true
#guard (cUnctrl.update true).2 == some true
#guard (cUnctrl.update false).2 == none

private def cCtrl := Controllable.mkControlled false
#guard cCtrl.isControlled == true
#guard (cCtrl.update true).1.current == false
#guard (cCtrl.update true).2 == some true

/-! ## 4. Presence -/

#guard Presence.transition true .unmounted .openRequested == .mounting
#guard Presence.transition true .mounting .animationEnd == .mounted
#guard Presence.transition true .mounted .closeRequested == .unmounting
#guard Presence.transition true .unmounting .animationEnd == .unmounted
#guard Presence.dataState .mounting == "open"
#guard Presence.dataState .unmounting == "closed"

/-! ## 5. PortalStack & DismissableLayer -/

private def pStack0 : PortalStack := PortalStack.empty
private def pStack1 := pStack0.push { id := "dlg-1", kind := .dialog, modal := true }
private def pStack2 := pStack1.push { id := "menu-1", kind := .dropdown, modal := false }

#guard pStack2.isTopMost "menu-1" == true
#guard pStack2.isTopMost "dlg-1" == false
#guard pStack2.zIndex "dlg-1" < pStack2.zIndex "menu-1"
#guard pStack2.hasModal == true
#guard pStack2.topModalId == some "dlg-1"
#guard DismissableLayer.handleKey {} pStack2 "dlg-1" { key := "Escape", code := "Escape" } == none
#guard DismissableLayer.handleKey {} pStack2 "menu-1" { key := "Escape", code := "Escape" } == some .escapeKey
#guard (pStack2.dismissTopOnEscape { key := "Escape", code := "Escape" }).2.map (·.id) == some "menu-1"
#guard (pStack2.dismissTopOnEscape { key := "Escape", code := "Escape" }).1.isTopMost "dlg-1" == true

-- Modal dialog layer renders semantic `<dialog>` with `ariaModal`, `data-lp-portal-layer`, and `--lp-z-index`
private def renderedModalLayer : StyledView Nat Nat :=
  pStack2.renderLayer "dlg-1" {} {} [] [textChild "Dialog body"]
#guard renderedModalLayer.tree.valid
#guard match renderedModalLayer.tree with
  | .element p _ =>
    (match p.content with | .dialog { isOpen := true, modal := true } => true | _ => false) &&
    p.a11y.role == some .dialog &&
    p.a11y.ariaModal == some true &&
    p.a11y.id == some "dlg-1" &&
    p.presentation.dataAttrs.lookup "lp-portal-layer" == some "dlg-1" &&
    p.presentation.styleVars.lookup "--lp-z-index" == some (toString (pStack2.zIndex "dlg-1"))
  | _ => false

/-! ## 6. FocusScope (`ViewApi.FocusCommand` + `NodeRef`) -/

private def fs0 := FocusScope.mount true true ["a", "b", "c"] (some "trigger-1") none
  (some (mkRef 100)) [("a", mkRef 101), ("b", mkRef 102), ("trigger-1", mkRef 103)]
#guard fs0.activeId == some "a"
#guard fs0.pendingCommand == some (.focus "a")
#guard fs0.imperativeCommand == some { ref := mkRef 101, command := .focus }
#guard (fs0.tabForward).activeId == some "b"
#guard (fs0.tabForward).pendingCommand == some (.focus "b")
#guard (fs0.tabForward).imperativeCommand == some { ref := mkRef 102, command := .focus }
#guard (fs0.tabForward.tabForward.tabForward).activeId == some "a"
#guard (fs0.tabBackward).activeId == some "c"
#guard (fs0.unmount).2 == some "trigger-1"
#guard (fs0.unmountWithCommand).2 == some (.focus "trigger-1")
#guard (fs0.unmountWithCommand).1.imperativeCommand == some { ref := mkRef 103, command := .focus }

private def fsContainer : StyledView Nat Nat :=
  FocusScope.scopeContainer fs0 (some 5) {} {} [textChild "Scoped"]
#guard match fsContainer.tree with
  | .element p _ =>
    p.a11y.focusCommand == some (.focus "a") &&
    p.nodeRef == some (mkRef 100) &&
    p.bindings.values == [⟨.keyDown, 5⟩]
  | _ => false

/-! ## 7. RovingFocusGroup -/

private def navItems : List RovingItem := [
  { id := "home", label := "Home" },
  { id := "billing", label := "Billing", disabled := true },
  { id := "settings", label := "Settings" },
  { id := "security", label := "Security" }
]

private def rf0 : RovingFocusState := { orientation := .horizontal, dir := .ltr, loop := true, currentId := some "home" }
#guard (RovingFocus.handleKey rf0 navItems { key := "ArrowRight", code := "ArrowRight" }).1.currentId == some "settings"
#guard (RovingFocus.handleKey rf0 navItems { key := "End", code := "End" }).1.currentId == some "security"
#guard (RovingFocus.handleKey rf0 navItems { key := "s", code := "KeyS" } 100).1.currentId == some "settings"
private def rfRtl : RovingFocusState := { rf0 with dir := .rtl }
#guard (RovingFocus.handleKey rfRtl navItems { key := "ArrowLeft", code := "ArrowLeft" }).1.currentId == some "settings"

/-! ## 8. Popper (`LayoutChannel` + `LayoutRect` + `NodeRef` Measurement) -/

private def popViewport : Rect := { x := 0, y := 0, width := 400, height := 300 }
private def popContent : Rect := { x := 0, y := 0, width := 120, height := 80 }
private def popAnchorBottom : Rect := { x := 100, y := 250, width := 80, height := 32 }
private def popPlaced := Popper.computePosition popAnchorBottom popContent popViewport { side := .bottom, align := .center, sideOffset := 8 }
#guard popPlaced.actualSide == .top
#guard popPlaced.y >= 8

private def popRefs : PopperMeasurementRefs := { anchorRef := mkRef 10, contentRef := mkRef 11 }
private def hostMeasurePopper (ref : NodeRef) : LayoutRect :=
  if ref == mkRef 10 then
    { x := 100000, y := 250000, width := 80000, height := 32000, viewportWidth := 400000, viewportHeight := 300000 }
  else
    { x := 0, y := 0, width := 120000, height := 80000, viewportWidth := 400000, viewportHeight := 300000 }

private def popSync := Popper.measureAndCompute LayoutChannel.empty popRefs hostMeasurePopper { side := .bottom, align := .center, sideOffset := 8 }
#guard popSync.1.actualSide == .top
#guard popSync.1.y == 162
#guard (Popper.computeFromChannel popSync.2 popRefs { side := .bottom, align := .center, sideOffset := 8 }) == some popSync.1
#guard (Popper.requestMeasurements LayoutChannel.empty popRefs).1.length == 2
#guard (Popper.toAttrs popSync.1 {} (some popRefs.contentRef)).nodeRef == some (mkRef 11)
#guard (Popper.toAttrs popSync.1).styleVars.lookup "--lp-popper-y" == some "162px"

/-! ## 9. Dialog, AlertDialog & Sheet (Semantic `<dialog>` + `.close`) -/

private def dlg0 := Dialog.init false true "dlg-1"
private def dlg1 := (Dialog.setOpen dlg0 true ["close-btn", "save-btn"] (some "open-btn")).1
#guard dlg1.isOpen == true
#guard dlg1.focus.activeId == some "close-btn"
#guard dlg1.focus.pendingCommand == some (.focus "close-btn")
#guard (Dialog.handleKey dlg1 PortalStack.empty { key := "Escape", code := "Escape" }).2 == some .escapeKey

private def dlgView : StyledView Nat Nat :=
  Dialog.content true "dlg-1" (some "dlg-t") (some "dlg-d") true (some 1) {} [textChild "Hi"]
    (some 2) dlg1.focus.pendingCommand
#guard dlgView.tree.valid
#guard match dlgView.tree with
  | .element p _ =>
    (match p.content with | .dialog { isOpen := true, modal := true } => true | _ => false) &&
    p.a11y.role == some .dialog &&
    p.a11y.ariaModal == some true &&
    p.a11y.ariaLabelledBy == some "dlg-t" &&
    p.a11y.ariaDescribedBy == some "dlg-d" &&
    p.a11y.focusCommand == some (.focus "close-btn") &&
    p.bindings.values == [⟨.keyDown, 1⟩, ⟨.close, 2⟩]
  | _ => false

private def alertDlg := (Dialog.setOpen (AlertDialog.init false "adlg") true).1
#guard (Dialog.handleOutsidePointer alertDlg PortalStack.empty).2 == none
#guard (Dialog.handleOutsidePointer alertDlg PortalStack.empty).1.isOpen == true

private def alertDlgView : StyledView Nat Nat :=
  AlertDialog.content true "adlg" (some "ad-t") none (some 3) {} [textChild "Confirm"] (some 4)
#guard match alertDlgView.tree with
  | .element p _ =>
    (match p.content with | .dialog { isOpen := true, modal := true } => true | _ => false) &&
    p.a11y.role == some .alertdialog &&
    p.a11y.ariaModal == some true &&
    p.bindings.values == [⟨.keyDown, 3⟩, ⟨.close, 4⟩]
  | _ => false

private def sh0 := (Sheet.setOpen (Sheet.init false .right) true).1
#guard (Sheet.dragEnd (Sheet.dragMove sh0 120)).isOpen == false
private def shView : StyledView Nat Nat :=
  Sheet.content true "sh-1" .right none none (some 5) {} [textChild "Drawer"] (some 6)
#guard match shView.tree with
  | .element p _ =>
    (match p.content with | .dialog { isOpen := true, modal := true } => true | _ => false) &&
    p.a11y.role == some .dialog &&
    p.presentation.dataAttrs.lookup "side" == some "right"
  | _ => false

/-! ## 10. Popover, HoverCard & Tooltip (Real `pointerEnter` / `pointerLeave`) -/

private def hc0 : HoverCardState := { openDelayMs := 200, closeDelayMs := 100 }
private def hc1 := (hc0.pointerEnter).tick 200
#guard hc1.isOpen == true
#guard ((hc1.pointerLeave).tick 50).isOpen == true
#guard ((hc1.pointerLeave).tick 100).isOpen == false

private def hcTrigView : StyledView Nat Nat :=
  HoverCard.trigger true "hc-1" (some 10) (some 11) (some 12) (some 13) (some 14) {} [textChild "@user"]
#guard match hcTrigView.tree with
  | .element p _ =>
    p.bindings.values.contains ⟨.pointerEnter, 10⟩ &&
    p.bindings.values.contains ⟨.pointerLeave, 11⟩ &&
    p.a11y.ariaExpanded == some true &&
    p.a11y.ariaControls == some "hc-1"
  | _ => false

private def tp0 : TooltipProviderState := { delayDurationMs := 500, skipDelayDurationMs := 300 }
private def tp1 := (Tooltip.pointerEnter tp0 "t1")
#guard Tooltip.isOpen tp1 "t1" == false
private def tp2 := Tooltip.tick tp1 500
#guard Tooltip.isOpen tp2 "t1" == true
private def tp3 := Tooltip.close tp2 "t1"
private def tp4 := Tooltip.pointerEnter (Tooltip.tick tp3 100) "t2"
#guard Tooltip.isOpen tp4 "t2" == true
#guard (Tooltip.handleKey tp4 { key := "Escape", code := "Escape" }).2 == true

private def tipTrigView : StyledView Nat Nat :=
  Tooltip.trigger "t1" (some 20) (some 21) (some 22) (some 23) {} [textChild "?"] (some 24) (some 25)
#guard match tipTrigView.tree with
  | .element p _ =>
    p.bindings.values.contains ⟨.pointerEnter, 24⟩ &&
    p.bindings.values.contains ⟨.pointerLeave, 25⟩ &&
    p.a11y.ariaDescribedBy == some "t1"
  | _ => false

/-! ## 11. Menu, ContextMenu & Select (Custom + Native Semantic `<select>`) -/

private def menuItems : List MenuItemSpec := [
  { id := "profile", label := "Profile" },
  { id := "team", label := "Team", kind := .submenu "team-sub" },
  { id := "logout", label := "Log out" }
]
private def mOpen := Menu.openMenu (Menu.init false "m1") menuItems
private def mStep1 := (Menu.handleKey mOpen menuItems PortalStack.empty { key := "ArrowDown", code := "ArrowDown" }).1
#guard mStep1.roving.currentId == some "team"
private def mSub := Menu.handleKey mStep1 menuItems PortalStack.empty { key := "ArrowRight", code := "ArrowRight" }
#guard mSub.2 == .openSubmenu "team-sub"
#guard mSub.1.activeSubmenu == some "team-sub"

private def ctxTrigView : StyledView Nat Nat :=
  ContextMenu.trigger 30 (some 31) {} [textChild "Right click"]
#guard match ctxTrigView.tree with
  | .element p _ =>
    p.bindings.values.contains ⟨.contextMenu, 30⟩ &&
    p.bindings.values.contains ⟨.longPress, 31⟩
  | _ => false

private def selectOpts : List SelectOption := [
  { value := "apple", label := "Apple", group := some "Fruit" },
  { value := "banana", label := "Banana", disabled := true, group := some "Fruit" },
  { value := "cherry", label := "Cherry" }
]
private def sel0 := Select.openSelect (Select.init none) selectOpts
private def sel1 := (Select.handleKey sel0 selectOpts { key := "ArrowDown", code := "ArrowDown" }).1
#guard sel1.roving.currentId == some "cherry"
private def sel2 := Select.handleKey sel1 selectOpts { key := "Enter", code := "Enter" }
#guard sel2.1.currentValue == some "cherry"
#guard sel2.1.isOpen == false

private def nativeSelView : StyledView Nat Nat :=
  Select.nativeSelect "fruit-sel" (some "apple") selectOpts (some 40) (some "fruit") true false none none "Choose fruit"
#guard nativeSelView.tree.valid
#guard match nativeSelView.tree with
  | .element p cs =>
    (match p.content with | .select props => props.value == "apple" && props.required == true | _ => false) &&
    p.a11y.id == some "fruit-sel" &&
    p.bindings.values == [⟨.change, 40⟩] &&
    cs.length == 2
  | _ => false

/-! ## 12. Tabs, Accordion, Collapsible -/

private def tabItems : List RovingItem := [
  { id := "overview", label := "Overview" },
  { id := "forms", label := "Forms" },
  { id := "table", label := "Table" }
]
private def tabsAuto := Tabs.init "overview" .horizontal .automatic
#guard (Tabs.handleKey tabsAuto tabItems { key := "ArrowRight", code := "ArrowRight" }).1.activeValue == "forms"

private def tabsMan := Tabs.init "overview" .horizontal .manual
private def tabsMan1 := (Tabs.handleKey tabsMan tabItems { key := "ArrowRight", code := "ArrowRight" }).1
#guard tabsMan1.activeValue == "overview"
#guard tabsMan1.focusedValue == some "forms"
#guard (Tabs.handleKey tabsMan1 tabItems { key := "Enter", code := "Enter" }).1.activeValue == "forms"

private def accSingle := Accordion.init (.single true) ["a"]
#guard (accSingle.toggle "b").openItems == ["b"]
#guard ((accSingle.toggle "b").toggle "b").openItems == []

private def accMulti := Accordion.init .multiple ["a"]
#guard (accMulti.toggle "b").openItems == ["a", "b"]

/-! ## 13. Controls (`Label`, `Form`, `Checkbox`, `Switch`, `Toggle`) & Continuous `Slider` -/

private def lblView : StyledView Nat Nat := Label.root (some "email-input") {} {} [textChild "Email"]
#guard match lblView.tree with
  | .element p _ => (match p.content with | .label props => props.htmlFor == some "email-input" | _ => false)
  | _ => false

private def formView : StyledView Nat Nat := Form.root (some 50) true (some true) "Profile form" {} [textChild "Fields"]
#guard match formView.tree with
  | .element p _ =>
    (match p.content with | .form props => props.noValidate == true && props.valid == some true | _ => false) &&
    p.bindings.values == [⟨.submit, 50⟩]
  | _ => false

#guard (Checkbox.toggle (Checkbox.init .indeterminate)).1.state == .checked
#guard (Checkbox.toggle (Checkbox.init .checked)).1.state == .unchecked
#guard (Switch.handleKey (Switch.init false) { key := " ", code := "Space" }).1.isChecked == true

private def sld0 := Slider.init 50 0 100 5 20
#guard (Slider.handleKey sld0 { key := "ArrowRight", code := "ArrowRight" }).1.currentValue == 55
#guard (Slider.handleKey sld0 { key := "PageUp", code := "PageUp" }).1.currentValue == 70
#guard (Slider.handleKey sld0 { key := "Home", code := "Home" }).1.currentValue == 0
#guard (Slider.handleKey sld0 { key := "End", code := "End" }).1.currentValue == 100
#guard Slider.valueFromPointer sld0 150 100 200 == 25

-- Continuous pointer drag (`step == 0`) with `LayoutChannel` + `LayoutRect` + exact `--lp-slider-percent`
private def sldCont : SliderState :=
  Slider.init 0 0 1000 0 50 .horizontal false (some (mkRef 77))
private def trackLayout : LayoutRect := { x := 100000, y := 50000, width := 400000, height := 16000 }
private def chWithTrack : LayoutChannel := (LayoutChannel.empty.measureSync (mkRef 77) (fun _ => trackLayout)).2
-- Pointer at 37.5% along track (100_000 + 150_000 = 250_000 milli-px) -> value 375 -> "37.5%"
private def sldDragged1 := (Slider.pointerDownFromChannel sldCont (mkPtr 250000 58000) chWithTrack).1
#guard sldDragged1.dragging == true
#guard sldDragged1.currentValue == 375
#guard sldDragged1.percentBps == 3750
#guard sldDragged1.percentString == "37.5%"
private def sldDragged2 := (Slider.pointerMoveFromChannel sldDragged1 (mkPtr 300000 58000) chWithTrack).1
#guard sldDragged2.currentValue == 500
#guard sldDragged2.percentString == "50%"
#guard (Slider.pointerUp sldDragged2).dragging == false

private def sldRootView : StyledView Nat Nat :=
  Slider.root sldDragged1 (some 60) (some 61) (some 62) (some 63) "Volume" {} []
private def sldThumbView : StyledView Nat Nat :=
  Slider.thumb sldDragged1 "Volume" {}
#guard match sldRootView.tree with
  | .element p _ =>
    p.nodeRef == some (mkRef 77) &&
    p.presentation.styleVars.lookup "--lp-slider-percent" == some "37.5%" &&
    p.bindings.values.contains ⟨.pointerDown, 61⟩ &&
    p.bindings.values.contains ⟨.pointerMove, 62⟩ &&
    p.bindings.values.contains ⟨.pointerUp, 63⟩
  | _ => false
#guard match sldThumbView.tree with
  | .element p _ =>
    p.a11y.role == some .slider &&
    p.a11y.tabIndex == some 0 &&
    p.presentation.styleVars.lookup "--lp-slider-percent" == some "37.5%"
  | _ => false

/-! ## 14. Display (`Progress` exact percentage, semantic `<hr>` `Separator`), Toast, Command -/

#guard Progress.clampPercent (some 75) 100 == some 75
#guard Progress.clampPercentBps (some 375) 1000 == some 3750
#guard Progress.percentString (some 375) 1000 == some "37.5%"
#guard Progress.percentString (some 1) 3 == some "33.33%"
#guard Progress.percentString (some 150) 100 == some "100%"
#guard Progress.percentString none 100 == none
#guard Progress.dataState none 100 == "indeterminate"

private def progIndetView : StyledView Nat Nat := Progress.root none 100 "Loading" {} []
#guard match progIndetView.tree with
  | .element p _ =>
    p.a11y.role == some .progressbar &&
    p.presentation.dataAttrs.lookup "state" == some "indeterminate" &&
    p.presentation.styleVars.lookup "--lp-progress-value" == some "indeterminate" &&
    p.presentation.styleVars.lookup "--lp-progress-percent" == none
  | _ => false

private def sepHrView : StyledView Nat Nat := Separator.root .horizontal false
#guard match sepHrView.tree with
  | .element p _ =>
    (match p.content with | .hr => true | _ => false) &&
    p.a11y.role == some .separator
  | _ => false

#guard Avatar.showFallback .error == true
#guard Avatar.showImage .loaded == true
#guard (ScrollArea.computeGeometry { viewportSize := 200, contentSize := 1000, scrollOffset := 400 }).visible == true

private def tq0 : ToastQueueState := { maxVisible := 2 }
private def tq1 := (Toast.enqueue tq0 "One" none .default 3000).1
private def tq2 := (Toast.enqueue tq1 "Two" none .default 3000).1
private def tq3 := (Toast.enqueue tq2 "Three" none .default 3000).1
#guard tq3.toasts.length == 2
#guard (Toast.tick (Toast.pauseAll tq3) 5000).toasts.length == 2
#guard (Toast.tick tq3 3000).toasts.length == 0
#guard (Toast.swipeEnd (Toast.swipeMove tq1 1 80) 1).toasts.length == 0

private def cmdItems : List CommandItemSpec := [
  { id := "theme", label := "Toggle Dark Mode", group := "Appearance", keywords := ["night", "light"] },
  { id := "new-doc", label := "Create Document", group := "Actions", keywords := ["file"] }
]
#guard (Command.filterItems "night" cmdItems).map (·.id) == ["theme"]
#guard (Command.filterItems "cdoc" cmdItems).map (·.id) == ["new-doc"]
private def cmd0 := Command.openPalette {} cmdItems
#guard (Command.handleKey cmd0 cmdItems { key := "Enter", code := "Enter" }).2 == .selectItem "theme"

/-! ## 15. Formal Law Axiom Verification (Zero `sorryAx`) -/

#print axioms LakeportPrimitives.Laws.slot_mergeOnto_valid
#print axioms LakeportPrimitives.Laws.slot_mergeOnto_preserves_a11y
#print axioms LakeportPrimitives.Laws.slot_mergeOnto_preserves_nodeRef
#print axioms LakeportPrimitives.Laws.ariaProps_toDataAttrs_no_key
#print axioms LakeportPrimitives.Laws.ariaProps_toDataAttrs_no_role
#print axioms LakeportPrimitives.Laws.ariaProps_toDataAttrs_no_aria_label
#print axioms LakeportPrimitives.Laws.ariaProps_toDataAttrs_no_aria_expanded
#print axioms LakeportPrimitives.Laws.ariaProps_toDataAttrs_no_aria_checked
#print axioms LakeportPrimitives.Laws.ariaProps_toDataAttrs_no_aria_modal
#print axioms LakeportPrimitives.Laws.focusScope_mount_emits_focus
#print axioms LakeportPrimitives.Laws.focusScope_unmount_restores_focus
#print axioms LakeportPrimitives.Laws.controllable_update_controlled_preserves
#print axioms LakeportPrimitives.Laws.portalStack_zIndex_strictly_increasing
#print axioms LakeportPrimitives.Laws.slider_clamp_bounds
#print axioms LakeportPrimitives.Laws.slider_percentBps_le
#print axioms LakeportPrimitives.Laws.progress_clampPercentBps_le
#print axioms LakeportPrimitives.Laws.accordion_single_toggle_len
#print axioms LakeportPrimitives.Laws.rovingFocus_focusFirst_enabled
#print axioms LakeportPrimitives.Laws.toast_enqueue_bounded
