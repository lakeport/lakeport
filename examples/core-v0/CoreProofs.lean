import Lakeport.Core.Transition

namespace CoreProofs
open Lakeport ViewApi

def duplicate : View Nat Empty :=
  .group [.element {} [(.keyed ⟨7, 0, 1⟩, .text "a"), (.keyed ⟨7, 0, 1⟩, .text "b")]]
def view (s : Bool) : View Nat Empty :=
  if s then duplicate else .text "ok"
def proposed : Except String (Prepared Bool Nat) := .ok ⟨true, [41]⟩
def failed : Except String (Prepared Bool Nat) := .error "blocked"

example : duplicate.valid = false := by
  simp [duplicate, View.valid, View.group, ElementProps.valid, ElementContent.allowsChildren, View.group, ElementProps.valid, ElementContent.allowsChildren]
example : publishChecked view "invalid" false proposed =
    (⟨false, [], some "invalid"⟩ : Output Bool Nat String) := by
  simp [publishChecked, proposed, view, duplicate, View.valid, View.group, ElementProps.valid, ElementContent.allowsChildren, View.group, ElementProps.valid, ElementContent.allowsChildren]
example : publishChecked view "invalid" false failed =
    (⟨false, [], some "blocked"⟩ : Output Bool Nat String) := rfl
example : publishChecked view "invalid" true (.ok ⟨false, [3]⟩) =
    (⟨false, [3], none⟩ : Output Bool Nat String) := by
  simp [publishChecked, view, View.valid, View.group, ElementProps.valid, ElementContent.allowsChildren, View.group, ElementProps.valid, ElementContent.allowsChildren]
example : (checkView (view false)).isSome = true := by simp [checkView, view, View.valid, View.group, ElementProps.valid, ElementContent.allowsChildren, View.group, ElementProps.valid, ElementContent.allowsChildren]
example : (checkView duplicate).isSome = false := by
  simp [checkView, duplicate, View.valid, View.group, ElementProps.valid, ElementContent.allowsChildren, View.group, ElementProps.valid, ElementContent.allowsChildren]

def decode (raw : String) : Except String Nat :=
  if raw == "good" then .ok 2 else .error "decode"
def handle (_ : Bool) (_ : Nat) : Output Bool Nat String := ⟨true, [7], none⟩
example : receiveDecoded decode handle false "bad" =
    (⟨false, [], some (.inl "decode")⟩ : Output Bool Nat (Sum String String)) := rfl
example : receiveDecoded decode handle false "good" =
    (⟨true, [7], none⟩ : Output Bool Nat (Sum String String)) := rfl

end CoreProofs
