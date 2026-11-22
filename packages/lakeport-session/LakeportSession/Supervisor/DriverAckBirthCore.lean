import LakeportSession.Supervisor.DriverAckOtherEvents
import LakeportSession.Supervisor.DriverAckRequests
import LakeportSession.Supervisor.DriverSlotCallFrames
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem ack_success_raw_call (s : Supervisor.State) (pub : Publication)
    (success : (ackCore s pub).error = none) :
    .call (controlToken s .presentationAck) ∈ (ackCore s pub).directives := by
  simp only [ackCore,beginCall] at success ⊢
  repeat' first
    | (solve | simp_all [ok,reject,controlToken])
    | split at success
    | dsimp only at success

theorem finish_success_admitted (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (success : (finishCore s result nonce).error = none) :
    admitProposal s result = withRetirements s result := by
  unfold finishCore at success
  dsimp only at success
  split at success
  · rename_i ordinary
    change result.error = none at success
    rw [success] at ordinary
    cases ordinary
  · unfold admitProposal at success ⊢
    dsimp only at success ⊢
    split
    · rfl
    · rename_i denied
      simp only [ite_eq_right denied] at success
      change (fault s).error = none at success
      have faultError : (fault s).error = some .appContractFault := by
        unfold fault
        repeat' first | rfl | split | dsimp only
      rw [faultError] at success
      cases success
end LakeportSession.Supervisor.Driver
