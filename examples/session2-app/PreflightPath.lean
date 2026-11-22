import FirstPath
namespace PreflightPath
open Lakeport Lakeport.App Lakeport.Web.Session2
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

def invalid : Web.Session2.Request := ⟨⟨999,999,999⟩,999,.named 999 [255]⟩
def pending : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  match initial,step spec initial invalid .preflight with
  | .pending old,.preflight (.pending prior) => old.epoch == prior.epoch && old.capacity == prior.capacity &&
      AppEvidence.sameAggregate old.genesis prior.genesis
  | _,_ => false

def ready : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  let old := (FirstPath.acknowledged spec initial).state
  let delivery := step spec old invalid .preflight
  match old,delivery with
  | .ready before,.preflight (.ready prior) => prior.machine.nextTransportSeq == 2 &&
      prior.machine.generation == 1 && prior.machine.commitId == 0 && !delivery.inputConsumed && delivery.commands.isEmpty &&
      AppEvidence.sameAggregate before.machine.domain prior.machine.domain &&
      decide (before.machine.replica.replica.textRecords = prior.machine.replica.replica.textRecords)
  | _,_ => false
#eval (do
  let passed : Bool := pending
  IO.println s!"PreflightPath: pending {passed}"
  unless passed do throw (IO.userError "PreflightPath: pending failed") : IO Unit)
#eval (do
  let passed : Bool := ready
  IO.println s!"PreflightPath: ready {passed}"
  unless passed do throw (IO.userError "PreflightPath: ready failed") : IO Unit)
end PreflightPath
