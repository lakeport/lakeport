import LakeportStyle.Memo
open LakeportStyle
/-! ## Typed SVG properties and presentation separation -/

def styleOf (v : StyledView Unit Unit) : Option ViewApi.Presentation :=
  match v.tree with | .element p _ => some p.presentation | _ => none

def svgOf (v : StyledView Unit Unit) : Option ViewApi.SvgProps :=
  match v.tree with | .element { content := .svg props, .. } _ => some props | _ => none

#guard (styleOf (svg {} [])).map (·.dataAttrs) == some []
#guard (svgOf (svg {} [])).map (·.attributes) == some [(.viewBox, "0 0 24 24")]
#guard (styleOf (svg { dataAttrs := [("role", "img")] } [])).map (·.dataAttrs) == some [("role", "img")]
#guard (svgOf (svg {} [] "0 0 16 16" (some "none") (some "currentColor") (some "2"))).map (·.attributes) ==
  some [(.viewBox, "0 0 16 16"), (.fill, "none"), (.stroke, "currentColor"), (.strokeWidth, "2")]
#guard match (svg {} [child (svgPath {} "M0 0L1 1"), child (svgCircle {} "12" "12" "10")] : StyledView Unit Unit).tree with
  | .element _ [(i0, _), (i1, _)] => i0 == .keyed ⟨0, 0, 0⟩ && i1 == .keyed ⟨0, 1, 0⟩ | _ => false
#guard (svgOf (svgPath {} "M0 0L1 1")).map (·.kind) == some .path
#guard (svgOf (svgPath {} "M0 0" (fill := some "none") (strokeWidth := some "1.5"))).map (·.attributes) ==
  some [(.d, "M0 0"), (.fill, "none"), (.strokeWidth, "1.5")]
#guard (svgOf (svgCircle {} "12" "12" "10" (some "#fff") (some "#000") (some "2"))).map (·.attributes) ==
  some [(.cx, "12"), (.cy, "12"), (.r, "10"), (.fill, "#fff"), (.stroke, "#000"), (.strokeWidth, "2")]
#guard (svgOf (svgRect {} "1" "2" "20" "10" (some "3") (stroke := some "blue"))).map (·.attributes) ==
  some [(.x, "1"), (.y, "2"), (.width, "20"), (.height, "10"), (.rx, "3"), (.stroke, "blue")]

example : svgPathProperties "M0 0" none (some "red") none = [(.d, "M0 0"), (.stroke, "red")] := rfl
example : svgRootProperties "0 0 24 24" none none none = [(.viewBox, "0 0 24 24")] := rfl
example : svgRectProperties "0" "0" "4" "4" (some "1") none none none =
    [(.x, "0"), (.y, "0"), (.width, "4"), (.height, "4"), (.rx, "1")] := rfl
example : (StyledView.svgPath {} "M0 0" : StyledView Unit Unit) = svgPath {} "M0 0" := rfl
example (slots : List (List (Child Unit Unit))) : (svg {} slots : StyledView Unit Unit) =
    element {}
      { content := .svg { kind := .svg, attributes := [(.viewBox, "0 0 24 24")] } } slots := rfl
-- LPST contains user presentation only; semantic SVG content is in the element operation.
#guard (styleOf (svgPath {} "M")).map (fun s => s.dataAttrs.isEmpty) == some true

/-! ## Virtualized list window -/

open VirtualWindow in
#guard virtualSlice 1000 20 0 400 3 == (0, 23, 0, 977 * 20)
open VirtualWindow in
#guard virtualSlice 1000 20 1000 400 3 == (47, 73, 940, 927 * 20)
open VirtualWindow in
#guard virtualSlice 1000 20 1010 400 0 == (50, 71, 1000, 929 * 20)
open VirtualWindow in
#guard virtualSlice 10 20 1000 400 3 == (10, 10, 200, 0)
open VirtualWindow in
#guard virtualSlice 0 20 0 400 3 == (0, 0, 0, 0)
open VirtualWindow in
#guard virtualSlice 10 0 1000 400 3 == (0, 10, 0, 0)

example : VirtualWindow.virtualSlice 1000 20 1000 400 3 = (47, 73, 940, 18540) := by decide
example : (VirtualWindow.virtualSlice 1000 20 1000 400 3).2.2.1 +
    ((VirtualWindow.virtualSlice 1000 20 1000 400 3).2.1 - (VirtualWindow.virtualSlice 1000 20 1000 400 3).1) * 20 +
    (VirtualWindow.virtualSlice 1000 20 1000 400 3).2.2.2 = 1000 * 20 :=
  VirtualWindow.virtualSlice_conservation ..

/-! ## Axioms of the new headline theorems -/

#print axioms svg_eq
#print axioms svgPath_eq
#print axioms svgCircle_eq
#print axioms svgRect_eq
#print axioms VirtualWindow.virtualSlice_bounds
#print axioms VirtualWindow.virtualSlice_conservation
#print axioms VirtualWindow.virtualSlice_spec
#print axioms VirtualWindow.virtualSlice_covers

/-! ## Wave 3: `MemoCell`, `MemoKeyedList`, `dedupKeysFast`, `elStatic` & `KeyIndex.buildFast` -/

def memoSampleFn (n : Nat) : StyledView Unit Unit :=
  elStatic .div { className := ⟨["memo-row"]⟩ } [textChild s!"row-{n}"]

def memoCell0 := MemoCell.init memoSampleFn 42
#guard (memoCell0.refresh 42).input == 42
#guard (memoCell0.refresh 99).input == 99

def sampleKeyedRow (p : Nat × String) : StyledView Unit Unit :=
  elStatic .span { className := ⟨["chat-msg"]⟩ } [textChild p.2]

def memoList0 := MemoKeyedList.init Prod.fst sampleKeyedRow [(1, "hello"), (2, "world"), (3, "lean")]
def memoList1 := memoList0.refresh [(1, "hello"), (2, "updated"), (3, "lean"), (4, "appended")]
#guard memoList1.views.map (·.key) == [1, 2, 3, 4]

def mixedIds : List (ViewApi.Identity × Nat) :=
  [(⟨0, 0, 0⟩, 10), (⟨1, 1, 9⟩, 20), (⟨1, 1, 9⟩, 21), (⟨1, 1, 4⟩, 30), (⟨0, 2, 0⟩, 40), (⟨1, 1, 4⟩, 31)]
def monotonicIds : List (ViewApi.Identity × Nat) :=
  [(⟨0, 0, 0⟩, 1), (⟨1, 1, 10⟩, 2), (⟨1, 1, 11⟩, 3), (⟨0, 2, 0⟩, 4)]

#guard IdIndex.isStrictlyIncreasing monotonicIds == true
#guard IdIndex.isStrictlyIncreasing mixedIds == false
#guard dedupKeysFast monotonicIds == dedupKeys monotonicIds
#guard dedupKeysFast mixedIds == dedupKeys mixedIds

#print axioms MemoCell.refresh_hit
#print axioms MemoCell.refresh_get
#print axioms MemoKeyedList.refresh_views
#print axioms elStatic_eq_el
#print axioms buttonStatic_eq_button
#print axioms inputStatic_eq_input
#print axioms dedupKeysFast_eq_dedupKeys
