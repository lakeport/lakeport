import Entry2LegacyComposition
import LakeportWeb.Guarantees.LegacyTrace
namespace LegacyTraceProofs
open Lakeport Lakeport.Web Lakeport.Web.Session2 LegacyDifferential

/-- The actual current AppSlice consumer, actual mounted command encoder and decoder,
    arbitrary initial state and arbitrary original request/verdict trace. -/
theorem actual_app_execution (image : Producer.CommandBytes.Mounted ReactiveApp.schema)
    (descriptor : DataCodec.Bytes) (initial : State (makeSpec image descriptor))
    (position : Nat) (calls : List Invocation) :
    let spec := makeSpec image descriptor
    let result := runCalls spec initial position calls
    projectedRun (traceSeed initial (projectCalls spec result.2)) (projectCalls spec result.2) =
      (erasedMachine result.1, issuedIds result.2) :=
  runCalls_projection _ initial position calls

/-- Consumer denial and absence of a handler remain distinct at the producer boundary. -/
theorem denied_exact (old : Legacy.Domain consumer) :
    Legacy.decision consumer old .denied = .consumedNoCommit .denied := rfl

theorem noHandler_exact (old : Legacy.Domain consumer) :
    Legacy.decision consumer old .noHandler = .consumedNoCommit .noHandler := rfl

/-- Exact accepted semantic mapping, including command list and transaction increment. -/
theorem accepted_exact (old : Legacy.Domain consumer)
    (accepted : Reference.Accepted _ _ _ _ consumer.view consumer.domainInv) :
    Legacy.decision consumer old (.accepted accepted) =
      .accepted ⟨accepted.nextDomain, accepted.nextInvariant,
        ⟨consumer.view accepted.nextDomain, accepted.nextViewValid⟩, rfl, old.transactions+1⟩
        accepted.commands .accepted true := rfl
end LegacyTraceProofs
