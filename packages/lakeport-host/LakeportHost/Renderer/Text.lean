import LakeportHost.Renderer.Target

namespace Lakeport.Host.Renderer

/-- The marker changes only after an applicable canonical element value write to this live node. -/
structure TextStamp where
  epoch : Lakeport.Epoch
  nodeId : NodeId
  compSeq : Nat
  writeMarker : Nat
  deriving Repr, DecidableEq

structure TextRecord where
  nodeId : NodeId
  lastReported : String
  diverge : Option String
  composing : Bool
  compSeq : Nat
  writeMarker : Nat
  reportedAt : Option TextStamp
  deriving Repr, DecidableEq

def TextRecord.stamp (epoch : Lakeport.Epoch) (r : TextRecord) : TextStamp :=
  ⟨epoch, r.nodeId, r.compSeq, r.writeMarker⟩

/-- Accepted means accepted by the protocol, including a domain NoCommit. -/
def TextRecord.acceptCapture (epoch : Lakeport.Epoch) (committed captured : String)
    (r : TextRecord) : TextRecord :=
  { r with lastReported := captured
           diverge := if captured == committed then none else some captured
           reportedAt := some (r.stamp epoch) }

def TextRecord.shouldDispatch (epoch : Lakeport.Epoch) (captured : String)
    (r : TextRecord) : Bool :=
  captured != r.lastReported || r.reportedAt != some (r.stamp epoch)

/-- A candidate is immutable until the entire reply passes the capacity gate. -/
def stageText (old candidate : TextRecord) (fits : Bool) : TextRecord :=
  if fits then candidate else old

def TextRecord.valueWritten (r : TextRecord) : TextRecord :=
  {r with writeMarker := r.writeMarker + 1, diverge := none}

/-- Normalize the physical old value against the new committed baseline. -/
def TextRecord.rebase (oldCommitted newCommitted : String) (r : TextRecord) : TextRecord :=
  let physical := r.diverge.getD oldCommitted
  {r with diverge := if physical == newCommitted then none else some physical}

def TextRecord.startComposition (r : TextRecord) : TextRecord :=
  {r with composing := true, compSeq := r.compSeq + 1}

/-- Start checks the old duplicate context, then records the full live value in
    a fresh composition context. The caller stages this pair behind admission. -/
def TextRecord.startCapture (epoch : Lakeport.Epoch)
    (committed captured : String) (r : TextRecord) : Bool × TextRecord :=
  (r.shouldDispatch epoch captured,
    (r.startComposition).acceptCapture epoch committed captured)

def TextRecord.endComposition (committed captured : String)
    (epoch : Lakeport.Epoch) (r : TextRecord) : TextRecord :=
  let ended := {r with composing := false}
  if ended.shouldDispatch epoch captured then ended.acceptCapture epoch committed captured
  else {ended with diverge := if captured == committed then none else some captured}

/-- Observed OLD and effective NEW touch live input nodes only. -/
def findText? (records : List TextRecord) (id : NodeId) : Option TextRecord :=
  records.find? (fun r => r.nodeId == id)

def observedInputValue (records : List TextRecord) (id : NodeId)
    (committed : String) : String :=
  match findText? records id with
  | none => committed
  | some r => r.diverge.getD committed

def effectiveInputValue (records : List TextRecord) (id : NodeId)
    (committed : String) : String :=
  match findText? records id with
  | some r => if r.composing then r.lastReported else committed
  | none => committed

def observedNode (records : List TextRecord) (a : NodeId × Segment × TargetNode E F) :
    NodeId × Segment × TargetNode E F :=
  (a.1, a.2.1, a.2.2.mapInputValue (observedInputValue records a.1))

def effectiveNode (records : List TextRecord) (a : NodeId × Segment × TargetNode E F) :
    NodeId × Segment × TargetNode E F :=
  (a.1, a.2.1, a.2.2.mapInputValue (effectiveInputValue records a.1))

def observedOld (records : List TextRecord) (m : Mounted E F) : Mounted E F :=
  m.map (observedNode records)

def effectiveNew (records : List TextRecord) (m : Mounted E F) : Mounted E F :=
  m.map (effectiveNode records)

def needsValueWrite (oldValue newValue : String) (composing : Bool) : Bool :=
  !composing && oldValue != newValue

theorem observedOld_preserves_ids (records : List TextRecord) (m : Mounted E F) :
    (observedOld records m).labels.map (fun a => a.1) = m.labels.map (fun a => a.1) := by
  simp only [observedOld, Forest.labels_map, List.map_map]
  apply List.map_congr_left
  intro a _
  obtain ⟨id, seg, node⟩ := a
  cases node <;> rfl

theorem effectiveNew_preserves_ids (records : List TextRecord) (m : Mounted E F) :
    (effectiveNew records m).labels.map (fun a => a.1) = m.labels.map (fun a => a.1) := by
  simp only [effectiveNew, Forest.labels_map, List.map_map]
  apply List.map_congr_left
  intro a _
  obtain ⟨id, seg, node⟩ := a
  cases node <;> rfl

theorem no_write_composing (oldValue newValue : String) :
    needsValueWrite oldValue newValue true = false := by simp [needsValueWrite]

theorem echo_zero_writes (v : String) : needsValueWrite v v false = false := by
  simp [needsValueWrite]

theorem changed_one_write (oldValue newValue : String) (h : oldValue ≠ newValue) :
    needsValueWrite oldValue newValue false = true := by
  simp [needsValueWrite, h]

theorem rejected_candidate_preserves_stamp (old candidate : TextRecord) :
    (stageText old candidate false).reportedAt = old.reportedAt ∧
    (stageText old candidate false).writeMarker = old.writeMarker := by
  simp [stageText]

theorem accepted_capture_preserves_reported_value (epoch : Lakeport.Epoch)
    (committed captured : String) (r : TextRecord) :
    (r.acceptCapture epoch committed captured).lastReported = captured := rfl

theorem rebase_preserves_reported_value (oldCommitted newCommitted : String)
    (r : TextRecord) :
    (r.rebase oldCommitted newCommitted).lastReported = r.lastReported := rfl

theorem rebase_preserves_observed_value (oldCommitted newCommitted : String)
    (r : TextRecord) :
    (r.rebase oldCommitted newCommitted).diverge.getD newCommitted =
      r.diverge.getD oldCommitted := by
  simp only [TextRecord.rebase]
  split <;> simp_all

theorem composing_rebase_invariant (oldCommitted newCommitted : String)
    (r : TextRecord) (h : r.diverge.getD oldCommitted = r.lastReported) :
    (r.rebase oldCommitted newCommitted).diverge.getD newCommitted =
      (r.rebase oldCommitted newCommitted).lastReported := by
  rw [rebase_preserves_observed_value, rebase_preserves_reported_value]
  exact h

theorem value_write_invalidates_equal_report (epoch : Lakeport.Epoch)
    (committed captured : String) (r : TextRecord) :
    ((r.acceptCapture epoch committed captured).valueWritten).shouldDispatch epoch captured = true := by
  simp [TextRecord.shouldDispatch, TextRecord.acceptCapture, TextRecord.valueWritten,
    TextRecord.stamp]

theorem accepted_capture_dedups_equal (epoch : Lakeport.Epoch)
    (committed captured : String) (r : TextRecord) :
    (r.acceptCapture epoch committed captured).shouldDispatch epoch captured = false := by
  simp [TextRecord.shouldDispatch, TextRecord.acceptCapture, TextRecord.stamp]

theorem start_capture_decides_old_context (epoch : Lakeport.Epoch)
    (committed captured : String) (r : TextRecord) :
    (r.startCapture epoch committed captured).1 = r.shouldDispatch epoch captured := rfl

theorem start_capture_invariant (epoch : Lakeport.Epoch)
    (committed captured : String) (r : TextRecord) :
    (r.startCapture epoch committed captured).2.composing = true ∧
    (r.startCapture epoch committed captured).2.diverge.getD committed = captured := by
  simp [TextRecord.startCapture, TextRecord.startComposition,
    TextRecord.acceptCapture]
  split <;> simp_all

end Lakeport.Host.Renderer
