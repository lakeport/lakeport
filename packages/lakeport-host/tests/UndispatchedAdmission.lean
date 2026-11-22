import LakeportHost.Renderer.Machine
namespace Lakeport.Host.Renderer.Machine.UndispatchedAdmission
open Lakeport.Host Lakeport.Host.Protocol
private def epoch : Lakeport.Epoch := ⟨1,2,3⟩
private def stale : State Nat Nat Nat :=
  {domain := 7,replica := 10,epoch,commitId := 1,generation := 1,phase := .idle,
    held := none,releasedThrough := 0,nextTransportSeq := 2,remountAttempted := false,
    undispatched := some ⟨91,17⟩}
example : Invariant stale := by simp [Invariant,stale]
private def retained (state : State Nat Nat Nat) : Bool :=
  match state.undispatched with | some value => value.commitId == 91 && value.count == 17 | none => false
private def send (fits : Bool) (payload : Payload Nat Nat Nat) : Input Nat Nat Nat :=
  ⟨⟨epoch,2,fits⟩,payload⟩
private def cases : List (String × Bool) :=
  let ops := match nextNodeId {epoch,capacity := 1} with
    | some id => [Op.create id (.text "fresh")] | none => []
  let held : Held Nat := ⟨1,[42]⟩
  let awaiting := {stale with phase := .awaitAck 1,held := some held}
  let rejected := step stale (send false (.preparedNoCommit .denied 11 []))
  [("counterexample admitted by original invariant",retained stale),
   ("fresh operation available",!ops.isEmpty),
   ("commit clears",(stageCommit stale 8 11 [] [42]).state.undispatched.isNone),
   ("empty noCommit clears",(stageNoCommit stale .denied 11 []).state.undispatched.isNone),
   ("corrective noCommit clears",(stageNoCommit stale .denied 11 ops).state.undispatched.isNone),
   ("ack clears",(stageAck awaiting held).state.undispatched.isNone),
   ("empty ack clears",(stageAckEmpty stale).state.undispatched.isNone),
   ("remount clears",(stageRemount stale 11 ops).state.undispatched.isNone),
   ("actual accepted payload clears",(step stale (send true (.preparedNoCommit .denied 11 []))).state.undispatched.isNone),
   ("retire records actual held ownership",match (stageRetire awaiting).state.undispatched with
      | some value => value.commitId == 1 && value.count == 1 | _ => false),
   ("capacity rejection preserves old summary",retained rejected.state && rejected.state.domain == 7 &&
      rejected.state.replica == 10 && rejected.state.nextTransportSeq == 2 && rejected.issued.isEmpty),
   ("transport rejection preserves old summary",retained (step stale ⟨⟨epoch,99,true⟩,.retire⟩).state)]
def main : IO Unit := do
  for (name,passed) in cases do
    unless passed do throw (IO.userError name)
    IO.println s!"PASS {name}"
#eval main
end Lakeport.Host.Renderer.Machine.UndispatchedAdmission
