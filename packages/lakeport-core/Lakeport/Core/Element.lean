import Lakeport.Core.Presentation
import Lakeport.Core.A11y

namespace ViewApi

/-- Event subscriptions describe semantic input, independently of the platform control. -/
inductive ElementEventKind where
  | click | pointerDown | pointerMove | pointerUp | pointerCancel
  | pointerEnter | pointerLeave | wheel | doubleClick | contextMenu | longPress | beforeInput
  | keyDown | keyUp | focus | blur | scroll
  | touchStart | touchMove | touchEnd | touchCancel | pan | pinch | swipe
  | change | submit | close
  deriving Repr, DecidableEq, Inhabited

structure Modifiers where
  shift : Bool := false
  control : Bool := false
  alt : Bool := false
  «meta» : Bool := false
  deriving Repr, DecidableEq, Inhabited

/-- Coordinates use signed thousandths of a logical pixel; no NaN or infinity crosses the boundary. -/
structure PointerData where
  pointerId : Nat
  x : Int
  y : Int
  buttons : Nat
  pressure : Nat
  modifiers : Modifiers := {}
  deriving Repr, DecidableEq

structure WheelData where
  x : Int
  y : Int
  deltaX : Int
  deltaY : Int
  deltaZ : Int := 0
  deltaMode : Nat := 0
  modifiers : Modifiers := {}
  deriving Repr, DecidableEq

structure KeyData where
  key : String
  code : String
  «repeat» : Bool := false
  modifiers : Modifiers := {}
  deriving Repr, DecidableEq

structure ScrollData where
  x : Int
  y : Int
  deltaX : Int
  deltaY : Int
  deriving Repr, DecidableEq

structure GestureData where
  x : Int
  y : Int
  deltaX : Int
  deltaY : Int
  scale : Nat := 1000
  deriving Repr, DecidableEq

/-- Direction of an active text selection range. -/
inductive SelectionDirection where
  | forward | backward | «none»
  deriving Repr, DecidableEq, Inhabited

def SelectionDirection.toHtmlString : SelectionDirection → String
  | .forward => "forward"
  | .backward => "backward"
  | .none => "none"

def SelectionDirection.fromHtmlString? : String → Option SelectionDirection
  | "forward" => some .forward
  | "backward" => some .backward
  | "none" => some .none
  | _ => none

@[simp] theorem SelectionDirection.fromHtmlString?_toHtmlString (d : SelectionDirection) :
    SelectionDirection.fromHtmlString? d.toHtmlString = some d := by
  cases d <;> rfl

/-- Structured text selection range (`[start, end)` in code units) with direction. -/
structure SelectionRange where
  start : Nat
  «end» : Nat
  direction : SelectionDirection := .none
  deriving Repr, DecidableEq, Inhabited

def SelectionRange.isCollapsed (r : SelectionRange) : Bool := r.start == r.end

def SelectionRange.clamp (r : SelectionRange) (maxLen : Nat) : SelectionRange :=
  let s := Nat.min r.start maxLen
  let e := Nat.min r.end maxLen
  if s ≤ e then { start := s, «end» := e, direction := r.direction }
  else { start := e, «end» := s, direction := r.direction }

theorem SelectionRange.clamp_bounds (r : SelectionRange) (maxLen : Nat) :
    (r.clamp maxLen).start ≤ (r.clamp maxLen).end ∧ (r.clamp maxLen).end ≤ maxLen := by
  unfold clamp
  dsimp only
  have h1 : Nat.min r.start maxLen ≤ maxLen := Nat.min_le_right _ _
  have h2 : Nat.min r.end maxLen ≤ maxLen := Nat.min_le_right _ _
  split <;> simp <;> omega

/-- Active IME composition range and pre-edit text. -/
structure CompositionState where
  active : Bool := false
  text : String := ""
  rangeStart : Nat := 0
  rangeEnd : Nat := 0
  deriving Repr, DecidableEq, Inhabited

/-- Semantic classification of a `beforeInput` edit intent. -/
inductive BeforeInputKind where
  | replaceRange
  | insertText
  | deleteBackward
  | deleteForward
  | undo
  | redo
  | insertCompositionText
  | deleteByComposition
  deriving Repr, DecidableEq, Inhabited

/-- Typed delta payload delivered on `.beforeInput` events, including IME composition state. -/
structure BeforeInputDelta where
  kind : BeforeInputKind
  text : String := ""
  rangeStart : Option Nat := none
  rangeEnd : Option Nat := none
  composition : Option CompositionState := none
  isComposing : Bool := false
  deriving Repr, DecidableEq, Inhabited

/-- Pure text application of a `BeforeInputDelta` onto `current` (codepoint-indexed). -/
def BeforeInputDelta.applyText (current : String) (delta : BeforeInputDelta) : String :=
  let chars := current.toList
  let len := chars.length
  let s := Nat.min (delta.rangeStart.getD len) len
  let e := Nat.min (Nat.max s (delta.rangeEnd.getD s)) len
  match delta.kind with
  | .replaceRange | .insertText | .insertCompositionText =>
    String.ofList (chars.take s ++ delta.text.toList ++ chars.drop e)
  | .deleteBackward =>
    if s < e then
      String.ofList (chars.take s ++ chars.drop e)
    else if s > 0 then
      String.ofList (chars.take (s - 1) ++ chars.drop s)
    else current
  | .deleteForward =>
    if s < e then
      String.ofList (chars.take s ++ chars.drop e)
    else if s < len then
      String.ofList (chars.take s ++ chars.drop (s + 1))
    else current
  | .deleteByComposition =>
    String.ofList (chars.take s ++ chars.drop e)
  | .undo | .redo => current

/-- Snapshot entry in a pure undo/redo text history stack. -/
structure TextHistoryEntry where
  value : String
  selection : Option SelectionRange := none
  deriving Repr, DecidableEq, Inhabited

/-- Pure undo/redo history hook state for controlled rich-text inputs. -/
structure TextHistory where
  past : List TextHistoryEntry := []
  present : TextHistoryEntry := { value := "" }
  future : List TextHistoryEntry := []
  maxDepth : Nat := 128
  deriving Repr, DecidableEq, Inhabited

namespace TextHistory

def init (value : String) (selection : Option SelectionRange := none) (maxDepth : Nat := 128) : TextHistory :=
  { past := [], present := { value, selection }, future := [], maxDepth }

def canUndo (h : TextHistory) : Bool := !h.past.isEmpty
def canRedo (h : TextHistory) : Bool := !h.future.isEmpty

/-- Record a new committed snapshot, clearing any redo branch and capping `past` to `maxDepth`. -/
def push (h : TextHistory) (entry : TextHistoryEntry) : TextHistory :=
  if entry == h.present then h
  else
    let nextPast := (h.present :: h.past).take h.maxDepth
    { h with past := nextPast, present := entry, future := [] }

def undo (h : TextHistory) : TextHistory :=
  match h.past with
  | [] => h
  | prev :: rest => { h with past := rest, present := prev, future := h.present :: h.future }

def redo (h : TextHistory) : TextHistory :=
  match h.future with
  | [] => h
  | next :: rest => { h with past := h.present :: h.past, present := next, future := rest }

theorem undo_empty (h : TextHistory) (hp : h.past = []) : h.undo = h := by
  simp [undo, hp]

theorem redo_empty (h : TextHistory) (hf : h.future = []) : h.redo = h := by
  simp [redo, hf]

theorem push_same_noop (h : TextHistory) : h.push h.present = h := by
  simp [push]

theorem undo_push_ne (h : TextHistory) (entry : TextHistoryEntry)
    (hne : entry ≠ h.present) (hdepth : h.maxDepth > 0) :
    (h.push entry).undo.present = h.present := by
  have hbeq : (entry == h.present) = false := beq_false_of_ne hne
  obtain ⟨m, hm⟩ : ∃ m, h.maxDepth = m + 1 := ⟨h.maxDepth - 1, by omega⟩
  simp [push, undo, hbeq, hm]

theorem redo_undo_eq (h : TextHistory) {prev : TextHistoryEntry} {rest : List TextHistoryEntry}
    (hp : h.past = prev :: rest) :
    h.undo.redo = h := by
  cases h; simp_all [undo, redo]

theorem undo_redo_eq (h : TextHistory) {next : TextHistoryEntry} {rest : List TextHistoryEntry}
    (hf : h.future = next :: rest) :
    h.redo.undo = h := by
  cases h; simp_all [undo, redo]

/-- Apply a `BeforeInputDelta` to a `TextHistory`, handling `.undo`, `.redo`, and edit deltas. -/
def applyDelta (h : TextHistory) (delta : BeforeInputDelta)
    (nextSelection : Option SelectionRange := none) : TextHistory :=
  match delta.kind with
  | .undo => h.undo
  | .redo => h.redo
  | _ => h.push { value := delta.applyText h.present.value, selection := nextSelection }

end TextHistory

/-- Event dispatch phase in the DOM/host tree. -/
inductive EventPhase where
  | capture | atTarget | bubble
  deriving Repr, DecidableEq, Inhabited

/-- Declarative per-binding propagation and default-action policy. -/
structure EventPropagationPolicy where
  phase : EventPhase := .bubble
  preventDefault : Bool := false
  stopPropagation : Bool := false
  passive : Bool := false
  deriving Repr, DecidableEq, Inhabited

/-- Associates a propagation policy with a subscribed `ElementEventKind`. -/
structure EventBindingPolicy where
  kind : ElementEventKind
  policy : EventPropagationPolicy := {}
  deriving Repr, DecidableEq

/-- Runtime metadata describing event dispatch phase and propagation flags. -/
structure EventDispatchMeta where
  phase : EventPhase := .bubble
  defaultPrevented : Bool := false
  propagationStopped : Bool := false
  trusted : Bool := true
  timestampMs : Nat := 0
  deriving Repr, DecidableEq, Inhabited

/-- Apply a declarative propagation policy to dispatch metadata. -/
def EventPropagationPolicy.apply (pol : EventPropagationPolicy) (m : EventDispatchMeta) : EventDispatchMeta :=
  { m with
    phase := pol.phase
    defaultPrevented := m.defaultPrevented || (!pol.passive && pol.preventDefault)
    propagationStopped := m.propagationStopped || pol.stopPropagation }

@[simp] theorem EventPropagationPolicy.apply_idempotent (pol : EventPropagationPolicy) (m : EventDispatchMeta) :
    pol.apply (pol.apply m) = pol.apply m := by
  cases m; cases pol; simp [EventPropagationPolicy.apply]

theorem EventPropagationPolicy.apply_stopPropagation (pol : EventPropagationPolicy) (m : EventDispatchMeta)
    (hs : pol.stopPropagation = true) :
    (pol.apply m).propagationStopped = true := by
  simp [EventPropagationPolicy.apply, hs]

theorem EventPropagationPolicy.apply_preventDefault_active (pol : EventPropagationPolicy) (m : EventDispatchMeta)
    (hp : pol.preventDefault = true) (hact : pol.passive = false) :
    (pol.apply m).defaultPrevented = true := by
  simp [EventPropagationPolicy.apply, hp, hact]

/-- Imperative reference handle attached to an element node for focus/blur/measure/scroll/selection commands. -/
structure NodeRef where
  id : Nat
  tag : String := ""
  deriving Repr, DecidableEq, Inhabited

/-- Declarative mount/unmount lifecycle hooks attached to an element node. -/
structure LifecycleHooks where
  key : String
  onMount : Option Nat := none
  onUnmount : Option Nat := none
  deriving Repr, DecidableEq, Inhabited

/-- The payload type follows its subscription kind, rather than an untyped string dictionary. -/
def ElementEventData : ElementEventKind → Type
  | .click | .focus | .blur | .submit | .close => Unit
  | .pointerDown | .pointerMove | .pointerUp | .pointerCancel
  | .pointerEnter | .pointerLeave | .doubleClick | .contextMenu | .longPress => PointerData
  | .wheel => WheelData
  | .beforeInput => BeforeInputDelta
  | .keyDown | .keyUp => KeyData
  | .scroll => ScrollData
  | .touchStart | .touchMove | .touchEnd | .touchCancel => List PointerData
  | .pan | .pinch | .swipe => GestureData
  | .change => String

structure ElementEvent where
  kind : ElementEventKind
  data : ElementEventData kind

/-- An `ElementEvent` paired with its typed propagation and phase metadata. -/
structure PropagatedElementEvent where
  event : ElementEvent
  dispatch : EventDispatchMeta := {}

instance (kind : ElementEventKind) : Repr (ElementEventData kind) := by
  cases kind <;> dsimp [ElementEventData] <;> infer_instance

instance (kind : ElementEventKind) : DecidableEq (ElementEventData kind) := by
  cases kind <;> dsimp [ElementEventData] <;> infer_instance

instance : Repr ElementEvent where
  reprPrec e p := reprPrec e.kind p ++ Std.Format.text " " ++ repr e.data

def ElementEvent.asSigma (e : ElementEvent) : (kind : ElementEventKind) × ElementEventData kind :=
  ⟨e.kind, e.data⟩

instance : DecidableEq ElementEvent := fun a b =>
  if h : a.asSigma = b.asSigma then isTrue (by cases a; cases b; cases h; rfl)
  else isFalse (fun he => h (congrArg ElementEvent.asSigma he))

instance : Repr PropagatedElementEvent where
  reprPrec e p := reprPrec e.event p ++ Std.Format.text " " ++ repr e.dispatch

instance : DecidableEq PropagatedElementEvent := fun a b =>
  if h1 : a.event = b.event then
    if h2 : a.dispatch = b.dispatch then isTrue (by cases a; cases b; subst h1 h2; rfl)
    else isFalse (fun he => h2 (congrArg PropagatedElementEvent.dispatch he))
  else isFalse (fun he => h1 (congrArg PropagatedElementEvent.event he))

/-- A first-order application handler identity, never a host callback or retained platform value. -/
structure ElementBinding (E : Type) where
  kind : ElementEventKind
  handler : E
  deriving Repr, DecidableEq

/-- A subscription set cannot contain two handlers for the same event kind. -/
structure ElementBindings (E : Type) where
  values : List (ElementBinding E)
  unique : (values.map (·.kind)).Nodup
  deriving Repr, DecidableEq

namespace ElementBindings

def ofList (values : List (ElementBinding E))
    (unique : (values.map (·.kind)).Nodup := by simp) : ElementBindings E := ⟨values, unique⟩

def check (values : List (ElementBinding E)) : Option (ElementBindings E) :=
  if h : (values.map (·.kind)).Nodup then some ⟨values, h⟩ else none

@[simp] theorem check_values (bindings : ElementBindings E) : check bindings.values = some bindings := by
  cases bindings with
  | mk values unique => simp [check, unique]

def map (f : ElementBinding E → α) (bindings : ElementBindings E) : List α := bindings.values.map f

def find? (bindings : ElementBindings E) (pred : ElementBinding E → Bool) : Option (ElementBinding E) :=
  bindings.values.find? pred

def mapHandlers (f : E → E') (bindings : ElementBindings E) : ElementBindings E' :=
  ⟨bindings.values.map (fun b => ⟨b.kind, f b.handler⟩), by
    simpa [List.map_map, Function.comp_def] using bindings.unique⟩

end ElementBindings

inductive ImageFit where
  | contain | cover | fill | none | scaleDown
  deriving Repr, DecidableEq, Inhabited
inductive ImageLoading where
  | eager | lazy
  deriving Repr, DecidableEq, Inhabited
inductive ImageDecoding where
  | auto | sync | async
  deriving Repr, DecidableEq, Inhabited
structure ImageProps where
  src : String
  alt : String := ""
  fit : ImageFit := .contain
  width : Option String := none
  height : Option String := none
  loading : ImageLoading := .eager
  decoding : ImageDecoding := .auto
  deriving Repr, DecidableEq

inductive SvgKind where
  | svg | path | circle | rect | line | polyline | polygon | ellipse | group
  | defs | linearGradient | radialGradient | clipPath | stop
  deriving Repr, DecidableEq, Inhabited
inductive SvgAttribute where
  | viewBox | d | cx | cy | r | x | y | width | height | rx | ry
  | x1 | y1 | x2 | y2 | points | fill | stroke | strokeWidth
  | strokeLinecap | strokeLinejoin | fillRule | clipRule | opacity | transform
  | fillOpacity | strokeOpacity | clipPath | id | offset | stopColor | stopOpacity
  | gradientUnits | gradientTransform | fx | fy | clipPathUnits
  deriving Repr, DecidableEq
structure SvgProps where
  kind : SvgKind
  attributes : List (SvgAttribute × String) := []
  deriving Repr, DecidableEq

/- Portable native-view values; JSON is a wire serialization, not the authored property type. -/
mutual
inductive NativeValue where
  | null | boolean (value : Bool) | integer (value : Int) | string (value : String)
  | array (values : NativeArray) | object (fields : NativeObject)
  deriving Repr, DecidableEq
inductive NativeArray where
  | nil | cons (value : NativeValue) (rest : NativeArray)
  deriving Repr, DecidableEq
inductive NativeObject where
  | nil | cons (key : String) (value : NativeValue) (rest : NativeObject)
  deriving Repr, DecidableEq
end

structure NativeViewProps where
  viewType : String
  properties : List (String × NativeValue) := []
  deriving Repr, DecidableEq
structure RouterProps where
  url : String
  canGoBack : Bool := false
  title : Option String := none
  deriving Repr, DecidableEq
inductive AnimationEasing where
  | linear | ease | easeIn | easeOut | easeInOut
  deriving Repr, DecidableEq, Inhabited
structure FlipProps where
  identity : String
  durationMs : Nat := 200
  easing : AnimationEasing := .ease
  deriving Repr, DecidableEq

inductive ContainerTag where
  | div | span | header | «section» | main | aside | footer | nav | h1 | h2 | h3 | p
  | article | ul | ol | li | table | thead | tbody | tfoot | tr | th | td
  | h4 | h5 | h6 | code | pre | fieldset | legend
  deriving Repr, DecidableEq, Inhabited
inductive TextTag where
  | span | h1 | h2 | h3 | p
  | h4 | h5 | h6 | code | pre
  deriving Repr, DecidableEq, Inhabited
inductive InputMode where
  | singleLine | multiline
  deriving Repr, DecidableEq, Inhabited
inductive InputType where
  | text | password | email | number | search | tel | url | date
  | checkbox | radio | range | file
  deriving Repr, DecidableEq, Inhabited

def InputType.toHtmlString : InputType → String
  | .text => "text" | .password => "password" | .email => "email" | .number => "number"
  | .search => "search" | .tel => "tel" | .url => "url" | .date => "date"
  | .checkbox => "checkbox" | .radio => "radio" | .range => "range" | .file => "file"

def InputType.fromHtmlString? : String → Option InputType
  | "text" => some .text | "password" => some .password | "email" => some .email
  | "number" => some .number | "search" => some .search | "tel" => some .tel
  | "url" => some .url | "date" => some .date | "checkbox" => some .checkbox
  | "radio" => some .radio | "range" => some .range | "file" => some .file
  | _ => none

@[simp] theorem InputType.fromHtmlString?_toHtmlString (t : InputType) :
    InputType.fromHtmlString? t.toHtmlString = some t := by
  cases t <;> rfl

structure ElementInput (F : Type) where
  value : String
  field : F
  error : Option String := none
  placeholder : String := ""
  mode : InputMode := .singleLine
  inputType : InputType := .text
  checked : Bool := false
  indeterminate : Bool := false
  min : Option String := none
  max : Option String := none
  step : Option String := none
  required : Bool := false
  readOnly : Bool := false
  autoComplete : Option String := none
  name : Option String := none
  form : Option String := none
  /-- Optional controlled selection start offset (code units). -/
  selectionStart : Option Nat := none
  /-- Optional controlled selection end offset (code units). -/
  selectionEnd : Option Nat := none
  /-- Selection direction (`.forward`, `.backward`, `.none`). -/
  selectionDirection : SelectionDirection := .none
  /-- Declarative/imperative selection range command applied on reconciliation. -/
  setSelectionRange : Option SelectionRange := none
  /-- Active IME composition state if currently composing. -/
  composition : Option CompositionState := none
  /-- Enables typed undo/redo history hook tracking on this input. -/
  historyEnabled : Bool := false
  deriving Repr, DecidableEq

inductive LinkTarget where
  | self | blank | parent | top
  deriving Repr, DecidableEq, Inhabited

def LinkTarget.toHtmlString? : LinkTarget → Option String
  | .self => none
  | .blank => some "_blank"
  | .parent => some "_parent"
  | .top => some "_top"

def LinkTarget.fromHtmlString? : String → Option LinkTarget
  | "" | "_self" => some .self
  | "_blank" => some .blank
  | "_parent" => some .parent
  | "_top" => some .top
  | _ => none

structure LinkProps where
  href : String
  target : LinkTarget := .self
  rel : Option String := none
  deriving Repr, DecidableEq, Inhabited

structure SelectProps where
  value : String := ""
  name : Option String := none
  multiple : Bool := false
  required : Bool := false
  form : Option String := none
  error : Option String := none
  deriving Repr, DecidableEq, Inhabited

structure OptionProps where
  value : String := ""
  selected : Bool := false
  disabled : Bool := false
  deriving Repr, DecidableEq, Inhabited

structure OptGroupProps where
  label : String := ""
  disabled : Bool := false
  deriving Repr, DecidableEq, Inhabited

structure LabelProps where
  htmlFor : Option String := none
  deriving Repr, DecidableEq, Inhabited

structure FormProps where
  noValidate : Bool := false
  valid : Option Bool := none
  deriving Repr, DecidableEq, Inhabited

structure DialogProps where
  isOpen : Bool := false
  modal : Bool := true
  deriving Repr, DecidableEq, Inhabited

inductive ValueWrite where
  | preserve | write (value : String)
  deriving Repr, DecidableEq, Inhabited

/-- Semantic content is independent of CSS tag/class presentation and event subscription. -/
inductive ElementContent (F : Type) where
  | container (tag : ContainerTag) | button
  | input (props : ElementInput F)
  | text (tag : TextTag) (value : String)
  | image (props : ImageProps) | svg (props : SvgProps) | nativeView (props : NativeViewProps)
  | link (props : LinkProps)
  | select (props : SelectProps)
  | option (props : OptionProps)
  | optgroup (props : OptGroupProps)
  | label (props : LabelProps)
  | form (props : FormProps)
  | dialog (props : DialogProps)
  | hr
  deriving Repr, DecidableEq

structure ElementProps (E F : Type) where
  content : ElementContent F := .container .div
  label : String := ""
  enabled : Bool := true
  bindings : ElementBindings E := .ofList []
  router : Option RouterProps := none
  flip : Option FlipProps := none
  presentation : Presentation := {}
  draggable : Option DragSourceId := none
  dropZone : Option DropZoneId := none
  a11y : A11yProps := {}
  /-- Declarative propagation policies (`EventPhase`, `preventDefault`, `stopPropagation`, `passive`). -/
  eventPolicies : List EventBindingPolicy := []
  /-- Optional imperative node reference handle (`focus`/`blur`/`measure`/`scrollTo`/`setSelectionRange`). -/
  nodeRef : Option NodeRef := none
  /-- Optional mount/unmount lifecycle hooks for this element. -/
  lifecycle : Option LifecycleHooks := none
  deriving Repr, DecidableEq

/-- Inputs, images, atomic text, and horizontal rules are leaves; every other element supports ordinary children. -/
def ElementContent.allowsChildren : ElementContent F → Bool
  | .input .. | .image _ | .text .. | .hr => false
  | _ => true

def ElementContent.map (field : F → F') : ElementContent F → ElementContent F'
  | .container tag => .container tag
  | .button => .button
  | .input p => .input { p with field := field p.field }
  | .text tag value => .text tag value
  | .image p => .image p
  | .svg p => .svg p
  | .nativeView p => .nativeView p
  | .link p => .link p
  | .select p => .select p
  | .option p => .option p
  | .optgroup p => .optgroup p
  | .label p => .label p
  | .form p => .form p
  | .dialog p => .dialog p
  | .hr => .hr

@[simp] theorem ElementContent.map_allowsChildren (field : F → F') (p : ElementContent F) :
    (p.map field).allowsChildren = p.allowsChildren := by cases p <;> rfl

def ElementProps.map (event : E → E') (field : F → F') (p : ElementProps E F) : ElementProps E' F' :=
  { content := p.content.map field, label := p.label, enabled := p.enabled,
    bindings := p.bindings.mapHandlers event, router := p.router, flip := p.flip, presentation := p.presentation,
    draggable := p.draggable, dropZone := p.dropZone, a11y := p.a11y,
    eventPolicies := p.eventPolicies, nodeRef := p.nodeRef, lifecycle := p.lifecycle }

def ElementProps.valid (_p : ElementProps E F) : Bool := true

@[simp] theorem ElementProps.valid_eq_true (p : ElementProps E F) : p.valid = true := rfl

@[simp] theorem ElementProps.map_valid (event : E → E') (field : F → F') (p : ElementProps E F) :
    (p.map event field).valid = p.valid := by
  rfl

@[simp] theorem ElementProps.map_enabled (event : E → E') (field : F → F') (p : ElementProps E F) :
    (p.map event field).enabled = p.enabled := rfl

@[simp] theorem ElementProps.map_router (event : E → E') (field : F → F') (p : ElementProps E F) :
    (p.map event field).router = p.router := rfl

@[simp] theorem ElementProps.map_flip (event : E → E') (field : F → F') (p : ElementProps E F) :
    (p.map event field).flip = p.flip := rfl

@[simp] theorem ElementContent.map_id (p : ElementContent F) : p.map id = p := by
  cases p <;> rfl
@[simp] theorem ElementContent.map_comp (p : ElementContent F) (f : F → F') (g : F' → F'') :
    (p.map f).map g = p.map (g ∘ f) := by cases p <;> rfl
@[simp] theorem ElementProps.map_presentation (e : E → E') (f : F → F') (p : ElementProps E F) :
    (p.map e f).presentation = p.presentation := rfl
@[simp] theorem ElementProps.map_draggable (e : E → E') (f : F → F') (p : ElementProps E F) :
    (p.map e f).draggable = p.draggable := rfl
@[simp] theorem ElementProps.map_dropZone (e : E → E') (f : F → F') (p : ElementProps E F) :
    (p.map e f).dropZone = p.dropZone := rfl
@[simp] theorem ElementProps.map_label (e : E → E') (f : F → F') (p : ElementProps E F) :
    (p.map e f).label = p.label := rfl
@[simp] theorem ElementProps.map_a11y (e : E → E') (f : F → F') (p : ElementProps E F) :
    (p.map e f).a11y = p.a11y := rfl
@[simp] theorem ElementProps.map_eventPolicies (e : E → E') (f : F → F') (p : ElementProps E F) :
    (p.map e f).eventPolicies = p.eventPolicies := rfl
@[simp] theorem ElementProps.map_nodeRef (e : E → E') (f : F → F') (p : ElementProps E F) :
    (p.map e f).nodeRef = p.nodeRef := rfl
@[simp] theorem ElementProps.map_lifecycle (e : E → E') (f : F → F') (p : ElementProps E F) :
    (p.map e f).lifecycle = p.lifecycle := rfl
@[simp] theorem ElementProps.map_id (p : ElementProps E F) : p.map id id = p := by
  cases p with
  | mk c l en bs r fl pr d z a ep nr lc =>
    cases bs
    simp [ElementProps.map, ElementContent.map_id, ElementBindings.mapHandlers]
@[simp] theorem ElementProps.map_comp (p : ElementProps E F)
    (e : E → E') (f : F → F') (e' : E' → E'') (f' : F' → F'') :
    (p.map e f).map e' f' = p.map (e' ∘ e) (f' ∘ f) := by
  cases p with
  | mk c l en bs r fl pr d z a ep nr lc =>
    cases bs
    simp [ElementProps.map, ElementContent.map_comp, ElementBindings.mapHandlers, List.map_map, Function.comp_def]

inductive MountKey where
  | container (tag : ContainerTag) | button | input (mode : InputMode)
  | image | svg (kind : SvgKind) | nativeView (viewType : String) | text (tag : TextTag)
  | link | select | option | optgroup | label | form | dialog | hr
  deriving Repr, DecidableEq

def ElementContent.mountKey : ElementContent F → MountKey
  | .container tag => .container tag
  | .button => .button
  | .input p => .input p.mode
  | .image _ => .image
  | .svg p => .svg p.kind
  | .nativeView p => .nativeView p.viewType
  | .text tag _ => .text tag
  | .link _ => .link
  | .select _ => .select
  | .option _ => .option
  | .optgroup _ => .optgroup
  | .label _ => .label
  | .form _ => .form
  | .dialog _ => .dialog
  | .hr => .hr

def ElementProps.input? (p : ElementProps E F) : Option (ElementInput F) :=
  match p.content with | .input i => some i | _ => none

@[simp] theorem ElementContent.map_mountKey (p : ElementContent F) (f : F → F') :
    (p.map f).mountKey = p.mountKey := by cases p <;> rfl
@[simp] theorem ElementProps.input?_input (p : ElementProps E F) (i : ElementInput F)
    (h : p.content = .input i) : p.input? = some i := by simp [ElementProps.input?, h]
@[simp] theorem ElementProps.map_input (p : ElementProps E F) (i : ElementInput F)
    (h : p.content = .input i) (e : E → E') (f : F → F') :
    (p.map e f).input? = some { i with field := f i.field } := by
  simp [ElementProps.input?, ElementProps.map, ElementContent.map, h]

theorem ElementProps.input?_eq_some_iff (p : ElementProps E F) (i : ElementInput F) :
    p.input? = some i ↔ p.content = .input i := by
  cases h : p.content <;> simp [ElementProps.input?, h]

theorem ElementProps.presentation_mountKey (p : ElementProps E F) (presentation : Presentation)
    (draggable : Option DragSourceId) (dropZone : Option DropZoneId) :
    ({ p with presentation, draggable, dropZone } : ElementProps E F).content.mountKey = p.content.mountKey := rfl

theorem ElementProps.a11y_mountKey (p : ElementProps E F) (a11y : A11yProps) :
    ({ p with a11y } : ElementProps E F).content.mountKey = p.content.mountKey := rfl

end ViewApi
