import LakeportHost.Renderer.TextInvariant
open Lakeport.Host Lakeport.Host.Renderer
namespace GenericTextRegression
private def epoch : Lakeport.Epoch := ⟨1,2,3⟩
private def id : NodeId := (nextNodeId {epoch := epoch, capacity := 4}).get (by decide)
private def props (enabled := true) : ViewApi.ElementProps Nat Nat :=
  {content := .input {value := "old", field := 23, error := (some "validation")}, label := "Name", enabled,
   bindings := .ofList [⟨.focus, 17⟩, ⟨.keyDown, 19⟩]}
private def mount (enabled := true) : Mounted Nat Nat :=
  .node (id, .keyed ⟨7,11,13⟩, .element (props enabled)) .nil .nil
private def record := freshTextRecord id "old"
private def envelope (kind : Protocol.EventKind) (seq : Nat) (text : String) : Protocol.Envelope :=
  ⟨epoch, 1, 1, id, kind, seq, text, .captured⟩
private def capture (records : List TextRecord) (kind : Protocol.EventKind) (seq : Nat)
    (text : String) := admitCapture (mount true) epoch .idle 1 1 records (envelope kind seq text)
def main : IO Unit := do
  let check (name : String) (ok : Bool) : IO Unit := do
    unless ok do throw (IO.userError name)
    IO.println s!"PASS {name}"
  check "exact generic inventory" (inputLabels (mount true) == [(id, "old")])
  match capture [record] .input 0 "λ日本🙂" with
  | .error _ => throw (IO.userError "generic capture")
  | .ok a =>
    -- The typed route edits the actual field selected by the mounted node.
    let app := fun field text => if field == 23 then text else "old"
    check "generic capture edits app field" (match a.route with
      | some (.edit field text) => app field text == "λ日本🙂"
      | _ => false)
    check "duplicate suppression" (match capture a.records .input 0 "λ日本🙂" with
      | .ok b => b.route == none
      | _ => false)
  check "disabled" (match admitCapture (mount false) epoch .idle 1 1 [record]
    (envelope .input 0 "x") with | .error .disabled => true | _ => false)
  check "stale" (match admitCapture (mount true) epoch .idle 2 2 [record]
    (envelope .input 0 "x") with | .error .oldValueGeneration => true | _ => false)
  let dead := {envelope .input 0 "x" with nodeId :=
    (nextNodeId {epoch := epoch, nextId := 1, capacity := 4}).get (by decide)}
  check "retired identity refused" (match admitCapture (mount true) epoch .idle 1 1 [record] dead with
    | .error .deadTarget => true | _ => false)
  let reported := record.acceptCapture epoch "old" "λ"
  let write := Op.setElement id ((props true).map (fun _ => ()) (fun _ => ())) (.write "old")
  check "generic writes advance generation guard" (hasValueWrite [write])
  check "generic writes invalidate duplicate stamp"
    ((applyValueWrites [reported] [write]).all (fun r => r.shouldDispatch epoch "λ"))
  match capture [record] .compositionStart 1 "に" with
  | .error _ => throw (IO.userError "start")
  | .ok a =>
    match capture a.records .compositionUpdate 1 "日本🙂" with
    | .error _ => throw (IO.userError "update")
    | .ok b =>
      let next : Mounted Nat Nat := .node
        (id, .keyed ⟨7,11,13⟩, .element {(props true) with content := .input {value := "server", field := 23, error := (some "validation")}}) .nil .nil
      let rebased := rebuiltTextRecords (mount true) next b.records
      check "composition and divergence survive commit"
        ((findText? rebased id).any (fun r => r.composing &&
          r.lastReported == "日本🙂" && r.diverge.getD "server" == "日本🙂"))
      let effective := effectiveNew rebased next
      check "effective composition preserves full props"
        (match effective with
        | .node (_, _, .element p) _ _ =>
          p == {(props true) with content := .input {value := "日本🙂", field := 23, error := (some "validation")}}
        | _ => false)
      check "unicode composition end" (match capture b.records .compositionEnd 1 "日本🙂" with
        | .ok c => c.route == none && c.records.all (fun r => !r.composing)
        | _ => false)
      check "capacity refusal retains exact record" (stageText record
        ((findText? b.records id).getD record) false == record)

end GenericTextRegression
def main := GenericTextRegression.main
