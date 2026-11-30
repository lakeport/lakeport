import LakeportStyle.StyledView.KeyDedup

namespace LakeportStyle

/-- Recursively extract concatenated plain text content from a `ViewApi.View` subtree. -/
def treeText : ViewApi.View E F → String
  | .text value => value
  | .element p cs => match p.content with
    | .input i => i.value
    | .text _ value => value
    | _ => String.join (cs.map fun c => treeText c.2)
termination_by v => sizeOf v
decreasing_by
  all_goals
    have h := List.sizeOf_lt_of_mem (by assumption)
    try have hp : sizeOf c.2 < sizeOf c := by cases c; simp; omega
    simp_all
    omega

/-- Extract concatenated plain text content from a `StyledView`. -/
def StyledView.textContent (v : StyledView E F) : String := treeText v.tree
/-- Extract concatenated plain text content from a list of identified child views. -/
def childrenText (cs : List (ViewApi.Identity × StyledView E F)) : String :=
  String.join (cs.map fun c => c.2.textContent)

/-- Construct a checked `StyledView` element combining `attrs`, semantic `props`, and child `slots`. -/
def element (attrs : Attrs) (props : ViewApi.ElementProps E F)
    (slots : List (List (Child E F)))
    (_valid : props.valid = true := by simp [ViewApi.ElementProps.valid])
    (_legal : props.content.allowsChildren = true ∨ slotted slots = [] := by simp [ViewApi.ElementContent.allowsChildren, slotted]) : StyledView E F :=
  let p := if props.label.isEmpty then
    match props.content with
    | .button => { props with label := childrenText (slotted slots) }
    | _ => props
    else props
  have content : p.content = props.content := by simp only [p]; split <;> first | (split <;> rfl) | rfl
  if h : props.content.allowsChildren = true then
    ViewApi.CheckedView.element (attrs.apply p) (by simpa [Attrs.apply, content] using h) (checkedChildren (slotted slots))
  else ViewApi.CheckedView.leaf (attrs.apply p) (by cases hc : props.content.allowsChildren <;> simp_all [Attrs.apply])

/-- Return `some text` if every child in the list is a plain `.text` node, otherwise `none`. -/
def plainText? : List (ViewApi.Identity × StyledView E F) → Option String
  | [] => some ""
  | (_, v) :: rest => match v.tree with
    | .text s => (plainText? rest).map (s ++ ·)
    | _ => none

/-- Map a `ContainerTag` to its corresponding atomic `TextTag` when text-only collapsing is supported. -/
def ContainerTag.textTag? : ViewApi.ContainerTag → Option ViewApi.TextTag
  | .span => some .span | .h1 => some .h1 | .h2 => some .h2
  | .h3 => some .h3 | .p => some .p
  | .h4 => some .h4 | .h5 => some .h5 | .h6 => some .h6
  | .code => some .code | .pre => some .pre
  | _ => none

/-- Construct a leaf styled text element (`ElementContent.text tag value`). -/
def styledText (tag : ViewApi.TextTag) (attrs : Attrs) (value : String) : StyledView E F :=
  ViewApi.CheckedView.leaf (attrs.apply { content := .text tag value }) rfl

/-- Construct a container element for `tag`, collapsing plain text-only text tags into an atomic text leaf. -/
def el (tag : ViewApi.ContainerTag) (attrs : Attrs) (slots : List (List (Child E F))) : StyledView E F :=
  match ContainerTag.textTag? tag, plainText? (slotted slots) with
  | some t, some value => styledText t attrs value
  | _, _ => element attrs { content := .container tag } slots

/-- Static-slot alias of `el` emitted by the `.lp` compiler when children are statically shaped. -/
def elStatic := @el

theorem elStatic_eq_el (tag : ViewApi.ContainerTag) (attrs : Attrs) (slots : List (List (Child E F))) :
    elStatic tag attrs slots = el tag attrs slots := rfl

/-- Fragment container that splices its child slots directly into an enclosing parent without emitting an extra wrapper node. -/
def fragment (slots : List (List (Child E F))) : Slots E F := ⟨slots⟩

/-- Construct a `<button>` element with arbitrary child `slots`, optional `onClick` handler `press`, and extra `props`. -/
def buttonWithChildren (attrs : Attrs) (slots : List (List (Child E F)))
    (press : Option E := none) (props : ViewApi.ElementProps E F := {}) : StyledView E F :=
  let bindings := match press with | none => props.bindings | some e => .ofList [⟨.click, e⟩]
  element attrs { props with content := .button, bindings } slots

/-- Construct a `<button>` element with text `label`, `.click` handler `press`, and `enabled` flag. -/
def button (attrs : Attrs) (label : String) (press : E) (enabled : Bool := true) : StyledView E F :=
  element attrs { content := .button, label, enabled, bindings := .ofList [⟨.click, press⟩] } [textChild label]

/-- Construct a controlled `<input>` / `<textarea>` leaf element from `ElementInput F`. -/
def input (attrs : Attrs) (props : ViewApi.ElementInput F) (label : String := "")
    (enabled : Bool := true) : StyledView E F :=
  element attrs { content := .input props, label, enabled } []

/-- Construct a controlled `<input>` / `<textarea>` leaf element with additional typed `ElementBindings`. -/
def inputWithBindings (attrs : Attrs) (props : ViewApi.ElementInput F)
    (bindings : ViewApi.ElementBindings E := .ofList []) (label : String := "")
    (enabled : Bool := true) : StyledView E F :=
  element attrs { content := .input props, label, enabled, bindings } []

/-! ## Rich Text / Selection / IME Input Constructors -/

/-- Construct a rich text input with explicit selection range, IME composition state,
    undo/redo history toggle, and typed `beforeInput` / event bindings. -/
def richInput (attrs : Attrs) (field : F) (value : String)
    (selection : Option ViewApi.SelectionRange := none)
    (setSelectionRange : Option ViewApi.SelectionRange := none)
    (composition : Option ViewApi.CompositionState := none)
    (historyEnabled : Bool := true)
    (bindings : ViewApi.ElementBindings E := .ofList [])
    (placeholder : String := "")
    (inputType : ViewApi.InputType := .text)
    (label : String := "")
    (enabled : Bool := true) : StyledView E F :=
  let props : ViewApi.ElementInput F := {
    field := field
    value := value
    placeholder := placeholder
    inputType := inputType
    selectionStart := selection.map (·.start)
    selectionEnd := selection.map (·.end)
    selectionDirection := (selection.map (·.direction)).getD .none
    setSelectionRange := setSelectionRange
    composition := composition
    historyEnabled := historyEnabled
  }
  element attrs { content := .input props, label, enabled, bindings } []

/-- Construct a `.pointerEnter` `ElementBinding` for `handler`. -/
def onPointerEnter (handler : E) : ViewApi.ElementBinding E := ⟨.pointerEnter, handler⟩
/-- Construct a `.pointerLeave` `ElementBinding` for `handler`. -/
def onPointerLeave (handler : E) : ViewApi.ElementBinding E := ⟨.pointerLeave, handler⟩
/-- Construct a `.wheel` `ElementBinding` for `handler`. -/
def onWheel (handler : E) : ViewApi.ElementBinding E := ⟨.wheel, handler⟩
/-- Construct a `.doubleClick` `ElementBinding` for `handler`. -/
def onDoubleClick (handler : E) : ViewApi.ElementBinding E := ⟨.doubleClick, handler⟩
/-- Construct a `.contextMenu` `ElementBinding` for `handler`. -/
def onContextMenu (handler : E) : ViewApi.ElementBinding E := ⟨.contextMenu, handler⟩
/-- Construct a `.longPress` `ElementBinding` for `handler`. -/
def onLongPress (handler : E) : ViewApi.ElementBinding E := ⟨.longPress, handler⟩
/-- Construct a `.beforeInput` `ElementBinding` for `handler`. -/
def onBeforeInput (handler : E) : ViewApi.ElementBinding E := ⟨.beforeInput, handler⟩

/-- Interactive container element attaching typed event bindings, optional propagation policies,
    imperative `NodeRef`, and `LifecycleHooks`. -/
def interactive (tag : ViewApi.ContainerTag) (attrs : Attrs)
    (bindings : ViewApi.ElementBindings E)
    (slots : List (List (Child E F)))
    (policies : List ViewApi.EventBindingPolicy := []) : StyledView E F :=
  element { attrs with eventPolicies := attrs.eventPolicies ++ policies }
    { content := .container tag, bindings := bindings } slots

/-- Checked subtree `ErrorBoundary` wrapper: renders `body` when healthy, isolating
    subtree errors into `fallback` without retiring the enclosing application. -/
def errorBoundary (key : String) (fallback : ViewApi.SubtreeError → StyledView E F)
    (state : ViewApi.ErrorBoundaryState)
    (body : Except ViewApi.SubtreeError (StyledView E F)) :
    ViewApi.ErrorBoundaryState × StyledView E F :=
  ViewApi.ErrorBoundary.renderChecked key fallback state body

/-- Checked `ErrorBoundary` with automatic recovery when `resetKey` changes. -/
def errorBoundaryRecoverable (key : String) (fallback : ViewApi.SubtreeError → StyledView E F)
    (state : ViewApi.ErrorBoundaryState) (resetKey : String)
    (body : Except ViewApi.SubtreeError (StyledView E F)) :
    ViewApi.ErrorBoundaryState × StyledView E F :=
  let effectiveState : ViewApi.ErrorBoundaryState :=
    match state with
    | .faulted err => if err.resetKey == resetKey then .faulted err else .healthy
    | .healthy => .healthy
  match effectiveState with
  | .faulted err => (.faulted err, fallback err)
  | .healthy =>
      match body with
      | .ok view => (.healthy, view)
      | .error err =>
          let tagged := { err with boundaryKey := key, resetKey := resetKey }
          (.faulted tagged, fallback tagged)

theorem errorBoundary_preserves_valid (key : String)
    (fallback : ViewApi.SubtreeError → StyledView E F)
    (state : ViewApi.ErrorBoundaryState)
    (body : Except ViewApi.SubtreeError (StyledView E F)) :
    (errorBoundary key fallback state body).2.tree.valid = true :=
  (errorBoundary key fallback state body).2.valid

/-- Construct an `<a href>` anchor element with typed `LinkProps`, children, and optional event bindings. -/
def link (attrs : Attrs) (props : ViewApi.LinkProps) (slots : List (List (Child E F)))
    (bindings : ViewApi.ElementBindings E := .ofList []) (label : String := "")
    (enabled : Bool := true) : StyledView E F :=
  element attrs { content := .link props, label, enabled, bindings } slots

/-- Construct a `<select>` dropdown element with typed `SelectProps`, option children, and event bindings. -/
def select (attrs : Attrs) (props : ViewApi.SelectProps) (slots : List (List (Child E F)))
    (bindings : ViewApi.ElementBindings E := .ofList []) (label : String := "")
    (enabled : Bool := true) : StyledView E F :=
  element attrs { content := .select props, label, enabled, bindings } slots

/-- Construct an `<option>` element inside a `<select>` or `<optgroup>`. -/
def option (attrs : Attrs) (props : ViewApi.OptionProps) (slots : List (List (Child E F)))
    (label : String := "") : StyledView E F :=
  element attrs { content := .option props, label, enabled := !props.disabled } slots

/-- Construct an `<optgroup>` grouping `<option>` elements inside a `<select>`. -/
def optgroup (attrs : Attrs) (props : ViewApi.OptGroupProps) (slots : List (List (Child E F))) : StyledView E F :=
  element attrs { content := .optgroup props, label := props.label, enabled := !props.disabled } slots

/-- Construct a `<label>` element optionally associated with a control via `props.htmlFor`. -/
def labelEl (attrs : Attrs) (props : ViewApi.LabelProps) (slots : List (List (Child E F))) : StyledView E F :=
  element attrs { content := .label props } slots

/-- Construct a `<form>` element supporting `.submit` event bindings and `FormProps`. -/
def form (attrs : Attrs) (props : ViewApi.FormProps) (slots : List (List (Child E F)))
    (bindings : ViewApi.ElementBindings E := .ofList []) (label : String := "") : StyledView E F :=
  element attrs { content := .form props, label, bindings } slots

/-- Construct a `<dialog>` element controlled by `props.isOpen` / `props.modal` and `.close` bindings. -/
def dialog (attrs : Attrs) (props : ViewApi.DialogProps) (slots : List (List (Child E F)))
    (bindings : ViewApi.ElementBindings E := .ofList []) (label : String := "") : StyledView E F :=
  element attrs { content := .dialog props, label, bindings } slots

/-- Construct an `<hr />` horizontal rule leaf element. -/
def hr (attrs : Attrs := {}) : StyledView E F :=
  element attrs { content := .hr } []

/-- Static alias of `button` emitted by the `.lp` compiler. -/
def buttonStatic := @button
/-- Static alias of `input` emitted by the `.lp` compiler. -/
def inputStatic := @input

theorem buttonStatic_eq_button (attrs : Attrs) (label : String) (press : E) (enabled : Bool) :
    (buttonStatic attrs label press enabled : StyledView E F) = button attrs label press enabled := rfl

theorem inputStatic_eq_input (attrs : Attrs) (props : ViewApi.ElementInput F) (label : String) (enabled : Bool) :
    (inputStatic attrs props label enabled : StyledView E F) = input attrs props label enabled := rfl

/-- Raster and animated images have semantic properties, independently of CSS. -/
def img (src : String) (attrs : Attrs := {}) (alt : String := "")
    (fit : ViewApi.ImageFit := .contain) (width : Option String := none) (height : Option String := none)
    (loading : ViewApi.ImageLoading := .eager) : StyledView E F :=
  element attrs { content := .image { src, alt, fit, width, height, loading } } []

/-- A registered native view receives portable typed properties and ordinary fallback children. -/
def nativeView (viewType : String) (attrs : Attrs := {})
    (props : List (String × ViewApi.NativeValue) := [])
    (fallback : List (List (Child E F)) := []) : StyledView E F :=
  element attrs { content := .nativeView { viewType, properties := props } } fallback

/-- Only present typed SVG properties are serialized. -/
def svgProperties (xs : List (ViewApi.SvgAttribute × Option String)) : List (ViewApi.SvgAttribute × String) :=
  xs.filterMap fun (name, value) => value.map (name, ·)

/-- Build typed SVG attributes for an `<svg>` root element. -/
def svgRootProperties (viewBox : String) (fill stroke strokeWidth : Option String) : List (ViewApi.SvgAttribute × String) :=
  svgProperties [(.viewBox, some viewBox), (.fill, fill), (.stroke, stroke), (.strokeWidth, strokeWidth)]

/-- Build typed SVG attributes for a `<path>` element. -/
def svgPathProperties (d : String) (fill stroke strokeWidth : Option String) : List (ViewApi.SvgAttribute × String) :=
  svgProperties [(.d, some d), (.fill, fill), (.stroke, stroke), (.strokeWidth, strokeWidth)]

/-- Build typed SVG attributes for a `<circle>` element. -/
def svgCircleProperties (cx cy r : String) (fill stroke strokeWidth : Option String) : List (ViewApi.SvgAttribute × String) :=
  svgProperties [(.cx, some cx), (.cy, some cy), (.r, some r), (.fill, fill), (.stroke, stroke), (.strokeWidth, strokeWidth)]

/-- Build typed SVG attributes for a `<rect>` element. -/
def svgRectProperties (x y w h : String) (rx fill stroke strokeWidth : Option String) : List (ViewApi.SvgAttribute × String) :=
  svgProperties [(.x, some x), (.y, some y), (.width, some w), (.height, some h), (.rx, rx),
    (.fill, fill), (.stroke, stroke), (.strokeWidth, strokeWidth)]

/-- SVG roots and shapes share the ordinary typed element and child model. -/
def svg (attrs : Attrs) (slots : List (List (Child E F))) (viewBox : String := "0 0 24 24")
    (fill stroke strokeWidth : Option String := none) : StyledView E F :=
  element attrs { content := .svg { kind := .svg, attributes := svgRootProperties viewBox fill stroke strokeWidth } } slots

/-- Construct an SVG `<path>` shape element. -/
def svgPath (attrs : Attrs) (d : String) (fill stroke strokeWidth : Option String := none) : StyledView E F :=
  element attrs { content := .svg { kind := .path, attributes := svgPathProperties d fill stroke strokeWidth } } []

/-- Construct an SVG `<circle>` shape element. -/
def svgCircle (attrs : Attrs) (cx cy r : String) (fill stroke strokeWidth : Option String := none) : StyledView E F :=
  element attrs { content := .svg { kind := .circle, attributes := svgCircleProperties cx cy r fill stroke strokeWidth } } []

/-- Construct an SVG `<rect>` shape element. -/
def svgRect (attrs : Attrs) (x y w h : String) (rx fill stroke strokeWidth : Option String := none) : StyledView E F :=
  element attrs { content := .svg { kind := .rect, attributes := svgRectProperties x y w h rx fill stroke strokeWidth } } []

/-- Exact semantic-property and child preservation, with no string-keyed presentation tunnel. -/
theorem svg_eq (attrs : Attrs) (slots : List (List (Child E F))) (viewBox : String)
    (fill stroke strokeWidth : Option String) :
    svg attrs slots viewBox fill stroke strokeWidth =
      element attrs { content := .svg { kind := .svg, attributes := svgRootProperties viewBox fill stroke strokeWidth } } slots := rfl

theorem svgPath_eq (attrs : Attrs) (d : String) (fill stroke strokeWidth : Option String) :
    (svgPath attrs d fill stroke strokeWidth : StyledView E F) =
      element attrs { content := .svg { kind := .path, attributes := svgPathProperties d fill stroke strokeWidth } } [] := rfl

theorem svgCircle_eq (attrs : Attrs) (cx cy r : String) (fill stroke strokeWidth : Option String) :
    (svgCircle attrs cx cy r fill stroke strokeWidth : StyledView E F) =
      element attrs { content := .svg { kind := .circle, attributes := svgCircleProperties cx cy r fill stroke strokeWidth } } [] := rfl

theorem svgRect_eq (attrs : Attrs) (x y w h : String) (rx fill stroke strokeWidth : Option String) :
    (svgRect attrs x y w h rx fill stroke strokeWidth : StyledView E F) =
      element attrs { content := .svg { kind := .rect, attributes := svgRectProperties x y w h rx fill stroke strokeWidth } } [] := rfl

namespace StyledView
/-- Alias of `LakeportStyle.svg`. -/
abbrev svg (attrs : Attrs) (slots : List (List (Child E F))) (viewBox : String := "0 0 24 24")
    (fill stroke strokeWidth : Option String := none) : StyledView E F :=
  LakeportStyle.svg attrs slots viewBox fill stroke strokeWidth
/-- Alias of `LakeportStyle.svgPath`. -/
abbrev svgPath (attrs : Attrs) (d : String) (fill stroke strokeWidth : Option String := none) : StyledView E F :=
  LakeportStyle.svgPath attrs d fill stroke strokeWidth
/-- Alias of `LakeportStyle.svgCircle`. -/
abbrev svgCircle (attrs : Attrs) (cx cy r : String) (fill stroke strokeWidth : Option String := none) :
    StyledView E F :=
  LakeportStyle.svgCircle attrs cx cy r fill stroke strokeWidth
/-- Alias of `LakeportStyle.svgRect`. -/
abbrev svgRect (attrs : Attrs) (x y w h : String) (rx fill stroke strokeWidth : Option String := none) :
    StyledView E F :=
  LakeportStyle.svgRect attrs x y w h rx fill stroke strokeWidth
end StyledView

/-- Transitional accessor for downstream consumers; no lowering occurs. -/
def eraseView (ev : E → E') (fv : F → F') (v : StyledView E F) : ViewApi.View E' F' :=
  (v.map ev fv).tree

/-- Map event handlers and field identifiers on a `StyledView`, preserving validity. -/
def check (ev : E → E') (fv : F → F') (v : StyledView E F) : ViewApi.CheckedView E' F' := v.map ev fv
@[simp] theorem check_tree (ev : E → E') (fv : F → F') (v : StyledView E F) :
    (check ev fv v).tree = v.tree.map ev fv := rfl

theorem eraseView_valid (ev : E → E') (fv : F → F') (v : StyledView E F) :
    (eraseView ev fv v).valid = true := (v.map ev fv).valid

end LakeportStyle
