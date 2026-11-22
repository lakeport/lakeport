import LakeportSession.Supervisor.DriverPublication
import LakeportSession.Supervisor.ActivationAdequacy
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem identity_offer_core (s : Supervisor.State) (candidate : Candidate) (old : CutIdentity s) :
    CutIdentity (offerCore s candidate).state := by
  simp only [offerCore]
  repeat' first
    | exact cut_identity_frame s _ old rfl rfl rfl rfl rfl
    | split
    | dsimp only
  constructor
  · intro reload present before
    cases Option.some.inj present
    exact ⟨rfl,rfl,rfl⟩
  · intro reload cut present found
    cases Option.some.inj present
    cases found

theorem identity_cut_core (s : Supervisor.State) (old : CutIdentity s) : CutIdentity (cutCore s).state := by
  simp only [cutCore]
  repeat' first
    | exact cut_identity_frame s _ old rfl rfl rfl rfl rfl
    | split
    | dsimp only
  rename_i reload present ready
  have before : paused s = false := by simp_all [paused]
  have owner := old.1 reload present before
  constructor
  · intro fresh same notPaused
    cases Option.some.inj same
    exact owner
  · intro fresh cut same got
    cases Option.some.inj same
    cases Option.some.inj got
    exact ⟨owner.1,rfl⟩

theorem identity_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) (old : CutIdentity s) :
    CutIdentity (checkpointCore s token checkpoint).state := by
  simp only [checkpointCore]
  repeat' first
    | exact cut_identity_frame s _ old rfl rfl rfl rfl rfl
    | exact cut_identity_empty _ rfl
    | split
    | dsimp only
  rename_i reload present xcut cut found notBarred valid
  have before : paused s = false := by simp_all [paused]
  exact cut_identity_replace s _ old reload {reload with checkpoint := some checkpoint}
    present rfl rfl rfl rfl rfl rfl rfl rfl rfl (by change false = paused s; exact before.symm)

theorem identity_accept_core (s : Supervisor.State) (reply : Accepted) (old : CutIdentity s) :
    CutIdentity (acceptCore s reply).state := by
  unfold acceptCore
  split
  · exact cut_identity_empty _ rfl
  · exact cut_identity_accepted s reply old

theorem identity_ack_core (s : Supervisor.State) (pub : Publication) (old : CutIdentity s) :
    CutIdentity (ackCore s pub).state := by
  unfold ackCore
  split
  · exact old
  · exact cut_identity_begin s _ _ _ old

theorem identity_presentation_failure_core (s : Supervisor.State) (pub : Publication) (old : CutIdentity s) :
    CutIdentity (presentationFailedCore s pub).state := by
  unfold presentationFailedCore
  repeat' first | exact old | exact cut_identity_fault s old | exact cut_identity_begin s _ _ _ old | split | dsimp only

theorem identity_delivery_core (s : Supervisor.State) (id : OriginId) (old : CutIdentity s) :
    CutIdentity (deliveryCore s id).state := by
  unfold deliveryCore
  repeat' first
    | exact old
    | exact cut_identity_begin s _ _ _ old
    | (solve | apply cut_identity_invalidate; exact cut_identity_frame _ _ (cut_identity_begin s _ _ _ old) rfl rfl rfl rfl rfl)
    | split
    | dsimp only

theorem finish_cut_identity (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (old : CutIdentity s) (proposed : CutIdentity result.state) : CutIdentity (finishCore s result nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · exact cut_identity_frame (admitProposal s result).state _ (cut_identity_admitted s result old proposed) rfl rfl rfl rfl rfl

theorem publish_cut_identity (s : State) (result : Supervisor.Result) (nonce : Nat)
    (old : CutIdentity s.core) (proposed : CutIdentity result.state) : CutIdentity (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_cut_identity s.core result nonce old proposed

end LakeportSession.Supervisor.Driver
