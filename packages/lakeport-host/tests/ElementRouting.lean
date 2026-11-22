import LakeportHost.Renderer.Routing
open Lakeport Lakeport.Host Lakeport.Host.Renderer ViewApi

private def clickable : ElementProps Nat Nat :=
  { content := .container .div, bindings := .ofList [⟨.click, 7⟩] }
private def editable : ElementProps Nat Nat :=
  { content := .input {value := "old", field := 9, error := none} }
example : routeNode (.element clickable) .click "" = .ok (.press 7) := by rfl
example : routeNode (.element {clickable with enabled := false}) .click "" =
    .error .disabled := by rfl
example : routeNode (.element editable) .input "new" = .ok (.edit 9 "new") := by rfl
example : routeNode (.element editable) .compositionStart "new" = .ok (.edit 9 "new") := by rfl
example : routeNode (.element editable) .compositionUpdate "new" = .ok (.edit 9 "new") := by rfl
example : routeNode (.element editable) .compositionEnd "new" = .ok (.edit 9 "new") := by rfl
example : routeNode (.element {editable with enabled := false}) .input "new" =
    .error .disabled := by rfl
example : routeNode (.element editable) .click "" = .error .wrongKind := by rfl
#print axioms route_source
#print axioms route_press_lower_source
#print axioms route_edit_lower_source
