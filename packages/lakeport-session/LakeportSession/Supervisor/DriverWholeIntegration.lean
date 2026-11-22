import LakeportSession.Supervisor.DriverRetryReadinessHistory
import LakeportSession.Supervisor.DriverAckReadinessHistory
import LakeportSession.Supervisor.DriverPublicSlots
import LakeportSession.Supervisor.DriverPublicConsequences
import LakeportSession.Supervisor.DriverWholeWitness
namespace LakeportSession.Supervisor.Driver.WholeIntegration
set_option autoImplicit false
open WholeWitness

/-! Single root of the whole Driver proof DAG (every `Driver*` module is a
transitive import). Focused integration only: a model proof plus a concrete
checked-boot trace witness, not a runtime conformance or acceptance receipt. -/

/-- The public checked-boot consequences are non-vacuous on one actual trace
through `boot`, `receive` and `executeInternal`: input, accepted, host ack,
ack rejection, scoped resume, fresh ack reissue, presentation release, copy
failure, scoped copy resume, fresh copy reissue and Go. -/
theorem whole_driver_productive :
    CheckedBoot wInitial ∧
    (∃ retry, (trace wInitial ackEvents).retries.ack = some retry ∧ AckReissueOrigin wInitial ackEvents retry) ∧
    (∃ retry, managedRetry (trace wInitial copyEvents) .copy = some retry ∧
      ManagedReissueOrigin wInitial .copy copyEvents retry) ∧
    (∃ copy, eCopied = .external (.copied copy) ∧ (trace wInitial copyEvents).core.copying = some copy) ∧
    (trace wInitial exhaustEvents).retries.ack.map (fun r => (r.attemptsIssued,r.status)) = some (2,.exhausted) := by
  obtain ⟨ackRetry,ackStored,ackOrigin,_⟩ := w_public_ack_reissue
  obtain ⟨copyRetry,copyStored,copyOrigin,_⟩ := w_public_copy_reissue
  obtain ⟨copy,shape,_,_,present,_⟩ := w_public_go
  exact ⟨w_checked,⟨ackRetry,ackStored,ackOrigin⟩,⟨copyRetry,copyStored,copyOrigin⟩,⟨copy,shape,present⟩,
    w_ack_exhausted.1⟩
end LakeportSession.Supervisor.Driver.WholeIntegration
