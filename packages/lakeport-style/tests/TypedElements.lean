import LakeportStyle.StyledView
open LakeportStyle ViewApi

private def key : Identity := ⟨1, 2, 3⟩
private def icon : StyledView Nat Nat := svgPath {} "M0 0L1 1"
private def save : StyledView Nat Nat := element {}
  { content := .button, bindings := .ofList [⟨.click, 7⟩] }
  [child icon, textChild "Save"]

#guard match save.tree with
  | .element props children => props.label == "Save" && children.length == 2 &&
      props.content == .button && props.bindings.values == [⟨.click, 7⟩]
  | _ => false

private def card : StyledView Nat Nat := element {}
  { bindings := .ofList [⟨.pointerDown, 10⟩, ⟨.keyDown, 11⟩, ⟨.focus, 12⟩, ⟨.scroll, 13⟩] }
  [textChild "Drag me"]

#guard (eraseView id id save).valid
#guard (eraseView id id card).valid
#guard match (input {} { value := "Russell", field := (4 : Nat) } "Name" false : StyledView Nat Nat).tree with
  | .element props [] => !props.enabled && props.presentation.dataAttrs.isEmpty
  | _ => false
#guard match (img "cat.png" {} "Cat" .cover : StyledView Nat Nat).tree with
  | .element props [] => props.content == .image { src := "cat.png", alt := "Cat", fit := .cover }
  | _ => false
#guard match (nativeView "dev.test.card" {} [("count", .integer 3)] [textChild "Fallback"] : StyledView Nat Nat).tree with
  | .element props [_] => props.content == .nativeView { viewType := "dev.test.card", properties := [("count", .integer 3)] }
  | _ => false

#guard (ElementBindings.check [⟨.click, (1 : Nat)⟩, ⟨.click, 2⟩]).isNone
private def invalidKeys : View Nat Nat := .element {} [(.keyed key, .text "one"), (.keyed key, .text "two")]
#guard invalidKeys.valid == false
#guard (checkView invalidKeys).isNone

example (p : ElementProps E F) (cs : List (ChildAddress × View E F)) (e : E → E') (f : F → F') :
    rootKeys ((View.element p cs).map e f) = cs.map Prod.fst := map_keys _ e f
example (p : ElementProps E F) (e : E → E') (f : F → F') :
    (p.map e f).enabled = p.enabled := ElementProps.map_enabled e f p
example (v : StyledView E F) (e : E → E') (f : F → F') :
    (eraseView e f v).valid = true := eraseView_valid e f v
#print axioms eraseView_valid
#print axioms ViewApi.map_keys

private def illegalImageChildren : View Nat Nat := .element
  { content := .image { src := "cat.png" } } [(.keyed key, .text "invalid")]
#guard illegalImageChildren.valid == false

#guard match (el .p {} [textChild "a", textChild "b"] : StyledView Nat Nat).tree with
  | .element p [] => p.content == .text .p "ab"
  | _ => false
#guard match (el .div {} [[], textChild "after"] : StyledView Nat Nat).tree with
  | .element _ [(k, .text "after")] => k == .keyed ⟨0, 1, 0⟩
  | _ => false
private def wide : Attrs := { dataAttrs := List.replicate 10000 ("n\x00😀", "v\x00😀"), draggable := some (2^32+7) }
#guard match (input wide { value := "v\x00😀", field := (4 : Nat), placeholder := "p\x00", mode := .multiline } : StyledView Nat Nat).tree with
  | .element p [] => p.presentation.dataAttrs.length == 10000 && p.draggable == some ⟨2^32+7⟩ &&
      p.content == .input { value := "v\x00😀", field := 4, placeholder := "p\x00", mode := .multiline }
  | _ => false
#guard ((View.element { content := .input { value := "", field := (0 : Nat) } } [(.keyed key, .text "illegal")] : View Nat Nat).valid == false)
/-- error: failed to synthesize
  ToClassList String

Hint: Additional diagnostic information may be available using the `set_option diagnostics true` command. -/
#guard_msgs in
#synth ToClassList String

/-- error: failed to synthesize
  ToChildren (List (StyledView Nat Nat)) Nat Nat

Hint: Additional diagnostic information may be available using the `set_option diagnostics true` command. -/
#guard_msgs in
#synth ToChildren (List (StyledView Nat Nat)) Nat Nat
