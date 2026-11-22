import LakeportSession.Supervisor.DriverCutIdentityCore
import LakeportSession.Supervisor.PausedInvariant
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem paused_offer_core (s : Supervisor.State) (candidate : Candidate) (old : LocalPausedInv s) :
    LocalPausedInv (offerCore s candidate).state := by
  unfold offerCore
  repeat' first | exact old | exact local_paused_inactive _ rfl | split | dsimp only

theorem paused_cut_core (s : Supervisor.State) (old : LocalPausedInv s) : LocalPausedInv (cutCore s).state := by
  unfold cutCore
  repeat' first | exact old | exact local_paused_inactive _ rfl | split | dsimp only

theorem paused_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) (old : LocalPausedInv s) :
    LocalPausedInv (checkpointCore s token checkpoint).state := by
  unfold checkpointCore
  repeat' first | exact old | exact local_paused_inactive _ rfl | split | dsimp only

theorem paused_accept_core (s : Supervisor.State) (reply : Accepted) (old : LocalPausedInv s) :
    LocalPausedInv (acceptCore s reply).state := by
  unfold acceptCore
  split
  · exact local_paused_inactive _ rfl
  · exact local_paused_accepted s reply old

theorem paused_ack_core (s : Supervisor.State) (pub : Publication) (old : LocalPausedInv s) :
    LocalPausedInv (ackCore s pub).state := by
  unfold ackCore
  split
  · exact old
  · exact local_paused_begin s _ _ _ old

theorem paused_presentation_failure_core (s : Supervisor.State) (pub : Publication) (old : LocalPausedInv s) :
    LocalPausedInv (presentationFailedCore s pub).state := by
  unfold presentationFailedCore
  repeat' first | exact old | exact local_paused_fault s old | exact local_paused_begin s _ _ _ old | split | dsimp only

theorem begin_phase_frame (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    paused (beginCall s purpose bytes grant).state = paused s := by
  unfold beginCall
  repeat' first | rfl | split | dsimp only

theorem paused_delivery_core (s : Supervisor.State) (id : OriginId) (old : LocalPausedInv s) :
    LocalPausedInv (deliveryCore s id).state := by
  cases phase : paused s with
  | true =>
    have blocked (bytes : ByteArray) (grant : Grant) : beginCall s .delivery bytes grant = reject s .busy := by
      simp only [beginCall,phase,Bool.or_true,Bool.true_or,ite_true]
    unfold deliveryCore
    repeat' first
      | exact old
      | exact local_paused_begin s _ _ _ old
      | split
      | dsimp only
    rename_i owner payload found completion notDelivered noError
    rw [blocked payload.body owner.grant] at noError
    exact False.elim (noError rfl)
  | false =>
    unfold deliveryCore
    repeat' first
      | exact old
      | exact local_paused_begin s _ _ _ old
      | (solve | apply local_paused_invalidate; apply local_paused_inactive; exact (begin_phase_frame s _ _ _).trans phase)
      | split
      | dsimp only

theorem finish_local_paused (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (old : LocalPausedInv s) (proposed : LocalPausedInv result.state) : LocalPausedInv (finishCore s result nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · exact local_paused_frame (admitProposal s result).state _ (local_paused_admitted s result old proposed)
      rfl rfl rfl rfl rfl rfl rfl rfl (by intro f present; exact present)

theorem publish_local_paused (s : State) (result : Supervisor.Result) (nonce : Nat)
    (old : LocalPausedInv s.core) (proposed : LocalPausedInv result.state) : LocalPausedInv (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_local_paused s.core result nonce old proposed

end LakeportSession.Supervisor.Driver
