import LakeportSession.Supervisor.DriverDispositionEvents
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety Reservation

theorem domain_inherited_preserves (s next : Supervisor.State)
    (domain : DispositionFrame s next ∨ ¬ValidatedPhase next)
    (inherited : ValidationInherited s next) (old : ValidatedDomain s) : ValidatedDomain next := by
  intro reload present active
  rcases domain with frame | inactive
  · obtain ⟨previous, before⟩ := inherited reload present active
    rw [disposition_frame_checked s next reload.candidate reload.dispositions frame]
    exact old reload previous before
  · exact False.elim (inactive active)

theorem fault_validated_domain (s : Supervisor.State) (health : LocalPausedInv s)
    (old : ValidatedDomain s) : ValidatedDomain (fault s).state :=
  domain_inherited_preserves s _ (domain_fault_cases s health) (validation_inherited_fault s) old

theorem raw_validate_domain (s : Supervisor.State) (token : Token) (receipts : List Receipt)
    (dispositions : List Disposition) (commands : List Command) (buffer : Nat) (claim : RebuildClaim)
    (old : ValidatedDomain s) :
    ValidatedDomain (reloadStep s (.validate token receipts dispositions commands buffer claim)).state := by
  intro reload present active
  have frame : DispositionFrame s (reloadStep s (.validate token receipts dispositions commands buffer claim)).state := by
    rcases domain_reload s (.validate token receipts dispositions commands buffer claim) with same | inactive
    · exact same
    · exact False.elim (inactive active)
  rcases validation_delta_validate s token receipts dispositions commands buffer claim with inherited | fresh
  · obtain ⟨previous,before⟩ := inherited reload present active
    rw [disposition_frame_checked s _ reload.candidate reload.dispositions frame]
    exact old reload previous before
  · obtain ⟨t,rs,ds,cs,b,c,equal,success⟩ := fresh
    cases equal
    obtain ⟨previous,stored,phase,policy,checked,empty,reseed,jobs,sameJobs,next⟩ :=
      validate_admission s token receipts dispositions commands buffer claim success
    have identity : reload = {previous with dispositions := dispositions,patchBuffer := some buffer,rebuildClaim := some claim} :=
      Option.some.inj (present.symm.trans next)
    rw [identity]
    change dispositionsOK (reloadStep s (.validate token receipts dispositions commands buffer claim)).state previous.candidate dispositions = true
    rw [disposition_frame_checked s _ previous.candidate dispositions frame]
    exact checked

theorem raw_reload_validated_domain (s : Supervisor.State) (message : Message)
    (old : ValidatedDomain s) : ValidatedDomain (reloadStep s message).state := by
  rcases validation_delta_reload s message with inherited | fresh
  · exact domain_inherited_preserves s _ (domain_reload s message) inherited old
  · obtain ⟨token,receipts,dispositions,commands,buffer,claim,equal,success⟩ := fresh
    subst message
    exact raw_validate_domain s token receipts dispositions commands buffer claim old

theorem raw_prepare_validated_domain (s : Supervisor.State) (message : Message)
    (health : LocalPausedInv s) (old : ValidatedDomain s) :
    ValidatedDomain (Supervisor.prepare s message).state := by
  rcases prepare_validation_delta s message with inherited | fresh
  · exact domain_inherited_preserves s _ (prepare_domain_cases s message health) inherited old
  · obtain ⟨token,receipts,dispositions,commands,buffer,claim,equal,success⟩ := fresh
    subst message
    exact raw_validate_domain s token receipts dispositions commands buffer claim old

theorem finish_validated_domain (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (health : LocalPausedInv s) (old : ValidatedDomain s)
    (proposed : ValidatedDomain result.state) (journal : Journal s result) :
    ValidatedDomain (finishCore s result nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · have consistent := admitted_journal s result journal
    unfold Journal at consistent
    rw [←consistent]
    unfold admitProposal
    dsimp only
    split
    · exact proposed
    · exact fault_validated_domain s health old

theorem publish_validated_domain (s : State) (result : Supervisor.Result) (nonce : Nat)
    (health : LocalPausedInv s.core) (old : ValidatedDomain s.core)
    (proposed : ValidatedDomain result.state) (journal : Journal s.core result) :
    ValidatedDomain (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_validated_domain s.core result nonce health old proposed journal
end LakeportSession.Supervisor.Driver
