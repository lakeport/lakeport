import LakeportHost.Renderer.Routing
import LakeportHost.Renderer.Text

open Lakeport.Host Lakeport.Host.Renderer

private def epoch0 : Lakeport.Epoch := ⟨0, 0, 0⟩
private def id0 : NodeId :=
  (nextNodeId { epoch := epoch0, capacity := 2 }).get (by decide)
private def id1 : NodeId :=
  (nextNodeId { epoch := epoch0, nextId := 1, capacity := 2 }).get (by decide)

private def mount : Mounted Nat Nat :=
  .node (id0, .position 0, .element {content := .button, label := "send", enabled := true, bindings := .ofList [⟨.click, 17⟩]}) .nil
    (.node (id1, .position 1, .element {content := .input {value := "old", field := 23}, label := "name", enabled := true}) .nil .nil)

example : route mount id0 .click "" = .ok (.press 17) := by rfl
example : route mount id1 .input "raw" = .ok (.edit 23 "raw") := by rfl
example : route mount id1 .compositionStart "raw" = .ok (.edit 23 "raw") := by rfl
example : route mount id0 .input "raw" = .error .wrongKind := by rfl
example : route mount id1 .click "" = .error .wrongKind := by rfl
example : route (.nil : Mounted Nat Nat) id0 .click "" = .error .deadTarget := by rfl
example : route (.node (id0, .position 0, .element {content := .button, label := "send", enabled := false, bindings := .ofList [⟨.click, 17⟩]}) .nil .nil :
    Mounted Nat Nat) id0 .click "" = .error .disabled := by rfl

private def base : TextRecord :=
  ⟨id1, "", none, false, 0, 0, none⟩
private def raw : TextRecord := base.acceptCapture epoch0 "old" "raw"

/-- Accepted echo, denial correction, transform correction, and programmatic change. -/
example : needsValueWrite (observedInputValue [raw] id1 "old") "raw" false = false := by decide
example : needsValueWrite (observedInputValue [raw] id1 "old") "old" false = true := by decide
example : needsValueWrite (observedInputValue [raw] id1 "old") "RAW" false = true := by decide
example : needsValueWrite "a" "x" false = true := by decide
example : needsValueWrite "raw" "old" true = false := by decide

/-- Presentation correction to this node makes a fresh equal raw capture dispatch. -/
example : raw.shouldDispatch epoch0 "raw" = false := by decide
example : raw.valueWritten.shouldDispatch epoch0 "raw" = true := by decide
example : raw.valueWritten.lastReported = "raw" := by decide
/-- A later commit rebases the corrected physical value, not stale lastReported. -/
example : (raw.valueWritten.rebase "RAW" "RAW").diverge = none := by decide
example : (raw.valueWritten.rebase "RAW" "RAW").lastReported = "raw" := by decide
/-- A generation or other-node write cannot invalidate this node's stamp. -/
example : raw.shouldDispatch epoch0 "raw" = false := by decide
private def otherInput : TextRecord := {base with nodeId := id0}
example : ((findText? [otherInput.valueWritten, raw] id1).getD base).shouldDispatch
    epoch0 "raw" = false := by decide
example : (stageText raw raw.valueWritten false).shouldDispatch epoch0 "raw" = false := by decide

/-- Start evaluates old context, then records a fresh composition stamp. -/
example : (raw.startCapture epoch0 "old" "raw").1 = false := by decide
example : (raw.valueWritten.startCapture epoch0 "RAW" "raw").1 = true := by decide
example : (raw.valueWritten.startCapture epoch0 "RAW" "RAW").1 = true := by decide
example : (base.startCapture epoch0 "old" "new").1 = true := by decide
example : (base.startCapture epoch0 "old" "new").2.shouldDispatch epoch0 "new" = false := by decide
example : (stageText raw (raw.startCapture epoch0 "old" "new").2 false).compSeq =
    raw.compSeq := by decide

private def composing : TextRecord := (base.startComposition).acceptCapture epoch0 "old" "raw"
example : composing.shouldDispatch epoch0 "raw" = false := by decide
example : composing.shouldDispatch epoch0 "raw!" = true := by decide
/-- An equal end clears composition and leaves the denied domain value to correct. -/
example : (composing.endComposition "old" "raw" epoch0).composing = false := by decide
example : needsValueWrite
    (observedInputValue [composing.endComposition "old" "raw" epoch0] id1 "old")
    (effectiveInputValue [composing.endComposition "old" "raw" epoch0] id1 "old")
    false = true := by decide
example : (composing.endComposition "old" "raw!" epoch0).lastReported = "raw!" := by decide
example : (composing.endComposition "old" "raw!" epoch0).shouldDispatch epoch0 "raw!" = false := by decide

#print axioms Lakeport.Host.Renderer.findMounted?_sound
#print axioms Lakeport.Host.Renderer.route_press_source
#print axioms Lakeport.Host.Renderer.route_edit_source
#print axioms Lakeport.Host.Renderer.route_live_click
#print axioms Lakeport.Host.Renderer.route_disabled_click
#print axioms Lakeport.Host.Renderer.route_dead
#print axioms Lakeport.Host.Renderer.route_dead
#print axioms Lakeport.Host.Renderer.route_rejection_state_free
#print axioms Lakeport.Host.Renderer.route_source_in_committed_target
#print axioms Lakeport.Host.Renderer.mounted_label_in_target
#print axioms Lakeport.Host.Renderer.route_press_lower_source
#print axioms Lakeport.Host.Renderer.route_edit_lower_source
#print axioms Lakeport.Host.Renderer.observedOld_preserves_ids
#print axioms Lakeport.Host.Renderer.effectiveNew_preserves_ids
#print axioms Lakeport.Host.Renderer.no_write_composing
#print axioms Lakeport.Host.Renderer.echo_zero_writes
#print axioms Lakeport.Host.Renderer.changed_one_write
#print axioms Lakeport.Host.Renderer.rejected_candidate_preserves_stamp
#print axioms Lakeport.Host.Renderer.accepted_capture_preserves_reported_value
#print axioms Lakeport.Host.Renderer.rebase_preserves_reported_value
#print axioms Lakeport.Host.Renderer.rebase_preserves_observed_value
#print axioms Lakeport.Host.Renderer.composing_rebase_invariant
#print axioms Lakeport.Host.Renderer.value_write_invalidates_equal_report
#print axioms Lakeport.Host.Renderer.accepted_capture_dedups_equal
#print axioms Lakeport.Host.Renderer.start_capture_decides_old_context
#print axioms Lakeport.Host.Renderer.start_capture_invariant
