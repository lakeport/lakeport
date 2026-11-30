import Lakeport.Core.Component

namespace LakeportStyle

/-- Single verified CSS class token (typically generated from scoped CSS modules or `.lp` class literals). -/
structure ClassName where
  /-- Raw CSS class token string. -/
  token : String
  deriving DecidableEq, Inhabited

/-- Generated-code constructor (the `.lp` compiler emits one per verified class token). -/
def ClassName.ofCss (token : String) : ClassName := ⟨token⟩

/-- Ordered list of CSS class tokens rendered as a space-separated `class` attribute. -/
structure ClassList where
  /-- Individual CSS class token strings. -/
  tokens : List String
  deriving DecidableEq, Inhabited

namespace ClassList
/-- Empty class list (`""`). -/
def empty : ClassList := ⟨[]⟩
/-- Wrap a single `ClassName` into a one-element `ClassList`. -/
def ofName (c : ClassName) : ClassList := ⟨[c.token]⟩
/-- `when cond c` is `c` when `cond`, otherwise empty. -/
def «when» (cond : Bool) (c : ClassList) : ClassList := if cond then c else empty
/-- Space-separated class attribute value. -/
def render (c : ClassList) : String := " ".intercalate c.tokens
end ClassList

instance : Coe ClassName ClassList := ⟨ClassList.ofName⟩

/-- Concatenate class lists (Doc 134 `cx [CardCss.card, …]`). -/
def cx (cs : List ClassList) : ClassList := ⟨cs.flatMap ClassList.tokens⟩

/-- Conversion typeclass for `.lp` `class={...}` attribute values into `ClassList`. -/
class ToClassList (α : Type) where
  toClassList : α → ClassList

instance : ToClassList ClassName := ⟨ClassList.ofName⟩
instance : ToClassList ClassList := ⟨id⟩
instance : ToClassList (List ClassList) := ⟨cx⟩
instance : ToClassList (Option ClassName) := ⟨fun | none => .empty | some c => .ofName c⟩

/-! ## Complete semantic presentation -/

/-- Authored element attributes (TSX `class`, `--var`, `data-*`, `draggable`, `dropZone`,
    `a11y`, plus declarative event propagation policies, `nodeRef`, and `lifecycle` hooks). -/
structure Attrs where
  className : ClassList := .empty
  styleVars : List (String × String) := []
  dataAttrs : List (String × String) := []
  draggable : Option Nat := none
  dropZone : Option Nat := none
  a11y : ViewApi.A11yProps := {}
  eventPolicies : List ViewApi.EventBindingPolicy := []
  nodeRef : Option ViewApi.NodeRef := none
  lifecycle : Option ViewApi.LifecycleHooks := none
  deriving Inhabited

/-- Convert `Attrs` into a `ViewApi.Presentation` (`className`, `styleVars`, `dataAttrs`). -/
def Attrs.presentation (a : Attrs) : ViewApi.Presentation :=
  ⟨a.className.render, a.styleVars, a.dataAttrs⟩

/-- Merge `Attrs` (`presentation`, `draggable`, `dropZone`, `a11y`, `eventPolicies`, `nodeRef`, `lifecycle`) onto `ElementProps`. -/
def Attrs.apply (a : Attrs) (p : ViewApi.ElementProps E F) : ViewApi.ElementProps E F :=
  { p with
    presentation := a.presentation
    draggable := a.draggable.map (fun n => ⟨n⟩)
    dropZone := a.dropZone.map (fun n => ⟨n⟩)
    a11y := ViewApi.A11yProps.merge p.a11y a.a11y
    eventPolicies := p.eventPolicies ++ a.eventPolicies
    nodeRef := a.nodeRef.orElse (fun _ => p.nodeRef)
    lifecycle := a.lifecycle.orElse (fun _ => p.lifecycle) }

/-- Attach a declarative propagation policy (`phase`, `preventDefault`, `stopPropagation`, `passive`)
    for a given `ElementEventKind` on `Attrs`. -/
def Attrs.withEventPolicy (a : Attrs) (kind : ViewApi.ElementEventKind)
    (policy : ViewApi.EventPropagationPolicy) : Attrs :=
  { a with eventPolicies := a.eventPolicies ++ [{ kind, policy }] }

/-- Attach an imperative `NodeRef` handle to `Attrs`. -/
def Attrs.withNodeRef (a : Attrs) (ref : ViewApi.NodeRef) : Attrs :=
  { a with nodeRef := some ref }

/-- Attach declarative `onMount`/`onUnmount` lifecycle hooks to `Attrs`. -/
def Attrs.withLifecycle (a : Attrs) (hooks : ViewApi.LifecycleHooks) : Attrs :=
  { a with lifecycle := some hooks }

/-- Conversion typeclass for optional string HTML/ARIA attributes in `.lp` views. -/
class ToOptString (α : Type) where
  toOptString : α → Option String
instance : ToOptString String := ⟨some⟩
instance : ToOptString (Option String) := ⟨id⟩
instance : ToOptString Nat := ⟨fun n => some (toString n)⟩
instance : ToOptString Int := ⟨fun i => some (toString i)⟩

/-- Conversion typeclass for optional boolean ARIA attributes in `.lp` views. -/
class ToOptBool (α : Type) where
  toOptBool : α → Option Bool
instance : ToOptBool Bool := ⟨some⟩
instance : ToOptBool (Option Bool) := ⟨id⟩

/-- Conversion typeclass for `tabIndex` attributes (`Int`, `Nat`, or `Option Int`). -/
class ToTabIndex (α : Type) where
  toTabIndex : α → Option Int
instance : ToTabIndex Int := ⟨some⟩
instance : ToTabIndex Nat := ⟨fun n => some (Int.ofNat n)⟩
instance : ToTabIndex (Option Int) := ⟨id⟩

/-- Conversion typeclass for `role` attributes into `Option ViewApi.AriaRole`. -/
class ToAriaRole (α : Type) where
  toAriaRole : α → Option ViewApi.AriaRole
instance : ToAriaRole ViewApi.AriaRole := ⟨some⟩
instance : ToAriaRole (Option ViewApi.AriaRole) := ⟨id⟩
instance : ToAriaRole String := ⟨ViewApi.AriaRole.fromString?⟩

/-- Conversion typeclass for `aria-live` attributes into `Option ViewApi.AriaLive`. -/
class ToAriaLive (α : Type) where
  toAriaLive : α → Option ViewApi.AriaLive
instance : ToAriaLive ViewApi.AriaLive := ⟨some⟩
instance : ToAriaLive (Option ViewApi.AriaLive) := ⟨id⟩
instance : ToAriaLive String := ⟨ViewApi.AriaLive.fromString?⟩

/-- Conversion typeclass for `aria-current` attributes into `Option ViewApi.AriaCurrent`. -/
class ToAriaCurrent (α : Type) where
  toAriaCurrent : α → Option ViewApi.AriaCurrent
instance : ToAriaCurrent ViewApi.AriaCurrent := ⟨some⟩
instance : ToAriaCurrent (Option ViewApi.AriaCurrent) := ⟨id⟩
instance : ToAriaCurrent Bool := ⟨fun b => some (if b then .true else .false)⟩
instance : ToAriaCurrent String := ⟨ViewApi.AriaCurrent.fromString?⟩

/-- Conversion typeclass for `aria-checked` and `aria-pressed` attributes into `Option ViewApi.AriaTriState`. -/
class ToAriaTriState (α : Type) where
  toAriaTriState : α → Option ViewApi.AriaTriState
instance : ToAriaTriState ViewApi.AriaTriState := ⟨some⟩
instance : ToAriaTriState (Option ViewApi.AriaTriState) := ⟨id⟩
instance : ToAriaTriState Bool := ⟨fun b => some (ViewApi.AriaTriState.ofBool b)⟩
instance : ToAriaTriState (Option Bool) := ⟨fun o => o.map ViewApi.AriaTriState.ofBool⟩
instance : ToAriaTriState String := ⟨ViewApi.AriaTriState.fromString?⟩

/-- Conversion typeclass for `<input type=...>` attributes into `ViewApi.InputType`. -/
class ToInputType (α : Type) where
  toInputType : α → ViewApi.InputType
instance : ToInputType ViewApi.InputType := ⟨id⟩
instance : ToInputType String := ⟨fun s => (ViewApi.InputType.fromHtmlString? s).getD .text⟩

/-- Conversion typeclass for `<a target=...>` attributes into `ViewApi.LinkTarget`. -/
class ToLinkTarget (α : Type) where
  toLinkTarget : α → ViewApi.LinkTarget
instance : ToLinkTarget ViewApi.LinkTarget := ⟨id⟩
instance : ToLinkTarget String := ⟨fun s => (ViewApi.LinkTarget.fromHtmlString? s).getD .self⟩

/-- Checked semantic UI view parameterized by event handler type `E` and input field type `F` (alias of `ViewApi.CheckedView`). -/
abbrev StyledView := ViewApi.CheckedView

/-- Map event handlers and input field identifiers across a `StyledView`. -/
def StyledView.map (event : E → E') (field : F → F') (v : StyledView E F) : StyledView E' F' :=
  ViewApi.CheckedView.map event field v

/-- A view carrying the `key=` of its list position. -/
structure KeyedView (E F : Type) where
  key : Nat
  view : StyledView E F

/-- TSX `key={k}`. -/
def keyed (key : Nat) (view : StyledView E F) : KeyedView E F := ⟨key, view⟩

/-- One spliced child: its `key=` (if any) and its view. -/
abbrev Child (E F : Type) := Option Nat × StyledView E F

/-- Children forwarded to a component (`children := …`), already grouped by template slot. -/
structure Slots (E F : Type) where
  slots : List (List (Child E F))

/-- Typeclass allowing `.lp` `{expr}` child splices for views, keyed view lists, options, strings, and `Slots`. -/
class ToChildren (α : Type) (E F : Type) where
  toChildren : α → List (Child E F)

/- Views are default instances: a polymorphic component (`Badge : StyledView E F`) spliced or
   mapped without an expected element type still resolves (`?E ?F` unify with the parent). -/
@[default_instance] instance : ToChildren (StyledView E F) E F := ⟨fun v => [(none, v)]⟩
@[default_instance] instance : ToChildren (Option (StyledView E F)) E F := ⟨fun | none => [] | some v => [(none, v)]⟩
@[default_instance] instance : ToChildren (KeyedView E F) E F := ⟨fun k => [(some k.key, k.view)]⟩
@[default_instance] instance : ToChildren (Option (KeyedView E F)) E F :=
  ⟨fun | none => [] | some k => [(some k.key, k.view)]⟩
@[default_instance] instance : ToChildren (List (KeyedView E F)) E F := ⟨fun ks => ks.map fun k => (some k.key, k.view)⟩
@[default_instance] instance : ToChildren (Array (KeyedView E F)) E F :=
  ⟨fun ks => ks.toList.map fun k => (some k.key, k.view)⟩
instance : ToChildren String E F := ⟨fun s => [(none, ViewApi.CheckedView.plainText s)]⟩
instance : ToChildren Nat E F := ⟨fun n => [(none, ViewApi.CheckedView.plainText (toString n))]⟩
@[default_instance] instance : ToChildren (Slots E F) E F := ⟨fun s => s.slots.flatten⟩

/-- A literal TSX element child (no typeclass search). -/
def child (v : StyledView E F) : List (Child E F) := [(none, v)]
/-- A literal keyed TSX element child. -/
def keyedChild (k : KeyedView E F) : List (Child E F) := [(some k.key, k.view)]
/-- A literal TSX text child. -/
def textChild (s : String) : List (Child E F) := [(none, ViewApi.CheckedView.plainText s)]

/-- Text content of buttons and labels. -/
class ToText (α : Type) where
  toText : α → String

instance : ToText String := ⟨id⟩
instance : ToText Nat := ⟨toString⟩
instance : ToText Bool := ⟨fun b => if b then "true" else "false"⟩

/-- `data-*` / `--*` attribute values; `none` omits the attribute (Bool: present iff true). -/
class ToAttr (α : Type) where
  toAttr : α → Option String

instance : ToAttr String := ⟨some⟩
instance : ToAttr Nat := ⟨fun n => some (toString n)⟩
instance : ToAttr Bool := ⟨fun b => if b then some "true" else none⟩
instance : ToAttr (Option String) := ⟨id⟩

/-- Present attributes, in order. -/
def attrList (xs : List (String × Option String)) : List (String × String) :=
  xs.filterMap fun kv => kv.2.map (kv.1, ·)

/-- Concatenate text segments into one string. -/
def textOf (parts : List String) : String := String.join parts

/-- `Option` child helper for TSX: `{showIf open <Drawer/>}`. -/
def showIf (cond : Bool) (v : StyledView E F) : Option (StyledView E F) := if cond then some v else none

/-! ## Smart constructors used by lowered TSX -/

/-- Slot identities (see module doc). -/
def slotted (slots : List (List (Child E F))) : List (ViewApi.Identity × StyledView E F) :=
  slots.zipIdx.flatMap fun (cs, i) =>
    cs.zipIdx.map fun ((k, v), j) =>
      match k with
      | none => (⟨0, i, j⟩, v)
      | some key => (⟨1, i, key⟩, v)

end LakeportStyle
