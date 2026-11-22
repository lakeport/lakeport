import FirstPath
namespace RecoveryPath
open Lakeport Lakeport.App Lakeport.Producer Lakeport.Web.Session2
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

def committed (spec : FirstPath.TestSpec) (initial : State spec) :=
  step spec (FirstPath.acknowledged spec initial).state (FirstPath.request 2 (.named 10 FirstPath.unitBytes)) .ok

def remounted (spec : FirstPath.TestSpec) (initial : State spec) :=
  step spec (committed spec initial).state (FirstPath.request 3 (.presentationFailed 2)) .ok

def heldPreserved : Bool := FirstPath.withSession .coordinator fun spec initial =>
  match committed spec initial,remounted spec initial with
  | .installed before,.installed after => decide (after.outcome = .remounting 3) &&
      decide (after.next.machine.phase = .awaitRemountAck 3) && after.next.machine.generation == 3 &&
      after.next.machine.commitId == 1 && after.next.machine.nextTransportSeq == 4 &&
      AppEvidence.sameAggregate before.next.machine.domain after.next.machine.domain &&
      after.presented.isEmpty && after.snapshot.isNone &&
      (match before.next.machine.held,after.next.machine.held with
       | some a,some b => a.commitId == b.commitId && decide (a.commands = b.commands) && b.commands.length == 2
       | _,_ => false)
  | _,_ => false

def freshAck : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  match step spec (remounted spec initial).state (FirstPath.request 4 (.ack 3 1)) .ok with
  | .installed c => decide (c.next.machine.phase = .idle) && c.next.machine.nextTransportSeq == 5 &&
      c.next.machine.held.isNone && c.next.machine.releasedThrough == 1 &&
      decide (c.presented.map (·.bytes) = [FirstPath.image0,FirstPath.image1]) &&
      decide (c.presented.map (fun image => (image.id.commitId,image.id.index)) = [(1,0),(1,1)])
  | _ => false

def staleAck : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  match step spec (remounted spec initial).state (FirstPath.request 4 (.ack 2 1)) .ok with
  | .rejected (.ready old) (.transport .wrongAckGeneration) => old.machine.nextTransportSeq == 4 &&
      old.machine.generation == 3 && old.machine.held.isSome
  | _ => false

def secondFailure : Bool := FirstPath.withSession .coordinator fun spec initial =>
  match step spec (remounted spec initial).state (FirstPath.request 4 (.presentationFailed 3)) .ok with
  | .installed c => decide (c.next.machine.phase = .retired) && c.next.machine.nextTransportSeq == 5 &&
      c.next.machine.held.isNone && c.presented.isEmpty && c.snapshot.isNone &&
      (match c.next.machine.undispatched with | some summary => summary.commitId == 1 && summary.count == 2 | none => false)
  | _ => false

def capacity : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  let proposed := committed spec initial
  let failed := step spec proposed.state (FirstPath.request 3 (.presentationFailed 2)) (.capacity 1000 0)
  match failed,step spec failed.state (FirstPath.request 3 (.presentationFailed 2)) .ok with
  | .rejected (.ready old) (.capacity 1000 0),.installed next =>
      decide (old.machine.phase = .awaitAck 2) && old.machine.nextTransportSeq == 3 && old.machine.generation == 2 &&
      old.machine.held.isSome && decide (next.next.machine.phase = .awaitRemountAck 3)
  | _,_ => false

def bootstrapFailure : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  match step spec (FirstPath.bootDelivery spec initial).state (FirstPath.request 1 (.presentationFailed 1)) .ok with
  | .installed c => decide (c.next.machine.phase = .retired) && c.next.machine.nextTransportSeq == 2 &&
      c.next.machine.generation == 1 && c.next.machine.commitId == 0 && c.next.machine.undispatched.isNone &&
      c.presented.isEmpty
  | _ => false

def idleRecovery : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  let recovery := step spec (FirstPath.acknowledged spec initial).state (FirstPath.request 2 (.recoverHostInvariant 1)) .ok
  match recovery,step spec recovery.state (FirstPath.request 3 (.ack 2 0)) .ok with
  | .installed c,.installed ack => decide (c.outcome = .remounting 2) && c.next.machine.held.isNone &&
      c.next.machine.nextTransportSeq == 3 && decide (ack.outcome = .presented 0) &&
      ack.presented.isEmpty && ack.next.machine.nextTransportSeq == 4
  | _,_ => false

def wrongGeneration : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  match step spec (FirstPath.acknowledged spec initial).state (FirstPath.request 2 (.recoverHostInvariant 0)) .ok with
  | .rejected (.ready old) (.transport .wrongRecoveryGeneration) => old.machine.nextTransportSeq == 2 && old.machine.generation == 1
  | _ => false
#eval (do
  let passed : Bool := heldPreserved
  IO.println s!"RecoveryPath: heldPreserved {passed}"
  unless passed do throw (IO.userError "RecoveryPath: heldPreserved failed") : IO Unit)
#eval (do
  let passed : Bool := freshAck
  IO.println s!"RecoveryPath: freshAck {passed}"
  unless passed do throw (IO.userError "RecoveryPath: freshAck failed") : IO Unit)
#eval (do
  let passed : Bool := staleAck
  IO.println s!"RecoveryPath: staleAck {passed}"
  unless passed do throw (IO.userError "RecoveryPath: staleAck failed") : IO Unit)
#eval (do
  let passed : Bool := secondFailure
  IO.println s!"RecoveryPath: secondFailure {passed}"
  unless passed do throw (IO.userError "RecoveryPath: secondFailure failed") : IO Unit)
#eval (do
  let passed : Bool := capacity
  IO.println s!"RecoveryPath: capacity {passed}"
  unless passed do throw (IO.userError "RecoveryPath: capacity failed") : IO Unit)
#eval (do
  let passed : Bool := bootstrapFailure
  IO.println s!"RecoveryPath: bootstrapFailure {passed}"
  unless passed do throw (IO.userError "RecoveryPath: bootstrapFailure failed") : IO Unit)
#eval (do
  let passed : Bool := idleRecovery
  IO.println s!"RecoveryPath: idleRecovery {passed}"
  unless passed do throw (IO.userError "RecoveryPath: idleRecovery failed") : IO Unit)
#eval (do
  let passed : Bool := wrongGeneration
  IO.println s!"RecoveryPath: wrongGeneration {passed}"
  unless passed do throw (IO.userError "RecoveryPath: wrongGeneration failed") : IO Unit)
end RecoveryPath
