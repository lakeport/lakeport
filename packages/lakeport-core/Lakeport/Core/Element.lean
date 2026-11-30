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

/-- Keyboard modifier key state carried on pointer, wheel, and keyboard events. -/
structure Modifiers where
  /-- True when Shift is held. -/
  shift : Bool := false
  /-- True when Control is held. -/
  control : Bool := false
  /-- True when Alt (Option on macOS) is held. -/
  alt : Bool := false
  /-- True when Meta (Command on macOS, Windows key on Windows) is held. -/
  «meta» : Bool := false
  deriving Repr, DecidableEq, Inhabited

/-- Pointer or touch contact payload. Coordinates `x`/`y` are signed **milli-pixels**
    (thousandths of a logical CSS pixel, rounded nearest with ties toward `+∞`, e.g. `12500` = `12.5px`);
    `pressure` is thousandths in `0 .. 1000`. No NaN or infinity crosses the host boundary. -/
structure PointerData where
  /-- Host pointer or touch contact identifier (`PointerEvent.pointerId` / `Touch.identifier`). -/
  pointerId : Nat
  /-- Horizontal client coordinate in signed milli-pixels (`clientX * 1000`). -/
  x : Int
  /-- Vertical client coordinate in signed milli-pixels (`clientY * 1000`). -/
  y : Int
  /-- Active pointer button bitmask (`1` primary, `2` secondary, `4` auxiliary). -/
  buttons : Nat
  /-- Normalized contact pressure in thousandths (`0 .. 1000`, from `pressure * 1000`). -/
  pressure : Nat
  /-- Active keyboard modifiers at the time of the pointer event. -/
  modifiers : Modifiers := {}
  deriving Repr, DecidableEq

/-- Mouse wheel / trackpad scroll-wheel payload. Coordinates and deltas are signed **milli-pixels**
    (thousandths of a logical unit via `fixed(v) = round(v * 1000)`). -/
structure WheelData where
  /-- Pointer client X coordinate in signed milli-pixels (`clientX * 1000`). -/
  x : Int
  /-- Pointer client Y coordinate in signed milli-pixels (`clientY * 1000`). -/
  y : Int
  /-- Horizontal wheel delta in signed milli-units (`deltaX * 1000`). -/
  deltaX : Int
  /-- Vertical wheel delta in signed milli-units (`deltaY * 1000`). -/
  deltaY : Int
  /-- Z-axis wheel delta in signed milli-units (`deltaZ * 1000`). -/
  deltaZ : Int := 0
  /-- DOM `WheelEvent.deltaMode` (`0` = pixels, `1` = lines, `2` = pages). -/
  deltaMode : Nat := 0
  /-- Active keyboard modifiers at the time of the wheel event. -/
  modifiers : Modifiers := {}
  deriving Repr, DecidableEq

/-- Keyboard event payload delivered on `.keyDown` and `.keyUp` events. -/
structure KeyData where
  /-- Logical key value (`KeyboardEvent.key`, e.g. `"Enter"`, `"Escape"`, `"/"`, `"j"`, `"ArrowDown"`). -/
  key : String
  /-- Physical key code (`KeyboardEvent.code`, e.g. `"Enter"`, `"Slash"`, `"KeyJ"`). -/
  code : String
  /-- True when the event is an auto-repeat generated while the key is held down. -/
  «repeat» : Bool := false
  /-- Active keyboard modifier flags (`shift`, `control`, `alt`, `«meta»`). -/
  modifiers : Modifiers := {}
  deriving Repr, DecidableEq

/-- Scroll position and delta payload delivered on `.scroll` events.
    All four fields are in signed **milli-pixels** (thousandths of a logical pixel, from
    `lp_event_milli` / `dom-renderer.mjs` `fixed(v) = round(v * 1000)`).
    Divide `y` by `1000` to obtain logical pixels for `LakeportStyle.VirtualWindow.virtualSlice`. -/
structure ScrollData where
  /-- Horizontal scroll offset (`scrollLeft`) in signed milli-pixels (`px * 1000`). -/
  x : Int
  /-- Vertical scroll offset (`scrollTop`) in signed milli-pixels (`px * 1000`). Divide by `1000` for logical pixels. -/
  y : Int
  /-- Change in horizontal scroll offset since the previous scroll event, in signed milli-pixels. -/
  deltaX : Int
  /-- Change in vertical scroll offset since the previous scroll event, in signed milli-pixels. -/
  deltaY : Int
  deriving Repr, DecidableEq

/-- Multi-touch / pointer gesture payload delivered on `.pan`, `.pinch`, and `.swipe` events.
    Coordinates and deltas are signed **milli-pixels**; `scale` is thousandths (`1000` = `1.0x`). -/
structure GestureData where
  /-- Current gesture client X coordinate in signed milli-pixels (`px * 1000`). -/
  x : Int
  /-- Current gesture client Y coordinate in signed milli-pixels (`px * 1000`). -/
  y : Int
  /-- Cumulative horizontal displacement from gesture start in signed milli-pixels. -/
  deltaX : Int
  /-- Cumulative vertical displacement from gesture start in signed milli-pixels. -/
  deltaY : Int
  /-- Pinch scale factor in thousandths (`1000` = `1.0x` scale). -/
  scale : Nat := 1000
  deriving Repr, DecidableEq

/-- Direction of an active text selection range. -/
inductive SelectionDirection where
  | forward | backward | «none»
  deriving Repr, DecidableEq, Inhabited

/-- Format a `SelectionDirection` as its HTML attribute string (`"forward"`, `"backward"`, `"none"`). -/
def SelectionDirection.toHtmlString : SelectionDirection → String
  | .forward => "forward"
  | .backward => "backward"
  | .none => "none"

/-- Parse an HTML selection direction string into a `SelectionDirection`. -/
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

/-- True iff the selection range is an empty caret (`start == end`). -/
def SelectionRange.isCollapsed (r : SelectionRange) : Bool := r.start == r.end

/-- Clamp and order a `SelectionRange` into `[0, maxLen]` so `start ≤ end ≤ maxLen`. -/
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

/-- Create a `TextHistory` initialized at `value` with empty undo/redo stacks. -/
def init (value : String) (selection : Option SelectionRange := none) (maxDepth : Nat := 128) : TextHistory :=
  { past := [], present := { value, selection }, future := [], maxDepth }

/-- True iff at least one prior snapshot exists in `past`. -/
def canUndo (h : TextHistory) : Bool := !h.past.isEmpty
/-- True iff at least one undone snapshot exists in `future`. -/
def canRedo (h : TextHistory) : Bool := !h.future.isEmpty

/-- Record a new committed snapshot, clearing any redo branch and capping `past` to `maxDepth`. -/
def push (h : TextHistory) (entry : TextHistoryEntry) : TextHistory :=
  if entry == h.present then h
  else
    let nextPast := (h.present :: h.past).take h.maxDepth
    { h with past := nextPast, present := entry, future := [] }

/-- Step back one snapshot in `past`, pushing the current `present` onto `future`. No-op if `past` is empty. -/
def undo (h : TextHistory) : TextHistory :=
  match h.past with
  | [] => h
  | prev :: rest => { h with past := rest, present := prev, future := h.present :: h.future }

/-- Step forward one snapshot in `future`, pushing the current `present` onto `past`. No-op if `future` is empty. -/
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

/-- Dependent pair of an `ElementEventKind` and its typed `ElementEventData kind` payload,
    passed to `StyledApp.handleEvent`. Match as `⟨.click, ()⟩`, `⟨.keyDown, kd⟩`, `⟨.scroll, sd⟩`, etc. -/
structure ElementEvent where
  /-- Event subscription kind determining the type of `data`. -/
  kind : ElementEventKind
  /-- Typed event payload determined by `ElementEventData kind`. -/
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

/-- Project an `ElementEvent` to a dependent sigma pair `(kind : ElementEventKind) × ElementEventData kind`. -/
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

/-- Construct an `ElementBindings` set from a list of bindings with statically checked distinct event kinds. -/
def ofList (values : List (ElementBinding E))
    (unique : (values.map (·.kind)).Nodup := by simp) : ElementBindings E := ⟨values, unique⟩

/-- Dynamically validate that `values` has no duplicate `ElementEventKind` entries. -/
def check (values : List (ElementBinding E)) : Option (ElementBindings E) :=
  if h : (values.map (·.kind)).Nodup then some ⟨values, h⟩ else none

@[simp] theorem check_values (bindings : ElementBindings E) : check bindings.values = some bindings := by
  cases bindings with
  | mk values unique => simp [check, unique]

/-- Map a function over each `ElementBinding` in `bindings`. -/
def map (f : ElementBinding E → α) (bindings : ElementBindings E) : List α := bindings.values.map f

/-- Find the first `ElementBinding` satisfying `pred`. -/
def find? (bindings : ElementBindings E) (pred : ElementBinding E → Bool) : Option (ElementBinding E) :=
  bindings.values.find? pred

/-- Map event handler values via `f`, preserving event kind uniqueness. -/
def mapHandlers (f : E → E') (bindings : ElementBindings E) : ElementBindings E' :=
  ⟨bindings.values.map (fun b => ⟨b.kind, f b.handler⟩), by
    simpa [List.map_map, Function.comp_def] using bindings.unique⟩

end ElementBindings

/-- CSS `object-fit` scaling mode for `ImageProps`. -/
inductive ImageFit where
  | contain | cover | fill | none | scaleDown
  deriving Repr, DecidableEq, Inhabited

/-- Browser/host image loading hint (`eager` or `lazy`). -/
inductive ImageLoading where
  | eager | lazy
  deriving Repr, DecidableEq, Inhabited

/-- Browser/host image decoding hint (`auto`, `sync`, or `async`). -/
inductive ImageDecoding where
  | auto | sync | async
  deriving Repr, DecidableEq, Inhabited

/-- Semantic properties for an image element (`ElementContent.image`). -/
structure ImageProps where
  src : String
  alt : String := ""
  fit : ImageFit := .contain
  width : Option String := none
  height : Option String := none
  loading : ImageLoading := .eager
  decoding : ImageDecoding := .auto
  deriving Repr, DecidableEq

/-- Supported SVG element tags (`svg`, `path`, `circle`, `rect`, gradients, clip paths, etc.). -/
inductive SvgKind where
  | svg | path | circle | rect | line | polyline | polygon | ellipse | group
  | defs | linearGradient | radialGradient | clipPath | stop
  deriving Repr, DecidableEq, Inhabited

/-- Typed SVG attribute keys serialized on `SvgProps`. -/
inductive SvgAttribute where
  | viewBox | d | cx | cy | r | x | y | width | height | rx | ry
  | x1 | y1 | x2 | y2 | points | fill | stroke | strokeWidth
  | strokeLinecap | strokeLinejoin | fillRule | clipRule | opacity | transform
  | fillOpacity | strokeOpacity | clipPath | id | offset | stopColor | stopOpacity
  | gradientUnits | gradientTransform | fx | fy | clipPathUnits
  deriving Repr, DecidableEq

/-- Semantic properties for an SVG element (`ElementContent.svg`). -/
structure SvgProps where
  kind : SvgKind
  attributes : List (SvgAttribute × String) := []
  deriving Repr, DecidableEq

/- Portable native-view values; JSON is a wire serialization, not the authored property type. -/
mutual
/-- Portable typed property value passed to a registered native view (`NativeViewProps`). -/
inductive NativeValue where
  | null | boolean (value : Bool) | integer (value : Int) | string (value : String)
  | array (values : NativeArray) | object (fields : NativeObject)
  deriving Repr, DecidableEq
/-- Linked list of `NativeValue` items representing a native-view array property. -/
inductive NativeArray where
  | nil | cons (value : NativeValue) (rest : NativeArray)
  deriving Repr, DecidableEq
/-- Linked list of `(key, NativeValue)` entries representing a native-view object property. -/
inductive NativeObject where
  | nil | cons (key : String) (value : NativeValue) (rest : NativeObject)
  deriving Repr, DecidableEq
end

/-- Properties for embedding a host-registered native view (`ElementContent.nativeView`). -/
structure NativeViewProps where
  viewType : String
  properties : List (String × NativeValue) := []
  deriving Repr, DecidableEq

/-- Router reflection properties attached to a root element (`RouterShell`) for URL, back state, and document title sync. -/
structure RouterProps where
  url : String
  canGoBack : Bool := false
  title : Option String := none
  deriving Repr, DecidableEq

/-- Timing easing curve for FLIP layout transitions (`FlipProps`). -/
inductive AnimationEasing where
  | linear | ease | easeIn | easeOut | easeInOut
  deriving Repr, DecidableEq, Inhabited

/-- Declarative FLIP layout animation properties keyed by `identity`. -/
structure FlipProps where
  identity : String
  durationMs : Nat := 200
  easing : AnimationEasing := .ease
  deriving Repr, DecidableEq

/-- Semantic HTML container element tags supported by `ElementContent.container` and `LakeportStyle.el`. -/
inductive ContainerTag where
  | div | span | header | «section» | main | aside | footer | nav | h1 | h2 | h3 | p
  | article | ul | ol | li | table | thead | tbody | tfoot | tr | th | td
  | h4 | h5 | h6 | code | pre | fieldset | legend
  deriving Repr, DecidableEq, Inhabited

/-- Semantic text element tags that collapse plain text content into a single leaf (`ElementContent.text`). -/
inductive TextTag where
  | span | h1 | h2 | h3 | p
  | h4 | h5 | h6 | code | pre
  deriving Repr, DecidableEq, Inhabited

/-- Text input line mode (`singleLine` `<input>` vs `multiline` `<textarea>`). -/
inductive InputMode where
  | singleLine | multiline
  deriving Repr, DecidableEq, Inhabited

/-- HTML `<input type="...">` semantic control type. -/
inductive InputType where
  | text | password | email | number | search | tel | url | date
  | checkbox | radio | range | file
  deriving Repr, DecidableEq, Inhabited

/-- Format an `InputType` as its lowercase HTML `type` attribute string. -/
def InputType.toHtmlString : InputType → String
  | .text => "text" | .password => "password" | .email => "email" | .number => "number"
  | .search => "search" | .tel => "tel" | .url => "url" | .date => "date"
  | .checkbox => "checkbox" | .radio => "radio" | .range => "range" | .file => "file"

/-- Parse an HTML `type` attribute string into an `InputType`. -/
def InputType.fromHtmlString? : String → Option InputType
  | "text" => some .text | "password" => some .password | "email" => some .email
  | "number" => some .number | "search" => some .search | "tel" => some .tel
  | "url" => some .url | "date" => some .date | "checkbox" => some .checkbox
  | "radio" => some .radio | "range" => some .range | "file" => some .file
  | _ => none

@[simp] theorem InputType.fromHtmlString?_toHtmlString (t : InputType) :
    InputType.fromHtmlString? t.toHtmlString = some t := by
  cases t <;> rfl

/-- Controlled input element properties (`ElementContent.input`), binding edits to typed field `F`. -/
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

/-- Target browsing context for an anchor link (`LinkProps.target`). -/
inductive LinkTarget where
  | self | blank | parent | top
  deriving Repr, DecidableEq, Inhabited

/-- Format a `LinkTarget` as an HTML `target` attribute value (`none` for default `.self`). -/
def LinkTarget.toHtmlString? : LinkTarget → Option String
  | .self => none
  | .blank => some "_blank"
  | .parent => some "_parent"
  | .top => some "_top"

/-- Parse an HTML `target` attribute string into a `LinkTarget`. -/
def LinkTarget.fromHtmlString? : String → Option LinkTarget
  | "" | "_self" => some .self
  | "_blank" => some .blank
  | "_parent" => some .parent
  | "_top" => some .top
  | _ => none

/-- Semantic properties for an anchor `<a href>` element (`ElementContent.link`). -/
structure LinkProps where
  href : String
  target : LinkTarget := .self
  rel : Option String := none
  deriving Repr, DecidableEq, Inhabited

/-- Semantic properties for a `<select>` element (`ElementContent.select`). -/
structure SelectProps where
  value : String := ""
  name : Option String := none
  multiple : Bool := false
  required : Bool := false
  form : Option String := none
  error : Option String := none
  deriving Repr, DecidableEq, Inhabited

/-- Semantic properties for an `<option>` element (`ElementContent.option`). -/
structure OptionProps where
  value : String := ""
  selected : Bool := false
  disabled : Bool := false
  deriving Repr, DecidableEq, Inhabited

/-- Semantic properties for an `<optgroup>` element (`ElementContent.optgroup`). -/
structure OptGroupProps where
  label : String := ""
  disabled : Bool := false
  deriving Repr, DecidableEq, Inhabited

/-- Semantic properties for a `<label>` element (`ElementContent.label`). -/
structure LabelProps where
  htmlFor : Option String := none
  deriving Repr, DecidableEq, Inhabited

/-- Semantic properties for a `<form>` element (`ElementContent.form`). -/
structure FormProps where
  noValidate : Bool := false
  valid : Option Bool := none
  deriving Repr, DecidableEq, Inhabited

/-- Semantic properties for a `<dialog>` element (`ElementContent.dialog`). -/
structure DialogProps where
  isOpen : Bool := false
  modal : Bool := true
  deriving Repr, DecidableEq, Inhabited

/-- Reconciliation instruction for controlled input values (preserve host draft vs write explicit value). -/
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

/-- Complete semantic, event, accessibility, and presentation properties of one rendered element node. -/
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

/-- Map input field identifiers inside an `ElementContent`. -/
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

/-- Map event handlers and input field identifiers across an `ElementProps`. -/
def ElementProps.map (event : E → E') (field : F → F') (p : ElementProps E F) : ElementProps E' F' :=
  { content := p.content.map field, label := p.label, enabled := p.enabled,
    bindings := p.bindings.mapHandlers event, router := p.router, flip := p.flip, presentation := p.presentation,
    draggable := p.draggable, dropZone := p.dropZone, a11y := p.a11y,
    eventPolicies := p.eventPolicies, nodeRef := p.nodeRef, lifecycle := p.lifecycle }

/-- Structural validity predicate for `ElementProps` (always `true` for well-typed values). -/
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

/-- Reconciliation host-control compatibility key; nodes with differing `MountKey` are remounted instead of patched in place. -/
inductive MountKey where
  | container (tag : ContainerTag) | button | input (mode : InputMode)
  | image | svg (kind : SvgKind) | nativeView (viewType : String) | text (tag : TextTag)
  | link | select | option | optgroup | label | form | dialog | hr
  deriving Repr, DecidableEq

/-- Derive the host reconciliation `MountKey` for an `ElementContent`. -/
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

/-- Extract `ElementInput F` when `p.content` is `.input`, otherwise `none`. -/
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
