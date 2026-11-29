import Init

/-! Complete first-order node presentation, owned by the semantic Core.
The element transport migration will carry these values without a separate style patch stream. -/
namespace ViewApi

/-- First-order presentation attributes (`className`, CSS custom properties, `data-*` attributes) attached to a node. -/
structure Presentation where
  /-- Space-separated CSS class list. -/
  className : String := ""
  /-- CSS custom properties (`--name`, value) applied to the node. -/
  styleVars : List (String × String) := []
  /-- HTML `data-*` attributes (`name` without `data-` prefix, value). -/
  dataAttrs : List (String × String) := []
  deriving Repr, DecidableEq, Inhabited

/-- Application-defined drag payload identifier attached to a draggable node. -/
structure DragSourceId where
  /-- Numeric drag source payload ID delivered in drag-and-drop named messages. -/
  value : Nat
  deriving Repr, DecidableEq

/-- Application-defined drop target identifier attached to a drop-zone node. -/
structure DropZoneId where
  /-- Numeric drop zone ID delivered in drag-and-drop named messages. -/
  value : Nat
  deriving Repr, DecidableEq

/-- Legacy flat wire tag kind (`0 .. 14`) used by `NodeStyle`. -/
inductive TagKind where
  | div | span | header | «section» | main | aside | footer | nav
  | h1 | h2 | h3 | p | button | input | textarea
  deriving Repr, DecidableEq, Inhabited

namespace TagKind

/-- Wire byte: `0=div … 14=textarea`. -/
def code : TagKind → UInt8
  | .div => 0 | .span => 1 | .header => 2 | .«section» => 3 | .main => 4 | .aside => 5
  | .footer => 6 | .nav => 7 | .h1 => 8 | .h2 => 9 | .h3 => 10 | .p => 11
  | .button => 12 | .input => 13 | .textarea => 14

/-- Decode a wire tag byte (`0 .. 14`) into a `TagKind`. -/
def ofCode? (b : UInt8) : Option TagKind :=
  match b.toNat with
  | 0 => some .div | 1 => some .span | 2 => some .header | 3 => some .«section»
  | 4 => some .main | 5 => some .aside | 6 => some .footer | 7 => some .nav
  | 8 => some .h1 | 9 => some .h2 | 10 => some .h3 | 11 => some .p
  | 12 => some .button | 13 => some .input | 14 => some .textarea
  | _ => none

/-- Tags whose all-text content collapses into one styled text node. -/
def isTextTag : TagKind → Bool
  | .span | .h1 | .h2 | .h3 | .p => true
  | _ => false

theorem ofCode_code (t : TagKind) : ofCode? t.code = some t := by cases t <;> rfl
theorem code_le (t : TagKind) : t.code.toNat ≤ 14 := by cases t <;> decide
theorem code_injective (s t : TagKind) (h : s.code = t.code) : s = t := by
  have hs := ofCode_code s
  rw [h, ofCode_code t] at hs
  exact (Option.some.inj hs).symm

end TagKind

/-- Authored presentation. Resource and platform admission must preserve or explicitly refuse each value. -/
structure NodeStyle where
  tag : TagKind
  className : String := ""
  placeholder : String := ""
  styleVars : List (String × String) := []
  dataAttrs : List (String × String) := []
  draggable : Option Nat := none
  dropZone : Option Nat := none
  multiline : Bool := false
  deriving Repr, DecidableEq, Inhabited

end ViewApi
