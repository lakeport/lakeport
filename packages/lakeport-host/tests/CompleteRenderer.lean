import LakeportHost.Renderer.Correctness
open Lakeport Lakeport.Host Lakeport.Host.Renderer ViewApi
namespace CompleteRendererRegression
private def epoch : Lakeport.Epoch := ⟨1,2,3⟩
private def nodeId : NodeId := (nextNodeId {epoch, capacity := 10}).get (by decide)
private def props (value := "old") : ElementProps Nat Nat :=
  {content := .input {value, field := 23, placeholder := "Name"}, label := "Name"}
private def view (p : ElementProps Nat Nat) : CheckedView Nat Nat :=
  ⟨.element p [], by simp [View.valid, ElementProps.valid]⟩
private def mounted : Mounted Nat Nat :=
  .node (nodeId, .position 0, .element (props "old")) .nil .nil
private def replica : Replica Nat Nat :=
  { allocation := ⟨epoch,1,10⟩, committed := view (props "old"), mounted,
    validMounted := by
      simp [ValidMounted, mounted, Forest.labels, nodeId, nextNodeId, legalMountedChildren,
        uniqueMountedSegments, siblingSegments, Forest.siblings],
    projection := by simp [mountedTarget, mounted, lowerChecked, view, lower, fromSingletons, Forest.map], textRecords := [freshTextRecord nodeId "old"], textExact := rfl,
    lastValueWriteGen := 0 }
private def emptyMounted : Mounted Nat Nat :=
  .node (nodeId, .position 0, .element (props "")) .nil .nil
private def emptyReplica : Replica Nat Nat :=
  { allocation := ⟨epoch,1,10⟩, committed := view (props ""), mounted := emptyMounted,
    validMounted := by
      simp [ValidMounted, emptyMounted, Forest.labels, nodeId, nextNodeId, legalMountedChildren,
        uniqueMountedSegments, siblingSegments, Forest.siblings],
    projection := by simp [mountedTarget, emptyMounted, lowerChecked, view, lower, fromSingletons, Forest.map], textRecords := [freshTextRecord nodeId ""], textExact := rfl,
    lastValueWriteGen := 0 }
private def check (name : String) (ok : Bool) : IO Unit := do
  unless ok do throw (IO.userError name)
  IO.println s!"PASS {name}"
private def run (target : ElementProps Nat Nat) (records : List TextRecord) :=
  emitPresented replica.allocation replica.allocation mounted
    (.node (nodeId, .position 0, .element target) .nil .nil) records

private def composingRecord : TextRecord :=
  {(freshTextRecord nodeId "old").acceptCapture epoch "old" "physical" with
    composing := true, lastReported := "physical"}
private theorem exactComposing : TextRecordsExact mounted [composingRecord] := rfl
private theorem consistentComposing : TextConsistent mounted [composingRecord] := by
  simp [TextConsistent, composingRecord, TextRecord.acceptCapture,
    freshTextRecord, mountedInputValue?, findMounted?, mounted, Forest.labels,
    TargetNode.input?, props]

def main : IO Unit := do
  for accepted in ["abc", String.ofList (List.replicate 100000 'x') ++ String.singleton (Char.ofNat 0) ++ "🙂é"] do
    let staged := (freshTextRecord nodeId "").acceptCapture epoch "" accepted
    have hexact : TextRecordsExact emptyMounted [staged] := rfl
    have hconsistent : TextConsistent emptyMounted [staged] := by
      simp [TextConsistent, TextRecord.acceptCapture, freshTextRecord, staged,
        mountedInputValue?, findMounted?, emptyMounted, Forest.labels, TargetNode.input?, props]
    let .ok (acceptedCandidate, acceptedOps) := prepareView emptyReplica (view (props accepted))
        [staged] hexact hconsistent 4 | throw (IO.userError "accepted prepare")
    check "accepted large input earns semantic preserve setter" (acceptedOps.any (fun op => match op with
      | .setElement key full .preserve => key == nodeId && full == (props accepted).map (fun _ => ()) (fun _ => ())
      | _ => false))
    check "accepted large input has zero physical mutations" (acceptedOps.flatMap physicalMutations == [])
    let .ok actual := runBatch (hostState emptyReplica.allocation emptyMounted) acceptedOps |
      throw (IO.userError "actual committed old execution")
    let expected := hostState acceptedCandidate.allocation acceptedCandidate.mounted
    check "actual committed old executes to full candidate" (actual.forest.labels == expected.forest.labels && actual.forest.rootIds == expected.forest.rootIds && actual.epoch == expected.epoch && actual.nextId == expected.nextId && actual.capacity == expected.capacity)
  let divergent := (freshTextRecord nodeId "old").acceptCapture epoch "old" "physical"
  let .ok repair := run (props "old") [divergent] | throw (IO.userError "repair emission")
  check "same props divergence exact physical trace" (repair.flatMap physicalWrites == [(nodeId,"old")])
  let composing := {divergent with composing := true, lastReported := "physical"}
  let target := {props "server" with presentation := {className := "changed"}, enabled := false}
  let .ok held := run target [composing] | throw (IO.userError "composing emission")
  check "composing metadata and commit no physical mutations" (held.flatMap physicalMutations == [])
  let .ok observedState := runBatch (hostState replica.allocation (observedOld [composing] mounted)) held |
    throw (IO.userError "observed semantic apply")
  let .ok state := runBatch (hostState replica.allocation mounted) held |
    throw (IO.userError "semantic apply")
  check "composition both baselines yield identical full labels" (state.forest.labels == observedState.forest.labels)
  check "full committed semantic props retained" (match state.forest.propsOf nodeId with
    | some (.element p) => p == target.map (fun _ => ()) (fun _ => ())
    | _ => false)
  let ended := composing.endComposition "old" "physical" epoch
  let .ok endedOps := run (props "server") [ended] | throw (IO.userError "end emission")
  check "end composition exact write trace" (endedOps.flatMap physicalWrites == [(nodeId,"server")])
  let .ok (candidate, prepared) := prepareView replica (view target) [composingRecord]
      exactComposing consistentComposing 7 | throw (IO.userError "prepare composing")
  check "prepare preserves composition write generation" (candidate.lastValueWriteGen == 0)
  check "prepare preserves composing stamp" (candidate.textRecords.all (fun r =>
    r.composing && r.writeMarker == composingRecord.writeMarker))
  check "prepare exact physical trace" (prepared.flatMap physicalMutations == [])
  let modeTarget := {props "server" with content := .input {value := "server", field := 23, mode := .multiline}}
  let .ok (remounted, remountOps) := prepareView replica (view modeTarget) [composingRecord]
      exactComposing consistentComposing 8 | throw (IO.userError "mode remount")
  check "mode change allocates new identity" (remounted.allocation.nextId == 2)
  check "mode remount initializes once and never writes old identity"
    ((remountOps.flatMap physicalInitializations).length == 1 &&
      (remountOps.flatMap physicalMutations).all (fun write => write.1 != nodeId))
  check "remount seeds noncomposing records" (remounted.textRecords.all (fun r => !r.composing))
  let secondId := (nextNodeId {epoch, nextId := 1, capacity := 10}).get (by decide)
  let first : NodeId × Segment × TargetNode Nat Nat := (nodeId, .keyed ⟨1,1,1⟩, .element (props "old"))
  let second : NodeId × Segment × TargetNode Nat Nat := (secondId, .keyed ⟨1,1,2⟩, .element (props "two"))
  let before : Mounted Nat Nat := .node first .nil (.node second .nil .nil)
  let after : Mounted Nat Nat := .node second .nil (.node first .nil .nil)
  let .ok reordered := emitPresented ⟨epoch,2,10⟩ ⟨epoch,2,10⟩ before after [] |
    throw (IO.userError "keyed reorder")
  check "keyed reorder zero physical mutations" (reordered.flatMap physicalMutations == [])
  have hvSmall : ValidMounted ⟨epoch,1,1⟩ mounted := by
    simp [ValidMounted, mounted, Forest.labels, nodeId, nextNodeId, legalMountedChildren,
      uniqueMountedSegments, siblingSegments, Forest.siblings]
  let constrained : Replica Nat Nat := {replica with allocation := ⟨epoch,1,1⟩, validMounted := hvSmall}
  check "allocation exhaustion explicit refusal" (match prepareView constrained (view modeTarget)
      [composingRecord] exactComposing consistentComposing 9 with
    | .error .allocationExhausted => true | _ => false)
end CompleteRendererRegression
def main := CompleteRendererRegression.main
